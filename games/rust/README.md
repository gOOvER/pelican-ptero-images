# Rust Dedicated Server Image

Linux `amd64` Docker image for Facepunch's **Rust Dedicated Server**, built on **Debian 13 (Trixie)** (`node:24-trixie-slim`) for full **.NET 11 / RustEngine** compatibility.

## Highlights

- **Debian 13 (Trixie) & GLIBC 2.41:** Ready for Facepunch's custom Rust Engine (.NET 11 / NativeAOT), which drops support for older Debian 11/12 distributions.
- **Included Runtime Dependencies:** `libicu76`, `libssl3t64`, `libkrb5-3`, `zlib1g`, `ca-certificates`, `libgdiplus`, `lib32gcc-s1`, `lib32stdc++6`, `libsdl2-2.0-0:i386`.
- **Modernized WebRCON Wrapper (`wrapper.js`):** Node.js 24 wrapper with proper crash exit-code propagation, graceful `SIGINT`/`SIGTERM` handling, non-blocking `latest.log` streaming, and clean reconnect handling.
- **Modding & Branch Support:** Supports `vanilla`, `oxide`, `oxide-staging`, and `carbon` via `FRAMEWORK`, plus Steam beta branches (`SRCDS_BETAID`, e.g. `new-engine`, `staging`).

## Supported Environment Variables

| Variable | Default | Description |
| --- | --- | --- |
| `AUTO_UPDATE` | `1` | Run SteamCMD update on container startup (`1` = enabled, `0` = disabled) |
| `SRCDS_BETAID` | *(empty)* | Optional Steam beta branch (e.g. `new-engine`, `staging`) |
| `SRCDS_BETAPASS` | *(empty)* | Optional Steam beta branch password |
| `FRAMEWORK` | `vanilla` | Modding framework: `vanilla`, `oxide`, `oxide-staging`, `carbon` |
| `RCON_IP` | `localhost` | WebRCON host used by `wrapper.js` |
| `RCON_PORT` | `28016` | WebRCON port |
| `RCON_PASS` | *(empty)* | WebRCON password |
| `TZ` | `UTC` | Container timezone |

## Local Verification

```bash
docker build --platform linux/amd64 -t ghcr.io/goover/games:rust games/rust
docker run --rm --entrypoint /bin/bash ghcr.io/goover/games:rust -euc '
  grep PRETTY_NAME /etc/os-release
  node --version
  bash -n /entrypoint.sh
  node --check /wrapper/wrapper.js
'
```
