#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_NAME="$(basename "$0")"
readonly LOG_FILE="/var/log/vps_bootstrap.log"
readonly SSH_CONFIG="/etc/ssh/sshd_config"
readonly SSH_DROPIN="/etc/ssh/sshd_config.d/99-bootstrap.conf"
readonly SUDOERS_FILE="/etc/sudoers.d/90-nopasswd"
readonly FAIL2BAN_CONFIG="/etc/fail2ban/jail.local"
readonly SYSCTL_FILE="/etc/sysctl.d/99-vps-bootstrap.conf"

export DEBIAN_FRONTEND=noninteractive

ADMIN_USER="ssh_user"
CREATE_VPN_USER="n"
VPN_USER="vpn_user"
CREATE_SFTP_USER="y"
SFTP_USER="sftp_user"
SSH_PORT="8222"
ALLOW_ROOT_SSH="n"
DISABLE_PASSWORD_AUTH="n"
PASSWORDLESS_SUDO="n"
OPEN_WEB_PORTS="y"
CUSTOM_PORTS="8401-8410"
ENABLE_BBR="y"
INSTALL_DOCKER="y"

log_info()  { echo -e "[INFO]  $(date +'%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"; }
log_warn()  { echo -e "[WARN]  $(date +'%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"; }
log_error() { echo -e "[ERROR] $(date +'%Y-%m-%d %H:%M:%S') - $1" >&2 | tee -a "$LOG_FILE"; }

set_password_retry() {
    local user="$1"
    echo "--- Set password for $user ---"
    until passwd "$user"; do
        log_warn "Password update failed for '$user'. Please try again."
    done
}

ask_yn() {
    local prompt="$1"
    local default="$2"
    local reply=""
    read -r -p "${prompt} (y/n) [${default}]: " reply || true
    reply="${reply:-$default}"
    if [[ "$reply" =~ ^[Yy]$ ]]; then
        echo "y"
    else
        echo "n"
    fi
}

ask_username() {
    local prompt="$1"
    local default="$2"
    local reply=""
    while true; do
        read -r -p "${prompt} [${default}]: " reply || true
        reply="${reply:-$default}"
        if [[ "$reply" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
            echo "$reply"
            return 0
        fi
        echo "Invalid username. Use lowercase letters, digits, '-' or '_'." >&2
    done
}

collect_configuration() {
    echo "============================================================"
    echo "          VPS Bootstrap - Interactive Setup Wizard          "
    echo "   Press Enter to accept the default value in [brackets]    "
    echo "============================================================"
    echo ""

    ADMIN_USER="$(ask_username "Primary admin username" "$ADMIN_USER")"

    CREATE_VPN_USER="$(ask_yn "Create secondary service/VPN user?" "$CREATE_VPN_USER")"
    if [[ "$CREATE_VPN_USER" == "y" ]]; then
        VPN_USER="$(ask_username "Secondary user username" "$VPN_USER")"
    fi

    CREATE_SFTP_USER="$(ask_yn "Create isolated SFTP chroot user?" "$CREATE_SFTP_USER")"
    if [[ "$CREATE_SFTP_USER" == "y" ]]; then
        SFTP_USER="$(ask_username "SFTP user username" "$SFTP_USER")"
    fi

    while true; do
        local port_input=""
        read -r -p "Custom SSH port [${SSH_PORT}]: " port_input || true
        port_input="${port_input:-$SSH_PORT}"
        if [[ "$port_input" =~ ^[0-9]+$ ]] && (( port_input >= 1 && port_input <= 65535 )); then
            SSH_PORT="$port_input"
            break
        fi
        echo "Invalid port. Enter a number between 1 and 65535." >&2
    done

    ALLOW_ROOT_SSH="$(ask_yn "Allow direct root SSH login?" "$ALLOW_ROOT_SSH")"

    if [[ -s /root/.ssh/authorized_keys ]]; then
        DISABLE_PASSWORD_AUTH="$(ask_yn "SSH keys detected. Disable SSH password authentication?" "y")"
    else
        log_warn "No /root/.ssh/authorized_keys found. Keeping SSH password authentication enabled to prevent lockout."
        DISABLE_PASSWORD_AUTH="n"
    fi

    PASSWORDLESS_SUDO="$(ask_yn "Enable passwordless sudo (NOPASSWD) for %sudo?" "$PASSWORDLESS_SUDO")"
    OPEN_WEB_PORTS="$(ask_yn "Open standard Web ports (80, 443)?" "$OPEN_WEB_PORTS")"

    local ports_input=""
    read -r -p "Custom UFW ports/ranges (space-separated, e.g. '8401-8410 9000', or 'none') [${CUSTOM_PORTS}]: " ports_input || true
    CUSTOM_PORTS="${ports_input:-$CUSTOM_PORTS}"

    ENABLE_BBR="$(ask_yn "Enable TCP BBR & kernel network buffer tuning?" "$ENABLE_BBR")"
    INSTALL_DOCKER="$(ask_yn "Install Docker CE & Docker Compose Plugin?" "$INSTALL_DOCKER")"

    echo ""
    echo "-------------------- Configuration Summary --------------------"
    echo "Primary Admin User : ${ADMIN_USER}"
    echo "Secondary User     : $( [[ "$CREATE_VPN_USER" == "y" ]] && echo "$VPN_USER" || echo "Disabled" )"
    echo "SFTP Chroot User   : $( [[ "$CREATE_SFTP_USER" == "y" ]] && echo "$SFTP_USER" || echo "Disabled" )"
    echo "SSH Port           : ${SSH_PORT}"
    echo "Root SSH Login     : $( [[ "$ALLOW_ROOT_SSH" == "y" ]] && echo "Enabled" || echo "Disabled" )"
    echo "SSH Password Auth  : $( [[ "$DISABLE_PASSWORD_AUTH" == "y" ]] && echo "Disabled (Key-only)" || echo "Enabled" )"
    echo "Passwordless Sudo  : $( [[ "$PASSWORDLESS_SUDO" == "y" ]] && echo "Enabled" || echo "Disabled" )"
    echo "Web Ports          : $( [[ "$OPEN_WEB_PORTS" == "y" ]] && echo "80, 443" || echo "Disabled" )"
    echo "Custom Ports       : ${CUSTOM_PORTS}"
    echo "TCP BBR & Buffers  : $( [[ "$ENABLE_BBR" == "y" ]] && echo "Enabled" || echo "Disabled" )"
    echo "Docker CE          : $( [[ "$INSTALL_DOCKER" == "y" ]] && echo "Enabled" || echo "Disabled" )"
    echo "---------------------------------------------------------------"
    echo ""

    local confirm=""
    confirm="$(ask_yn "Proceed with provisioning?" "y")"
    if [[ "$confirm" != "y" ]]; then
        echo "Aborted by user."
        exit 0
    fi
}

check_environment() {
    if [[ "$EUID" -ne 0 ]]; then
        echo -e "[ERROR] This script requires root privileges. Execute with: sudo bash $SCRIPT_NAME" >&2
        exit 1
    fi

    log_info "Executing pre-flight checks..."

    if [[ ! -f /etc/os-release ]]; then
        log_error "/etc/os-release not detected. Target platform is unsupported."
        exit 1
    fi

    # shellcheck source=/dev/null
    source /etc/os-release
    case "$ID" in
        ubuntu|debian)
            log_info "Target platform validated: $PRETTY_NAME ($ID - ${VERSION_CODENAME:-unknown})"
            ;;
        *)
            log_error "Unsupported Linux distribution: '$ID'. Only Debian and Ubuntu are supported."
            exit 1
            ;;
    esac

    log_info "Configuring system clock and UTC timezone..."
    if command -v timedatectl >/dev/null 2>&1; then
        timedatectl set-timezone UTC || log_warn "Unable to set UTC timezone via timedatectl."
        timedatectl set-ntp true || log_warn "Unable to enable NTP via timedatectl."
    fi
}

install_base_packages() {
    log_info "Refreshing APT package repositories and applying security upgrades..."
    apt-get update -y
    apt-get upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"

    log_info "Installing core system utilities and security dependencies..."
    local base_packages=(
        sudo
        ufw
        fail2ban
        python3-systemd
        htop
        curl
        wget
        nano
        net-tools
        zip
        rsync
        apt-transport-https
        ca-certificates
        mtr-tiny
        traceroute
        gnupg
        lsb-release
    )

    apt-get install -y "${base_packages[@]}"
    apt-get autoremove -y
    apt-get clean

    if ! command -v sudo >/dev/null 2>&1; then
        log_error "Failed to locate 'sudo' binary after installation. Aborting."
        exit 1
    fi

    log_info "Base packages installed and verified successfully."
}

configure_sysctl() {
    if [[ "$ENABLE_BBR" != "y" ]]; then
        log_info "Skipping kernel network tuning."
        return 0
    fi

    log_info "Applying kernel network optimizations (TCP BBR and socket buffers)..."
    cat > "$SYSCTL_FILE" <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.somaxconn = 4096
EOF

    sysctl --system >/dev/null 2>&1 || log_warn "Some sysctl parameters could not be applied."
    log_info "Kernel network optimizations applied."
}

provision_shell_user() {
    local user="$1"
    if id "$user" >/dev/null 2>&1; then
        log_info "User '$user' already exists. Skipping creation."
    else
        adduser --gecos "" --disabled-password "$user"
        log_info "Created standard user: '$user'"
        set_password_retry "$user"
    fi

    if [[ -s /root/.ssh/authorized_keys ]]; then
        mkdir -p "/home/$user/.ssh"
        cp /root/.ssh/authorized_keys "/home/$user/.ssh/authorized_keys"
        chown -R "$user:$user" "/home/$user/.ssh"
        chmod 700 "/home/$user/.ssh"
        chmod 600 "/home/$user/.ssh/authorized_keys"
    fi
}

setup_users_and_groups() {
    log_info "Configuring RBAC groups..."
    local groups=("ssh-users" "vpn-users" "sftp-users")
    for group in "${groups[@]}"; do
        if getent group "$group" >/dev/null 2>&1; then
            log_info "Group '$group' already exists. Skipping."
        else
            groupadd "$group"
            log_info "Created security group: '$group'"
        fi
    done

    log_info "Provisioning system users..."
    provision_shell_user "$ADMIN_USER"
    usermod -aG ssh-users,sudo "$ADMIN_USER"

    if [[ "$CREATE_VPN_USER" == "y" ]]; then
        provision_shell_user "$VPN_USER"
        usermod -aG ssh-users,vpn-users "$VPN_USER"
    fi

    if [[ "$CREATE_SFTP_USER" == "y" ]]; then
        if id "$SFTP_USER" >/dev/null 2>&1; then
            log_info "User '$SFTP_USER' already exists. Skipping creation."
        else
            adduser --gecos "" --shell /usr/sbin/nologin --disabled-password "$SFTP_USER"
            log_info "Created SFTP-only user '$SFTP_USER' with non-interactive shell."
            set_password_retry "$SFTP_USER"
        fi
        usermod -aG sftp-users "$SFTP_USER"
    fi

    log_info "User groups and administrative assignments updated."
}

configure_sftp_chroot() {
    if [[ "$CREATE_SFTP_USER" != "y" ]]; then
        return 0
    fi

    log_info "Applying SFTP directory ownership and isolation permissions..."
    chown root:root "/home/$SFTP_USER"
    chmod 755 "/home/$SFTP_USER"

    mkdir -p "/home/$SFTP_USER/upload"
    chown "$SFTP_USER:sftp-users" "/home/$SFTP_USER/upload"
    chmod 775 "/home/$SFTP_USER/upload"
    log_info "SFTP Chroot directory layout verified (/home/$SFTP_USER/upload)."
}

configure_sudoers() {
    if [[ "$PASSWORDLESS_SUDO" != "y" ]]; then
        log_info "Keeping default password-protected sudo configuration."
        return 0
    fi

    log_info "Configuring passwordless sudo access for group '%sudo'..."
    mkdir -p /etc/sudoers.d
    cp /etc/sudoers "/etc/sudoers.bak.$(date +%F-%T)"

    cat > "$SUDOERS_FILE" <<'EOF'
%sudo ALL=(ALL) NOPASSWD: ALL
EOF
    chmod 440 "$SUDOERS_FILE"

    if ! visudo -c; then
        log_error "Syntax validation failed for $SUDOERS_FILE. Removing file to prevent lockout."
        rm -f "$SUDOERS_FILE"
        exit 1
    fi
    log_info "Sudoers syntax validated successfully."
}

configure_ssh() {
    log_info "Configuring OpenSSH daemon settings..."

    local backup_file="${SSH_CONFIG}.bak.$(date +%F-%T)"
    cp "$SSH_CONFIG" "$backup_file"

    local permit_root="no"
    [[ "$ALLOW_ROOT_SSH" == "y" ]] && permit_root="yes"

    local pass_auth="yes"
    [[ "$DISABLE_PASSWORD_AUTH" == "y" ]] && pass_auth="no"

    set_sshd_param() {
        local param="$1"
        local value="$2"
        if grep -qE "^#?${param}[[:space:]]" "$SSH_CONFIG"; then
            sed -i -E "s/^#?${param}[[:space:]].*/${param} ${value}/" "$SSH_CONFIG"
        else
            echo "${param} ${value}" >> "$SSH_CONFIG"
        fi
    }

    if [[ -d /etc/ssh/sshd_config.d ]]; then
        cat > "$SSH_DROPIN" <<EOF
Port ${SSH_PORT}
PermitRootLogin ${permit_root}
PasswordAuthentication ${pass_auth}
EOF
    else
        set_sshd_param "Port" "$SSH_PORT"
        set_sshd_param "PermitRootLogin" "$permit_root"
        set_sshd_param "PasswordAuthentication" "$pass_auth"
    fi

    if [[ "$CREATE_SFTP_USER" == "y" ]] && ! grep -q "Match Group sftp-users" "$SSH_CONFIG"; then
        cat <<'EOL' >> "$SSH_CONFIG"

Match Group sftp-users
    ChrootDirectory /home/%u
    ForceCommand internal-sftp
    AllowTcpForwarding no
    X11Forwarding no
    AllowAgentForwarding no
EOL
    fi

    if ! sshd -t; then
        log_error "SSHD configuration validation failed. Reverting from backup."
        cp "$backup_file" "$SSH_CONFIG"
        rm -f "$SSH_DROPIN"
        exit 1
    fi

    if systemctl is-active --quiet ssh.socket 2>/dev/null; then
        log_warn "Ubuntu systemd socket activation detected (ssh.socket). Migrating to standard service unit..."
        systemctl stop ssh.socket
        systemctl disable ssh.socket
    fi

    if systemctl cat ssh.service >/dev/null 2>&1; then
        systemctl enable ssh.service
        systemctl restart ssh.service
    else
        systemctl enable sshd.service
        systemctl restart sshd.service
    fi

    log_info "SSH service hardened and restarted on port $SSH_PORT."
}

configure_firewall() {
    log_info "Configuring Uncomplicated Firewall (UFW)..."

    if [[ -f /etc/default/ufw ]]; then
        sed -i 's/DEFAULT_FORWARD_POLICY="DROP"/DEFAULT_FORWARD_POLICY="ACCEPT"/' /etc/default/ufw
    fi

    ufw --force reset
    ufw default deny incoming
    ufw default allow outgoing

    ufw allow "${SSH_PORT}/tcp" comment 'Custom SSH'

    if [[ "$OPEN_WEB_PORTS" == "y" ]]; then
        ufw allow 80/tcp comment 'HTTP'
        ufw allow 443/tcp comment 'HTTPS'
    fi

    if [[ "$CUSTOM_PORTS" != "none" && -n "$CUSTOM_PORTS" ]]; then
        local -a port_entries=()
        read -r -a port_entries <<< "$CUSTOM_PORTS"
        for entry in "${port_entries[@]}"; do
            if [[ "$entry" =~ ^([0-9]+)-([0-9]+)$ ]]; then
                local range="${BASH_REMATCH[1]}:${BASH_REMATCH[2]}"
                ufw allow "${range}/tcp" comment 'Custom service range TCP'
                ufw allow "${range}/udp" comment 'Custom service range UDP'
            else
                ufw allow "$entry" comment 'Custom service'
            fi
        done
    fi

    ufw --force enable
    log_info "UFW active and rules committed."
}

configure_fail2ban() {
    log_info "Configuring Fail2Ban intrusion prevention..."

    cat > "$FAIL2BAN_CONFIG" <<EOF
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 5

[sshd]
enabled = true
port    = ${SSH_PORT}
backend = systemd
EOF

    systemctl enable fail2ban
    systemctl restart fail2ban
    log_info "Fail2Ban service active and monitoring SSH on port ${SSH_PORT}."
}

install_docker() {
    if [[ "$INSTALL_DOCKER" != "y" ]]; then
        log_info "Skipping Docker installation."
        return 0
    fi

    log_info "Preparing official Docker CE repository installation..."

    # shellcheck source=/dev/null
    source /etc/os-release
    local os_id="${ID}"
    local distro_codename="${VERSION_CODENAME:-$(lsb_release -cs)}"

    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL "https://download.docker.com/linux/${os_id}/gpg" | gpg --dearmor --yes -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg

    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
      https://download.docker.com/linux/${os_id} \
      ${distro_codename} stable" | \
      tee /etc/apt/sources.list.d/docker.list > /dev/null

    apt-get update -y
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    mkdir -p /etc/docker
    cat > /etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF

    usermod -aG docker "$ADMIN_USER" || true
    if [[ "$CREATE_VPN_USER" == "y" ]]; then
        usermod -aG docker "$VPN_USER" || true
    fi

    systemctl enable docker
    systemctl restart docker
    log_info "Docker CE & Compose Plugin installed and service enabled."
}

print_summary() {
    local server_ip=""
    server_ip="$(curl -fsS --max-time 3 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}' || echo "<HOST_IP>")"

    echo ""
    echo "============================================================"
    echo "               VPS Bootstrap Complete                       "
    echo "============================================================"
    echo "Connect via SSH : ssh -p ${SSH_PORT} ${ADMIN_USER}@${server_ip}"
    if [[ "$CREATE_SFTP_USER" == "y" ]]; then
        echo "Connect via SFTP: sftp -P ${SSH_PORT} ${SFTP_USER}@${server_ip}"
    fi
    echo "Audit Log       : ${LOG_FILE}"
    echo "============================================================"
}

main() {
    check_environment
    collect_configuration
    log_info "Starting baseline setup execution..."
    install_base_packages
    configure_sysctl
    setup_users_and_groups
    configure_sftp_chroot
    configure_sudoers
    configure_ssh
    configure_firewall
    configure_fail2ban
    install_docker
    log_info "VPS baseline setup execution complete. Review log at: $LOG_FILE"
    print_summary
}

main "$@"
