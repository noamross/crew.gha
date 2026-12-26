#!/usr/bin/env bash
# Starts the workers that helper.sh asked for. ../worker/action.yml runs it on an extra runner. The
# request is an input of the workflow.
set -uo pipefail
request=$(jq -r .inputs.request "$GITHUB_EVENT_PATH")
field() { jq -r ".$1" <<<"$request"; }
address=$(field address) port=$(field port) call=$(field call) processes=$(field processes)
# Whoever knows these can try to connect, so they must not appear in the log.
jq -r '.address, .call | select(length > 9) | "::add-mask::\(.)"' <<<"$request"
export OMP_NUM_THREADS=${OMP_NUM_THREADS:-1}
# The tunnel worked before this runner was asked for. So if nobody answers, that run is over.
wait=${CREW_GHA_WAIT:-60}

# The pipeline could only suppose how many processors this runner has.
processors=$(Rscript -e 'cat(parallelly::availableCores())')
if [ "$(field given)" = FALSE ] && [ "$processors" != "$processes" ]; then
  echo "::warning::This runner has $processors processor(s), the one of the pipeline has $processes. Set processes = $processors in crew_controller_gha()."
  [ "$processors" -gt "$processes" ] || processes=$processors
fi
echo "crew.gha: $processes worker(s) on $processors processor(s)"

if [ -n "$address" ]; then
  folder=$(mktemp -d) tunnel=''
  trap 'rm -rf "$folder"; [ -z "$tunnel" ] || kill "$tunnel"' EXIT
  # shellcheck source=inst/cloudflared.sh
  source "$(dirname "$0")/cloudflared.sh"
  install_cloudflared "$folder" || exit 1
  cloudflared access tcp --hostname "$address" --url "127.0.0.1:$port" >"$folder/log" 2>&1 &
  tunnel=$!
  until (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null || [ $SECONDS -gt "$wait" ]; do sleep 0.1; done
fi

work() {
  local end=$((SECONDS + wait)) status
  while true; do
    Rscript --no-save --no-restore -e "$call"
    status=$?
    case $status in
    1) ;; # nobody answers
    143) # crew ends a busy worker like this when it has lost the connection
      echo "crew.gha: the pipeline is gone"
      return 0
      ;;
    *) return $status ;;
    esac
    if [ $SECONDS -ge $end ]; then
      echo "::warning::The run that asked for this runner did not answer."
      return 0
    fi
    sleep 1
  done
}
pids=()
for _ in $(seq "$processes"); do work & pids+=($!); done
wait "${pids[@]}"
