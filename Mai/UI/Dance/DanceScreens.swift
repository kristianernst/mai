import SwiftUI

/// Explains the camera, the first time.
struct DanceIntro: View {
    let orchestrator: MaiOrchestrator
    let layout: StageLayout
    let start: () -> Void
    let close: () -> Void

    @AppStorage("mai.companion") private var savedLook = Data()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = CompanionMotion()
    @State private var began = Date.now

    var body: some View {
        let isWide = layout.split && !layout.stacked
        let stack = isWide ? AnyLayout(HStackLayout(spacing: layout.gap)) : AnyLayout(VStackLayout(spacing: layout.gap))
        stack {
            mai.frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(width: isWide ? layout.primary.width : nil, height: layout.stacked ? layout.primary.height : nil)
            words.padding(.horizontal, 28)
                .padding(.bottom, 20)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, maxHeight: isWide || layout.stacked ? .infinity : nil)
        }
        .foregroundStyle(MaiTaste.ink(scheme))
        .overlay(alignment: .topLeading) {
            RoundAction(symbol: "xmark", label: "Close", action: close)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(.leading, 18)
                .padding(.top, 8)
        }
        .background { AmbientAtmosphereView(vibe: orchestrator.vibe, state: .playing).ignoresSafeArea() }
    }

    private var mai: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height, 420)
            TimelineView(.animation) { tick in
                figure(side, tick.date).frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .accessibilityHidden(true)
    }

    private func figure(_ side: CGFloat, _ date: Date) -> some View {
        let look = (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook()
        let pose = CompanionMotion.Pose(state: .playing, energy: 0.6, tint: orchestrator.vibe.primaryColor)
        motion.advance(to: date, pose: pose, sound: 0)
        var partner = DancePartner()
        partner.beats = date.timeIntervalSince(began) * 1.9
        partner.energy = 0.62
        partner.isGentle = reduceMotion
        return CompanionBody(look: look, motion: motion, side: side, tint: motion.tint, isDark: scheme == .dark, pose: pose)
            .companionMusic(style: orchestrator.style, selected: false)
            .dancing(with: partner)
    }

    private var words: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("Dance with me")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Stand your phone up, step back and move. I’ll follow your lead.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 12) {
                line("figure.dance", "Try robot arms, a bow or an arm circling overhead. I’ll join in.")
                line("camera", "The front camera shows me how you move, not who you are.")
                line("lock", "Nothing is sent, and I forget each picture right away, unless you make a video.")
            }
            .font(.subheadline)
            Button(action: start) {
                Text("Let’s dance")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(MaiTaste.ink(scheme), in: Capsule())
            }
            .buttonStyle(PressStyle(depth: 0.97))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).frame(width: 24).accessibilityHidden(true)
            Text(text)
        }
    }
}

struct DanceBlocked: View {
    let access: CameraAccess
    let close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "figure.dance")
                .font(.system(.title2, design: .rounded, weight: .bold))
        } description: {
            Text(reason)
        } actions: {
            if access == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.glassProminent)
            }
            Button("Not now", action: close).buttonStyle(.glass)
        }
        .background(Color(uiColor: .systemBackground))
    }

    private var title: String { access == .missing ? "No camera here" : "I can’t see you" }

    private var reason: String {
        switch access {
        case .restricted: "The camera is off limits on this iPhone, so I can’t see you dance."
        case .missing: "I need a front camera that’s free to see you dance."
        default: "Turn on the camera for Juju in Settings and we can dance."
        }
    }
}
