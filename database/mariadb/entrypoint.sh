#!/bin/bash

# ----------------------------
# Colors via tput (with fallback to basic ANSI)
# ----------------------------
if tput setaf 1 >/dev/null 2>&1; then
    RED=$(tput setaf 1)
    GREEN=$(tput setaf 2)
    YELLOW=$(tput setaf 3)
    BLUE=$(tput setaf 4)
    CYAN=$(tput setaf 6)
    NC=$(tput sgr0)
else
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    NC='\033[0m'
fi

# ----------------------------
# Functions
# ----------------------------
msg() {
    local color="$1"
    shift
    local c
    case "$color" in
        RED) c="$RED";;
        GREEN) c="$GREEN";;
        YELLOW) c="$YELLOW";;
        BLUE) c="$BLUE";;
        CYAN) c="$CYAN";;
        *) c="$NC";;
    esac
    printf "%b\n" "${c}$*${NC}"
}

line() {
    local color="${1:-BLUE}"
    local term_width
    term_width=$(tput cols 2>/dev/null || echo 70)
    [ "$term_width" -gt 100 ] && term_width=100
    [ "$term_width" -lt 40 ] && term_width=70
    local sep
    sep=$(printf '%*s' "$term_width" '' | tr ' ' '-')
    local c
    case "$color" in
        RED) c="$RED";;
        GREEN) c="$GREEN";;
        YELLOW) c="$YELLOW";;
        BLUE) c="$BLUE";;
        CYAN) c="$CYAN";;
        *) c="$NC";;
    esac
    printf "%b\n" "${c}${sep}${NC}"
}

detect_virt() {
    local vm=""

    if command -v systemd-detect-virt >/dev/null 2>&1; then
        local raw_vm
        raw_vm=$(systemd-detect-virt --vm 2>/dev/null || true)
        [ "$raw_vm" != "none" ] && [ -n "$raw_vm" ] && vm="$raw_vm"
    fi

    if [ -z "$vm" ] && grep -qi "microsoft" /proc/version 2>/dev/null; then
        vm="WSL2"
    fi

    if [ -z "$vm" ]; then
        local dmi_str=""
        for d in /sys/class/dmi/id /sys/devices/virtual/dmi/id; do
            if [ -d "$d" ]; then
                dmi_str="$(cat "$d/product_name" "$d/sys_vendor" "$d/bios_vendor" 2>/dev/null || true)"
                break
            fi
        done
        case "$dmi_str" in
            *KVM*|*Bochs*) vm="KVM";;
            *QEMU*) vm="QEMU";;
            *VMware*) vm="VMware";;
            *VirtualBox*|*innotek*) vm="VirtualBox";;
            *Hyper-V*|*Microsoft*) vm="Hyper-V";;
            *Xen*) vm="Xen";;
            *Amazon*|*EC2*) vm="KVM (AWS)";;
            *Google*) vm="KVM (GCP)";;
            *Proxmox*) vm="KVM (Proxmox)";;
        esac
    fi

    if [ -z "$vm" ] && [ -r /proc/device-tree/hypervisor/compatible ]; then
        local dt
        dt=$(cat /proc/device-tree/hypervisor/compatible 2>/dev/null || true)
        case "$dt" in
            *kvm*) vm="KVM";;
            *qemu*) vm="QEMU";;
            *xen*) vm="Xen";;
            *) [ -n "$dt" ] && vm="$dt";;
        esac
    fi

    if [ -z "$vm" ] && [ -r /proc/cpuinfo ]; then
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

    case "$vm" in
        kvm) vm="KVM";;
        qemu) vm="QEMU";;
        vmware) vm="VMware";;
        oracle) vm="VirtualBox";;
        microsoft) vm="Hyper-V";;
        xen) vm="Xen";;
        bochs) vm="Bochs";;
        parallels) vm="Parallels";;
        bhyve) vm="bhyve";;
        "") vm="Bare Metal";;
    esac

    echo "$vm"
}

gen_password() {
    LC_ALL=C tr -dc 'A-Za-z0-9@#%+=_' < /dev/urandom | head -c 24
}

sql_escape() {
    printf '%s' "$1" | sed "s/\\\\/\\\\\\\\/g; s/'/''/g"
}

validate_ident() {
    [[ "$1" =~ ^[a-zA-Z0-9_]+$ ]]
}

# ----------------------------
# System Info
# ----------------------------
KERNEL=$(uname -r)
VIRT=$(detect_virt)
LINUX=$(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME" || echo "Linux")
TIMEZONE=$(if [ -f /etc/timezone ]; then cat /etc/timezone; elif [ -L /etc/localtime ]; then readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||'; else echo "${TZ:-UTC}"; fi)
MARIADB_VER=$(if command -v mariadb >/dev/null 2>&1; then mariadb --version | head -n 1; elif command -v mysql >/dev/null 2>&1; then mysql --version | head -n 1; else echo "MariaDB not found"; fi)

# ----------------------------
# Banner
# ----------------------------
clear 2>/dev/null || true
line BLUE
msg RED "MariaDB Image by gOOvER - https://dsc.gg/goover"
msg RED "THIS IMAGE IS LICENSED UNDER AGPLv3"
line BLUE
msg YELLOW "Host System:"
msg YELLOW "  • Kernel:             ${RED}$KERNEL"
msg YELLOW "  • Virtualization:     ${RED}$VIRT"
line BLUE
msg YELLOW "Container System:"
msg YELLOW "  • Linux Distribution: ${RED}$LINUX"
msg YELLOW "  • Current timezone:   ${RED}$TIMEZONE"
msg YELLOW "  • MariaDB Version:    ${RED}${MARIADB_VER}"
line BLUE

# ----------------------------
# Environment
# ----------------------------
cd /home/container || exit 1

# Wait for the container to fully initialize
sleep 1

# Default the TZ environment variable to UTC
export TZ="${TZ:-UTC}"

# Set environment variable that holds the Internal Docker IP
INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2);exit}' || echo "127.0.0.1")
export INTERNAL_IP

# ----------------------------
# Prepare Startup Command
# ----------------------------
MODIFIED_STARTUP=$(printf '%s\n' "${STARTUP}" | sed -e 's/{{/${/g' -e 's/}}/}/g')

# ----------------------------
# Managed MariaDB Lifecycle (when STARTUP invokes mariadbd/mysqld directly)
# ----------------------------
if [[ "${MODIFIED_STARTUP}" =~ (^|[[:space:]/])(mariadbd|mysqld)([[:space:]]|$) ]]; then
    MARIADBD=$(command -v mariadbd || command -v mysqld)
    MARIADB_INSTALL=$(command -v mariadb-install-db || command -v mysql_install_db)
    MARIADB_UPGRADE=$(command -v mariadb-upgrade || command -v mysql_upgrade)
    MARIADB_ADMIN=$(command -v mariadb-admin || command -v mysqladmin)

    CNF="/home/container/.my.cnf"
    DATADIR="/home/container/mariadb"
    SOCK="/home/container/run/mariadbd/mariadbd.sock"
    PIDFILE="/home/container/run/mariadbd/mariadbd.pid"
    CRED_FILE="/home/container/.credentials"
    VER_FILE="${DATADIR}/.mariadb_version"

    mkdir -p "${DATADIR}" \
             /home/container/run/mariadbd \
             /home/container/log/mariadb \
             /home/container/tmp \
             /home/container/backups

    # Remove stale socket/pid from any previous unclean shutdown
    rm -f "${SOCK}" "${PIDFILE}"

    CURRENT_VER=$("${MARIADBD}" --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || echo "unknown")

    # 1. First-Time Initialization
    if [ ! -d "${DATADIR}/mysql" ]; then
        line BLUE
        msg YELLOW "No MariaDB data directory found — initializing MariaDB ${CURRENT_VER}..."
        line BLUE

        INSTALL_ARGS=(--datadir="${DATADIR}" --auth-root-authentication-method=normal)
        [ -f "${CNF}" ] && INSTALL_ARGS=(--defaults-file="${CNF}" "${INSTALL_ARGS[@]}")
        "${MARIADB_INSTALL}" "${INSTALL_ARGS[@]}"

        ROOT_PASS="${MYSQL_ROOT_PASSWORD}"
        USER_PASS="${MYSQL_PASSWORD}"
        GENERATED_ANY=0

        if [ -z "${ROOT_PASS}" ]; then
            ROOT_PASS=$(gen_password)
            GENERATED_ANY=1
        fi

        if [ -n "${MYSQL_USER}" ] && [ -z "${USER_PASS}" ]; then
            USER_PASS=$(gen_password)
            GENERATED_ANY=1
        fi

        INIT_SQL="/home/container/tmp/init_bootstrap.sql"
        umask 077
        : > "${INIT_SQL}"

        ROOT_PASS_ESC=$(sql_escape "${ROOT_PASS}")
        cat >> "${INIT_SQL}" <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${ROOT_PASS_ESC}';
DELETE FROM mysql.user WHERE User='';
DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1', '%');
DELETE FROM mysql.proxies_priv WHERE Host NOT IN ('localhost', '127.0.0.1', '::1', '%');
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
SQL

        if [ "${ALLOW_REMOTE_ROOT}" = "1" ] || [ "${ALLOW_REMOTE_ROOT}" = "true" ]; then
            cat >> "${INIT_SQL}" <<SQL
CREATE USER IF NOT EXISTS 'root'@'%' IDENTIFIED BY '${ROOT_PASS_ESC}';
GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION;
SQL
        fi

        if [ -n "${MYSQL_DATABASE}" ]; then
            if validate_ident "${MYSQL_DATABASE}"; then
                cat >> "${INIT_SQL}" <<SQL
CREATE DATABASE IF NOT EXISTS \`${MYSQL_DATABASE}\` CHARACTER SET ${CHARACTER_SET:-utf8mb4} COLLATE ${COLLATION:-utf8mb4_unicode_ci};
SQL
            else
                msg RED "Warning: MYSQL_DATABASE '${MYSQL_DATABASE}' contains invalid characters (allowed: a-zA-Z0-9_). Skipping."
            fi
        fi

        if [ -n "${MYSQL_USER}" ]; then
            if validate_ident "${MYSQL_USER}"; then
                USER_HOST_ESC=$(sql_escape "${USER_HOST:-%}")
                USER_PASS_ESC=$(sql_escape "${USER_PASS}")
                cat >> "${INIT_SQL}" <<SQL
CREATE USER IF NOT EXISTS '${MYSQL_USER}'@'${USER_HOST_ESC}' IDENTIFIED BY '${USER_PASS_ESC}';
SQL
                if [ -n "${MYSQL_DATABASE}" ] && validate_ident "${MYSQL_DATABASE}"; then
                    cat >> "${INIT_SQL}" <<SQL
GRANT ALL PRIVILEGES ON \`${MYSQL_DATABASE}\`.* TO '${MYSQL_USER}'@'${USER_HOST_ESC}';
SQL
                else
                    cat >> "${INIT_SQL}" <<SQL
GRANT ALL PRIVILEGES ON *.* TO '${MYSQL_USER}'@'${USER_HOST_ESC}';
SQL
                fi
            else
                msg RED "Warning: MYSQL_USER '${MYSQL_USER}' contains invalid characters (allowed: a-zA-Z0-9_). Skipping."
            fi
        fi

        echo "FLUSH PRIVILEGES;" >> "${INIT_SQL}"

        msg YELLOW "Applying initial users, permissions, and database..."
        TEMP_ARGS=(--skip-networking --socket="${SOCK}" --pid-file="${PIDFILE}" --init-file="${INIT_SQL}")
        [ -f "${CNF}" ] && TEMP_ARGS=(--defaults-file="${CNF}" "${TEMP_ARGS[@]}")
        "${MARIADBD}" "${TEMP_ARGS[@]}" >/home/container/log/mariadb/init.log 2>&1 &
        TEMP_PID=$!

        for _ in $(seq 1 30); do
            if [ -S "${SOCK}" ] && "${MARIADB_ADMIN}" --socket="${SOCK}" -u root -p"${ROOT_PASS}" ping >/dev/null 2>&1; then
                break
            fi
            sleep 1
        done

        "${MARIADB_ADMIN}" --socket="${SOCK}" -u root -p"${ROOT_PASS}" shutdown >/dev/null 2>&1 || kill -TERM "${TEMP_PID}" 2>/dev/null || true
        wait "${TEMP_PID}" 2>/dev/null || true
        rm -f "${INIT_SQL}" "${SOCK}" "${PIDFILE}"

        echo "${CURRENT_VER}" > "${VER_FILE}"

        cat > "${CRED_FILE}" <<CREDS
# MariaDB Initial Credentials (generated at $(date -u +"%Y-%m-%d %H:%M:%S UTC"))
# Delete this file once you have stored your credentials safely!
ROOT_USER=root
ROOT_PASSWORD=${ROOT_PASS}
ALLOW_REMOTE_ROOT=${ALLOW_REMOTE_ROOT:-0}
MYSQL_DATABASE=${MYSQL_DATABASE:-}
MYSQL_USER=${MYSQL_USER:-}
MYSQL_PASSWORD=${USER_PASS:-}
USER_HOST=${USER_HOST:-%}
CREDS
        chmod 600 "${CRED_FILE}"

        line GREEN
        msg GREEN "MariaDB initialization complete!"
        if [ "${GENERATED_ANY}" = "1" ]; then
            msg YELLOW "Auto-generated credentials saved to /home/container/.credentials (chmod 600)."
        fi
        line GREEN
    fi

    # 2. Automatic mariadb-upgrade on Version Change
    if [ "${AUTO_UPGRADE:-1}" = "1" ] || [ "${AUTO_UPGRADE}" = "true" ]; then
        LAST_VER=""
        [ -f "${VER_FILE}" ] && LAST_VER=$(cat "${VER_FILE}")
        if [ -n "${CURRENT_VER}" ] && [ "${CURRENT_VER}" != "unknown" ] && [ "${LAST_VER}" != "${CURRENT_VER}" ]; then
            line BLUE
            msg YELLOW "MariaDB version change detected (${LAST_VER:-none} -> ${CURRENT_VER}) — running mariadb-upgrade..."
            line BLUE

            UPG_ARGS=(--skip-networking --skip-grant-tables --socket="${SOCK}" --pid-file="${PIDFILE}")
            [ -f "${CNF}" ] && UPG_ARGS=(--defaults-file="${CNF}" "${UPG_ARGS[@]}")
            "${MARIADBD}" "${UPG_ARGS[@]}" >/home/container/log/mariadb/upgrade.log 2>&1 &
            UPG_PID=$!

            for _ in $(seq 1 30); do
                if [ -S "${SOCK}" ] && "${MARIADB_ADMIN}" --socket="${SOCK}" ping >/dev/null 2>&1; then
                    break
                fi
                sleep 1
            done

            "${MARIADB_UPGRADE}" --socket="${SOCK}" --force || msg YELLOW "mariadb-upgrade finished with warnings (check logs)."
            "${MARIADB_ADMIN}" --socket="${SOCK}" shutdown >/dev/null 2>&1 || kill -TERM "${UPG_PID}" 2>/dev/null || true
            wait "${UPG_PID}" 2>/dev/null || true
            rm -f "${SOCK}" "${PIDFILE}"

            echo "${CURRENT_VER}" > "${VER_FILE}"
            msg GREEN "MariaDB upgrade to ${CURRENT_VER} completed."
        fi
    fi

    # 3. Dynamic InnoDB Buffer Pool Sizing
    BUFFER_POOL="${INNODB_BUFFER_POOL_SIZE:-auto}"
    if [ "${BUFFER_POOL}" = "auto" ]; then
        if [ -n "${SERVER_MEMORY}" ] && [ "${SERVER_MEMORY}" -gt 0 ] 2>/dev/null; then
            CALC_MB=$(( SERVER_MEMORY / 2 ))
            [ "${CALC_MB}" -lt 64 ] && CALC_MB=64
            BUFFER_POOL="${CALC_MB}M"
        else
            BUFFER_POOL="256M"
        fi
    fi
    export INNODB_BUFFER_POOL_SIZE="${BUFFER_POOL}"

    if [[ "${MODIFIED_STARTUP}" != *"--innodb-buffer-pool-size"* ]]; then
        MODIFIED_STARTUP="${MODIFIED_STARTUP} --innodb-buffer-pool-size=${BUFFER_POOL}"
    fi

    line BLUE
    msg CYAN "Starting MariaDB ${CURRENT_VER} on ${BIND_ADDRESS:-0.0.0.0}:${SERVER_PORT:-3306}"
    msg CYAN "InnoDB Buffer Pool: ${BUFFER_POOL} | Max Connections: ${MAX_CONNECTIONS:-150}"
    line BLUE
    msg CYAN ":/home/container$ ${MODIFIED_STARTUP}"

    # 4. Graceful Shutdown Wrapper (translate Pelican SIGINT/^C -> SIGTERM for mariadbd)
    SERVER_PID=""
    graceful_shutdown() {
        if [ -n "${SERVER_PID}" ] && kill -0 "${SERVER_PID}" 2>/dev/null; then
            msg YELLOW "Stop signal received — shutting down MariaDB gracefully..."
            kill -TERM "${SERVER_PID}" 2>/dev/null || true
            wait "${SERVER_PID}" 2>/dev/null || true
        fi
    }
    trap graceful_shutdown SIGINT SIGTERM

    bash -c "exec ${MODIFIED_STARTUP}" &
    SERVER_PID=$!
    wait "${SERVER_PID}"
    exit $?
fi

# ----------------------------
# Generic Startup Fallback
# ----------------------------
msg CYAN ":/home/container$ ${MODIFIED_STARTUP}"

if command -v bash >/dev/null 2>&1; then
    exec bash -c "${MODIFIED_STARTUP}"
else
    exec sh -c "${MODIFIED_STARTUP}"
fi
