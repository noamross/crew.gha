#!/usr/bin/env bash
# Starts the workers that helper.sh asked for. The last step of the workflow for extra runners runs it. The
# request is an input of that workflow. Ends with an error if none of the workers could do any work:
# helper.sh notices that.
set -uo pipefail
request=$(jq -r .inputs.request "$GITHUB_EVENT_PATH")
field() { jq -r ".$1" <<<"$request"; }
address=$(field address) port=$(field port) call=$(field call) processes=$(field processes)
# Whoever knows these can try to connect, so they must not appear in the log.
jq -r '.address, .call | select(length > 9) | "::add-mask::\(.)"' <<<"$request"
export OMP_NUM_THREADS=${OMP_NUM_THREADS:-1}
wait=${CREW_GHA_WAIT:-60} # seconds that the pipeline may take to answer

# The pipeline could only suppose how many processors this runner has. Only the last line counts: the .Rprofile of a
# project may print something first.
if ! processors=$(Rscript -e 'invisible(loadNamespace("crew")); cat("\n", parallelly::availableCores(), sep = "")' | tail -n 1); then
  echo "::error::R cannot load crew here. This workflow has to install the same packages as that of the pipeline."
  exit 1
fi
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
    1) [ $SECONDS -lt $end ] || return 1 ;; # nobody answers
    143) # crew ends a busy worker like this when it has lost the connection
      echo "crew.gha: the pipeline is gone"
      return 0
      ;;
    *) return $status ;;
    esac
    sleep 1
  done
}
pids=() failures=0
for _ in $(seq "$processes"); do work & pids+=($!); done
for pid in "${pids[@]}"; do wait "$pid" || failures=$((failures + 1)); done
if [ $failures -eq "$processes" ]; then
  echo "::error::No worker of this runner could work. The run that asked for it has ended, or it cannot be reached."
  exit 1
elif [ $failures -gt 0 ]; then
  echo "::warning::$failures of the $processes workers of this runner ended with an error, see above."
fi
