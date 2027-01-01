# An imitation of a job on GitHub. Programs of the same names stand in for gh, cloudflared and
# curl. An extra runner is a process on this computer that runs inst/worker.sh, with a disk of its
# own. `processors` is what it has. `fail` names what does not work:
#   "gh"                 GitHub refuses every request
#   "gh later"           GitHub refuses all requests but the first
#   "queue"              runners are asked for, but none starts
#   "setup"              every extra runner fails before it starts its workers
#   "no crew"            the extra runners do not have the package crew
#   "slow end"           GitHub calls an extra runner busy for three seconds after its work
#   "cloudflared"        no tunnel can be opened
#   "cloudflared later"  each tunnel lasts three seconds
#   "first name"         nobody knows the name of the first tunnel
local_github <- function(fail = "", processors = 2, env = parent.frame()) {
  skip_on_os("windows")
  skip_if(Sys.which("jq") == "", "jq is not installed")
  worker <- system.file("worker.sh", package = "crew.gha", mustWork = TRUE)
  folder <- withr::local_tempdir(.local_envir = env)
  programs <- file.path(folder, "bin")
  dir.create(programs)
  imitations <- list(
    # Every run has a folder, with one file for each of its runners that says how it is.
    gh = c(
      'echo "$*" >>"$LOG/gh"',
      'state() { cat "$LOG/run-$1"/* | jq -Rn "[inputs | if . == \\"busy\\" then {status: \\"in_progress\\", conclusion: \\"\\"}',
      '  else {status: \\"completed\\", conclusion: .} end] | {jobs: ., status: (if all(.[]; .status == \\"completed\\")',
      '  then \\"completed\\" else \\"in_progress\\" end)}"; }',
      'case "$1 $2" in',
      '"api repos/me/project/actions/workflows/crew-worker.yml/dispatches") ;;',
      '"run view") state "$3" | jq -r "${!#}"; exit ;;',
      '"run cancel") for runner in $(grep -l busy "$LOG/run-$3"/*); do echo cancelled >"$runner"; done; exit ;;',
      '*) echo "unknown command" >&2; exit 1 ;;',
      'esac',
      'asked=$(grep -c "/dispatches" "$LOG/gh")',
      '[ "$FAIL" != gh ] || { echo "gh: Forbidden (HTTP 403)" >&2; exit 1; }',
      '[ "$FAIL" != "gh later" ] || [ "$asked" = 1 ] || { echo "gh: Bad Gateway (HTTP 502)" >&2; exit 1; }',
      'export GITHUB_EVENT_PATH=$LOG/event-$asked R_PARALLELLY_AVAILABLECORES_SYSTEM=$PROCESSORS',
      'cat >"$GITHUB_EVENT_PATH"',
      'run=$LOG/run-$((100 + asked))',
      'mkdir "$run"',
      'for i in $(jq -r ".inputs.request | fromjson | .machines[]" "$GITHUB_EVENT_PATH"); do',
      '  export MACHINE=$asked-$i STATE=$run/$i',
      '  echo busy >"$STATE"',
      '  [ "$FAIL" != queue ] || continue',
      '  [ "$FAIL" != setup ] || { echo failure >"$STATE"; continue; }',
      '  [ "$FAIL" != "no crew" ] || export R_LIBS=$WITHOUT_CREW',
      '  mkdir "$LOG/disk-$MACHINE" && cd "$LOG/disk-$MACHINE"',
      '  nohup bash -c \'bash "$WORKER"; status=$?; echo "status $status"',
      '    [ "$FAIL" != "slow end" ] || sleep 3',
      '    [ $status = 0 ] && echo success >"$STATE" || echo failure >"$STATE"\' >"$LOG/worker-$MACHINE" 2>&1 &',
      'done',
      'echo $((100 + asked))'
    ),
    # Both ends are on this computer, so the port that the other end would open is open already.
    cloudflared = c(
      'if [ "$1" = tunnel ]; then',
      '  echo $$ >>"$LOG/tunnels"',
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
    WITHOUT_CREW = library_without("crew", env),
    FAIL = fail,
    PROCESSORS = processors,
    CREW_GHA_WAIT = "2",
    GITHUB_ACTIONS = "true",
    GITHUB_REPOSITORY = "me/project",
    GITHUB_RUN_ID = "1",
    GITHUB_REF_NAME = "main",
    GITHUB_HEAD_REF = "",
    GITHUB_SHA = "0123abc",
    GITHUB_STEP_SUMMARY = file.path(folder, "page"),
    GH_TOKEN = "not-a-token",
    .local_envir = env
  )
  # What was sent to GitHub, one element for each request
  requests <- function() {
    files <- list.files(folder, "^event-", full.names = TRUE)
    lapply(files, \(file) {
      field <- \(filter) processx::run("jq", c("-r", filter, file))$stdout
      list(
        ref = trimws(field(".ref")),
        sha = trimws(field(".inputs.sha")),
        call = field(".inputs.request | fromjson | .call"),
        machines = as.integer(field(
          ".inputs.request | fromjson | .machines | length"
        ))
      )
    })
  }
  lines <- function(name) {
    file <- file.path(folder, name)
    if (file.exists(file)) readLines(file)
  }
  list(
    folder = folder,
    requests = requests,
    # How many extra runners were asked for
    asked = \() sum(vapply(requests(), \(x) x$machines, 0L)),
    # What the extra runners wrote into their logs
    logs = \() unlist(lapply(list.files(folder, "^worker-"), lines)),
    # The commands that gh got
    commands = \() lines("gh"),
    # What is on the page of the run
    page = \() lines("page"),
    # The processes of the tunnels
    tunnels = \() as.integer(lines("tunnels"))
  )
}

# The path of a library that hides a package as R CMD check does: R finds an empty folder with this
# mark and does not look further. Other variables do not help where the package is in R's own library,
# as at r-universe.
library_without <- function(package, env = parent.frame()) {
  library <- withr::local_tempdir(.local_envir = env)
  hidden <- file.path(library, package)
  dir.create(hidden)
  file.create(file.path(hidden, c("DESCRIPTION", "dummy_for_check")))
  library
}

# Runs tasks and returns where: a data frame with the machine ("" for this one) and the process
run_tasks <- function(controller, n = 16, seconds = 1) {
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

# Gives the controller two tasks at a time until an extra runner has worked on one of them. How long
# that takes depends on the computer.
until_others_work <- function(controller) {
  wait_until(\() {
    any(push_and_collect(controller, 2, seconds = 1)$machine != "")
  })
}

is_running <- function(pid) {
  processx::run("kill", c("-0", pid), error_on_status = FALSE)$status == 0
}

# Runs code in another R process, as a pipeline does, and returns what it writes into the log
log_of <- function(...) {
  script <- withr::local_tempfile(lines = c(...))
  processx::run(
    file.path(R.home("bin"), "Rscript"),
    script,
    stderr_to_stdout = TRUE,
    error_on_status = FALSE
  )$stdout
}

wait_until <- function(happened) {
  for (i in 1:100) {
    if (happened()) {
      return(invisible())
    }
    Sys.sleep(0.2)
  }
  stop("waited too long")
}
