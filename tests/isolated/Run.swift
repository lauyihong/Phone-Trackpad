import SwiftUI
import Foundation

@MainActor
final class Exercise: ObservableObject {
    @Published var lines: [String] = []
    @Published var finished = false
    var failed = 0
    var summary: String { "\(lines.count) checks · \(failed) failed" }
    let phone = PhoneAudio(), mac = MacAudio()
    let up = FakeLink(), down = FakeLink()
    var replies = 0
    func check(_ ok: Bool, _ name: String) {
        lines.append((ok ? "PASS  " : "FAIL  ") + name)
        if !ok { failed += 1 }
    }
    func settle(_ count: Int) async {
        for _ in 0..<200 {
            if replies >= count { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
    func screen(_ mic: String, _ sound: String) {
        let rendered = Probe.render(phone)
        check(rendered && Probe.status["Microphone"] == mic && Probe.status["Speaker"] == sound,
              "Sheet: Mic " + mic + ", Speaker " + sound)
    }
    func press(_ key: String, mute: Bool = false) async {
        let n = replies
        guard let action = (mute ? Probe.mute : Probe.buttons)[key] else {
            check(false, "Missing button " + key)
            return
        }
        action()
        await settle(n + 1)
    }
    func pump() {
        // Two distinguishable synthetic sample patterns. Never play them on a device.
        let a = (0..<480).map { Float($0 % 2 == 0 ? 0.25 : -0.25) }
        let b = (0..<480).map { Float($0 % 2 == 0 ? -0.5 : 0.5) }
        for _ in 0..<6 {
            VoiceUnit.current?.inject(a)
            SystemTap.current?.emit(PCM.encode(b, b.count))
        }
    }
    func read(_ sink: SampleBuffer?) -> [Float] {
        var block = [Float](repeating: 42, count: 480)
        sink?.read(&block, block.count)
        return block
    }
    func drained(_ sink: SampleBuffer?) -> Bool {
        guard let sink else { return false }
        for _ in 0..<14 { _ = read(sink) }
        return read(sink).allSatisfy { $0 == 0 }
    }
    func run() async {
        guard lines.isEmpty else { return }
        up.deliver = { [weak self] f in
            switch f {
            case .request(let r): self?.mac.handle(r)
            case .audio(let pcm): self?.mac.play(pcm)
            default: self?.check(false, "Unexpected uplink")
            }
        }
        down.deliver = { [weak self] f in
            if case .status = f { self?.replies += 1 }
            self?.phone.receive(f)
        }
        phone.attach(up); mac.attach(down)
        defer {
            phone.detach(); mac.detach()
            Probe.buttons.removeAll(); Probe.mute.removeAll()
            finished = true
        }
        screen("Off","Off")
        guard Probe.buttons["Start Mic"] != nil, Probe.buttons["Start Speaker"] != nil else {
            check(false, "SwiftUI actions unavailable"); return
        }
        FakePermission.granted = false
        Probe.buttons["Start Mic"]?()
        for _ in 0..<20 where phone.message == nil { try? await Task.sleep(nanoseconds: 5_000_000) }
        check(phone.message != nil && mac.request.isEmpty && !phone.active, "Denied mock permission sends nothing")
        FakePermission.granted = true
        await press("Start Mic")
        screen("On","Off")
        pump()
        await Task.yield()
        check(mac.request == .mic && up.sent == 6 && down.sent == 0 && mac.reception == .signal,
              "Mic only sends phone to Mac")
        check(abs(read(MicFeed.sink)[200] - 0.25) < 0.001 && phone.level.value > 0, "Mic sink and local meter")
        check(read(VoiceUnit.current?.playback).allSatisfy { $0 == 0 }, "No mic loopback")
        await press("Microphone", mute: true)
        screen("Muted","Off")
        pump()
        check(up.sent == 6 && phone.level.value == 0, "Mic mute blocks transmission")
        await press("Stop Mic")
        screen("Off","Off")
        await press("Start Speaker")
        screen("Off","On")
        pump()
        check(mac.request == .speaker && up.sent == 6 && down.sent == 6 && MicFeed.sink == nil,
              "Speaker only sends Mac to phone")
        check(abs(read(VoiceUnit.current?.playback)[200] + 0.5) < 0.001, "Speaker sink")
        await press("Speaker", mute: true)
        screen("Off","Muted")
        pump()
        check(down.sent == 6 && read(VoiceUnit.current?.playback).allSatisfy { $0 == 0 }, "Speaker mute clears queue")
        await press("Speaker", mute: true)
        screen("Off","On")
        await press("Start Mic")
        screen("On","On")
        pump()
        check(abs(read(MicFeed.sink)[200] - 0.25) < 0.001 &&
              abs(read(VoiceUnit.current?.playback)[200] + 0.5) < 0.001, "Duplex channels stay separate")
        up.drop = true; down.drop = true
        pump()
        check(drained(MicFeed.sink) && drained(VoiceUnit.current?.playback), "Both sinks go silent after loss")
        up.drop = false; down.drop = false
        pump()
        check(abs(read(MicFeed.sink)[200] - 0.25) < 0.001 &&
              abs(read(VoiceUnit.current?.playback)[200] + 0.5) < 0.001, "Both sinks recover on fresh frames")
        await press("Stop Speaker")
        screen("On","Off")
        let old = replies
        phone.stop(nil)
        await settle(old + 1)
        screen("Off","Off")
        mac.allowed = false
        await press("Start Mic")
        screen("Blocked","Off")
        let before = up.sent
        pump()
        check(before == up.sent, "Mac refusal blocks mic data")
        phone.detach(); mac.detach()
        screen("Off","Off")
    }
}

#if os(macOS)
@main struct Headless {
    @MainActor static func main() async {
        // Separate from the audio results so the formatting check never inflates the count.
        let sample = Exercise()
        sample.check(true, "example")
        sample.check(false, "example")
        precondition(sample.summary == "2 checks · 1 failed")
        let test = Exercise()
        await test.run()
        for line in test.lines { print(line) }
        print(test.summary)
        exit(test.failed == 0 ? 0 : 1)
    }
}
#elseif targetEnvironment(simulator)
@main struct OfflineAudioTest: App {
    @StateObject private var test = Exercise()
    var body: some Scene {
        WindowGroup {
            VStack {
                Text("OFFLINE AUDIO TEST").font(.headline)
                Text(verbatim: test.finished ? test.summary : "Testing…")
                    .foregroundStyle(test.failed == 0 ? Color.primary : .red)
                List(test.lines.indices, id: \.self) { i in
                    Text(test.lines[i]).font(.system(size: 12, design: .monospaced))
                }
            }.task { await test.run() }
        }
    }
}
#else
#error("This harness is not for physical devices")
#endif
