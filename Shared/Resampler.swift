import AVFAudio

/// Converts mono float audio from any device rate to 48 kHz and cuts it into 10 ms frames.
final class Resampler {
    let chunk: Int
    private let converter: AVAudioConverter?
    private let input: AVAudioPCMBuffer
    private let output: AVAudioPCMBuffer
    private let pending = SampleBuffer(target: AudioFormat.frameSamples, limit: 9_600)
    private let frame = UnsafeMutablePointer<Float>.allocate(capacity: AudioFormat.frameSamples)

    init(from rate: Double) throws {
        chunk = Int(rate / 100)
        guard rate >= 8_000, rate <= 384_000,
              let a = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let b = AVAudioFormat(standardFormatWithSampleRate: AudioFormat.sampleRate, channels: 1),
              let i = AVAudioPCMBuffer(pcmFormat: a, frameCapacity: AVAudioFrameCount(chunk)),
              let o = AVAudioPCMBuffer(pcmFormat: b, frameCapacity: 2_048)
        else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudio_ParamError)) }
        input = i
        output = o
        converter = rate == AudioFormat.sampleRate ? nil : AVAudioConverter(from: a, to: b)
        if rate != AudioFormat.sampleRate, converter == nil { throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudio_ParamError)) }
        input.frameLength = AVAudioFrameCount(chunk)
    }

    deinit { frame.deallocate() }

    func drain(_ source: SampleBuffer, _ emit: (UnsafePointer<Float>) -> Void) {
        while source.take(input.floatChannelData![0], chunk) {
            if let converter {
                var given = false
                var error: NSError?
                let status = converter.convert(to: output, error: &error) { _, state in
                    if given { state.pointee = .noDataNow; return nil }
                    given = true
                    state.pointee = .haveData
                    return self.input
                }
                guard status != .error else { continue }
                pending.write(output.floatChannelData![0], Int(output.frameLength))
            } else {
                pending.write(input.floatChannelData![0], chunk)
            }
            while pending.take(frame, AudioFormat.frameSamples) { emit(frame) }
        }
    }
}
