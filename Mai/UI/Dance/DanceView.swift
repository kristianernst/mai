import SwiftUI

/// Dance with me. Present it over the whole screen. It closes itself.
struct DanceView: View {
    let orchestrator: MaiOrchestrator
    @AppStorage("mai.companion") private var savedLook = Data()
    @State private var session: DanceSession?
    /// Where they dance. The song decides, unless somebody chooses.
    @State private var space: SpaceDirector?
    @State private var picker: SpacePicker?
    @GestureState private var isSwiping = false
    @AppStorage("mai.space.introduced") private var knowsSpace = false
    /// The song waits while they listen to their video.
    @State private var isHushed = false
    /// Centres the quiet screens on the closed Duo, whose status area takes up one side.
    @State private var balance = EdgeInsets()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let session {
                let layout = StageLayout(geo) { false }
                scene(session, layout, geo)
                    .animation(reduceMotion ? .easeInOut(duration: 0.2) : MaiTaste.Motion.stage, value: session.step)
                    .background {
                        GeometryReader { full in
                            let insets = layout.coverInsets(in: full, safe: geo.safeAreaInsets)
                            Color.clear.onChange(of: insets, initial: true) { balance = insets }
                        }
                        .ignoresSafeArea()
                    }
            }
        }
        .background(.black)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden(session?.step == .dancing)
        .task {
            guard session == nil else { return }
            let look = (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook()
            let new = DanceSession(source: Self.source, isGentle: reduceMotion, isBird: look.character == .chirp, permission: Self.permission)
            let director = SpaceDirector(isCalm: reduceMotion), picker = SpacePicker(DirectedSpace(director) { [orchestrator] in orchestrator.currentTrack })
            picker.isPatient = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
            new.tune = { [orchestrator] isOn in await orchestrator.audioDirector.hearRoom(isOn) }
            new.mayHear = { [orchestrator] in orchestrator.currentTrack?.provider.service.terms.filming != false }
            (space, self.picker, session) = (director, picker, new)
            await new.open()
        }
        .onChange(of: session?.step) { _, step in
            guard let step else { return }
            // Nobody touches a phone they're dancing in front of.
            UIApplication.shared.isIdleTimerDisabled = step.usesCamera
            if step == .finding, orchestrator.state == .idle || orchestrator.state == .paused { orchestrator.send(.togglePlayPause) }
            // At zero they lift off.
            (picker?.scenery as? DirectedSpace)?.isOn = step == .dancing
            if step == .dancing, picker?.choice?.isRoom != true { knowsSpace = true }
            if step == .over { dismiss() }
        }
        .onChange(of: phase) { _, phase in
            guard phase == .background, let session, session.step.usesCamera else { return }
            Task { await BackgroundTaskGuard.run(named: "Dance") { await session.stop() } }
        }
        .onChange(of: isListening, initial: true) { _, isOn in orchestrator.audioDirector.watchSound(.dance, isOn: isOn) }
        .onDisappear {
            session?.leave()
            orchestrator.audioDirector.watchSound(.dance, isOn: false)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private static var source: any MotionSource {
        #if targetEnvironment(simulator) && DEBUG
        ScriptedMotionSource()
        #else
        CameraMotionSource()
        #endif
    }

    private static var permission: CameraPermission {
        #if targetEnvironment(simulator) && DEBUG
        CameraPermission(current: { .allowed }, ask: { true })
        #else
        .live
        #endif
    }

    private var isListening: Bool {
        session?.step.usesCamera == true && orchestrator.state == .playing && orchestrator.currentTrack?.provider.service.hasOwnPlayer == false
    }

    @ViewBuilder
    private func scene(_ session: DanceSession, _ layout: StageLayout, _ geo: GeometryProxy) -> some View {
        switch session.step {
        case .intro:
            DanceIntro(orchestrator: orchestrator, layout: layout) { Task { await session.begin() } } close: { session.leave() }
                .padding(balance)
                .transition(.opacity)
        case .blocked(let access):
            DanceBlocked(access: access) { session.leave() }
                .transition(.opacity)
        case .finished(let film):
            DanceFinish(clip: film, layout: layout, silence: silence, hush: hush) { Task { await session.again() } } close: { session.leave() }
                .padding(balance)
                .transition(.opacity)
        case .finding, .counting, .dancing, .developing, .over:
            stage(session, layout, geo).transition(.opacity)
        }
    }

    /// Why the video has no sound, when that's nobody's mistake.
    private var silence: String? {
        orchestrator.currentTrack.flatMap { $0.provider.service.terms.filming ? nil : "\($0.provider.displayName) songs can’t be in a video. Add one where you post it." }
    }

    /// Two songs at once would be noise.
    private func hush(_ isOn: Bool) {
        if isOn, orchestrator.state == .playing {
            isHushed = true
            orchestrator.send(.togglePlayPause)
        } else if !isOn, isHushed {
            isHushed = false
            if orchestrator.state == .paused { orchestrator.send(.togglePlayPause) }
        }
    }

    /// Half-folded on a table, the upper half is the mirror and the lower half a dance floor.
    /// It's one stage in every posture, so folding the phone doesn't interrupt anybody.
    private func stage(_ session: DanceSession, _ layout: StageLayout, _ geo: GeometryProxy) -> some View {
        let safe = geo.safeAreaInsets, width = geo.size.width + safe.leading + safe.trailing
        let isTabletop = layout.mode == .tabletop
        let hinge = safe.leading + layout.primary.width
        let fold = layout.mode == .book ? hinge ... hinge + layout.gap : nil
        let margins = EdgeInsets(top: safe.top, leading: safe.leading, bottom: isTabletop ? 0 : safe.bottom, trailing: safe.trailing)
        return VStack(spacing: layout.gap) {
            DanceStage(session: session, orchestrator: orchestrator, safe: margins,
                       fold: fold.map { $0.lowerBound / width ... $0.upperBound / width }, space: space)
                .overlay { names(session, margins, fold) }
                .overlay(alignment: .bottom) { if !isTabletop { choices(session, below: safe.bottom + 6, beside: fold) } }
                .frame(height: isTabletop ? safe.top + layout.primary.height : nil)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if let picker, session.step == .dancing {
                        SpaceButton(picker: picker)
                            .frame(maxWidth: !isTabletop && session.isFilming && width < 430 ? 124 : nil, alignment: .trailing)
                            .padding(.top, margins.top + 8)
                            .padding(.trailing, margins.trailing + 18)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .top) {
                    // Above everybody's head. Mai and your feet need the floor.
                    if !isTabletop {
                        DanceControls(session: session, isNew: isNew)
                            .padding(.horizontal, 76)
                            .padding(.top, safe.top + 8)
                    }
                }
            if isTabletop {
                Group {
                    if let picker { SpaceGround(session: session, picker: picker, hue: orchestrator.vibe.primaryHue) }
                    else { DanceLight(session: session, hue: orchestrator.vibe.primaryHue) }
                }
                .overlay { DanceControls(session: session, isNew: isNew).padding(.horizontal, 24) }
                .overlay(alignment: .bottom) { choices(session, below: safe.bottom + 14, beside: nil) }
            }
        }
        .contentShape(Rectangle())
        .gesture(swipe(width), isEnabled: session.step == .dancing && picker != nil)
        .onTapGesture { if session.step == .dancing { picker?.peek() } }
        .onChange(of: isSwiping) { _, isOn in if !isOn { picker?.release(speed: 0) } }
        .ignoresSafeArea()
    }

    // MARK: - Choosing a world

    /// Nobody has seen their room turn into space yet, and it's about to.
    private var isNew: Bool { !knowsSpace && picker != nil && picker?.choice?.isRoom != true }

    /// One world for a bit more than half of the screen, wherever the finger is.
    private func swipe(_ width: CGFloat) -> some Gesture {
        let world = min(width, 520) * SpaceChoices.reach, slack: CGFloat = 14
        func way(_ x: CGFloat) -> Double { -(x > 0 ? max(0, x - slack) : min(0, x + slack)) / world }
        return DragGesture(minimumDistance: slack)
            .updating($isSwiping) { _, isOn, _ in isOn = true }
            .onChanged { drag in
                guard let picker, !picker.isRolling else { return }
                if !picker.flight.isHeld {
                    guard abs(drag.translation.width) >= abs(drag.translation.height) else { return }
                    picker.grab()
                }
                picker.drag(to: way(drag.translation.width))
            }
            .onEnded { picker?.release(speed: -$0.velocity.width / world) }
    }

    /// This is also what keeps the picker going, once for every frame.
    @ViewBuilder
    private func names(_ session: DanceSession, _ safe: EdgeInsets, _ fold: ClosedRange<CGFloat>?) -> some View {
        if let picker {
            GeometryReader { geo in
                TimelineView(.animation(minimumInterval: session.pace, paused: phase != .active || !session.step.usesCamera)) { _ in
                    let now = CACurrentMediaTime()
                    let floor = session.floor, dancer = floor.dancer, isHere = session.step == .dancing && dancer.isHere
                    let _ = picker.tick(at: now, body: isHere ? floor.body : nil, twist: dancer.twist, isLeading: floor.lead != nil, dancerID: floor.dancerID)
                    // Most of the time there's none.
                    if !picker.signs.all.isEmpty {
                        let face = isHere ? face(of: dancer, session, geo.size) : nil
                        SpaceNames(picker: picker, time: now, room: sky(geo.size, safe, fold, face), face: face)
                    }
                }
            }
        }
    }

    /// Clear of the buttons at the top, Juju's feet, and the fold.
    private func sky(_ size: CGSize, _ safe: EdgeInsets, _ fold: ClosedRange<CGFloat>?, _ face: CGRect?) -> CGRect {
        // On the closed Duo only the camera takes up room at the side, and names begin below it.
        var left = safe.leading + balance.leading + 18, right = size.width - safe.trailing - balance.trailing - 18
        if let fold { if (face?.midX ?? 0) < fold.lowerBound { right = fold.lowerBound - 18 } else { left = fold.upperBound + 18 } }
        let top = max(safe.top + (size.height < 500 ? 12 : 58), balance.leading + balance.trailing < 0 ? 76 : 0)
        return CGRect(x: left, y: top, width: max(120, right - left), height: max(80, size.height - safe.bottom - (size.height < 500 ? 96 : 178) - top))
    }

    private func face(of dancer: Dancer, _ session: DanceSession, _ size: CGSize) -> CGRect {
        let whole = DanceFrame(picture: session.aspect, view: Float(size.width / max(1, size.height))), scale = size.height / CGFloat(whole.height), half = CGFloat(dancer.headSize)
        return CGRect(x: (CGFloat(dancer.head.x - whole.left) - half * 0.85) * scale, y: (CGFloat(whole.top - dancer.head.y) - half * 1.15) * scale, width: half * 1.7 * scale, height: half * 2.1 * scale)
    }

    @ViewBuilder
    private func choices(_ session: DanceSession, below: CGFloat, beside fold: ClosedRange<CGFloat>?) -> some View {
        if let picker, session.step == .dancing {
            let floor = session.floor
            SpaceChoices(picker: picker, side: floor.spot.x > (floor.frame.left + floor.frame.right) / 2 ? .leading : .trailing)
                // With a fold down the middle, the whole row is on one side of it.
                .padding(.leading, fold?.upperBound ?? 0)
                .padding(.bottom, below)
                .transition(.opacity)
        }
    }
}

extension DanceSession.Step {
    var usesCamera: Bool {
        switch self {
        case .finding, .counting, .dancing: true
        default: false
        }
    }
}

/// Whether to film the dance, and what to do before it starts. The button turns into
/// the sign that says it's filming.
private struct DanceControls: View {
    @Bindable var session: DanceSession
    /// It's about to be the first time.
    var isNew = false

    var body: some View {
        VStack(spacing: 18) {
            switch session.step {
            case .finding, .counting: film
            case .dancing: if session.isFilming { filming }
            case .developing:
                ProgressView().tint(.white).controlSize(.large)
                    .accessibilityLabel("Finishing your video")
            default: EmptyView()
            }
            if session.step == .finding {
                Text(hint)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 10)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: session.hint)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            if isNew, session.step.usesCamera, session.step != .dancing {
                Text("Your room turns into space, and the picture never leaves this iPhone.")
                    .font(.system(.headline, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 8)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var hint: String {
        switch session.hint {
        case .come: "Step back so I can see you"
        case .back: "A little further back"
        case .dark: "A little more light, please"
        case .ready: "There you are!"
        }
    }

    private var film: some View {
        Button { session.wantFilm(!session.wantsFilm) } label: {
            sign(session.wantsFilm ? "Making a video" : "Make a video")
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(depth: 0.95))
        .glassEffect(session.wantsFilm ? .regular.tint(.red).interactive() : .regular.interactive(), in: .capsule)
        .sensoryFeedback(.selection, trigger: session.wantsFilm)
        .accessibilityLabel("Make a video")
        .accessibilityHint("Films the two of you\(session.mayHear() ? ", with the sound in the room" : ""). Nothing is kept unless you save it.")
        .accessibilityAddTraits(session.wantsFilm ? [.isToggle, .isSelected] : .isToggle)
    }

    private var filming: some View {
        // Solid, because glass would turn the red into pink.
        sign("Filming")
            .background(.red, in: .capsule)
            .accessibilityElement(children: .combine)
    }

    private func sign(_ text: String) -> some View {
        HStack(spacing: 8) {
            Circle()
                .strokeBorder(.white, lineWidth: 2)
                .background { Circle().fill(.white).opacity(session.wantsFilm ? 1 : 0).padding(3.5) }
                .frame(width: 15, height: 15)
            Text(text).font(.system(.subheadline, design: .rounded, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .animation(.easeOut(duration: 0.15), value: session.wantsFilm)
    }
}
