import AVFAudio
import CoreAudio

private func check(_ status: OSStatus) throws {
    if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
}

private func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T) throws -> T {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value = value, size = UInt32(MemoryLayout<T>.size)
    try withUnsafeMutablePointer(to: &value) { try check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)) }
    return value
}

private func translate<Q>(_ selector: AudioObjectPropertySelector, _ qualifier: Q) throws -> AudioObjectID {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var qualifier = qualifier, result = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
    try withUnsafeMutablePointer(to: &qualifier) {
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<Q>.size), $0, &size, &result))
    }
    return result
}

/// Plays the phone's microphone into the driver's hidden feed, which the driver exposes as "iPhone Microphone".
final class MicFeed {
    struct Missing: Error {}
    private let device: AudioObjectID
    private var proc: AudioDeviceIOProcID?

    init(_ buffer: SampleBuffer) throws {
        guard let id = try? translate(kAudioHardwarePropertyTranslateUIDToDevice, AudioFormat.feedUID as CFString), id != kAudioObjectUnknown
        else { throw Missing() }
        device = id
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, id, nil) { _, _, _, output, _ in
            for b in UnsafeMutableAudioBufferListPointer(output) {
                if let p = b.mData?.assumingMemoryBound(to: Float.self) { buffer.read(p, Int(b.mDataByteSize) / 4) }
            }
        })
        do { try check(AudioDeviceStart(id, proc)) } catch { stop(); throw error }
    }

    deinit { stop() }

    var alive: Bool { (try? read(device, kAudioDevicePropertyDeviceIsAlive, UInt32(0))) == 1 }

    func stop() {
        guard let p = proc else { return }
        AudioDeviceStop(device, p)
        AudioDeviceDestroyIOProcID(device, p)
        proc = nil
    }
}

/// Captures what other apps play, using a Core Audio process tap. macOS asks for permission on first use.
/// Our own process is excluded, so the phone's microphone can never be sent back to the phone.
/// While capturing, the Mac's own speaker is silent; stopping restores it.
final class SystemTap {
    private let outputUID: String
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var pump: DispatchSourceTimer?
    private let activity = Activity()

    private final class Activity {
        private let lock = NSLock()
        private var last = ProcessInfo.processInfo.systemUptime
        func mark() { lock.withLock { last = ProcessInfo.processInfo.systemUptime } }
        var idle: TimeInterval { lock.withLock { ProcessInfo.processInfo.systemUptime - last } }
    }

    var silent: Bool { activity.idle > 3 }
    var followsDefaultOutput: Bool { (try? Self.defaultOutputUID()) == outputUID }

    private static func defaultOutputUID() throws -> String {
        let id = try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown))
        return try read(id, kAudioDevicePropertyDeviceUID, "" as CFString) as String
    }

    init(onFrame: @escaping (Data) -> Void) throws {
        outputUID = try Self.defaultOutputUID()
        do { try start(onFrame) } catch { stop(); throw error }
    }

    deinit { stop() }

    private func start(_ onFrame: @escaping (Data) -> Void) throws {
        let me = try translate(kAudioHardwarePropertyTranslatePIDToProcessObject, getpid())
        guard me != kAudioObjectUnknown else { try check(kAudioHardwareBadObjectError); return } // never risk an echo loop

        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [me])
        description.name = "Phone Trackpad"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap))

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Phone Trackpad Capture",
            kAudioAggregateDeviceUIDKey: "PhoneTrackpadCapture-" + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID, // supplies the clock
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        try check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate))

        let rate = try read(aggregate, kAudioDevicePropertyNominalSampleRate, Float64(0))
        let resampler = try Resampler(from: rate)
        let captured = SampleBuffer(target: resampler.chunk, limit: Int(rate / 5))

        // A headset's own microphone would come first in the list; the tap is the last buffer.
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil) { _, input, _, _, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let b = list.last, let p = b.mData?.assumingMemoryBound(to: Float.self) else { return }
            let channels = max(1, Int(b.mNumberChannels)), frames = Int(b.mDataByteSize) / 4 / channels
            if channels > 1 { // mix down in place
                for i in 0..<frames {
                    var sum: Float = 0
                    for c in 0..<channels { sum += p[i * channels + c] }
                    p[i] = sum / Float(channels)
                }
            }
            captured.write(p, frames)
        })

        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "audio.tap", qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .milliseconds(1))
        let activity = activity
        timer.setEventHandler {
            resampler.drain(captured) { samples in
                if (0..<AudioFormat.frameSamples).contains(where: { samples[$0] != 0 }) { activity.mark() }
                onFrame(PCM.encode(samples, AudioFormat.frameSamples))
            }
        }
        timer.resume()
        pump = timer
        try check(AudioDeviceStart(aggregate, proc))
    }

    func stop() {
        pump?.cancel()
        pump = nil
        if aggregate != kAudioObjectUnknown {
            if let p = proc { AudioDeviceStop(aggregate, p); AudioDeviceDestroyIOProcID(aggregate, p); proc = nil }
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = AudioObjectID(kAudioObjectUnknown)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
    }
}
