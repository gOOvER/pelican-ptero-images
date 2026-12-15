ARG NODE_BASE=node:26-trixie-slim
FROM --platform=$TARGETOS/$TARGETARCH ${NODE_BASE}

LABEL org.opencontainers.image.authors="Torsten Widmann - gOOvER - info@goover.de" \
      org.opencontainers.image.source="https://github.com/gOOvER/own-pterodactyl-images" \
      org.opencontainers.image.licenses="AGPL-3.0" \
      org.opencontainers.image.description="Self-Hosted GitHub Actions Runner Docker image (Node.js 26 + Python 3 + Git LFS + gh CLI + Build Tools) for Pelican and Pterodactyl"

ARG DEBIAN_FRONTEND=noninteractive

# Install actions/runner runtime libs (.NET deps) and common CI/CD build toolchain
RUN apt-get update && apt-get -y upgrade && \
    apt-get install -y --no-install-recommends \
        build-essential \
        bzip2 \
        ca-certificates \
        curl \
        gh \
        git \
        git-lfs \
        gnupg \
        gzip \
        iproute2 \
        jq \
        libicu-dev \
        libkrb5-3 \
        libssl3 \
        locales \
        openssh-client \
        procps \
        python3 \
        python3-pip \
        python3-venv \
        rsync \
        shellcheck \
        tar \
        tini \
        tzdata \
        unzip \
        wget \
        xz-utils \
        zip \
        zlib1g \
        zstd && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Generate en_US.UTF-8 locale
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8

# Remove default node user (uid 1000) if present and create non-root container user
RUN if id -u node >/dev/null 2>&1; then userdel -r node 2>/dev/null || true; fi && \
    useradd -m -d /home/container -s /bin/bash container
USER container
ENV USER=container \
    HOME=/home/container \
    RUNNER_ALLOW_RUNASROOT=0
WORKDIR /home/container

# Graceful shutdown signal for Pelican / Pterodactyl
STOPSIGNAL SIGINT

COPY --chown=container:container ./entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/entrypoint.sh"]
