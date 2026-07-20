# Security policy

## Supported releases

Only image digests referenced by current consumer repositories are supported. Tags are discovery metadata and must not be treated as mutable deployment references.

## Report a vulnerability privately

Do not open a public issue for a suspected vulnerability, secret exposure, registration bypass, or supply-chain concern.

Use GitHub private vulnerability reporting:

<https://github.com/GladstoneMD/ci-runners/security/advisories/new>

Include the affected image digest or action commit, impact, reproduction details, and any evidence that a token or consumer-specific value persisted in an image, log, artifact, or Docker configuration.

## Public information boundary

Tool names, package versions, Dockerfiles, tests, SBOMs, and build provenance are intentionally public. Credentials, registration state, consumer repository defaults, runner identity, labels, private networking, and production topology are never part of this repository or its images.
