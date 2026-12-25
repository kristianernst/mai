import SwiftUI

/// What the listener told Mai, what Mai thinks it has learned and why, and a way to put it right.
struct LearnedTasteView: View {
    let orchestrator: MaiOrchestrator
    @State private var notes: [TasteNote]?
    /// Taken away on this page. The row stays until it's left, so a slip of the finger is no harm.
    @State private var gone: [TasteNote.ID: Forgotten] = [:]
    @State private var dreams: [DreamMemory] = []
    @State private var goneDreams: [DreamMemory.ID: Forgotten] = [:]
    @State private var insights: [TasteInsight]?
    @State private var corrections: [TastePattern: TasteCorrection] = [:]
    @State private var blocked: [String] = []
    @State private var allowFailed = false

    private var memory: TasteMemoryStore { orchestrator.memory }
    private var hasNothing: Bool { insights?.isEmpty == true && corrections.isEmpty && dreams.isEmpty }

    var body: some View {
        List {
            Section {
                ForEach(notes ?? [], content: row)
                if notes?.isEmpty == true { Text("Nothing yet").foregroundStyle(.secondary) }
            } header: {
                Text("What you told Juju")
            } footer: {
                Text("Say “remember that I love brass”, and it’s here. Say “forget that”, and it’s gone.")
            }
            Section {
                ForEach(dreams, content: row)
                ForEach((insights ?? []).filter { corrections[$0.id] == nil }, content: row)
                ForEach(corrections.sorted { $0.key.name < $1.key.name }, id: \.key) { pattern, correction in
                    HStack {
                        Text(Self.sentence(pattern, correction)).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Undo") { correct(pattern, nil) }.buttonStyle(.borderless)
                    }
                }
                if hasNothing {
                    Label("Nothing yet. Like a few songs, and skip what isn’t for you.", systemImage: "sparkles").foregroundStyle(.secondary)
                }
            } header: {
                Text("What Juju noticed")
                Toggle("Dream at night", isOn: Binding(get: { orchestrator.dreams.isOn }, set: { on in
                    orchestrator.dreams.turn(on: on)
                    if !on { withAnimation { dreams = [] } }
                }))
            } footer: {
                Text("Juju learns on this iPhone from the last 14 days: which songs you like or skip early, at what time of day, and whether you were moving or wearing headphones. Once a night it looks back at what you picked and asked for. A song that just plays to its end counts for very little.")
            }
            Section {
                ForEach(blocked, id: \.self) { term in
                    HStack {
                        // A style is written down in lower case.
                        Text(StyleBook.style(named: term) == nil ? term : term.sentenceStart)
                        Spacer(minLength: 8)
                        Button("Allow") { allow(term) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Allow \(term)")
                    }
                }
                if blocked.isEmpty { Text("Nothing blocked").foregroundStyle(.secondary) }
            } header: {
                Text("Blocked music")
            } footer: {
                Text("Say “never play” and an artist, a song or a style to keep it out of your mixes. “I hate” works, too. Artists of a blocked style still play when you ask for them.")
            }
        }
        .alert("Couldn’t update blocked music. Try again.", isPresented: $allowFailed) { Button("OK", role: .cancel) {} }
        .task { await load() }
    }

    private func row(_ note: TasteNote) -> some View {
        row(note.line, note.date.formatted(.dateTime.day().month(.wide)), isGone: gone[note.id] != nil) { forget(note) } bringBack: { bringBack(note) }
    }

    private func row(_ dream: DreamMemory) -> some View {
        let (first, last) = (dream.evidence.first, dream.evidence.last), date = Date.FormatStyle.dateTime.day().month(.wide)
        let isOneMonth = Calendar.current.isDate(first, equalTo: last, toGranularity: .month)
        return row(dream.sentence, "\(first.formatted(isOneMonth ? .dateTime.day() : date))\(isOneMonth ? "–" : " – ")\(last.formatted(date))", isGone: goneDreams[dream.id] != nil) {
            Task {
                let forgotten = await orchestrator.forget(dream.topic)
                withAnimation { goneDreams[dream.id] = forgotten }
            }
        } bringBack: {
            guard let forgotten = goneDreams[dream.id] else { return }
            withAnimation { goneDreams[dream.id] = nil }
            Task { await orchestrator.bringBack(forgotten) }
        }
    }

    private func row(_ line: String, _ detail: String, isGone: Bool, forget: @escaping () -> Void, bringBack: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(line).strikethrough(isGone).foregroundStyle(isGone ? .secondary : .primary)
                Text(isGone ? "Forgotten" : detail).font(.footnote).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button(isGone ? "Undo" : "Forget", action: isGone ? bringBack : forget)
                .buttonStyle(.borderless)
                .accessibilityLabel(isGone ? "Bring back: \(line)" : "Forget: \(line)")
        }
        .swipeActions { if !isGone { Button("Forget", role: .destructive, action: forget) } }
    }

    private func row(_ insight: TasteInsight) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(insight.title)
                Text(insight.evidence).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Menu("Change", systemImage: "ellipsis") {
                Button("That’s wrong", systemImage: "hand.thumbsdown") { correct(insight.id, .wrong) }
                Menu("Only…") {
                    ForEach(TasteMoment.Condition.allCases, id: \.self) { condition in
                        Button(condition.phrase.prefix(1).uppercased() + condition.phrase.dropFirst()) { correct(insight.id, .only(condition)) }
                    }
                }
            }
            .labelStyle(.iconOnly).foregroundStyle(.secondary)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Change: \(insight.title)")
        }
    }

    private static func sentence(_ pattern: TastePattern, _ correction: TasteCorrection) -> String {
        let name = pattern.name.prefix(1).uppercased() + pattern.name.dropFirst()
        return switch correction {
        case .wrong: "\(name): not something you look for"
        case .only(let condition): "\(name): only \(condition.phrase)"
        }
    }

    private func forget(_ note: TasteNote) {
        withAnimation { gone[note.id] = memory.forget(note) }
    }

    private func bringBack(_ note: TasteNote) {
        guard let forgotten = gone[note.id] else { return }
        memory.restore(forgotten)
        withAnimation {
            gone[note.id] = nil
            // It's written down anew, on the day they first said it.
            let kept = (notes ?? []).filter { gone[$0.id] != nil }
            notes = (memory.notes + kept).sorted { $0.date > $1.date }
        }
    }

    private func correct(_ pattern: TastePattern, _ correction: TasteCorrection?) {
        memory.correct(pattern, correction)
        Task { await load() }
    }

    private func allow(_ term: String) {
        do {
            try memory.removeBan(term)
            withAnimation { blocked.removeAll { $0 == term } }
        } catch {
            allowFailed = true
        }
    }

    private func load() async {
        if notes == nil { (notes, dreams) = (memory.notes, orchestrator.dreams.memories) }
        blocked = Array(Set(memory.bannedArtists())).sorted()
        let model = await memory.fittedModel()
        withAnimation {
            insights = model.insights
            corrections = memory.corrections
        }
    }
}
