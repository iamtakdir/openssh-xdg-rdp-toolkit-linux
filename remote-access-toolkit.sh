#!/usr/bin/env bash
set -Eeuo pipefail

# OpenSSH + XDG + RDP Toolkit (Ubuntu 22.04+ / Ubuntu-based distros)
# Author: iamtakdir (github.com/iamtakdir)
# Repo: https://github.com/iamtakdir/openssh-xdg-rdp-toolkit-linux

# ---------- Colors / UI ----------
RED="\033[0;31m"; GRN="\033[0;32m"; YLW="\033[0;33m"; BLU="\033[0;34m"; CYN="\033[0;36m"; BOLD="\033[1m"; NC="\033[0m"
log()  { echo -e "${CYN}[i]${NC} $*"; }
ok()   { echo -e "${GRN}[✓]${NC} $*"; }
warn() { echo -e "${YLW}[!]${NC} $*"; }
err()  { echo -e "${RED}[x]${NC} $*" >&2; }

# ---------- Error Handling ----------
LAST_CMD=""
trap 'LAST_CMD=$BASH_COMMAND' DEBUG

on_error() {
  local exit_code=$?
  local line_no=${1:-"?"}
  err "Script failed (exit=${exit_code}) at line ${line_no}."
  err "Last command: ${LAST_CMD}"
  err "Tip: Re-run with:  sudo bash -x $0   for a trace."
  exit "$exit_code"
}
trap 'on_error $LINENO' ERR

die() { err "$*"; exit 1; }

# ---------- Requirements / Preflight ----------
need_root() { [[ "${EUID}" -eq 0 ]] || die "Run as root: sudo bash $0"; }

have_cmd() { command -v "$1" >/dev/null 2>&1; }

pause() { read -r -p "Press Enter to continue..." _ || true; }

confirm() {
  local prompt="${1:-Are you sure?}"
  read -r -p "$prompt [y/N]: " ans || true
  [[ "${ans,,}" == "y" || "${ans,,}" == "yes" ]]
}

double_confirm() {
  local msg="${1:-This is destructive. Continue?}"
  warn "$msg"
  confirm "Type y to continue" || return 1
  read -r -p "Type NUKE to confirm: " token || true
  [[ "$token" == "NUKE" ]]
}

backup_file() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  local b="${f}.bak.$(date +%F_%H%M%S)"
  cp -a "$f" "$b"
  ok "Backup created: $b"
}

# Accept Ubuntu + Ubuntu-based distros (Mint, Pop, elementary, Zorin, KDE neon, etc.)
# Enforce Ubuntu base 22.04+ when we can reliably detect it.
require_ubuntu_22_plus() {
  [[ -r /etc/os-release ]] || die "Cannot read /etc/os-release"
  # shellcheck disable=SC1091
  . /etc/os-release

  local original_id="${ID:-unknown}"
  local original_like="${ID_LIKE:-}"

  local is_ubuntu_like="no"
  if [[ "${ID:-}" == "ubuntu" ]]; then
    is_ubuntu_like="yes"
  elif [[ " ${ID_LIKE:-} " == *" ubuntu "* ]]; then
    is_ubuntu_like="yes"
  fi

  [[ "$is_ubuntu_like" == "yes" ]] || die "Ubuntu-based system required. Detected: ${original_id}"

  # Determine Ubuntu base version
  local base_ver=""

  # Direct Ubuntu
  if [[ "${original_id}" == "ubuntu" && -n "${VERSION_ID:-}" ]]; then
    base_ver="${VERSION_ID}"
  fi

  # Linux Mint & some derivatives provide Ubuntu base info here
  if [[ -z "$base_ver" && -r /etc/upstream-release/lsb-release ]]; then
    # shellcheck disable=SC1091
    . /etc/upstream-release/lsb-release
    base_ver="${DISTRIB_RELEASE:-}"
  fi

  # Some derivatives provide upstream os-release
  if [[ -z "$base_ver" && -r /etc/upstream-release/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/upstream-release/os-release
    base_ver="${VERSION_ID:-}"
  fi

  # Sometimes /usr/lib/os-release contains upstream info (best-effort)
  if [[ -z "$base_ver" && -r /usr/lib/os-release ]]; then
    # shellcheck disable=SC1091
    . /usr/lib/os-release
    if [[ "${ID:-}" == "ubuntu" && -n "${VERSION_ID:-}" ]]; then
      base_ver="${VERSION_ID}"
    fi
  fi

  # If still unknown, allow but warn
  if [[ -z "$base_ver" ]]; then
    warn "Could not determine Ubuntu base version for '${original_id}' (ID_LIKE='${original_like}')."
    warn "Continuing anyway, but Ubuntu base 22.04+ is recommended for best compatibility."
    return 0
  fi

  local major="${base_ver%%.*}"
  [[ "$major" =~ ^[0-9]+$ ]] || die "Could not parse Ubuntu base version: $base_ver"
  (( major >= 22 )) || die "Ubuntu base 22.04+ required. Detected base: $base_ver"
}

# ---------- Apt ----------
APT_UPDATED_FLAG="/var/lib/remote-access-toolkit.apt_updated"

apt_update_once() {
  if [[ ! -f "$APT_UPDATED_FLAG" ]]; then
    log "Updating apt..."
    apt-get update -y
    touch "$APT_UPDATED_FLAG"
  fi
}

apt_install() {
  apt_update_once
  log "Installing: $*"
  DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

apt_purge() {
  apt_update_once
  warn "Purging: $*"
  DEBIAN_FRONTEND=noninteractive apt-get purge -y "$@" || true
}

# ---------- Network / IP ----------
local_ips() {
  echo -e "${BOLD}Local IPs:${NC}"
  ip -4 addr show | awk '/inet /{print " - " $2 " (" $NF ")"}' || true
  echo -e "${BOLD}Hostname:${NC} $(hostname || true)"
  echo -e "${BOLD}Hostname -I:${NC} $(hostname -I 2>/dev/null || true)"
  echo -e "${BOLD}Default route:${NC} $(ip route | awk '/default/{print $0; exit}' || true)"
}

is_ssh_session() {
  [[ -n "${SSH_CONNECTION:-}" || -n "${SSH_TTY:-}" ]]
}

# ---------- UFW (safe) ----------
ensure_ufw() {
  if ! dpkg -s ufw >/dev/null 2>&1; then
    apt_install ufw
  fi
}

ufw_enable_safe() {
  ensure_ufw

  if ufw status | grep -qi "inactive"; then
    warn "UFW is inactive."

    # Prevent lockout if currently connected over SSH
    if is_ssh_session; then
      warn "SSH session detected. Allowing port 22 before enabling UFW to avoid lockout."
      ufw allow 22/tcp || true
    fi

    if confirm "Enable UFW now? (recommended)"; then
      ufw --force enable
      ok "UFW enabled."
    else
      warn "UFW remains inactive."
    fi
  fi
}

ufw_allow_port() {
  local port="$1"
  ensure_ufw
  ufw_enable_safe
  ufw allow "${port}/tcp"
  ok "UFW allow ${port}/tcp added."
}

ufw_delete_allow_port() {
  local port="$1"
  if have_cmd ufw; then
    if confirm "Remove UFW allow rule for ${port}/tcp?"; then
      ufw delete allow "${port}/tcp" || true
      ok "Attempted to remove UFW rule for ${port}/tcp."
    fi
  else
    warn "UFW not installed."
  fi
}

# ---------- User management ----------
create_user() {
  read -r -p "Enter username to create (e.g., remoteuser): " uname
  [[ -n "${uname:-}" ]] || die "Username cannot be empty."

  if id "$uname" >/dev/null 2>&1; then
    warn "User '$uname' already exists."
  else
    log "Creating user '$uname'..."
    adduser --gecos "" "$uname"
    ok "User created: $uname"
  fi

  if confirm "Set/reset password for '$uname' now?"; then
    read -r -s -p "New password: " p1; echo
    read -r -s -p "Confirm password: " p2; echo
    [[ "$p1" == "$p2" ]] || die "Passwords do not match."
    echo "$uname:$p1" | chpasswd
    ok "Password updated for $uname"
  fi

  if confirm "Add '$uname' to sudo group?"; then
    usermod -aG sudo "$uname"
    ok "Added to sudo group."
  fi
}

# ---------- Services helpers ----------
svc_exists() { systemctl list-unit-files | grep -qE "^${1}\.service"; }

svc_enable_now() {
  local svc="$1"
  svc_exists "$svc" || die "Service not found: $svc"
  systemctl enable --now "$svc"
  ok "Enabled and started: $svc"
}

svc_disable_now() {
  local svc="$1"
  if svc_exists "$svc"; then
    systemctl disable --now "$svc" || true
    ok "Disabled/stopped: $svc"
  else
    warn "Service not found: $svc"
  fi
}

# ---------- SSH ----------
install_enable_ssh() {
  apt_install openssh-server
  svc_enable_now ssh

  if confirm "Allow SSH (port 22) through UFW?"; then
    ufw_allow_port 22
  fi

  warn "Security tip: Prefer SSH keys. Password auth can be risky."
  if confirm "Harden SSH now (disable root login, optional disable password auth)?"; then
    harden_ssh
  fi
}

disable_ssh() {
  svc_disable_now ssh
  ufw_delete_allow_port 22
}

harden_ssh() {
  local cfg="/etc/ssh/sshd_config"
  [[ -f "$cfg" ]] || die "sshd_config not found."

  backup_file "$cfg"

  if grep -qE '^\s*PermitRootLogin' "$cfg"; then
    sed -i 's/^\s*PermitRootLogin.*/PermitRootLogin no/' "$cfg"
  else
    echo "PermitRootLogin no" >> "$cfg"
  fi

  if confirm "Disable SSH password authentication (keys only)?"; then
    if grep -qE '^\s*PasswordAuthentication' "$cfg"; then
      sed -i 's/^\s*PasswordAuthentication.*/PasswordAuthentication no/' "$cfg"
    else
      echo "PasswordAuthentication no" >> "$cfg"
    fi
    ok "PasswordAuthentication set to no"
  else
    warn "PasswordAuthentication left unchanged."
  fi

  systemctl restart ssh
  ok "SSH restarted with updated config."
}

# ---------- XRDP ----------
install_enable_xrdp() {
  apt_install xrdp xorgxrdp

  # Optional XFCE for servers/minimal installs
  if confirm "Install XFCE desktop (recommended for servers/minimal installs)?"; then
    apt_install xfce4 xfce4-goodies

    local startwm="/etc/xrdp/startwm.sh"
    if [[ -f "$startwm" ]]; then
      backup_file "$startwm"

      if ! grep -q "startxfce4" "$startwm"; then
        sed -i 's/^\(test -x .*x11.*\)$/# \1/' "$startwm" || true
        sed -i 's/^\(exec .*x11.*\)$/# \1/' "$startwm" || true
        echo "startxfce4" >> "$startwm"
      fi
      ok "Configured XRDP to start XFCE."
    else
      warn "XRDP startwm.sh not found; XFCE may not start automatically."
    fi
  else
    warn "No desktop installed. XRDP may not show a usable session on minimal servers."
  fi

  # Ensure xrdp can read certs on some systems (best-effort)
  if getent group ssl-cert >/dev/null 2>&1; then
    usermod -aG ssl-cert xrdp || true
  fi

  svc_enable_now xrdp

  if confirm "Allow RDP (port 3389) through UFW?"; then
    ufw_allow_port 3389
  fi

  warn "RDP uses Linux user/pass. Use strong passwords and consider VPN/IP allowlisting."
}

disable_xrdp() {
  svc_disable_now xrdp
  ufw_delete_allow_port 3389
}

# ---------- GNOME remote desktop note ----------
gnome_remote_desktop_notes() {
  cat <<'EOF'
GNOME Desktop Sharing (Ubuntu Desktop) note:

Ubuntu 22+ GNOME has built-in remote desktop (RDP/VNC), but it requires:
- A graphical session
- Configuration per user (Settings → Sharing → Remote Desktop)

Automating GNOME remote desktop headless/server-side is not reliable via script alone
because it depends on a logged-in user session and GNOME user settings.

If you are on Ubuntu Desktop:
1) Settings → Sharing → Remote Desktop → Enable
2) Choose RDP and set password
3) Allow 3389/tcp in firewall if needed

If you are on a server:
Use XRDP + XFCE (supported by this toolkit).
EOF
}

# ---------- Status ----------
show_status() {
  echo -e "${BOLD}=== OpenSSH + XDG + RDP Toolkit Status ===${NC}"
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo -e "${BOLD}OS:${NC} ${PRETTY_NAME:-unknown} (ID=${ID:-unknown})"
  fi
  echo

  local_ips
  echo

  echo -e "${BOLD}Services:${NC}"
  if svc_exists ssh; then
    systemctl is-enabled ssh >/dev/null 2>&1 && echo " - ssh: enabled" || echo " - ssh: not enabled"
    systemctl is-active  ssh >/dev/null 2>&1 && echo "   ssh: active"  || echo "   ssh: not active"
  else
    echo " - ssh: not installed"
  fi

  if svc_exists xrdp; then
    systemctl is-enabled xrdp >/dev/null 2>&1 && echo " - xrdp: enabled" || echo " - xrdp: not enabled"
    systemctl is-active  xrdp >/dev/null 2>&1 && echo "   xrdp: active"  || echo "   xrdp: not active"
  else
    echo " - xrdp: not installed"
  fi

  echo
  if have_cmd ufw; then
    echo -e "${BOLD}UFW:${NC}"
    ufw status verbose || true
  else
    echo -e "${BOLD}UFW:${NC} not installed"
  fi

  echo
  if is_ssh_session; then
    ok "Detected: running inside an SSH session."
  else
    warn "Not in an SSH session (or SSH env vars not set)."
  fi
}

# ---------- NUKE ----------
nuke_all() {
  double_confirm "This will REMOVE openssh-server, xrdp, xfce4* and try to close ports." || {
    warn "NUKE cancelled."
    return
  }

  log "Stopping services..."
  svc_disable_now xrdp
  svc_disable_now ssh

  warn "Firewall cleanup..."
  if have_cmd ufw; then
    ufw delete allow 22/tcp 2>/dev/null || true
    ufw delete allow 3389/tcp 2>/dev/null || true
    ok "Attempted to remove UFW allow rules (22/3389)."
  fi

  apt_purge xrdp xorgxrdp openssh-server

  if dpkg -s xfce4 >/dev/null 2>&1; then
    apt_purge xfce4 xfce4-goodies
  fi

  warn "Autoremoving unused dependencies..."
  apt-get autoremove -y || true

  rm -f "$APT_UPDATED_FLAG" 2>/dev/null || true
  ok "NUKE complete."
}

# ---------- Menu ----------
menu() {
  clear || true
  echo -e "${BOLD}${BLU}OpenSSH + XDG + RDP Toolkit (Ubuntu 22.04+ / Ubuntu-based)${NC}"
  echo -e "${BOLD}Author:${NC} iamtakdir (github.com/iamtakdir)"
  echo
  echo -e "1) Install + Enable SSH (OpenSSH)"
  echo -e "2) Disable SSH"
  echo -e "3) Install + Enable RDP (XRDP) (+ optional XFCE)"
  echo -e "4) Disable RDP (XRDP)"
  echo -e "5) Create user + set password"
  echo -e "6) Show status + IP addresses"
  echo -e "7) GNOME remote desktop note (Ubuntu Desktop)"
  echo -e "8) Harden SSH (disable root login, optional disable password auth)"
  echo -e "9) NUKE (remove SSH/XRDP/XFCE + close ports)"
  echo -e "0) Exit"
  echo
  read -r -p "Choose an option: " choice || true
  case "${choice:-}" in
    1) install_enable_ssh ;;
    2) disable_ssh ;;
    3) install_enable_xrdp ;;
    4) disable_xrdp ;;
    5) create_user ;;
    6) show_status ;;
    7) gnome_remote_desktop_notes ;;
    8) harden_ssh ;;
    9) nuke_all ;;
    0) exit 0 ;;
    *) warn "Invalid option." ;;
  esac
  echo
  pause
}

main() {
  need_root
  require_ubuntu_22_plus
  while true; do
    menu
  done
}

main "$@"
