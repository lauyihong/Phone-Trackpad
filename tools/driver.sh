#!/bin/bash
# Usage: bash tools/driver.sh install     copy the driver built by "bash tools/build.sh driver TEAM_ID" into the system audio folder
#        bash tools/driver.sh uninstall   remove it
# Set DRIVER=path to install a driver from another place.
# Changes the system: asks for the Mac password (sudo) and restarts coreaudiod,
# which interrupts all sound on the Mac for a moment. Other drivers are not touched.
set -euo pipefail
cd "$(dirname "$0")/.."
name=PhoneTrackpadAudio.driver
source="${DRIVER:-build/Build/Products/Release/$name}"
target="/Library/Audio/Plug-Ins/HAL/$name"
case "${1:-}" in
  install)
    codesign --verify --strict "$source" || { echo "No validly signed driver at $source. Run: bash tools/build.sh driver TEAM_ID" >&2; exit 1; }
    sudo rm -rf "$target"
    sudo ditto "$source" "$target"
    sudo chown -R root:wheel "$target" ;;
  uninstall) sudo rm -rf "$target" ;;
  *) sed -n '2,6p' "$0"; exit 2 ;;
esac
sudo killall coreaudiod
