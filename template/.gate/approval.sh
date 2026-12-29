#!/usr/bin/env bash
# For test-guard.yml: succeeds when the `allow-test-changes` label approves the
# commit under review. Adding the label records a status on that commit, so
# other label events keep the approval and a new push loses it.
#
# Reads ACTION and LABEL (the event), LABELLED (whether the pull request has the
# label), HEAD_SHA, REPO and, for gh, GH_TOKEN.
set -euo pipefail

label=allow-test-changes
[ "$LABELLED" = true ] || exit 1
# shellcheck disable=SC2153 # LABEL is the event's, set by the workflow.
if [ "$ACTION" = labeled ] && [ "$LABEL" = "$label" ]; then
  gh api --method POST "repos/$REPO/statuses/$HEAD_SHA" -f state=success -f context="$label" >/dev/null
  exit 0
fi
found=$(gh api "repos/$REPO/commits/$HEAD_SHA/statuses" \
  --jq ".[] | select(.context == \"$label\" and .creator.login == \"github-actions[bot]\") | .context")
[ -n "$found" ]
