ARG DEBIAN_BASE=debian:trixie-slim
FROM --platform=$TARGETOS/$TARGETARCH ${DEBIAN_BASE}

LABEL org.opencontainers.image.authors="Torsten Widmann - gOOvER - info@goover.de" \
      org.opencontainers.image.source="https://github.com/gOOvER/own-pterodactyl-images" \
      org.opencontainers.image.licenses="AGPL-3.0" \
      org.opencontainers.image.description="The Riftbreaker Dedicated Server image (Wine Staging + Python 3 + Xvfb) for Pelican and Pterodactyl"

ARG DEBIAN_FRONTEND=noninteractive

# Install WineHQ Staging (amd64 + i386), Xvfb, Python 3, and runtime tools
RUN dpkg --add-architecture i386 && \
    apt-get update && apt-get -y upgrade && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        cabextract \
        curl \
        gnupg \
        iproute2 \
        locales \
        procps \
        python3 \
        tini \
        tzdata \
        xauth \
        xvfb && \
    mkdir -pm755 /etc/apt/keyrings && \
    curl -fsSL https://dl.winehq.org/wine-builds/winehq.key \
        | gpg --dearmor -o /etc/apt/keyrings/winehq-archive.key && \
    curl -fsSL -o /etc/apt/sources.list.d/winehq-trixie.sources \
        https://dl.winehq.org/wine-builds/debian/dists/trixie/winehq-trixie.sources && \
    apt-get update && \
    apt-get install -y --no-install-recommends winehq-staging && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Generate en_US.UTF-8 locale
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8

# Create non-root container user (strictly /home/container at runtime)
RUN useradd -m -d /home/container -s /bin/bash container
USER container
ENV USER=container \
    HOME=/home/container \
    WINEPREFIX=/home/container/.wine \
    WINEARCH=win64 \
    WINEDEBUG=-all
WORKDIR /home/container

STOPSIGNAL SIGINT

COPY --chown=container:container ./configure_riftbreaker.py /usr/local/bin/configure_riftbreaker.py
COPY --chown=container:container ./entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/entrypoint.sh"]
