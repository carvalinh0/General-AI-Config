#!/usr/bin/env bash
# For test-guard.yml: succeeds only on the run started by a person adding the
# `allow-test-changes` label. Nothing is remembered: any workflow in the
# repository can write a commit status or a check, so a stored approval could be
# forged. A push, an edit or another label asks for the label again.
#
# Reads ACTION, LABEL and SENDER_TYPE, all from the event.
set -euo pipefail

# shellcheck disable=SC2153 # set by the workflow.
[ "$ACTION" = labeled ] && [ "$LABEL" = allow-test-changes ] && [ "$SENDER_TYPE" = User ]
