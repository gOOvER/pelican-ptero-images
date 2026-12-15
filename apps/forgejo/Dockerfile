ARG DEBIAN_BASE=debian:trixie-slim
FROM --platform=$TARGETOS/$TARGETARCH ${DEBIAN_BASE}

LABEL org.opencontainers.image.authors="Torsten Widmann - gOOvER - info@goover.de" \
      org.opencontainers.image.source="https://github.com/gOOvER/own-pterodactyl-images" \
      org.opencontainers.image.licenses="AGPL-3.0" \
      org.opencontainers.image.description="All-in-One Forgejo Git Forge Docker image (PostgreSQL 18 + Git LFS + Built-in SSH) for Pelican and Pterodactyl"

ARG DEBIAN_FRONTEND=noninteractive

# Install PostgreSQL 18 (official PGDG repo), Git, Git LFS, GnuPG, and runtime tools
RUN apt-get update && apt-get -y upgrade && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        git-lfs \
        gnupg \
        iproute2 \
        jq \
        locales \
        openssh-client \
        openssl \
        procps \
        tini \
        tzdata && \
    install -d /usr/share/postgresql-common/pgdg && \
    curl -fsSL -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc \
        https://www.postgresql.org/media/keys/ACCC4CF8.asc && \
    echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt trixie-pgdg main" \
        > /etc/apt/sources.list.d/pgdg.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        postgresql-18 \
        postgresql-client-18 && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Generate and set en_US.UTF-8 locale (required for PostgreSQL UTF8 initdb)
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8 \
    PATH="/usr/lib/postgresql/18/bin:${PATH}"

# Create non-root user and working directory
RUN useradd -m -d /home/container -s /bin/bash container
USER container
ENV USER=container \
    HOME=/home/container \
    FORGEJO_WORK_DIR=/home/container \
    FORGEJO_CUSTOM=/home/container/custom
WORKDIR /home/container

# Graceful shutdown signal for Pelican / Pterodactyl
STOPSIGNAL SIGINT

COPY --chown=container:container ./entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/entrypoint.sh"]
