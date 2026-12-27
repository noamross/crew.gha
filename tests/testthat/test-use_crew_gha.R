test_that("the workflows are written once and name what they need", {
  project <- withr::local_tempdir()
  files <- suppressMessages(use_crew_gha(path = project))
  expect_true(all(file.exists(files)))
  text <- unlist(lapply(files, readLines))
  expect_no_match(text, "tailscale", ignore.case = TRUE)
  expect_match(text, "GH_TOKEN", all = FALSE)
  expect_error(use_crew_gha(path = project), "overwrite")
  suppressMessages(use_crew_gha("tailscale", path = project, overwrite = TRUE))
  text <- unlist(lapply(files, readLines))
  expect_match(text, "tailscale/github-action", all = FALSE)
  expect_no_match(text, "# tailscale")
  skip_if(Sys.which("actionlint") == "", "actionlint is not installed")
  expect_equal(
    processx::run("actionlint", files, error_on_status = FALSE)$stdout,
    ""
  )
})

test_that("messages say what comes next", {
  withr::local_dir(withr::local_tempdir())
  expect_snapshot(use_crew_gha())
  expect_snapshot(use_crew_gha(), error = TRUE)
})
