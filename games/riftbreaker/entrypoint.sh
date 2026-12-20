#!/usr/bin/env bash
# ------------------------------------------------
# The Riftbreaker Dedicated Server Entrypoint (Wine Staging)
# Author: gOOvER (https://dsc.gg/goover)
# License: AGPL-3.0
# ------------------------------------------------
set -euo pipefail

cd /home/container

# ----------------------------
# Colors & Tree Helpers
# ----------------------------
RED=$(tput setaf 1 2>/dev/null || echo "")
GREEN=$(tput setaf 2 2>/dev/null || echo "")
YELLOW=$(tput setaf 3 2>/dev/null || echo "")
BLUE=$(tput setaf 4 2>/dev/null || echo "")
CYAN=$(tput setaf 6 2>/dev/null || echo "")
WHITE=$(tput setaf 7 2>/dev/null || echo "")
BOLD=$(tput bold 2>/dev/null || echo "")
NC=$(tput sgr0 2>/dev/null || echo "")

print_step()  { echo "${BLUE}│${NC}  ${CYAN}→${NC} $*"; }
print_ok()    { echo "${BLUE}│${NC}  ${GREEN}✓${NC} $*"; }
print_warn()  { echo "${BLUE}│${NC}  ${YELLOW}⚠${NC} $*"; }
print_error() { echo "${BLUE}│${NC}  ${RED}✗${NC} $*"; }

print_box_line() {
    local text="$1"
    local color="$2"
    local width=64
    local len=${#text}
    local pad_l=$(( (width - len) / 2 ))
    local pad_r=$(( width - len - pad_l ))
    printf "${BLUE}║${NC}%*s${color}%s${NC}%*s${BLUE}║${NC}\n" "${pad_l}" "" "${text}" "${pad_r}" ""
}

# ----------------------------
# Environment (strictly inside /home/container)
# ----------------------------
export TZ="${TZ:-UTC}"
export HOME="/home/container"
export WINEPREFIX="/home/container/.wine"
export WINEARCH="win64"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree,mshtml=}"

INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}' || echo "127.0.0.1")
export INTERNAL_IP

SERVER_DIR="/home/container/server"
SERVER_PORT="${SERVER_PORT:-6321}"
RB_NETWORK="${RB_NETWORK:-direct}"
RB_CONFIG_MODE="${RB_CONFIG_MODE:-panel}"
RB_WORLD="${RB_WORLD:-open}"
RB_PLAYERS="${RB_PLAYERS:-4}"
RB_ALLOW_NONSTANDARD_PORT="${RB_ALLOW_NONSTANDARD_PORT:-0}"

APP_PID=""
XVFB_PID=""

# ----------------------------
# Graceful Shutdown Handler
# ----------------------------
shutdown_handler() {
    echo ""
    echo "${BLUE}┌─ ${CYAN}${BOLD}Shutting Down${NC}"
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        print_step "Stopping The Riftbreaker server (PID ${APP_PID})..."
        kill -INT "${APP_PID}" 2>/dev/null || true
        wait "${APP_PID}" 2>/dev/null || true
        print_ok "Server stopped cleanly"
    fi
    wineserver -k >/dev/null 2>&1 || true
    if [[ -n "${XVFB_PID}" ]] && kill -0 "${XVFB_PID}" 2>/dev/null; then
        kill -TERM "${XVFB_PID}" 2>/dev/null || true
    fi
    echo "${BLUE}└─${NC}"
    exit 0
}
trap shutdown_handler SIGINT SIGTERM

# ----------------------------
# System Info Helpers
# ----------------------------
detect_virt() {
    local vm=""

    if command -v systemd-detect-virt >/dev/null 2>&1; then
        local raw_vm
        raw_vm=$(systemd-detect-virt --vm 2>/dev/null || true)
        [[ -n "${raw_vm}" && "${raw_vm}" != "none" ]] && vm="${raw_vm}"
    fi

    if [[ -z "${vm}" ]] && grep -qi "microsoft" /proc/version 2>/dev/null; then
        vm="WSL2"
    fi

    if [[ -z "${vm}" ]]; then
        local dmi_str=""
        for d in /sys/class/dmi/id /sys/devices/virtual/dmi/id; do
            if [[ -d "${d}" ]]; then
                dmi_str="$(cat "${d}/product_name" "${d}/sys_vendor" "${d}/bios_vendor" 2>/dev/null || true)"
                break
            fi
        done
        case "${dmi_str}" in
            *Proxmox*) vm="KVM (Proxmox)" ;;
            *KVM*|*Bochs*) vm="KVM" ;;
            *QEMU*) vm="QEMU" ;;
            *VMware*) vm="VMware" ;;
            *VirtualBox*|*innotek*) vm="VirtualBox" ;;
            *Hyper-V*|*Microsoft*) vm="Hyper-V" ;;
            *Xen*) vm="Xen" ;;
            *Amazon*|*EC2*) vm="KVM (AWS)" ;;
            *Google*) vm="KVM (GCP)" ;;
        esac
    fi

    if [[ -z "${vm}" && -r /proc/cpuinfo ]]; then
        if grep -qi "QEMU Virtual CPU" /proc/cpuinfo 2>/dev/null; then
            vm="QEMU"
        elif grep -qi "Common KVM processor" /proc/cpuinfo 2>/dev/null; then
            vm="KVM"
        elif grep -qE '^(flags|Features)[[:space:]]*:.*hypervisor' /proc/cpuinfo 2>/dev/null; then
            vm="Hypervisor"
        fi
    fi

    case "${vm}" in
        kvm) vm="KVM" ;;
        qemu) vm="QEMU" ;;
        vmware) vm="VMware" ;;
        oracle) vm="VirtualBox" ;;
        microsoft) vm="Hyper-V" ;;
        xen) vm="Xen" ;;
        "") vm="Bare Metal" ;;
    esac

    echo "${vm}"
}

# ----------------------------
# Header
# ----------------------------
clear 2>/dev/null || true
echo ""
echo "${BLUE}╔════════════════════════════════════════════════════════════════╗${NC}"
print_box_line "THE RIFTBREAKER DEDICATED SERVER" "${CYAN}${BOLD}"
print_box_line "(c) goover.dev | Discord: https://dsc.gg/goover" "${WHITE}"
echo "${BLUE}╚════════════════════════════════════════════════════════════════╝${NC}"
echo ""

# ----------------------------
# System & Runtime Info
# ----------------------------
KERNEL=$(uname -r 2>/dev/null || echo "unknown")
VIRT=$(detect_virt)
LINUX=$(grep -m1 '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '"' || echo "Linux")
if [[ -f /etc/timezone ]]; then
    TIMEZONE=$(cat /etc/timezone 2>/dev/null || echo "${TZ:-UTC}")
elif [[ -L /etc/localtime ]]; then
    TIMEZONE=$(readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||' || echo "${TZ:-UTC}")
else
    TIMEZONE="${TZ:-UTC}"
fi

echo "${BLUE}┌─ ${CYAN}${BOLD}Host & Container System${NC}"
print_ok "Kernel:       ${WHITE}${KERNEL}${NC}"
print_ok "Virtualiz.:   ${WHITE}${VIRT}${NC}"
print_ok "Distribution: ${WHITE}${LINUX}${NC}"
print_ok "Timezone:     ${WHITE}${TIMEZONE}${NC}"
echo "${BLUE}└─${NC}"
echo ""

echo "${BLUE}┌─ ${CYAN}${BOLD}Runtime Environment${NC}"
print_ok "Wine:         ${WHITE}$(wine --version 2>/dev/null || echo 'unknown')${NC}"
print_ok "Python:       ${WHITE}$(python3 --version 2>/dev/null | awk '{print $2}' || echo 'unknown')${NC}"
print_ok "Config Mode:  ${WHITE}${RB_CONFIG_MODE}${NC}"
print_ok "Network:      ${WHITE}${RB_NETWORK} (port ${SERVER_PORT})${NC}"
print_ok "World / Cap:  ${WHITE}${RB_WORLD} / ${RB_PLAYERS} players${NC}"
echo "${BLUE}└─${NC}"
echo ""

# ----------------------------
# Pre-Flight & Configuration
# ----------------------------
echo "${BLUE}┌─ ${CYAN}${BOLD}Server Configuration${NC}"
if [[ ! -f "${SERVER_DIR}/bin/DedicatedServer.exe" ]]; then
    print_error "DedicatedServer.exe not found in ${SERVER_DIR}/bin/ — please run Reinstall."
    echo "${BLUE}└─${NC}"
    exit 1
fi

if [[ "${RB_NETWORK}" == "direct" && "${SERVER_PORT}" != "6321" ]]; then
    if [[ "${RB_ALLOW_NONSTANDARD_PORT}" != "1" ]]; then
        print_error "Direct-IP mode expects UDP port 6321 (got ${SERVER_PORT}). Assign port 6321 or set RB_ALLOW_NONSTANDARD_PORT=1."
        echo "${BLUE}└─${NC}"
        exit 1
    fi
    print_warn "Running Direct-IP mode on non-standard port ${SERVER_PORT} (RB_ALLOW_NONSTANDARD_PORT=1)"
fi

if [[ "${RB_NETWORK}" == "steam" ]]; then
    echo "780310" > "${SERVER_DIR}/bin/steam_appid.txt"
    print_ok "Wrote steam_appid.txt (780310) for Steam networking"
fi

RB_CONFIG_FILE=$(python3 /usr/local/bin/configure_riftbreaker.py "${SERVER_DIR}")
export RB_CONFIG_FILE
print_ok "Active config: ${WHITE}${SERVER_DIR}/${RB_CONFIG_FILE}${NC}"

# Sync pre-built Wine 64-bit prefix (vcrun2022 + d3dcompiler_47) strictly inside /home/container/.wine
if [[ ! -f "${WINEPREFIX}/system.reg" ]]; then
    print_step "Syncing pre-built Wine prefix (vcrun2022 + d3dcompiler_47) into ${WINEPREFIX}..."
    cp -a /opt/riftbreaker/prefix-template "${WINEPREFIX}"
    print_ok "Wine prefix ready in ${WINEPREFIX}"
else
    print_ok "Using existing Wine prefix in ${WINEPREFIX}"
fi

WINEPATH=$(winepath -w "${SERVER_DIR}" 2>/dev/null || echo 'Z:\home\container\server')
export WINEPATH
export SteamAppId=780310
print_ok "WINEPATH:     ${WHITE}${WINEPATH}${NC}"
echo "${BLUE}└─${NC}"
echo ""

# ----------------------------
# Virtual Display (Xvfb) & Startup
# ----------------------------
export DISPLAY=":99"
Xvfb :99 -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 &
XVFB_PID=$!

PARSED_STARTUP=$(echo "${STARTUP:-cd /home/container/server/bin && wine ./DedicatedServer.exe cli=1 config=\"\${RB_CONFIG_FILE}\"}" | sed -e 's/{{/${/g' -e 's/}}/}/g')
eval "MODIFIED_STARTUP=\"${PARSED_STARTUP}\""

echo "${BLUE}┌─ ${CYAN}${BOLD}Starting The Riftbreaker${NC}"
print_step "Command: ${WHITE}${MODIFIED_STARTUP}${NC}"
echo "${BLUE}└─${NC}"
echo ""

# Duplicate stdin to fd 3 before backgrounding so panel console input reaches the
# startup command (non-interactive bash otherwise redirects `&` jobs' stdin to /dev/null).
exec 3<&0
{ exec 3<&-; bash -c "${MODIFIED_STARTUP}"; } <&3 &
APP_PID=$!
exec 3<&-

set +e
wait "${APP_PID}"
EXIT_CODE=$?
set -e

if [[ -n "${XVFB_PID}" ]] && kill -0 "${XVFB_PID}" 2>/dev/null; then
    kill -TERM "${XVFB_PID}" 2>/dev/null || true
fi

exit "${EXIT_CODE}"
