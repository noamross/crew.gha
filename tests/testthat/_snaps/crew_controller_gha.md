# messages say what is missing

    Code
      controller <- crew_controller_gha(4, local = 2)
    Condition
      Warning:
      No extra runners will be added: the step has no `GH_TOKEN`, see `?crew.gha::crew_controller_gha()`.

---

    Code
      crew_controller_gha(workers = 0)
    Condition
      Error in `crew_controller_gha()`:
      ! `workers` must be a whole number, 1 or more.

---

    Code
      crew_controller_gha(connect = "pigeon")
    Condition
      Error in `crew_controller_gha()`:
      ! `connect` must be one of "cloudflare" or "tailscale", not "pigeon".

