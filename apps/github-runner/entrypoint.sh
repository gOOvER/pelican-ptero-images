#!/usr/bin/env bash
# ------------------------------------------------
# GitHub Actions Self-Hosted Runner Entrypoint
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
# Environment & Defaults
# ----------------------------
export TZ="${TZ:-UTC}"
INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}' || echo "127.0.0.1")
export INTERNAL_IP

GITHUB_URL="${GITHUB_URL:-}"
GITHUB_PAT="${GITHUB_PAT:-}"
RUNNER_TOKEN="${RUNNER_TOKEN:-}"
RUNNER_NAME="${RUNNER_NAME:-pelican-$(hostname | cut -c1-12)}"
RUNNER_LABELS="${RUNNER_LABELS:-self-hosted,pelican,linux}"
RUNNER_GROUP="${RUNNER_GROUP:-Default}"
RUNNER_WORKDIR="${RUNNER_WORKDIR:-_work}"
EPHEMERAL="${EPHEMERAL:-false}"
DISABLE_AUTO_UPDATE="${DISABLE_AUTO_UPDATE:-false}"
DEREGISTER_ON_STOP="${DEREGISTER_ON_STOP:-true}"

APP_PID=""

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

    if [[ -z "${vm}" && -r /proc/device-tree/hypervisor/compatible ]]; then
        local dt
        dt=$(tr -d '\0' < /proc/device-tree/hypervisor/compatible 2>/dev/null || true)
        case "${dt}" in
            *kvm*) vm="KVM" ;;
            *qemu*) vm="QEMU" ;;
            *xen*) vm="Xen" ;;
            *) [[ -n "${dt}" ]] && vm="${dt}" ;;
        esac
    fi

    if [[ -z "${vm}" && -r /proc/cpuinfo ]]; then
        if grep -qi "QEMU Virtual CPU" /proc/cpuinfo 2>/dev/null; then
            vm="QEMU"
        elif grep -qi "Common KVM processor" /proc/cpuinfo 2>/dev/null; then
            vm="KVM"
        elif grep -qi "VMware" /proc/cpuinfo 2>/dev/null; then
            vm="VMware"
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
        bochs) vm="Bochs" ;;
        parallels) vm="Parallels" ;;
        bhyve) vm="bhyve" ;;
        "") vm="Bare Metal" ;;
    esac

    echo "${vm}"
}

get_runner_version() {
    if [[ -x "/home/container/bin/Runner.Listener" ]]; then
        /home/container/bin/Runner.Listener --version 2>/dev/null | head -n1 || echo "unknown"
    elif [[ -f "/home/container/.runner_version" ]]; then
        cat /home/container/.runner_version 2>/dev/null || echo "unknown"
    else
        echo "not installed"
    fi
}

# Resolve GitHub API path for registration/remove token from GITHUB_URL
resolve_api_base() {
    local url="${1%/}"
    local stripped="${url#https://github.com/}"
    stripped="${stripped#http://github.com/}"
    if [[ "${stripped}" == */* ]]; then
        echo "https://api.github.com/repos/${stripped}"
    else
        echo "https://api.github.com/orgs/${stripped}"
    fi
}

fetch_github_token() {
    local kind="$1" # registration-token or remove-token
    local api_base
    api_base=$(resolve_api_base "${GITHUB_URL}")
    local resp
    resp=$(curl -fsSL -X POST \
        -H "Accept: application/vnd.github+json" \
        -H "Authorization: Bearer ${GITHUB_PAT}" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "${api_base}/actions/runners/${kind}" 2>/dev/null || true)
    echo "${resp}" | jq -r '.token // empty' 2>/dev/null || true
}

# ----------------------------
# Graceful Shutdown & Auto-Deregister
# ----------------------------
shutdown_handler() {
    echo ""
    echo "${BLUE}┌─ ${CYAN}${BOLD}Shutting Down${NC}"
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        print_step "Stopping GitHub Actions Runner (PID ${APP_PID})..."
        kill -INT "${APP_PID}" 2>/dev/null || true
        wait "${APP_PID}" 2>/dev/null || true
        print_ok "Runner process stopped"
    fi

    if [[ "${DEREGISTER_ON_STOP,,}" == "true" && -n "${GITHUB_PAT}" && -f "/home/container/.runner" ]]; then
        print_step "Deregistering runner from GitHub..."
        local rem_token
        rem_token=$(fetch_github_token "remove-token")
        if [[ -n "${rem_token}" ]]; then
            ./config.sh remove --token "${rem_token}" >/dev/null 2>&1 || true
            print_ok "Runner deregistered cleanly"
        else
            print_warn "Could not obtain remove-token — skipping deregistration"
        fi
    fi
    echo "${BLUE}└─${NC}"
    exit 0
}
trap shutdown_handler SIGINT SIGTERM

# ----------------------------
# Header
# ----------------------------
RUNNER_VER=$(get_runner_version)
clear 2>/dev/null || true
echo ""
echo "${BLUE}╔════════════════════════════════════════════════════════════════╗${NC}"
if [[ "${RUNNER_VER}" != "unknown" && "${RUNNER_VER}" != "not installed" ]]; then
    print_box_line "GITHUB ACTIONS RUNNER - v${RUNNER_VER}" "${CYAN}${BOLD}"
else
    print_box_line "GITHUB ACTIONS RUNNER" "${CYAN}${BOLD}"
fi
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
print_ok "Runner:       ${WHITE}v${RUNNER_VER}${NC}"
print_ok "Node.js:      ${WHITE}$(node -v 2>/dev/null || echo 'unknown')${NC}"
print_ok "Python:       ${WHITE}$(python3 --version 2>/dev/null | awk '{print $2}' || echo 'unknown')${NC}"
print_ok "Git:          ${WHITE}$(git --version 2>/dev/null | awk '{print $3}' || echo 'unknown')${NC}"
print_ok "GitHub CLI:   ${WHITE}$(gh --version 2>/dev/null | head -n1 | awk '{print $3}' || echo 'unknown')${NC}"
echo "${BLUE}└─${NC}"
echo ""

if [[ ! -x "/home/container/config.sh" || ! -x "/home/container/run.sh" ]]; then
    print_error "GitHub Actions Runner binaries not found in /home/container. Please run Reinstall."
    exit 1
fi

# ----------------------------
# Runner Registration
# ----------------------------
echo "${BLUE}┌─ ${CYAN}${BOLD}Runner Configuration${NC}"
if [[ -z "${GITHUB_URL}" ]]; then
    print_error "GITHUB_URL is missing! Set it to https://github.com/<owner>/<repo> or https://github.com/<org>."
    echo "${BLUE}└─${NC}"
    exit 1
fi

NEED_CONFIG=0
if [[ ! -f "/home/container/.runner" ]]; then
    NEED_CONFIG=1
fi

if [[ "${NEED_CONFIG}" -eq 1 ]]; then
    REG_TOKEN="${RUNNER_TOKEN}"
    if [[ -n "${GITHUB_PAT}" ]]; then
        print_step "Requesting short-lived registration token via GITHUB_PAT..."
        REG_TOKEN=$(fetch_github_token "registration-token")
        if [[ -z "${REG_TOKEN}" ]]; then
            print_error "Failed to obtain registration token from GitHub API. Check GITHUB_PAT scopes (repo or admin:org) and GITHUB_URL."
            echo "${BLUE}└─${NC}"
            exit 1
        fi
        print_ok "Registration token obtained"
    fi

    if [[ -z "${REG_TOKEN}" ]]; then
        print_error "Neither GITHUB_PAT nor RUNNER_TOKEN is set in Startup variables."
        echo "${BLUE}└─${NC}"
        exit 1
    fi

    CONFIG_ARGS=(
        --unattended
        --replace
        --url "${GITHUB_URL}"
        --token "${REG_TOKEN}"
        --name "${RUNNER_NAME}"
        --labels "${RUNNER_LABELS}"
        --work "${RUNNER_WORKDIR}"
    )

    if [[ -n "${RUNNER_GROUP}" && "${RUNNER_GROUP}" != "Default" ]]; then
        CONFIG_ARGS+=(--runnergroup "${RUNNER_GROUP}")
    fi
    if [[ "${EPHEMERAL,,}" == "true" ]]; then
        CONFIG_ARGS+=(--ephemeral)
    fi
    if [[ "${DISABLE_AUTO_UPDATE,,}" == "true" ]]; then
        CONFIG_ARGS+=(--disableupdate)
    fi

    print_step "Registering runner '${RUNNER_NAME}' for ${GITHUB_URL}..."
    ./config.sh "${CONFIG_ARGS[@]}"
    print_ok "Runner registered successfully"
else
    print_ok "Using existing runner registration (.runner)"
fi

print_ok "Target URL:   ${WHITE}${GITHUB_URL}${NC}"
print_ok "Runner Name:  ${WHITE}${RUNNER_NAME}${NC}"
print_ok "Labels:       ${WHITE}${RUNNER_LABELS}${NC}"
print_ok "Ephemeral:    ${WHITE}${EPHEMERAL}${NC}"
echo "${BLUE}└─${NC}"
echo ""

# ----------------------------
# Start Runner
# ----------------------------
echo "${BLUE}┌─ ${CYAN}${BOLD}Starting GitHub Actions Runner${NC}"
print_step "Command: ${WHITE}./run.sh${NC}"
echo "${BLUE}└─${NC}"
echo ""

./run.sh &
APP_PID=$!

set +e
wait "${APP_PID}"
EXIT_CODE=$?
set -e

exit "${EXIT_CODE}"
