# crew.gha 0.1.0

First release.

* `crew_controller_gha()` is a {crew} controller for {targets} and other users of {crew}. In GitHub Actions it starts more runners while tasks wait, and on other computers it starts local workers.
* `use_crew_gha()` writes the two workflows that are needed.
* Runners connect through a quick tunnel of Cloudflare or through Tailscale.
* Needs R 4.1 or later, and Linux runners.
* Not tested: Tailscale on GitHub, macOS and Windows as extra runners, private repositories.
