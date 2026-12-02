<div align="center">

# ⚡ VPS Bootstrap (`vps-bootstrap`)

**Automated Day-0 Linux Baseline Provisioning, Security Hardening & Zero-Dependency Host Initialization**

[![Platform](https://img.shields.io/badge/Platform-Debian%2011%2F12%20%7C%20Ubuntu%2020.04--24.04%20LTS-E95420?style=for-the-badge&logo=linux&logoColor=white)](#-supported-platforms)
[![Security Hardening](https://img.shields.io/badge/Security-UFW%20%2B%20Fail2Ban%20%2B%20Chroot-00b894?style=for-the-badge&logo=shield&logoColor=white)](#-security-architecture--hardening-steps)
[![IaC Paradigm](https://img.shields.io/badge/IaC-Zero--Dependency%20Bash-0984e3?style=for-the-badge&logo=gnu-bash&logoColor=white)](#-two-provisioning-modes)
[![License: MIT](https://img.shields.io/badge/License-MIT-f1c40f?style=for-the-badge)](LICENSE)

<p align="center">
  <a href="#-quick-start">Quick Start</a> •
  <a href="#-two-provisioning-modes">Provisioning Modes</a> •
  <a href="#-user-roles--privilege-model">User Roles</a> •
  <a href="#-recommended-client-tooling">Client Tooling</a> •
  <a href="#-firewall--network-matrix">Firewall Matrix</a> •
  <a href="#-post-provisioning-audit">Verification</a>
</p>

---

</div>

An idempotent, production-ready Bash automation suite engineered to initialize, harden, and bootstrap fresh **Debian** and **Ubuntu** cloud compute instances in under **90 seconds**.

It enforces a defensive security perimeter, eliminates manual configuration drift, provisions decoupled Role-Based Access Control (RBAC), isolates file transfers via SFTP chroot, optimizes kernel networking with TCP BBR, and handles modern OS distribution quirks—without requiring external control nodes, Python virtual environments, or heavy orchestration agents.

---

## 🔄 Two Provisioning Modes

This repository provides two distinct scripts tailored to different workflows, both hardened with strict Bash error handling (`set -euo pipefail`), Ubuntu `ssh.socket` mitigation, `cloud-init` SSH drop-in overrides, Docker log rotation, and idempotent UFW resets:

- **`vps-bootstrap.sh` (Universal Interactive Wizard — Recommended):**  
  Designed for any user or infrastructure setup. Launches an interactive setup wizard with smart defaults (`Enter` to accept) allowing full customization of usernames, optional roles (secondary user, SFTP chroot), SSH port, root SSH login policy, UFW port ranges, TCP BBR tuning, and Docker CE installation. Prints a configuration summary before execution and outputs ready-to-use connection commands with the server's public IP upon completion.
- **`vps-setup.sh` (Opinionated Zero-Config Preset):**  
  A fast, pre-configured personal baseline with fixed defaults (`ssh_user`, `vpn_user`, `sftp_user`, SSH on `8222`, service pool `8401–8410`) for rapid VPN node deployment without interactive configuration prompts.

### Side-by-Side Comparison

| Feature | `vps-setup.sh` (Personal Preset) | `vps-bootstrap.sh` (Interactive Wizard) |
| :--- | :---: | :---: |
| **Setup Flow** | Zero-config (fixed defaults) | Interactive wizard + pre-flight summary |
| **Custom Usernames & Optional Roles** | ❌ Fixed (`ssh_user`, `vpn_user`, `sftp_user`) | ✅ Fully customizable / toggleable |
| **Custom SSH Port & Root Login Toggle** | ❌ Fixed (`8222`, root enabled) | ✅ User-defined port & root policy |
| **Custom UFW Ports / Ranges Input** | ❌ Fixed (`8401–8410`) | ✅ Custom ports, protocols & ranges |
| **UTC Timezone & NTP Sync** | ❌ | ✅ |
| **Kernel Network Tuning (TCP BBR + Buffers)** | ❌ | ✅ Optional toggle |
| **Root SSH Key Propagation** | ❌ | ✅ Automatic |
| **Post-Install Connection Summary (IP)** | ❌ | ✅ |
| **Hardening Core (UFW, Fail2Ban, SFTP, Docker)** | ✅ | ✅ |

---

## 👥 User Roles & Privilege Model

Rather than sharing a flat `root` account, the suite establishes discrete identities based on the **Principle of Least Privilege (PoLP)** *(usernames and optional roles can be customized in `vps-bootstrap.sh`)*:

| Default Account | Shell / Access Level | Group Mapping | Purpose & Design Scope |
| :--- | :--- | :--- | :--- |
| **`ssh_user`** | `/bin/bash` (Interactive) | `ssh-users`, `vpn-users`, `sudo`, `docker`* | **Primary Host Administrator.** Designated account for daily operations, service deployment, container management, and administrative elevation via passwordless `sudo`. |
| **`vpn_user`** | `/bin/bash` (Interactive) | `vpn-users`, `ssh-users`, `sudo`, `docker`* | **Service & Automation Operator.** Optional secondary decoupled shell identity used for dedicated VPN network management, tunneling daemons, or backup maintenance tasks. |
| **`sftp_user`** | `/usr/sbin/nologin` (Jailed) | `sftp-users` | **Restricted File Transfer Account.** Optional account strictly bound to an OpenSSH chroot jail. Blocked from TTY shell allocations, interactive logins, port forwarding, and directory traversal beyond `/upload`. |
| **`root`** | `/bin/bash` (System) | `root` | **Host Superuser.** Password is rotated during bootstrap; direct remote SSH login can be disabled directly in the `vps-bootstrap.sh` wizard. |

*\*The `docker` group is assigned automatically if you opt into Docker CE installation.*

---

## 🔐 Recommended Client Tooling

To ensure a seamless, secure administrative workflow after running the setup, the following client toolset is recommended:

- **Credential Management:**  
  - Use **[KeePassXC](https://keepassxc.org/)** (local encrypted vault) or **[Bitwarden](https://bitwarden.com/)** (cloud-synchronized vault) to generate and store 20+ character passwords for your accounts. Avoid saving plain-text credentials in terminal notes or unencrypted files.
- **Terminal & Session Management:**  
  - On Windows/macOS, use **[MobaXterm](https://mobaxterm.mobatek.net/)**. It provides an integrated terminal client, an automatic graphical SFTP browser panel, multi-session tabs, and effortless handling of custom SSH ports (default `8222`).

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

## 📦 Pre-installed Tooling & Dependencies

Both scripts automatically update system repositories and install an essential set of administrative, security, and network diagnostic packages (followed by `apt-get autoremove` and `apt-get clean`):

| Category | Installed Packages | Purpose |
| :--- | :--- | :--- |
| **Security & Access** | `sudo`, `ufw`, `fail2ban`, `python3-systemd`, `gnupg`, `ca-certificates` | Privilege elevation, host firewall, journald-backed brute-force protection, and GPG key verification. |
| **Network Diagnostics** | `net-tools`, `mtr-tiny`, `traceroute`, `curl`, `wget` | Interface inspection (`ifconfig`, `netstat`), packet loss/routing analysis, and HTTP/API transfers. |
| **System & File Ops** | `htop`, `nano`, `rsync`, `zip`, `lsb-release`, `apt-transport-https` | Process monitoring, CLI text editing, incremental backups, archiving, and OS release detection. |

---

## 🛡 Security Architecture & Hardening Steps

```text
1. Pre-flight & Wizard  ▶  Validates EUID 0 (root), parses /etc/os-release, syncs UTC/NTP, collects config.
2. System Tooling       ▶  Installs core triage tools, ensures sudo fallback, cleans APT cache.
3. Network Tuning       ▶  Enables TCP BBR, fq qdisc, and 16 MB socket buffers via sysctl.d.
4. Identity (RBAC)      ▶  Provisions decoupled security groups and copies root SSH keys to shell users.
5. SFTP Isolation       ▶  Applies strict root:root 755 chroot permissions with dedicated /upload dir.
6. Sudoers Protection   ▶  Creates /etc/sudoers.d/90-nopasswd and runs atomic visudo -c check.
7. SSH Daemon           ▶  Applies custom SSH port, overrides cloud-init, resolves ssh.socket conflict.
8. Network Perimeter    ▶  Resets & enforces UFW default-deny; exposes Web, DNS, SSH, and custom pool.
9. Intrusion Prevention ▶  Deploys Fail2Ban with native systemd-journald backend (1h ban / 5 retries).
10. Container Engine    ▶  Optionally provisions Docker CE, Compose Plugin, and json-file log rotation.
```

---

## 🌐 Firewall & Network Matrix

Default port layout (all ports are customizable during the `vps-bootstrap.sh` wizard):

```text
PORT          PROTOCOL     STATE        SERVICE / INTENT
--------------------------------------------------------------------------------
53            ANY          ALLOW        DNS Resolution Service
80            ANY          ALLOW        HTTP Ingress (ACME Challenges / Web)
443           ANY          ALLOW        HTTPS Ingress (TLS Termination)
8222          ANY          ALLOW        Hardened OpenSSH Daemon (Default)
8401-8410     ANY          ALLOW        Open Custom Services Pool (Any Traffic)
[ALL OTHER]   ANY          DENY         Default Incoming Drop Policy
```

> [!NOTE]
> All default ports are kept **below 10000** (`8222` for SSH, `8401–8410` for custom services) to stay out of high ephemeral ranges that are frequently flagged or throttled by ISP DPI heuristics.

Ports **8401 through 8410** accept both TCP and UDP traffic without protocol restrictions.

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

When running **`vps-bootstrap.sh`**, you can also enter custom ports and ranges directly in the wizard prompt (e.g., `8401-8410 51820/udp 9000/tcp`).

---

## 🚀 Quick Start

### Option A: Universal Interactive Wizard (Recommended)

```bash
# 1. Download and mark executable
curl -fsSL -o vps-bootstrap.sh https://raw.githubusercontent.com/s1gm4h4ck3r/vps-bootstrap/main/vps-bootstrap.sh
chmod +x vps-bootstrap.sh

# 2. Run with root privileges
sudo ./vps-bootstrap.sh
```

### Option B: Personal Zero-Config Preset

```bash
curl -fsSL -o vps-setup.sh https://raw.githubusercontent.com/s1gm4h4ck3r/vps-bootstrap/main/vps-setup.sh
chmod +x vps-setup.sh
sudo ./vps-setup.sh
```

> [!TIP]
> During execution, you will be prompted to set passwords for the provisioned accounts and `root`. Generate strong unique passwords in **Bitwarden** or **KeePassXC** beforehand to easily paste them during setup.

---

## 🔍 Post-Provisioning Audit

### Connecting with MobaXterm

1. Click **Session** ➔ **SSH**.
2. **Remote host:** `<HOST_IP>`
3. **Specify username:** check the box and enter your admin username (default `ssh_user`, or `sftp_user` for file browsing).
4. **Port:** change default `22` to your configured SSH port (default **`8222`**).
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
├── vps-setup.sh          # Personal zero-config preset (rapid VPN host initialization)
└── vps-bootstrap.sh      # Universal interactive wizard (customizable hardening + BBR)
```

---

## 📄 License

This project is licensed under the [MIT License](LICENSE) — free for use in personal, open-source, and commercial infrastructure.
