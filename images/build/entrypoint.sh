#!/usr/bin/env bash
set -euo pipefail

: "${RUNNER_REPO_URL:?RUNNER_REPO_URL is required}"
: "${RUNNER_NAME:?RUNNER_NAME is required}"
: "${RUNNER_LABELS:?RUNNER_LABELS is required}"

testing="${RUNNER_ENTRYPOINT_TESTING:-0}"
if [[ "$testing" != "1" && ( -n "${RUNNER_DIST_DIR:-}" || -n "${RUNNER_STATE_DIR:-}" ) ]]; then
  echo "test-only runner path override is not allowed in production" >&2
  exit 1
fi

runner_dist="${RUNNER_DIST_DIR:-/opt/actions-runner}"
runner_state="${RUNNER_STATE_DIR:-/runner}"
legacy_token="${RUNNER_TOKEN:-}"
unset RUNNER_TOKEN

[[ -x "$runner_dist/run.sh" && -x "$runner_dist/config.sh" ]] || {
  echo "runner distribution is missing or incomplete" >&2
  exit 1
}

mkdir -p "$runner_state"
if [[ ! -x "$runner_state/run.sh" ]]; then
  cp -a "$runner_dist/." "$runner_state/"
fi

cd "$runner_state"

if [[ ! -f .runner ]]; then
  registration_token=""
  if [[ -n "${RUNNER_TOKEN_FILE:-}" ]]; then
    [[ -f "$RUNNER_TOKEN_FILE" && -r "$RUNNER_TOKEN_FILE" ]] || {
      echo "RUNNER_TOKEN_FILE must name a readable file" >&2
      exit 1
    }
    IFS= read -r registration_token < "$RUNNER_TOKEN_FILE" || [[ -n "$registration_token" ]]
    rm -f -- "$RUNNER_TOKEN_FILE"
  else
    registration_token="$legacy_token"
  fi
  legacy_token=""

  [[ -n "$registration_token" ]] || {
    echo "registration token is required for first-time registration" >&2
    exit 1
  }

  ./config.sh \
    --url "$RUNNER_REPO_URL" \
    --token "$registration_token" \
    --name "$RUNNER_NAME" \
    --labels "$RUNNER_LABELS" \
    --work _work \
    --unattended \
    --replace
  registration_token=""
fi

legacy_token=""
exec ./run.sh
