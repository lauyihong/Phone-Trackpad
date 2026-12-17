import Foundation
import Network

/// The Mac side of both directions. Runs only while a paired phone asks and `allowed` is on.
final class MacAudio: ObservableObject {
    @Published var allowed = UserDefaults.standard.bool(forKey: "audioAllowed") {
        didSet { UserDefaults.standard.set(allowed, forKey: "audioAllowed"); apply() }
    }
    @Published private(set) var request: AudioRequest = []
    @Published private(set) var mic = LegState.off
    @Published private(set) var speaker = LegState.off

    @Published private(set) var reception = MicReception.State.waiting
    private var incoming = MicReception()

    private var connection: NWConnection?
    private var sender: AudioSender?
    private var phoneSpeaksAudio = false // an older phone app must never receive audio messages
    private let playback = SampleBuffer(target: AudioFormat.playbackTarget, limit: AudioFormat.playbackLimit)

    /// Core Audio calls can block, so they stay off the main queue. `feed` and `tap` belong to this queue.
    private let control = DispatchQueue(label: "audio.control")
    private var feed: MicFeed?
    private var tap: SystemTap?
    private var micError: LegState?
    private var tapError: LegState?

    func attach(_ c: NWConnection) { detach(); connection = c; sender = AudioSender(c) }

    func detach() {
        sender?.enabled = false
        sender = nil
        connection = nil
        phoneSpeaksAudio = false
        request = []
        apply()
    }

    func handle(_ r: AudioRequest) { phoneSpeaksAudio = true; request = r; apply(reply: true) }

    func play(_ pcm: Data) {
        guard allowed, mic == .running, request.contains(.mic), !request.contains(.micMuted) else { return }
        let samples = PCM.decode(pcm)
        let now = ProcessInfo.processInfo.systemUptime
        incoming.accept(samples, at: now)
        updateReception(at: now)
        playback.write(samples, samples.count)
    }

    private func updateReception(at now: TimeInterval) {
        if !allowed || mic != .running || !request.contains(.mic) || request.contains(.micMuted) {
            incoming = MicReception()
        }
        let next = incoming.state(at: now)
        if next != reception { reception = next }
    }

    /// Once a second: follow output-device changes, notice a removed driver, report silence.
    func tick() { if allowed, !request.isDisjoint(with: [.mic, .speaker]) { apply(retry: false) } }

    private func apply(reply: Bool = false, retry: Bool = true) {
        updateReception(at: ProcessInfo.processInfo.systemUptime)
        let asked = request, allowed = allowed, sender = sender
        let wantMic = allowed && asked.contains(.mic), wantSpeaker = allowed && asked.contains(.speaker)
        sender?.enabled = wantSpeaker && !asked.contains(.speakerMuted)
        control.async { [self] in
            if retry { micError = nil; tapError = nil }
            if !wantMic || feed?.alive == false { feed?.stop(); feed = nil }
            if wantMic, feed == nil, micError == nil {
                playback.reset()
                do { feed = try MicFeed(playback) } catch { micError = error is MicFeed.Missing ? .driverMissing : .failed }
            }
            if !wantSpeaker || tap?.followsDefaultOutput == false { tap?.stop(); tap = nil }
            if wantSpeaker, tap == nil, tapError == nil {
                do { tap = try SystemTap { sender?.send($0) } } catch { tapError = .failed }
            }
            let newMic: LegState = !asked.contains(.mic) ? .off : !allowed ? .notAllowed : micError ?? .running
            let newSpeaker: LegState = !asked.contains(.speaker) ? .off : !allowed ? .notAllowed : tapError ?? (tap?.silent == true ? .silent : .running)
            DispatchQueue.main.async { self.publish(newMic, newSpeaker, for: asked, reply: reply) }
        }
    }

    private func publish(_ newMic: LegState, _ newSpeaker: LegState, for asked: AudioRequest, reply: Bool) {
        guard asked == request else { return } // a newer request is already on its way through `control`
        let changed = newMic != mic || newSpeaker != speaker
        if newMic != mic {
            mic = newMic
            updateReception(at: ProcessInfo.processInfo.systemUptime)
        }
        if newSpeaker != speaker { speaker = newSpeaker }
        if phoneSpeaksAudio, changed || reply {
            connection?.send(content: Frame.status(mic: mic, speaker: speaker).data, completion: .contentProcessed { _ in })
        }
    }
}
