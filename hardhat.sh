#!/bin/bash
#!/bin/bash

safeMode=true #safe mode ensures that no actual harm is done to the system
forceSafeMode=false #set to true if user passes -s to the program
quiet=false
debug=false
MAINFOLDER=$(pwd)


error(){
  if [ $# -lt 1 ] ; then
    error "Unspecified Error!"
    return 0
  fi
  echo -e "\033[31m[ERROR]\033[0m $1" >&2
  return 0
}
warn(){
  if [ $# -lt 1 ] ; then
    warn "Undefined warning called!!"
    return 0
  fi
  echo -e "[\033[93mWARN\033[0m] $1" >&2
  return 0
}

notify(){
  if [[ $# -lt 1 ]] ; then
    warn "Undefined note called!!"
    return 0
  fi
  ! $quiet && echo -e "[\033[35mNOTE\033[0m] $1" >&2
  return 0
}

good(){
  if [[ $# -lt 1 ]] ; then
    warn "Undefined good called!!"
    return 0
  fi
  ! $quiet && echo -e "[\033[32mGOOD\033[0m] $1" >&2
  return 0
}

bad(){
  if [[ $# -lt 1 ]] ; then
    warn "Undefined bad called!!"
    return 0
  fi
  ! $quiet && echo -e "[\033[31mBAD\033[0m] $1" >&2
  return 0
}

askYN(){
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

getHelp(){
  #if [ $# -ge 1 ] ; then
  #   : #TODO MAKE SPECIFIC HELP FUNCTIONS
  #else
    
  if ! cat "$MAINFOLDER/help.txt" ; then
    warn "Help text file does not exist! Try recloning/syncing the repo."
    exit 1
  fi
  exit 0
 #fi
}

#Input "$@" to get all perrams. Will process script parameter denoted with '-'
processFlags(){
  while getopts "hqsd" op; do
    case $op in
      h)
        getHelp
      ;;
      q)
        warn "quiet mode enabled. All NOTEs will be silenced, but WARNs will STILL APPEAR"
        quiet=true
      ;;
      s)
        notify "Enabling safeMode! No system changes will be made!"
        [ "$EUID" -eq 0 ] && warn "Running is safemode despite being in ROOT is NOT advised!"
        safeMode=true
        forceSafeMode=true
      ;;
      d)
        debug=true
      ;;
      *)
        warn "Invalid option/flag! Please run '-h' for help!"
      ;;
    esac
  done
  return 0
}

#returns 0 if $1 appears in $2 AS A WORD, else return 1
isSubInStr(){
  local check
  while read -r line ; do
    while read -r -d ' ' check ; do
      if [ "$1" == "$check" ] ; then
      return 0
      fi
    done <<< "$line"
  done <<< "$1"
  return 1
}

#----------actuall script stuff beyond this line-----------
#checks if a the script should run in safe mode
checkDistroRules(){
  source /etc/os-release

  notify "OS detected: $ID"
  if [[ $ID == debian && $VERSION_CODENAME == bookworm ]] ; then
    ! $forceSafeMode && safeMode=false
  elif  [[ $ID == linuxmint && $VERSION_ID == 21* ]] ; then 
    ! $forceSafeMode && safeMode=false 
    
  else
    safeMode=true
    notify "Distro: $PRETTY_NAME is not officially supported! Safemode is ON!"
    if ! $forceSafeMode ; then
     ! askYN "Do you want to STAY ON safeMode?"  && notify "switching to safeMode = false!" && safeMode=false
    fi
    return 0
    
  fi
  #if distro isnt supported then the function will have already returned, so we'll just ask this here to avoid boilerplate code
  if ! $forceSafeMode ; then
    if askYN "Safe mode is set to FALSE by default for $ID. Is this an OK selection?" ; then
      notify "Safe mode is set to FALSE"
      safeMode=false
    else
      notify "Changing safe mode to TRUE"
      safeMode=true
    fi
  else 
    notify "forceSafeMode is on!"
  fi
}

createSystemRestorePoint(){
  :
}

restoreFromRestorePoint(){
  :
}

#sends every user of UID >= 1000 to stdout, each on a new line. No inputs
getUserAccountInformation(){
  local line
  local output
  output="$(awk -F':' '{if($3 >= 1000 && $1 != "nobody") print $0}' /etc/passwd)"
  while read -r line; do
    ($debug) && echo -e "Found registered user: $output" >&2
    echo "$line"
    #printf "$line"
  done <<<"$output"
}

#$1 is list of found users in system $2 should be list of approved users
#Exit code "2" means that the user opted out of account validity checking.
#echos list of invalid users
checkUserAccountValidity(){
  local line
  local validUsers
  local foundUserData
  foundUserData="$(awk -F':' '{print $1}' <<< "$1")"
  IFS=$OLDDIFS
  echo -e "[\033[96mQUESTION\033[0m] Enter all valid \033[34mADMIN\033[0m users seperated by a space ONLY. Enter '' to skip valid user check.   " >&2
  read -ra validUsers
  if [ "${validUsers[*]}" = "" ] ; then
    notify "Users has requested no checking for valid users!"
    return 2 #the user didn't want to check for account validity. So we are going to skip it.
  fi
  ($debug) && echo "Valid users: ${validUsers[*]}" >&2 && echo -e "\n $1" >&2
  while read -r username ; do
    
    if grep -q "$username" <<<"${validUsers[*]}" ; then
      echo -e "[\033[32mVALID\033[0m] $username" >&2

    else 
      echo -e "[\033[31mINVALID\033[0m] $username" >&2
      echo "$username"
    fi
  done <<< "$foundUserData"
}

#$1 should be the username of the user that you want to admin. No output
reAdminUser(){
  sudo adduser "$1" sudo
}

#$1 should be the username of the user that you want to un-admin. No output
unAdminUser(){
  sudo deluser "$1" sudo
}


#TODO finish if alt script isnt everything that we need
checkUserAccountValidity2(){
  IFS=' \t\n'
  local validAdminUsers=""
  local validRegularUsers="" #between valid regular and admin users, there should be all valid users.
  local allValidUsers="" #combinations of validAdminUsers and validRegularUsers
  local foundAdminUsers="" #all users found that are in the sudo group
  local foundRegularUsers=""  #all users found that are not in the sudo group
  local allFoundUsers="" #users that where found to be ON the system ALREADY
  local usersToDelete="" #all users that are to be deleted
  local usersToUnadmin="" #users that shouldn't have admin perms but do anyways some how
  local usersToReadmin="" #users that SHOULD have admin, but dont for whatever reason
  allFoundUsers="$(awk -F':' '{print $1}' <<< "$1")" #Baisically gets the info from psswd that was passed to $1, and makes it only usernames
  $debug && warn "$allFoundUsers"
  $debug && warn $allFoundUsers
  echo -e "[\033[96mQUESTION\033[0m] Enter all valid \033[34mADMIN\033[0m users seperated by a space ONLY. Enter '' to skip valid user check.   " >&2
  read -r validAdminUsers
  echo -e "[\033[96mQUESTION\033[0m] Enter all valid \033[31mNON\033[34m-ADMIN\033[0m users seperated by a space ONLY. Enter '' to skip valid user check.   " >&2
  read -r validRegularUsers
  #create foundAdminUsers and foundRegularUsers lists
  local user
  #for user in $allFoundUsers ; do
  while read -r user ; do
    if id $user | grep "27(sudo)" ; then 
      $debug && notify "User $user is currently an admin! They are in group 27(sudo)."
      foundAdminUsers="$foundAdminUsers $user"
    else 
      $debug && notify "User $user is an NOT currently admin! They are NOT in group 27(sudo)"
      foundRegularUsers="$foundRegularUsers $user"
    fi
  done <<< "$allFoundUsers"
  #allValidUsers="${validAdminUsers[*]} ${validRegularUsers[*]}"
  allValidUsers="$validAdminUsers $validRegularUsers"

  #check that all valid admins exist where they should be
  local adminUser #one item out of $validAdminUsers
  #for adminUser in $validAdminUsers ; do
  while read -r -d ' ' adminUser ; do
    if isSubInStr "$adminUser" "$foundRegularUsers" ; then
      $debug && notify "Admin $adminUser was not admined in the system! Fixing now!"
      reAdminUser "$adminUser"
    elif ! isSubInStr "$adminUser" "$allFoundUsers" ; then
      $debug && notify "Admin $adminUser was NOT included as a user at all!"
      warn "CREATE ADMIN $adminUser MANUALLY, THEY ARE NOT IN THE SYSTEM!"
    elif isSubInStr "$adminUser" "$foundAdminUsers" ; then
      $debug && good "Admin $adminUser was properlly marked as an admin in the system!"
    fi
  done <<< "$validAdminUsers"

  #check that all valid users exist where they should be
  local regularUser
  #for regularUser in $validRegularUsers ; do 
  while read -r -d ' ' regularUser ; do
    if isSubInStr "$regularUser" "$foundAdminUsers" ; then
      $debug && notify "User $regularUser WAS admined in the system! Fixing now!"
      unAdminUser "$regularUser"
    elif ! isSubInStr "$regularUser" "$allFoundUsers" ; then
      notify "User $regularUser was NOT included as a user at all!"
      if ! $safeMode && askYN "Do you want to create the user $regularUser?" ; then
        sudo addUser "regularUser"
      fi
      if $safeMode ; then
        notify "Skipping user creation of $regularUser because safe mode is enabled!"
      fi
    elif isSubInStr "$regularUser" "$foundRegularUsers" ; then
      $debug && good "Admin $regularUser was properlly marked as an user in the system!"
    fi
  done <<< "$validRegularUsers"

  #finally, check that all found users are valid
  #for user in $allFoundUsers ; do
  while read -r -d ' ' user ; do
    if isSubInStr "$user" "$allValidUsers" ; then
      $debug && good "User $user is valid!"
    else
      $debug && bad "User $user is INVALID!" 
      sudo deluser "$user"
    fi
  done <<< "$allFoundUsers"
}


#Takes a list of invalid users through $1, and deletes them uppon scrip caller's consent. No outputs
removeUsers(){
   #uncomment if needed
   #IFS=$OLDDIFS
   if [ $safeMode = true ] ; then
     warn "Safe mode enabled; no actual account deletion will occur!"
     return 2
   fi
   
   invalidUsersArr=("$1")
   echo "------------------------------------------" >&2
   IFS=$OLDDIFS
   if askYN "Proceed with deleting users? \n{\n \033[31m${invalidUsersArr[*]}\033[0m\n}\n" ; then
    notify "Proceding with User deletion!"
   else
    notify "Abborting User Deletion!"
    return 2
   fi
   for user in "${invalidUsersArr[@]}" ; do
     echo "Deleting user: $user" >&2
     deluser user
   done
   return 0
}

#TODO finish/check if possible
changePasswords(){
  userAccounts="$1"
  local account
  while read -r -d ' ' account ; do
    #sudo passwd $account
    :
  done <<< "$userAccounts"

}


checkAndResolveFirewall(){
  if $safeMode ; then
    notify "safeMode is enabled, skipping checkAndResolveFirewall!"
    return 2
  fi
  echo "----- firewall -----" >&2
  if ! command -v ufw > /dev/null; then
    warn "ufw is not installed"
    if askYN "install ufw?"; then
      apt install -y ufw
    fi
  fi

  if command -v ufw > /dev/null; then
    if ufe status | grep -q "active"; then
      notify "firewall is already on"
    elif askYN "turn on firewall?"; then
      if askYN "is ssh (sshd) a critical service?"; then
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

syncPackageSources(){
  if $safeMode ; then
    notify "safeMode is set to true! Skipping package sources!"
    return 2
  fi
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
    return 1
  fi

  if [[ -n $file ]]; then
    notify "package sources right now:"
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
        warn "other package sources:"
        ls /etc/apt/sources.list.d
        return 0
      else
        cp "$backup" "$file"
        error "apt update failed, old sources restored!"
        warn "other package sources:"
        ls /etc/apt/sources.list.d
        return 1
      fi
    fi
  fi

}

updates(){
  if askYN "Install updates now?"; then
  apt update
  apt upgrade -y
  notify "updates installed"
  fi
}

#main function, this should always be the last line of the file, and be called with '$ main "$@"'. No outputs
main(){
  processFlags "$@"
  [ "$EUID" -ne 0 ] && notify "Program is \033[31mnot\033[0m being run as root. Expect many things such as user deletion and password management to not work!"
  
  checkDistroRules

  local foundUserAccounts
  foundUserAccounts="$(getUserAccountInformation)"
  local unauthorizedUsers
  unauthorizedUsers="$(checkUserAccountValidity2 "$foundUserAccounts")"
  #notify "Found UNAUTHORIZED users:"
  #echo "$unauthorizedUsers"
  if [ "$?" -ne 2 ] ; then #this'd be 2 if checkUserAccountValidity failed bc user abstained from validity check
    removeUsers "$unauthorizedUsers"
  fi

  checkAndResolveFirewall
  syncPackageSources
  updates

  notify "Done!!"
  exit 0
}




main "$@"
