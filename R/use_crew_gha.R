#' Add the workflows for a pipeline on several runners
#'
#' Writes two files into `.github/workflows/`: `pipeline.yml` runs
#' `targets::tar_make()` and keeps the results between runs, and
#' `crew-worker.yml` is what the extra runners do. Both are yours to change.
#'
#' GitHub starts `crew-worker.yml` only when it is on the default branch. Both
#' workflows install the packages from `rproj.lock`, `renv.lock` or
#' `DESCRIPTION`, so \pkg{crew.gha} has to be among them.
#'
#' @param connect `"tailscale"` adds the step that joins a Tailscale network.
#'   It needs the secrets `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_SECRET` in your
#'   repository.
#' @param path Folder of the project.
#' @param overwrite Replace files that exist?
#' @returns The paths of the files, invisibly.
#' @export
#' @examples
#' project <- tempfile()
#' dir.create(project)
#' use_crew_gha(path = project)
use_crew_gha <- function(
  connect = c("cloudflare", "tailscale"),
  path = ".",
  overwrite = FALSE
) {
  connect <- rlang::arg_match(connect)
  names <- c("pipeline.yml", "crew-worker.yml")
  folder <- file.path(path, ".github", "workflows")
  files <- file.path(folder, names)
  there <- files[file.exists(files)]
  if (!overwrite && length(there) > 0) {
    cli::cli_abort(c(
      "{.file {there}} {?exists/exist} already.",
      i = "Set {.code overwrite = TRUE} to replace what is there."
    ))
  }
  dir.create(folder, showWarnings = FALSE, recursive = TRUE)
  for (i in seq_along(names)) {
    template <- system.file(
      "workflows",
      names[[i]],
      package = "crew.gha",
      mustWork = TRUE
    )
    lines <- readLines(template)
    only <- grepl(" # tailscale$", lines)
    lines <- if (connect == "tailscale") {
      sub(" # tailscale$", "", lines)
    } else {
      lines[!only]
    }
    writeLines(lines, files[[i]])
  }
  cli::cli_inform(c(
    v = "Wrote {.file {files}}.",
    i = "Set {.code controller = crew.gha::crew_controller_gha(workers = 16)}, {.code storage = \"main\"} and {.code retrieval = \"main\"} in {.fn tar_option_set}.",
    i = "Commit both files to the default branch, then start the workflow {.val Pipeline} on GitHub."
  ))
  invisible(files)
}
