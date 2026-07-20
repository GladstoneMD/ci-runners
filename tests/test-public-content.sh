#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

mapfile -d '' files < <(git ls-files -co --exclude-standard -z)
for path in "${files[@]}"; do
  case "$path" in
    tests/test-public-content.sh) continue ;;
    versions.env) ;;
    *.env|*.env.*|*.pem|*.key|*.p12|*.pfx|*.crt|*.cer)
      printf 'public repository contains a prohibited sensitive filename: %s\n' "$path" >&2
      exit 1
      ;;
  esac
  [[ -f "$path" ]] || continue

  if grep -Einq '(^|[^0-9])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3})([^0-9]|$)' "$path"; then
    printf 'RFC1918 address found in public file: %s\n' "$path" >&2
    exit 1
  fi
  if grep -Einq '([a-z0-9-]+\.)+local([/:[:space:]]|$)|gh-runner-gladstone|GladstoneMD/gladstonemdV2|BEGIN (OPENSSH|RSA|EC|PRIVATE) KEY' "$path"; then
    printf 'private infrastructure identifier found in public file: %s\n' "$path" >&2
    exit 1
  fi
  if [[ "$path" != tests/* ]] && grep -En '(^|[[:space:]])RUNNER_TOKEN=[^[:space:]]+' "$path" >/dev/null; then
    printf 'runner token assignment found outside a test fixture: %s\n' "$path" >&2
    exit 1
  fi
done

echo "public content policy tests passed"
