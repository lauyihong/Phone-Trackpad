// Pure in-memory tests: no sockets, no audio devices, no keychain. Run: bash tools/test-audio.sh
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", name); if !ok { failures += 1 } }
func ramp(_ from: Int, _ n: Int) -> [Float] { (0..<n).map { Float(from + $0) } }

// Wire format
let toggle = Frame.toggleSkydive.data
check(toggle == Data([10, 0, 0, 0, 0, 0, 0, 0, 0]) && Frame.header(toggle) == .complete(.toggleSkydive), "Skydive toggle round trip")
check((1...8).allSatisfy { index in
    var invalid = toggle
    invalid[index] = 1
    return Frame.header(invalid) == nil
}, "Skydive toggle rejects nonzero reserved bytes")
let pointer = Message(.move, -12.5, 0.25).data
check(Frame.header(pointer) == .complete(.pointer(pointer)) && Message(pointer)?.x == -12.5, "pointer messages keep their original bytes")
let request: AudioRequest = [.mic, .micMuted]
check(Frame.header(Frame.request(request).data) == .complete(.request(request)), "request round trip")
check(Frame.header(Frame.status(mic: .driverMissing, speaker: .silent).data) == .complete(.status(mic: .driverMissing, speaker: .silent)), "status round trip")
let pcm = Data((0..<AudioFormat.frameBytes).map { UInt8($0 & 255) })
let wire = Frame.audio(pcm).data
check(wire.count == 969 && Frame.header(wire.prefix(9)) == .audioFollows && wire.suffix(960) == pcm, "audio frame layout")
check(Frame.header(Data([9, 0xFF, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0])) == nil, "oversized audio length rejected")
check(Frame.header(Data([7, 16, 0, 0, 0, 0, 0, 0, 0])) == nil, "unknown request flag rejected")
check(Frame.header(Data([8, 99, 0, 0, 0, 0, 0, 0, 0])) == nil && Frame.header(Data([0] + [UInt8](repeating: 0, count: 8))) == nil, "unknown status and kind rejected")
for _ in 0..<100_000 { _ = Frame.header(Data((0..<9).map { _ in .random(in: 0...255) })) }
check(true, "100000 random headers parsed without a crash")

// PCM
let wave = (0..<480).map { Float(sin(Double($0) * 0.1)) * 0.8 }
check(zip(wave, PCM.decode(PCM.encode(wave, 480))).allSatisfy { abs($0 - $1) < 0.0001 }, "PCM round trip")
check(PCM.decode(PCM.encode([2, -2, .nan, .infinity], 4)) == [1, -1, 0, 0], "PCM clamps and removes NaN")

// Sender back-pressure
var completions: [() -> Void] = []
let sender = AudioSender { _, sent in completions.append(sent) }
check(!sender.send(pcm) && completions.isEmpty, "nothing is sent until enabled")
sender.enabled = true
check((0..<50).filter { _ in sender.send(pcm) }.count == AudioSender.maxInFlight, "a stalled network holds at most 80 ms")
completions.removeFirst()()
check(sender.send(pcm) && !sender.send(pcm), "sending resumes as the network drains")
sender.enabled = false
completions.forEach { $0() }
check(!sender.send(pcm), "disabling stops at once")

// Playback buffer
var out = [Float](repeating: 9, count: 480)
let b = SampleBuffer(target: 1_920, limit: 5_760)
b.write(ramp(0, 480), 480)
check(!b.read(&out, 480) && out.allSatisfy { $0 == 0 }, "silent until 40 ms are queued")
b.write(ramp(480, 1_440), 1_440)
check(b.read(&out, 480) && out[0] == 0 && out[200] == 200, "then plays from the beginning")
check(b.read(&out, 480) && out == ramp(480, 480), "samples stay in order")
for i in 0..<100 { b.write(ramp(i * 480, 480), 480) }
check(b.stats.queued <= 5_760 && b.stats.overflows > 0, "a burst never queues more than 120 ms")
while b.read(&out, 480) {}
check(!b.read(&out, 480) && out.allSatisfy { $0 == 0 } && b.stats.underruns == 1, "underrun goes silent and waits again")

/// Simulated time: frames arrive with clock error and random network delay; the device reads 512 samples at a time.
func simulate(minutes: Double, ppm: Double, jitterMs: Double) -> (underruns: Int, overflows: Int, worst: Int) {
    let b = SampleBuffer(target: AudioFormat.playbackTarget, limit: AudioFormat.playbackLimit)
    let frame = [Float](repeating: 0.1, count: 480)
    var out = [Float](repeating: 0, count: 512), random = SystemRandomNumberGenerator()
    var n = 0.0, arrival = 0.0, worst = 0, t = 0.0
    while t < minutes * 60 {
        while arrival <= t {
            b.write(frame, 480)
            n += 1
            arrival = max(arrival, n * 0.01 / (1 + ppm / 1e6) + .random(in: 0...jitterMs / 1000, using: &random))
        }
        b.read(&out, 512)
        if t > 1 { worst = max(worst, b.stats.queued) }
        t += 512 / 48_000
    }
    let s = b.stats
    return (s.underruns, s.overflows, worst)
}
for ppm in [-200.0, 0, 200] {
    let r = simulate(minutes: 10, ppm: ppm, jitterMs: 15)
    check(r.underruns == 0 && r.overflows == 0, "10 simulated min, \(Int(ppm)) ppm clock error, 15 ms jitter: no dropouts, peak queue \(r.worst / 48) ms")
}

// Resampling
for rate in [44_100.0, 48_000, 96_000] {
    let source = SampleBuffer(target: Int(rate / 100), limit: Int(rate / 5)), r = try! Resampler(from: rate)
    var got: [Float] = [], phase = 0
    for _ in 0..<100 {
        let chunk = (0..<r.chunk).map { Float(sin(2 * .pi * 1_000 * Double(phase + $0) / rate)) * 0.5 }
        phase += r.chunk
        source.write(chunk, r.chunk)
        r.drain(source) { got += UnsafeBufferPointer(start: $0, count: 480) }
    }
    let tail = got.suffix(24_000), crossings = zip(tail, tail.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
    check(got.count >= 46_000 && got.count <= 48_000 && abs(crossings - 500) <= 1 && abs((tail.max() ?? 0) - 0.5) < 0.01,
          "\(Int(rate)) Hz to 48 kHz keeps a 1 kHz tone at pitch and level")
}

// Microphone level
func tone(_ amplitude: Float) -> [Float] { (0..<480).map { amplitude * Float(sin(2 * .pi * 1_000 * Double($0) / 48_000)) } }
func levels(_ meter: inout LevelMeter, _ amplitude: Float, frames: Int) -> [Float] { (0..<frames).compactMap { _ in meter.add(tone(amplitude), 480) } }
var meter = LevelMeter()
check(levels(&meter, 0, frames: 100) == [Float](repeating: 0, count: 20), "silence reads zero, 20 updates a second")
let quiet = levels(&meter, 0.01, frames: 5)[0], speech = levels(&meter, 0.1, frames: 5)[0], loud = levels(&meter, 1, frames: 5)[0]
check(quiet > 0 && quiet < speech && speech < loud && loud == 1, "louder sound reads higher: \(quiet), \(speech), \(loud)")
let fall = levels(&meter, 0, frames: 50)
check(fall[0] > 0.8 && zip(fall, fall.dropFirst()).allSatisfy { $0 >= $1 } && fall.last == 0, "level falls smoothly to zero within half a second")
check(meter.add([.nan, .infinity], 2) == nil && LevelMeter.normalized(rms: .nan) == 0, "bad samples are ignored")
_ = levels(&meter, 1, frames: 9)
let stalled = (0..<200).compactMap { _ in meter.idle() }
check(stalled == [0], "a stalled microphone drops to zero once")
let shown = MicLevel()
shown.show(0.7, live: true)
let whileLive = shown.value
shown.show(0, live: false)
let afterStop = shown.value
shown.show(0.7, live: false)
check(whileLive == 0.7 && afterStop == 0 && shown.value == 0, "zero after stop, and a late value cannot bring it back")

// Synthetic iPhone frames through the actual encoder, sender and Mac-side decoding.
var reception = MicReception()
var wireTime = 0.0
let feedBuffer = SampleBuffer(target: AudioFormat.playbackTarget, limit: AudioFormat.playbackLimit)
let synthetic = AudioSender { data, done in
    defer { done() }
    guard Frame.header(data.prefix(Message.size)) == .audioFollows else { return }
    let samples = PCM.decode(Data(data.dropFirst(Message.size)))
    reception.accept(samples, at: wireTime)
    feedBuffer.write(samples, samples.count)
}
check(reception.state(at: 0) == .waiting, "ready alone is not evidence of mic frames")
synthetic.enabled = true
_ = synthetic.send(PCM.encode(tone(0), 480))
check(reception.state(at: 0) == .quiet, "silent PCM distinct from no frames")
for i in 1...5 {
    wireTime = Double(i) / 100
    _ = synthetic.send(PCM.encode(tone(0.2), 480))
}
var block = [Float](repeating: 0, count: 512)
check(reception.state(at: wireTime) == .signal && feedBuffer.read(&block, 512) && block.contains(where: { abs($0) > 0.1 }),
      "synthetic mic reaches the Mac playback buffer across a 480/512 frame boundary")
wireTime = 1.2
_ = synthetic.send(PCM.encode(tone(0), 480))
check(reception.state(at: wireTime) == .quiet, "old signal expires during silence")
synthetic.enabled = false
_ = synthetic.send(PCM.encode(tone(0.5), 480))
check(reception.state(at: 2.3) == .waiting, "stalled or disabled sender returns to no frames")
for leg: AudioRequest in [.mic, .speaker] {
    let bytes = Frame.request(leg).data
    check(bytes[1] == (leg == .mic ? 1 : 2) && Frame.header(bytes) == .complete(.request(leg)), "independent direction flag \(leg.rawValue)")
}

// Two threads, as in the app (meaningful under the thread sanitizer)
let shared = SampleBuffer(target: 1_920, limit: 5_760)
DispatchQueue.concurrentPerform(iterations: 2) { side in
    var block = [Float](repeating: 0.5, count: 480)
    for _ in 0..<20_000 { if side == 0 { shared.write(block, 480) } else { shared.read(&block, 480) } }
}
check(shared.stats.queued <= 5_760, "concurrent reader and writer")
exit(failures == 0 ? 0 : 1)
