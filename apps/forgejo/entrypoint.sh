#!/usr/bin/env bash
# ------------------------------------------------
# Forgejo All-in-One Entrypoint (PostgreSQL 18 + Git LFS + Built-in SSH)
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
export FORGEJO_WORK_DIR="/home/container"
export FORGEJO_CUSTOM="/home/container/custom"
INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}' || echo "127.0.0.1")
export INTERNAL_IP

SERVER_PORT="${SERVER_PORT:-3000}"
DB_MODE="${DB_MODE:-embedded}"
PGDATA="${PGDATA:-/home/container/postgres_data}"
PG_SOCK="/tmp/pg_forgejo"
PG_LOG="/home/container/postgres.log"
PG_PORT="${PG_PORT:-${DB_PORT:-5432}}"

DB_HOST="${DB_HOST:-127.0.0.1}"
DB_NAME="${DB_NAME:-forgejo}"
DB_USER="${DB_USER:-forgejo}"
DB_PASS="${DB_PASS:-forgejo_local_pass}"

DISABLE_SSH="${DISABLE_SSH:-false}"
SSH_PORT="${SSH_PORT:-2222}"
LFS_ENABLED="${LFS_ENABLED:-true}"
ACTIONS_ENABLED="${ACTIONS_ENABLED:-true}"
PACKAGES_ENABLED="${PACKAGES_ENABLED:-true}"
DISABLE_REGISTRATION="${DISABLE_REGISTRATION:-false}"
AUTO_UPDATE="${AUTO_UPDATE:-0}"
FORGEJO_VERSION="${FORGEJO_VERSION:-latest}"

APP_PID=""
PG_STARTED=0

# ----------------------------
# Graceful Shutdown Handler
# ----------------------------
shutdown_handler() {
    echo ""
    echo "${BLUE}┌─ ${CYAN}${BOLD}Shutting Down${NC}"
    if [[ -n "${APP_PID}" ]] && kill -0 "${APP_PID}" 2>/dev/null; then
        print_step "Stopping Forgejo (PID ${APP_PID})..."
        kill -TERM "${APP_PID}" 2>/dev/null || true
        wait "${APP_PID}" 2>/dev/null || true
        print_ok "Forgejo stopped"
    fi

    if [[ "${PG_STARTED}" -eq 1 ]]; then
        print_step "Stopping embedded PostgreSQL 18..."
        pg_ctl -D "${PGDATA}" -m fast stop >/dev/null 2>&1 || true
        print_ok "PostgreSQL 18 stopped cleanly"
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

get_forgejo_version() {
    if [[ -x "/home/container/forgejo" ]]; then
        /home/container/forgejo --version 2>/dev/null | awk '{print $3}' | sed 's/+.*//' || echo "unknown"
    else
        echo "not installed"
    fi
}

# ----------------------------
# Header
# ----------------------------
FORGEJO_VER=$(get_forgejo_version)
clear 2>/dev/null || true
echo ""
echo "${BLUE}╔════════════════════════════════════════════════════════════════╗${NC}"
if [[ "${FORGEJO_VER}" != "unknown" && "${FORGEJO_VER}" != "not installed" ]]; then
    print_box_line "FORGEJO ALL-IN-ONE - v${FORGEJO_VER}" "${CYAN}${BOLD}"
else
    print_box_line "FORGEJO ALL-IN-ONE" "${CYAN}${BOLD}"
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
print_ok "Forgejo:      ${WHITE}v${FORGEJO_VER}${NC}"
print_ok "Git:          ${WHITE}$(git --version 2>/dev/null | awk '{print $3}' || echo 'unknown')${NC}"
print_ok "Git LFS:      ${WHITE}$(git-lfs --version 2>/dev/null | awk '{print $1}' | sed 's|git-lfs/||' || echo 'unknown')${NC}"
print_ok "PostgreSQL:   ${WHITE}$(postgres --version | awk '{print $3}')${NC}"
print_ok "DB Mode:      ${WHITE}${DB_MODE}${NC}"
if [[ "${DISABLE_SSH,,}" == "true" ]]; then
    print_ok "Built-in SSH: ${WHITE}disabled${NC}"
else
    print_ok "Built-in SSH: ${WHITE}enabled (port ${SSH_PORT})${NC}"
fi
echo "${BLUE}└─${NC}"
echo ""

# ----------------------------
# Optional Auto-Update
# ----------------------------
if [[ "${AUTO_UPDATE}" == "1" || "${AUTO_UPDATE,,}" == "true" ]] && [[ -z "${FORGEJO_VERSION}" || "${FORGEJO_VERSION}" == "latest" ]]; then
    echo "${BLUE}┌─ ${CYAN}${BOLD}Forgejo Auto-Update${NC}"
    ARCH=$([[ "$(uname -m)" == "x86_64" ]] && echo "amd64" || echo "arm64")
    LATEST_TAG=$(curl -fsSL "https://codeberg.org/api/v1/repos/forgejo/forgejo/releases/latest" 2>/dev/null | jq -r '.tag_name // empty' || true)
    LATEST_VER="${LATEST_TAG#v}"
    if [[ -n "${LATEST_VER}" && "${LATEST_VER}" != "${FORGEJO_VER}" ]]; then
        print_step "Updating Forgejo v${FORGEJO_VER} -> v${LATEST_VER} (${ARCH})..."
        BASE_URL="https://codeberg.org/forgejo/forgejo/releases/download/v${LATEST_VER}"
        BIN_NAME="forgejo-${LATEST_VER}-linux-${ARCH}"
        if curl -fsSL -o "/home/container/forgejo.new" "${BASE_URL}/${BIN_NAME}" && \
           curl -fsSL -o "/home/container/forgejo.new.sha256" "${BASE_URL}/${BIN_NAME}.sha256"; then
            EXPECTED_SHA=$(awk '{print $1}' "/home/container/forgejo.new.sha256")
            ACTUAL_SHA=$(sha256sum "/home/container/forgejo.new" | awk '{print $1}')
            if [[ -n "${EXPECTED_SHA}" && "${EXPECTED_SHA}" == "${ACTUAL_SHA}" ]]; then
                chmod +x "/home/container/forgejo.new"
                mv -f "/home/container/forgejo.new" "/home/container/forgejo"
                rm -f "/home/container/forgejo.new.sha256"
                FORGEJO_VER="${LATEST_VER}"
                print_ok "Updated to Forgejo v${FORGEJO_VER} (SHA256 verified)"
            else
                rm -f "/home/container/forgejo.new" "/home/container/forgejo.new.sha256"
                print_warn "SHA256 mismatch — keeping existing v${FORGEJO_VER}"
            fi
        else
            rm -f "/home/container/forgejo.new" "/home/container/forgejo.new.sha256"
            print_warn "Download failed — keeping existing v${FORGEJO_VER}"
        fi
    elif [[ -n "${LATEST_VER}" ]]; then
        print_ok "Forgejo v${FORGEJO_VER} is already up to date"
    else
        print_warn "Could not check latest Forgejo release — continuing with v${FORGEJO_VER}"
    fi
    echo "${BLUE}└─${NC}"
    echo ""
fi

if [[ ! -x "/home/container/forgejo" ]]; then
    print_error "Forgejo binary (/home/container/forgejo) not found. Please run Reinstall."
    exit 1
fi

# ----------------------------
# Embedded PostgreSQL 18
# ----------------------------
if [[ "${DB_MODE,,}" == "embedded" ]]; then
    echo "${BLUE}┌─ ${CYAN}${BOLD}Embedded PostgreSQL 18${NC}"
    mkdir -p "${PG_SOCK}"

    if [[ ! -s "${PGDATA}/PG_VERSION" ]]; then
        print_step "Initializing new PostgreSQL 18 data directory..."
        mkdir -p "${PGDATA}"
        chmod 700 "${PGDATA}"
        initdb -D "${PGDATA}" --encoding=UTF8 --locale=en_US.UTF-8 --auth=trust -U postgres >/dev/null 2>&1
        {
            echo "listen_addresses = '127.0.0.1'"
            echo "port = ${PG_PORT}"
            echo "unix_socket_directories = '${PG_SOCK}'"
            echo "max_connections = 100"
            echo "shared_buffers = 128MB"
        } >> "${PGDATA}/postgresql.conf"
        print_ok "PostgreSQL 18 initialized in ${PGDATA}"
    else
        if grep -qE '^port[[:space:]]*=' "${PGDATA}/postgresql.conf" 2>/dev/null; then
            sed -i -E "s|^port[[:space:]]*=.*|port = ${PG_PORT}|" "${PGDATA}/postgresql.conf"
        else
            echo "port = ${PG_PORT}" >> "${PGDATA}/postgresql.conf"
        fi
        if grep -qE '^unix_socket_directories[[:space:]]*=' "${PGDATA}/postgresql.conf" 2>/dev/null; then
            sed -i -E "s|^unix_socket_directories[[:space:]]*=.*|unix_socket_directories = '${PG_SOCK}'|" "${PGDATA}/postgresql.conf"
        else
            echo "unix_socket_directories = '${PG_SOCK}'" >> "${PGDATA}/postgresql.conf"
        fi
    fi

    if [[ -f "${PGDATA}/postmaster.pid" ]]; then
        OLD_PID=$(head -n 1 "${PGDATA}/postmaster.pid" 2>/dev/null || true)
        if [[ -n "${OLD_PID}" ]] && ! kill -0 "${OLD_PID}" 2>/dev/null; then
            print_warn "Removing stale postmaster.pid from previous unclean shutdown"
            rm -f "${PGDATA}/postmaster.pid"
        fi
    fi

    print_step "Starting PostgreSQL 18 on 127.0.0.1:${PG_PORT}..."
    pg_ctl -D "${PGDATA}" -l "${PG_LOG}" -o "-k ${PG_SOCK} -p ${PG_PORT}" start >/dev/null
    PG_STARTED=1

    for _ in $(seq 1 30); do
        if pg_isready -h "${PG_SOCK}" -p "${PG_PORT}" -U postgres >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done

    if ! pg_isready -h "${PG_SOCK}" -p "${PG_PORT}" -U postgres >/dev/null 2>&1; then
        print_error "PostgreSQL 18 failed to start — check ${PG_LOG}"
        tail -n 20 "${PG_LOG}" 2>/dev/null || true
        exit 1
    fi
    print_ok "PostgreSQL 18 is ready"

    ESC_PASS="${DB_PASS//\'/\'\'}"
    psql -q -h "${PG_SOCK}" -p "${PG_PORT}" -U postgres -d postgres <<SQL
SET client_min_messages TO warning;
DO \$\$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${DB_USER}') THEN
        CREATE ROLE "${DB_USER}" LOGIN PASSWORD '${ESC_PASS}';
    ELSE
        ALTER ROLE "${DB_USER}" WITH LOGIN PASSWORD '${ESC_PASS}';
    END IF;
END
\$\$;
SQL

    if ! psql -h "${PG_SOCK}" -p "${PG_PORT}" -U postgres -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1; then
        print_step "Creating database '${DB_NAME}'..."
        psql -q -h "${PG_SOCK}" -p "${PG_PORT}" -U postgres -d postgres -c "CREATE DATABASE \"${DB_NAME}\" OWNER \"${DB_USER}\" ENCODING 'UTF8';"
    fi
    print_ok "Database '${DB_NAME}' verified"
    echo "${BLUE}└─${NC}"
    echo ""
fi

# ----------------------------
# Forgejo Configuration (custom/app.ini)
# ----------------------------
echo "${BLUE}┌─ ${CYAN}${BOLD}Forgejo Configuration${NC}"
mkdir -p /home/container/custom /home/container/data/repositories /home/container/data/lfs /home/container/data/avatars /home/container/data/attachments /home/container/log

APP_INI="/home/container/custom/app.ini"
EFFECTIVE_DB_HOST="${DB_HOST}"
if [[ "${DB_MODE,,}" == "embedded" ]]; then
    EFFECTIVE_DB_HOST="127.0.0.1"
fi

EFFECTIVE_DOMAIN="${DOMAIN:-${INTERNAL_IP}}"
if [[ -n "${ROOT_URL:-}" ]]; then
    EFFECTIVE_ROOT_URL="${ROOT_URL}"
else
    EFFECTIVE_ROOT_URL="http://${EFFECTIVE_DOMAIN}:${SERVER_PORT}/"
fi

if [[ ! -f "${APP_INI}" ]]; then
    print_step "Generating initial custom/app.ini..."
    SECRET_KEY=$(openssl rand -hex 32)
    INTERNAL_TOKEN=$(/home/container/forgejo generate secret INTERNAL_TOKEN 2>/dev/null || openssl rand -hex 48)
    LFS_JWT_SECRET=$(/home/container/forgejo generate secret JWT_SECRET 2>/dev/null || openssl rand -base64 32 | tr -d '\n')

    cat > "${APP_INI}" <<INI
APP_NAME = ${APP_NAME:-Forgejo: Beyond coding. We Forge.}
RUN_USER = container
WORK_PATH = /home/container
RUN_MODE = prod

[database]
DB_TYPE = postgres
HOST = ${EFFECTIVE_DB_HOST}:${PG_PORT}
NAME = ${DB_NAME}
USER = ${DB_USER}
PASSWD = ${DB_PASS}
SCHEMA =
SSL_MODE = disable
LOG_SQL = false

[repository]
ROOT = /home/container/data/repositories

[server]
PROTOCOL = http
DOMAIN = ${EFFECTIVE_DOMAIN}
HTTP_ADDR = 0.0.0.0
HTTP_PORT = ${SERVER_PORT}
ROOT_URL = ${EFFECTIVE_ROOT_URL}
LOCAL_ROOT_URL = http://127.0.0.1:${SERVER_PORT}/
DISABLE_SSH = ${DISABLE_SSH}
START_SSH_SERVER = true
SSH_LISTEN_HOST = 0.0.0.0
SSH_PORT = ${SSH_PORT}
SSH_LISTEN_PORT = ${SSH_PORT}
LFS_START_SERVER = ${LFS_ENABLED}
LFS_JWT_SECRET = ${LFS_JWT_SECRET}
OFFLINE_MODE = true

[lfs]
PATH = /home/container/data/lfs

[security]
INSTALL_LOCK = true
SECRET_KEY = ${SECRET_KEY}
INTERNAL_TOKEN = ${INTERNAL_TOKEN}

[service]
DISABLE_REGISTRATION = ${DISABLE_REGISTRATION}
REQUIRE_SIGNIN_VIEW = false
REGISTER_EMAIL_CONFIRM = false
ENABLE_NOTIFY_MAIL = false

[actions]
ENABLED = ${ACTIONS_ENABLED}

[packages]
ENABLED = ${PACKAGES_ENABLED}

[log]
MODE = console
LEVEL = Info
ROOT_PATH = /home/container/log
INI
    chmod 600 "${APP_INI}"
    print_ok "Generated custom/app.ini (PostgreSQL 18, INSTALL_LOCK=true)"
else
    # Keep user edits intact, only sync panel port if changed
    if grep -qE '^HTTP_PORT[[:space:]]*=' "${APP_INI}" 2>/dev/null; then
        sed -i -E "s|^HTTP_PORT[[:space:]]*=.*|HTTP_PORT = ${SERVER_PORT}|" "${APP_INI}"
    fi
    print_ok "Using existing custom/app.ini"
fi

print_ok "Web UI:       ${WHITE}${EFFECTIVE_ROOT_URL}${NC}"
print_ok "Data Path:    ${WHITE}/home/container/data${NC}"
echo "${BLUE}└─${NC}"
echo ""

# ----------------------------
# Startup Execution
# ----------------------------
PARSED_STARTUP=$(echo "${STARTUP:-./forgejo web -p ${SERVER_PORT} -c /home/container/custom/app.ini}" | sed -e 's/{{/${/g' -e 's/}}/}/g')
eval "MODIFIED_STARTUP=\"${PARSED_STARTUP}\""

echo "${BLUE}┌─ ${CYAN}${BOLD}Starting Forgejo${NC}"
print_step "Command: ${WHITE}${MODIFIED_STARTUP}${NC}"
echo "${BLUE}└─${NC}"
echo ""

bash -c "${MODIFIED_STARTUP}" &
APP_PID=$!

set +e
wait "${APP_PID}"
EXIT_CODE=$?
set -e

if [[ "${PG_STARTED}" -eq 1 ]]; then
    pg_ctl -D "${PGDATA}" -m fast stop >/dev/null 2>&1 || true
fi

exit "${EXIT_CODE}"
