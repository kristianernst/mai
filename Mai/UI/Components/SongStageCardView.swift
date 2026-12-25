import SwiftUI

struct VinylSleeve: View {
    let orchestrator: MaiOrchestrator
    let covered: Bool
    let onDismiss: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mai.player") private var savedLook = Data()
    @State private var platter = Platter()
    @State private var isStill = false
    @State private var hearts = 0
    @State private var isChanging = false

    /// A turntable takes a moment to reach speed and to stop. Adding up small
    /// turns also keeps the record from jumping to a new angle after a pause.
    @MainActor
    private final class Platter {
        private(set) var angle = 0.0
        private var speed = 0.0
        private var last: Date?

        func turn(to date: Date, isPlaying: Bool) -> Double {
            let seconds = min(0.1, max(0, date.timeIntervalSince(last ?? date)))
            last = date
            speed += ((isPlaying ? 24 : 0) - speed) * (1 - exp(-seconds / (isPlaying ? 0.35 : 0.3)))
            angle = (angle + speed * seconds).truncatingRemainder(dividingBy: 360)
            return angle
        }
    }

    private var playing: Bool { orchestrator.isMusicPlaying }

    var body: some View {
        GeometryReader { geo in
            let side = max(0, min(geo.size.width / 1.31, geo.size.height * 0.88, 380))
            let peek = side * (playing ? 0.33 : 0.16)
            let song = orchestrator.currentTrack
            let disc = PlayerLook(saved: savedLook).disc
            ZStack {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: isStill || scenePhase != .active || covered || reduceMotion)) { tick in
                    CollectibleDisc(id: disc, label: song?.labelImage, tint: orchestrator.vibe.primaryColor,
                                    angle: reduceMotion ? 0 : platter.turn(to: tick.date, isPlaying: playing)) { record }
                }
                .frame(width: side * 0.93, height: side * 0.93)
                .shadow(color: .black.opacity(0.19), radius: side * 0.06, y: side * 0.04)
                .offset(x: isChanging ? -peek / 2 : peek / 2)
                // A bright disc would shine through while one sleeve replaces another.
                .opacity(isChanging && !reduceMotion ? 0 : 1)
                .animation(.easeOut(duration: isChanging ? 0.12 : 0.2), value: isChanging)
                ZStack {
                    TrackArtworkView(track: song, vibe: orchestrator.vibe, cornerRadius: side * 0.06)
                        .shadow(color: .black.opacity(0.23), radius: side * 0.07, y: side * 0.05)
                        .id(song?.id)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .offset(x: side * 0.5).combined(with: .opacity),
                            removal: .scale(scale: 0.9).combined(with: .opacity)
                        ))
                }
                    .frame(width: side, height: side)
                    .animation(MaiTaste.Motion.stage, value: song?.id)
                    .overlay { LoveBloom(trigger: hearts).frame(width: side * 0.34, height: side * 0.34) }
                    .offset(x: -peek / 2)
            }
            .animation(reduceMotion ? nil : MaiTaste.Motion.morph, value: playing)
            .animation(reduceMotion ? nil : MaiTaste.Motion.stage, value: isChanging)
            .onChange(of: song?.id) { old, new in
                // Change records by hand: the disc slips away, the next sleeve
                // arrives on top, and its own disc comes out.
                guard old != nil, new != nil, !reduceMotion else { return }
                isChanging = true
                Task {
                    try? await Task.sleep(for: .milliseconds(260))
                    isChanging = false
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // Fade as one object. Otherwise the disc shows through its sleeve.
            .compositingGroup()
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                hearts += 1
                orchestrator.send(.loveCurrentTrack)
            }
            .task(id: playing) {
                isStill = false
                guard !playing else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { isStill = true }
            }
            .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                if value.translation.height > 70, abs(value.translation.width) < 90 { onDismiss() }
            })
            .accessibilityHidden(true)
        }
    }

    private var record: some View {
        ZStack {
            Circle().fill(Color(white: 0.095))
            Canvas { context, size in
                for index in 0..<38 {
                    let inset = size.width * (0.012 + CGFloat(index) * 0.0075)
                    let ring = Path(ellipseIn: CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset))
                    context.stroke(ring, with: .color(.white.opacity(index.isMultiple(of: 7) ? 0.19 : 0.08)), lineWidth: 0.65)
                }
            }
            Circle().fill(AngularGradient(colors: [
                .clear, .white.opacity(0.22), .clear, .clear,
                orchestrator.vibe.primaryColor.opacity(0.18), .white.opacity(0.13), .clear, .clear
            ], center: .center))
            Circle().fill(orchestrator.vibe.primaryColor).scaleEffect(0.34)
        }
    }
}

enum PlayerPanel {
    case queue, lyrics

    var title: String { self == .queue ? "Up Next" : "Lyrics" }
}

struct PlayerControls: View {
    let orchestrator: MaiOrchestrator
    let track: Track
    let compact: Bool
    let showThumbnail: Bool
    let showPanels: Bool
    @Binding var panel: PlayerPanel?
    /// For a moment after a heart, the artist makes way for where the song went.
    let justLiked: Bool
    let openLiked: () -> Void
    let openRecord: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: compact ? 2 : 8) {
            HStack(spacing: 10) {
                song
                    .overlay(alignment: .bottomLeading) { if justLiked { likedNote } }
                    .animation(.easeOut(duration: 0.16), value: justLiked)
                    // Its heart is taller, and would otherwise be read before the song.
                    .accessibilitySortPriority(1)
                ServiceCredit(track: track)
                if orchestrator.state == .thinking {
                    ProgressView().accessibilityLabel("Updating mix")
                }
                LoveButton(isLoved: orchestrator.isCurrentTrackLoved) { orchestrator.send(.toggleLove) }
                    // Line the heart up with the end of the progress bar.
                    .padding(.trailing, -10)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .contain)
            SongScrubber(orchestrator: orchestrator)
                .id(track.id)
                .overlay(alignment: .bottom) { PlaybackLimit(orchestrator: orchestrator).padding(.bottom, 1.5) }
            transport
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder
    private var song: some View {
        if showThumbnail {
            Button(action: openRecord) {
                HStack(spacing: 12) {
                    TrackArtworkView(track: track, vibe: orchestrator.vibe, cornerRadius: 11)
                        .frame(width: 50, height: 50)
                    metadata
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(depth: 0.98))
            .accessibilityLabel("\(track.title), \(track.artist)")
            .accessibilityHint("Open Now Playing")
        } else {
            metadata
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.playerTitle)
                .font(MaiTaste.Typography.trackTitle)
                .lineLimit(compact ? 1 : 2)
                .minimumScaleFactor(0.84)
            Text(track.artist)
                .font(MaiTaste.Typography.trackArtist)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .opacity(justLiked ? 0 : 1)
                .offset(y: justLiked && !reduceMotion ? -7 : 0)
                .blur(radius: justLiked && !reduceMotion ? 3 : 0)
                .animation(justLiked ? .easeOut(duration: 0.16) : .spring(duration: 0.4, bounce: 0.1).delay(0.08), value: justLiked)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentTransition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: track.id)
    }

    private var likedNote: some View {
        Button(action: openLiked) {
            HStack(spacing: 4) {
                Text("Added to Liked songs")
                Image(systemName: "chevron.right").font(.caption2.bold())
            }
            .font(MaiTaste.Typography.trackArtist.weight(.semibold))
            .foregroundStyle(.pink)
            .lineLimit(1)
            .frame(minHeight: 44, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Added to Liked songs")
        .accessibilityHint("Opens your liked songs")
        .padding(.leading, showThumbnail ? 62 : 0)
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: AnyTransition(LineRoll()).animation(.spring(duration: 0.4, bounce: 0.1).delay(0.08)),
            removal: AnyTransition(LineRoll())
        ))
    }

    /// Previous, Play and Next in the middle. Phones without a sidebar keep the
    /// panels on either side of them.
    private var transport: some View {
        let isOn = orchestrator.isMusicPlaying || orchestrator.state == .thinking
        let diameter: CGFloat = compact ? 54 : 68
        return HStack(spacing: 0) {
            if showPanels {
                panelButton(.lyrics, symbol: panel == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                Spacer(minLength: 0)
            }
            RoundAction(symbol: "backward.fill", label: "Previous", size: 26) { orchestrator.send(.previous) }
            Button {
                orchestrator.send(.togglePlayPause)
            } label: {
                Image(systemName: isOn ? "pause.fill" : "play.fill")
                    .font(.system(size: compact ? 21 : 26, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace.offUp))
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .frame(width: diameter, height: diameter)
                    .background(MaiTaste.ink(scheme), in: Circle())
            }
            .buttonStyle(PressStyle(depth: 0.93))
            .accessibilityLabel(isOn ? "Pause" : "Play")
            .padding(.horizontal, showPanels ? 20 : 34)
            RoundAction(symbol: "forward.fill", label: "Next", size: 26) { orchestrator.send(.next) }
            if showPanels {
                Spacer(minLength: 0)
                panelButton(.queue, symbol: "list.bullet")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func panelButton(_ item: PlayerPanel, symbol: String) -> some View {
        let active = panel == item
        return RoundAction(symbol: symbol, label: item.title, size: 20) { panel = active ? nil : item }
            .background(.primary.opacity(active ? 0.09 : 0), in: Circle())
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// One line of text rolls in from below as another leaves upwards.
private struct LineRoll: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: phase.isIdentity ? 0 : 3)
            .offset(y: phase.isIdentity ? 0 : 7)
    }
}

/// Only there while a timer runs, the music is set to stop by itself or a song repeats.
struct PlaybackLimit: View {
    let orchestrator: MaiOrchestrator

    var body: some View {
        let stops = orchestrator.stopsAt != nil || orchestrator.stopsAfterSong
        let note = stops ? Self.note(until: orchestrator.stopsAt, now: .now) : ""
        let rings = orchestrator.timerEnds
        if stops || rings != nil || orchestrator.repeatsSong {
            // A menu, so a thumb that misses Play can't cancel anything.
            Menu {
                if rings != nil {
                    Button("Cancel the timer", systemImage: "bell.slash") { orchestrator.send(.shortcut(.player, "keepGoing")) }
                }
                if stops {
                    Button("Keep playing", systemImage: "infinity") { orchestrator.send(.shortcut(.player, "keepGoing")) }
                }
                if orchestrator.repeatsSong {
                    Button("Stop repeating", systemImage: "repeat") { orchestrator.send(.shortcut(.player, "repeatSong false")) }
                }
            } label: {
                HStack(spacing: 4) {
                    if let rings {
                        Image(systemName: "bell")
                        // It counts by itself.
                        Text(timerInterval: Date.now...max(.now, rings), countsDown: true).monospacedDigit()
                    }
                    if stops || rings == nil {
                        Image(systemName: stops ? "timer" : "repeat.1")
                        if stops { Text(note) }
                    }
                }
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44, alignment: .bottom)
                .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .accessibilityLabel(rings != nil ? "Timer" : stops ? "Stop timer" : "Repeating this song")
            .accessibilityValue(rings.map { PlaybackLimit.note(until: $0, now: .now) } ?? note)
            .transition(.opacity)
        }
    }

    static func note(until date: Date?, now: Date) -> String {
        guard let date else { return "Last song" }
        return "\(max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))) min"
    }
}

/// Fills with a small burst. Tapping again takes the heart back.
struct LoveButton: View {
    let isLoved: Bool
    let action: () -> Void
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Spark { var reach = 0.0, fade = 0.0 }

    var body: some View {
        Button {
            if !isLoved { burst += 1 }
            action()
        } label: {
            // Two hearts, so the pink one grows at full color. Blending from ink
            // to pink passes through brown.
            ZStack {
                Image(systemName: "heart")
                    .opacity(isLoved ? 0 : 1)
                    .scaleEffect(isLoved && !reduceMotion ? 0.7 : 1)
                    .animation(.easeOut(duration: 0.12), value: isLoved)
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink)
                    .scaleEffect(isLoved || reduceMotion ? 1 : 0.2)
                    .opacity(isLoved ? 1 : 0)
                    .animation(isLoved ? .spring(duration: 0.42, bounce: 0.55) : .easeOut(duration: 0.16), value: isLoved)
            }
            .font(.system(size: 22, weight: .semibold))
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .accessibilityHidden(true)
        }
        .buttonStyle(PressStyle(depth: 0.82))
        .background {
            if !reduceMotion {
                Color.clear.keyframeAnimator(initialValue: Spark(), trigger: burst) { content, spark in
                    content.overlay {
                        Canvas { context, size in
                            guard spark.fade > 0.01 else { return }
                            let center = CGPoint(x: size.width / 2, y: size.height / 2)
                            for i in 0..<8 {
                                let angle = Double(i) / 8 * 2 * .pi + 0.2
                                let distance = 12 + 17 * spark.reach * (i.isMultiple(of: 2) ? 1 : 0.8)
                                let dot = (i.isMultiple(of: 2) ? 2.6 : 1.8) * spark.fade
                                let at = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                                context.fill(Path(ellipseIn: CGRect(x: at.x - dot, y: at.y - dot, width: dot * 2, height: dot * 2)),
                                             with: .color(.pink.opacity(spark.fade)))
                            }
                        }
                        .frame(width: 72, height: 72)
                    }
                } keyframes: { _ in
                    KeyframeTrack(\.reach) {
                        MoveKeyframe(0)
                        CubicKeyframe(1, duration: 0.55)
                    }
                    KeyframeTrack(\.fade) {
                        LinearKeyframe(1, duration: 0.08)
                        LinearKeyframe(1, duration: 0.17)
                        CubicKeyframe(0, duration: 0.35)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .accessibilityLabel("Like")
        .accessibilityValue(isLoved ? "Liked" : "Not liked")
        .accessibilityHint(isLoved ? "Removes the heart" : "")
    }
}

/// A heart over the sleeve answers a double tap where the finger is.
private struct LoveBloom: View {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Bloom { var scale = 0.4, opacity = 0.0, rise = 0.0 }

    var body: some View {
        let still = reduceMotion
        Heart().fill(Color.pink.gradient).shadow(color: .black.opacity(0.3), radius: 14, y: 6)
            .keyframeAnimator(initialValue: Bloom(), trigger: trigger) { heart, bloom in
                heart.scaleEffect(still ? 1 : bloom.scale).opacity(bloom.opacity).offset(y: still ? 0 : bloom.rise)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(1.06, duration: 0.32, spring: .bouncy)
                    SpringKeyframe(1, duration: 0.3)
                    CubicKeyframe(0.86, duration: 0.28)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0.96, duration: 0.08)
                    LinearKeyframe(0.96, duration: 0.5)
                    CubicKeyframe(0, duration: 0.3)
                }
                KeyframeTrack(\.rise) {
                    LinearKeyframe(0, duration: 0.58)
                    CubicKeyframe(-14, duration: 0.3)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct SongScrubber: View {
    let orchestrator: MaiOrchestrator
    /// How far the finger has moved, as a share of the bar. Nil when it isn't touched.
    @GestureState private var pull: Double?
    /// Where the finger landed, and where the song was right then.
    @State private var grab: (finger: CGPoint, song: Double)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let duration = max(0, orchestrator.durationSeconds)
        let draft = pull.flatMap { pull in grab.map { min(duration, max(0, $0.song + pull * duration)) } }
        let elapsed = min(duration, max(0, draft ?? orchestrator.elapsedSeconds))
        let buffering = orchestrator.isBuffering && draft == nil && orchestrator.state == .playing
        let progress = duration > 0 ? elapsed / duration : 0
        return VStack(spacing: 0) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.13))
                    Capsule().fill(MaiTaste.ink(scheme))
                        .frame(width: max(4, width * progress))
                }
                .frame(height: draft == nil ? 5 : 9)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 27)
            HStack {
                Text(Self.time(elapsed))
                Spacer()
                if buffering, orchestrator.stopsAt == nil, !orchestrator.stopsAfterSong, !orchestrator.repeatsSong {
                    Text("Buffering…").fontDesign(.rounded).lineLimit(1)
                    Spacer()
                }
                Text("−" + Self.time(duration - elapsed))
            }
            .font(MaiTaste.Typography.timecode)
            .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    // Holding the bar lifts it, and only moving the finger moves the song.
                    // A thumb that misses Play must never throw the song somewhere else.
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($pull) { value, pull, _ in pull = Self.pull(value, across: geo.size.width) }
                        .onChanged { value in
                            guard grab?.finger != value.startLocation else { return }
                            grab = (value.startLocation, min(duration, orchestrator.elapsedSeconds))
                        }
                        .onEnded { value in
                            let pull = Self.pull(value, across: geo.size.width)
                            if let grab, pull != 0 { orchestrator.send(.seek(min(duration, max(0, grab.song + pull * duration)))) }
                            grab = nil
                        })
            }
        }
        .allowsHitTesting(duration > 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Self.time(elapsed)) of \(Self.time(duration))\(buffering ? ", buffering" : "")")
        .accessibilityAdjustableAction { direction in
            orchestrator.send(.seek(min(duration, max(0, elapsed + (direction == .increment ? 10 : -10)))))
        }
    }

    /// A tap always shakes a little. That isn't a pull yet.
    private static func pull(_ value: DragGesture.Value, across width: CGFloat) -> Double {
        abs(value.translation.width) > 4 ? value.translation.width / max(1, width) : 0
    }

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0, seconds < Double(Int.max) else { return "0:00" }
        return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

/// The very same queue is a companion pane on the inner screen and replaces
/// the hero on the cover. The player stays reachable while browsing.
struct UpNextView: View {
    let orchestrator: MaiOrchestrator
    let onPlay: () -> Void

    var body: some View {
        if orchestrator.upcomingQueue.isEmpty {
            // A song asked for by name plays first. The rest follow in a moment.
            let finding = orchestrator.isFindingNext || orchestrator.elapsedSeconds < 3
            Text(finding ? "Finding songs that go with this…" : "No songs in the queue yet")
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.animation(.easeInOut(duration: 0.2)))
        } else {
            List {
                header
                ForEach(orchestrator.upcomingQueue) { track in
                    Button {
                        orchestrator.send(.playQueued(track))
                        onPlay()
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(track: track, vibe: orchestrator.vibe, cornerRadius: 9)
                                .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.playerTitle)
                                    .font(.system(.body, design: .rounded, weight: .semibold))
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if let duration = track.durationSeconds, duration > 0 {
                                Text(SongScrubber.time(duration))
                                    .font(MaiTaste.Typography.timecode)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 7, leading: 0, bottom: 7, trailing: 0))
                }
                .onDelete { offsets in
                    let tracks = orchestrator.upcomingQueue
                    for index in offsets where tracks.indices.contains(index) {
                        orchestrator.send(.removeQueued(tracks[index]))
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .mask(LinearGradient(stops: [
                .init(color: .black, location: 0.94), .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom))
            .transition(.opacity.combined(with: .offset(y: 10)).animation(MaiTaste.Motion.stage))
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            // Only a long list needs counting.
            if orchestrator.upcomingQueue.count > 10 || orchestrator.songsToCome > 0 { total }
            Spacer(minLength: 0)
            newSongs
        }
        .font(.system(.footnote, design: .rounded, weight: .medium))
        .foregroundStyle(.secondary)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets())
    }

    /// The old songs stay until there are others.
    private var newSongs: some View {
        let isFinding = orchestrator.isFindingOthers, isThinking = orchestrator.state == .thinking
        return Button { orchestrator.send(.newSongs) } label: {
            // A label in a list gets a wide column for its symbol.
            HStack(spacing: 5) {
                Image(systemName: "arrow.clockwise").imageScale(.small).accessibilityHidden(true)
                Text(isFinding ? "Finding songs…" : "New songs").contentTransition(.opacity)
            }
            .lineLimit(1)
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 0.96))
        .disabled(isFinding || isThinking)
        .opacity(isThinking && !isFinding ? 0.4 : 1)
        .animation(.easeOut(duration: 0.2), value: [isFinding, isThinking])
        .accessibilityHint("Swaps the songs that wait for others that fit. This song plays on.")
    }

    private var total: some View {
        let queue = orchestrator.upcomingQueue, isGrowing = orchestrator.songsToCome > 0
        let minutes = Int(SetOrder.length(of: queue) / 60)
        return HStack(spacing: 6) {
            Text("\(queue.count) songs, \(minutes < 60 ? "" : "\(minutes / 60) h ")\(minutes % 60) min")
                .contentTransition(.numericText(value: Double(queue.count)))
            if isGrowing { Text("and counting…").transition(.opacity) }
        }
        .monospacedDigit()
        .animation(.easeOut(duration: 0.3), value: queue.count)
        .animation(.easeOut(duration: 0.3), value: isGrowing)
        .accessibilityElement(children: .combine)
    }
}

extension Track {
    /// The cover, for a disc's round label, where it may be cropped.
    @MainActor
    var labelImage: UIImage? {
        !provider.service.terms.croppedCovers ? nil : artworkURL.flatMap(ArtworkCache.shared.cachedImage(for:))
    }

    /// Omit a trailing featured credit only when the artist line already includes it.
    var playerTitle: String {
        let title = titleWithoutNotes
        guard title.hasSuffix(")"),
              let credit = title.range(of: " (feat. ", options: [.caseInsensitive, .backwards]),
              credit.lowerBound != title.startIndex else { return title }
        let name = String(title[credit.upperBound...].dropLast())
        guard artist.components(separatedBy: ", ").contains(where: {
            $0.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else { return title }
        return String(title[..<credit.lowerBound])
    }

    /// “Shut Up and Dance (Official Video)” is Shut Up and Dance, and “R.E.M. - Everybody
    /// Hurts” is Everybody Hurts. Live and remixed stay, because they change what plays.
    private var titleWithoutNotes: String {
        guard title.contains(where: { "([-–|'‘\"".contains($0) }) else { return title }
        var name = title.replacing(Self.note, with: "").replacing(Self.lastNote, with: "").trimmingCharacters(in: .whitespaces)
        if let lead = artist.components(separatedBy: ", ").first, let start = name.range(of: lead + " - ", options: [.anchored, .caseInsensitive]) { name.removeSubrange(start) }
        if let first = name.first, let last = name.last, name.count > 2, ["''", "‘’", "\"\"", "“”"].contains("\(first)\(last)") { name = String(name.dropFirst().dropLast()) }
        return name.isEmpty ? title : name
    }
    nonisolated(unsafe) private static let note = /(?i)\s*[(\[](?:the )?(?:(?:original )?(?:official|oficial|offizielle[sr]?|officiel(?:le)?)\b[^)\]]*|(?:v[ií]deo|clip|vídeoclipe) (?:oficial|officiel)[^)\]]*|(?:lyrics?|music|full|hd|hq|4k|mono)? ?(?:lyrics?|audio|video|visuali[sz]er|clip|mv|m\/v)(?: (?:hd|hq|4k|video|only))?)[)\]]/
    nonisolated(unsafe) private static let lastNote = /(?i)\s+[-–|]\s+(?:official|oficial)\b.*$/
}
