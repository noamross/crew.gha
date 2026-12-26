#!/usr/bin/env bash
# Cancels the first extra runners of this run 20 seconds after they have begun to work.
set -uo pipefail
until run=$(gh run list -R "$GITHUB_REPOSITORY" --workflow crew-worker.yml --limit 20 --json databaseId,displayTitle,status \
  --jq "[.[] | select(.status == \"in_progress\" and (.displayTitle | endswith(\"$GITHUB_RUN_ID\")))][0].databaseId // empty") &&
  [ -n "$run" ]; do sleep 3; done
sleep 20
gh run cancel "$run" -R "$GITHUB_REPOSITORY" && echo "Cancelled run $run on purpose."
