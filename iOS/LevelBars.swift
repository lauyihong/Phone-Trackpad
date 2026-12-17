import SwiftUI

/// Square segments that fill from the left, in the same single color as the status dots.
struct LevelBars: View {
    static let segments = 8
    let value: Float

    static func lit(_ value: Float) -> Int { value <= 0 ? 0 : min(segments, Int((value * Float(segments)).rounded(.up))) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Self.segments, id: \.self) { i in
                Rectangle().fill(Color(i < Self.lit(value) ? Tokens.Colors.text : Tokens.Colors.lineStrong))
                    .frame(width: Tokens.Space.s1, height: Tokens.Space.s3)
            }
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

struct MicLevelBars: View {
    @ObservedObject var level: MicLevel
    var body: some View { LevelBars(value: level.value) }
}

/// Layout of the audio strip. Words keep their size: on narrow phones the gaps tighten first,
/// and the meter is left out only while the microphone is not live, when it would read zero.
struct AudioStripRow<Meter: View>: View {
    typealias Item = (on: Bool, text: String)
    let mic: Item?
    let sound: Item?
    let meter: Meter
    let stop: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(Tokens.Space.s3, showMeter: true)
            row(Tokens.Space.s2, showMeter: true)
            row(Tokens.Space.s2, showMeter: mic?.on == true)
        }
        .padding(.horizontal, Tokens.Space.s3)
        .background(Color(Tokens.Colors.surface)).hairline()
    }

    private func row(_ gap: CGFloat, showMeter: Bool) -> some View {
        HStack(spacing: gap) {
            if let mic {
                Status(on: mic.on, text: mic.text)
                if showMeter { meter }
            }
            if let sound { Status(on: sound.on, text: sound.text) }
            Spacer(minLength: 0)
            Button("Stop", action: stop).buttonStyle(LinkButton()).accessibilityLabel("Stop all audio")
        }
        .lineLimit(1)
    }
}
