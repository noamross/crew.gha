# 48 tasks of equal length. live.yml says how long they are and how large their results.
library(targets)
tar_option_set(
  controller = crew.gha::crew_controller_gha(
    workers = as.numeric(Sys.getenv("WORKERS")),
    runner = Sys.getenv("LABEL")
  ),
  storage = "main",
  retrieval = "main"
)
seconds <- as.numeric(Sys.getenv("SECONDS_PER_TASK"))
megabytes <- as.numeric(Sys.getenv("MEGABYTES"))
work <- function(number, seconds, megabytes) {
  start <- Sys.time()
  while (Sys.time() < start + seconds) {
    sum(sqrt(seq_len(1e6) + number))
  }
  list(
    runner = Sys.getenv("RUNNER_NAME"),
    process = Sys.getpid(),
    start = start,
    end = Sys.time(),
    content = runif(megabytes * 125000)
  )
}
list(
  tar_target(number, 1:48),
  tar_target(
    task,
    work(number, seconds, megabytes),
    pattern = map(number),
    iteration = "list"
  )
)
