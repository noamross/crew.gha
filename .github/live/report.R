# Which runner did what in this run, as Markdown
library(targets)
progress <- tar_progress()
built <- progress$name[
  startsWith(progress$name, "task_") & progress$progress == "completed"
]
cat(
  "**",
  Sys.getenv("GITHUB_WORKFLOW"),
  ":** ",
  paste(
    names(table(progress$progress)),
    table(progress$progress),
    collapse = ", "
  ),
  "\n\n",
  sep = ""
)
if (length(built) > 0) {
  tasks <- lapply(built, \(name) {
    as.data.frame(tar_read_raw(name)[c("runner", "process", "start", "end")])
  })
  tasks <- do.call(rbind, tasks)
  first <- min(tasks$start)
  cat(
    "From the first task to the last:",
    round(as.numeric(max(tasks$end) - first, units = "secs")),
    "s\n\n"
  )
  cat(
    "| Runner | Workers | Tasks | First one after (s) | Last one done after (s) |\n|---|---|---|---|---|\n"
  )
  for (here in split(tasks, tasks$runner)) {
    seconds <- \(x) round(as.numeric(x - first, units = "secs"))
    cat(
      "|",
      here$runner[[1]],
      "|",
      length(unique(here$process)),
      "|",
      nrow(here),
      "|",
      seconds(min(here$start)),
      "|",
      seconds(max(here$end)),
      "|\n"
    )
  }
}
if (file.exists("lose.log")) {
  cat("\n", readLines("lose.log"), "\n")
}
if (Sys.getenv("STORE") == "true") {
  way <- strsplit(tar_read(read), " -> ")
  cat("\nResults read on another runner than they were made on:", sum(vapply(way, \(x) x[[1]] != x[[2]], NA)), "of", length(way), "\n")
}
