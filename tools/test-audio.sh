#!/bin/bash
# In-memory audio tests plus an in-process test of the built, uninstalled driver. Run after: bash tools/build.sh check
# No sockets, no audio devices, no installation.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
out=build/check/tests; mkdir -p $out
uid() { sed -n "s/.*static let $1 = \"\(.*\)\"/\1/p" Shared/AudioLink.swift; }
sources=(Shared/Link.swift Shared/AudioLink.swift Shared/SampleBuffer.swift Shared/Resampler.swift Shared/LevelMeter.swift $out/main.swift)
cp tests/audio.swift $out/main.swift
xcrun --sdk macosx swiftc -swift-version 5 -O "${sources[@]}" -o $out/audio & a=$!
xcrun --sdk macosx swiftc -swift-version 5 -O -sanitize=thread "${sources[@]}" -o $out/audio-tsan & b=$!
xcrun --sdk macosx clang -Wall -Wno-four-char-constants -fsanitize=address,undefined -framework CoreFoundation tests/driver.c -o $out/driver & c=$!
wait $a; wait $b; wait $c
echo "== audio"; $out/audio
echo "== audio, thread sanitizer"; $out/audio-tsan > $out/tsan.log 2>&1 && echo "PASS no data races" || { cat $out/tsan.log; exit 1; }
echo "== driver"; $out/driver build/check/PhoneTrackpadAudio/Build/Products/Release/PhoneTrackpadAudio.driver "$(uid microphoneUID)" "$(uid feedUID)"
