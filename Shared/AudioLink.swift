import Foundation
import Network

/// Mono 16-bit PCM at 48 kHz in 10 ms frames, in both directions.
enum AudioFormat {
    static let sampleRate = 48_000.0
    static let frameSamples = 480
    static let frameBytes = frameSamples * 2
    static let playbackTarget = 1_920 // 40 ms
    static let playbackLimit = 5_760 // 120 ms
    /// Device UIDs published by Driver/PhoneTrackpadDriver.c.
    static let feedUID = "PhoneTrackpadFeed"
    static let microphoneUID = "PhoneTrackpadMicrophone"
}

/// What the phone asks for. Audio is off until the phone sends this.
struct AudioRequest: OptionSet, Equatable {
    let rawValue: UInt32
    static let mic = AudioRequest(rawValue: 1)
    static let speaker = AudioRequest(rawValue: 2)
    static let micMuted = AudioRequest(rawValue: 4)
    static let speakerMuted = AudioRequest(rawValue: 8)
    static let all: AudioRequest = [.mic, .speaker, .micMuted, .speakerMuted]
}

/// What the Mac is doing for one direction.
enum LegState: UInt32 { case off, running, notAllowed, driverMissing, failed, silent }

/// Everything on the connection starts with a 9-byte header. Kinds 1-6 are the
/// original pointer messages, unchanged; only an audio header is followed by a payload.
enum Frame: Equatable {
    case pointer(Data)
    case request(AudioRequest)
    case status(mic: LegState, speaker: LegState)
    case audio(Data)
    case toggleSkydive

    enum Header: Equatable { case complete(Frame), audioFollows }

    static func header(_ data: Data) -> Header? {
        let b = [UInt8](data)
        guard b.count == Message.size else { return nil }
        func word(_ i: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(b[i + $1]) << (8 * UInt32($1)) } }
        let x = word(1), y = word(5)
        switch b[0] {
        case 1...6: return .complete(.pointer(Data(b)))
        case 7:
            guard y == 0, x & ~AudioRequest.all.rawValue == 0 else { return nil }
            return .complete(.request(AudioRequest(rawValue: x)))
        case 8:
            guard let mic = LegState(rawValue: x), let speaker = LegState(rawValue: y) else { return nil }
            return .complete(.status(mic: mic, speaker: speaker))
        case 9: return x == UInt32(AudioFormat.frameBytes) && y == 0 ? .audioFollows : nil
        case 10: return x == 0 && y == 0 ? .complete(.toggleSkydive) : nil
        default: return nil
        }
    }

    var data: Data {
        func pack(_ kind: UInt8, _ x: UInt32, _ y: UInt32) -> Data {
            var d = Data([kind])
            for v in [x, y] { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
            return d
        }
        switch self {
        case .toggleSkydive: return pack(10, 0, 0)
        case .pointer(let d): return d
        case .request(let r): return pack(7, r.rawValue, 0)
        case .status(let mic, let speaker): return pack(8, mic.rawValue, speaker.rawValue)
        case .audio(let pcm): return pack(9, UInt32(pcm.count), 0) + pcm
        }
    }
}

/// Reads one frame. `nil` means the peer closed the connection or sent something invalid.
func readFrame(from c: NWConnection, _ done: @escaping (Frame?) -> Void) {
    c.receive(minimumIncompleteLength: Message.size, maximumLength: Message.size) { data, _, _, _ in
        guard let data, let header = Frame.header(data) else { return done(nil) }
        switch header {
        case .complete(let frame): done(frame)
        case .audioFollows:
            c.receive(minimumIncompleteLength: AudioFormat.frameBytes, maximumLength: AudioFormat.frameBytes) { pcm, _, _, _ in
                guard let pcm, pcm.count == AudioFormat.frameBytes else { return done(nil) }
                done(.audio(pcm))
            }
        }
    }
}

/// Sends audio frames and drops new ones when the network falls behind, so audio
/// delay stays bounded and pointer messages never queue behind a long backlog.
final class AudioSender {
    static let maxInFlight = 8 // 80 ms
    private let lock = NSLock()
    private var inFlight = 0
    private var on = false
    private let transmit: (Data, @escaping () -> Void) -> Void

    init(transmit: @escaping (Data, @escaping () -> Void) -> Void) { self.transmit = transmit }

    convenience init(_ c: NWConnection) {
        self.init { [weak c] data, sent in
            guard let c else { return sent() }
            c.send(content: data, completion: .contentProcessed { _ in sent() })
        }
    }

    var enabled: Bool {
        get { lock.withLock { on } }
        set { lock.withLock { on = newValue } }
    }

    @discardableResult
    func send(_ pcm: Data) -> Bool {
        let go = lock.withLock { () -> Bool in
            guard on, inFlight < Self.maxInFlight else { return false }
            inFlight += 1
            return true
        }
        guard go else { return false }
        transmit(Frame.audio(pcm).data) { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.inFlight -= 1 }
        }
        return true
    }
}
