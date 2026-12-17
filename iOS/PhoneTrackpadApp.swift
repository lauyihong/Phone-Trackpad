import SwiftUI

@main
struct PhoneTrackpadApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            // Xcode can initialize the host app before it renders a preview.
            if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
                Color.clear
            } else {
                LiveRoot()
            }
            #else
            LiveRoot()
            #endif
        }
    }
}

// Keep Client (including its Keychain reads) outside the preview hierarchy.
private struct LiveRoot: View {
    @StateObject private var client = Client()
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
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

private struct TopBar<Trailing: View>: View {
    let state: Client.State
    @ViewBuilder let trailing: Trailing

    private var connectionText: String {
        switch state {
        case .idle: return "Not connected"
        case .connecting: return "Connecting"
        case .connected: return "Connected"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Tokens.Space.s4) {
                Text("Phone Trackpad").type(Tokens.TypeScale.brand).textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                HStack(spacing: Tokens.Space.s2) {
                    ViewThatFits(in: .horizontal) {
                        Status(on: state == .connected, text: connectionText).fixedSize()
                        Status(on: state == .connected, text: "Mac").fixedSize()
                    }
                    .accessibilityLabel("Mac")
                    .accessibilityValue(connectionText)
                    trailing
                }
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
            TopBar(state: client.state) { EmptyView() }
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

    var body: some View {
        TrackpadLayout(
            state: client.state, speed: $speed, audioActive: audio.active,
            toggleSkydive: client.toggleSkydive, disconnect: client.disconnect,
            send: client.send, openAudio: { showAudio = true }
        ) {
            if audio.active { AudioStrip(audio: audio) }
            else if let message = audio.message { Text(message).type(Tokens.TypeScale.body).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .sheet(isPresented: $showAudio) { AudioSheet(audio: audio) }
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
    }
}

private struct TrackpadLayout<Footer: View>: View {
    let state: Client.State
    @Binding var speed: Double
    let audioActive: Bool
    let toggleSkydive: () -> Void
    let disconnect: () -> Void
    let send: (Message) -> Void
    let openAudio: () -> Void
    @ViewBuilder let footer: Footer
    @State private var touching = false
    @State private var touched = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(state: state) {
                Button(action: toggleSkydive) {
                    Text("S")
                        .font(.system(size: Tokens.Size.icon))
                        .foregroundStyle(Color(Tokens.Colors.text))
                        .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                        .overlay(Circle().strokeBorder(Color(Tokens.Colors.line), lineWidth: 1))
                }
                .accessibilityLabel("Show or minimize Skydive")
                Menu {
                    Picker("Pointer speed", selection: $speed) {
                        Text("Slow").tag(1.0); Text("Normal").tag(1.5); Text("Fast").tag(2.2)
                    }
                    Button("Disconnect", action: disconnect)
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: Tokens.Size.icon))
                        .foregroundStyle(Color(Tokens.Colors.text))
                        .frame(width: Tokens.Size.iconButton, height: Tokens.Size.iconButton)
                        .overlay(Circle().strokeBorder(Color(Tokens.Colors.line), lineWidth: 1))
                }
                .accessibilityLabel("Settings")
            }
            VStack(spacing: Tokens.Space.s3) {
                TouchSurface(speed: speed, touching: $touching, send: send)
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
                Button(action: openAudio) {
                    HStack(spacing: Tokens.Space.s2) {
                        Image(systemName: "waveform").font(.system(size: Tokens.Size.icon))
                        Text("Audio").textCase(.uppercase)
                    }
                    .type(Tokens.TypeScale.label, audioActive ? Tokens.Colors.onAction : Tokens.Colors.text)
                    .frame(maxWidth: .infinity, minHeight: Tokens.Size.iconButton)
                    .background(Color(audioActive ? Tokens.Colors.action : Tokens.Colors.surface))
                    .hairline(audioActive ? Tokens.Colors.action : Tokens.Colors.panelBorder)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Audio").accessibilityValue(audioActive ? "On" : "Off")
                footer
            }
            .padding(Tokens.Space.s3)
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
#Preview("Offline · Connected") {
    ZStack {
        Color(Tokens.Colors.background).ignoresSafeArea()
        TrackpadLayout(
            state: .connected, speed: .constant(1.5), audioActive: false,
            toggleSkydive: {}, disconnect: {}, send: { _ in }, openAudio: {}
        ) { EmptyView() }
    }
}

#Preview("Offline · Not connected", traits: .sizeThatFitsLayout) {
    TopBar(state: .idle) { EmptyView() }
        .frame(width: 390)
        .background(Color(Tokens.Colors.background))
}
#endif
