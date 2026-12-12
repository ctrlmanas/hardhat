#!/bin/bash

version=v1.0.0
base="https://github.com/ctrlmanas/hardhat/releases/download/$version"
dir="$HOME/hardhat"

download(){
  if command -v curl > /dev/null ; then
    curl -fsSL "$base/$1" -o "$dir/$1"
  else
    wget -q0 "$dir/$1" "$base/$1"
  fi
}

echo "Downloading Hard Hat $version into $dir"
mkdir -p "$dir"
for file in hardhat.sh help.txt ; do
  if ! download "$file" ; then
    echo "Could not download "$file" check internet connection" >&2
    exit 1
  fi
done
echo "Installed! Run it with sudo bash $dir/hardhat.sh"
