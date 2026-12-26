#!/usr/bin/env bash
# Runs beside the pipeline. Opens the way for extra runners and asks GitHub for them.
# Reads one number per line from standard input: how many runners to add. Ends when the input ends.
#   CALL                 R code that starts one worker, which connects to PORT
#   CONNECT              cloudflare or tailscale
#   RUNNER, PROCESSES    label of the extra runners, workers on each
#   GIVEN                TRUE if the user chose PROCESSES, FALSE if it is the number of processors here
#   WORKFLOW             the workflow that they run
set -euo pipefail
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
tunnel=''
runs=()
wait=${CREW_GHA_WAIT:-30} # seconds for each step of opening the tunnel
gh=$(command -v gh)
# shellcheck source=inst/cloudflared.sh
source "$(dirname "$0")/cloudflared.sh"

# Repeats a command until it works, the time is over, or the tunnel has ended
within() {
  local end=$((SECONDS + $1))
  until "${@:2}"; do
    if [ $SECONDS -ge $end ] || ! kill -0 "$tunnel" 2>/dev/null; then return 1; fi
    sleep 0.2
  done
}

# Names of tunnels have hyphens. In messages about faults, the log also names api.trycloudflare.com.
find_address() {
  address=$(grep -aoE '[a-z0-9]+(-[a-z0-9]+)+\.trycloudflare\.com' "$log" | head -1)
  [ -n "$address" ]
}
# Not with the resolver of the runner: it remembers for a minute that a name does not exist yet.
name_works() {
  curl -fsS -m 5 -H 'accept: application/dns-json' \
    "https://cloudflare-dns.com/dns-query?name=$address&type=A" 2>/dev/null | jq -e .Answer >/dev/null
}

# Some names do not work for a long time. Then another tunnel gets another name.
open_tunnel() {
  install_cloudflared "$folder" || return 1
  for _ in 1 2 3; do
    log=$(mktemp "$folder/log-XXXXXX") # of its own, because a tunnel still writes while it ends
    cloudflared tunnel --no-autoupdate --url "tcp://127.0.0.1:$PORT" >"$log" 2>&1 &
    tunnel=$!
    # Whoever knows the address can try to connect, so it must not appear in the log.
    if within "$wait" find_address && echo "::add-mask::$address" && within "$wait" name_works; then return 0; fi
    kill "$tunnel" 2>/dev/null || sleep $((wait / 6)) # Cloudflare refused it, perhaps not for long
  done
  return 1
}

ask() {
  local request
  request=$(jq -nc --arg call "$CALL" --arg address "$address" --arg port "$PORT" --arg runner "$RUNNER" \
    --arg processes "$PROCESSES" --arg given "$GIVEN" --argjson count "$1" \
    '$ARGS.named | del(.count) + {machines: [range(1; $count + 1)]}')
  jq -n --arg request "$request" --arg parent "$GITHUB_RUN_ID" '$ARGS.named' |
    "$gh" workflow run "$WORKFLOW" --repo "$GITHUB_REPOSITORY" --ref "${GITHUB_HEAD_REF:-$GITHUB_REF_NAME}" --json
}

address=''
[ "$CONNECT" = tailscale ] || open_tunnel || {
  echo "::warning::crew.gha: no tunnel could be opened, so the pipeline goes on without extra runners."
  exit 1
}
while read -r count; do
  if [ "$CONNECT" = cloudflare ] && ! kill -0 "$tunnel" 2>/dev/null; then
    echo "::warning::crew.gha: the tunnel has ended, so a new one is opened."
    open_tunnel || continue
  fi
  if answer=$(ask "$count" 2>&1); then
    url=$(grep -oE 'https://[^ ]+/runs/[0-9]+' <<<"$answer" | head -1)
    echo "crew.gha: asked GitHub for $count more $RUNNER${url:+: $url}"
    echo "- [$count more $RUNNER]($url)" >>"${GITHUB_STEP_SUMMARY:-/dev/null}" # on the page of the run
    runs+=("${url##*/}")
  else
    echo "::warning::crew.gha: GitHub did not start $WORKFLOW. The pipeline goes on with the runners that it has. ${answer//$'\n'/ }"
    # Without any extra runner so far, the reason will hardly go away by itself.
    [ ${#runs[@]} -gt 0 ] || break
  fi
done

# The pipeline is done. Runners that work have lost their connection and stop by themselves. Those
# that are still being set up are not needed any more.
exec >/dev/null 2>&1
[ -z "$tunnel" ] || kill "$tunnel" || true
sleep "${CREW_GHA_WAIT:-5}"
for run in "${runs[@]+"${runs[@]}"}"; do [ -z "$run" ] || "$gh" run cancel "$run" --repo "$GITHUB_REPOSITORY" || true; done
