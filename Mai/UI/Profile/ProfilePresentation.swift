import SwiftUI

extension View {
    /// Opens Profile at `place`, and closes it at nil. A phone gets a sheet. An open Duo gets the whole
    /// screen, because iOS keeps a sheet narrow there and hides the fold from it.
    func profile(_ place: Binding<ProfilePlace?>, orchestrator: MaiOrchestrator) -> some View {
        modifier(ProfilePresentation(place: place, orchestrator: orchestrator))
    }
}

private struct ProfilePresentation: ViewModifier {
    @Binding var place: ProfilePlace?
    let orchestrator: MaiOrchestrator
    @State private var isWide = false
    /// How it's shown now. Unfolding the phone closes one and opens the other in the same spot.
    @State private var style: Style?

    private enum Style { case sheet, screen }

    func body(content: Content) -> some View {
        content
            // The whole window, so a keyboard never looks like a phone being folded.
            .background {
                Color.clear.ignoresSafeArea()
                    .onGeometryChange(for: Bool.self) { min($0.size.width, $0.size.height) >= 600 } action: { isWide = $0 }
            }
            .onChange(of: place == nil) { style = place == nil ? nil : fitting }
            .onChange(of: isWide) {
                guard style != nil else { return }
                withTransaction(\.disablesAnimations, true) { style = nil }
            }
            .sheet(isPresented: shows(.sheet), onDismiss: settle) { profile(hasHalves: false).presentationDragIndicator(.visible) }
            .fullScreenCover(isPresented: shows(.screen), onDismiss: settle) { profile(hasHalves: true) }
    }

    private var fitting: Style { isWide ? .screen : .sheet }

    private func profile(hasHalves: Bool) -> some View {
        ProfileView(orchestrator: orchestrator, at: place ?? .mai, hasHalves: hasHalves) { if place != nil { place = $0 } }
    }

    private func shows(_ wanted: Style) -> Binding<Bool> {
        // Moving between the two also reports a closing. Only one the listener asked for ends Profile.
        Binding { style == wanted } set: { if !$0, style == wanted { style = nil; place = nil } }
    }

    private func settle() {
        guard place != nil, style == nil else { return }
        withTransaction(\.disablesAnimations, true) { style = fitting }
    }
}
