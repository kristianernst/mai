import SwiftUI

struct MainStageView: View {
    let orchestrator: MaiOrchestrator
    @Environment(\.hasStageSidebar) private var sidebar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    // Keep user choices above the view hierarchy that reflows.
    @State private var showRecord: Bool?
    @State private var panel: PlayerPanel?
    /// Where Profile is open, if it is.
    @State private var profile: ProfilePlace?
    @State private var dances = false
    @State private var shared: Track?
    @State private var picksSpeaker = false
    private var isCovered: Bool { profile != nil || dances }
    /// True for a moment after a heart, to show where the song went.
    @State private var justLiked = false
    @State private var visual = TabletopVisual.orbit

    /// Mai has the stage from the listener's first word until the reply ends.
    /// Copies of the session's state, so that one animation moves everything on
    /// stage. Observed directly, each pane would update alone and jump.
    @State private var conversing = false
    @State private var remarking = false
    @State private var hasSong = false
    /// The height without the keyboard, so the player keeps its shape while it leaves.
    @State private var room = CGFloat.infinity
    private var motion: Animation? { reduceMotion ? nil : MaiTaste.Motion.morph }
    private var stageMotion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : MaiTaste.Motion.stage }

    var body: some View {
        NavigationStack {
            stage
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(sidebar ? .visible : .hidden, for: .navigationBar)
                .toolbarBackground(.hidden, for: .navigationBar)
        }
        .onChange(of: orchestrator.conversation?.isInvited ?? (orchestrator.state == .listening), initial: true) { _, talking in
            withAnimation(stageMotion) { conversing = talking }
        }
        .onChange(of: orchestrator.conversation?.isInvited == false, initial: true) { _, talking in
            withAnimation(stageMotion) { remarking = talking }
        }
        .profile($profile, orchestrator: orchestrator)
        .fullScreenCover(isPresented: $dances) { DanceView(orchestrator: orchestrator) }
        .onChange(of: HomeScreenMenu.shared.wanted, initial: true) { _, wanted in
            guard let wanted else { return }
            HomeScreenMenu.shared.wanted = nil
            dances = false
            profile = wanted == .icon ? .icon : nil
            switch wanted {
            case .play: orchestrator.send(.shortcut(.mix, ""))
            case .talk: orchestrator.send(.beginVoiceSteer(held: false))
            case .dance: dances = true
            case .icon: break
            }
        }
        .onChange(of: orchestrator.wish) { _, wish in
            guard let wish else { return }
            orchestrator.wish = nil
            show(wish)
        }
        .modifier(SharingQuestion(orchestrator: orchestrator))
        .sheet(item: $shared) { ShareSheet(song: $0).presentationDetents([.medium, .large]).ignoresSafeArea() }
        .background { SpeakerPicker(isOpen: $picksSpeaker).frame(width: 1, height: 1).opacity(0.01).accessibilityHidden(true) }
        .onChange(of: orchestrator.lovePulseCount) { justLiked = true }
        .onChange(of: orchestrator.isCurrentTrackLoved) { _, liked in if !liked { justLiked = false } }
        .onChange(of: orchestrator.currentTrack?.id) { justLiked = false }
        .task(id: orchestrator.lovePulseCount) {
            guard justLiked else { return }
            try? await Task.sleep(for: .seconds(3.2))
            if !Task.isCancelled { justLiked = false }
        }
        .onChange(of: orchestrator.currentTrack != nil, initial: true) { _, playing in
            withAnimation(stageMotion) {
                hasSong = playing
                if !playing { panel = nil; showRecord = nil }
            }
        }
    }

    /// What someone asked for by voice opens the same way as with a finger.
    private func show(_ wish: StageWish) {
        profile = nil
        switch wish {
        case .dance: dances = true
        case .queue: withAnimation(motion) { panel = .queue }
        case .lyrics(let isOpen): withAnimation(motion) { panel = isOpen ? .lyrics : nil }
        case .speakers: picksSpeaker = true
        case .share(let song): shared = song
        case .page(let place): profile = place
        }
    }

    private var stage: some View {
        GeometryReader { geo in
            let layout = StageLayout(geo) { TabletopSurface.isAvailable }
            // Keep the room dark while Mai stands in front of the visualizer.
            let immersive = layout.hasVisualizer && panel == nil && hasSong
            let menus = StageToolbar(orchestrator: orchestrator, layout: layout, panel: $panel, profile: profileButton) { dances = true }
            let axis = layout.stacked
                ? AnyLayout(VStackLayout(spacing: layout.gap))
                : AnyLayout(HStackLayout(spacing: layout.gap))

            GeometryReader { full in
                let balance = sidebar ? EdgeInsets() : layout.coverInsets(in: full, safe: geo.safeAreaInsets)
                axis {
                    if layout.split {
                        Group {
                            if immersive && !conversing {
                                TabletopStage(orchestrator: orchestrator, visual: $visual,
                                              layout: layout, safeArea: geo.safeAreaInsets,
                                              covered: isCovered)
                                    .transition(.opacity)
                            } else {
                                primaryPane(layout)
                                    .transition(.opacity)
                            }
                        }
                        .frame(width: layout.primary.width, height: layout.primary.height)
                    }
                    controlPane(layout, balance: balance, floor: geo.safeAreaInsets.bottom)
                        .frame(width: layout.secondary.width, height: layout.secondary.height)
                        .overlay(alignment: .bottomTrailing) {
                            if layout.fitsLowerSidebar && !sidebar && !conversing {
                                // Down where the composer is, like the system's own bar.
                                menus.lowerSidebar.padding(.trailing, 24).padding(.bottom, 16)
                                    .transition(.opacity)
                            }
                        }
                }
                .padding(.leading, geo.safeAreaInsets.leading)
                .foregroundStyle(MaiTaste.ink(immersive ? .dark : scheme))
            }
            .environment(\.colorScheme, immersive ? .dark : scheme)
            .preferredColorScheme(immersive ? .dark : nil)
            .ignoresSafeArea(.container, edges: .horizontal)
            .toolbar {
                if #available(iOS 27.1, *), sidebar, !conversing {
                    menus.native
                }
            }
        }
        .background { AmbientAtmosphereView(vibe: orchestrator.vibe, state: orchestrator.state) }
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .animation(motion, value: panel)
        .animation(stageMotion, value: showRecord)
        .animation(motion, value: orchestrator.lastError)
    }

    private func primaryPane(_ layout: StageLayout) -> some View {
        let inset = margin(layout.primary)
        return VStack(spacing: 0) {
            if layout.primary.height > 180 {
                masthead(layout)
                    .padding(.horizontal, inset)
            }

            if layout.stacked {
                HStack(spacing: 0) {
                    hero(layout)
                    if hasSong && !conversing {
                        detail.padding(.horizontal, 18)
                            .transition(.opacity)
                    }
                }
            } else if layout.mode == .landscape && panel != nil && hasSong && !conversing {
                detail.padding(.horizontal, inset)
                    .transition(.opacity)
            } else {
                hero(layout)
            }
            if layout.controlsWithArt && hasSong {
                controls(layout)
                    .padding(.horizontal, inset)
                    .padding(.bottom, 14)
                    // Keep the full layout while it takes no room, or a long title comes
                    // back on one line and then wraps in plain sight.
                    .fixedSize(horizontal: false, vertical: conversing)
                    .modifier(StageDepth(isOn: !conversing, drop: 12))
                    .frame(height: conversing ? 0 : nil, alignment: .bottom)
            }
        }
        .padding(.vertical, 12)
    }

    /// The composer lives in this pane in every posture, including while typing.
    private func controlPane(_ layout: StageLayout, balance: EdgeInsets, floor: CGFloat) -> some View {
        @Bindable var session = orchestrator
        let size = layout.secondary
        // Leave the lower-right controls a 48 pt group, a 24 pt outer
        // margin and a 12 pt gap without shifting the player off centre.
        let inset = layout.fitsLowerSidebar && !sidebar ? 84 : margin(size)
        let short = layout.isShort
        let showDetails = hasSong && layout.activePanel(panel) != nil
        let separatePanel = layout.mode == .spread || layout.mode == .book
        return VStack(spacing: 0) {
            if layout.mode == .single && size.height > 200 {
                masthead(layout).padding(.horizontal, inset)
            } else if sidebar && separatePanel && hasSong && !conversing {
                Text((panel ?? .queue).title)
                    .heading(.title2)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, inset)
                    .transition(title)
            } else if !sidebar && !conversing && (separatePanel || layout.mode == .landscape) && size.height > 320 {
                HStack {
                    if separatePanel && hasSong { tabs }
                    Spacer(minLength: 4)
                    roundProfile
                }
                .padding(.horizontal, inset)
            }

            // Preserve gesture identity as a press on the companion starts voice input.
            if !layout.split && (conversing || !showDetails) {
                // Center the record on the actual display without letting the
                // exposed edge of the disc reach into the status area.
                let rail = -(balance.leading + balance.trailing)
                hero(layout)
                    .padding(.horizontal, recordVisible(layout) ? max(0, rail - 12) : 0)
                    .padding(balance)
                if conversing && size.height > 300 {
                    words(isRoomy: false)
                        .padding(.horizontal, inset)
                        .padding(balance)
                        .padding(.bottom, 14)
                        .transition(exit)
                        .layoutPriority(1)
                }
            } else if showDetails && (separatePanel || !layout.split) {
                // The queue and lyrics wait off stage and keep their place.
                detail
                    .padding(.horizontal, inset)
                    .padding(.vertical, short ? 0 : 10)
                    .modifier(StageDepth(isOn: !conversing, drop: 8))
                    .transition(.opacity)
                    .overlay(alignment: .bottom) {
                        if remarking && !layout.split { remark }
                    }
            } else {
                Spacer(minLength: 0)
            }

            VStack(spacing: 0) {
                if orchestrator.bridgeRecovery != nil, !conversing {
                    MusicRecoveryView(orchestrator: orchestrator,
                                       compact: hasSong, showSources: { profile = .music($0) })
                        .frame(maxWidth: 440)
                        .padding(.bottom, hasSong ? 8 : 0)
                } else if let error = orchestrator.lastError, !conversing || orchestrator.isListeningKeyboardMode {
                    Text(error)
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .padding(.bottom, 6)
                        .transition(.opacity)
                }

                if hasSong && !layout.controlsWithArt {
                    VStack(spacing: 0) {
                        if layout.stacked && !layout.fitsLowerSidebar && !sidebar {
                            tabs.padding(.bottom, 24)
                        }
                        controls(layout)
                    }
                    .fixedSize(horizontal: false, vertical: conversing)
                    .modifier(StageDepth(isOn: !conversing, drop: 12))
                    .frame(height: conversing ? 0 : nil, alignment: .bottom)
                } else if !hasSong, !conversing {
                    if orchestrator.bridgeRecovery == nil {
                        StartMixView(orchestrator: orchestrator,
                                     expanded: layout.split && (size.height > 510 || layout.stacked),
                                     compact: size.height < 360, chooseSource: { profile = .music() }, dance: { dances = true })
                            .frame(maxWidth: 470)
                            .transition(exit)
                    }
                }
            }
            .padding(.horizontal, inset)
            .padding(balance)

            if layout.split && !conversing && (!hasSong || !separatePanel) {
                Spacer(minLength: 0)
            }

            SteeringBar(orchestrator: orchestrator, draft: $session.requestDraft,
                        suggestionLimit: size.height < 210 ? 0 : (size.height < 410 ? 1 : 2),
                        onType: typeRequest)
                .anchorPreference(key: BarBounds.self, value: .bounds) { $0 }
                .frame(maxWidth: 470)
                .padding(.horizontal, inset)
                .padding(balance)
                .padding(.top, short || conversing ? 6 : 20)
                // Whoever needs help sees the number to call. The words make room for it.
                .layoutPriority(conversing ? 2 : 0)
        }
        .padding(.top, short ? 4 : 12)
        // With buttons beside it, the composer stands on the same line as they do.
        .padding(.bottom, orchestrator.isListeningKeyboardMode ? 6 : sidebar ? StageToolbar.margin - floor : short ? 6 : 16)
        // Words float over the pane. Inside the stack they would push the
        // controls around as each line arrives.
        .overlayPreferenceValue(BarBounds.self) { bar in
            if conversing && layout.split && size.height > 200, let bar {
                GeometryReader { geo in
                    let room = geo[bar].minY - 12
                    if room > 40 {
                        WordsPlace(room: room) {
                            words(isRoomy: !layout.stacked && size.height > 320)
                                .frame(maxWidth: 470)
                                .padding(.horizontal, inset)
                        }
                    }
                }
                .transition(exit)
            }
        }
    }

    /// Words that don't fit scroll, instead of lying over what's below them.
    private func words(isRoomy: Bool) -> some View {
        let words = ConversationView(orchestrator: orchestrator, isRoomy: isRoomy)
        return ViewThatFits(in: .vertical) {
            words
            ScrollView { words }
        }
    }

    /// Controls make way for Mai and come back from the same place.
    /// Whatever is leaving goes first, so words never sit on top of each other.
    private var exit: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 16)).animation(MaiTaste.Motion.stage.delay(0.1)),
            removal: .opacity.combined(with: .offset(y: 8)).animation(.easeOut(duration: 0.15))
        )
    }

    private var title: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.14)),
                    removal: .opacity.animation(.easeOut(duration: 0.12)))
    }

    private func typeRequest() {
        // Recover the original query before entering edit mode clears the retry.
        if orchestrator.requestDraft.isEmpty {
            orchestrator.requestDraft = orchestrator.bridgeRecovery?.draft ?? ""
        }
        // Clear the stage before the keyboard moves it, without waiting for the session.
        withAnimation(stageMotion) { conversing = true }
        orchestrator.send(.toggleKeyboardSteer)
    }

    private func margin(_ size: CGSize) -> CGFloat {
        size.width < 345 ? 14 : min(36, size.width * 0.066)
    }

    @ViewBuilder
    private func controls(_ layout: StageLayout) -> some View {
        if let track = orchestrator.currentTrack {
            PlayerControls(orchestrator: orchestrator, track: track,
                           compact: room < 545 && !layout.stacked,
                           showThumbnail: !recordChosen(layout) || (layout.replacesArt && panel != nil),
                           showPanels: layout.replacesArt && !sidebar,
                           panel: $panel, justLiked: justLiked,
                           openLiked: { profile = .liked }, openRecord: {
                               if layout.replacesArt { panel = nil }
                               if layout.hasVisualizer && panel == nil { panel = .queue }
                               showRecord = true
                           })
                .frame(maxWidth: 470)
        }
    }

    /// Where the record belongs once nobody is talking.
    private func recordChosen(_ layout: StageLayout) -> Bool {
        hasSong && !(layout.hasVisualizer && panel == nil) && (showRecord ?? layout.split)
    }

    private func recordVisible(_ layout: StageLayout) -> Bool { !conversing && !remarking && recordChosen(layout) }

    private func hero(_ layout: StageLayout) -> some View {
        let record = recordVisible(layout)
        return ZStack {
            if hasSong {
                VinylSleeve(orchestrator: orchestrator, covered: isCovered || !record) {
                    showRecord = false
                }
                .padding(.horizontal, layout.split ? 24 : 18)
                .modifier(StageDepth(isOn: record, scale: 0.82))
            }
            companion(covered: isCovered || record)
                .modifier(StageDepth(isOn: !record, scale: 0.7))
        }
        .overlay(alignment: .bottom) {
            if remarking { remark.padding(.bottom, 6) }
        }
    }

    /// What Mai says between songs, without asking for anyone's full attention.
    private var remark: some View {
        ConversationView(orchestrator: orchestrator, isRoomy: false, isAside: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .padding(.horizontal, 20)
            .fixedSize(horizontal: false, vertical: true)
            .transition(exit)
            .allowsHitTesting(false)
    }

    private func companion(covered: Bool) -> some View {
        GeometryReader { geo in
            let side = max(0, min(geo.size.width * 1.05, geo.size.height * 1.11, 448))
            // Large words can leave next to nothing. Better no Juju than a dot of it.
            let covered = covered || side < 72
            MaiCompanionView(
                state: orchestrator.state,
                vibe: orchestrator.vibe,
                voice: orchestrator.voice,
                lovePulseCount: orchestrator.lovePulseCount,
                attentionPulseCount: orchestrator.attentionPulseCount,
                trickCount: orchestrator.trickCount,
                trick: orchestrator.trick,
                isCovered: covered,
                onTap: {
                    let talking = orchestrator.state == .listening && !orchestrator.isListeningKeyboardMode
                    orchestrator.send(talking ? .finishVoiceSteer : .beginVoiceSteer(held: false))
                },
                onHoldStart: { orchestrator.send(.beginVoiceSteer(held: true)) },
                onHoldEnd: {
                    if orchestrator.state == .listening && !orchestrator.isListeningKeyboardMode {
                        orchestrator.send(.finishVoiceSteer)
                    }
                }
            )
            .companionMusic(style: orchestrator.style,
                            request: orchestrator.history.exchanges.last { !$0.isQueued && $0.direction?.style != nil }?.said,
                            selected: orchestrator.direction?.style != nil,
                            trackID: orchestrator.currentTrack?.id, meter: orchestrator.audioDirector)
            .onChange(of: !covered && phase == .active && !reduceMotion && orchestrator.state == .playing
                      && orchestrator.currentTrack?.provider.service.hasOwnPlayer == false, initial: true) { _, isDancing in
                orchestrator.audioDirector.watchSound(.companion, isOn: isDancing)
            }
            .onDisappear { orchestrator.audioDirector.watchSound(.companion, isOn: false) }
            .frame(width: side, height: side)
            .opacity(side < 72 ? 0 : 1)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func masthead(_ layout: StageLayout) -> some View {
        let showingDetail = layout.replacesArt && panel != nil && !conversing && hasSong
        let holdsProfile = !sidebar && !layout.fitsLowerSidebar &&
            (!layout.split || layout.stacked || layout.primary.height <= 320)
        return HStack(spacing: 12) {
            if showingDetail || recordVisible(layout) {
                HStack(spacing: 12) {
                    RoundAction(symbol: "chevron.down", label: showingDetail ? "Close panel" : "Back to Juju") {
                        if showingDetail { panel = nil } else { showRecord = false }
                    }
                    .glassEffect(.regular.interactive(), in: .circle)
                    if showingDetail {
                        Text((panel ?? .queue).title)
                            .heading(.headline)
                    }
                }
                .transition(title)
            }

            if holdsProfile && hasSong && !conversing && !showingDetail && !recordVisible(layout) {
                RoundAction(symbol: "figure.dance", label: "Dance with me") { dances = true }
                    .glassEffect(.regular.interactive(), in: .circle)
                    .transition(title)
            }

            Spacer(minLength: 0)
            if layout.stacked && (sidebar || layout.fitsLowerSidebar) && hasSong && !conversing {
                Text((panel ?? .queue).title)
                    .heading(.headline)
                    .frame(width: layout.primary.width / 2 - margin(layout.primary) - 18, alignment: .leading)
            } else if holdsProfile && !conversing {
                roundProfile
            }
        }
        // Keep the row while a song is loaded, so the stage doesn't shift when
        // Mai steps in. Without one, Mai gets the whole space.
        .frame(minHeight: hasSong || holdsProfile ? 44 : 0)
    }

    private var profileButton: ProfileButton {
        ProfileButton(tint: orchestrator.vibe.primaryColor, catchesHeart: justLiked) { profile = .mai }
    }

    private var roundProfile: some View {
        profileButton.glassEffect(.regular.interactive(), in: .circle)
    }

    private var tabs: some View {
        HStack(spacing: 18) {
            tab(.queue)
            tab(.lyrics)
        }
    }

    private func tab(_ item: PlayerPanel) -> some View {
        let selected = (panel ?? .queue) == item
        return Button {
            panel = item
        } label: {
            Text(item.title)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(selected ? .primary : .secondary)
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    if selected { Capsule().frame(width: 20, height: 3) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var detail: some View {
        if panel == .lyrics {
            LyricsStageView(orchestrator: orchestrator)
        } else {
            UpNextView(orchestrator: orchestrator) {
                panel = nil
            }
        }
    }
}

/// Where the text field is, with the helpline or the songs above it.
private struct BarBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// Puts the words in the middle of the pane, and higher up when something taller than the text field is below.
struct WordsPlace: Layout {
    /// From the top of the pane to where the words have to end.
    let room: CGFloat

    static func top(of words: CGFloat, in pane: CGFloat, room: CGFloat) -> CGFloat {
        // 76 is the text field with its margin.
        max(0, min((pane - 76 - words) / 2, room - words))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let offer = ProposedViewSize(width: bounds.width, height: room)
        for words in subviews {
            let y = Self.top(of: words.sizeThatFits(offer).height, in: bounds.height, room: room)
            words.place(at: CGPoint(x: bounds.midX, y: bounds.minY + y), anchor: .top, proposal: offer)
        }
    }
}
