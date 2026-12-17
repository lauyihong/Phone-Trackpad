import SwiftUI

@main
struct PhoneTrackpadMacApp: App {
    @StateObject private var server = Server()

    var body: some Scene {
        Window("Phone Trackpad", id: "main") { MainView(server: server, audio: server.audio) }
            .windowResizability(.contentSize)
        MenuBarExtra("Phone Trackpad", systemImage: server.connected ? "hand.point.up.left.fill" : "hand.point.up.left") {
            MenuContent(server: server, audio: server.audio)
        }
    }
}

private struct MenuContent: View {
    @ObservedObject var server: Server
    @ObservedObject var audio: MacAudio
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(server.code == nil ? "Pairing stopped" : (server.connected ? "iPhone connected" : "Waiting for iPhone"))
        if audio.mic == .running { Text("iPhone microphone in use") }
        if audio.speaker == .running || audio.speaker == .silent { Text("Mac sound is playing on iPhone") }
        Toggle("Allow audio", isOn: $audio.allowed)
        Button("Show pairing code") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

private struct MainView: View {
    @ObservedObject var server: Server
    @ObservedObject var audio: MacAudio

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s6) {
            HStack {
                Text("Phone Trackpad").type(Tokens.TypeScale.brand).textCase(.uppercase)
                Spacer()
                Status(on: server.connected, text: server.code == nil ? "Stopped" : (server.connected ? "Connected" : "Waiting"))
            }
            Rule()
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                if let code = server.code {
                    Label12("Pairing code")
                    Text(PairingCode.grouped(code)).type(Tokens.TypeScale.code).textSelection(.enabled)
                        .padding(Tokens.Space.s5).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(Tokens.Colors.surface)).hairline()
                    Text("Open Phone Trackpad on the iPhone and enter this code once.")
                        .type(Tokens.TypeScale.body, Tokens.Colors.textBody)
                } else if let problem = server.problem {
                    Text(problem).type(Tokens.TypeScale.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            Rule()
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                Label12("Accessibility")
                Status(on: server.trusted, text: server.trusted ? "Allowed" : "Not allowed")
                if !server.trusted {
                    Text("macOS blocks pointer control until you turn on Phone Trackpad in System Settings, Privacy & Security, Accessibility.")
                        .type(Tokens.TypeScale.body, Tokens.Colors.textBody).fixedSize(horizontal: false, vertical: true)
                    Button("Request access (Return)") { server.requestAccess() }
                        .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
                }
            }
            Rule()
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                Label12("Audio")
                Toggle("Allow audio with the paired iPhone (⌘U)", isOn: $audio.allowed).keyboardShortcut("u")
                    .type(Tokens.TypeScale.body)
                if audio.allowed {
                    if audio.mic == .running && !audio.request.contains(.micMuted) {
                        Status(on: audio.reception == .signal, text: "iPhone mic: " + audio.reception.rawValue)
                    } else {
                        Status(on: false, text: "iPhone mic: " + audio.mic.word(muted: audio.request.contains(.micMuted)))
                    }
                    Status(on: audio.speaker == .running, text: "Sound to iPhone: " + audio.speaker.word(muted: audio.request.contains(.speakerMuted)))
                }
                Text(audio.allowed ? "Start and stop each direction on the iPhone. Turning this off stops both."
                                   : "Off. The iPhone cannot send or receive sound.")
                    .type(Tokens.TypeScale.body, Tokens.Colors.textBody).fixedSize(horizontal: false, vertical: true)
            }
            if server.code != nil, let problem = server.problem {
                Text(problem).type(Tokens.TypeScale.body).fixedSize(horizontal: false, vertical: true)
            }
            Button("New code (⌘N)") { server.newCode() }.buttonStyle(LinkButton()).keyboardShortcut("n")
                .disabled(server.code == nil)
        }
        .padding(Tokens.Space.s8)
        .frame(width: 440)
        .background(Color(Tokens.Colors.background))
    }
}

private extension LegState {
    func word(muted: Bool) -> String {
        switch self {
        case .off: "Off"
        case .running: muted ? "Muted" : "On"
        case .silent: muted ? "Muted" : "Nothing playing, or not permitted"
        case .notAllowed: "Not allowed"
        case .driverMissing: "Driver not installed"
        case .failed: "Failed"
        }
    }
}
