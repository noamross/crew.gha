# How crew.gha works

Checked at the first version, 2026-12-25.

## From a waiting task to a runner

1. {targets} gives its tasks to the controller. Several times per second {crew} compares waiting tasks with workers and asks the launcher for more.
2. The launcher (`R/launcher.R`) starts workers on this runner while there is room, up to `local`. For the rest it counts whole runners and writes their number to the input of `helper.sh`.
3. `inst/helper.sh` runs beside the pipeline. For the first request it opens the tunnel, waits until its name is known everywhere, and starts the workflow for extra runners. The request holds the address, the port, the R code that starts a worker, the number of workers, and the commit that is checked out here. GitHub answers with the number of the new run.
4. Each extra runner checks out the same commit, installs R and the packages, crew.gha among them, and runs the `worker.sh` of that installed package. This counts the processors, opens its end of the tunnel, and starts the workers. They connect to `127.0.0.1` and are ordinary workers of {crew}.
5. A worker stops when it has had nothing to do for `seconds_idle`. When all workers of a runner have stopped, its job ends.

```
runner of the pipeline                          extra runner
  tar_make()
    crew controller, listens on 127.0.0.1         crew workers, connect to 127.0.0.1
      ^      | number of runners                      |
      |      v                                        v
      |   helper.sh -- starts the workflow --->  worker.sh
      |      |                                        |
      +-- cloudflared  <======= Cloudflare =======> cloudflared
```

## How many runners

{crew} compares tasks with workers, and also counts on workers that it has started but that have not connected yet. After `seconds_launch` it gives them up and asks for others. An extra runner can take longer than that: it waits for a free machine, or installs many packages. Three rules keep the numbers right:

- **`helper.sh` asks GitHub first** what has become of the runners that it has started (`look()`). It never asks for more than there may be at once, less those that have not finished. GitHub needs a moment to notice that a runner has ended, so it looks again for up to a minute and a half before it turns a request down (`find_room()`).
- **If all runners of a request ended with an error,** something is wrong that will perhaps stay so. The next request is made as usual, then the wait doubles with every failure, beginning with 6 minutes. The same counts if no tunnel opens or GitHub refuses. A runner ends with an error if none of its workers could do any work. That is how `helper.sh` notices.
- **Tasks do not wait for runners that are on their way** while there is room on this one (`scale()` in `R/launcher.R`).

## At the end

`terminate()` in the launcher creates a file that tells `helper.sh` to leave what it is doing, and closes its input. It then closes the tunnel, waits five seconds, and cancels the runs that it has started. Workers that are connected stop by themselves when the pipeline is gone. Runners that were still installing packages would find nobody, so they are cancelled. `terminate()` waits for this up to 20 seconds, because GitHub stops all processes when the job ends.

If the whole job is cancelled, nobody closes the input. Then the extra runners notice that the connection is lost.

## Faults

| Fault | What happens |
|---|---|
| No tunnel can be opened | after three attempts a warning, and the pipeline goes on with the workers here. A later request tries again |
| The tunnel ends later | the next request opens a new one. Tasks of lost workers are repeated |
| GitHub refuses a request | a warning with its answer. Later requests wait longer and longer |
| Extra runners wait for a free machine, or take long to install packages | nothing, they are not asked for twice |
| Extra runners fail while they are set up, or reach nobody | a warning with a link to them, a new tunnel, and longer and longer waits |
| An extra runner vanishes | {crew} gives its tasks to other workers, up to `crashes_max` times |
| A runner starts after the pipeline has ended | it gives up after a minute and ends with an error. Normally it is cancelled before |
| The pipeline is cancelled or reaches its time limit | busy workers end at once, and the runs of the extra runners stay green |

## Live tests

48 tasks of 20 s on runners of GitHub with 4 processors, 2026-12-25. "Built" counts all targets of the run: the tasks, their input and the pattern as a whole. Seconds count from the start of the first task to the end of the last one. `.github/live/report.R` makes these numbers, the links lead to the logs.

| Case | Run | Built | Skipped | Seconds | What happened |
|---|---|---|---|---|---|
| one runner | [51888829668](https://github.com/noamross/crew.gha/actions/runs/51888829668) | 50 | 0 | 242 | |
| on demand | [51888495982](https://github.com/noamross/crew.gha/actions/runs/51888495982) | 50 | 0 | 98 | three more runners, their first tasks after 35 to 44 s |
| nothing to update | [51891300659](https://github.com/noamross/crew.gha/actions/runs/51891300659) | 0 | 50 | | no extra runner |
| extra runners cancelled | [51888829504](https://github.com/noamross/crew.gha/actions/runs/51888829504) | 50 | 0 | 130 | three new ones two seconds later |
| cancelled | [51892620434](https://github.com/noamross/crew.gha/actions/runs/51892620434) | 21 | 0 | 61 | store saved |
| continued | [51892824244](https://github.com/noamross/crew.gha/actions/runs/51892824244) | 33 | 17 | 73 | four tasks again that had ended in the last second |
| time limit of 1 minute | [51888829543](https://github.com/noamross/crew.gha/actions/runs/51888829543) | 25 | 0 | 69 | store saved |
| continued | [51891300603](https://github.com/noamross/crew.gha/actions/runs/51891300603) | 25 | 25 | 60 | |
| 10 MB per result | [51891300599](https://github.com/noamross/crew.gha/actions/runs/51891300599) | 50 | 0 | 112 | |
| the same, workers use a common store | [51892620476](https://github.com/noamross/crew.gha/actions/runs/51892620476) | 99 | 0 | 107 | 48 more targets read the results, 16 of them on another runner |
| runners with 1 processor | [51891300575](https://github.com/noamross/crew.gha/actions/runs/51891300575) | 50 | 0 | 170 | one worker each, and a warning that names the right number |

After these runs a review led to the rules in "How many runners". With the new scripts, commit `05bd3d4`:

| Case | Run | Built | Skipped | Seconds | What happened |
|---|---|---|---|---|---|
| on demand | [51897121423](https://github.com/noamross/crew.gha/actions/runs/51897121423) | 50 | 0 | 94 | three more runners, their first tasks after 31 to 36 s |
| cancelled | [51897121442](https://github.com/noamross/crew.gha/actions/runs/51897121442) | 25 | 0 | 81 | store saved |
| continued | [51897365302](https://github.com/noamross/crew.gha/actions/runs/51897365302) | 28 | 22 | 74 | |
| extra runners cancelled | [51897121462](https://github.com/noamross/crew.gha/actions/runs/51897121462) | 50 | 0 | 182 | no new runners: GitHub still counted those that were just ending. `find_room()` repairs that |
| the same, commit `4c2bf0a` | [51899512596](https://github.com/noamross/crew.gha/actions/runs/51899512596) | 50 | 0 | 133 | three new ones, their first tasks 38 s after the loss |

Before 0.1.0 was released, 2026-12-27, with an extra runner that runs the script of the installed package, commit `cae034d`:

| Case | Run | Built | Skipped | Seconds | What happened |
|---|---|---|---|---|---|
| on demand | [52115082087](https://github.com/noamross/crew.gha/actions/runs/52115082087) | 50 | 0 | 117 | three more runners, their first tasks after 57 to 59 s |
| extra runners cancelled | [52115444983](https://github.com/noamross/crew.gha/actions/runs/52115444983) | 50 | 0 | 129 | three new ones, their first tasks about 36 s after the loss |
| cancelled | [52115082206](https://github.com/noamross/crew.gha/actions/runs/52115082206) | 29 | 0 | 81 | store saved with the 17 targets that had ended by then. The pipeline lived on for some seconds and ended 12 more |
| continued | [52115368721](https://github.com/noamross/crew.gha/actions/runs/52115368721) | 33 | 17 | 100 | |

The address of the tunnel was in none of the logs. In [one run](https://github.com/noamross/crew.gha/actions/runs/51888829615) the name of the first tunnel did not work within 30 s, and the second attempt failed because of a fault that is repaired since.

## Where files come from

| Path | Made by | From |
|---|---|---|
| `man/`, `NAMESPACE` | `devtools::document()` | comments in `R/` |
| `.github/workflows/` in a user's project | `use_crew_gha()` | `inst/workflows/` |
| version and checksums in `inst/cloudflared.sh` | by hand | the [releases of cloudflared](https://github.com/cloudflare/cloudflared/releases) |
