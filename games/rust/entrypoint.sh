#!/bin/bash
# ------------------------------------------------
# Rust Dedicated Server Entrypoint (Debian 13 / .NET 11)
# License: AGPLv3
# Author: gOOvER (https://dsc.gg/goover)
# Donate: https://donate.goover.dev
# ------------------------------------------------

set -euo pipefail

# Wait for the container to fully initialize
sleep 1

# ----------------------------
# Colors via tput (with fallback to basic ANSI)
# ----------------------------
if tput setaf 1 >/dev/null 2>&1; then
    RED=$(tput setaf 1)
    GREEN=$(tput setaf 2)
    YELLOW=$(tput setaf 3)
    BLUE=$(tput setaf 4)
    CYAN=$(tput setaf 6)
    WHITE=$(tput setaf 7)
    BOLD=$(tput bold)
    NC=$(tput sgr0)
else
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    WHITE='\033[1;37m'
    BOLD='\033[1m'
    NC='\033[0m'
fi

# ----------------------------
# Output Helpers (egg-install-script.sh style)
# ----------------------------
print_section() { printf "\n%b\n" "${BLUE}┌─ ${CYAN}${BOLD}$*${NC}"; }
print_end()     { printf "%b\n" "${BLUE}└─${NC}"; }
print_step()    { printf "%b\n" "${BLUE}│${NC}  ${CYAN}→${NC} $*"; }
print_ok()      { printf "%b\n" "${BLUE}│${NC}  ${GREEN}✓${NC} $*"; }
print_warn()    { printf "%b\n" "${BLUE}│${NC}  ${YELLOW}⚠${NC} $*"; }
print_error()   { printf "%b\n" "${BLUE}│${NC}  ${RED}✗${NC} $*" >&2; }
print_kv() {
    local key="$1"
    local val="$2"
    local val_color="${3:-$WHITE}"
    printf "%b  %b %-18s %b%s%b\n" "${BLUE}│${NC}" "${GREEN}✓${NC}" "${key}:" "${val_color}" "${val}" "${NC}"
}

# ----------------------------
# Environment Setup
# ----------------------------
TZ=${TZ:-UTC}
export TZ

INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}' || echo "127.0.0.1")
export INTERNAL_IP

cd /home/container || exit 1

# ----------------------------
# Banner
# ----------------------------
printf "\n%b\n" "${BLUE}╔════════════════════════════════════════════════════════════════╗${NC}"
printf "%b%20s%b%s%b%21s%b\n" "${BLUE}║${NC}" "" "${CYAN}${BOLD}" "RUST DEDICATED SERVER" "${NC}" "" "${BLUE}║${NC}"
printf "%b\n" "${BLUE}╚════════════════════════════════════════════════════════════════╝${NC}"

# ----------------------------
# SteamCMD Auto-Update
# ----------------------------
print_section "Server Update"
if [[ -z "${AUTO_UPDATE:-}" ]] || [[ "${AUTO_UPDATE}" == "1" ]]; then
    print_kv "Steam Branch" "${SRCDS_BETAID:-public}"
    print_step "Running SteamCMD update for App 258550..."

    declare -a steam_cmd=(
        "./steamcmd/steamcmd.sh"
        "+force_install_dir" "/home/container"
        "+login" "anonymous"
        "+app_update" "258550"
    )
    if [[ -n "${SRCDS_BETAID:-}" ]]; then
        steam_cmd+=("-beta" "${SRCDS_BETAID}")
    fi
    if [[ -n "${SRCDS_BETAPASS:-}" ]]; then
        steam_cmd+=("-betapassword" "${SRCDS_BETAPASS}")
    fi
    steam_cmd+=("+quit")

    "${steam_cmd[@]}"
    print_ok "Server files are up to date"
else
    print_warn "AUTO_UPDATE=0 — skipping SteamCMD update"
fi
print_end

# ----------------------------
# Replace Startup Variables
# ----------------------------
MODIFIED_STARTUP=$(eval echo -e "${STARTUP}" | sed -e 's/{{/${/g' -e 's/}}/}/g')

# ----------------------------
# Modding Framework
# ----------------------------
print_section "Modding Framework"
FRAMEWORK_VALUE="${FRAMEWORK:-vanilla}"
print_kv "Framework" "${FRAMEWORK_VALUE}"

if [[ "${FRAMEWORK_VALUE}" == "carbon" ]]; then
    print_step "Updating Carbon..."
    curl -fsSL "https://github.com/CarbonCommunity/Carbon/releases/download/production_build/Carbon.Linux.Release.tar.gz" | tar -zx
    export DOORSTOP_ENABLED=1
    export DOORSTOP_TARGET_ASSEMBLY="$(pwd)/carbon/managed/Carbon.Preloader.dll"
    MODIFIED_STARTUP="LD_PRELOAD=$(pwd)/libdoorstop.so ${MODIFIED_STARTUP}"
    print_ok "Carbon updated and preloader configured"
elif [[ "${FRAMEWORK_VALUE}" == "oxide-staging" ]]; then
    print_step "Updating Oxide (Staging)..."
    curl -fsSL -o oxide-staging.zip "https://downloads.oxidemod.com/artifacts/Oxide.Rust/staging/Oxide.Rust-linux.zip"
    unzip -o -q oxide-staging.zip
    rm -f oxide-staging.zip
    print_ok "Oxide (Staging) updated"
elif [[ "${OXIDE:-0}" == "1" ]] || [[ "${FRAMEWORK_VALUE}" == "oxide" ]]; then
    print_step "Updating Oxide / uMod..."
    curl -fsSL -o umod.zip "https://github.com/OxideMod/Oxide.Rust/releases/latest/download/Oxide.Rust-linux.zip"
    unzip -o -q umod.zip
    rm -f umod.zip
    print_ok "Oxide / uMod updated"
else
    print_ok "Vanilla mode — no modding framework loaded"
fi
print_end

# ----------------------------
# Launch Server
# ----------------------------
print_section "Starting Rust Dedicated Server"
print_kv "Internal IP" "${INTERNAL_IP}"
print_kv "Timezone" "${TZ}"
print_step ":/home/container$ ${MODIFIED_STARTUP}"
print_end

# Library path for Unity & RustEngine native plugins
export LD_LIBRARY_PATH="$(pwd)/RustDedicated_Data/Plugins/x86_64:$(pwd)${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

# Run the Server via WebRCON wrapper
exec /wrapper/wrapper.js "${MODIFIED_STARTUP}"
