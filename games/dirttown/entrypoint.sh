#!/usr/bin/env bash
# ------------------------------------------------
# Dirt Town Dedicated Server Entrypoint (Wine 11 + vkd3d-proton + DXVK + llvmpipe)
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
# Environment & Defaults (strictly inside /home/container)
# ----------------------------
export TZ="${TZ:-UTC}"
export HOME="/home/container"
export WINEPREFIX="/home/container/.wine"
export WINEARCH="win64"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-steam_api64=n;d3d12=n;d3d12core=n;dxgi=n}"
export DTSERVER_DIR="/home/container/game"
export DTSERVER_DIST="/home/container/dist"
export DTSERVER_SCRIPTS="/home/container/scripts"
export MESA_VK_WSI_DEBUG="${MESA_VK_WSI_DEBUG:-sw}"
export VKD3D_DISABLE_EXTENSIONS="${VKD3D_DISABLE_EXTENSIONS:-VK_KHR_present_wait}"
export LP_NUM_THREADS="${LP_NUM_THREADS:-8}"
export DT_SCREEN="${DT_SCREEN:-1024x768x24}"

INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}' || echo "127.0.0.1")
export INTERNAL_IP

SERVER_PORT="${SERVER_PORT:-27015}"
INFO_PORT="${INFO_PORT:-27016}"
CONTROL_PORT="${CONTROL_PORT:-27017}"
MANAGER_PORT="${MANAGER_PORT:-8080}"
MAP_PORT="${MAP_PORT:-8090}"
USE_WEB_MANAGER="${USE_WEB_MANAGER:-true}"

export DT_MANAGER_PORT="${MANAGER_PORT}"
export DT_MAP_PORT="${MAP_PORT}"
export DT_RUN_SCRIPT="${DTSERVER_SCRIPTS}/run.sh"
export DT_CTL_BIN="${DTSERVER_SCRIPTS}/dtctl"

APP_PID=""

# ----------------------------
# Graceful Shutdown Handler
# ----------------------------
shutdown_handler() {
    echo ""
    echo "${BLUE}┌─ ${CYAN}${BOLD}Shutting Down${NC}"
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        print_step "Sending graceful stop signal (PID ${APP_PID})..."
        kill -TERM "${APP_PID}" 2>/dev/null || true
        wait "${APP_PID}" 2>/dev/null || true
        print_ok "Dirt Town server stopped cleanly"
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
print_box_line "DIRT TOWN DEDICATED SERVER" "${CYAN}${BOLD}"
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
VK_DEV=$(vulkaninfo --summary 2>/dev/null | grep -m1 'deviceName' | sed 's/.*=[[:space:]]*//' || echo "llvmpipe (CPU)")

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
print_ok "Vulkan:       ${WHITE}${VK_DEV}${NC}"
print_ok "CPU Threads:  ${WHITE}LP_NUM_THREADS=${LP_NUM_THREADS}${NC}"
print_ok "Web Manager:  ${WHITE}${USE_WEB_MANAGER} (port ${MANAGER_PORT})${NC}"
echo "${BLUE}└─${NC}"
echo ""

# ----------------------------
# Wine Prefix & Dist DLL Overlay (strictly inside /home/container)
# ----------------------------
echo "${BLUE}┌─ ${CYAN}${BOLD}Preparing Server Environment${NC}"
mkdir -p "${DTSERVER_DIR}" "${DTSERVER_DIST}" "${DTSERVER_SCRIPTS}"

if [[ ! -f "${WINEPREFIX}/system.reg" ]]; then
    print_step "Syncing pre-built Wine 11 prefix (vcrun2022 + vkd3d-proton + DXVK) into /home/container/.wine..."
    cp -a /opt/dtserver/prefix-template "${WINEPREFIX}"
    print_ok "Wine prefix ready in ${WINEPREFIX}"
else
    print_ok "Using existing Wine prefix in ${WINEPREFIX}"
fi

if [[ -d "${DTSERVER_DIST}" ]] && find "${DTSERVER_DIST}" -maxdepth 1 -type f -name '*.dll' | grep -q .; then
    print_step "Overlaying custom shim & GNS DLLs from /home/container/dist/ into /home/container/game/..."
    cp -f "${DTSERVER_DIST}"/*.dll "${DTSERVER_DIR}/"
    print_ok "DLL overlay applied"
fi

# Verify required game & shim files
MISSING=0
if [[ ! -f "${DTSERVER_DIR}/dirttown.exe" ]]; then
    print_error "Missing /home/container/game/dirttown.exe — upload your Dirt Town game files (Steam AppID 5275590) to /home/container/game/."
    MISSING=1
fi
if [[ ! -f "${DTSERVER_DIR}/GameNetworkingSockets.dll" ]]; then
    print_warn "GameNetworkingSockets.dll not found in /home/container/game/ — upload your built steam_api64.dll + GNS DLLs to /home/container/dist/."
fi

# Generate initial dtserver.toml if missing
TOML_FILE="${DTSERVER_DIR}/dtserver.toml"
if [[ ! -f "${TOML_FILE}" ]]; then
    print_step "Generating initial /home/container/game/dtserver.toml..."
    EFF_IP="${PUBLIC_IP:-${INTERNAL_IP}}"
    cat > "${TOML_FILE}" <<TOML
[server]
name = "${SERVER_NAME:-Dirt Town dedicated server}"
public_ip = "${EFF_IP}"
bind_ip = "0.0.0.0"
game_port = ${SERVER_PORT}
info_port = ${INFO_PORT}
control_port = ${CONTROL_PORT}
control_password = "${CONTROL_PASSWORD:-}"
motd = "${SERVER_MOTD:-Welcome! Be nice to the dirt.}"
player_cap = ${PLAYER_CAP:-5}
hide_server = ${HIDE_SERVER:-true}
ban_file = "bans.txt"
log_file = "dtserver.log"
log_max_mb = 20
gns_dll = "GameNetworkingSockets.dll"
stdin_console = false
data_dir = "serverdata"

[steam]
app_id = 5275590
build_id = ${BUILD_ID:-0}
beta_name = ""
language = "english"

[net]
map_address_only_players = true
connect_timeout_ms = 10000
connected_timeout_ms = 20000

[host]
site = "${HOST_SITE:-flower_hill}"
save = "${HOST_SAVE:-}"

[render]
offscreen = true
draw = false
max_fps = ${MAX_FPS:-30}
low_settings = true

[map]
enabled = ${MAP_ENABLED:-true}
interval_s = 2
ground_interval_s = 2
ground_cell_m = 1.0
TOML
    print_ok "Generated dtserver.toml (site=${HOST_SITE:-flower_hill}, game_port=${SERVER_PORT})"
else
    print_ok "Using existing dtserver.toml"
fi
echo "${BLUE}└─${NC}"
echo ""

if [[ "${MISSING}" -eq 1 && "${USE_WEB_MANAGER,,}" != "true" ]]; then
    print_error "Cannot start directly without dirttown.exe. Upload files or enable USE_WEB_MANAGER=true."
    exit 1
fi

# ----------------------------
# Startup Execution
# ----------------------------
PARSED_STARTUP=$(echo "${STARTUP:-}" | sed -e 's/{{/${/g' -e 's/}}/}/g')
if [[ -n "${PARSED_STARTUP}" ]]; then
    eval "MODIFIED_STARTUP=\"${PARSED_STARTUP}\""
elif [[ "${USE_WEB_MANAGER,,}" == "true" && -f "${DTSERVER_SCRIPTS}/manager/dtmanager.py" ]]; then
    MODIFIED_STARTUP="python3 ${DTSERVER_SCRIPTS}/manager/dtmanager.py"
else
    MODIFIED_STARTUP="${DTSERVER_SCRIPTS}/run.sh"
fi

echo "${BLUE}┌─ ${CYAN}${BOLD}Starting Dirt Town Server${NC}"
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

exit "${EXIT_CODE}"
