FROM debian:trixie-slim

LABEL org.opencontainers.image.authors="Torsten Widmann - gOOvER - info@goover.de"
LABEL org.opencontainers.image.source="https://github.com/gOOvER/pelican-ptero-images"
LABEL org.opencontainers.image.description="Docker image for Pelican, Jexactyl & Pterodactyl"
LABEL org.opencontainers.image.licenses=AGPL-3.0-or-later

ARG DEBIAN_FRONTEND=noninteractive
ARG WINE_BRANCH=stable

# Install all dependencies and Wine in a single layer
RUN dpkg --add-architecture i386 && \
    apt update && \
    apt install -y --no-install-recommends ca-certificates curl gnupg2 wget && \
    mkdir -pm755 /etc/apt/keyrings && \
    wget -qO /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key && \
    wget -qNP /etc/apt/sources.list.d/ https://dl.winehq.org/wine-builds/debian/dists/trixie/winehq-trixie.sources && \
    apt update && \
    apt -y upgrade && \
    apt install -y --no-install-recommends \
        winehq-${WINE_BRANCH} \
        apt-transport-https \
        binutils \
        ca-certificates \
        cabextract \
        curl \
        file \
        ffmpeg \
        g++ \
        gcc \
        gdb \
        git \
        gnupg2 \
        gnutls-bin \
        iproute2 \
        jq \
        locales \
        net-tools \
        netcat-openbsd \
        numactl \
        procps \
        python3 \
        rapidjson-dev \
        sqlite3 \
        tar \
        tini \
        tzdata \
        unzip \
        wget \
        winbind \
        x11-utils \
        xauth \
        xvfb \
        xz-utils \
        zip \
        libatomic1 \
        libc++-dev \
        libc6 \
        libduktape207 \
        libevent-dev \
        libfluidsynth3 \
        libfontconfig \
        libgcc1 \
        libicu76 \
        liblua5.4-0 \
        liblzo2-2 \
        libmariadbclient-dev-compat \
        libncurses6:i386 \
        libntlm0 \
        libprotobuf32t64 \
        libsdl1.2debian \
        libsdl2-2.0-0 \
        libsdl2-2.0-0:i386 \
        libsqlite3-dev \
        libstdc++6 \
        libunwind8 \
        libz-dev \
        libzip5 && \
    wget -q -O /usr/sbin/winetricks https://raw.githubusercontent.com/Winetricks/winetricks/master/src/winetricks && \
    chmod +x /usr/sbin/winetricks && \
    wget -q -O /usr/share/bash-completion/completions/winetricks https://raw.githubusercontent.com/Winetricks/winetricks/master/src/winetricks.bash-completion && \
    apt clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* /usr/share/doc/* /usr/share/man/*

# Install rcon-cli
RUN cd /tmp/ && \
    RCON_VERSION="1.0.0" && \
    curl --fail -sSL https://github.com/goover-dev/rcon-cli/releases/download/v${RCON_VERSION}/rcon-${RCON_VERSION}-amd64_linux.tar.gz -o rcon.tar.gz && \
    tar xz -f rcon.tar.gz && \
    mv rcon-${RCON_VERSION}-amd64_linux/rcon /usr/local/bin/ && \
    chmod +x /usr/local/bin/rcon && \
    ln -sf /usr/local/bin/rcon /usr/local/bin/rcon-cli && \
    rm -rf /tmp/rcon*

# Set environment variables for Wine, locale, and Xvfb
ENV HOME=/home/container \
    WINEPREFIX=/home/container/.wine \
    WINEARCH=win64 \
    WINEDLLOVERRIDES="mscoree,mshtml=" \
    DISPLAY=:0 \
    DISPLAY_WIDTH=1024 \
    DISPLAY_HEIGHT=768 \
    DISPLAY_DEPTH=16 \
    LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8

# Generate locale
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && \
    locale-gen

# Create user and set working directory
RUN useradd -m -d /home/container -s /bin/bash container && \
    mkdir -p /home/container && \
    chown container:container /home/container

# Copy entrypoint script and set permissions (as root)
COPY --chown=container:container ./entrypoint.sh /entrypoint.sh
RUN sed -i 's/\r$//' /entrypoint.sh && chmod +x /entrypoint.sh

USER container
WORKDIR /home/container

STOPSIGNAL SIGINT
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/entrypoint.sh"]
