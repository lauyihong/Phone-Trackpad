import Network
import UIKit

/// Finds the Mac over Bonjour and sends messages. Everything runs on the main queue.
final class Client: ObservableObject {
    enum State: Equatable { case idle, connecting, connected }

    @Published private(set) var state = State.idle { didSet { UIApplication.shared.isIdleTimerDisabled = state == .connected } }
    @Published private(set) var macs: [NWBrowser.Result] = []
    @Published private(set) var message: String?
    @Published var code = (try? CodeStore.load()) ?? ""
    @Published var selected: NWEndpoint?
    let audio = PhoneAudio()

    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var autoConnect = (try? CodeStore.load()) != nil
    private let lastMac = "lastMac"

    static func name(_ endpoint: NWEndpoint?) -> String {
        if case .service(let name, _, _, _)? = endpoint { return name }
        return "Mac"
    }

    var canConnect: Bool { selected != nil && state == .idle && PairingCode.normalize(code).count == PairingCode.length }

    func activate() {
        guard browser == nil else { return tryAutoConnect() }
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let b = NWBrowser(for: .bonjour(type: Link.serviceType, domain: nil), using: parameters)
        b.stateUpdateHandler = { [weak self, weak b] state in
            guard let self, let b, b === self.browser else { return }
            switch state {
            case .waiting:
                self.message = "Cannot search the local network. Allow Local Network for Phone Trackpad in Settings, then return here."
            case .failed:
                self.browser = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    if UIApplication.shared.applicationState == .active { self?.activate() }
                }
            case .ready: self.message = nil
            default: break
            }
        }
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            self.macs = results.sorted { Self.name($0.endpoint) < Self.name($1.endpoint) }
            if !self.macs.contains(where: { $0.endpoint == self.selected }) {
                let last = UserDefaults.standard.string(forKey: self.lastMac)
                self.selected = (self.macs.first { Self.name($0.endpoint) == last } ?? self.macs.first)?.endpoint
            }
            self.tryAutoConnect()
        }
        browser = b
        b.start(queue: .main)
    }

    func deactivate() {
        close(nil)
        browser?.cancel()
        browser = nil
        macs = []
        selected = nil
    }

    /// Reconnects only to the Mac that was paired before.
    private func tryAutoConnect() {
        guard autoConnect, canConnect, Self.name(selected) == UserDefaults.standard.string(forKey: lastMac) else { return }
        connect()
    }

    func connect() {
        guard canConnect, let endpoint = selected else { return }
        message = nil
        state = .connecting
        let c = NWConnection(to: endpoint, using: Link.parameters(code: code))
        connection = c
        c.stateUpdateHandler = { [weak self, weak c] new in
            guard let self, let c, c === self.connection else { return }
            switch new {
            case .ready:
                CodeStore.save(PairingCode.normalize(self.code))
                UserDefaults.standard.set(Self.name(endpoint), forKey: self.lastMac)
                self.autoConnect = true
                self.state = .connected
                self.audio.attach(c)
                self.watch(c)
            case .waiting(let e), .failed(let e): self.fail(e)
            default: break
            }
        }
        c.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak c] in
            guard let self, let c, c === self.connection, self.state == .connecting else { return }
            self.autoConnect = false
            self.close("The Mac did not answer. Check that Phone Trackpad is open on the Mac and the code matches.")
        }
    }

    func disconnect() {
        autoConnect = false
        close(nil)
    }

    func send(_ m: Message) { send(m.data) }

    func toggleSkydive() { send(Frame.toggleSkydive.data) }

    private func send(_ data: Data) {
        guard state == .connected, let c = connection else { return }
        c.send(content: data, completion: .contentProcessed { [weak self] error in
            if let error, let self, c === self.connection { self.fail(error) }
        })
    }

    private func watch(_ c: NWConnection) {
        readFrame(from: c) { [weak self] frame in
            guard let self, c === self.connection else { return }
            guard let frame else { return self.close("The Mac closed the connection.") }
            self.audio.receive(frame)
            self.watch(c)
        }
    }

    private func fail(_ error: NWError) {
        if case .tls = error {
            autoConnect = false
            close("The Mac rejected the code. Enter the code shown on the Mac.")
        } else {
            close("Connection lost: \(error.localizedDescription)")
        }
    }

    private func close(_ text: String?) {
        audio.detach()
        let old = connection
        connection = nil
        old?.cancel()
        state = .idle
        message = text
    }
}
