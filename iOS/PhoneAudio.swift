import AudioToolbox
import AVFAudio
import Network
import UIKit

/// The phone's microphone and speaker. Nothing starts without a tap, and any
/// disconnect, interruption or lost audio route stops both directions.
final class PhoneAudio: ObservableObject {
    @Published private(set) var request: AudioRequest = []
    @Published private(set) var macMic = LegState.off
    @Published private(set) var macSpeaker = LegState.off
    @Published private(set) var message: String?
    let level = MicLevel()

    private var connection: NWConnection?
    private var sender: AudioSender?
    private var unit: VoiceUnit?
    private var observers: [NSObjectProtocol] = []

    var active: Bool { !request.isDisjoint(with: [.mic, .speaker]) }

    init() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
                guard n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
                self?.stop("Audio was interrupted and has stopped. Start it again when you are ready.")
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
                guard n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                self?.stop("The audio device was disconnected, so audio has stopped.")
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                self?.stop("iOS restarted its audio service, so audio has stopped.")
            },
        ]
    }

    // MARK: Connection

    func attach(_ c: NWConnection) {
        connection = c
        sender = AudioSender(c)
        message = nil
    }

    func detach() {
        stop(nil, notify: false)
        sender = nil
        connection = nil
    }

    func receive(_ frame: Frame) {
        switch frame {
        case .status(let mic, let speaker):
            macMic = mic
            macSpeaker = speaker
            updateSender()
        case .audio(let pcm):
            guard let unit, request.contains(.speaker), !request.contains(.speakerMuted) else { return }
            let samples = PCM.decode(pcm)
            unit.playback.write(samples, samples.count)
        case .pointer, .request, .toggleSkydive: break
        }
    }

    // MARK: Controls

    func startMic() {
        message = nil
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.connection != nil else { return }
                guard granted else {
                    self.message = "Microphone access is off. Turn it on in Settings, Privacy & Security, Microphone."
                    return
                }
                self.change(self.request.union(.mic).subtracting(.micMuted))
            }
        }
    }

    func startSpeaker() { message = nil; change(request.union(.speaker).subtracting(.speakerMuted)) }
    func stopMic() { change(request.subtracting([.mic, .micMuted])) }
    func stopSpeaker() { change(request.subtracting([.speaker, .speakerMuted])) }
    func toggleMicMute() { if request.contains(.mic) { change(request.symmetricDifference(.micMuted)) } }
    func toggleSpeakerMute() { if request.contains(.speaker) { change(request.symmetricDifference(.speakerMuted)) } }

    func stop(_ text: String?, notify: Bool = true) {
        guard active || unit != nil else { return }
        sender?.enabled = false
        level.show(0, live: false)
        request = []
        macMic = .off
        macSpeaker = .off
        closeUnit()
        if notify { sendRequest() }
        if let text { message = text }
    }

    private func change(_ new: AudioRequest) {
        guard connection != nil, new != request else { return }
        let legs: AudioRequest = [.mic, .speaker]
        let rebuild = new.intersection(legs) != request.intersection(legs)
        request = new
        if rebuild {
            closeUnit()
            if active {
                do { try openUnit() } catch {
                    return stop("The iPhone could not start audio: \(error.localizedDescription)")
                }
            }
        }
        if new.contains(.speakerMuted) { unit?.playback.reset() }
        updateSender()
        sendRequest()
    }

    /// The microphone is only transmitted after the Mac confirms it is receiving.
    private func updateSender() {
        sender?.enabled = request.contains(.mic) && !request.contains(.micMuted) && macMic == .running
        if sender?.enabled != true { level.show(0, live: false) }
    }

    private func sendRequest() {
        connection?.send(content: Frame.request(request).data, completion: .contentProcessed { _ in })
    }

    private func openUnit() throws {
        let mic = request.contains(.mic)
        let session = AVAudioSession.sharedInstance()
        // Bluetooth is left out on purpose while the microphone is on: this feature uses the iPhone's own microphone and speaker.
        if mic { try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker]) }
        else { try session.setCategory(.playback, mode: .default) }
        try session.setPreferredSampleRate(AudioFormat.sampleRate)
        try session.setPreferredIOBufferDuration(0.01)
        try session.setActive(true)
        let sender = sender
        unit = try VoiceUnit(mic: mic, onFrame: { sender?.send($0) }, onLevel: { [weak self] value in
            // Checked again on the main queue, so a late value cannot reappear after a stop.
            DispatchQueue.main.async { self?.level.show(value, live: self?.sender?.enabled == true) }
        })
    }

    private func closeUnit() {
        guard let old = unit else { return }
        unit = nil
        old.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// With the microphone: Apple's voice-processing unit, which removes the speaker's sound
/// from the microphone (echo cancellation). Speaker only: a plain output unit, no microphone access.
private final class VoiceUnit {
    let playback = SampleBuffer(target: AudioFormat.playbackTarget, limit: AudioFormat.playbackLimit)
    private let capture = SampleBuffer(target: AudioFormat.frameSamples, limit: 4_800)
    private static let maxFrames = 4_096
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: VoiceUnit.maxFrames)
    private var unit: AudioUnit?
    private var pump: DispatchSourceTimer?

    init(mic: Bool, onFrame: @escaping (Data) -> Void, onLevel: @escaping (Float) -> Void) throws {
        var d = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                          componentSubType: mic ? kAudioUnitSubType_VoiceProcessingIO : kAudioUnitSubType_RemoteIO,
                                          componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &d) else { throw Self.error(kAudio_ParamError) }
        do {
            try Self.check(AudioComponentInstanceNew(component, &unit))
            try configure(mic: mic)
        } catch { stop(); throw error }
        guard mic else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "audio.capture", qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .milliseconds(1))
        let capture = capture
        var meter = LevelMeter()
        timer.setEventHandler {
            withUnsafeTemporaryAllocation(of: Float.self, capacity: AudioFormat.frameSamples) { frame in
                let p = frame.baseAddress!
                var heard = false
                while capture.take(p, AudioFormat.frameSamples) {
                    heard = true
                    onFrame(PCM.encode(p, AudioFormat.frameSamples))
                    if let value = meter.add(p, AudioFormat.frameSamples) { onLevel(value) }
                }
                if !heard, let value = meter.idle() { onLevel(value) }
            }
        }
        timer.resume()
        pump = timer
    }

    deinit { stop(); scratch.deallocate() }

    private func configure(mic: Bool) throws {
        guard let unit else { return }
        let word = UInt32(MemoryLayout<UInt32>.size)
        var on: UInt32 = 1, maxFrames = UInt32(Self.maxFrames)
        var format = AudioStreamBasicDescription(mSampleRate: AudioFormat.sampleRate, mFormatID: kAudioFormatLinearPCM,
                                                 mFormatFlags: kAudioFormatFlagsNativeFloatPacked, mBytesPerPacket: 4, mFramesPerPacket: 1,
                                                 mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let callbackSize = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        let me = Unmanaged.passUnretained(self).toOpaque()

        try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxFrames, word))
        try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &on, word))
        try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, formatSize))
        var render = AURenderCallbackStruct(inputProc: { me, _, _, _, frames, data in
            let me = Unmanaged<VoiceUnit>.fromOpaque(me).takeUnretainedValue()
            guard let data else { return noErr }
            for b in UnsafeMutableAudioBufferListPointer(data) {
                if let p = b.mData?.assumingMemoryBound(to: Float.self) { me.playback.read(p, min(Int(frames), Int(b.mDataByteSize) / 4)) }
            }
            return noErr
        }, inputProcRefCon: me)
        try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &render, callbackSize))

        if mic {
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, word))
            try Self.check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &format, formatSize))
            var input = AURenderCallbackStruct(inputProc: { me, flags, time, _, frames, _ in
                let me = Unmanaged<VoiceUnit>.fromOpaque(me).takeUnretainedValue()
                guard let unit = me.unit, Int(frames) <= VoiceUnit.maxFrames else { return noErr }
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 4, mData: me.scratch))
                let status = AudioUnitRender(unit, flags, time, 1, frames, &list)
                if status == noErr { me.capture.write(me.scratch, Int(frames)) }
                return status
            }, inputProcRefCon: me)
            try Self.check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 1, &input, callbackSize))
        }
        try Self.check(AudioUnitInitialize(unit))
        try Self.check(AudioOutputUnitStart(unit))
    }

    func stop() {
        pump?.cancel()
        pump = nil
        guard let old = unit else { return }
        AudioOutputUnitStop(old)
        AudioUnitUninitialize(old)
        AudioComponentInstanceDispose(old)
        unit = nil
    }

    private static func error(_ status: OSStatus) -> NSError { NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    private static func check(_ status: OSStatus) throws { if status != noErr { throw error(status) } }
}
