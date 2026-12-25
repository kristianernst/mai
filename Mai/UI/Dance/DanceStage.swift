import SwiftUI

/// The mirror with Mai in it.
struct DanceStage: View {
    let session: DanceSession
    let orchestrator: MaiOrchestrator
    var safe = EdgeInsets()
    var fold: ClosedRange<CGFloat>?
    /// Which world the song belongs in. Without one they dance in the room.
    var space: SpaceDirector?

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mai.companion") private var savedLook = Data()
    @State private var motion = CompanionMotion()
    @State private var studio = Studio()

    /// Dances the same steps for the light and the film.
    @MainActor
    private final class Studio {
        var rig = CompanionRig(), effects = DanceEffects(.together), person = DancerLight()
        let canvas = EffectsCanvas(), space = SpaceStage()
        weak var film: DanceFilm?
        var filmsSpace = false
        private var last = 0.0, turned: Int?, dancerID: Int?
        private(set) var night: Float = 0.25

        /// Everything there is to see besides Mai and the room, for one frame.
        func light(_ session: DanceSession, _ frame: CompanionFrame, _ look: CompanionLook, shape: TrunkShape) -> (scene: CompanionScene, picture: EffectsPicture) {
            let scene = rig.step(frame, look: look, in: space.around), floor = session.floor, partner = floor.partner, now = CACurrentMediaTime()
            let bird = look.character == .chirp, place = EffectsPlace.beside(floor.standing, bird: bird), isOn = session.step == .dancing
            let dt = min(1.0 / 15, max(0, now - last))
            last = now
            if dancerID != floor.dancerID { (dancerID, person) = (floor.dancerID, DancerLight()) }
            let events = person.see(floor.body, at: floor.dancer.time)
            if isOn {
                effects.see(events, of: floor.dancer, juju: rig.moment, genre: frame.genre)
                if let cue = partner.cue, cue.id != turned {
                    turned = cue.id
                    if cue.reply == .spin { effects.spin(cue.side, of: floor.dancer, genre: frame.genre) }
                }
            }
            effects.advance(isOn ? rig.moment : nil, heat: isOn ? rig.heat : 0, genre: frame.genre, scene: scene, place: place, shape: shape,
                            person: isOn && !partner.isGone ? partner.energy : 0, isGentle: partner.isGentle, dt: dt)
            night += ((session.isDark ? 1 : 0.25) - night) * Float(1 - exp(-dt * 3))
            var picture = EffectsPicture(effects, genre: frame.genre, juju: place, scene: scene)
            (picture.beats, picture.night, picture.presence) = (partner.beats, night, Float(floor.presence))
            if isOn, floor.body != nil {
                picture.person = .init(floor.dancer, person, time: space.time ?? now - EffectsPicture.Person.mirror, isGentle: partner.isGentle)
            }
            return (scene, picture)
        }
    }

    var body: some View {
        let look = (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook()
        GeometryReader { geo in
            let size = geo.size, view = Float(size.width / max(1, size.height))
            let whole = DanceFrame(picture: session.aspect, view: view)
            ZStack {
                Mirror(view: session.source.picture)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel("Camera")
                    .accessibilityValue(session.isAlone ? "Nobody in sight" : session.dancerCount == 1 ? "Juju sees you" : "Juju sees \(session.dancerCount) dancers")
                // Mai steps in once there's someone to stand next to.
                TimelineView(.animation(minimumInterval: session.pace, paused: phase != .active)) { _ in
                    mai(look, whole, size, view)
                }
                .opacity(session.step == .finding && session.isAlone ? 0 : 1)
                .animation(.easeOut(duration: 0.3), value: session.isAlone)
                if case .counting(let number) = session.step { count(number, size) }
            }
            .overlay(alignment: .topLeading) {
                RoundAction(symbol: "xmark", label: "Stop dancing") { Task { await session.stop() } }
                    .foregroundStyle(.white)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .padding(.top, safe.top + 8)
                    .padding(.leading, safe.leading + 18)
            }
            .environment(\.colorScheme, .dark)
            .onChange(of: DanceFrame(picture: session.aspect, view: view, fold: fold.map { Float($0.lowerBound) ... Float($0.upperBound) },
                                     floor: Float(safe.bottom / max(1, size.height))), initial: true) { _, frame in
                session.show(frame)
            }
            .task(id: size) {
                session.makeFilm = {
                    guard let renderer = await CompanionBody.renderer else { return nil }
                    let isInSpace = space != nil && studio.space.time != nil
                    let film = await DanceFilm.make(view: view, renderer: renderer, isInSpace: isInSpace, hears: session.hears)
                    studio.filmsSpace = isInSpace
                    studio.film = film
                    return film
                }
            }
        }
        .background(.black)
        .onDisappear { studio.space.close() }
    }

    private func mai(_ look: CompanionLook, _ whole: DanceFrame, _ size: CGSize, _ view: Float) -> some View {
        let partner = session.tick(levels: orchestrator.audioDirector.visualizerLevels)
        let spot = session.floor.standing, goal = session.floor.spot
        let scale = size.height / CGFloat(whole.height)
        let pose = CompanionMotion.Pose(state: .playing, energy: orchestrator.vibe.energy, tint: orchestrator.vibe.primaryColor)
        motion.advance(to: .now, pose: pose, sound: 0)
        var frame = CompanionFrame(motion, tint: motion.tint, isDark: session.isDark, pose: pose)
        frame.genre = CompanionGenre(style: orchestrator.style)
        frame.partner = partner
        let (scene, light) = studio.light(session, frame, look, shape: studio.canvas.trunk)
        // The film draws the whole square, including the headroom for Juju's jumps.
        var filmed = spot
        filmed.size *= max(1, scene.space.margin)
        let shot = DanceFilm.Shot(scene: scene, spot: filmed, light: light), film = session.isFilming ? studio.film : nil
        film?.show(shot)
        // Drawn at the size of the next spot and scaled on the way there, so the surface is made once.
        let side = max(1, CGFloat(goal.size / DanceSpot.share) * scale)
        return ZStack {
            if space != nil { SpaceLayer(surface: studio.space.picture) }
            EffectsLayer(surface: studio.canvas.back)
            CompanionBody(look: look, motion: motion, side: side, tint: motion.tint, isDark: session.isDark, pose: pose)
                .companionMusic(style: orchestrator.style, selected: false)
                .dancing(with: partner, glow: light.glow)
                .inSpace(studio.space.around)
                .scaleEffect(CGFloat(spot.size / goal.size), anchor: UnitPoint(x: 0.5, y: 1 - CGFloat(DanceSpot.feet)))
                .opacity(session.floor.presence)
                .position(x: CGFloat(spot.x - whole.left) * scale,
                          y: CGFloat(whole.top - spot.floor) * scale - side * (0.5 - CGFloat(DanceSpot.feet)))
            EffectsLayer(surface: studio.canvas.front, frame: whole, picture: light, canvas: studio.canvas)
            if let space {
                let cue = cue(partner, spot, view, film: film.map { ($0, shot) })
                SpaceLayer(surface: studio.space.front) {
                    hear(partner, space)
                    studio.space.show(cue, space, from: session.source)
                }
            }
        }
    }

    private func cue(_ partner: DancePartner, _ spot: DanceSpot, _ view: Float, film: (DanceFilm, DanceFilm.Shot)?) -> SpaceStage.Cue {
        var cue = SpaceStage.Cue()
        // As wide as the film from the start, so nothing jumps when it begins. What's too much falls off the sides.
        cue.frame = DanceFrame(picture: session.aspect, view: session.wantsFilm ? DanceFilm.shape(for: view) : view)
        cue.juju = SIMD3(spot.x, spot.floor + spot.size / 2, spot.size)
        (cue.night, cue.isGentle) = (studio.night, partner.isGentle)
        cue.isOn = switch session.step {
        case .counting, .dancing: true
        default: false
        }
        cue.isDancing = session.step == .dancing
        cue.isFilming = session.isFilming
        // A film that started on the camera tap stays there, even if Space arrives late.
        cue.film = studio.filmsSpace ? film : nil
        return cue
    }

    private func hear(_ partner: DancePartner, _ space: SpaceDirector) {
        // The song goes on while Juju talks or thinks.
        space.hear(SpaceSong(orchestrator.currentTrack), levels: orchestrator.audioDirector.visualizerLevels, beats: partner.beats, tempo: Double(partner.tempo),
                   dance: partner.energy, at: CACurrentMediaTime(), isPlaying: orchestrator.state != .paused && orchestrator.state != .idle,
                   hasBeat: session.floor.clock.leader != .nobody)
    }

    private func count(_ number: Int, _ size: CGSize) -> some View {
        Text("\(number)")
            .font(.system(size: min(280, min(size.width, size.height) * 0.52), weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 24)
            .id(number)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 1.35).combined(with: .opacity), removal: .scale(scale: 0.7).combined(with: .opacity)))
            .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct Mirror: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        box.isUserInteractionEnabled = false
        return box
    }

    /// In a box of its own, so whichever stage is on screen has the picture.
    func updateUIView(_ box: UIView, context: Context) {
        box.isUserInteractionEnabled = false
        view.isUserInteractionEnabled = false
        guard view.superview !== box else { return }
        view.frame = box.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        box.addSubview(view)
    }
}

/// The lower half of a folded phone is the dance floor. On every beat a ring of light spreads
/// from your feet and one from Mai's, brighter the harder you both dance.
struct DanceLight: View {
    let session: DanceSession
    let hue: Double
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mai.companion") private var savedLook = Data()

    var body: some View {
        let look = (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook()
        let yours = Color(hue: hue, saturation: 0.72, brightness: 1), rgb = look.pads.rgb(SIMD3(0.4, 0.6, 1))
        let mine = Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
        TimelineView(.animation(minimumInterval: session.pace, paused: phase != .active)) { _ in
            // Read here, so the canvas has something new to draw in every frame.
            let floor = session.floor, partner = floor.partner, frame = floor.frame
            Canvas { context, size in
                func across(_ x: Float) -> CGFloat { CGFloat((x - frame.left) / max(0.01, frame.width)) * size.width }
                let energy = Double(partner.energy)
                light(context, size, at: across(floor.standing.x), mine, partner.beats, energy)
                if !partner.isGone { light(context, size, at: across(floor.dancer.centre), yours, partner.beats, energy) }
            }
        }
        .background(.black)
        .accessibilityHidden(true)
    }

    private func light(_ context: GraphicsContext, _ size: CGSize, at x: CGFloat, _ color: Color, _ beats: Double, _ energy: Double) {
        var context = context
        context.blendMode = .plusLighter
        // Lying flat on the table, seen from where you dance.
        context.translateBy(x: x, y: 0)
        context.scaleBy(x: 1, y: 0.62)
        func ring(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)) }
        let pool = size.width * 0.42
        context.fill(ring(pool), with: .radialGradient(Gradient(colors: [color.opacity(0.26 + 0.34 * energy), color.opacity(0)]),
                                                       center: .zero, startRadius: 0, endRadius: pool))
        guard !reduceMotion else { return }
        let since = beats - beats.rounded(.down), lasts = 3
        for beat in 0..<lasts {
            let age = (Double(beat) + since) / Double(lasts), fade = pow(1 - age, 1.7) * min(1, age * 14)
            let radius = size.width * (0.05 + (0.34 + 0.3 * energy) * (1 - pow(1 - age, 1.8)))
            context.stroke(ring(radius), with: .color(color.opacity(fade * (0.12 + 0.88 * energy))), lineWidth: 2 + (5 + 9 * energy) * (1 - age))
        }
    }
}
