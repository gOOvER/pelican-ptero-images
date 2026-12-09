FROM        --platform=$TARGETOS/$TARGETARCH node:24-trixie-slim

LABEL       org.opencontainers.image.authors="Torsten Widmann - gOOvER - info@goover.de" \
            org.opencontainers.image.source="https://github.com/gOOvER/pelican-ptero-images" \
            org.opencontainers.image.description="Rust dedicated server image (Debian 13 / .NET 11 ready) for Pelican & Pterodactyl" \
            org.opencontainers.image.licenses="AGPL-3.0-or-later"

ARG         DEBIAN_FRONTEND=noninteractive

RUN         dpkg --add-architecture i386 \
            && apt-get update \
            && apt-get upgrade -y \
            && apt-get install -y --no-install-recommends \
                ca-certificates \
                curl \
                iproute2 \
                lib32gcc-s1 \
                lib32stdc++6 \
                libgdiplus \
                libicu76 \
                libkrb5-3 \
                libsdl2-2.0-0:i386 \
                libssl3t64 \
                locales \
                tzdata \
                unzip \
                zlib1g \
            && rm -rf /var/lib/apt/lists/*

RUN         mkdir -p /wrapper \
            && npm install --prefix /wrapper ws

# Configure UTF-8 locale
RUN         sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen \
            && locale-gen
ENV         LANG=en_US.UTF-8 \
            LANGUAGE=en_US:en \
            LC_ALL=en_US.UTF-8

# Setup container user and working directory
RUN         useradd -m -d /home/container -s /bin/bash container

COPY        --chown=0:0 --chmod=0555 ./entrypoint.sh /entrypoint.sh
COPY        --chown=container:container --chmod=0555 ./wrapper.js /wrapper/wrapper.js

RUN         sed -i 's/\r$//' /entrypoint.sh /wrapper/wrapper.js \
            && chmod 0555 /entrypoint.sh /wrapper/wrapper.js

USER        container
ENV         USER=container HOME=/home/container
WORKDIR     /home/container

CMD         [ "/bin/bash", "/entrypoint.sh" ]
