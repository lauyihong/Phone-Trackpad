import SwiftUI

typealias ColorToken = (light: RGBA, dark: RGBA)

extension Color {
    init(_ token: ColorToken) {
        #if os(iOS)
        self.init(uiColor: UIColor { t in
            let c = t.userInterfaceStyle == .dark ? token.dark : token.light
            return UIColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { a in
            let c = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? token.dark : token.light
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
        })
        #endif
    }
}

extension View {
    func type(_ t: TypeToken, _ color: ColorToken = Tokens.Colors.text) -> some View {
        font(.system(size: t.size, weight: t.weight, design: t.mono ? .monospaced : .default))
            .tracking(t.tracking)
            .lineSpacing(max(0, t.size * (t.lineHeight - 1.2)))
            .foregroundStyle(Color(color))
    }

    func hairline(_ color: ColorToken = Tokens.Colors.panelBorder) -> some View {
        overlay(Rectangle().strokeBorder(Color(color), lineWidth: Tokens.Border.hairline))
    }
}

struct Label12: View {
    let text: String
    var color: ColorToken = Tokens.Colors.textSecondary
    init(_ text: String, _ color: ColorToken = Tokens.Colors.textSecondary) { self.text = text; self.color = color }
    var body: some View { Text(text).type(Tokens.TypeScale.label, color).textCase(.uppercase) }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Color(Tokens.Colors.line)).frame(height: Tokens.Border.hairline) }
}

/// Filled dot = on, hollow dot = off. Always paired with a word.
struct Status: View {
    let on: Bool
    let text: String
    var body: some View {
        HStack(spacing: Tokens.Space.s2) {
            Circle().strokeBorder(Color(Tokens.Colors.text), lineWidth: 1)
                .background(Circle().fill(on ? Color(Tokens.Colors.text) : .clear))
                .frame(width: Tokens.Size.dot, height: Tokens.Size.dot)
            Label12(text, Tokens.Colors.text)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(Tokens.TypeScale.label, Tokens.Colors.onAction).textCase(.uppercase)
            .padding(.horizontal, Tokens.Space.s6)
            .frame(minHeight: Tokens.Size.iconButton)
            .background(Color(Tokens.Colors.action))
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
            .animation(.easeInOut(duration: Tokens.Duration.feedback), value: configuration.isPressed)
    }
}

struct LinkButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(Tokens.TypeScale.label, configuration.isPressed ? Tokens.Colors.textStrong : Tokens.Colors.textSecondary)
            .textCase(.uppercase)
            .padding(.bottom, Tokens.Space.s1)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(configuration.isPressed ? Tokens.Colors.textStrong : Tokens.Colors.lineStrong)).frame(height: 1)
            }
            .frame(minHeight: Tokens.Size.iconButton)
            .contentShape(Rectangle())
    }
}
