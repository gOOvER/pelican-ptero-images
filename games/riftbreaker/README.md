# The Riftbreaker Dedicated Server Image

Linux `amd64` Docker image for EXOR Studios' Windows dedicated server for **The Riftbreaker**, built standalone on `debian:trixie-slim` with WineHQ Staging, Python 3, and Xvfb.

The image contains only the read-only launcher, Python settings renderer (`/usr/local/bin/configure_riftbreaker.py`), and a pre-built 64-bit Wine prefix template (`/opt/riftbreaker/prefix-template`). No game files, depots, credentials, or world data are bundled — the companion Pelican/Pterodactyl egg downloads Steam app `4114030` directly into the server volume.

## How it works

- Built standalone on `debian:trixie-slim` with `winehq-staging` (`amd64` + `i386`), `xvfb`, `python3`, and `tini`.
- Pre-builds a 64-bit Wine prefix template with `vcrun2022` and `d3dcompiler_47` at image build time (`/opt/riftbreaker/prefix-template`) and syncs it into `/home/container/.wine` on first start — fast cold starts and full compatibility with read-only container root filesystems.
- Installs `/entrypoint.sh` and `/usr/local/bin/configure_riftbreaker.py`, which validate settings, render the server config, export `RB_CONFIG_FILE` (plus `SteamAppId`/`WINEPATH` in Steam mode), start `Xvfb`, and launch the server while preserving panel `stdin` and handling `SIGINT`/`SIGTERM` cleanly.
- Startup command for Pelican/Pterodactyl eggs:

```bash
cd /home/container/server/bin && wine ./DedicatedServer.exe cli=1 config="${RB_CONFIG_FILE}"
```

## Supported Environment Variables

| Variable | Default | Description |
| --- | --- | --- |
| `RB_CONFIG_MODE` | `panel` | `panel` renders `server/riftbreaker-panel.cfg`; `manual` uses `server/riftbreaker.cfg` |
| `RB_NETWORK` | `direct` | `direct` (requires primary allocation `6321`) or `steam` (sets App ID `780310` & `WINEPATH`) |
| `RB_ALLOW_NONSTANDARD_PORT` | `0` | Set to `1` to allow `direct` mode on a non-`6321` port (e.g. behind port-forwarding) |
| `RB_BROADCAST` | `0` | `1` enables server browser listing (`steam` mode only) |
| `RB_NAME` | `Riftbreaker Dedicated Server` | Display name shown to players |
| `RB_PLAYERS` | `4` | Max co-op players (`1`–`4`) |
| `RB_PAUSE_EMPTY` | `1` | `1` pauses simulation when empty |
| `RB_WORLD` | `open` | `open`, `story`, `survival`, or `save` |
| `RB_BIOME` | *(empty)* | Starting biome for `open` / `survival` modes |
| `RB_DIFFICULTY` | `normal` | `easy`, `normal`, `hard`, or `brutal` |
| `RB_SAVE` | *(empty)* | Exact save slot name when `RB_WORLD=save` |

Optional passwords (`join_password`, `rcon_password`) can be placed in `server/riftbreaker-secrets.json` when using `panel` mode.

## Local Verification

```bash
docker build --platform linux/amd64 -t ghcr.io/goover/games:riftbreaker games/riftbreaker
docker run --rm --network none --read-only --user 1000:1000 \
  --entrypoint /bin/bash ghcr.io/goover/games:riftbreaker -euc '
    test -x /entrypoint.sh
    test -r /usr/local/bin/configure_riftbreaker.py
    test -d /opt/riftbreaker/prefix-template
    command -v wine winepath winetricks Xvfb python3
    bash -n /entrypoint.sh
    python3 -m py_compile /usr/local/bin/configure_riftbreaker.py
  '
```
