#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
entrypoint="$repo_root/images/build/entrypoint.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

dist="$tmp/dist"
mkdir -p "$dist"
cat > "$dist/config.sh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
seen_token=false
while (($#)); do
  case "$1" in
    --token)
      [[ "${2:-}" == "$EXPECTED_TOKEN" ]]
      seen_token=true
      shift 2
      ;;
    *) shift ;;
  esac
done
[[ "$seen_token" == true ]]
touch .runner .credentials
MOCK
cat > "$dist/run.sh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ -z "${RUNNER_TOKEN:-}" ]]
echo "fake runner started"
MOCK
chmod +x "$dist/config.sh" "$dist/run.sh"

run_entrypoint() {
  local state="$1"
  shift
  env \
    -u RUNNER_REPO_URL \
    -u RUNNER_NAME \
    -u RUNNER_LABELS \
    -u RUNNER_TOKEN \
    -u RUNNER_TOKEN_FILE \
    RUNNER_ENTRYPOINT_TESTING=1 \
    RUNNER_DIST_DIR="$dist" \
    RUNNER_STATE_DIR="$state" \
    "$@" \
    /bin/bash "$entrypoint"
}

expect_failure() {
  local expected="$1"
  shift
  local output
  if output="$("$@" 2>&1)"; then
    echo "expected command to fail: $*" >&2
    exit 1
  fi
  [[ "$output" == *"$expected"* ]] || {
    printf 'expected failure containing %q, got: %s\n' "$expected" "$output" >&2
    exit 1
  }
}

# Given each required non-secret runner identity input is absent
# When the entrypoint starts
# Then it fails before copying or configuring runner state
for missing in RUNNER_REPO_URL RUNNER_NAME RUNNER_LABELS; do
  state="$tmp/missing-$missing"
  mkdir -p "$state"
  args=(
    RUNNER_REPO_URL=https://example.invalid/example/repository
    RUNNER_NAME=example-runner-01
    RUNNER_LABELS=example
  )
  filtered=()
  for item in "${args[@]}"; do
    [[ "$item" == "$missing="* ]] || filtered+=("$item")
  done
  expect_failure "$missing is required" run_entrypoint "$state" "${filtered[@]}"
  [[ -z "$(find "$state" -mindepth 1 -print -quit)" ]]
done

# Given a persistent volume that is already registered
# When it starts without any registration token
# Then its registration is preserved and the runner starts
registered_state="$tmp/registered"
mkdir -p "$registered_state"
touch "$registered_state/.runner" "$registered_state/.credentials"
registered_output="$(run_entrypoint "$registered_state" \
  RUNNER_REPO_URL=https://example.invalid/example/repository \
  RUNNER_NAME=example-runner-01 \
  RUNNER_LABELS=example)"
[[ "$registered_output" == *"fake runner started"* ]]
test -f "$registered_state/.runner"
test -f "$registered_state/.credentials"

# Given an empty state volume without a token source
# When first registration is attempted
# Then it fails closed instead of starting an unregistered listener
missing_token_state="$tmp/missing-token"
mkdir -p "$missing_token_state"
expect_failure "registration token is required" run_entrypoint "$missing_token_state" \
  RUNNER_REPO_URL=https://example.invalid/example/repository \
  RUNNER_NAME=example-runner-02 \
  RUNNER_LABELS=example

# Given a first-registration token in a writable runtime file
# When configuration consumes the token
# Then the file is removed and neither output nor persistent state contains the token
file_token_state="$tmp/file-token-state"
file_token_dir="$tmp/file-token-secret"
mkdir -p "$file_token_state" "$file_token_dir"
canary='entrypoint-file-token-canary'
printf '%s\n' "$canary" > "$file_token_dir/runner-token"
chmod 0600 "$file_token_dir/runner-token"
file_output="$(run_entrypoint "$file_token_state" \
  RUNNER_REPO_URL=https://example.invalid/example/repository \
  RUNNER_NAME=example-runner-03 \
  RUNNER_LABELS=example \
  RUNNER_TOKEN_FILE="$file_token_dir/runner-token" \
  EXPECTED_TOKEN="$canary")"
[[ "$file_output" == *"fake runner started"* ]]
[[ "$file_output" != *"$canary"* ]]
test ! -e "$file_token_dir/runner-token"
if grep -R -F "$canary" "$file_token_state" >/dev/null 2>&1; then
  echo "token canary persisted in runner state" >&2
  exit 1
fi

# Given the temporary compatibility environment input
# When first registration succeeds
# Then the listener process does not inherit or print the token
legacy_token_state="$tmp/legacy-token-state"
mkdir -p "$legacy_token_state"
legacy_canary='entrypoint-env-token-canary'
legacy_output="$(run_entrypoint "$legacy_token_state" \
  RUNNER_REPO_URL=https://example.invalid/example/repository \
  RUNNER_NAME=example-runner-04 \
  RUNNER_LABELS=example \
  RUNNER_TOKEN="$legacy_canary" \
  EXPECTED_TOKEN="$legacy_canary")"
[[ "$legacy_output" == *"fake runner started"* ]]
[[ "$legacy_output" != *"$legacy_canary"* ]]

# Given production mode
# When test-only distribution or state overrides are supplied
# Then the entrypoint refuses the override
expect_failure "test-only runner path override" env \
  RUNNER_DIST_DIR="$dist" \
  RUNNER_STATE_DIR="$tmp/forbidden" \
  RUNNER_REPO_URL=https://example.invalid/example/repository \
  RUNNER_NAME=example-runner-05 \
  RUNNER_LABELS=example \
  /bin/bash "$entrypoint"

echo "runner entrypoint tests passed"
