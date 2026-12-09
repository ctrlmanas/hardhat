#!/bin/bash
# Hard Hat - hardening script for ubuntu/debian

# --- colors
RED='\e[31m'
GREEN='\e[32m'
YELLOW='\e[33m'
RESET='\e[0m'

# --- helpers
info() {
  echo -e "${GREEN}[+]${RESET} $1"
}

warn() {
  echo -e "${YELLOW}[+]${RESET} $1"
}

error() {
   echo -e "${RED}[+]${RESET} $1"
}

# --- ask

ask() {
  read -rp "$1 [y/n] " answer
  if [[ $answer == y || $answer == Y ]]; then
    return 0
  elif [[ $answer == n || $answer == N ]]; then
    return 1
  fi
}

# --- start
if [[ $EUID -ne 0 ]]; then
  error "run with sudo: sudo bash hardhat.sh"
  exit 1
fi

echo "========== hardhat =========="
warn "answer the forensics questions because this script will likely destroy the evidence"
if ! ask "forensics questions done?"; then
  exit 0
fi

# --- firewall
echo
echo "----- firewall -----"
if ! command -v ufw > /dev/null; then
  warn "ufw is not installed"
  if ask "install ufw?"; then
    apt install -y ufw
  fi
fi

if command -v ufw > /dev/null; then
  if ufe status | -grep q "active"; then
    info "firewall is already on"
  elif ask "turn on firewall?"; then
    if ask "is ssh (sshd) a critical service?"; then
      ufw allow ssh
      info "allowed ssh through the firewall"
    fi
    ufw default deny incoming
    ufw default allow outgoing
    ufw --force enable
    info "firewall is on"
  fi
fi

# --- package sources
echo
echo "----- package sources -----"
# get the os
source /etc/os-release

if [[ $ID == debian ]]; then
  if [[ $VERSION_CODENAME == bookworm ]]; then
    file=/etc/apt/sources.list
    parts="main contrib non-free non-free-firmware"
    new_list="deb http://deb.debian.org/debian bookworm $parts
    deb http://deb.debian.org/debian bookworm-updates $parts
    deb http://security.debian.org/debian-security bookworm-security $parts"
    elif [[ $ID == linuxmint &&]]

# --- updates
echo
echo "----- updates -----"
if ask "install updates now?"; then
  apt update
  apt upgrade -y
  info "updates installed"
fi

echo
info "done!"

