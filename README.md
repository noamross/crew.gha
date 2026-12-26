# crew.gha

Lets a pipeline in GitHub Actions use several runners. The job that runs the pipeline works on its tasks itself, starts more runners while others wait, and gives them back when there is nothing left to do. It is a plugin for [crew](https://wlandau.github.io/crew/), made for [targets](https://docs.ropensci.org/targets/).

- **Nothing to set up:** no server, no account, no cluster. Two workflow files are enough.
- **Only as many runners as needed.** If all targets are up to date, no extra runner starts.
- **The same code works everywhere.** On your computer you get local workers.
- **If something fails, the pipeline goes on:** without a connection with the workers that it has, and when a runner vanishes, crew repeats its tasks elsewhere.

The package is new and may still change.

## Install

```r
pak::pak("noamross/crew.gha")
```

## Use with targets

1. In your project, run `crew.gha::use_crew_gha()`. It writes `.github/workflows/pipeline.yml` and `crew-worker.yml`. Commit both to the default branch: GitHub starts a workflow only if its file is there.

2. Set the controller:

   ```r
   # _targets.R
   library(targets)
   tar_option_set(
     controller = crew.gha::crew_controller_gha(workers = 16),
     storage = "main",
     retrieval = "main"
   )
   ```

3. Add crew.gha and your other packages to `DESCRIPTION`, `renv.lock` or `rproj.lock`. All runners install them from there.

4. Start the workflow "Pipeline" on the page "Actions" of your repository.

`workers` is the largest number at once, on all runners together. The runner of the pipeline and each extra one get one worker per processor. You can set both numbers.

## When does it pay?

An extra runner needs some time before its first task: it starts, installs R and your packages, and connects. So it helps pipelines with many tasks that take longer than a few minutes in total. [Measurements](https://github.com/noamross/r-cloud-pipelines/blob/main/bench/runners/findings.md) show times and costs. Extra runners are free in public repositories. In private ones GitHub bills each by the minute.

Every result travels through the runner of the pipeline. For large results use a store that all runners can reach, such as those of [tarchive](https://github.com/noamross/tarchive). Then the workers can store them by themselves with `storage = "worker"`.

## How the runners find each other

| `connect =` | Needs | Good to know |
|---|---|---|
| `"cloudflare"` (default) | nothing | A free [quick tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/), without any guarantee. |
| `"tailscale"` | an account and two secrets | A private network. Not tested on GitHub yet. |

All traffic is encrypted from one R process to the other, also inside the tunnel. The address of the tunnel is random and does not appear in the logs. A stranger who got hold of it could join while the pipeline runs, and would be given tasks. **Do not use the tunnel of Cloudflare for confidential data.**

## Limits

- The runners need Linux. On others, install `cloudflared` first.
- GitHub limits how many jobs [run at once](https://docs.github.com/en/actions/reference/limits#job-concurrency-limits-for-github-hosted-runners) and how long a job may take: 6 hours.
- The step that runs the pipeline needs `permissions: actions: write` and `GH_TOKEN`. The workflow that `use_crew_gha()` writes has both.

## License

[MIT](LICENSE.md)
