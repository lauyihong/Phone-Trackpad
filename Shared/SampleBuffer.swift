import Foundation
import os

/// Mono float ring buffer between an audio thread and the network.
/// Storage is preallocated and the lock only covers short copies.
///
/// `read` adds playback behaviour: it waits for `target` samples, then corrects clock
/// drift by consuming one sample more or less per call, and goes silent on underrun.
/// When more than `limit` samples queue up, the oldest are dropped down to `target`.
final class SampleBuffer {
    private let target: Int, limit: Int, capacity: Int
    private let ring: UnsafeMutablePointer<Float>
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private var head = 0, count = 0
    private var primed = false
    private var level = 0.0
    private var underruns = 0, overflows = 0

    init(target: Int, limit: Int) {
        precondition(target > 0 && limit >= target)
        self.target = target; self.limit = limit
        capacity = limit + 8_192
        ring = .allocate(capacity: capacity)
        ring.initialize(repeating: 0, count: capacity)
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
    }

    deinit { ring.deallocate(); lock.deallocate() }

    private func locked<T>(_ body: () -> T) -> T {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return body()
    }

    var stats: (queued: Int, underruns: Int, overflows: Int) { locked { (count, underruns, overflows) } }

    func reset() { locked { head = 0; count = 0; primed = false; level = 0; underruns = 0; overflows = 0 } }

    func write(_ samples: UnsafePointer<Float>, _ n: Int) {
        guard n > 0, n <= capacity else { return }
        locked {
            if count + n > limit {
                let drop = min(count, max(0, count + n - max(target, n)))
                head = (head + drop) % capacity
                count -= drop
                overflows += 1
                level = Double(target)
            }
            var tail = (head + count) % capacity
            for i in 0..<n {
                ring[tail] = samples[i]
                tail += 1
                if tail == capacity { tail = 0 }
            }
            count += n
        }
    }

    /// All or nothing; used to cut captured audio into frames.
    func take(_ out: UnsafeMutablePointer<Float>, _ n: Int) -> Bool {
        locked {
            guard count >= n else { return false }
            for i in 0..<n { out[i] = ring[(head + i) % capacity] }
            head = (head + n) % capacity
            count -= n
            return true
        }
    }

    /// Always fills `out`. Returns false when it wrote silence or ran dry.
    @discardableResult
    func read(_ out: UnsafeMutablePointer<Float>, _ n: Int) -> Bool {
        guard n > 1 else { if n == 1 { out[0] = 0 }; return false }
        return locked {
            var fadeIn = false
            if !primed {
                guard count >= max(target, n + 1) else {
                    for i in 0..<n { out[i] = 0 }
                    return false
                }
                primed = true
                fadeIn = true
                level = Double(count)
            }
            guard count > n else { // underrun: fade out what is left, then wait for `target` again
                let left = count
                for i in 0..<n { out[i] = i < left ? ring[(head + i) % capacity] * Float(left - i) / Float(left) : 0 }
                head = (head + left) % capacity
                count = 0
                primed = false
                underruns += 1
                return false
            }
            level += (Double(count) - level) * 0.02
            let t = Double(target)
            let used = level > t * 1.5 ? n + 1 : level < t * 0.6 ? n - 1 : n
            if used == n {
                for i in 0..<n { out[i] = ring[(head + i) % capacity] }
            } else {
                let step = Float(used - 1) / Float(n - 1)
                for i in 0..<n {
                    let p = Float(i) * step, k = min(Int(p), used - 1), f = p - Float(k)
                    let a = ring[(head + k) % capacity], b = ring[(head + min(k + 1, used - 1)) % capacity]
                    out[i] = a + (b - a) * f
                }
            }
            head = (head + used) % capacity
            count -= used
            if fadeIn { let m = min(n, 96); for i in 0..<m { out[i] *= Float(i) / Float(m) } }
            return true
        }
    }
}

enum PCM {
    static func encode(_ p: UnsafePointer<Float>, _ n: Int) -> Data {
        var d = Data(count: n * 2)
        d.withUnsafeMutableBytes { raw in
            for i in 0..<n {
                let v = p[i].isFinite ? max(-1, min(1, p[i])) : 0
                raw.storeBytes(of: Int16((v * 32_767).rounded()).littleEndian, toByteOffset: i * 2, as: Int16.self)
            }
        }
        return d
    }

    static func decode(_ d: Data) -> [Float] {
        d.withUnsafeBytes { raw in
            (0..<raw.count / 2).map { Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))) / 32_767 }
        }
    }
}
