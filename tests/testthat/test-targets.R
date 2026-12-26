pipeline <- function(...) {
  options <- rlang::exprs(...)
  script <- rlang::expr({
    library(targets)
    tar_option_set(
      controller = crew.gha::crew_controller_gha(5, local = 1, processes = 2),
      !!!options
    )
    list(
      tar_target(x, 1:8),
      tar_target(
        y,
        {
          Sys.sleep(0.5)
          data.frame(
            x = x,
            machine = Sys.getenv("MACHINE"),
            has_files = file.exists("_targets.R")
          )
        },
        pattern = map(x)
      ),
      # It would be lost on another runner.
      tar_target(
        file,
        {
          writeLines(y$machine, "machines.txt")
          "machines.txt"
        },
        format = "file",
        deployment = "main"
      )
    )
  })
  writeLines(vapply(as.list(script)[-1], rlang::expr_text, ""), "_targets.R")
}

test_that("a pipeline uses other runners and keeps its results here", {
  skip_if_not_installed("targets")
  local_github()
  withr::local_dir(withr::local_tempdir())
  pipeline(storage = "main", retrieval = "main")
  targets::tar_make(reporter = "silent")
  y <- targets::tar_read(y)
  expect_equal(y$x, 1:8)
  expect_gt(length(unique(y$machine)), 1)
  expect_equal(y$has_files, y$machine == "") # other runners have disks of their own
  expect_equal(readLines("machines.txt"), y$machine)
})

test_that("a pipeline stops if other runners would keep the results", {
  skip_if_not_installed("targets")
  local_github()
  withr::local_dir(withr::local_tempdir())
  pipeline(storage = "worker")
  expect_error(targets::tar_make(reporter = "silent"), "storage")
})
