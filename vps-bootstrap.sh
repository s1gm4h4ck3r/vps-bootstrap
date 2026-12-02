#!/usr/bin/env bash
set -euo pipefail

readonly SCRIPT_NAME="$(basename "$0")"
readonly LOG_FILE="/var/log/vps_bootstrap.log"
readonly SSH_CONFIG="/etc/ssh/sshd_config"
readonly SSH_DROPIN="/etc/ssh/sshd_config.d/99-bootstrap.conf"
readonly SUDOERS_FILE="/etc/sudoers.d/90-nopasswd"
readonly FAIL2BAN_CONFIG="/etc/fail2ban/jail.local"
readonly SYSCTL_FILE="/etc/sysctl.d/99-vps-bootstrap.conf"
readonly SSH_PORT=8222

export DEBIAN_FRONTEND=noninteractive

log_info() {
    echo -e "[INFO]  $(date +'%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

log_warn() {
    echo -e "[WARN]  $(date +'%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

log_error() {
    echo -e "[ERROR] $(date +'%Y-%m-%d %H:%M:%S') - $1" >&2 | tee -a "$LOG_FILE"
}

check_environment() {
    log_info "Executing pre-flight checks..."

    if [[ "$EUID" -ne 0 ]]; then
        log_error "This script requires root privileges. Execute with: sudo bash $SCRIPT_NAME"
        exit 1
    fi

    if [[ ! -f /etc/os-release ]]; then
        log_error "/etc/os-release not detected. Target platform is unsupported."
        exit 1
    fi

    source /etc/os-release
    case "$ID" in
        ubuntu|debian)
            log_info "Target platform validated: $PRETTY_NAME ($ID - $VERSION_CODENAME)"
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
    apt-get upgrade -y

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

setup_users_and_groups() {
    log_info "Configuring RBAC groups..."
    local groups=("vpn-users" "ssh-users" "sftp-users")
    for group in "${groups[@]}"; do
        if getent group "$group" >/dev/null 2>&1; then
            log_info "Group '$group' already exists. Skipping."
        else
            groupadd "$group"
            log_info "Created security group: '$group'"
        fi
    done

    log_info "Provisioning system users..."

    local shell_users=("ssh_user" "vpn_user")
    for user in "${shell_users[@]}"; do
        if id "$user" >/dev/null 2>&1; then
            log_info "User '$user' already exists. Skipping creation."
        else
            adduser --gecos "" --disabled-password "$user"
            log_info "Created standard user: '$user'"
            echo "--- Set password for $user ---"
            passwd "$user"
        fi

        if [[ -f /root/.ssh/authorized_keys ]]; then
            mkdir -p "/home/$user/.ssh"
            cp /root/.ssh/authorized_keys "/home/$user/.ssh/authorized_keys"
            chown -R "$user:$user" "/home/$user/.ssh"
            chmod 700 "/home/$user/.ssh"
            chmod 600 "/home/$user/.ssh/authorized_keys"
        fi
    done

    if id "sftp_user" >/dev/null 2>&1; then
        log_info "User 'sftp_user' already exists. Skipping creation."
    else
        adduser --gecos "" --shell /usr/sbin/nologin --disabled-password sftp_user
        log_info "Created SFTP-only user 'sftp_user' with non-interactive shell."
        echo "--- Set password for sftp_user ---"
        passwd sftp_user
    fi

    echo "--- Set password for root user ---"
    passwd root

    usermod -aG vpn-users,ssh-users,sudo ssh_user
    usermod -aG vpn-users,ssh-users,sudo vpn_user
    usermod -aG sftp-users sftp_user
    log_info "User groups and administrative assignments updated."
}

configure_sftp_chroot() {
    log_info "Applying SFTP directory ownership and isolation permissions..."

    chown root:root /home/sftp_user
    chmod 755 /home/sftp_user

    mkdir -p /home/sftp_user/upload
    chown sftp_user:sftp-users /home/sftp_user/upload
    chmod 775 /home/sftp_user/upload
    log_info "SFTP Chroot directory layout verified (/home/sftp_user/upload)."
}

configure_sudoers() {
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

    set_sshd_param() {
        local param="$1"
        local value="$2"
        if grep -qE "^#?${param}" "$SSH_CONFIG"; then
            sed -i -E "s/^#?${param}.*/${param} ${value}/" "$SSH_CONFIG"
        else
            echo "${param} ${value}" >> "$SSH_CONFIG"
        fi
    }

    set_sshd_param "Port" "$SSH_PORT"
    set_sshd_param "PermitRootLogin" "yes"
    set_sshd_param "PasswordAuthentication" "yes"

    if [[ -d /etc/ssh/sshd_config.d ]]; then
        cat > "$SSH_DROPIN" <<EOF
Port ${SSH_PORT}
PermitRootLogin yes
PasswordAuthentication yes
EOF
    fi

    if ! grep -q "Match Group sftp-users" "$SSH_CONFIG"; then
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

    if systemctl list-unit-files | grep -q "^ssh\.service"; then
        systemctl enable ssh.service
        systemctl restart ssh.service
    else
        systemctl enable sshd.service
        systemctl restart sshd.service
    fi

    log_info "SSH service successfully hardened and restarted on port $SSH_PORT."
}

configure_firewall() {
    log_info "Configuring Uncomplicated Firewall (UFW)..."

    ufw --force reset
    ufw default deny incoming
    ufw default allow outgoing

    ufw allow 80 comment 'HTTP'
    ufw allow 443 comment 'HTTPS'
    ufw allow 53 comment 'DNS'
    ufw allow "$SSH_PORT" comment 'Custom SSH'

    for port in {8401..8410}; do
        ufw allow "$port" comment 'Custom service'
    done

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
    local install_docker_prompt=""
    read -r -p "Install Docker CE and Docker Compose Plugin? (y/n): " install_docker_prompt
    if [[ "$install_docker_prompt" =~ ^[Yy]$ ]]; then
        log_info "Preparing official Docker CE repository installation..."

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

        usermod -aG docker ssh_user || true
        usermod -aG docker vpn_user || true
        systemctl enable docker
        systemctl restart docker
        log_info "Docker CE & Compose Plugin installed and service enabled."
    else
        log_info "Skipping Docker installation."
    fi
}

main() {
    log_info "Starting baseline setup execution..."

    check_environment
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
}

main "$@"
