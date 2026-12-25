import SwiftUI

struct AmbientAtmosphereView: View {
    let vibe: VibePalette
    let state: AgentState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dark = scheme == .dark
        let paper = dark ? Color(red: 0.045, green: 0.057, blue: 0.085)
                         : Color(red: 0.985, green: 0.981, blue: 0.96)
        let haze = Color(hue: vibe.primaryHue, saturation: dark ? 0.54 : 0.19, brightness: dark ? 0.23 : 0.99)
        let light = Color(hue: vibe.secondaryHue, saturation: dark ? 0.58 : 0.12, brightness: dark ? 0.18 : 0.98)

        MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.48, 0], [1, 0],
            [0, 0.46], [0.45, 0.36], [1, 0.3],
            [0, 1], [0.5, 1], [1, 1]
        ], colors: [
            paper, paper, light,
            haze, state == .listening || state == .speaking ? light : haze, paper,
            paper, paper, paper
        ])
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: vibe)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: state)
        .accessibilityHidden(true)
    }
}
