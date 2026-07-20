#!/usr/bin/env bash
set -euo pipefail

profile="${1:-}"
case "$profile" in
  base | docker | deploy | local-ollama) ;;
  *)
    printf 'unknown runner capability profile: %s\n' "${profile:-<empty>}" >&2
    exit 2
    ;;
esac

require_command() {
  local command_name="$1"
  if ! command -v "$command_name" >/dev/null 2>&1; then
    printf 'required command is unavailable: %s\n' "$command_name" >&2
    exit 1
  fi
}

print_version() {
  local label="$1"
  shift
  local output first_line
  if ! output="$("$@" 2>&1)"; then
    printf 'unable to read %s version\n' "$label" >&2
    exit 1
  fi
  first_line="${output%%$'\n'*}"
  printf '%s=%s\n' "$label" "$first_line"
}

base_commands=(bash git curl jq tar unzip ssh scp python3)
for command_name in "${base_commands[@]}"; do
  require_command "$command_name"
done

os_name="unknown"
if [[ -r /etc/os-release ]]; then
  # The standard os-release file contains shell-compatible public OS metadata.
  # shellcheck disable=SC1091
  . /etc/os-release
  os_name="${PRETTY_NAME:-${ID:-unknown}}"
fi

printf 'runner=%s\n' "${RUNNER_NAME:-unknown}"
printf 'os=%s\n' "$os_name"
printf 'architecture=%s\n' "$(/usr/bin/uname -m)"
print_version bash bash --version
print_version git git --version
print_version curl curl --version
print_version jq jq --version
print_version tar tar --version
print_version unzip unzip -v
print_version ssh ssh -V
print_version python3 python3 --version

if [[ "$profile" == "docker" || "$profile" == "deploy" ]]; then
  require_command docker
  print_version docker docker --version
  print_version buildx docker buildx version
  print_version compose docker compose version
fi

if [[ "$profile" == "deploy" ]]; then
  require_command az
  print_version azure-cli az version --output table
fi

if [[ "$profile" == "local-ollama" ]]; then
  : "${OLLAMA_BASE_URL:?OLLAMA_BASE_URL is required for the local-ollama profile}"
  curl \
    --fail \
    --silent \
    --show-error \
    --connect-timeout 3 \
    --max-time 10 \
    "${OLLAMA_BASE_URL%/}/api/tags" \
    >/dev/null
  printf 'Ollama API is reachable\n'
fi
