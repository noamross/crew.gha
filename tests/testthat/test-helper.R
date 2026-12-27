test_that("a request names the commit and the branch, and traffic is encrypted", {
  withr::local_dir(withr::local_tempdir()) # not a git repository
  github <- local_github()
  run_tasks(crew_controller_gha(3, local = 1, processes = 2), n = 6)
  request <- github$requests()[[1]]
  expect_equal(request$ref, "main")
  expect_equal(request$sha, "0123abc")
  expect_match(request$call, "url = \"tls+tcp://127.0.0.1:", fixed = TRUE)
  # In a pull request, the workflow comes from its branch.
  withr::local_envvar(GITHUB_HEAD_REF = "a-branch", GITHUB_REF_NAME = "1/merge")
  run_tasks(crew_controller_gha(3, local = 1, processes = 2), n = 6)
  expect_equal(github$requests()[[2]]$ref, "a-branch")
})

test_that("extra runners get the commit that is checked out here", {
  skip_if(Sys.which("git") == "", "git is not installed")
  withr::local_dir(withr::local_tempdir())
  git <- \(...) trimws(processx::run("git", c(...))$stdout)
  who <- c("-c", "user.name=a", "-c", "user.email=a@example.com")
  git("init", "-q")
  git(who, "commit", "-q", "--allow-empty", "-m", "one")
  github <- local_github()
  run_tasks(crew_controller_gha(3, local = 1, processes = 2), n = 6)
  expect_equal(github$requests()[[1]]$sha, git("rev-parse", "HEAD"))
})

test_that("the address is in no log, and nothing is left at the end", {
  github <- local_github()
  log <- log_of(
    "controller <- crew.gha::crew_controller_gha(4, local = 1, processes = 3)",
    "controller$start()",
    "controller$map(Sys.sleep(1), iterate = list(x = 1:6))",
    "controller$terminate()"
  )
  page <- "https://github.com/me/project/actions/runs/101"
  expect_match(log, paste0("asked GitHub for 1 more ubuntu-latest: ", page))
  expect_equal(github$page(), paste0("- [1 more ubuntu-latest](", page, ")"))
  worker <- github$logs()
  open <- c(log, worker[!startsWith(worker, "::add-mask::")])
  expect_no_match(open, "some-random-name|crew_worker")
  # What was not needed any more has been cancelled when the pipeline ends.
  expect_match(github$commands(), "run cancel 101", all = FALSE)
  expect_false(is_running(github$tunnels()))
})

test_that("a pipeline that ends while the tunnel is opened asks for nothing", {
  github <- local_github(fail = "first name")
  controller <- crew_controller_gha(4, local = 1, processes = 3)
  controller$start()
  for (i in 1:4) {
    controller$push(Sys.sleep(20))
  }
  wait_until(\() {
    controller$scale()
    length(github$tunnels()) == 1
  })
  expect_lt(system.time(controller$terminate())[["elapsed"]], 4)
  Sys.sleep(3)
  expect_length(github$requests(), 0)
  expect_false(any(vapply(github$tunnels(), is_running, NA)))
})

test_that("a pipeline that is killed leaves no tunnel and no waiting run", {
  github <- local_github(fail = "queue")
  script <- withr::local_tempfile(
    lines = c(
      "controller <- crew.gha::crew_controller_gha(4, local = 1, processes = 3)",
      "controller$start()",
      "controller$map(Sys.sleep(20), iterate = list(x = 1:6))"
    )
  )
  rscript <- file.path(R.home("bin"), "Rscript")
  pipeline <- processx::process$new(rscript, script)
  wait_until(\() length(github$page()) == 1)
  pipeline$kill()
  wait_until(\() any(startsWith(github$commands(), "run cancel 101")))
  expect_false(is_running(github$tunnels()))
})
