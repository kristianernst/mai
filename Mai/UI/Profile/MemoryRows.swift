import SwiftUI

/// What else Mai remembers, and how to stop it for a while.
struct MemoryRows: View {
    let orchestrator: MaiOrchestrator
    let isCovered: Bool
    let open: (ProfilePage) -> Void
    @State private var played = ""
    @State private var learned = ""

    var body: some View {
        let diary = orchestrator.diary
        VStack(spacing: 10) {
            ProfileCard {
                ProfileRow(title: "What you played", value: diary.retention == .off ? "Off" : played) { open(.played) }
                ProfileRow(title: "What Juju remembers", value: learned) { open(.learned) }
                Toggle(isOn: Binding(get: { diary.isPrivate }, set: { orchestrator.setPrivate($0) })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Private session").fontWeight(.medium).fontDesign(.rounded)
                        Text("Nothing you play or say is kept or learned until you turn it off or close the app.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            PrivacyLine(text: orchestrator.settings.hasCloudAPIKey && orchestrator.settings.musicProvider.service.terms.sharingTaste ? "With your key, OpenAI sees this too."
                        : orchestrator.hasConnectedModel ? "With each request, OpenAI gets what you told Juju and what you just played."
                        : "Kept on this iPhone. Only likes are synced.", open: open)
        }
        .padding(.top, 14)
        .task(id: isCovered) {
            guard !isCovered else { return }
            let today = await orchestrator.diary.plays(from: orchestrator.sources).count { Calendar.current.isDateInToday($0.startedAt) }
            let known = await orchestrator.memory.fittedModel().insights.count + orchestrator.memory.notes.count + orchestrator.dreams.memories.count
            withAnimation(.easeOut(duration: 0.2)) {
                played = today == 0 ? "" : "\(today) today"
                learned = known == 0 ? "" : "\(known)"
            }
        }
    }
}
