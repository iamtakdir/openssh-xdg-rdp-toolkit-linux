
# OpenSSH + XDG + RDP Toolkit (Ubuntu 22.04+)

![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04%2B-E95420?logo=ubuntu&logoColor=white)
![Bash](https://img.shields.io/badge/Bash-Script-4EAA25?logo=gnu-bash&logoColor=white)
![OpenSSH](https://img.shields.io/badge/OpenSSH-Server-000000?logo=openssh&logoColor=white)
![XRDP](https://img.shields.io/badge/RDP-XRDP-0078D6?logo=windows&logoColor=white)
![License](https://img.shields.io/badge/License-Not%20specified-lightgrey)
![GitHub Repo](https://img.shields.io/badge/GitHub-Repository-181717?logo=github&logoColor=white)
![Stars](https://img.shields.io/github/stars/iamtakdir/openssh-xdg-rdp-toolkit-linux?style=flat)
![Last Commit](https://img.shields.io/github/last-commit/iamtakdir/openssh-xdg-rdp-toolkit-linux)

All-in-one **“nuke style”** Bash toolkit for **Ubuntu 22.04+** to manage remote access services:

- **OpenSSH (SSH)** install / enable / disable / harden
- **XRDP (RDP)** install / enable / disable (optionally installs **XFCE** desktop for servers)
- **UFW** firewall rules (safe enabling so you don’t lock yourself out on SSH)
- Show **IP addresses**, service status, and firewall status
- Create Linux users + set passwords (interactive)
- **NUKE** option to remove remote access components and clean up firewall rules

**Author:** iamtakdir — github.com/iamtakdir

---

## Repository

- Script file: `remote-access-toolkit.sh`
- Default branch: `main`

---

## Quick Start (Install & Run)

### Download
```bash
wget -O remote-access-toolkit.sh \
https://raw.githubusercontent.com/iamtakdir/openssh-xdg-rdp-toolkit-linux/main/remote-access-toolkit.sh
````

### Permissions

```bash
chmod +x remote-access-toolkit.sh
```

### Run

```bash
sudo ./remote-access-toolkit.sh
```

---

## What This Toolkit Does

### Menu Options

1. Install + Enable SSH (OpenSSH)
2. Disable SSH
3. Install + Enable RDP (XRDP) (+ optional XFCE)
4. Disable RDP (XRDP)
5. Create user + set password
6. Show status + IP addresses
7. GNOME remote desktop note (Ubuntu Desktop)
8. Harden SSH (disable root login, optional disable password auth)
9. **NUKE** (remove SSH/XRDP/XFCE + close firewall ports)
10. Exit

---

## Ports Used

| Service       | Port | Protocol | Notes                    |
| ------------- | ---- | -------- | ------------------------ |
| SSH (OpenSSH) | 22   | TCP      | Recommended: SSH keys    |
| RDP (XRDP)    | 3389 | TCP      | Uses Linux user/password |

---

## Security Notes (Recommended)

* Use **SSH keys** whenever possible.
* Consider disabling SSH password auth (the script can do this via “Harden SSH”).
* For RDP, use strong passwords and consider:

  * VPN access
  * IP allowlisting in UFW
  * Fail2ban (optional enhancement)

---

## Error Handling & Safety

The script runs with strict mode and traps:

* `set -Eeuo pipefail`
* On failure, it prints:

  * the failing **line number**
  * the **last executed command**
* It creates backups before editing:

  * `/etc/ssh/sshd_config`
  * `/etc/xrdp/startwm.sh`

### Debug run

```bash
sudo bash -x ./remote-access-toolkit.sh
```

---

## Ubuntu Desktop Note (GNOME Remote Desktop)

Ubuntu Desktop includes built-in remote desktop (RDP/VNC) under:

**Settings → Sharing → Remote Desktop**

It’s user-session based and not reliably “headless scriptable” on servers.
For servers, prefer **XRDP + XFCE** (supported by this toolkit).

---

## “NUKE” Mode

The NUKE option:

* Stops + disables SSH and XRDP services
* Removes UFW rules for ports 22 and 3389 (best-effort)
* Purges packages (`openssh-server`, `xrdp`, `xorgxrdp`, optional `xfce4*`)
* Runs `autoremove`

⚠️ It’s destructive by design and requires double confirmation.

---

## Author Tag (Recommended in Script Header)

Add this near the top of `remote-access-toolkit.sh` (if not already):

```bash
# Author: iamtakdir (github.com/iamtakdir)
# Repo: https://github.com/iamtakdir/openssh-xdg-rdp-toolkit-linux
```

---

## License

No license is specified yet.
If you want, add an MIT license by creating a `LICENSE` file and update the badge.

---

## Contributing

PRs and improvements are welcome:

* Security hardening options (fail2ban, IP allowlist)
* Optional SSH port change + rollback
* Better logging / non-interactive mode

