test_that("the pipeline goes on alone if no tunnel opens or GitHub refuses", {
  for (program in c("cloudflared", "gh")) {
    github <- local_github(fail = program)
    where <- run_tasks(crew_controller_gha(6, local = 2, processes = 2), n = 6)
    expect_equal(where$machine, rep("", 6))
    expect_null(github$page())
  }
})

test_that("nobody asks again for runners that are still on their way", {
  github <- local_github(fail = "queue")
  controller <- crew_controller_gha(
    7,
    local = 1,
    processes = 3,
    seconds_launch = 1
  )
  where <- run_tasks(controller, n = 12)
  expect_equal(where$machine, rep("", 12))
  expect_equal(github$asked(), 2)
})

test_that("after failures the next request waits", {
  for (fault in c("setup", "no crew")) {
    github <- local_github(fail = fault)
    log <- log_of(
      "controller <- crew.gha::crew_controller_gha(",
      "  4, local = 1, processes = 3, seconds_launch = 1",
      ")",
      "controller$map(Sys.sleep(1), iterate = list(x = 1:10))",
      "controller$terminate()"
    )
    expect_equal(github$asked(), 2)
    expect_match(log, "::warning::.*/runs/101 .*error")
    expect_match(log, "::warning::.*/runs/102 .*error.*seconds")
    # The name of the tunnel may have been the reason.
    expect_length(github$tunnels(), 2)
  }
  expect_match(github$logs(), "::error::.*crew", all = FALSE)
})

test_that("tasks do not wait for runners while there is room here", {
  local_github(fail = "queue")
  controller <- crew_controller_gha(
    4,
    local = 1,
    processes = 3,
    seconds_idle = 1
  )
  controller$start()
  withr::defer(controller$terminate())
  push_and_collect(controller, 4, seconds = 0.5)
  Sys.sleep(3) # the worker here has stopped, crew still counts on three others
  time <- system.time(push_and_collect(controller, 1, seconds = 0))
  expect_lt(time[["elapsed"]], 10)
})

test_that("runners that work are not cut off when GitHub refuses more", {
  github <- local_github(fail = "gh later")
  controller <- crew_controller_gha(
    4,
    local = 1,
    processes = 1,
    # Only one extra runner comes. It must not stop before it gets its first task.
    seconds_idle = 10
  )
  controller$start()
  withr::defer(controller$terminate())
  until_others_work(controller)
  push_and_collect(controller, 8, seconds = 1)
  expect_gt(sum(grepl("/dispatches", github$commands())), 1)
  # Cancelling is what the helper does when it ends, together with closing the tunnel.
  Sys.sleep(3)
  expect_no_match(github$commands(), "run cancel")
})

test_that("a tunnel that has ended is replaced", {
  github <- local_github(fail = "cloudflared later")
  controller <- crew_controller_gha(
    4,
    local = 1,
    processes = 3,
    seconds_idle = 1
  )
  controller$start()
  withr::defer(controller$terminate())
  until_others_work(controller)
  before <- length(github$tunnels())
  Sys.sleep(4)
  until_others_work(controller)
  expect_gt(length(github$tunnels()), before)
})

test_that("a second tunnel is opened if the name of the first one does not work", {
  github <- local_github(fail = "first name")
  where <- run_tasks(crew_controller_gha(4, local = 1, processes = 3))
  expect_length(github$tunnels(), 2)
  expect_equal(length(unique(where$machine)), 2)
})

test_that("runners that are just ending are replaced without a long wait", {
  github <- local_github(fail = "slow end")
  controller <- crew_controller_gha(
    4,
    local = 1,
    processes = 3,
    seconds_idle = 1
  )
  controller$start()
  withr::defer(controller$terminate())
  until_others_work(controller)
  Sys.sleep(2) # the workers have stopped, GitHub has not noticed yet
  time <- system.time(until_others_work(controller))
  expect_lt(time[["elapsed"]], 40)
})
