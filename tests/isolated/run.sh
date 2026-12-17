#!/bin/bash
# No physical-device destination, production app, provisioning, installation or launch.
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
out="$PWD/build/isolated-audio"
mkdir -p "$out"
work=$(mktemp -d "$out/work.XXXXXX")
trap 'rm -rf "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="$out/cache" SWIFT_MODULECACHE_PATH="$out/cache"
python3 tests/isolated/prepare.py "$work/src"
sources=("$work"/src/*.swift tests/isolated/*.swift)
xcrun --sdk macosx swiftc -swift-version 5 "${sources[@]}" -o "$work/check"
"$work/check" | tee "$out/results.log"

app="$work/OfflineAudioTest.app"
mkdir "$app"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -swift-version 5 -target arm64-apple-ios17.0-simulator -sdk "$sdk" \
  -Xfrontend -disable-sandbox "${sources[@]}" -o "$app/OfflineAudioTest"
python3 - "$app/Info.plist" <<'PY'
import plistlib, sys
info = dict(CFBundleIdentifier='io.github.lauyihong.phonetrackpad.offlineaudiotest',
            CFBundleExecutable='OfflineAudioTest', CFBundleName='OfflineAudioTest',
            CFBundleDisplayName='Offline Audio Test', CFBundleVersion='2', CFBundleShortVersionString='1.0',
            CFBundleInfoDictionaryVersion='6.0', CFBundlePackageType='APPL', CFBundleSupportedPlatforms=['iPhoneSimulator'],
            DTPlatformName='iphonesimulator', MinimumOSVersion='17.0', UIDeviceFamily=[1], LSRequiresIPhoneOS=True,
            UILaunchScreen={}, UIApplicationSceneManifest={'UIApplicationSupportsMultipleScenes':False})
with open(sys.argv[1], 'wb') as f: plistlib.dump(info,f)
PY
# Standard simulator-only ad hoc signature. No development keys or provisioning profiles.
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
xcrun nm -u "$app/OfflineAudioTest" | xcrun swift-demangle > "$out/imports.txt"
if grep -E 'NW(Connection|Browser|Listener)|_SecItem|AVAudio|AudioUnit|AudioDevice(Start|Stop)|_nw_(connection|browser)' "$out/imports.txt"; then
  echo "Unexpected production I/O dependency" >&2
  exit 1
fi
ditto "$app" "$out/OfflineAudioTest.app"
echo "$out/OfflineAudioTest.app"
