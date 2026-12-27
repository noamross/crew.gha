# crew asks a launcher for `n` more workers. This one starts them on this machine while there is
# room, and then has a helper process ask GitHub for runners. `runners` holds the settings.
#' @importFrom R6 R6Class
class_launcher <- R6Class(
  "crew_class_launcher_gha",
  inherit = crew::crew_class_launcher_local,
  public = list(
    initialize = function(..., runners) {
      super$initialize(...)
      private$.runners <- runners
    },
    # crew also counts on workers that have not connected yet. Extra runners take a while or may not
    # come at all, so tasks do not wait for them while there is room here.
    scale = function(status, throttle = NULL) {
      room <- private$.room()
      age <- \(x) difftime(Sys.time(), x$get_start_time(), units = "secs")
      starting <- sum(vapply(private$.local, age, 0) < 5)
      tasks <- status[["awaiting"]] + status[["executing"]]
      self$launch(min(room, tasks - status[["connections"]] - starting))
      super$scale(status, throttle)
    },
    # A runner brings several workers, so crew must count whole runners.
    launch = function(n = 1L) {
      here <- min(n, private$.room())
      machines <- ceiling((n - here) / private$.runners$processes)
      if (machines > 0 && !private$.can_ask()) {
        machines <- 0
      }
      super$launch(as.integer(here + machines * private$.runners$processes))
    },
    launch_workers = function(call, n) {
      here <- min(n, private$.room())
      started <- replicate(here, self$launch_worker(call), simplify = FALSE)
      private$.local <- c(private$.local, started)
      machines <- (n - here) / private$.runners$processes
      if (machines > 0) {
        private$.ask(call, machines)
      }
      started
    },
    terminate = function() {
      if (!is.null(private$.helper)) {
        # The helper ends when its input does, and the file tells it to leave what it is doing. It
        # cancels runners that are not needed any more, so it must end before the job does.
        file.create(private$.over)
        close(private$.helper$get_input_connection())
        private$.helper$wait(20000)
        private$.helper <- NULL
      }
      super$terminate()
    }
  ),
  private = list(
    .runners = NULL,
    .local = list(),
    .helper = NULL,
    .over = NULL,
    .room = function() {
      private$.local <- Filter(\(x) x$is_alive(), private$.local)
      max(0L, private$.runners$local - length(private$.local))
    },
    .can_ask = function() {
      is.null(private$.helper) || private$.helper$is_alive()
    },
    .ask = function(call, machines) {
      if (is.null(private$.helper)) {
        check_storage()
        private$.over <- tempfile("crew.gha-over-")
        private$.helper <- start_helper(
          call,
          self$url,
          private$.runners,
          private$.over
        )
      }
      private$.helper$write_input(paste0(machines, "\n"))
    }
  )
)

# inst/helper.sh opens the connection and starts the workflow, so that crew does not wait for them.
start_helper <- function(call, url, runners, over) {
  processx::process$new(
    "bash",
    system.file("helper.sh", package = "crew.gha", mustWork = TRUE),
    env = c(
      "current",
      CALL = call,
      PORT = sub(".*:([0-9]+).*", "\\1", url),
      CONNECT = runners$connect,
      RUNNER = runners$label,
      PROCESSES = runners$processes,
      GIVEN = runners$given,
      MOST = runners$most,
      WORKFLOW = runners$workflow,
      OVER = over
    ),
    stdin = "|",
    stdout = "",
    stderr = "2>&1",
    cleanup = FALSE
  )
}

# Files that another runner writes do not appear on this one.
check_storage <- function(call = rlang::caller_env()) {
  if (!isNamespaceLoaded("targets") || !targets::tar_active()) {
    return(invisible())
  }
  option <- targets::tar_option_get
  if (
    identical(option("repository"), "local") &&
      !(option("storage") == "main" && option("retrieval") == "main")
  ) {
    cli::cli_abort(
      c(
        "Workers on other runners cannot use the files of this one.",
        i = "Set {.code tar_option_set(storage = \"main\", retrieval = \"main\")}."
      ),
      call = call
    )
  }
}
