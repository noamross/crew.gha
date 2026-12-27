test_that("outside GitHub Actions there are only local workers", {
  withr::local_envvar(GITHUB_ACTIONS = NA)
  controller <- crew_controller_gha(workers = 16, local = 2)
  expect_s3_class(controller$launcher, "crew_class_launcher_local")
  expect_false(inherits(controller$launcher, "crew_class_launcher_gha"))
  expect_equal(controller$launcher$workers, 2)
  expect_error(crew_controller_gha(workers = 0), "workers")
  expect_error(crew_controller_gha(connect = "carrier pigeon"), "connect")
})

test_that("without a token or a program nothing is asked for, and this is said", {
  local_github()
  expect_no_warning(controller <- crew_controller_gha(4, local = 2))
  expect_s3_class(controller$launcher, "crew_class_launcher_gha")
  withr::with_envvar(c(GH_TOKEN = ""), {
    expect_warning(controller <- crew_controller_gha(4, local = 2), "GH_TOKEN")
  })
  expect_equal(controller$launcher$workers, 2)
  withr::local_envvar(PATH = withr::local_tempdir())
  expect_warning(controller <- crew_controller_gha(4, local = 2), "jq")
  expect_equal(controller$launcher$workers, 2)
})

test_that("a controller takes the same arguments everywhere", {
  local_github()
  for (actions in c("true", "false")) {
    withr::local_envvar(GITHUB_ACTIONS = actions)
    controller <- crew_controller_gha(4, 2, name = "big", crashes_max = 2)
    expect_equal(controller$launcher$name, "big")
    expect_equal(controller$crashes_max, 2)
    expect_error(crew_controller_gha(4, 2, seconds_wall = 9), "seconds_wall")
  }
  expect_type(crew_controller_gha(4, 2)$launcher$name, "character")
})

test_that("messages say what is missing", {
  withr::local_envvar(GITHUB_ACTIONS = "true", GH_TOKEN = "")
  expect_snapshot(controller <- crew_controller_gha(4, local = 2))
  expect_snapshot(crew_controller_gha(workers = 0), error = TRUE)
  expect_snapshot(crew_controller_gha(connect = "pigeon"), error = TRUE)
})
