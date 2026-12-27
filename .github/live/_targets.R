# 48 tasks of equal length. live.yml says how long they are and how large their results. With
# STORE, workers write and read results by themselves, and 48 more targets read those of the tasks.
library(targets)
together <- Sys.getenv("STORE") == "true"
tar_option_set(
  controller = crew.gha::crew_controller_gha(
    workers = as.numeric(Sys.getenv("WORKERS")),
    runner = Sys.getenv("LABEL")
  ),
  repository = if (together) {
    tarchive::tar_cas_layered(
      tarchive::cas_local(),
      tarchive::cas_actions_cache(),
      upload = "now"
    )
  } else {
    "local"
  },
  storage = if (together) "worker" else "main",
  retrieval = if (together) "worker" else "main"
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
  ),
  if (together) {
    tar_target(
      read,
      paste(task$runner, "->", Sys.getenv("RUNNER_NAME")),
      pattern = map(task)
    )
  }
)
