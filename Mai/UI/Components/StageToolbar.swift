import SwiftUI

extension EnvironmentValues {
    var hasStageSidebar: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
        #endif
        return false
    }
}

/// Share actions between Duo’s native vertical toolbar and the lower-right
/// controls in portrait, where the system moves the status area to the top.
@MainActor
struct StageToolbar {
    let orchestrator: MaiOrchestrator
    let layout: StageLayout
    @Binding var panel: PlayerPanel?
    let profile: ProfileButton
    let dance: () -> Void
    /// From the lowest button in the system's vertical bar to the edge of the screen.
    static let margin: CGFloat = 24

    #if compiler(>=6.4)
    /// Profile stays at the top. What's used while music plays sits at the bottom, next to
    /// “Ask anything”, where the thumb already is.
    @available(iOS 27.1, *)
    @ToolbarContentBuilder
    var native: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { profile }
            .axisBehavior(.verticalPreferred)
        if orchestrator.currentTrack != nil {
            if layout.hasVisualizer {
                ToolbarItem(placement: .bottomBar) { visualizerButton }
                    .axisBehavior(.verticalPreferred)
            }
            ToolbarItem(placement: .bottomBar) { panelButton(.queue) }
                .axisBehavior(.verticalPreferred)
            ToolbarItem(placement: .bottomBar) { panelButton(.lyrics) }
                .axisBehavior(.verticalPreferred)
            ToolbarItem(placement: .bottomBar) { danceButton }
                .axisBehavior(.verticalPreferred)
        }
    }
    #endif

    var lowerSidebar: some View {
        VStack(spacing: 12) {
            profile
                .padding(2)
                .glassEffect(.regular.interactive(), in: .circle)
            if orchestrator.currentTrack != nil {
                VStack(spacing: 4) {
                    if layout.hasVisualizer { visualizerButton }
                    panelButton(.queue)
                    panelButton(.lyrics)
                    danceButton
                }
                .labelStyle(SidebarIcon())
                .buttonStyle(.plain)
                .padding(2)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
    }

    private var visualizerButton: some View {
        Button("Visualizer", systemImage: "waveform.path") { panel = nil }
            .tint(panel == nil ? .accentColor : .primary)
            .foregroundStyle(panel == nil ? Color.accentColor : .primary)
            .accessibilityAddTraits(panel == nil ? .isSelected : [])
    }

    private var danceButton: some View {
        Button("Dance with me", systemImage: "figure.dance", action: dance).tint(.primary)
    }

    private func panelButton(_ item: PlayerPanel) -> some View {
        let active = layout.activePanel(panel) == item
        return Button(item.title, systemImage: item == .queue ? "list.bullet" : "quote.bubble") {
            panel = layout.selecting(item, from: panel)
        }
        .tint(active ? .accentColor : .primary)
        .foregroundStyle(active ? Color.accentColor : .primary)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private struct SidebarIcon: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            Label(configuration).labelStyle(.iconOnly)
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }
}
