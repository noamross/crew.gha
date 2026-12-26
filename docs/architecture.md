# How crew.gha works

Checked at the first version, 2026-12-25.

## From a waiting task to a runner

1. {targets} gives its tasks to the controller. Several times per second {crew} compares waiting tasks with workers and asks the launcher for more.
2. The launcher (`R/launcher.R`) starts workers on this runner while there is room, up to `local`. For the rest it counts whole runners and writes their number to the input of `helper.sh`.
3. `inst/helper.sh` runs beside the pipeline. For the first request it opens the tunnel, waits until its name is known everywhere, and starts the workflow for extra runners with `gh workflow run`. The request holds the address, the port, the R code that starts a worker, and the number of workers.
4. Each extra runner installs R and the packages and runs `inst/worker.sh`. This counts the processors, opens its end of the tunnel, and starts the workers. They connect to `127.0.0.1` and are ordinary workers of {crew}.
5. A worker stops when it has had nothing to do for `seconds_idle`. When all workers of a runner have stopped, its job ends.

```
runner of the pipeline                          extra runner
  tar_make()
    crew controller, listens on 127.0.0.1         crew workers, connect to 127.0.0.1
      ^      | number of runners                      |
      |      v                                        v
      |   helper.sh -- gh workflow run ------->  worker.sh
      |      |                                        |
      +-- cloudflared  <======= Cloudflare =======> cloudflared
```

## At the end

`terminate()` in the launcher closes the input of `helper.sh`. It then closes the tunnel, waits five seconds, and cancels the runs that it has started. Workers that are connected stop by themselves when the pipeline is gone. Runners that were still installing packages would find nobody, so they are cancelled. `terminate()` waits for this up to 20 seconds, because GitHub stops all processes when the job ends.

If the whole job is cancelled, nobody closes the input. Then the extra runners notice that the connection is lost.

## Faults

| Fault | What happens |
|---|---|
| No tunnel can be opened | after three attempts a warning, then the pipeline goes on with the workers here |
| The tunnel ends later | the next request opens a new one. Tasks of lost workers are repeated |
| GitHub refuses the first request | a warning with its answer, no more requests |
| GitHub refuses a later one | a warning, the next request is made as usual |
| An extra runner vanishes | {crew} gives its tasks to other workers, up to `crashes_max` times |
| A runner starts after the pipeline has ended | it gives up after a minute |

## Where files come from

| Path | Made by | From |
|---|---|---|
| `man/`, `NAMESPACE` | `devtools::document()` | comments in `R/` |
| `.github/workflows/` in a user's project | `use_crew_gha()` | `inst/workflows/` |
| version and checksums in `inst/cloudflared.sh` | by hand | the [releases of cloudflared](https://github.com/cloudflare/cloudflared/releases) |
