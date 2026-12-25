import SwiftUI

struct SteeringBar: View {
    let orchestrator: MaiOrchestrator
    @Binding var draft: String
    let suggestionLimit: Int
    let onType: () -> Void
    @State private var matches: [Track] = []
    @State private var matchedQuery = ""
    @State private var width: CGFloat = 0
    @FocusState private var focused: Bool
    @Namespace private var glass
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var listening: Bool { orchestrator.state == .listening }
    private var typing: Bool { listening && orchestrator.isListeningKeyboardMode }
    private var talking: Bool { listening && !typing }
    private var isPrivate: Bool { orchestrator.diary.isPrivate }

    /// A request that didn't get through waits in the field.
    private var unsent: String {
        if case .suggestion(let song, _) = orchestrator.bridgeRecovery {
            return "\(song.playerTitle) · \(song.artist)"
        }
        return orchestrator.bridgeRecovery?.draft ?? ""
    }

    private var queryID: String {
        guard typing, suggestionLimit > 0 else { return "" }
        return "\(orchestrator.catalogGeneration):\(draft)"
    }

    var body: some View {
        VStack(spacing: 8) {
            if let card = orchestrator.careCard {
                CareCardView(card: card) { orchestrator.send(.dismissCare) }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
            } else if typing, matchedQuery == queryID, !matches.isEmpty {
                VStack(spacing: 2) {
                    ForEach(matches.prefix(suggestionLimit)) { track in
                        suggestion(track)
                    }
                }
                .padding(6)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                // Gone before Mai comes down to where it was.
                .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.1))))
            } else if let found = orchestrator.found {
                // It stays while they answer, so “the second one” has something to point at.
                FoundSongs(orchestrator: orchestrator, answer: found, limit: typing ? min(2, suggestionLimit + 1) : suggestionLimit + 1)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
            }
            composer
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : MaiTaste.Motion.morph, value: orchestrator.found)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : MaiTaste.Motion.morph, value: orchestrator.careCard)
        .task(id: queryID) {
            let key = queryID
            guard !key.isEmpty else { matches = []; return }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            let results = await orchestrator.suggestions(for: draft)
            guard !Task.isCancelled, key == queryID else { return }
            matches = results
            matchedQuery = key
        }
    }

    private func suggestion(_ track: Track) -> some View {
        Button {
            let query = draft
            putAway()
            orchestrator.send(.playSuggestion(track, query: query))
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let url = track.artworkURL, let image = ArtworkCache.shared.cachedImage(for: url) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(orchestrator.vibe.primaryColor.opacity(0.18))
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.playerTitle).font(.subheadline.weight(.semibold))
                    Text(track.artist).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.footnote.weight(.bold)).padding(.trailing, 8)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(track.playerTitle) by \(track.artist)")
    }

    /// One field, always there. Typing starts where the finger lands, and the
    /// microphone opens the same piece of glass into a waveform.
    private var composer: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(alignment: .bottom, spacing: 10) {
                field
                if listening || orchestrator.conversation != nil && (orchestrator.state == .thinking || orchestrator.state == .speaking) {
                    close
                }
            }
        }
        .font(.system(.body, design: .rounded, weight: .medium))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: listening)
        .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: typing)
        .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: draft.isEmpty)
        .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: isPrivate)
        .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: orchestrator.conversation == nil)
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        // Through the glass, this much ink stands out 3:1 from a pale room. Dashed in a private session.
        let edge = StrokeStyle(lineWidth: isPrivate ? 1.5 : 1, lineCap: .round, dash: isPrivate ? [5, 6] : [])
        return HStack(alignment: .bottom, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                if isPrivate {
                    // As text, it keeps to the height of the first line.
                    Text(Image(systemName: "eye.slash.fill"))
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                input
            }
            .padding(.leading, 20)
            .padding(.vertical, 16)
            // The wave is gone before words take its place.
            .opacity(talking ? 0 : 1)
            .animation(talking ? .easeOut(duration: 0.1) : .easeOut(duration: 0.2).delay(0.1), value: talking)
            .accessibilityHidden(talking)
            .overlay {
                if talking {
                    wave.transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
                                                removal: .opacity.animation(.easeOut(duration: 0.1))))
                }
            }

            if talking {
                send(label: "Send speech") { orchestrator.send(.finishVoiceSteer) }
            } else if typing, !draft.isEmpty {
                send(label: "Send request", action: submit)
            } else {
                microphone
            }
        }
        .frame(minHeight: 56)
        // Mai makes room, not the words.
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(shape)
        .onTapGesture { if !talking { focused = true } }
        .overlay { shape.strokeBorder(MaiTaste.ink(scheme).opacity(0.62), style: edge).allowsHitTesting(false) }
        .glassEffect(.regular.tint(surface), in: shape)
        .glassEffectID("field", in: glass)
        .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.18), radius: 12, y: 6)
    }

    /// Paper that stands out from the room, or the colour of the song while Mai listens.
    private var surface: Color {
        if talking { return orchestrator.vibe.primaryColor.opacity(0.28) }
        return .white.opacity(scheme == .dark ? 0.1 : 0.85)
    }

    private var input: some View {
        TextField("Ask anything", text: text,
                  prompt: Text(unsent.isEmpty ? (isPrivate ? "Ask privately" : "Ask anything") : unsent)
                      .foregroundStyle(MaiTaste.ink(scheme).opacity(unsent.isEmpty ? 0.75 : 1)),
                  axis: .vertical)
            .lineLimit(1...(suggestionLimit == 0 ? 2 : 5))
            // The field keeps its old height through a fold unless its style changes too.
            .lineSpacing(width / 100_000)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .submitLabel(.send)
            .focused($focused)
            .accessibilityLabel(isPrivate ? "Ask anything. Private session" : "Ask anything")
            .onChange(of: focused) { if focused, !typing { onType() } }
            .onChange(of: typing, initial: true) { if typing { focused = true } else { putAway(keepingDraft: true) } }
    }

    /// A field with several lines puts Return in the text. Here it sends.
    private var text: Binding<String> {
        Binding { draft } set: { new in
            let edit = ComposerEdit(from: draft, to: new)
            draft = edit.text
            guard edit.sends else { return }
            putAway(keepingDraft: true)
            // The text view is still in the middle of this change. Cleared now, it would keep its
            // words. It also reports Return twice, and an empty second request cancels the first.
            Task { if draft == edit.text { submit() } }
        }
    }

    /// Tapping the waveform turns what was heard into something to edit.
    private var wave: some View {
        Button {
            draft = orchestrator.conversation?.request ?? ""
            onType()
        } label: {
            LiveWave(voice: orchestrator.voice, isLive: orchestrator.isMicrophoneLive)
                // Centered in the space the send button leaves.
                .padding(.leading, 20)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Type instead")
    }

    private var microphone: some View {
        RoundAction(symbol: "mic.fill", label: "Speak to Juju", size: 19) {
            putAway(keepingDraft: true)
            orchestrator.send(.beginVoiceSteer(held: false))
        }
        .background(orchestrator.vibe.primaryColor.opacity(scheme == .dark ? 0.25 : 0.17), in: Circle())
        .padding(6)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private func send(label: String, action: @escaping () -> Void) -> some View {
        RoundAction(symbol: "arrow.up", label: label, action: action)
            .foregroundStyle(Color(uiColor: .systemBackground))
            .background(MaiTaste.ink(scheme), in: Circle())
            .padding(6)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private var close: some View {
        RoundAction(symbol: "xmark", label: listening ? (typing ? "Close" : "Cancel") : "Stop") {
            putAway()
            orchestrator.send(listening ? .cancelVoiceSteer : .endConversation)
        }
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("close", in: glass)
        .padding(.vertical, 6)
    }

    private func submit() {
        // The system Send key dismisses the keyboard even when our arrow is
        // hidden. Let the orchestrator end listening for an empty request.
        let text = draft
        putAway()
        orchestrator.send(.submitSteering(text))
    }

    /// The stage comes down together with the keyboard. Emptying the field on its
    /// own would put everything in place at once, behind the keys.
    private func putAway(keepingDraft: Bool = false) {
        withAnimation(reduceMotion ? nil : MaiTaste.Motion.stage) {
            if !keepingDraft { draft = "" }
            focused = false
        }
    }
}

/// What a change to the composer's text means. Return adds one line break and
/// sends. Pasted lines become a single request.
struct ComposerEdit: Equatable {
    var text: String
    var sends: Bool
}

extension ComposerEdit {
    init(from old: String, to new: String) {
        let breaks = new.count { $0.isNewline }
        sends = breaks == 1 && new.count == old.count + 1
        text = sends ? old : breaks == 0 ? new : new.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}

/// Follows the listener's own voice, so it's clear Mai can hear them.
private struct LiveWave: View {
    let voice: VoiceActivity
    let isLive: Bool
    @State private var trace = Trace()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Recent loudness, newest at the center and moving outward.
    @MainActor
    private final class Trace {
        private(set) var levels = [Double](repeating: 0, count: 9)
        private var last = Date.distantPast

        func add(_ level: Float, at date: Date) -> [Double] {
            if date.timeIntervalSince(last) > 0.05 {
                last = date
                levels = [Double(level)] + levels.dropLast()
            } else {
                levels[0] = max(levels[0], Double(level))
            }
            return levels
        }
    }

    var body: some View {
        GeometryReader { geo in
            // A narrow cover gets fewer bars instead of pushing Cancel off screen.
            let reach = min(8, max(1, Int((geo.size.width / 7.5 - 1) / 2)))
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !isLive)) { tick in
                let levels = trace.add(isLive ? voice.level : 0, at: tick.date)
                HStack(spacing: 4) {
                    ForEach(-reach...reach, id: \.self) { place in
                        let level = levels[abs(place)]
                        let fade = 1 - Double(abs(place)) / 11
                        Capsule()
                            .frame(width: 3.5, height: 4 + 24 * CGFloat(level) * CGFloat(fade))
                            .opacity(isLive ? 0.35 + 0.65 * fade : 0.25)
                            .animation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0), value: level)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .frame(height: 32)
        .accessibilityHidden(true)
    }
}
