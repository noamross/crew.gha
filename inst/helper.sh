#!/usr/bin/env bash
# Runs beside the pipeline. Opens the way for extra runners and asks GitHub for them.
# Reads one number per line from standard input: how many runners to add. Ends when the input ends.
#   CALL                 R code that starts one worker, which connects to PORT
#   CONNECT              cloudflare or tailscale
#   RUNNER, PROCESSES    label of the extra runners, workers on each
#   GIVEN                TRUE if PROCESSES has to stay, FALSE if it is the number of processors here
#   MOST                 the largest number of extra runners at once
#   WORKFLOW             the workflow that they run
#   OVER                 a file that exists as soon as the pipeline is done
set -uo pipefail # not -e: whatever fails here, the pipeline goes on
folder=$(mktemp -d)
address='' tunnel=''
runs=()                   # "<number of a run> <how many runners>", until GitHub has finished it
next=0 pause=0            # when to ask again after a failure, how long to wait after the next one
unit=${CREW_GHA_WAIT:-30} # seconds for each step of opening the tunnel
trap '[ -z "$tunnel" ] || kill "$tunnel" 2>/dev/null; rm -rf "$folder"' EXIT
# shellcheck source=inst/cloudflared.sh
source "$(dirname "$0")/cloudflared.sh"

# Has the pipeline ended, or its process been killed?
over() { [ -e "$OVER" ] || ! kill -0 "$PPID" 2>/dev/null; }

page_of() { echo "${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/actions/runs/$1"; }

# The reason for one failure may pass, so the next request is made as usual. After each further
# failure in a row the wait doubles.
failed() {
  local more=''
  next=$((SECONDS + pause))
  [ "$pause" -eq 0 ] || more=" No more are asked for in the next $pause seconds."
  pause=$((pause > 0 ? 2 * pause : 12 * unit))
  echo "::warning::crew.gha: $1 The pipeline goes on with the runners that it has.$more"
}

# Repeats a command until it works, the time is over, or nobody needs it any more
within() {
  local end=$((SECONDS + unit))
  until "$@"; do
    if [ $SECONDS -ge $end ] || ! kill -0 "$tunnel" 2>/dev/null || over; then return 1; fi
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

# Some names do not work for a long time. Then another tunnel gets another name. Whoever knows the
# name can try to connect, so it must not appear in any output.
open_tunnel() {
  local log
  install_cloudflared "$folder" || return 1
  for _ in 1 2 3; do
    log=$(mktemp "$folder/log-XXXXXX") # of its own, because a tunnel still writes while it ends
    cloudflared tunnel --no-autoupdate --url "tcp://127.0.0.1:$PORT" >"$log" 2>&1 &
    tunnel=$!
    if within find_address && within name_works; then return 0; fi
    kill "$tunnel" 2>/dev/null || sleep $((unit / 6)) # Cloudflare refused it, perhaps not for long
    ! over || break
  done
  tunnel=''
  return 1
}

# Makes sure that other runners can reach this one
connect() {
  [ "$CONNECT" = cloudflare ] || return 0
  if [ -n "$tunnel" ]; then
    ! kill -0 "$tunnel" 2>/dev/null || return 0
    echo "crew.gha: the tunnel has ended, so a new one is opened"
  fi
  open_tunnel || { over || failed "No tunnel could be opened."; return 1; }
}

# Asks GitHub what has become of the extra runners. Sets `busy`: how many have not finished. A run is
# "failed" if none of its runners did any work.
look() {
  local entry run count state left=() doubt=''
  busy=0
  for entry in ${runs[@]+"${runs[@]}"}; do
    read -r run count <<<"$entry"
    state=$(gh run view "$run" --repo "$GITHUB_REPOSITORY" --json status,jobs --jq "
      if .status == \"completed\" then (if any(.jobs[]; .conclusion != \"failure\") then \"done\" else \"failed\" end)
      elif (.jobs | length) < $count then $count
      else [.jobs[] | select(.status != \"completed\")] | length end") || return 1
    case $state in
    done) pause=0 ;;
    failed)
      failed "The extra runners of $(page_of "$run") ended with an error, see there."
      doubt=TRUE
      ;;
    *) busy=$((busy + state)) left+=("$entry") ;;
    esac
  done
  runs=(${left[@]+"${left[@]}"})
  # The tunnel may have been the reason. As no other runner uses it, take a new one.
  if [ -n "$doubt" ] && [ -n "$tunnel" ] && [ $busy -eq 0 ]; then
    kill "$tunnel" 2>/dev/null
    tunnel=''
  fi
}

# Sets `room`: how many more runners there may be. GitHub needs a moment to notice that a runner has
# ended, so look again a few times before a request is turned down.
find_room() {
  local delay=$((unit / 6 + 1)) end
  while true; do
    look || return 1
    room=$((MOST - busy))
    if [ $room -ge "$count" ] || [ $delay -gt $((2 * unit)) ]; then return 0; fi
    end=$((SECONDS + delay)) delay=$((2 * delay))
    until [ $SECONDS -ge $end ]; do
      ! over || return 0
      sleep 0.5
    done
  done
}

# Starts the workflow for $1 runners and prints the number of its run. They work with the commit that
# is checked out here, also if somebody has pushed another one since.
ask() {
  local request sha
  sha=$(git rev-parse HEAD 2>/dev/null) || sha=$GITHUB_SHA
  request=$(jq -nc --arg call "$CALL" --arg address "$address" --arg port "$PORT" --arg runner "$RUNNER" \
    --arg processes "$PROCESSES" --arg given "$GIVEN" --argjson count "$1" \
    '$ARGS.named | del(.count) + {machines: [range(1; $count + 1)]}')
  jq -n --arg request "$request" --arg parent "$GITHUB_RUN_ID" --arg sha "$sha" \
    --arg ref "${GITHUB_HEAD_REF:-$GITHUB_REF_NAME}" \
    '{ref: $ref, inputs: {request: $request, parent: $parent, sha: $sha}, return_run_details: true}' |
    gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$WORKFLOW/dispatches" --method POST --input - --jq .workflow_run_id
}

while read -r count; do
  ! over || break
  [ $SECONDS -ge $next ] || continue
  if ! find_room; then
    echo "crew.gha: GitHub does not say what has become of the extra runners, so no more are asked for now"
    continue
  fi
  [ $SECONDS -ge $next ] || continue
  # crew asks again for workers that have not connected after a while, but they may still come.
  if [ "$count" -gt "$room" ]; then count=$room; fi
  if [ "$count" -le 0 ]; then
    echo "crew.gha: $busy extra runner(s) wait at GitHub, are being set up or work, so no more are asked for"
    continue
  fi
  connect || continue
  ! over || break
  if answer=$(ask "$count" 2>&1); then
    run=$(grep -xE '[0-9]+' <<<"$answer")
    page=$(page_of "$run")
    echo "crew.gha: asked GitHub for $count more $RUNNER: $page"
    echo "- [$count more $RUNNER]($page)" >>"${GITHUB_STEP_SUMMARY:-/dev/null}" # on the page of the run
    runs+=("${run:-0} $count")
  else
    failed "GitHub did not start $WORKFLOW: ${answer##*$'\n'}."
  fi
done

# The pipeline is done. Runners that work have lost their connection and stop by themselves. Those
# that are still being set up are not needed any more.
exec >/dev/null 2>&1
[ -z "$tunnel" ] || kill "$tunnel"
[ ${#runs[@]} -eq 0 ] || sleep "${CREW_GHA_WAIT:-5}"
for entry in ${runs[@]+"${runs[@]}"}; do gh run cancel "${entry% *}" --repo "$GITHUB_REPOSITORY"; done
