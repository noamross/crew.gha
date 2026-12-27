# Decisions

`agreed`: the maintainer decided it. `proposed`: made while writing, not confirmed yet. The research behind them is in [r-cloud-pipelines](https://github.com/noamross/r-cloud-pipelines/blob/main/bench/runners/findings.md).

| Date | Decision | Status | Where / by |
|---|---|---|---|
| 2026-12-25 | The package is a launcher for {crew}, with one R6 class. It replaces a stand-in for the `sbatch` of Slurm. | agreed | maintainer, `R/launcher.R` |
| 2026-12-25 | Cloudflare's quick tunnel is the default, Tailscale an option. | agreed | maintainer |
| 2026-12-25 | The number of workers follows the processors of each machine, which are counted while it runs. The pipeline cannot look at a runner that has not started, so it supposes that the extra ones have as many as its own. If one has fewer, it starts fewer workers. If the number differs, its log names the right value. | detecting agreed, details proposed | maintainer, `inst/worker.sh` |
| 2026-12-25 | {parallelly} counts processors. It respects the limits of containers, `parallel::detectCores()` does not. | proposed | `R/crew_controller_gha.R` |
| 2026-12-25 | {crew} is asked for whole runners. Otherwise it would count on workers that a runner brings but nobody asked for, or wait for some that never come. | proposed | `launch()` in `R/launcher.R` |
| 2026-12-25 | One process in bash beside the pipeline opens the tunnel and asks GitHub. {crew} does not wait for it, and it needs no R package. | proposed | `inst/helper.sh` |
| 2026-12-25 | An extra runner works through an action in this repository, not through a reusable workflow. GitHub prints the inputs of a reusable workflow, and the address of the tunnel is one. | superseded | see the row of 2026-12-26 about the last step |
| 2026-12-25 | The address is treated as a password. Traffic is encrypted, but a stranger who knows the address could join and would be given tasks. | proposed | `open_tunnel()`, `inst/worker.sh` |
| 2026-12-25 | Without a tunnel, or if GitHub refuses, the pipeline goes on with the workers that it has, and a warning says why. | proposed | `inst/helper.sh` |
| 2026-12-25 | At the end, runners that still install packages are cancelled. The others notice that the pipeline is gone. | proposed | end of `inst/helper.sh` |
| 2026-12-25 | With files on the runner of the pipeline, `storage = "main"` and `retrieval = "main"` are required, and the controller stops without them. | proposed | `check_storage()` |
| 2026-12-25 | A tunnel whose name does not work after 30 s is replaced, twice at most. Of 12 names that were asked for from a Mac, 10 worked within 5 s and two after 13 s. In one of the first five runs on GitHub 30 s were not enough. | proposed | `open_tunnel()` in `inst/helper.sh` |
| 2026-12-25 | Extra runners end without an error when the pipeline is gone while they work. Those of which no worker could do anything end with an error, because `helper.sh` has to notice them. | proposed | `inst/worker.sh` |
| 2026-12-25 | Before `helper.sh` asks for more runners, it asks GitHub what has become of the earlier ones. {crew} gives up workers after `seconds_launch`, but runners that wait or install packages still come. With the defaults, that could have started about 330 runners in one long pipeline. | proposed | `look()` in `inst/helper.sh` |
| 2026-12-25 | After failures in a row the time between two requests doubles, from 6 minutes on. Stopping for good would leave a long pipeline alone after a short fault of GitHub. | proposed | `failed()` in `inst/helper.sh` |
| 2026-12-25 | There are never more workers than `workers`. As only whole runners are added, there can be fewer. If less than one runner is allowed, one with fewer workers comes. | proposed | `R/crew_controller_gha.R` |
| 2026-12-25 | Extra runners check out the commit of the pipeline, not the newest one of the branch. Otherwise a push during a long pipeline would mix data and packages of two versions. | proposed | `ask()` in `inst/helper.sh`, input `sha` of the workflow |
| 2026-12-25 | The workflow is started through GitHub's interface with `return_run_details`. `gh workflow run` prints the number of the run only in new versions. | proposed | `ask()` in `inst/helper.sh` |
| 2026-12-25 | The log of the pipeline does not contain the address at all, not even as a mask. In output that somebody redirects into a file, a mask would show it. | proposed | `open_tunnel()` in `inst/helper.sh` |
| 2026-12-25 | Tasks do not wait for extra runners while there is room on this one, although {crew} counts on them already. | proposed | `scale()` in `R/launcher.R` |
| 2026-12-25 | For targets that write files, the docs recommend `deployment = "main"`. The package cannot see which targets do so before they fail. | proposed | README, help page |
| 2026-12-26 | The written workflow has the `concurrency` group `targets-<branch>`, as the template and the skill of r-cloud-pipelines. Two workflows for one pipeline then wait for each other. | proposed | `inst/workflows/pipeline.yml` |
| 2026-12-26 | The last step of the workflow for extra runners runs `worker.sh` of the installed package. It replaces the action in this repository: the pipeline and the extra runners have one version, and users have nothing to pin. The step prints only its command, and the request comes from the event file, so the address of the tunnel stays out of the log. Only the last line that R writes counts, because the `.Rprofile` of a project may print something. | proposed; tried on GitHub, see `architecture.md` | `inst/workflows/crew-worker.yml` |

## Open questions

| Raised | Question | Options | Evidence | Owner |
|---|---|---|---|---|
| 2026-12-25 | Does Tailscale work on GitHub? | test it with an account, see [issue 16 of r-cloud-pipelines](https://github.com/noamross/r-cloud-pipelines/issues/16) | only the code is there, no run yet. README and NEWS say so | maintainer: needs an account and an OAuth client |
| 2026-12-25 | Extra runners with macOS or Windows? | download `cloudflared` for them as well; say in the README to install it before, as now | not tested. Windows also needs another way to start the scripts | when somebody needs it |
| 2026-12-25 | A summary on the page of the run: which runner did what, failed targets, links? | an own function; leave it to the pipeline | `.github/live/report.R` does it for the tests | later |
| 2026-12-25 | Which number of processors should the first request suppose, when `runner` has another size than the pipeline's? | a table of GitHub's labels; the user sets `processes`, as now | GitHub changes the sizes from time to time | later |
| 2026-12-27 | Does it work in private repositories and in runs for pull requests? | one test each; only the note in NEWS, as now for private repositories | not tried. Runners of private repositories have two processors, not four. For a pull request from a fork, GitHub gives a token that can only read, so it cannot start runners there | when somebody needs it |
