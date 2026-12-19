import SwiftData
import SwiftUI

@main
struct MaiApp: App {
    @State private var orchestrator = MaiOrchestrator()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainStageView(orchestrator: orchestrator)
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    orchestrator.send(.scenePhaseChanged(newPhase))
                }
                .onOpenURL { url in
                    handleConfigureDeepLink(url)
                }
        }
        .modelContainer(orchestrator.memory.container)
    }

    private func handleConfigureDeepLink(_ url: URL) {
        guard url.scheme == "mai", url.host == "configure",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return
        }
        if let bridgeURL = items.first(where: { $0.name == "url" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = URL(string: bridgeURL),
           parsed.scheme == "https" || parsed.scheme == "http" {
            orchestrator.settings.ytmBridgeURL = bridgeURL
            orchestrator.send(.switchProvider(.youtubeMusic))
        }
        if let token = items.first(where: { $0.name == "token" })?.value {
            orchestrator.settings.ytmBridgeToken = token
        }
    }
}
