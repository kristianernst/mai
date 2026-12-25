import SwiftUI

/// What Mai is, what it keeps, what leaves the phone and how to delete it, in plain words.
struct PrivacyView: View {
    let orchestrator: MaiOrchestrator
    let onDelete: () -> Void
    @State private var confirmsOff = false
    @State private var confirmsHistory = false
    @State private var confirmsReset = false
    @State private var deletion = Deletion.none

    private enum Deletion: Equatable { case none, clearing, failed, done(String) }
    private var isTemporary: Bool { orchestrator.memory.usingTemporaryStorage }

    var body: some View {
        @Bindable var settings = orchestrator.settings
        let diary = orchestrator.diary, source = settings.musicProvider.service
        let hidden = MusicProviderKind.choices.filter { !$0.service.terms.models }.map(\.displayName).formatted(.list(type: .or))
        Form {
            Section {
                Text("Juju is an AI DJ with a computer-generated voice. It listens, picks music and speaks on this iPhone, unless you use your ChatGPT plan or add an OpenAI key. Microphone audio stays on this iPhone unless you share a dance video.")
            }
            Section {
                Button("Delete what you played", role: .destructive) { confirmsHistory = true }
                    .modifier(DeleteHistoryDialog(isPresented: $confirmsHistory) { delete("History deleted") { try await orchestrator.deleteHistory() } })
                Button(isTemporary ? "Clear this session" : "Clear everything", role: .destructive) { confirmsReset = true }
                    .confirmationDialog(isTemporary ? "Clear this session?" : "Clear everything Juju remembers?", isPresented: $confirmsReset, titleVisibility: .visible) {
                        Button(isTemporary ? "Clear session" : "Clear everything", role: .destructive) {
                            delete(isTemporary ? "Session cleared" : "Everything is cleared") { try await orchestrator.resetTasteMemory() }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(isTemporary
                             ? "The music stops, and the queue and suggestions go. Your saved history can’t be reached right now and stays on this iPhone."
                             : "The music stops. Liked songs, history, what you told Juju and what it learned, blocked music and suggestions are deleted from this iPhone. Likes in your music account stay.")
                    }
            } footer: {
                switch deletion {
                case .clearing: Label { Text("Clearing…") } icon: { ProgressView().controlSize(.small) }
                case .done(let what): Label(what, systemImage: "checkmark.circle.fill").foregroundStyle(.secondary, .green)
                case .none, .failed: if isTemporary { Text("Saved history can’t be reached right now. Juju only learns for this session.") }
                }
            }
            .disabled(deletion == .clearing)
            Section {
                kept("What you say", "Up to 45 minutes, so you can follow up. Gone when the app closes.")
                HStack(spacing: 4) {
                    kept("What you play", "So you can find a song again. A shorter time deletes what’s older right away.")
                    Spacer(minLength: 0)
                    Picker("Keep what you play for", selection: Binding(get: { diary.retention }, set: { choice in
                        if choice == .off { confirmsOff = true } else { orchestrator.keepHistory(for: choice) }
                    })) {
                        ForEach(RecallRetention.allCases.reversed(), id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .padding(.trailing, -10)
                }
                .confirmationDialog("Turn off your history?", isPresented: $confirmsOff, titleVisibility: .visible) {
                    Button("Turn off and delete", role: .destructive) { orchestrator.keepHistory(for: .off) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Everything you played is deleted, and Juju stops learning from it. It can’t find songs for you again until you turn it back on.")
                }
                kept("What Juju learns from", "Which songs played, and which you liked or skipped, over the last 14 days. Your mix also looks at the rest of your history. With your history off or in a private session, only your likes.")
                kept("What you tell it to remember", "“I love techno” or “never play polka”, until you say “forget that” or delete it under What Juju remembers.")
                kept("What you ask for", "Which kind of music, like lo-fi, and never your words. As long as your history.")
                kept("What Juju dreams", "Once a night it looks back at what you picked and asked for, and keeps up to six habits for at most two weeks. You can forget each one or turn dreaming off under What Juju remembers.")
                kept("Liked songs", "Until you take the heart back.")
                kept("If you tell Juju you’re struggling", "Nothing. It answers here on the phone, shows you who to call and forgets it right away.")
                kept("When you dance", "Nothing. The camera sees how you move, and every picture is forgotten right away. A clip is only made when you ask, and it’s gone when you close it, unless you save it.")
            } header: {
                Text("Kept on this iPhone")
            } footer: {
                Text(MusicProviderKind.choices.filter { !$0.allowsLearning }.map { "\($0.displayName) songs aren’t in your history and teach Juju nothing. It only notes for 14 days which ones played, so it doesn’t repeat them." }.joined(separator: " "))
            }
            Section {
                kept("To play music", "Searches, songs and likes go to your music source." + (source.terms.lyrics ? " Titles and artists go to LRCLIB to find lyrics." : ""))
                if !source.reads.isEmpty { kept("Your \(source.name)", source.reads) }
                kept("With ChatGPT or an OpenAI key", ChatGPTCard.requestPrivacy + " Signing out of ChatGPT deletes your name, email and sign-in from this iPhone.")
                kept("What goes with each request", "Juju includes up to four earlier requests, whether music is playing or paused and how many songs are queued. It leaves out titles from the player and queue. OpenAI can also see its earlier replies and public music search results.\(hidden.isEmpty ? "" : " With \(hidden), Juju leaves out those replies and results.")")
                Link("OpenAI’s privacy policy", destination: URL(string: "https://openai.com/policies/privacy-policy/")!)
                SecureField("OpenAI API key (optional)", text: $settings.cloudAPIKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Leaves this iPhone")
            } footer: {
                Text(source.terms.sharingTaste
                     ? "With a key, OpenAI can also pick music on its own and speak for Juju. It can get the current song, saved preferences, recent plays, likes, early skips and the words Juju says. Your block list stays on this iPhone."
                     : "With a key, OpenAI gets the same information as with ChatGPT. Your listening history and likes stay on this iPhone.")
            }
        }
        .alert("Couldn’t clear everything", isPresented: Binding(get: { deletion == .failed }, set: { if !$0 { deletion = .none } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Some of it may still be on this iPhone. Please try again.")
        }
    }

    private func kept(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func delete(_ done: String, _ work: @escaping () async throws -> Void) {
        deletion = .clearing
        Task {
            do {
                try await work()
                deletion = .done(done)
                onDelete()
                AccessibilityNotification.Announcement(done).post()
            } catch {
                deletion = .failed
            }
        }
    }
}

/// Asked in the same words from the history itself and from Privacy.
struct DeleteHistoryDialog: ViewModifier {
    @Binding var isPresented: Bool
    let delete: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Delete everything you played?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Delete all", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What Juju learned from it goes too. Liked songs and blocked music stay.")
        }
    }
}
