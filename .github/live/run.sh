#!/usr/bin/env bash
# Starts a live test with this branch, waits for it and says in a few lines what happened:
#   bash .github/live/run.sh -f label=a
# CANCEL_AFTER=70 cancels the run after so many seconds.
set -uo pipefail
branch=$(git branch --show-current)
url=$(gh workflow run live.yml --ref "$branch" "$@" 2>/dev/null | grep -oE 'https://.*/runs/[0-9]+')
[ -n "$url" ] || { echo "GitHub did not start the test: $*" && exit 1; }
run=${url##*/}
[ -z "${CANCEL_AFTER:-}" ] || { sleep "$CANCEL_AFTER" && gh run cancel "$run" 2>/dev/null; }
gh run watch "$run" --interval 15 >/dev/null 2>&1
extra=$(gh run list --workflow crew-worker.yml --limit 50 --json databaseId,displayTitle \
  --jq ".[] | select(.displayTitle | endswith(\"$run\")).databaseId" 2>/dev/null)
logs=$(mktemp -d)
gh run view "$run" --log >"$logs/main" 2>/dev/null
for id in $extra; do
  gh run watch "$id" --interval 5 >/dev/null 2>&1
  gh run view "$id" --log >"$logs/$id" 2>/dev/null
done
echo "== $* $url"
gh run view "$run" --json conclusion,jobs --jq '.conclusion, (.jobs[].steps[] | select(.name | test("tar_make|/save@")) | "\(.name[0:60]): \(.conclusion)")' 2>/dev/null
for id in $extra; do gh run view "$id" --json conclusion,jobs --jq '"extra run '"$id"': \(.conclusion), \(.jobs | length) runner(s)"' 2>/dev/null; done
# Every line begins with the job, the step and the time, with tabs between them.
cat "$logs"/* | LC_ALL=C awk -F'\t' '
  $2 ~ /worker|tar_make|report/ && $3 ~ /Z (crew\.gha: |##\[(warning|error)\]|\*\*Live|From the first|Results read|\| |.*on purpose)/ {
    sub(/^[^T]*T/, "", $3); sub(/\.[0-9]*Z /, " ", $3); print $1, substr($3, 1, 230)
  }'
echo "lines with the address of a tunnel: $(cat "$logs"/* | grep -c trycloudflare)"
rm -r "$logs"
