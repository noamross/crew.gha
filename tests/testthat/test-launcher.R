test_that("tasks run here first, and on as many runners as needed", {
  github <- local_github()
  controller <- crew_controller_gha(6, local = 2, processes = 2)
  where <- run_tasks(controller)
  expect_equal(nrow(where), 16)
  expect_equal(length(unique(where$pid[where$machine == ""])), 2)
  expect_equal(length(unique(where$machine)), 3) # this one and two more
  expect_equal(github$asked(), 2)
})

test_that("few tasks start no runner", {
  github <- local_github()
  where <- run_tasks(crew_controller_gha(6, local = 2, processes = 2), n = 2)
  expect_equal(where$machine, c("", ""))
  expect_equal(github$asked(), 0)
})

test_that("there are never more workers than `workers`", {
  # One runner with fewer workers than it could have
  github <- local_github(processors = 4)
  where <- run_tasks(crew_controller_gha(3, local = 2, processes = 4))
  expect_equal(length(unique(where$pid)), 3)
  expect_no_match(github$logs(), "::warning::")
  # Whole runners, so one worker less than allowed
  github <- local_github()
  controller <- crew_controller_gha(6, local = 1, processes = 2)
  where <- run_tasks(controller)
  expect_equal(length(unique(where$pid)), 5)
  expect_equal(github$asked(), 2)
})
