test_that("the pipeline goes on alone if no tunnel opens or GitHub refuses", {
  for (program in c("cloudflared", "gh")) {
    github <- local_github(fail = program)
    where <- run_tasks(crew_controller_gha(6, local = 2, processes = 2), n = 6)
    expect_equal(where$machine, rep("", 6))
    expect_equal(github$asked(), 0)
  }
})

test_that("the log hides the address, and the helper cleans up", {
  github <- local_github()
  page <- withr::local_tempfile()
  withr::local_envvar(GITHUB_STEP_SUMMARY = page)
  script <- withr::local_tempfile(
    lines = c(
      "controller <- crew.gha::crew_controller_gha(4, local = 1, processes = 3)",
      "controller$start()",
      "controller$map(Sys.sleep(1), iterate = list(x = 1:6))",
      "controller$terminate()"
    )
  )
  log <- processx::run(file.path(R.home("bin"), "Rscript"), script)$stdout
  lines <- strsplit(log, "\n")[[1]]
  secret <- grep("some-random-name", lines, value = TRUE)
  expect_equal(secret, "::add-mask::some-random-name.trycloudflare.com")
  expect_match(log, "asked GitHub for 1 more ubuntu-latest", fixed = TRUE)
  expect_equal(
    readLines(page),
    "- [1 more ubuntu-latest](https://github.com/me/project/actions/runs/123)"
  )
  expect_no_match(log, "crew_worker")
  # What was not needed any more has been cancelled when the pipeline ends.
  expect_match(
    github$commands(),
    "run cancel 123 --repo me/project",
    all = FALSE
  )
  worker <- github$logs()
  expect_no_match(
    worker[!startsWith(worker, "::add-mask::")],
    "some-random-name|crew_worker"
  )
})
