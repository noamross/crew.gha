# messages say what comes next

    Code
      use_crew_gha()
    Message
      v Wrote './.github/workflows/pipeline.yml' and './.github/workflows/crew-worker.yml'.
      i Set `controller = crew.gha::crew_controller_gha(workers = 16)`, `storage = "main"` and `retrieval = "main"` in `tar_option_set()`.
      i Commit both files to the default branch, then start the workflow "Pipeline" on GitHub.

---

    Code
      use_crew_gha()
    Condition
      Error in `use_crew_gha()`:
      ! './.github/workflows/pipeline.yml' and './.github/workflows/crew-worker.yml' exist already.
      i Set `overwrite = TRUE` to replace what is there.

