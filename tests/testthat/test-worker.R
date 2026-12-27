test_that("an extra runner starts one worker per processor and tells of a difference", {
  withr::local_options(mc.cores = 2) # parallelly counts this as two processors
  for (processors in c(1, 2, 4)) {
    github <- local_github(processors = processors)
    where <- run_tasks(crew_controller_gha(4))
    there <- where[where$machine != "", ]
    expect_equal(length(unique(where$pid[where$machine == ""])), 2)
    expect_equal(length(unique(there$pid)), min(processors, 2))
    warnings <- grep("::warning::", github$logs(), value = TRUE)
    if (processors == 2) {
      expect_length(warnings, 0)
    } else {
      expect_match(warnings, paste("has", processors, "processor"))
      expect_match(warnings, paste("processes =", processors), fixed = TRUE)
    }
  }
})

test_that("a given number of workers stays as it is", {
  github <- local_github(processors = 1)
  where <- run_tasks(crew_controller_gha(4, local = 1, processes = 3))
  expect_equal(length(unique(where$pid[where$machine != ""])), 3)
  expect_no_match(github$logs(), "::warning::")
  expect_match(
    github$logs(),
    "3 worker(s) on 1 processor",
    all = FALSE,
    fixed = TRUE
  )
})

test_that("a runner ends without an error if the pipeline is gone while it works", {
  github <- local_github()
  controller <- crew_controller_gha(4, local = 1, processes = 3)
  controller$start()
  withr::defer(controller$terminate())
  for (i in 1:4) {
    controller$push(Sys.sleep(30))
  }
  wait_until(\() {
    controller$scale()
    controller$client$status()[["executing"]] == 4
  })
  controller$terminate()
  wait_until(\() any(startsWith(github$logs(), "status")))
  expect_match(github$logs(), "^status 0$", all = FALSE)
})

test_that("a runner that nobody answers ends with an error", {
  github <- local_github()
  # A worker that cannot connect ends with status 1.
  request <- c(
    r"({"inputs": {"request": "{\"address\": \"\", \"port\": \"1\",)",
    r"(\"call\": \"quit(status = 1)\", \"processes\": \"2\", \"given\": \"TRUE\"}"}})"
  )
  event <- withr::local_tempfile(lines = paste(request, collapse = " "))
  withr::local_envvar(GITHUB_EVENT_PATH = event)
  run <- processx::run(
    "bash",
    system.file("worker.sh", package = "crew.gha"),
    error_on_status = FALSE
  )
  expect_equal(run$status, 1)
  expect_match(run$stdout, "::error::.*ended, or")
})
