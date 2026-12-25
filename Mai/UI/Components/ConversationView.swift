import SwiftUI

/// The words between the listener and Mai. Each one appears as it is heard, and
/// Mai's reply lights up as she says it.
struct ConversationView: View {
    let orchestrator: MaiOrchestrator
    /// The open screen gives the words a pane of their own.
    let isRoomy: Bool
    var isAside = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    /// What to show while leaving, once the conversation itself has ended.
    @State private var last: MaiOrchestrator.Conversation?
    @State private var lastPrompt = ""

    private var dimmed: Double { contrast == .increased ? 0.7 : 0.38 }

    var body: some View {
        let talk = orchestrator.conversation ?? last ?? .init()
        let prompt = orchestrator.conversation == nil ? lastPrompt : prompt
        let alignment: HorizontalAlignment = isRoomy ? .leading : .center
        let isLong = (talk.reply?.count ?? 0) > 110
        ZStack(alignment: isRoomy ? .leading : .center) {
            if let reply = talk.reply {
                WordFlow(alignment: alignment) {
                    let words = VoiceActivity.words(reply)
                    ForEach(words.indices, id: \.self) { index in
                        let said = index < orchestrator.voice.spokenWords
                        Text(words[index])
                            .opacity(said ? 1 : dimmed)
                            .animation(.easeOut(duration: 0.22), value: said)
                    }
                }
                .id(reply)
                .transition(exchange)
            } else if talk.request.isEmpty {
                Text(prompt)
                    .foregroundStyle(.primary.opacity(orchestrator.isMicrophoneLive || orchestrator.isListeningKeyboardMode ? 1 : dimmed))
                    .contentTransition(.opacity)
                    .transition(exchange)
            } else {
                VStack(alignment: alignment, spacing: 10) {
                    request(talk.request, alignment: alignment)
                    // What it's up to, so a longer search isn't silence.
                    if orchestrator.state == .thinking, let doing = talk.doing {
                        Text(doing)
                            .font(.system(isAside ? .caption : .subheadline, design: .rounded, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .id(doing)
                            .transition(exchange)
                    }
                }
                .transition(exchange)
            }
        }
        .font(.system(isAside ? .subheadline : isRoomy ? (isLong ? .title2 : .largeTitle) : isLong ? .title3 : .title2, design: .rounded, weight: isAside ? .semibold : .bold))
        .multilineTextAlignment(isRoomy ? .leading : .center)
        .frame(maxWidth: .infinity, alignment: isRoomy ? .leading : .center)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : MaiTaste.Motion.words, value: talk)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: orchestrator.conversation, initial: true) { _, talk in
            if let talk { last = talk }
        }
        .onChange(of: prompt, initial: true) { lastPrompt = prompt }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(talk.reply ?? (talk.request.isEmpty ? prompt : talk.doing.map { talk.request + ". " + $0 } ?? talk.request))
        .accessibilityAddTraits(.updatesFrequently)
        .chatGPTCredit(orchestrator.chatGPT, for: isAside ? nil : talk.reply, alignment: alignment)
    }

    private var prompt: String {
        if orchestrator.isListeningKeyboardMode { return "What should I play?" }
        return orchestrator.isMicrophoneLive || orchestrator.state != .listening ? "I’m listening" : "One moment"
    }

    /// While Mai thinks, light moves across the request.
    private func request(_ text: String, alignment: HorizontalAlignment) -> some View {
        let words = VoiceActivity.words(text)
        let thinking = orchestrator.state == .thinking
        return TimelineView(.animation(minimumInterval: 1 / 30, paused: !thinking || reduceMotion)) { tick in
            let sweep = tick.date.timeIntervalSinceReferenceDate * 7
            WordFlow(alignment: alignment) {
                ForEach(words.indices, id: \.self) { index in
                    let glow = thinking && !reduceMotion ? pow(0.5 + 0.5 * sin(sweep - Double(index) * 0.8), 2) : 1
                    Text(words[index])
                        .contentTransition(.interpolate)
                        .opacity(thinking ? 0.45 + 0.55 * glow : 1)
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(WordArrival()))
                }
            }
        }
    }

    private var exchange: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(LineExchange())
    }
}

/// A new word settles into place out of a soft blur.
private struct WordArrival: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: phase.isIdentity ? 0 : 5)
            .offset(y: phase == .willAppear ? 7 : 0)
    }
}

/// What was said rises away as the answer comes up from below.
private struct LineExchange: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: phase.isIdentity ? 0 : 6)
            .offset(y: phase == .willAppear ? 18 : phase == .didDisappear ? -18 : 0)
    }
}

/// Lays out words like a paragraph while keeping each one its own view.
struct WordFlow: Layout {
    var alignment: HorizontalAlignment = .center

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? lines.map(\.width).max() ?? 0,
                      height: lines.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for line in lines(in: bounds.width, subviews) {
            var x = bounds.minX + (alignment == .leading ? 0 : (bounds.width - line.width) / 2)
            for index in line.range {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + line.y), proposal: ProposedViewSize(size))
                x += size.width + space(size)
            }
        }
    }

    private struct Line { var range: Range<Int>; var width: CGFloat; var height: CGFloat; var y: CGFloat }

    private func space(_ size: CGSize) -> CGFloat { size.height * 0.22 }

    private func lines(in width: CGFloat, _ subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = lines.last, last.width + space(size) + size.width <= width {
                lines[lines.count - 1].range = last.range.lowerBound..<index + 1
                lines[lines.count - 1].width += space(size) + size.width
                lines[lines.count - 1].height = max(last.height, size.height)
            } else {
                let y = lines.last.map { $0.y + $0.height * 1.02 } ?? 0
                lines.append(Line(range: index..<index + 1, width: size.width, height: size.height, y: y))
            }
        }
        return lines
    }
}
