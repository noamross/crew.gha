# An imitation of a job on GitHub. Programs of the same names stand in for gh, cloudflared and
# curl. An extra runner is a process on this computer that runs inst/worker.sh.
# `fail` names what does not work: "gh", "gh later" (only the first request works), "cloudflared",
# "cloudflared later" (each tunnel lasts three seconds), or "first name" (nobody knows the name of
# the first tunnel). `processors` is what an extra runner has.
local_github <- function(fail = "", processors = 2, env = parent.frame()) {
  skip_on_os("windows")
  skip_if(Sys.which("jq") == "", "jq is not installed")
  worker <- system.file("worker.sh", package = "crew.gha", mustWork = TRUE)
  folder <- withr::local_tempdir(.local_envir = env)
  programs <- file.path(folder, "bin")
  dir.create(programs)
  imitations <- list(
    gh = c(
      'echo "$*" >>"$LOG/gh"',
      'asked=$(grep -c "^workflow run" "$LOG/gh")',
      '[ "$FAIL" != gh ] || { echo "HTTP 403" >&2; exit 1; }',
      '[ "$FAIL" != "gh later" ] || [ "$asked" = 1 ] || { echo "HTTP 502" >&2; exit 1; }',
      '[ "$1 $2" = "workflow run" ] || exit 0',
      'event=$(mktemp "$LOG/event-XXXXXX") && jq "{inputs: .}" >"$event"',
      'for i in $(jq -r ".inputs.request | fromjson | .machines[]" "$event"); do',
      '  machine=$i-$RANDOM',
      '  export MACHINE=$machine GITHUB_EVENT_PATH=$event R_PARALLELLY_AVAILABLECORES_SYSTEM=$PROCESSORS',
      '  nohup bash -c \'bash "$WORKER"; echo "status $?"\' >"$LOG/worker-$machine" 2>&1 &',
      'done',
      'echo "https://github.com/me/project/actions/runs/123"'
    ),
    # Both ends are on this computer, so the port that the other end would open is open already.
    cloudflared = c(
      'if [ "$1" = tunnel ]; then',
      '  echo tunnel >>"$LOG/tunnels"',
      '  if [ "$FAIL" = cloudflared ]; then',
      '    echo "failed: Post \\"https://api.trycloudflare.com/tunnel\\": deadline exceeded" >&2',
      '    exit 1',
      '  fi',
      '  if [ "$FAIL" = "first name" ]; then',
      '    if [ "$(wc -l <"$LOG/tunnels")" -eq 1 ]; then',
      '      echo "https://a-name-that-nobody-knows.trycloudflare.com" >&2',
      '      trap "sleep 0.2; echo goodbye >&2; exit" TERM', # the real one writes on, too
      '      while true; do sleep 0.1; done',
      '    fi',
      '    sleep 0.5',
      '  fi',
      '  echo "https://some-random-name.trycloudflare.com" >&2',
      '  [ "$FAIL" != "cloudflared later" ] || exec sleep 3',
      'else',
      '  [[ $* == *"--hostname some-random-name.trycloudflare.com"* ]] || exit 1',
      'fi',
      'exec sleep 60'
    ),
    # Knows the name of the tunnel, and that of Cloudflare's own interface
    curl = c(
      'case $* in',
      '  *name=some-random-name.trycloudflare.com* | *name=api.trycloudflare.com*)',
      '    echo "{\\"Answer\\": [1]}" ;;',
      'esac'
    )
  )
  for (name in names(imitations)) {
    file <- file.path(programs, name)
    writeLines(c("#!/usr/bin/env bash", imitations[[name]]), file)
    Sys.chmod(file, "0755")
  }
  withr::local_envvar(
    # R CMD check hides Rscript on Linux, and with --as-cran it allows two processors.
    PATH = paste(programs, R.home("bin"), Sys.getenv("PATH"), sep = ":"),
    `_R_CHECK_LIMIT_CORES_` = NA,
    LOG = folder,
    WORKER = worker,
    FAIL = fail,
    PROCESSORS = processors,
    CREW_GHA_WAIT = "2",
    GITHUB_ACTIONS = "true",
    GITHUB_REPOSITORY = "me/project",
    GITHUB_RUN_ID = "1",
    GITHUB_REF_NAME = "main",
    GITHUB_HEAD_REF = "",
    GH_TOKEN = "not-a-token",
    .local_envir = env
  )
  asked <- function() {
    events <- list.files(folder, "^event-", full.names = TRUE)
    counts <- vapply(
      events,
      \(file) {
        processx::run(
          "jq",
          c("-r", ".inputs.request | fromjson | .machines | length", file)
        )$stdout
      },
      ""
    )
    sum(as.integer(counts))
  }
  # What the extra runners wrote into their logs
  logs <- function() {
    unlist(lapply(list.files(folder, "^worker-", full.names = TRUE), readLines))
  }
  # The commands that gh got
  commands <- function() {
    file <- file.path(folder, "gh")
    if (file.exists(file)) readLines(file)
  }
  tunnels <- \() length(readLines(file.path(folder, "tunnels")))
  list(
    folder = folder,
    asked = asked,
    logs = logs,
    commands = commands,
    tunnels = tunnels
  )
}

# Runs tasks and returns where: a data frame with the machine ("" for this one) and the process
run_tasks <- function(controller, n = 16, seconds = 0.5) {
  controller$start()
  on.exit(controller$terminate())
  push_and_collect(controller, n, seconds)
}

push_and_collect <- function(controller, n, seconds) {
  for (i in seq_len(n)) {
    controller$push(
      {
        Sys.sleep(seconds)
        data.frame(machine = Sys.getenv("MACHINE"), pid = Sys.getpid())
      },
      data = list(seconds = seconds)
    )
  }
  controller$wait(seconds_timeout = 60)
  do.call(rbind, controller$collect()$result)
}
