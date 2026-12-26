test_that("runners that work are not cut off when GitHub refuses more", {
  github <- local_github(fail = "gh later")
  controller <- crew_controller_gha(
    4,
    local = 1,
    processes = 1,
    seconds_idle = 1
  )
  controller$start()
  withr::defer(controller$terminate())
  first <- push_and_collect(controller, 2, seconds = 1)
  expect_equal(length(unique(first$machine)), 2)
  push_and_collect(controller, 8, seconds = 1)
  refused <- grep("^workflow run", github$commands())
  expect_gt(length(refused), 1)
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
  first <- push_and_collect(controller, 4, seconds = 0.5)
  expect_equal(length(unique(first$machine)), 2)
  expect_equal(github$tunnels(), 1)
  Sys.sleep(4)
  second <- push_and_collect(controller, 4, seconds = 0.5)
  expect_equal(length(unique(second$machine)), 2)
  expect_equal(github$tunnels(), 2)
  # The runs are cancelled at the end, also if the tunnel is gone by then.
  Sys.sleep(4)
  controller$terminate()
  expect_match(github$commands(), "run cancel", all = FALSE)
})

test_that("a second tunnel is opened if the name of the first one does not work", {
  github <- local_github(fail = "first name")
  where <- run_tasks(crew_controller_gha(4, local = 1, processes = 3))
  expect_equal(github$tunnels(), 2)
  expect_equal(length(unique(where$machine)), 2)
})
