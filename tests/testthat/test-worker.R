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
  expect_match(github$logs(), "3 workers on 1 processor", all = FALSE)
})
