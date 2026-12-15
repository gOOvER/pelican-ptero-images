ARG DEBIAN_BASE=debian:trixie-slim
FROM --platform=$TARGETOS/$TARGETARCH ${DEBIAN_BASE}

LABEL org.opencontainers.image.authors="Torsten Widmann - gOOvER - info@goover.de" \
      org.opencontainers.image.source="https://github.com/gOOvER/own-pterodactyl-images" \
      org.opencontainers.image.licenses="AGPL-3.0" \
      org.opencontainers.image.description="Dirt Town Dedicated Server image (Wine 11 + vkd3d-proton 3.2 + DXVK 3.2 + Mesa Vulkan llvmpipe + Xvfb + Python 3) for Pelican and Pterodactyl"

ARG DEBIAN_FRONTEND=noninteractive
ARG WINE_BRANCH=stable
ARG VKD3D_PROTON_VERSION=3.2
ARG DXVK_VERSION=3.2

# Install Wine 11 (WineHQ), Mesa Vulkan (llvmpipe/RADV/ANV), Xvfb, Python 3, and runtime tools
RUN dpkg --add-architecture i386 && \
    apt-get update && apt-get -y upgrade && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        cabextract \
        curl \
        gnupg \
        iproute2 \
        jq \
        libvulkan1 \
        locales \
        mesa-vulkan-drivers \
        procps \
        python3 \
        tar \
        tini \
        tzdata \
        unzip \
        vulkan-tools \
        xauth \
        xvfb \
        zstd && \
    mkdir -pm755 /etc/apt/keyrings && \
    curl -fsSL https://dl.winehq.org/wine-builds/winehq.key \
        | gpg --dearmor -o /etc/apt/keyrings/winehq-archive.key && \
    curl -fsSL -o /etc/apt/sources.list.d/winehq-trixie.sources \
        https://dl.winehq.org/wine-builds/debian/dists/trixie/winehq-trixie.sources && \
    apt-get update && \
    apt-get install -y --no-install-recommends "winehq-${WINE_BRANCH}" && \
    curl -fsSL -o /usr/local/bin/winetricks \
        https://raw.githubusercontent.com/Winetricks/winetricks/master/src/winetricks && \
    chmod 755 /usr/local/bin/winetricks && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Generate en_US.UTF-8 locale
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8

# Create non-root container user and pre-build read-only Wine prefix template
RUN useradd -m -d /home/container -s /bin/bash container && \
    mkdir -p /opt/dtserver/prefix-template && \
    chown -R container:container /opt/dtserver

USER container
ENV USER=container \
    HOME=/home/container \
    WINEARCH=win64 \
    WINEDEBUG=-all

# Pre-build 64-bit Wine prefix template with vcrun2022 + vkd3d-proton (d3d12/d3d12core) + DXVK (dxgi)
# At runtime entrypoint.sh syncs this read-only template into /home/container/.wine so nothing ever writes outside HOME
RUN WINEPREFIX=/opt/dtserver/prefix-template xvfb-run -a sh -c \
        'WINEDLLOVERRIDES="mscoree,mshtml=" wineboot --init && wineserver -w && winetricks -q --unattended vcrun2022 && wineserver -w' && \
    curl -fsSL "https://github.com/HansKristian-Work/vkd3d-proton/releases/download/v${VKD3D_PROTON_VERSION}/vkd3d-proton-${VKD3D_PROTON_VERSION}.tar.zst" \
        | tar --zstd -x -C /tmp && \
    cp "/tmp/vkd3d-proton-${VKD3D_PROTON_VERSION}/x64/d3d12.dll" \
       "/tmp/vkd3d-proton-${VKD3D_PROTON_VERSION}/x64/d3d12core.dll" \
       /opt/dtserver/prefix-template/drive_c/windows/system32/ && \
    curl -fsSL "https://github.com/doitsujin/dxvk/releases/download/v${DXVK_VERSION}/dxvk-${DXVK_VERSION}.tar.gz" \
        | tar -xz -C /tmp && \
    cp "/tmp/dxvk-${DXVK_VERSION}/x64/dxgi.dll" \
       /opt/dtserver/prefix-template/drive_c/windows/system32/ && \
    rm -rf /tmp/vkd3d-proton-* /tmp/dxvk-* /home/container/.cache

ENV WINEPREFIX=/home/container/.wine \
    DTSERVER_DIR=/home/container/game \
    LP_NUM_THREADS=8 \
    DT_SCREEN=1024x768x24 \
    MESA_VK_WSI_DEBUG=sw \
    VKD3D_DISABLE_EXTENSIONS=VK_KHR_present_wait

WORKDIR /home/container
STOPSIGNAL SIGINT

COPY --chown=container:container ./entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/entrypoint.sh"]
