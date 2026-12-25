import SwiftUI

extension RecallRetention {
    var label: String {
        switch self {
        case .off: "Off"
        case .days14: "14 days"
        case .days90: "90 days"
        case .days365: "A year"
        }
    }
}

/// Everything that was written down, to look through, share or delete.
struct ListeningHistoryView: View {
    let orchestrator: MaiOrchestrator
    @State private var days: [Day]?
    @State private var text: String?
    @State private var confirmsDelete = false

    private struct Day: Identifiable {
        let id: Date
        var plays: [RecallPlay]
    }

    var body: some View {
        List {
            if let text, days?.isEmpty == false {
                HStack(spacing: 10) {
                    ShareLink(item: text, preview: SharePreview("Listening history")) { action("Share", "square.and.arrow.up") }
                    Button(role: .destructive) { confirmsDelete = true } label: { action("Delete all", "trash") }
                        .foregroundStyle(.red)
                        .modifier(DeleteHistoryDialog(isPresented: $confirmsDelete) { Task { try? await orchestrator.deleteHistory(); await load() } })
                }
                .buttonStyle(PressStyle(depth: 0.97))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            ForEach(days ?? []) { day in
                Section {
                    ForEach(day.plays) { row($0) }
                        .onDelete { places in delete(places.map { day.plays[$0] }) }
                } header: {
                    HStack {
                        Text(day.id, format: .dateTime.weekday(.wide).day().month(.wide))
                        Spacer()
                        Button("Delete day", role: .destructive) {
                            Task { await orchestrator.diary.delete(day: day.id); await load() }
                        }
                        .font(.footnote).buttonStyle(.borderless).frame(minHeight: 44)
                    }
                }
            }
        }
        .overlay {
            if days == nil { ProgressView() }
            else if orchestrator.diary.retention == .off {
                ContentUnavailableView {
                    Label("Your history is off", systemImage: "clock.badge.xmark")
                } description: {
                    Text("Juju can’t find songs for you again until it’s on.")
                } actions: {
                    Button("Keep it for 14 days") { orchestrator.keepHistory(for: .days14) }.buttonStyle(.bordered)
                }
            } else if days?.isEmpty == true {
                ContentUnavailableView("Nothing here yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Play something, then ask “what was that song from yesterday?”"))
            }
        }
        .task { await load() }
    }

    private func action(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(.body, design: .rounded, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(.primary.opacity(0.055), in: Capsule())
            .contentShape(Capsule())
    }

    private func row(_ play: RecallPlay) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(play.track.playerTitle)
                Text(play.track.artist).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(play.startedAt, format: .dateTime.hour().minute())
                if let heard = play.heard {
                    Text(play.end == .skipped ? "Skipped" : Duration.seconds(heard).formatted(.units(allowed: [.minutes, .seconds], width: .narrow)))
                }
            }
            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func delete(_ plays: [RecallPlay]) {
        Task {
            for play in plays { await orchestrator.diary.delete(play) }
            await load()
        }
    }

    private func load() async {
        let plays = await orchestrator.diary.plays(from: orchestrator.sources), calendar = Calendar.current
        days = Dictionary(grouping: plays) { calendar.startOfDay(for: $0.startedAt) }
            .map { Day(id: $0.key, plays: $0.value) }.sorted { $0.id > $1.id }
        text = plays.isEmpty ? nil : await orchestrator.diary.export(from: orchestrator.sources)
    }
}
