#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
image="ci-runner-build:test"

cleanup() {
  docker image rm --force "$image" >/dev/null 2>&1 || true
}
trap cleanup EXIT

read_version_value() {
  local key="$1"
  awk -F= -v key="$key" '$1 == key {print substr($0, index($0, "=") + 1)}' "$repo_root/versions.env"
}

runner_version="$(read_version_value RUNNER_VERSION)"
runner_archive_sha256="$(read_version_value RUNNER_ARCHIVE_SHA256)"
[[ "$runner_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$runner_archive_sha256" =~ ^[a-f0-9]{64}$ ]]
[[ "$(grep -c '^RUNNER_VERSION=' "$repo_root/versions.env")" -eq 1 ]]
[[ "$(grep -c '^RUNNER_ARCHIVE_SHA256=' "$repo_root/versions.env")" -eq 1 ]]

docker build \
  --file "$repo_root/images/build/Dockerfile" \
  --build-arg "RUNNER_VERSION=$runner_version" \
  --build-arg "RUNNER_ARCHIVE_SHA256=$runner_archive_sha256" \
  --tag "$image" \
  "$repo_root"

# Given the built image and access to a host Docker daemon
# When the published capability verifier checks the Docker profile
# Then the complete base and Docker client contract is available
output="$(docker run --rm \
  --entrypoint /bin/bash \
  --env RUNNER_NAME=image-contract-smoke \
  --volume /var/run/docker.sock:/var/run/docker.sock \
  "$image" \
  /usr/local/bin/verify-runner-capabilities docker)"
[[ "$output" == *"runner=image-contract-smoke"* ]]
[[ "$output" == *"python3=Python 3"* ]]
[[ "$output" == *"docker=Docker version"* ]]
[[ "$output" == *"buildx="* ]]
[[ "$output" == *"compose=Docker Compose version"* ]]

# Given the public image configuration
# When its environment and history are inspected
# Then no consumer identity or registration secret is baked into the artifact
config="$(docker image inspect "$image")"
if jq -e '.[0].Config.Env[]? | select(startswith("RUNNER_TOKEN=") or startswith("RUNNER_REPO_URL=") or startswith("RUNNER_NAME=") or startswith("RUNNER_LABELS="))' <<< "$config" >/dev/null; then
  echo "runner registration input was baked into image configuration" >&2
  exit 1
fi
history="$(docker history --no-trunc "$image")"
if grep -Eiq 'RUNNER_TOKEN=[^[:space:]]+|example\.invalid|192\.168\.' <<< "$history"; then
  echo "private or secret-like value was found in image history" >&2
  exit 1
fi

echo "build runner image smoke test passed"
