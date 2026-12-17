import AppKit
import ApplicationServices
import Network

/// Everything runs on the main queue.
final class Server: ObservableObject {
    @Published private(set) var code: String?
    @Published private(set) var connected = false
    @Published private(set) var problem: String?
    @Published private(set) var trusted = AXIsProcessTrusted()

    let audio = MacAudio()
    private let pointer = Pointer()
    private var listener: NWListener?
    private var connection: NWConnection?
    private var timer: Timer?

    init() {
        do {
            code = try CodeStore.serverCode()
        } catch {
            problem = error.localizedDescription
            return
        }
        start()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = AXIsProcessTrusted()
            if now != self.trusted { self.trusted = now }
            self.audio.tick()
        }
    }

    func newCode() {
        guard code != nil else { return }
        let replacement = PairingCode.random()
        CodeStore.save(replacement)
        code = replacement
        drop()
        start()
    }

    /// Shows the system prompt; the user decides in System Settings.
    func requestAccess() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    private func start() {
        guard let code else { return }
        listener?.cancel()
        do {
            let l = try NWListener(using: Link.parameters(code: code))
            l.service = NWListener.Service(name: Host.current().localizedName, type: Link.serviceType)
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self, let l, l === self.listener else { return }
                switch state {
                case .ready: self.problem = nil
                case .waiting(let e): self.problem = "Waiting for the network: \(e.localizedDescription)"
                case .failed(let e):
                    self.problem = "Listener stopped: \(e.localizedDescription). Retrying."
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        if l === self?.listener { self?.start() }
                    }
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] in self?.accept($0) }
            listener = l
            l.start(queue: .main)
        } catch {
            problem = "Cannot listen: \(error.localizedDescription)"
        }
    }

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c else { return }
            switch state {
            case .ready: // the TLS handshake succeeded, so the phone knows the code
                if c !== self.connection { self.drop() }
                self.connection = c
                self.connected = true
                self.audio.attach(c)
                self.receive(c)
            case .failed, .cancelled:
                c.cancel()
                if c === self.connection { self.drop() }
            default: break
            }
        }
        c.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { if c.state != .ready { c.cancel() } }
    }

    private func receive(_ c: NWConnection) {
        readFrame(from: c) { [weak self] frame in
            guard let self, c === self.connection else { return }
            switch frame {
            case .toggleSkydive:
                if self.trusted { MainActor.assumeIsolated { SkydivePanel.toggle() } }
            case .pointer(let data):
                guard let message = Message(data) else { return self.drop() }
                if self.trusted { self.pointer.handle(message) }
            case .request(let request): self.audio.handle(request)
            case .audio(let pcm): self.audio.play(pcm)
            case .status, nil: return self.drop()
            }
            self.receive(c)
        }
    }

    private func drop() {
        pointer.release()
        audio.detach()
        let old = connection
        connection = nil
        connected = false
        old?.cancel()
    }
}
