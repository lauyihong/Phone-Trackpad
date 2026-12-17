import Foundation
import SwiftUI

// A complete in-memory byte pipe, including the real readFrame header/payload parser.
final class FakeLink {
    enum Completion { case contentProcessed((Error?) -> Void) }
    var deliver: (Frame) -> Void = { _ in }
    var sent = 0
    var drop = false
    private var bytes = Data()
    func send(content: Data, completion: Completion) {
        if content.first == 9 { sent += 1 }
        if !drop {
            bytes = content
            readFrame(from: self) { [weak self] frame in
                guard let frame else { preconditionFailure("Invalid test packet") }
                self?.deliver(frame)
            }
            precondition(bytes.isEmpty)
        }
        if case .contentProcessed(let done) = completion { done(nil) }
    }
    func receive(minimumIncompleteLength n: Int, maximumLength: Int,
                 completion: (Data?, Int?, Bool, Error?) -> Void) {
        precondition(bytes.count >= n && n == maximumLength)
        let part = Data(bytes.prefix(n))
        bytes.removeFirst(n)
        completion(part, nil, false, nil)
    }
}

enum FakePermission {
    static var granted = true
    static func reply(_ callback: (Bool) -> Void) { callback(granted) }
}

final class VoiceUnit {
    static weak var current: VoiceUnit?
    let playback = SampleBuffer(target: AudioFormat.playbackTarget, limit: AudioFormat.playbackLimit)
    let mic: Bool
    let emit: (Data) -> Void
    let level: (Float) -> Void
    var meter = LevelMeter()
    init(mic: Bool, onFrame: @escaping (Data) -> Void, onLevel: @escaping (Float) -> Void) throws {
        self.mic = mic; emit = onFrame; level = onLevel
        Self.current = self
    }
    func inject(_ samples: [Float]) {
        guard mic else { return }
        emit(PCM.encode(samples, samples.count))
        if let value = meter.add(samples, samples.count) { level(value) }
    }
    func stop() { Self.current = nil }
}

final class MicFeed {
    struct Missing: Error {}
    static weak var sink: SampleBuffer?
    let alive = true
    init(_ buffer: SampleBuffer) throws { Self.sink = buffer }
    func stop() { Self.sink = nil }
}

final class SystemTap {
    static weak var current: SystemTap?
    let followsDefaultOutput = true, silent = false
    let emit: (Data) -> Void
    init(_ send: @escaping (Data) -> Void) throws { emit = send; Self.current = self }
    func stop() { Self.current = nil }
}

@MainActor enum Probe {
    static var status: [String:String] = [:]
    static var buttons: [String:() -> Void] = [:]
    static var mute: [String:() -> Void] = [:]
    static func render(_ model: PhoneAudio) -> Bool {
        status.removeAll(); buttons.removeAll(); mute.removeAll()
        let sheet = AudioSheet(audio: model).frame(width: 390, height: 844)
        return ImageRenderer(content: sheet).cgImage != nil
    }
}
@MainActor func observedStatus(_ title: String, on: Bool, text: String) -> some View {
    Probe.status[title] = text
    return Status(on: on, text: text)
}
@MainActor func observedButton(_ title: String, _ label: String, action: @escaping () -> Void) -> some View {
    Probe.buttons[label] = action
    return Button(label, action: action)
}
@MainActor func observedMute(_ title: String, _ label: String, action: @escaping () -> Void) -> some View {
    Probe.mute[title] = action
    return Button(label, action: action)
}
