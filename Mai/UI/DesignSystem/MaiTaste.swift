import SwiftUI

enum MaiTaste {
    enum Typography {
        static let trackTitle = Font.system(.title2, design: .rounded, weight: .bold)
        static let trackArtist = Font.subheadline
        static let timecode = Font.system(.caption, design: .monospaced, weight: .medium)
    }

    enum Motion {
        static let morph = Animation.spring(duration: 0.36, bounce: 0.09)
        /// Mai and the record trading places.
        static let stage = Animation.spring(duration: 0.52, bounce: 0.14)
        static let words = Animation.spring(duration: 0.38, bounce: 0)
        static let press = Animation.spring(duration: 0.28, bounce: 0.3)
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.96) : Color(red: 0.065, green: 0.093, blue: 0.16)
    }
}

extension View {
    /// What a part of the screen is called, for the eye and for VoiceOver.
    func heading(_ size: Font.TextStyle) -> some View {
        font(.system(size, design: .rounded, weight: .bold)).accessibilityAddTraits(.isHeader)
    }
}

/// Give under a finger straight away and spring back on release.
struct PressStyle: ButtonStyle {
    var depth: CGFloat = 0.9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? depth : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(MaiTaste.Motion.press, value: configuration.isPressed)
    }
}

/// One view steps back as another steps forward. Whoever is off stage stays
/// ready, so coming back is instant and nothing loses its place.
struct StageDepth: ViewModifier {
    let isOn: Bool
    var scale: CGFloat = 1
    var drop: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isOn || reduceMotion ? 1 : scale)
            .offset(y: isOn || reduceMotion ? 0 : drop)
            .blur(radius: isOn || reduceMotion || scale == 1 ? 0 : 12)
            .animation(isOn ? MaiTaste.Motion.stage.delay(scale == 1 ? 0.1 : 0) : .easeOut(duration: 0.26), value: isOn)
            // Fade more evenly than the spring moves, or a dark shape pops in.
            .opacity(isOn ? 1 : 0)
            .animation(isOn ? .easeInOut(duration: 0.3).delay(scale == 1 ? 0.1 : 0.03) : .easeOut(duration: scale == 1 ? 0.14 : 0.24), value: isOn)
            .allowsHitTesting(isOn)
            .accessibilityHidden(!isOn)
    }
}

struct RoundAction: View {
    let symbol: String
    let label: String
    var size: CGFloat = 17
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentTransition(.symbolEffect(.replace))
                .contentShape(Circle())
                .accessibilityHidden(true)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}
