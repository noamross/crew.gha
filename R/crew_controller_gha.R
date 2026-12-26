#' A crew controller that adds GitHub runners while tasks wait
#'
#' In a job of GitHub Actions, tasks run on this runner first. If more are
#' waiting, the controller starts further runners, up to `workers`. They stop
#' when they have had nothing to do for `seconds_idle`. On any other computer
#' you get [crew::crew_controller_local()] with `local` workers, so the same
#' code works everywhere.
#'
#' The extra runners run a workflow of your repository. [use_crew_gha()] writes
#' it, together with one for the pipeline. The step that runs your code needs
#' `permissions: actions: write` and `env: GH_TOKEN: ${{ github.token }}`.
#'
#' @section How runners connect:
#' * `"cloudflare"` opens a free tunnel of Cloudflare. It needs no account and
#'   comes without any guarantee. Traffic is encrypted from end to end. The
#'   address of the tunnel is random and masked in the logs, but whoever knows
#'   it can try to connect. Do not use it for confidential data.
#' * `"tailscale"` uses a private network of Tailscale, which this runner and
#'   the extra ones must have joined before, for example with
#'   `tailscale/github-action`.
#'
#' If no connection can be made, the pipeline goes on with the workers of this
#' runner.
#'
#' @section With targets:
#' Results come back to this runner, so set
#' `tar_option_set(storage = "main", retrieval = "main")`. The exception is a
#' store that all runners can reach, such as those of the package \pkg{tarchive}.
#'
#' @param workers Largest number of workers at once, on all runners together.
#' @param local How many of them run on this machine. `NULL` means one per
#'   processor.
#' @param processes Workers on each extra runner. `NULL` means one per
#'   processor. The pipeline cannot look at the extra runners before they
#'   start, so it supposes that they have as many processors as its own. Each of
#'   them counts again when it starts. If it has fewer, it starts fewer workers.
#'   If the number differs, its log has a warning with the right one.
#'   GitHub has a
#'   [list of sizes](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).
#' @param runner Label of the extra runners.
#' @param connect How the extra runners reach this one, see below.
#' @param workflow File name of the workflow for the extra runners.
#' @param seconds_idle Seconds without a task after which a worker stops.
#' @param seconds_launch Seconds that a worker may take to connect. An extra
#'   runner has to install R and your packages first.
#' @param ... More arguments of [crew::crew_controller()], for example
#'   `crashes_max`.
#' @returns A controller of \pkg{crew}.
#' @export
#' @examples
#' controller <- crew_controller_gha(workers = 16, local = 2)
#'
#' # In _targets.R:
#' # tar_option_set(
#' #   controller = crew.gha::crew_controller_gha(workers = 16),
#' #   storage = "main",
#' #   retrieval = "main"
#' # )
crew_controller_gha <- function(
  workers = 16L,
  local = NULL,
  processes = NULL,
  runner = "ubuntu-latest",
  connect = c("cloudflare", "tailscale"),
  workflow = "crew-worker.yml",
  seconds_idle = 60,
  seconds_launch = 180,
  ...
) {
  connect <- rlang::arg_match(connect)
  given <- !is.null(processes)
  processors <- parallelly::availableCores()
  local <- local %||% processors
  processes <- processes %||% processors
  check_count(workers)
  check_count(local)
  check_count(processes)
  local <- min(local, workers)
  if (workers <= local || !can_add_runners()) {
    return(crew::crew_controller_local(
      workers = local,
      seconds_idle = seconds_idle,
      ...
    ))
  }
  tls <- crew::crew_tls(mode = "automatic")
  crew::crew_controller(
    client = crew::crew_client(
      host = if (connect == "tailscale") tailscale_address() else "127.0.0.1",
      tls = tls
    ),
    launcher = class_launcher$new(
      workers = as.integer(workers),
      seconds_interval = 0.25,
      seconds_timeout = 60,
      seconds_launch = seconds_launch,
      seconds_idle = seconds_idle,
      seconds_wall = Inf,
      tasks_max = Inf,
      tasks_timers = 0L,
      tls = tls,
      r_arguments = c("--no-save", "--no-restore"),
      options_metrics = crew::crew_options_metrics(),
      options_local = crew::crew_options_local(),
      runners = list(
        local = as.integer(local),
        processes = as.integer(processes),
        given = given,
        label = runner,
        connect = connect,
        workflow = workflow
      )
    ),
    ...
  )
}

can_add_runners <- function() {
  if (Sys.getenv("GITHUB_ACTIONS") != "true") {
    return(FALSE)
  }
  token <- nzchar(Sys.getenv("GH_TOKEN"))
  if (!token) {
    cli::cli_warn(
      "No extra runners will be added: the step has no {.envvar GH_TOKEN}, see {.help crew.gha::crew_controller_gha}."
    )
  }
  token
}

tailscale_address <- function() {
  answer <- processx::run("tailscale", c("ip", "-4"), error_on_status = FALSE)
  if (answer$status != 0) {
    cli::cli_abort(
      "This runner has not joined a Tailscale network: {answer$stderr}"
    )
  }
  strsplit(answer$stdout, "\n")[[1]][[1]]
}

check_count <- function(
  x,
  arg = rlang::caller_arg(x),
  call = rlang::caller_env()
) {
  if (!rlang::is_bare_numeric(x, 1) || is.na(x) || x < 1 || x != round(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be a whole number, 1 or more.",
      call = call
    )
  }
}
