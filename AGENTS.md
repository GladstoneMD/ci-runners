# AGENTS.md

This is a public repository. Treat every tracked file, commit, workflow log, artifact, issue, and pull request as publicly visible.

## Public-content boundary

- Never commit real target repository URLs, runner names or labels, internal hostnames/IPs, production topology, credentials, certificates, SSH material, environment files, or runner registration state.
- Use documentation-only example values from reserved domains and address ranges.
- Registration tokens are runtime-only. Never print them or store them in image layers, Docker labels, persistent configuration, test output, or artifacts.
- The image and verifier must remain generic; consumer repositories own names, labels, networks, and lifecycle.

## CI and releases

- Public pull-request workflows must run only on GitHub-hosted runners with read-only permissions.
- Pin every third-party GitHub Action to a reviewed full commit SHA.
- Publish only from protected `main` through the `runner-release` environment.
- Release tags are immutable. Consumers must pin OCI digests and action commit SHAs; never use `latest`.
- Never promote a pull-request image artifact into a release. Rebuild from protected `main`.

## Testing

- Run all shell tests, ShellCheck, actionlint, and the image smoke test before opening a PR.
- Non-trivial tests should use meaningful Given/When/Then comments.
- Tests must not contact a real target repository or require secrets.
- Do not prune Docker or remove unrelated images, containers, or volumes.

## Pull requests

Maintain one current plain-language PR comment starting with `<!-- gladstone-pm-testing-summary -->` and the heading `### PM / testing summary`. Include Problem, Solution, and Suggested checks.
