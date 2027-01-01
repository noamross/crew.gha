# crew.gha

Lets a pipeline in GitHub Actions use several runners. The job that runs the pipeline works on its tasks itself, starts more runners while others wait, and gives them back when there is nothing left to do. It is a plugin for [crew](https://wlandau.github.io/crew/), made for [targets](https://docs.ropensci.org/targets/).

- **Nothing to set up:** no server, no account, no cluster. Two workflow files are enough.
- **Only as many runners as needed.** If all targets are up to date, no extra runner starts.
- **The same code works everywhere.** On your computer you get local workers.
- **If something fails, the pipeline goes on.** Without a connection it uses the workers that it has. When a runner vanishes, crew repeats its tasks elsewhere. Runners that fail again and again are asked for less and less often.

The package is new and may still change.

## Install

```r
pak::pak("noamross/crew.gha")
# already built, from r-universe:
# install.packages("crew.gha", repos = c("https://noamross.r-universe.dev", getOption("repos")))
# pak also installs what targets needs on Linux; with install.packages() first: apt-get install libglpk40
```

## Use with targets

1. In your project, run `crew.gha::use_crew_gha()`. It writes `.github/workflows/pipeline.yml` and `crew-worker.yml`. The first one runs `targets::tar_make()` and keeps the results for the next run. Commit both to the default branch: GitHub starts a workflow only if its file is there.

2. Set the controller:

   ```r
   # _targets.R
   library(targets)
   tar_option_set(
     controller = crew.gha::crew_controller_gha(workers = 16),
     storage = "main",
     retrieval = "main"
   )
   # your targets follow, in a list as usual
   ```

3. List the packages of your pipeline, targets and crew.gha among them, in one of these files and commit it. All runners install the packages from there.

   - `rproj.lock`: `rig proj init`, then `rig proj add targets noamross/crew.gha`. Commit `rproj.toml` too.
   - `renv.lock`: as `renv::snapshot()` writes it
   - `DESCRIPTION`, with at least these lines:

     ```
     Package: pipeline
     Version: 0.0.1
     Imports: crew.gha, targets
     Remotes: noamross/crew.gha
     ```

4. Start the workflow "Pipeline" on the page "Actions" of your repository.

`workers` is the largest number at once, on all runners together. The runner of the pipeline and each extra one get one worker per processor. The arguments `local` and `processes` change that.

**Give targets that write files, also reports, `deployment = "main"`:**

```r
tar_target(plot, save_plot(data), format = "file", deployment = "main")
```

They then run on the runner of the pipeline. Every extra runner has a disk of its own with the files of your repository, so a file that a target writes elsewhere is lost, and `tar_make()` stops after a minute with "does not exist or has incorrect hash". The same is true for targets that read files which other targets made. Targets that only name a file of your repository need nothing.

## When does it pay?

An extra runner needs some time before its first task: it starts, installs R and your packages, and connects. So it helps pipelines with many tasks that take longer than a few minutes in total. [Measurements](https://noamross.github.io/r-cloud-pipelines/pipelines/several.html) show times and costs. Extra runners are free in public repositories. In private ones GitHub bills each by the minute.

## Large results

Every result travels through the runner of the pipeline. With a store that all runners can reach, workers write and read results by themselves. [tarchive](https://github.com/noamross/tarchive) has such stores, for example in the cache of GitHub Actions:

```r
tar_option_set(
  controller = crew.gha::crew_controller_gha(workers = 16),
  repository = tarchive::tar_cas_layered(
    tarchive::cas_local("~/targets-cas"), # outside _targets/, which the workflow keeps as a whole
    tarchive::cas_actions_cache(),
    upload = "now" # other runners need the results at once
  ),
  storage = "worker",
  retrieval = "worker"
)
```

Both workflows then need the step that passes on the token of the cache, see [In GitHub Actions](https://github.com/noamross/tarchive#in-github-actions). In a test with 48 results of 10 MB this made little difference: 107 s with such a store, 112 s without.

## How the runners find each other

| `connect =` | Needs | Good to know |
|---|---|---|
| `"cloudflare"` (default) | nothing | A free [quick tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/), without any guarantee. |
| `"tailscale"` | an account and two secrets | A private network. Not tested on GitHub yet. |

For Tailscale, run `use_crew_gha("tailscale")` and set `crew_controller_gha(connect = "tailscale")`. The secrets `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_SECRET` of your repository hold an OAuth client that may use the tag `tag:ci`.

All traffic is encrypted from one R process to the other, also inside the tunnel. The address of the tunnel is random and does not appear in the logs. A stranger who got hold of it could join while the pipeline runs, and would be given tasks. **Do not use the tunnel of Cloudflare for confidential data.**

## Limits

- Only Linux runners are tested. On macOS and Windows, install `cloudflared` first. The runner of the pipeline needs `gh`, `jq` and `curl`, which GitHub's own ones have.
- GitHub limits how many jobs [run at once](https://docs.github.com/en/actions/reference/limits#job-concurrency-limits-for-github-hosted-runners) and how long a job may take: 6 hours.
- Environment variables and secrets of the step that runs the pipeline are not on the extra runners, and neither are system tools that you install in further steps. Put what tasks need into `crew-worker.yml` too, for example `env:` under its last step.
- Two workflows that build the same pipeline need the same `concurrency` group. Otherwise both can run at once, and the results of one are lost.
- The job that runs the pipeline needs `permissions: actions: write`, and its step needs `GH_TOKEN`. The workflow that `use_crew_gha()` writes has both.

## License

[MIT](LICENSE.md)
