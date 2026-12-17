import Combine
import Foundation

/// Turns 10 ms microphone frames into a 0...1 level about 20 times a second.
struct LevelMeter {
    static let framesPerUpdate = 5 // 50 ms
    static let idleLimit = 40 // polls without audio before falling to zero, about 200 ms
    static let floorDB: Float = -55, ceilingDB: Float = -5
    private static let release: Float = 0.12 // largest fall per update; rises are immediate

    private var loudest: Float = 0, frames = 0, idlePolls = 0
    private var level: Float = 0

    static func normalized(rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return 0 }
        return max(0, min(1, (20 * log10(rms) - floorDB) / (ceilingDB - floorDB)))
    }

    /// Returns a new level on every fifth frame.
    mutating func add(_ p: UnsafePointer<Float>, _ n: Int) -> Float? {
        var sum: Float = 0
        for i in 0..<n where p[i].isFinite { sum += p[i] * p[i] }
        loudest = max(loudest, (sum / Float(max(n, 1))).squareRoot())
        idlePolls = 0
        frames += 1
        guard frames == Self.framesPerUpdate else { return nil }
        level = max(Self.normalized(rms: loudest), level - Self.release)
        loudest = 0
        frames = 0
        return level
    }

    /// Call when a poll found no audio. Returns 0 once if the microphone has stalled.
    mutating func idle() -> Float? {
        idlePolls += 1
        guard idlePolls == Self.idleLimit, level > 0 || frames > 0 else { return nil }
        self = LevelMeter()
        return 0
    }
}

/// Published separately from `PhoneAudio`, so a level change redraws only the meter.
final class MicLevel: ObservableObject {
    @Published private(set) var value: Float = 0

    /// `live` is whether sound is really being sent; otherwise the level is always zero.
    func show(_ new: Float, live: Bool) {
        let v = live ? new : 0
        if v != value { value = v }
    }
}
