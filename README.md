<div align="center">

# ⚡ VPS Bootstrap (`vps-bootstrap`)

**Automated Day-0 Linux Baseline Provisioning, Security Hardening & Zero-Dependency Host Initialization**

[![Platform](https://img.shields.io/badge/Platform-Debian%2011%2F12%20%7C%20Ubuntu%2020.04--24.04%20LTS-E95420?style=for-the-badge&logo=linux&logoColor=white)](#-supported-platforms)
[![Security Hardening](https://img.shields.io/badge/Security-UFW%20%2B%20Fail2Ban%20%2B%20Chroot-00b894?style=for-the-badge&logo=shield&logoColor=white)](#-security-architecture--hardening-steps)
[![IaC Paradigm](https://img.shields.io/badge/IaC-Zero--Dependency%20Bash-0984e3?style=for-the-badge&logo=gnu-bash&logoColor=white)](#-project-origin--evolution)
[![License: MIT](https://img.shields.io/badge/License-MIT-f1c40f?style=for-the-badge)](LICENSE)

<p align="center">
  <a href="#-quick-start">Quick Start</a> •
  <a href="#-user-roles--privilege-model">User Roles</a> •
  <a href="#-recommended-client-tooling">Client Tooling</a> •
  <a href="#-project-origin--evolution">Project Evolution</a> •
  <a href="#-firewall--network-matrix">Firewall Matrix</a> •
  <a href="#-post-provisioning-audit">Verification</a>
</p>

---

</div>

An idempotent, production-ready Bash automation suite engineered to initialize, harden, and bootstrap fresh **Debian** and **Ubuntu** cloud compute instances in under **90 seconds**.

It enforces a defensive security perimeter, eliminates manual configuration drift, provisions decoupled Role-Based Access Control (RBAC), isolates file transfers via SFTP chroot, optimizes kernel networking with TCP BBR, and handles modern OS distribution quirks—without requiring external control nodes, Python virtual environments, or heavy orchestration agents.

---

## 👥 User Roles & Privilege Model

Rather than sharing a flat `root` account, the bootstrap engine establishes discrete identities based on the **Principle of Least Privilege (PoLP)**:

| Account | Shell / Access Level | Group Mapping | Purpose & Design Scope |
| :--- | :--- | :--- | :--- |
| **`ssh_user`** | `/bin/bash` (Interactive) | `ssh-users`, `vpn-users`, `sudo`, `docker`* | **Primary Host Administrator.** Designated account for daily operations, service deployment, container management, and administrative elevation via passwordless `sudo`. |
| **`vpn_user`** | `/bin/bash` (Interactive) | `vpn-users`, `ssh-users`, `sudo`, `docker`* | **Service & Automation Operator.** A secondary decoupled shell identity used for dedicated VPN network management, tunneling daemons, or backup maintenance tasks. |
| **`sftp_user`** | `/usr/sbin/nologin` (Jailed) | `sftp-users` | **Restricted File Transfer Account.** Strictly bound to an OpenSSH chroot jail. Blocked from TTY shell allocations, interactive logins, port forwarding, and directory traversal beyond `/upload`. |
| **`root`** | `/bin/bash` (System) | `root` | **Host Superuser.** Password is synchronized/rotated during bootstrap; direct remote administrative work should be transitioned to `ssh_user`. |

*\*The `docker` group is assigned automatically if you opt into Docker CE installation.*

---

## 🔐 Recommended Client Tooling

To ensure a seamless, secure administrative workflow after running the setup, the following client toolset is recommended:

- **Credential Management:**  
  - Use **[KeePassXC](https://keepassxc.org/)** (local encrypted vault) or **[Bitwarden](https://bitwarden.com/)** (cloud-synchronized vault) to generate and store 20+ character passwords for `ssh_user`, `vpn_user`, `sftp_user`, and `root`. Avoid saving plain-text credentials in terminal notes or unencrypted files.
- **Terminal & Session Management:**  
  - On Windows/macOS, use **[MobaXterm](https://mobaxterm.mobatek.net/)**. It provides an integrated terminal client, an automatic graphical SFTP browser panel, multi-session tabs, and effortless handling of non-standard SSH ports (`8222`).

---

## 🔄 Project Origin & Evolution

This repository contains two iterations of the VPS provisioning workflow, both hardened with strict Bash error handling (`set -euo pipefail`), Ubuntu `ssh.socket` mitigation, `cloud-init` SSH drop-in overrides, and idempotent UFW resets:

- **`vps-setup.sh` (Lightweight Baseline):**  
  Streamlined operational script for rapid VPS initialization prior to deploying VPN servers and client tools. Focuses on core security hardening, RBAC, SFTP chroot, UFW, Fail2Ban, and optional Docker CE.
- **`vps-bootstrap.sh` (Production Release):**  
  Full-featured provisioning baseline. Extends `vps-setup.sh` with automatic UTC/NTP clock synchronization, kernel-level network tuning (**TCP BBR + `fq` + 16 MB socket buffers**), and automatic SSH key propagation from `/root/.ssh/authorized_keys` to newly created shell accounts.

### Side-by-Side Comparison

| Architectural Feature | `vps-setup.sh` (Lightweight) | `vps-bootstrap.sh` (Production) |
| :--- | :---: | :---: |
| **Strict Bash (`set -euo pipefail`)** | ✅ | ✅ |
| **Ubuntu `ssh.socket` & `cloud-init` Fix** | ✅ | ✅ |
| **Fail2Ban (`backend = systemd`)** | ✅ | ✅ |
| **Atomic Sudoers (`visudo -c`)** | ✅ | ✅ |
| **Docker CE + Log Rotation (`10m / 3`)** | ✅ | ✅ |
| **UTC Timezone & NTP Sync** | ❌ | ✅ |
| **Kernel Network Tuning (BBR + Buffers)** | ❌ | ✅ |
| **Root SSH Key Propagation** | ❌ | ✅ |

---

## 💻 Supported Platforms

<table>
  <thead>
    <tr>
      <th>Distribution</th>
      <th>Supported Releases</th>
      <th>Kernel Compatibility</th>
      <th>Verification Status</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><strong>Ubuntu</strong></td>
      <td><code>20.04 LTS</code>, <code>22.04 LTS</code>, <code>24.04 LTS</code></td>
      <td>Linux 5.4 — 6.8+</td>
      <td><code>Passed (Verified)</code></td>
    </tr>
    <tr>
      <td><strong>Debian</strong></td>
      <td><code>11 (Bullseye)</code>, <code>12 (Bookworm)</code></td>
      <td>Linux 5.10 — 6.1+</td>
      <td><code>Passed (Verified)</code></td>
    </tr>
  </tbody>
</table>

---

## 🛡 Security Architecture & Hardening Steps

```text
1. Pre-flight Checks    ▶  Validates EUID 0 (root), parses /etc/os-release, syncs UTC clock via NTP.
2. System Tooling       ▶  Installs core triage tools, ensures sudo fallback, cleans APT cache.
3. Network Tuning       ▶  Enables TCP BBR, fq qdisc, and 16 MB socket buffers via sysctl.d.
4. Identity (RBAC)      ▶  Provisions decoupled security groups (ssh-users, vpn-users, sftp-users).
5. SFTP Isolation       ▶  Applies strict root:root 755 chroot permissions with dedicated /upload dir.
6. Sudoers Protection   ▶  Creates /etc/sudoers.d/90-nopasswd and runs atomic visudo -c check.
7. SSH Daemon           ▶  Moves SSH to port 8222, overrides cloud-init, resolves ssh.socket conflict.
8. Network Perimeter    ▶  Resets & enforces UFW default-deny; exposes Web, DNS, SSH, and port pool.
9. Intrusion Prevention ▶  Deploys Fail2Ban with native systemd-journald backend (1h ban / 5 retries).
10. Container Engine    ▶  Optionally provisions Docker CE, Compose Plugin, and json-file log rotation.
```

---

## 🌐 Firewall & Network Matrix

```text
PORT          PROTOCOL     STATE        SERVICE / INTENT
--------------------------------------------------------------------------------
53            ANY          ALLOW        DNS Resolution Service
80            ANY          ALLOW        HTTP Ingress (ACME Challenges / Web)
443           ANY          ALLOW        HTTPS Ingress (TLS Termination)
8222          ANY          ALLOW        Hardened OpenSSH Daemon
8401-8410     ANY          ALLOW        Open Custom Services Pool (Any Traffic)
[ALL OTHER]   ANY          DENY         Default Incoming Drop Policy
```

> [!NOTE]
> All exposed ports are kept **below 10000** (`8222` for SSH, `8401–8410` for custom services) to stay out of high ephemeral ranges that are frequently flagged or throttled by ISP DPI heuristics.

Ports **8401 through 8410** are pre-configured to accept both TCP and UDP traffic without protocol restrictions. You can bind containers and services directly to this range:

- **Tunnels, Proxies & VPN Gateways:** AmneziaWG, WireGuard, OpenVPN, Shadowsocks, Xray / VLESS, sing-box.
- **Web Management Panels:** Portainer, Nginx Proxy Manager, Traefik Dashboard, Cockpit.
- **Monitoring & Observability:** Uptime Kuma, Netdata, Prometheus Node Exporter, Grafana.
- **Storage & File Sharing:** Filebrowser, Nextcloud, Syncthing, MinIO.
- **Network Diagnostics:** iPerf3 bandwidth testing, Speedtest Tracker.
- **Database & Cache GUIs:** pgAdmin, phpMyAdmin, RedisInsight.

### Adding Custom Ports

If you need to expose additional ports after running the script, use `ufw` directly:

```bash
# Allow a single port (TCP and UDP)
sudo ufw allow 8411 comment 'My custom service'

# Allow a specific protocol only
sudo ufw allow 51820/udp comment 'WireGuard'
sudo ufw allow 9000/tcp comment 'Portainer'

# Allow a custom port range
sudo ufw allow 8411:8420/tcp comment 'Extra TCP pool'

# Delete a rule by number
sudo ufw status numbered
sudo ufw delete <RULE_NUMBER>
```

To change the default port pool **before** running the script, edit the loop inside `configure_firewall()` in `vps-bootstrap.sh` (or `vps-setup.sh`):

```bash
for port in {8401..8410}; do
    ufw allow "$port" comment 'Custom service'
done
```

---

## 🚀 Quick Start

### Option A: Production Hardened Provisioning (Recommended)

```bash
# 1. Download and mark executable
curl -fsSL -o vps-bootstrap.sh [https://raw.githubusercontent.com/](https://raw.githubusercontent.com/)<YOUR_USER>/vps-bootstrap/main/vps-bootstrap.sh
chmod +x vps-bootstrap.sh

# 2. Run with root privileges
sudo ./vps-bootstrap.sh
```

### Option B: Lightweight Baseline

```bash
curl -fsSL -o vps-setup.sh [https://raw.githubusercontent.com/](https://raw.githubusercontent.com/)<YOUR_USER>/vps-bootstrap/main/vps-setup.sh
chmod +x vps-setup.sh
sudo ./vps-setup.sh
```

> [!TIP]
> During script execution, you will be prompted to set passwords for `ssh_user`, `vpn_user`, `sftp_user`, and `root`. Generate strong unique passwords in **Bitwarden** or **KeePassXC** beforehand to easily paste them during setup.

---

## 🔍 Post-Provisioning Audit

### Connecting with MobaXterm

1. Click **Session** ➔ **SSH**.
2. **Remote host:** `<HOST_IP>`
3. **Specify username:** check the box and enter `ssh_user` (or `sftp_user` for file browsing).
4. **Port:** change default `22` to **`8222`**.
5. Click **OK** and authenticate using the credentials stored in your password manager.

### Manual Verification via Terminal

```bash
# 1. Connect via SSH on the custom management port
ssh -p 8222 ssh_user@<HOST_IP>

# 2. Verify SFTP chroot boundary (interactive shell must terminate with code 1)
sftp -P 8222 sftp_user@<HOST_IP>
ssh -p 8222 sftp_user@<HOST_IP>

# 3. Check firewall rules
sudo ufw status verbose

# 4. Check Fail2Ban active jail
sudo fail2ban-client status sshd

# 5. Verify TCP BBR congestion control (vps-bootstrap.sh)
sysctl net.ipv4.tcp_congestion_control

# 6. Review bootstrap audit records
cat /var/log/vps_bootstrap.log
```

---

## 📁 Repository Structure

```text
vps-bootstrap/
├── .gitignore
├── LICENSE               # MIT License
├── README.md             # Comprehensive architecture & operational documentation
├── vps-setup.sh          # Lightweight script (rapid VPN host initialization)
└── vps-bootstrap.sh      # Production script (hardening + BBR network tuning)
```

---

## 📄 License

This project is licensed under the [MIT License](LICENSE) — free for use in personal, open-source, and commercial infrastructure.
