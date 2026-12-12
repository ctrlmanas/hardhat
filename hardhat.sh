#!/bin/bash

# ----- settings
quiet=false
debug=false
MAINFOLDER=$(dirname "$0") # folder the script is in, so help.txt is found from anywhere
restoreDir=/root/hardhat-backup/restore-points # stored here restore points
restoreMode=false # set to true if user does -r

# ----- helpers
error(){
  if [ $# -lt 1 ] ; then
    error "unspecified error!"
    return 0
  fi
  echo -e "\033[31m[error]\033[0m $1" >&2
  return 0
}

warn(){
  if [ $# -lt 1 ] ; then
    warn "undefined warning called!!"
    return 0
  fi
  echo -e "[\033[93mwarn\033[0m] $1" >&2
  return 0
}

notify(){
  if [[ $# -lt 1 ]] ; then
    warn "undefined note called!!"
    return 0
  fi
  ! $quiet && echo -e "[\033[35mnote\033[0m] $1" >&2
  return 0
}

# asks a yes/no question, returns 0 for yes and 1 for no; keeps asking until it gets y or n
askYN(){
  local resp=" "
  while [ "$resp" != "y" ] && [ "$resp" != "n" ] ; do
    echo -e -n "[\033[96mquestion\033[0m] $1 [y/n] " >&2
    read -r resp
    resp=${resp,,} # lowercase, so Y works too
  done
  [ "$resp" = "y" ]
}

# returns 0 if $1 appears in $2 as a word, else return 1
isSubInStr(){
  local check
  for check in $2 ; do
    if [ "$1" == "$check" ] ; then
      return 0
    fi
  done
  return 1
}

# ----- flags
getHelp(){
  if ! cat "$MAINFOLDER/help.txt" ; then
    warn "help text file does not exist! try recloning/syncing the repo."
    exit 1
  fi
  exit 0
}

# input "$@" to get all params; will process script parameters denoted with '-'
processFlags(){
  while getopts "hqdr" op; do
    case $op in
      h)
        getHelp
      ;;
      q)
        warn "quiet mode enabled; all notes will be silenced, but warns will still appear"
        quiet=true
      ;;
      d)
        debug=true
      ;;
      r)
        restoreMode=true
      ;;
      *)
        warn "invalid option/flag! please run '-h' for help!"
      ;;
    esac
  done
  return 0
}

# ----- distro
# says which os this is, and asks before going on if it isn't debian 12 or mint 21
checkDistro(){
  source /etc/os-release

  notify "os detected: $PRETTY_NAME"
  if [[ $ID == debian && $VERSION_CODENAME == bookworm ]] ; then
    return 0
  elif [[ $ID == linuxmint && $VERSION_ID == 21* ]] ; then
    return 0
  fi
  warn "$PRETTY_NAME is not officially supported! some parts may not work."
  if ! askYN "keep going anyway?" ; then
    exit 0
  fi
}

# ----- restore points
# saves a copy of all the /etc
createSystemRestorePoint(){
  echo "========== restore point =========="
  local point
  point="$restoreDir/$(date +%Y-%m-%d_%H-%M-%S)"
  mkdir -p "$point"
  chmod 700 "$restoreDir" # it has password hashes; so root only

  tar -czf "$point/etc.tar.gz" -C / etc 2>/dev/null
  if [ $? -le 1 ] ; then
    dpkg --get-selections > "$point/packages.txt"
    notify "restore point saved: $point"
    notify "to go back to this point later: sudo bash $0 -r"
  else
    error "could not make a restore point"
    if ! askYN "keep going without one?" ; then
      exit 1
    fi
  fi
}

# lists the restore points and puts /etc back to how it was
restoreFromRestorePoint(){
  echo "========== restore ==========" >&2
  local points=()
  local choice point i
  mapfile -t points < <(ls -1d "$restoreDir"/*/ 2>/dev/null)
  if [ ${#points[@]} -eq 0 ] ; then
    warn "there are no restore points in $restoreDir"
    return 1
  fi

  notify "restire points (oldest first):"
  for i in "${!points[@]}" ; do
    echo " $((i + 1))) $(basename "${points[$i]}")" >&2
  done
  read -rp "which one? (num, enter = cancel) " choice
  if ! [[ $choice =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#points[@]} )) ; then
    notify "cancelled"
    return 1
  fi
  point=${points[$((choice - 1))]%/}
  warn "this puts ALL of the /etc back to how it was at $(basename "$point"):"
  warn "67 idk bro hi rohit"
  if ! askYN "restore it?" ; then
    notify "cancelled"
    return 1
  fi

  # save how things are now first, so restore can be undone yay
  createSystemRestorePoint

  if tar -xzf "$point/etc.tar.gz" -C / ; then
    notify "/etc is back to how it was at $(basename "$point")"
  else
    error "something went wrong"
    return 1
  fi

  local added
  added=$(LC_ALL=C comm -13 <(tar --quoting-style=literal -tzf "$point/etc.tar.gz" | sed 's|/$||' | LC_ALL=C sort) <(find /etc | sed 's|^/||' | LC_ALL=C sort))
  if [ -n "$added" ] ; then
    warn "these files were added after restore point delete them by hand if u need to: "
    echo "$added" | sed 's|^| /|' >&2
  fi

  # programs can't be put back from a copy of /etc
  local packages
  packages=$(diff "$point/packages.txt" <(dpkg --get-selections) | grep '^[<>]' | sed 's/^</ removed since then:/; s/^>/ installed since then:/')
  if [ -n "$packages" ] ; then
    warn "programs that changed since the restore point (use apt)"
    echo "$packages" >&2
  fi
  warn "restart to make sure everything worked"
}

# ----- users
# sends every user of uid >= 1000 to stdout, each on a new line; no inputs
getUserAccountInformation(){
  local line
  local output
  output="$(awk -F':' '{if($3 >= 1000 && $1 != "nobody") print $0}' /etc/passwd)"
  while read -r line; do
    $debug && echo -e "found registered user: $line" >&2
    echo "$line"
  done <<<"$output"
}

# $1 should be the username of the user that you want to admin; no output
reAdminUser(){
  usermod -aG sudo "$1"
}

# $1 should be the username of the user that you want to un-admin; no output
unAdminUser(){
  gpasswd -d "$1" sudo > /dev/null
}

# asks for the readme user lists, then deletes users that aren't in it
# creates the ones that are missing and fixes who is in the sudo group
checkUsers(){
  echo "========== users ==========" >&2

  # part 1: read the readme lists the user pastes in
  echo -e "[\033[96mquestion\033[0m] paste the authorized administrators and authorized users part of the readme, then press enter and ctrl+d:" >&2
  local admins=""
  local users=""
  local section=""
  local line name
  while read -r line ; do
    if [[ $line == *"Authorized Administrators"* ]] ; then
      section=admins
    elif [[ $line == *"Authorized Users"* ]] ; then
      section=users
    elif [[ -z $line || ${line,,} == *password* ]] ; then
      continue
    else
      name=${line%% *} # first word only, so "bob (you)" becomes "bob"
      if [ "$section" = admins ] ; then
        admins="$admins $name"
      elif [ "$section" = users ] ; then
        users="$users $name"
      fi
    fi
  done

  echo >&2
  notify "admins:$admins"
  notify "users:$users"
  if [ -z "$admins" ] ; then
    warn "no admins found in what you pasted, skipping users!"
    return 2
  fi
  if ! askYN "is that right?" ; then
    notify "skipping users!"
    return 2
  fi

  # part 2: users that aren't in the readme at all
  local foundUsers
  foundUsers="$(getUserAccountInformation | cut -d: -f1)"
  for name in $foundUsers ; do
    if [ "$name" = "$SUDO_USER" ] || isSubInStr "$name" "$admins $users" ; then
      continue
    fi
    warn "$name is not in the readme"
    if askYN "delete $name?" ; then
      if userdel "$name" ; then
        notify "deleted $name (their home folder is still there)"
      else
        error "could not delete $name"
      fi
    fi
  done

  # part 3: readme users that don't exist yet
  for name in $admins $users ; do
    if ! id "$name" > /dev/null 2>&1 ; then
      warn "$name is in the readme but doesn't exist"
      if askYN "create $name?" ; then
        useradd -m -s /bin/bash "$name"
        notify "created $name (give them a password with: sudo passwd $name)"
      fi
    fi
  done

  # part 4: people in the sudo group who aren't admins
  local sudoers
  sudoers="$(getent group sudo | cut -d: -f4 | tr ',' ' ')"
  for name in $sudoers ; do
    if [ "$name" = "$SUDO_USER" ] || isSubInStr "$name" "$admins" ; then
      continue
    fi
    warn "$name is an admin, but the readme says they shouldn't be"
    if askYN "take admin away from $name?" ; then
      unAdminUser "$name"
      notify "$name is not an admin anymore"
    fi
  done

  # part 5: admins that aren't in the sudo group
  for name in $admins ; do
    if id "$name" > /dev/null 2>&1 && ! id -nG "$name" | grep -qw sudo ; then
      warn "$name should be an admin but isn't"
      if askYN "make $name an admin?" ; then
        reAdminUser "$name"
        notify "$name is an admin now"
      fi
    fi
  done
  return 0
}

# ----- passwords
# TODO change every user's password, $1 should be the list of users
changePasswords(){
  :
}

# ----- firewall
checkAndResolveFirewall(){
  echo "========== firewall ==========" >&2
  if ! command -v ufw > /dev/null ; then
    warn "ufw is not installed"
    if askYN "install ufw?" ; then
      apt install -y ufw
    fi
  fi

  if command -v ufw > /dev/null ; then
    if ufw status | grep -q "Status: active" ; then
      notify "firewall is already on"
    elif askYN "turn on firewall?" ; then
      if askYN "is ssh (sshd) a critical service?" ; then
        ufw allow ssh
        notify "allowed ssh through the firewall"
      fi
      ufw default deny incoming
      ufw default allow outgoing
      ufw --force enable
      notify "firewall is on"
    fi
  fi
}

# ----- package sources
syncPackageSources(){
  echo "========== package sources ==========" >&2
  # get the os
  source /etc/os-release

  local file parts newList backup
  if [[ $ID == debian && $VERSION_CODENAME == bookworm ]] ; then
    file=/etc/apt/sources.list
    parts="main contrib non-free non-free-firmware"
    newList="deb http://deb.debian.org/debian bookworm $parts
deb http://deb.debian.org/debian bookworm-updates $parts
deb http://security.debian.org/debian-security bookworm-security $parts"
  elif [[ $ID == linuxmint && $VERSION_ID == 21* ]] ; then
    file=/etc/apt/sources.list.d/official-package-repositories.list
    parts="main restricted universe multiverse"
    newList="deb http://packages.linuxmint.com $VERSION_CODENAME main upstream import backport
deb http://archive.ubuntu.com/ubuntu jammy $parts
deb http://archive.ubuntu.com/ubuntu jammy-updates $parts
deb http://archive.ubuntu.com/ubuntu jammy-backports $parts
deb http://security.ubuntu.com/ubuntu jammy-security $parts"
  else
    warn "not a supported os ($PRETTY_NAME), skipping package sources"
    return 1
  fi

  notify "package sources right now:"
  grep -rhv '^#' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null | grep -v '^$'

  if askYN "replace $file with the normal $PRETTY_NAME sources?" ; then
    # back up so we can undo if needed
    mkdir -p /root/hardhat-backup/
    backup="/root/hardhat-backup/$(basename "$file")"
    cp "$file" "$backup"

    echo "$newList" > "$file"

    # make sure the sources actually work
    if apt update ; then
      notify "package sources replaced (old list in $backup)"
    else
      cp "$backup" "$file"
      error "apt update failed, old sources restored!"
    fi
    warn "other package sources:"
    ls /etc/apt/sources.list.d
  fi
}

# ----- updates
updates(){
  echo "========== updates ==========" >&2
  if askYN "install updates now?" ; then
    apt update
    apt upgrade -y
    notify "updates installed"
  fi
}

# ----- main
# main function, this should always be the last function in the file, and be called with 'main "$@"'. no outputs
main(){
  processFlags "$@"

  if [ "$EUID" -ne 0 ] ; then
    error "run this with sudo: sudo bash $0"
    exit 1
  fi

  if $restoreMode ; then
    restoreFromRestorePoint
    exit 0
  fi

  checkDistro
  createSystemRestorePoint

  checkUsers
  checkAndResolveFirewall
  syncPackageSources
  updates

  notify "done! go help your teammates now bum"
  exit 0
}

main "$@"