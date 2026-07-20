FROM ubuntu:26.04@sha256:3131b4cc82a783df6c9df078f86e01819a13594b865c2cad47bd1bca2b7063bb

ARG RUNNER_VERSION
ARG RUNNER_ARCHIVE_SHA256

RUN test -n "$RUNNER_VERSION" \
    && test -n "$RUNNER_ARCHIVE_SHA256" \
    && apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        docker-buildx \
        docker-compose-v2 \
        docker.io \
        git \
        gzip \
        jq \
        libfontconfig1 \
        libfreetype6 \
        openssh-client \
        python3 \
        tar \
        unzip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/actions-runner

RUN curl -fsSL --retry 5 --retry-all-errors \
        "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz" \
        -o /tmp/actions-runner.tar.gz \
    && printf '%s  %s\n' "$RUNNER_ARCHIVE_SHA256" /tmp/actions-runner.tar.gz | sha256sum -c - \
    && tar xzf /tmp/actions-runner.tar.gz \
    && rm /tmp/actions-runner.tar.gz \
    && ./bin/installdependencies.sh

COPY --chmod=0755 images/build/entrypoint.sh /usr/local/bin/runner-entrypoint
COPY --chmod=0755 scripts/verify-runner-capabilities.sh /usr/local/bin/verify-runner-capabilities

ENV RUNNER_ALLOW_RUNASROOT=1
ENTRYPOINT ["/usr/local/bin/runner-entrypoint"]
