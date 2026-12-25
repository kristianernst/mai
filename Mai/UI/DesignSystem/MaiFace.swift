import SwiftUI

/// Mai at the size of a button, in the listener's own colours.
struct MaiFace: View {
    var look = CompanionLook()
    var album = Color.accentColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.self) private var environment

    var body: some View {
        let ink = MaiTaste.ink(scheme)
        let accent = accent
        Canvas { canvas, size in
            let unit = min(size.width, size.height) / 100
            canvas.translateBy(x: (size.width - 100 * unit) / 2, y: (size.height - 100 * unit) / 2)
            canvas.scaleBy(x: unit, y: unit)
            func oval(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Path {
                Path(ellipseIn: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height))
            }
            switch look.character {
            case .stereo:
                for x in [7.0, 94] { canvas.fill(oval(x, 55, 14, 29), with: .color(accent)) }
                let eyes = [oval(35, 53, 9.5, 19), oval(62, 53, 9.5, 19)]
                canvas.fill(eyes.reduce(Self.stereo) { $0.subtracting($1) }, with: .color(ink))
            case .chirp:
                for x in [35.0, 65] { canvas.fill(oval(x, 91, 25, 14), with: .color(accent)) }
                let eyes = [oval(35, 46, 9.5, 20), oval(65, 46, 9.5, 20)]
                canvas.fill(eyes.reduce(Self.chirp) { $0.subtracting($1) }, with: .color(ink))
                canvas.fill(oval(50, 56, 24, 11), with: .color(accent))
            }
        }
        .accessibilityHidden(true)
    }

    private var accent: Color {
        let tint = album.resolve(in: environment)
        let rgb = look.pads.rgb(SIMD3(tint.red, tint.green, tint.blue))
        return Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }

    private static let stereo = Path { path in
        path.move(to: CGPoint(x: 12, y: 50))
        path.addCurve(to: CGPoint(x: 35, y: 13), control1: CGPoint(x: 12, y: 26), control2: CGPoint(x: 20, y: 13))
        path.addCurve(to: CGPoint(x: 57, y: 26), control1: CGPoint(x: 47, y: 13), control2: CGPoint(x: 49, y: 26))
        path.addCurve(to: CGPoint(x: 73, y: 19), control1: CGPoint(x: 64, y: 26), control2: CGPoint(x: 64, y: 19))
        path.addCurve(to: CGPoint(x: 89, y: 50), control1: CGPoint(x: 85, y: 19), control2: CGPoint(x: 89, y: 32))
        path.addCurve(to: CGPoint(x: 91, y: 70), control1: CGPoint(x: 89, y: 58), control2: CGPoint(x: 91, y: 63))
        path.addCurve(to: CGPoint(x: 76, y: 86), control1: CGPoint(x: 91, y: 80), control2: CGPoint(x: 85, y: 86))
        path.addCurve(to: CGPoint(x: 63, y: 82), control1: CGPoint(x: 69, y: 86), control2: CGPoint(x: 67, y: 82))
        path.addCurve(to: CGPoint(x: 50, y: 86), control1: CGPoint(x: 59, y: 82), control2: CGPoint(x: 57, y: 86))
        path.addCurve(to: CGPoint(x: 37, y: 82), control1: CGPoint(x: 43, y: 86), control2: CGPoint(x: 41, y: 82))
        path.addCurve(to: CGPoint(x: 24, y: 86), control1: CGPoint(x: 33, y: 82), control2: CGPoint(x: 31, y: 86))
        path.addCurve(to: CGPoint(x: 9, y: 70), control1: CGPoint(x: 15, y: 86), control2: CGPoint(x: 9, y: 80))
        path.addCurve(to: CGPoint(x: 12, y: 50), control1: CGPoint(x: 9, y: 63), control2: CGPoint(x: 12, y: 58))
        path.closeSubpath()
    }

    private static let chirp: Path = {
        let crest = Path { path in
            path.move(to: CGPoint(x: 36, y: 18))
            path.addCurve(to: CGPoint(x: 62, y: 2), control1: CGPoint(x: 46, y: 12), control2: CGPoint(x: 50, y: 2))
            path.addCurve(to: CGPoint(x: 64, y: 18), control1: CGPoint(x: 70, y: 3), control2: CGPoint(x: 63, y: 8))
            path.closeSubpath()
        }
        return Path(ellipseIn: CGRect(x: 10, y: 10, width: 80, height: 80)).union(crest)
    }()
}

/// Opens Profile. After a heart, Mai's face turns into one for a moment, because that's where the song went.
struct ProfileButton: View {
    let tint: Color
    let catchesHeart: Bool
    let action: () -> Void
    @AppStorage("mai.companion") private var savedLook = Data()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                MaiFace(look: (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook(), album: tint)
                    .frame(width: 33, height: 33)
                    .modifier(Swap(isOn: !catchesHeart, isStill: reduceMotion))
                Image(systemName: "heart.fill")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.pink)
                    .accessibilityHidden(true)
                    .modifier(Swap(isOn: catchesHeart, isStill: reduceMotion))
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Profile")
    }

    private struct Swap: ViewModifier {
        let isOn: Bool
        let isStill: Bool

        func body(content: Content) -> some View {
            content
                .scaleEffect(isOn || isStill ? 1 : 0.4)
                .animation(isOn ? .spring(duration: 0.45, bounce: 0.45).delay(0.12) : .easeOut(duration: 0.18), value: isOn)
                .opacity(isOn ? 1 : 0)
                .animation(isOn ? .easeOut(duration: 0.12).delay(0.12) : .easeOut(duration: 0.16), value: isOn)
        }
    }
}
