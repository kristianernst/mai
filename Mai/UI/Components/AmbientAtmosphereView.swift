import SwiftUI

/// Serene, slowly breathing MeshGradient canvas behind all Liquid Glass controls so
/// iOS 26/27 `.glassEffect()` physically refracts soft ambient light and chromatic depth.
struct AmbientAtmosphereView: View {
    let vibe: VibePalette
    let state: AgentState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let driftX = Float(sin(t * 0.22) * 0.08)
            let driftY = Float(cos(t * 0.18) * 0.08)

            MeshGradient(
                width: 3,
                height: 3,
                points: [
                    [0.0, 0.0], [0.5 + driftX * 0.4, 0.0], [1.0, 0.0],
                    [0.0, 0.5 + driftY * 0.5], [0.5 + driftX, 0.46 + driftY], [1.0, 0.5 - driftY * 0.5],
                    [0.0, 1.0], [0.5 - driftX * 0.5, 1.0], [1.0, 1.0]
                ],
                colors: meshColors
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 1.4), value: vibe)
            .animation(.easeInOut(duration: 0.6), value: state)
        }
    }

    private var meshColors: [Color] {
        let isDark = colorScheme == .dark
        let listeningBoost = (state == .listening) ? 0.10 : 0.0

        let h1 = vibe.primaryHue
        let h2 = vibe.secondaryHue
        let h3 = (vibe.primaryHue + 0.08).truncatingRemainder(dividingBy: 1.0)

        if isDark {
            let base = Color(hue: h1, saturation: 0.34, brightness: 0.09)
            let midA = Color(hue: h1, saturation: 0.48 + listeningBoost, brightness: 0.17)
            let midB = Color(hue: h2, saturation: 0.42, brightness: 0.15)
            let glow = Color(hue: h3, saturation: 0.52 + listeningBoost, brightness: 0.24)
            let deep = Color(hue: h2, saturation: 0.30, brightness: 0.07)

            return [
                deep, midA, deep,
                midB, glow, midA,
                base, midB, deep
            ]
        } else {
            // Luminous Apple / OpenAI alabaster-and-sky atmosphere
            let pearl = Color(hue: h1, saturation: 0.04, brightness: 0.985)
            let mistA = Color(hue: h1, saturation: 0.14 + listeningBoost, brightness: 0.96)
            let mistB = Color(hue: h2, saturation: 0.12, brightness: 0.97)
            let bloom = Color(hue: h3, saturation: 0.19 + listeningBoost, brightness: 0.94)
            let softBottom = Color(hue: h1, saturation: 0.16, brightness: 0.93)

            return [
                pearl, mistA, pearl,
                mistB, bloom, mistA,
                softBottom, mistB, pearl
            ]
        }
    }
}
