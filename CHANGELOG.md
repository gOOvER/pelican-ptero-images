# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Removed
- **The Front image (`games/thefront`)**: Removed redundant custom game image and its `games.yml` matrix entry / `README.md` listing; the `The Front` Pelican egg now runs directly on `ghcr.io/goover/steamcmd:debian`.

### Changed
- **`rcon-cli` fork migration (12 images)**: Switched all `rcon-cli` downloads from unmaintained `gorcon/rcon-cli` (`v0.10.3`) to [`goover-dev/rcon-cli`](https://github.com/goover-dev/rcon-cli) (`v1.0.0` pinned / fallback on GitHub API rate limits) with `curl --fail` and `/tmp/rcon*` cleanup (`custom/rustserverredirect`, `games/aloft`, `games/aloft-proton`, `games/quakeliveqlx`, `games/staxel`, `games/thefront`, `steam/proton`, `steam/proton-ubuntu`, `steamcmd/debian`, `steamcmd/mono`, `steamcmd/ubuntu`, `wine`).

### Fixed
- **Screeps image (`games/screeps`)**: Replaced the failing `packages.redis.io` APT repository (which returns HTTP 403) with Ubuntu's native `redis-server` package and consolidated the Node.js 18 + APT install layers with cleanup.
- **Hytale image (`games/hytale`)**: Updated legacy `ENV key value` syntax to `ENV key=value` to clear Docker Buildx warnings.
- **MongoDB images** (`database/mongodb`, `bots/nodemongo`, `bots/nodemongo8`, `bots/nodemongo83`, `bots/nodemongotest`): Set `GLIBC_TUNABLES=glibc.pthread.rseq=0` (was `1`) so glibc rseq is disabled and does not conflict with MongoDB's `tcmalloc`.
- **PostgreSQL image** (`database/postgres`): Re-declared `ARG POSTGRES_VERSION=16` after `FROM` so `postgresql-${POSTGRES_VERSION}-postgis-3` resolves properly, and removed the broken `postgresql-17-postgis-3` fallback.
- **Alpine distro image** (`distros/alpine`): Re-declared `ARG ALPINE_BRANCH=latest-stable` after `FROM` so community repository URLs resolve properly instead of `alpine//community`.
- **`rcon-cli` installations** (`games/aloft`, `games/quakeliveqlx`, `steamcmd/debian`, `steamcmd/mono`): Chained installation commands with `&&` instead of `;` so download/extract failures properly fail the Docker build while keeping the `v0.10.3` fallback on GitHub API rate limits.
- **SteamCMD, Steam, Wine & QuakeLive entrypoints** (`steamcmd/entrypoint.sh`, `steam/entrypoint.sh`, `wine/entrypoint.sh`, `games/quakeliveqlx/entrypoint.sh`):
  - Exported `STEAM_USER`, `STEAM_PASS`, and `STEAM_AUTH` so `exec bash -c "$MODIFIED_STARTUP"` inherits the `anonymous` fallback.
  - Only appended non-empty `STEAM_PASS` and `STEAM_AUTH` arguments to `sc_args`.
  - Switched `INSTALL_FLAGS` splitting to `IFS=$' \t\n' read -r -d '' -a extra_flags` to handle tabs and multi-line flags cleanly.
- **`.NET` workflow** (`.github/workflows/dev-dotnet.yml`): Enabled `no-cache: ${{ github.event_name == 'schedule' }}` so weekly scheduled builds always pull fresh .NET SDK patches, and quoted `"$GITHUB_OUTPUT"`.
- **README auto-update workflow** (`.github/workflows/update-readme.yml`): Reused fixed branch `docs/readme-images` instead of per-run branches to prevent duplicate PRs, and added `games:dirttown` to `README.md`.

### Security
- **SteamCMD entrypoint** (`steamcmd/entrypoint.sh`): Enforced `chmod 700 "$XDG_RUNTIME_DIR"` after creating the runtime directory.
