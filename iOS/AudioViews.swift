import SwiftUI

/// Always visible on the trackpad while either direction is on.
struct AudioStrip: View {
    @ObservedObject var audio: PhoneAudio
    var body: some View {
        let r = audio.request
        AudioStripRow(
            mic: !r.contains(.mic) ? nil : r.contains(.micMuted) ? (false, "Mic muted")
                : audio.macMic == .running ? (true, "Mic live") : (false, "Mic waiting"),
            sound: !r.contains(.speaker) ? nil : r.contains(.speakerMuted) ? (false, "Sound muted")
                : audio.macSpeaker == .running ? (true, "Sound on") : (false, "Sound waiting"),
            meter: MicLevelBars(level: audio.level),
            stop: { audio.stop(nil) })
    }
}

struct AudioSheet: View {
    @ObservedObject var audio: PhoneAudio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s6) {
                HStack {
                    Text("Audio").type(Tokens.TypeScale.heading, Tokens.Colors.textStrong)
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(LinkButton())
                }
                if let message = audio.message { Text(message).type(Tokens.TypeScale.body) }
                leg("Microphone", "Sends this iPhone's microphone to the Mac.", on: .mic, muted: .micMuted, state: audio.macMic,
                    start: audio.startMic, stop: audio.stopMic, mute: audio.toggleMicMute)
                leg("Speaker", "Plays the Mac's sound on this iPhone and silences the Mac's own speaker.", on: .speaker, muted: .speakerMuted,
                    state: audio.macSpeaker, start: audio.startSpeaker, stop: audio.stopSpeaker, mute: audio.toggleSpeakerMute)
                Text("Audio stops when this app leaves the screen, the iPhone locks, or the connection ends.")
                    .type(Tokens.TypeScale.body, Tokens.Colors.textSecondary)
            }
            .padding(Tokens.Space.s6)
        }
        .background(Color(Tokens.Colors.background))
        .presentationDetents([.medium, .large])
    }

    private func leg(_ title: String, _ detail: String, on: AudioRequest, muted: AudioRequest, state: LegState,
                     start: @escaping () -> Void, stop: @escaping () -> Void, mute: @escaping () -> Void) -> some View {
        let isOn = audio.request.contains(on), isMuted = audio.request.contains(muted)
        return VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack {
                Label12(title)
                Spacer()
                Status(on: isOn && !isMuted && state == .running, text: !isOn ? "Off" : isMuted ? "Muted" : state.word)
            }
            Text(detail).type(Tokens.TypeScale.body, Tokens.Colors.textBody)
            if on == .mic && isOn && !isMuted && state == .running {
                HStack {
                    Label12("iPhone level")
                    MicLevelBars(level: audio.level)
                }
            }
            if isOn, let hint = state.hint { Text(hint).type(Tokens.TypeScale.body) }
            HStack(spacing: Tokens.Space.s6) {
                let label = on == .mic ? "Mic" : "Speaker"
                Button((isOn ? "Stop " : "Start ") + label, action: isOn ? stop : start)
                    .buttonStyle(PrimaryButton())
                if isOn { Button(isMuted ? "Unmute" : "Mute", action: mute).buttonStyle(LinkButton()) }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(title)
        }
        .padding(Tokens.Space.s4).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(Tokens.Colors.surface)).hairline()
    }
}

private extension LegState {
    var word: String {
        switch self {
        case .off: "Starting"
        case .running: "On"
        case .silent: "No sound"
        case .notAllowed, .driverMissing, .failed: "Blocked"
        }
    }

    var hint: String? {
        switch self {
        case .off, .running: nil
        case .notAllowed: "Turn on “Allow audio” in Phone Trackpad on the Mac."
        case .driverMissing: "The Mac needs the iPhone Microphone audio driver. See AUDIO.md in the project."
        case .failed: "The Mac could not start audio. Stop, then start again."
        case .silent: "The Mac is sending silence. If something is playing, check Screen & System Audio Recording in the Mac's privacy settings."
        }
    }
}
