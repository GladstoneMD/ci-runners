#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

mapfile -t workflows < <(find .github/workflows -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) 2>/dev/null | sort)
((${#workflows[@]} > 0)) || {
  echo "workflow policy tests passed (no workflows yet)"
  exit 0
}

if grep -En 'runs-on:.*self-hosted' "${workflows[@]}"; then
  echo "public repository workflows must not use self-hosted runners" >&2
  exit 1
fi

invalid_uses=0
while IFS= read -r line; do
  value="${line#*uses:}"
  value="${value%%#*}"
  value="$(xargs <<< "$value")"
  [[ "$value" == ./* ]] && continue
  if [[ ! "$value" =~ ^[^[:space:]@]+@[a-f0-9]{40}$ ]]; then
    printf 'workflow action is not pinned to a full commit: %s\n' "$value" >&2
    invalid_uses=1
  fi
done < <(grep -Eh '^[[:space:]]*uses:' "${workflows[@]}" || true)
[[ "$invalid_uses" -eq 0 ]]

ruby - "${workflows[@]}" <<'RUBY'
require "yaml"

WRITE_PERMISSIONS = %w[packages id-token attestations contents].freeze
violations = []

ARGV.each do |path|
  document = YAML.safe_load(File.read(path), aliases: true)
  next unless document.is_a?(Hash)

  on_value = document["on"] || document[true]
  events = case on_value
           when Hash then on_value.keys.map(&:to_s)
           when Array then on_value.map(&:to_s)
           when String then [on_value]
           else []
           end

  if events.include?("pull_request") || events.include?("pull_request_target")
    permission_sets = [document["permissions"]]
    (document["jobs"] || {}).each_value do |job|
      permission_sets << job["permissions"] if job.is_a?(Hash)
    end
    permission_sets.compact.each do |permissions|
      next unless permissions.is_a?(Hash)
      permissions.each do |name, value|
        if WRITE_PERMISSIONS.include?(name.to_s) && value.to_s == "write"
          violations << "#{path}: pull-request workflow grants #{name}: write"
        end
      end
    end
  end

  next unless File.basename(path) == "release.yml"

  unless events == ["workflow_dispatch"]
    violations << "#{path}: release workflow must trigger only on workflow_dispatch"
  end
  (document["jobs"] || {}).each do |name, job|
    next unless job.is_a?(Hash)
    violations << "#{path}: #{name} must use runner-release environment" unless job["environment"] == "runner-release"
    condition = job["if"].to_s.gsub(/\s+/, "")
    unless condition.include?("github.ref=='refs/heads/main'") || condition.include?('github.ref=="refs/heads/main"')
      violations << "#{path}: #{name} must fail closed outside main"
    end
    release_step = (job["steps"] || []).find { |step| step.is_a?(Hash) && step["name"] == "Create release metadata" }
    unless release_step&.dig("env", "GH_TOKEN") == "${{ github.token }}"
      violations << "#{path}: #{name} release metadata step must provide GH_TOKEN to GitHub CLI"
    end
  end
end

if violations.any?
  warn violations.join("\n")
  exit 1
end
RUBY

echo "workflow policy tests passed"
