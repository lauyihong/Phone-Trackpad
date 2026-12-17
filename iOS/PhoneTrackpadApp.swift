import SwiftUI

@main
struct PhoneTrackpadApp: App {
    @StateObject private var client = Client()
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(Tokens.Colors.background).ignoresSafeArea()
                if client.state == .connected { TrackpadScreen(client: client, audio: client.audio).transition(.opacity) }
                else { PairScreen(client: client).transition(.opacity) }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: Tokens.Duration.enter), value: client.state == .connected)
            .onChange(of: phase, initial: true) { _, new in
                if new == .active { client.activate() }
                if new == .background { client.deactivate() }
            }
        }
    }
}

private struct TopBar<Trailing: View>: View {
    @ViewBuilder let trailing: Trailing
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Tokens.Space.s4) {
                Text("Phone Trackpad").type(Tokens.TypeScale.brand).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                trailing
            }
            .frame(minHeight: Tokens.Size.iconButton)
            .padding(.horizontal, Tokens.Space.s6).padding(.vertical, Tokens.Space.s2)
            Rule()
        }
    }
}

private struct PairScreen: View {
    @ObservedObject var client: Client
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TopBar { Status(on: false, text: client.state == .connecting ? "Connecting" : "Not connected") }
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.s8) {
                    VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                        Text("Connect to your Mac").type(Tokens.TypeScale.display, Tokens.Colors.textStrong)
                        Text("Open Phone Trackpad on the Mac, then enter the code it shows.")
                            .type(Tokens.TypeScale.lead, Tokens.Colors.textSecondary)
                    }
                    VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                        Label12("Mac")
                        if client.macs.isEmpty {
                            Text("Searching the local network").type(Tokens.TypeScale.body, Tokens.Colors.textBody)
                        }
                        ForEach(client.macs, id: \.endpoint) { mac in
                            let on = mac.endpoint == client.selected
                            Button { client.selected = mac.endpoint } label: {
                                HStack {
                                    Text(Client.name(mac.endpoint)).type(Tokens.TypeScale.body)
                                    Spacer()
                                    if on { Image(systemName: "checkmark").foregroundStyle(Color(Tokens.Colors.text)) }
                                }
                                .padding(Tokens.Space.s4).background(Color(Tokens.Colors.surface))
                                .hairline(on ? Tokens.Colors.textStrong : Tokens.Colors.panelBorder)
                            }
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                        Label12("Pairing code")
                        TextField("XXXX-XXXX-XXXX", text: $client.code)
                            .type(Tokens.TypeScale.code).focused($focused)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .keyboardType(.asciiCapable).submitLabel(.go).onSubmit { client.connect() }
                            .padding(Tokens.Space.s4).background(Color(Tokens.Colors.surface))
                            .hairline(focused ? Tokens.Colors.textStrong : Tokens.Colors.panelBorder)
                    }
                    if let message = client.message { Text(message).type(Tokens.TypeScale.body) }
                    Button("Connect") { focused = false; client.connect() }
                        .buttonStyle(PrimaryButton()).disabled(!client.canConnect)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Tokens.Space.s6).padding(.top, Tokens.Space.s6)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

private struct TrackpadScreen: View {
    @ObservedObject var client: Client
    @ObservedObject var audio: PhoneAudio
    @State private var showAudio = false
    @AppStorage("speed") private var speed = 1.5
    @State private var touching = false
    @State private var touched = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar {
                Status(on: true, text: "Connected").lineLimit(1)
                Button { showAudio = true } label: {
                    Image(systemName: "waveform").font(.system(size: Tokens.Size.icon))
                        .foregroundStyle(Color(audio.active ? Tokens.Colors.onAction : Tokens.Colors.text))
                        .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                        .background(Circle().fill(audio.active ? Color(Tokens.Colors.action) : .clear))
                        .overlay(Circle().strokeBorder(Color(Tokens.Colors.line), lineWidth: 1))
                }
                .accessibilityLabel("Audio").accessibilityValue(audio.active ? "On" : "Off")
                Menu {
                    Picker("Pointer speed", selection: $speed) {
                        Text("Slow").tag(1.0); Text("Normal").tag(1.5); Text("Fast").tag(2.2)
                    }
                    Button("Disconnect") { client.disconnect() }
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: Tokens.Size.icon))
                        .foregroundStyle(Color(Tokens.Colors.text))
                        .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                        .overlay(Circle().strokeBorder(Color(Tokens.Colors.line), lineWidth: 1))
                }
                .accessibilityLabel("Settings")
            }
            VStack(spacing: Tokens.Space.s3) {
                TouchSurface(speed: speed, touching: $touching) { client.send($0) }
                    .background {
                        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                            ForEach(["1 finger — move, tap to click", "2 fingers — scroll, tap to right-click", "Tap, then drag — move items"], id: \.self) {
                                Text($0).type(Tokens.TypeScale.micro, Tokens.Colors.textSecondary)
                            }
                        }
                        .opacity(touched ? 0 : 1)
                    }
                    .background(Color(Tokens.Colors.surface))
                    .hairline(touching ? Tokens.Colors.textSecondary : Tokens.Colors.panelBorder)
                    .animation(.easeInOut(duration: Tokens.Duration.feedback), value: touching)
                    .onChange(of: touching) { _, new in if new { touched = true } }
                if audio.active { AudioStrip(audio: audio) }
                else if let message = audio.message { Text(message).type(Tokens.TypeScale.body).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .padding(Tokens.Space.s3)
        }
        .sheet(isPresented: $showAudio) { AudioSheet(audio: audio) }
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
    }
}
