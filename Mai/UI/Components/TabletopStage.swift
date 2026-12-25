import SwiftUI

enum TabletopVisual: String, CaseIterable {
    case orbit = "Orbit", bloom = "Bloom", tide = "Tide"

    var symbol: String {
        switch self {
        case .orbit: "gyroscope"
        case .bloom: "camera.filters"
        case .tide: "water.waves"
        }
    }

    var weights: SIMD2<Float> {
        switch self {
        case .orbit: .zero
        case .bloom: [1, 0]
        case .tide: [0, 1]
        }
    }
}

/// The hit region ends before the hinge. Only light from the scene continues
/// into the lower half, behind the transport and request controls.
struct TabletopStage: View {
    let orchestrator: MaiOrchestrator
    @Binding var visual: TabletopVisual
    let layout: StageLayout
    let safeArea: EdgeInsets
    let covered: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var tilt: CGSize = .zero

    var body: some View {
        let hinge = safeArea.top + layout.primary.height + layout.gap / 2
        let height = hinge + layout.gap / 2 + layout.secondary.height + safeArea.bottom
        let visible = phase == .active && !covered
        let moving = visible && !reduceMotion && orchestrator.state != .paused
        let meter = moving && orchestrator.currentTrack?.provider.service.hasOwnPlayer == false
        Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).updating($tilt) { value, tilt, _ in
                tilt = value.translation
            })
            .onTapGesture { cycle() }
            .sensoryFeedback(.selection, trigger: visual)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("3D stage")
            .accessibilityValue(visual.rawValue)
            .accessibilityHint("Tap to change the scene or drag to tilt it")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { cycle() }
            .overlay(alignment: .topLeading) {
                Menu {
                    Picker("Scene", selection: $visual) {
                        ForEach(TabletopVisual.allCases, id: \.self) { scene in
                            Label(scene.rawValue, systemImage: scene.symbol).tag(scene)
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: visual.symbol)
                        Text(visual.rawValue)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .accessibilityElement(children: .ignore)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 15)
                    .frame(minHeight: 44)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .menuIndicator(.hidden)
                .accessibilityLabel("Choose scene")
                .accessibilityValue(visual.rawValue)
                .padding(.leading, 24)
                .padding(.top, 8)
            }
            .background(alignment: .top) {
                TabletopSurface(orchestrator: orchestrator, visual: visual,
                                horizon: Float(hinge / height),
                                tilt: SIMD2(Float(tilt.width / layout.primary.width),
                                            Float(tilt.height / layout.primary.height)),
                                visible: visible, moving: moving)
                    .frame(width: layout.primary.width, height: height)
                    .offset(y: -safeArea.top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: meter, initial: true) { _, enabled in
                orchestrator.audioDirector.watchSound(.tabletop, isOn: enabled)
            }
            .onDisappear { orchestrator.audioDirector.watchSound(.tabletop, isOn: false) }
    }

    private func cycle() {
        switch visual {
        case .orbit: visual = .bloom
        case .bloom: visual = .tide
        case .tide: visual = .orbit
        }
    }
}
