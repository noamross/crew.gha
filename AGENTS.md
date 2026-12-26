# crew.gha

R package: a controller for {crew} that adds GitHub Actions runners while tasks of a pipeline wait.

## Read first

| Task | Read |
|---|---|
| Any change | `docs/decisions.md` |
| How the parts work together, what the live tests showed | `docs/architecture.md` |

## Layout

| Path | What |
|---|---|
| `R/crew_controller_gha.R` | the controller: extra runners in a job of GitHub Actions, local workers elsewhere |
| `R/launcher.R` | the launcher: workers here first, then whole runners |
| `inst/helper.sh` | runs beside the pipeline, opens the tunnel and asks GitHub for runners |
| `inst/worker.sh`, `worker/action.yml` | what an extra runner does |
| `inst/cloudflared.sh` | installs the tunnel program, version and checksums |
| `inst/workflows/`, `R/use_crew_gha.R` | the two workflows for users |
| `tests/testthat/` | one file for each script or R file; GitHub and Cloudflare imitated in `helper-github.R`; messages in `_snaps/` |
| `.github/live/`, `.github/workflows/live.yml`, `crew-worker.yml` | tests on real runners |

## Run

```sh
Rscript -e 'devtools::document()'
R CMD INSTALL . && Rscript -e 'testthat::test_local(".", load_package = "installed")'   # tests start new processes, which need the installed package
shellcheck inst/*.sh .github/live/*.sh && actionlint
air format .
bash .github/live/run.sh -f label=<name>   # one test on GitHub's runners, see "Live tests"
```

## Live tests

`live.yml` runs 48 tasks and says in its summary which runner did what. Runs with the same label continue each other. GitHub starts a workflow only if its file is on `main`; `--ref` says whose version runs.

| Case | `bash .github/live/run.sh` with |
|---|---|
| on demand | `-f label=a` |
| nothing to update, so no extra runner | the same again |
| one runner | `-f label=b -f workers=4` |
| extra runners vanish | `-f label=c -f lose=true` |
| cancelled, then continued | `-f label=d` after `CANCEL_AFTER=100`, then the same again without it |
| time limit, then continued | `-f label=e -f minutes=1`, then the same again |
| 10 MB per result | `-f label=f -f megabytes=10` |
| smaller runners than supposed | `-f label=g -f runner=ubuntu-slim` |
| workers keep and read results by themselves, with tarchive | `-f label=h -f megabytes=10 -f store=true` |

After a change to a script in `inst/`: on demand, vanish, cancelled. The last line of the script's report must say that no log has the address of a tunnel. Several cases can run at the same time, as long as they need no more than 20 runners together.

## Conventions

- The pipeline must finish without extra runners. Every fault there is a warning in the log, never an error.
- The address of the tunnel is a password. It stays out of logs, artifacts, summaries and error messages. Never pass it to a reusable workflow, because GitHub prints the inputs of those.
- Nothing may be left when the pipeline ends: no tunnel, no waiting run.
- The scripts use only what every Linux runner of GitHub has: bash, `curl`, `jq`, `gh`.
- R6 only for the launcher, because {crew} asks for it.

## Keys

Names only: `GH_TOKEN` in the step of the pipeline; `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_SECRET` for Tailscale. Tests use invented ones.

## Standing approvals

| Date | What | Scope |
|---|---|---|
| 2026-12-25 | Commit, push feature branches, open pull requests, run Actions, the first push to `main` | this repository |
