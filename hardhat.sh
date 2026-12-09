#!/bin/bash
# Hard Hat - hardening script for ubuntu/debian

quiet=false

# --- colors
RED='\e[31m'
GREEN='\e[32m'
YELLOW='\e[33m'
RESET='\e[0m'

# --- helpers
info() {
  if [[ $# -lt 1 ]] ; then
    warn "Undefined note called!!"
  fi
  ! $quiet && echo -e "[\033[35mNOTE\033[0m] $1" >&2
}

warn() {
  if [ $# -lt 1 ] ; then
    warn "Undefined warning called!!"
  fi
  echo -e "[\033[93mWARN\033[0m] $1" >&2
}

error() {
   if [ $# -lt 1 ] ; then
    error "Unspecified Error!"
  fi
  echo -e "\033[31m[ERROR]\033[0m $1" >&2
}

# --- ask

ask() {
  local resp=" "
  while [ "$resp" != "y" ] && [ "$resp" != "n" ] ; do
    echo -e -n "[\033[96mQUESTION\033[0m] $1 [Y/n] " >&2
    read -r resp
  done
  if [ "$resp" = "y" ] ; then
    true
  else
    false
  fi
}

# --- start
if [[ $EUID -ne 0 ]]; then
  error "run with sudo: sudo bash hardhat.sh"
  exit 1
fi

echo "========== hardhat =========="
warn "answer the forensics questions because this script will likely destroy the evidence"
warn "MAKE SURE TO TAKE A SNAPSHOT ON VMWARE"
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
  if ufe status | grep -q "active"; then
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

file=""
if [[ $ID == debian && $VERSION_CODENAME == bookworm ]]; then
  file=/etc/apt/sources.list
  parts="main contrib non-free non-free-firmware"
  new_list="deb http://deb.debian.org/debian bookworm $parts
  deb http://deb.debian.org/debian bookworm-updates $parts
  deb http://security.debian.org/debian-security bookworm-security $parts"
  elif [[ $ID == linuxmint && $VERSION_ID == 21* ]]; then
    file=/etc/apt/sources.list.d/official-package-repositories.list
    parts="main restricted universe multiverse"
    new_list="deb http://packages.linuxmint.com $VERSION_CODENAME main upstream import backport
    deb http://archive.ubuntu.com/ubuntu jammy $parts
    deb http://archive.ubuntu.com/ubuntu jammy-updates $parts
    deb http://archive.ubuntu.com/ubuntu jammy-backports $parts
    deb http://security.ubuntu.com/ubuntu jammy-security $parts"
  else
    warn "not a supported OS ($PRETTY_NAME), skipping package sources"
  fi

  if [[ -n $file ]]; then
    info "package sources right now:"
    grep -rhv '^#' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null | grep -v '^$'

    if ask "replace $file with the normal $PRETTY_NAME sources?"; then
      # back up so we can undo if needed
      mkdir -p /root/hardhat-backup/
      backup="/root/hardhat-backup/$(basename "$file")"
      cp "$file" "$backup"

      echo "$new_list" > "$file"

      # make sure the sources actually work
      if apt update; then
        info "package sources replaced (old list in $backup)"
      else
        error "apt update failed, putting old sources back"
        cp "$backup" "$file"
      fi

      warn "other package sources:"
      ls /etc/apt/sources.list.d
    fi
  fi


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

