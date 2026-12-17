#!/bin/bash
# Usage: bash tools/build.sh check                     compile everything without signing, into build/check
#        bash tools/build.sh mac TEAM_ID               build the signed Mac app into build/
#        bash tools/build.sh driver TEAM_ID            build the signed audio driver into build/ (does not install it)
#        bash tools/build.sh iphone TEAM_ID DEVICE_ID  build, sign and install the iPhone app
# Uses Xcode through DEVELOPER_DIR, so the system-wide xcode-select setting is untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[ -d "$DEVELOPER_DIR" ] || { echo "Xcode not found at $DEVELOPER_DIR" >&2; exit 1; }
/usr/bin/ruby tools/tokens.rb --check >/dev/null
build() { xcodebuild -project PhoneTrackpad.xcodeproj -configuration Release -derivedDataPath build -quiet "$@"; }
case "${1:-}" in
  check) # separate folders: never touches the signed apps in build/, and lets the three builds run together
    one() { xcodebuild -project PhoneTrackpad.xcodeproj -configuration Release -derivedDataPath "build/check/$1" -quiet \
      -scheme "$1" -destination "generic/platform=$2" CODE_SIGNING_ALLOWED=NO build; }
    one PhoneTrackpadMac macOS & a=$!; one PhoneTrackpad iOS & b=$!; one PhoneTrackpadAudio macOS & c=$!
    failed=0; for p in $a $b $c; do wait $p || failed=1; done; exit $failed ;;
  mac)
    build -scheme PhoneTrackpadMac -destination 'generic/platform=macOS' DEVELOPMENT_TEAM="$2" build
    echo "Built: $PWD/build/Build/Products/Release/Phone Trackpad.app" ;;
  driver)
    build -scheme PhoneTrackpadAudio -destination 'generic/platform=macOS' DEVELOPMENT_TEAM="$2" build
    echo "Built, not installed: $PWD/build/Build/Products/Release/PhoneTrackpadAudio.driver" ;;
  iphone)
    build -scheme PhoneTrackpad -destination "id=$3" -allowProvisioningUpdates DEVELOPMENT_TEAM="$2" build
    xcrun devicectl device install app --device "$3" build/Build/Products/Release-iphoneos/PhoneTrackpad.app ;;
  *) sed -n '2,5p' "$0"; exit 2 ;;
esac
