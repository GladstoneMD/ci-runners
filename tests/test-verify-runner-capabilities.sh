#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
verifier="$repo_root/scripts/verify-runner-capabilities.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"

make_tool() {
  local name="$1"
  cat > "$tmp/bin/$name" <<'MOCK'
#!/usr/bin/env bash
printf '%s fake-version\n' "${0##*/}"
MOCK
  chmod +x "$tmp/bin/$name"
}

reset_tools() {
  rm -f "$tmp/bin/"*
  ln -s /bin/bash "$tmp/bin/bash"
  for tool in git jq tar unzip ssh scp python3; do
    make_tool "$tool"
  done

  cat > "$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--version" ]]; then
  echo "curl fake-version"
  exit 0
fi
printf '%s\n' "$*" >> "$CALL_LOG"
[[ "$*" == *"--fail"* ]]
[[ "$*" == *"--connect-timeout 3"* ]]
[[ "$*" == *"--max-time 10"* ]]
[[ "${*: -1}" == "${OLLAMA_BASE_URL}/api/tags" ]]
MOCK

  cat > "$tmp/bin/docker" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  --version)
    echo "Docker fake-version"
    ;;
  buildx)
    [[ "${2:-}" == "version" ]]
    echo "buildx fake-version"
    ;;
  compose)
    [[ "${2:-}" == "version" ]]
    echo "compose fake-version"
    ;;
  *)
    echo "unexpected docker invocation: $*" >&2
    exit 1
    ;;
esac
MOCK

  cat > "$tmp/bin/az" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ "${1:-}" == "version" ]]
echo "azure-cli fake-version"
MOCK

  chmod +x "$tmp/bin/curl" "$tmp/bin/docker" "$tmp/bin/az"
}

run_verifier() {
  env \
    PATH="$tmp/bin" \
    RUNNER_NAME="contract-test-runner" \
    CALL_LOG="$tmp/curl.calls" \
    /bin/bash "$verifier" "$@"
}

expect_failure() {
  local expected="$1"
  shift
  local output
  if output="$("$@" 2>&1)"; then
    echo "expected command to fail: $*" >&2
    exit 1
  fi
  if [[ "$output" != *"$expected"* ]]; then
    printf 'expected failure containing %q, got: %s\n' "$expected" "$output" >&2
    exit 1
  fi
}

# Given an unsupported capability profile
# When the runner contract is evaluated
# Then validation fails before any tool checks run
reset_tools
expect_failure "unknown runner capability profile: unsupported" run_verifier unsupported

# Given a base runner PATH without Python
# When the base capability contract is checked
# Then the check identifies python3 as the missing prerequisite
reset_tools
rm "$tmp/bin/python3"
expect_failure "required command is unavailable: python3" run_verifier base

# Given every base tool required by a trusted runner
# When the base contract is checked
# Then runner identity and toolchain evidence are reported without unrelated environment values
reset_tools
base_output="$(SECRET_CANARY=must-not-be-printed run_verifier base)"
[[ "$base_output" == *"runner=contract-test-runner"* ]]
[[ "$base_output" == *"python3 fake-version"* ]]
[[ "$base_output" != *"must-not-be-printed"* ]]

# Given the base tools and Docker client plugins
# When the Docker capability contract is checked
# Then Docker, Buildx, and Compose versions are all exercised
reset_tools
docker_output="$(run_verifier docker)"
[[ "$docker_output" == *"Docker fake-version"* ]]
[[ "$docker_output" == *"buildx fake-version"* ]]
[[ "$docker_output" == *"compose fake-version"* ]]

# Given a Docker-capable runner without Azure CLI
# When the deployment contract is checked
# Then the missing deployment prerequisite is explicit
reset_tools
rm "$tmp/bin/az"
expect_failure "required command is unavailable: az" run_verifier deploy

# Given a deployment runner with Azure CLI
# When the deployment contract is checked
# Then Azure CLI evidence is included
reset_tools
deploy_output="$(run_verifier deploy)"
[[ "$deploy_output" == *"azure-cli fake-version"* ]]

# Given a local-network runner without an Ollama endpoint declaration
# When the local Ollama contract is checked
# Then validation fails without making a request
reset_tools
: > "$tmp/curl.calls"
expect_failure "OLLAMA_BASE_URL is required" run_verifier local-ollama
[[ ! -s "$tmp/curl.calls" ]]

# Given a declared local Ollama endpoint
# When the local Ollama contract is checked
# Then only the bounded tags health endpoint is requested
reset_tools
: > "$tmp/curl.calls"
ollama_output="$(OLLAMA_BASE_URL=http://192.0.2.15:11434 run_verifier local-ollama)"
[[ "$ollama_output" == *"Ollama API is reachable"* ]]
[[ "$(wc -l < "$tmp/curl.calls")" -eq 1 ]]
grep -F 'http://192.0.2.15:11434/api/tags' "$tmp/curl.calls" >/dev/null
if grep -Eq '/api/(generate|chat|embeddings)' "$tmp/curl.calls"; then
  echo "local Ollama verification must not invoke a model" >&2
  exit 1
fi

# Given the public composite action contract
# When its implementation path and input wiring are inspected
# Then it invokes the repository-owned verifier with the caller's required profile
ruby -e '
require "yaml"
action = YAML.safe_load(File.read(ARGV.fetch(0)))
raise "profile must be required" unless action.dig("inputs", "profile", "required") == true
run = action.dig("runs", "steps", 0, "run").to_s
raise "action must invoke verifier" unless run.include?("scripts/verify-runner-capabilities.sh")
raise "action must forward profile" unless run.include?("inputs.profile")
' "$repo_root/action.yml"

echo "runner capability contract tests passed"
