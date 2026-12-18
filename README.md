# Phone Trackpad

<img src="iOS/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="Phone Trackpad app icon: a black pointer arrow on a pale gray disc inside a thin ring, on white">

Use your iPhone as a trackpad for your Mac. Made for a Mac mini with no mouse, where voice control software does the typing.

The two devices connect directly over your local network. The connection is encrypted, uses no server, and needs no third-party dependencies.

> **Status (2026-12-17): early version. You build it yourself with Xcode; there is no prebuilt download.** It has only been run on one Mac (macOS 27.3) and one iPhone (iOS 27.2.1). Pointer following is confirmed on real devices; for everything else, see [Testing](#testing).

## Screenshots

These iOS Simulator screenshots show the app’s views in an **offline preview**. The Mac connection and audio states are simulated. Synthetic samples drive the level meters. No microphone or Mac audio was captured.

| 1. Trackpad with Skydive and Audio controls | 2. Audio with both directions off |
| :---: | :---: |
| <a href="docs/screenshots/trackpad.png"><img src="docs/screenshots/trackpad.png" width="300" alt="Trackpad with S beside Settings and the Audio bar below"></a> | <a href="docs/screenshots/audio-off.png"><img src="docs/screenshots/audio-off.png" width="300" alt="Audio panel with separate Start Mic and Start Speaker buttons"></a> |
| **3. Simulated microphone on, speaker off** | **4. Back on the trackpad with MIC LIVE** |
| <a href="docs/screenshots/audio-mic-on.png"><img src="docs/screenshots/audio-mic-on.png" width="300" alt="Synthetic input level with Stop Mic and Mute controls"></a> | <a href="docs/screenshots/trackpad-mic-live.png"><img src="docs/screenshots/trackpad-mic-live.png" width="300" alt="Trackpad with a simulated live microphone meter and Stop button"></a> |

<details>
<summary>Earlier interface</summary>

<img src="phone-trackpad.png" alt="Phone Trackpad connected" width="240">

</details>

## What it does

- Move, click, right-click, drag, and scroll with two fingers
- Show a ring at the system pointer while you use it; the ring disappears 2 seconds after you stop
- Optional: use the iPhone as the Mac's microphone and speaker. The microphone needs a separate audio driver; the speaker does not. See [AUDIO.md](AUDIO.md) (in Chinese).
- Tap **S** beside Settings to show or hide Skydive. Open Skydive from ChatGPT on your Mac first. The button controls the whole Skydive app and leaves your input source alone. Hiding Skydive does not mute it or stop a task.
- Tap **Audio** below the trackpad. **Start Mic** sends your voice to the Mac. **Start Speaker** plays Mac audio on the iPhone. The Mac window distinguishes missing frames, silence and incoming signal.

**Update both apps before using S.** Older Mac builds may close the connection or trigger the input source shortcut. The status dot fills when the phone connects to the Mac. It stays hollow while connecting or disconnected.

**Scope:** pointer control, optional audio and Skydive visibility. Text input and keyboard shortcuts are left to your voice software.

**Limits:** it does not work before you log in to the Mac, and it does not start automatically at login. You may need an external keyboard or mouse for first-time setup and for logging in.

**Not built yet:** a Skill for Claude Code or Codex, and a web trackpad that needs no install.

## Requirements

- Mac with macOS 14.2 or later
- iPhone with iOS 17 or later
- Both devices on the same Wi-Fi network

These are the minimum versions set in the project. Older systems have not been tested.

## Build

You need Xcode and an Apple account signed in to Xcode. The project format requires Xcode 16 or later, but only 27.3 has been used. To install on the iPhone, turn on Developer Mode and connect it with a cable. The scripts use the Ruby included with macOS.

```sh
bash tools/build.sh check                      # compile only, no signing
bash tools/build.sh mac TEAM_ID                # build the Mac app and print its location
bash tools/build.sh iphone TEAM_ID DEVICE_ID   # sign and install on the iPhone; registers the device and updates the profile if needed
```

- With a free Apple account, the iPhone app expires after 7 days. Run the last command again to renew or update it. This interrupts any active connection and audio.
- Building without Apple account signing, or with only the command line tools instead of full Xcode, has not been tested.
- If the bundle ID is unavailable, replace `io.github.lauyihong.phonetrackpad` in `PhoneTrackpad.xcodeproj/project.pbxproj` with your own.
- Having Claude Code or Codex do the whole setup has not been tested. You must sign in to your Apple account, enter passwords, and grant system permissions yourself.

## Connect

1. **Mac:** open Phone Trackpad, press Return or click **Request access**, then allow it in System Settings › Privacy & Security › Accessibility. If asked about the local network, allow it.
2. **iPhone:** open Phone Trackpad, allow local network access, choose your Mac, and enter the 12-character pairing code shown in the Mac window. It reconnects automatically after that.

You need to grant Accessibility access yourself; voice software may not be able to click it for you. Anyone with the pairing code can control your pointer. If it leaks, press ⌘N in the Mac app to replace it.

The Mac accepts one active client. A second paired client, including a simulator, takes over after authentication. If the Mac cannot read an existing pairing code from Keychain, it stops pairing and reports the error. It creates a code only when Keychain reports that the item is missing.

## Gestures

| Gesture | Action |
|---|---|
| Slide one finger | Move |
| Tap | Click |
| Tap twice | Double-click |
| Slide two fingers | Scroll, with momentum |
| Tap with two fingers | Right-click |
| Tap, then immediately hold and slide | Drag |

## Testing

Automated checks cover audio buffering, driver timing, message formats, simulated Keychain results and Skydive window detection. The [isolated audio test](tests/isolated/run.sh) exercises the audio sheet and both directions using synthetic samples and an in-memory connection. Its 24 checks passed in the iOS simulator. These tests do not establish microphone quality on hardware, end-to-end audio through the installed driver, gesture accuracy or live TLS pairing.

For an offline view of the trackpad, select the PhoneTrackpad scheme and an iOS simulator in Xcode. Open `iOS/PhoneTrackpadApp.swift` and choose **Editor → Canvas → Offline · Connected**. The preview uses a simulated connection. The Run button launches the regular client, which can reconnect automatically.

Checked on real devices:

- [x] The ring follows the pointer
- [ ] The pointer stays within the screen edges
- [ ] The iPhone interface without Left/Right buttons, including landscape and accidental touches at the bottom of the screen
- [ ] Click, double-click to open a folder, and right-click menus
- [ ] Scroll direction in Safari matches the fingers
- [ ] Drag a window; if the iPhone locks mid-drag, the Mac does not stay stuck with the button down
- [ ] A wrong pairing code is rejected
- [ ] The app icon on the Home Screen, in light, dark and tinted appearance

The audio checklist is in [AUDIO.md](AUDIO.md), and open tasks are in [TODO.md](TODO.md) (both in Chinese).

## More

- Design language: [DESIGN.md](DESIGN.md)
- Design tokens: [design/tokens/tokens.json](design/tokens/tokens.json). After editing them, run `ruby tools/tokens.rb` to validate them and regenerate `Shared/DesignTokens.swift`.
- Design sources and assumptions: [design/SOURCES.md](design/SOURCES.md)
- iPhone app icon: a pointer arrow on a fingertip, inside the ring the Mac shows at the pointer. The same white icon is used on light and dark Home Screens, with a grayscale version for tinted ones. [tools/app-icon.swift](tools/app-icon.swift) draws it into `iOS/Assets.xcassets/AppIcon.appiconset`: run `swift tools/app-icon.swift` from the project folder, and add a file path to also save a preview. The Mac app has no custom icon yet.
