import simd

/// Where a dancer's own space sits in the picture. Lengths are in heights of the picture, y up.
struct EffectsPlace: Equatable, Sendable {
    /// The dancer's (0, 0), and how long one unit is. The floor is 0.52 units below.
    var origin: SIMD2<Float>, unit: Float

    /// Juju alone, in the square it's drawn in.
    static func alone(bird: Bool) -> EffectsPlace {
        let lens = lens(bird)
        return EffectsPlace(origin: SIMD2(0.5, 0.5 - sink(bird) * lens / 2), unit: lens / 2)
    }

    /// Juju in a room, on a spot of the dance floor.
    static func beside(_ spot: DanceSpot, bird: Bool) -> EffectsPlace {
        let side = spot.size / DanceSpot.share, lens = lens(bird)
        return EffectsPlace(origin: SIMD2(spot.x, spot.floor + side * (0.5 - DanceSpot.feet) - sink(bird) * lens * side / 2), unit: lens * side / 2)
    }

    /// A person, with their feet on the same floor. Their unit is shorter than their body,
    /// so that rings and dust are as big as Juju's.
    init(of dancer: Dancer) {
        let tall = max(0.2, dancer.head.y + dancer.headSize - dancer.floor)
        unit = tall * 0.40
        origin = SIMD2(dancer.centre, dancer.floor + 0.52 * unit)
    }

    init(origin: SIMD2<Float> = SIMD2(0.5, 0.5), unit: Float = 0.5) { (self.origin, self.unit) = (origin, unit) }

    /// The same camera as in Companion.h.
    private static func lens(_ bird: Bool) -> Float { (bird ? 1.185 : 1.15) * 0.932 }
    private static func sink(_ bird: Bool) -> Float { bird ? 0.053 : 0.026 }

    func point(_ q: SIMD3<Float>) -> SIMD2<Float> { origin + SIMD2(q.x, q.y) * (unit * 7.5 / (7.5 - q.z)) }
}

/// What the dance leaves behind. It remembers a handful of moments, and light, dust and
/// confetti follow from how old each of them is.
struct DanceEffects: Sendable {
    /// Alone on the main stage only the rare big moves count. Together everything does.
    enum Stage: Sendable { case alone, together }

    struct Trace: Equatable, Sendable {
        enum Kind: UInt32, Sendable {
            case takeOff, land, stomp, spin, helicopter, slide, drop, clap, wave, cheer, freeze, pose
            /// Confetti over the whole picture, once both cheer.
            case rain
        }
        enum Owner: UInt32, Sendable { case juju, person, everybody }

        var kind: Kind, owner = Owner.juju, genre: CompanionGenre
        /// On the clock of the effects, which stops while a dancer freezes.
        var born: Double, ended: Double? = nil
        /// The number of the dancer's moment, and when it was last heard of.
        var moment: Int? = nil, seen = 0.0
        var progress: Float = 0, strength: Float, side: Float = 1
        var from: SIMD3<Float>, to: SIMD3<Float>
        var place: EffectsPlace, seed: Int
        /// How bright it is, as opposed to how much it throws about.
        var light: Float = 1

        /// How long it takes to settle, once it's over.
        var settles: Double {
            switch kind {
            case .takeOff: 0.9
            case .land: 1.7
            case .stomp: 1.5
            case .spin, .slide: 1.2
            case .helicopter: 1.3
            case .drop: 2.6
            case .clap: 0.7
            case .wave: 0.9
            case .cheer: 4.6
            case .freeze: 0.9
            case .pose: 1
            case .rain: 5.2
            }
        }
        var isLasting: Bool { [.spin, .helicopter, .slide, .wave, .freeze].contains(kind) }
    }

    /// The light all of this throws on Juju's coat.
    struct Glow: Equatable, Sendable {
        var genre = CompanionGenre.unmarked
        /// Warm ground, a passing flash and the wind of the helicopter, 0 to 1.
        var warmth: Float = 0, flash: Float = 0, wind: Float = 0, clock = 0.0
        var isOn: Bool { warmth > 0.01 || flash > 0.01 || wind > 0.01 }
    }

    let stage: Stage
    private(set) var traces = [Trace]()
    private(set) var glow = Glow()
    /// How hot the floor is under each dancer.
    private(set) var heat = SIMD2<Float>.zero
    private(set) var clock = 0.0
    private(set) var trunk = TrunkTrail()

    private var latest: Int?, seeds = 0, rate = 1.0
    private var flashed = -10.0, shone = -10.0, now = 0.0, isGentle = false
    private var cheered: Double?, answered: Double?, rained = -10.0
    static let limit = 9
    /// Big light never comes back faster than this. Three a second is where it gets dangerous.
    static let pause = 0.42

    init(_ stage: Stage) { self.stage = stage }

    var isIdle: Bool { traces.isEmpty && heat.max() < 0.02 && trunk.isEmpty && !glow.isOn }

    /// Once for every frame, with what the dancer is doing in it.
    mutating func advance(_ moment: DanceMoment?, heat target: Float, genre: CompanionGenre, scene: CompanionScene, place: EffectsPlace,
                          shape: TrunkShape = .none, person: Float = 0, isGentle: Bool = false, dt: Double) {
        // The light stops when the dancer does, and picks up where it was.
        let holds = moment?.kind == .freeze && !isGentle
        rate += ((holds ? 0.02 : 1) - rate) * (1 - exp(-dt * (holds ? 16 : 7)))
        clock += dt * rate
        now += dt
        self.isGentle = isGentle
        traces.removeAll { trace in
            if trace.isLasting, trace.ended == nil { return false }
            return clock - (trace.ended ?? trace.born) > trace.settles
        }
        follow(moment, genre: genre, place: place, isGentle: isGentle)

        let calm: Float = stage == .alone ? 0 : (isGentle ? 0.28 : 1)
        let goal = SIMD2(target, person) * calm
        // Quick to warm up and slow to cool down.
        for i in 0..<2 { heat[i] += (goal[i] - heat[i]) * Float(1 - exp(-dt * (goal[i] > heat[i] ? 1.6 : 0.55))) }
        if goal == .zero, heat.max() < 0.02 { heat = .zero }

        let flight = traces.last { $0.kind == .helicopter }
        let lifts = flight.map { DancePose.ramp($0.progress, 0.08, 0.34) * ($0.ended == nil ? DancePose.ramp($0.progress, 1, 0.9) : 0) * $0.strength } ?? 0
        (glow.genre, glow.clock) = (genre, clock)
        glow.warmth = heat.x * 0.9
        glow.flash *= Float(exp(-dt * 5.5))
        if glow.flash < 0.01 { glow.flash = 0 }
        glow.wind += (lifts - glow.wind) * Float(1 - exp(-dt * 9))
        if glow.wind < 0.005, lifts == 0 { glow.wind = 0 }
        let reaches = scene.trunk.z > 0.35 && !isGentle && (flight?.ended == nil && flight != nil || stage == .together && [.wave, .cheer].contains(moment?.kind))
        trunk.advance(reaches ? shape.tip(of: scene) : nil, scene: scene, flight: flight, at: clock)
    }

    /// A landing interrupts a longer moment for a blink, which then goes on under its old number.
    private mutating func follow(_ moment: DanceMoment?, genre: CompanionGenre, place: EffectsPlace, isGentle: Bool) {
        for i in traces.indices where traces[i].moment != nil && traces[i].moment != moment?.id && traces[i].isLasting && traces[i].ended == nil {
            if clock - traces[i].seen > Self.blink || rate < 0.5 && moment?.kind != .freeze { traces[i].ended = traces[i].seen }
        }
        guard let moment else { return }
        if let i = traces.lastIndex(where: { $0.moment == moment.id }) {
            (traces[i].progress, traces[i].to, traces[i].seen) = (moment.progress, moment.place, clock)
            if moment.kind == .helicopter || moment.kind == .spin { traces[i].place = place }
            return
        }
        guard moment.id != latest else { return }
        latest = moment.id
        guard let kind = Trace.Kind(rawValue: moment.kind.rawValue), let strength = welcome(moment, isGentle: isGentle) else { return }
        flash(isGentle ? 0.5 * strength : strength, for: kind)
        guard !isGentle else { return }
        add(Trace(kind: kind, genre: genre, born: clock - Double(moment.age) * rate, moment: moment.id, seen: clock, progress: moment.progress,
                  strength: strength, side: moment.side, from: moment.place, to: moment.place, place: place, seed: 0))
    }
    private static let blink = 0.2

    /// How much light a moment gets, nil when it's none of our business.
    private func welcome(_ moment: DanceMoment, isGentle: Bool) -> Float? {
        guard stage == .alone else { return min(1, max(0.15, moment.strength)) }
        switch moment.kind {
        case .helicopter, .spin, .drop: return 0.62 * moment.strength
        case .land: return moment.strength > 0.45 ? 0.55 * moment.strength : nil
        case .stomp: return 0.6 * moment.strength
        case .takeOff, .slide, .clap, .wave, .cheer, .freeze, .pose: return nil
        }
    }

    mutating func add(_ trace: Trace) {
        seeds += 1
        var trace = trace
        trace.seed = seeds % 997
        // One big light at a time, from either dancer. What follows too soon only raises dust.
        if [.takeOff, .land, .stomp, .clap].contains(trace.kind) {
            if now - shone < Self.pause { trace.light = 0.1 } else if trace.kind != .takeOff { shone = now }
        }
        if traces.count >= Self.limit, let oldest = traces.indices.filter({ !traces[$0].isLasting || traces[$0].ended != nil }).min(by: { traces[$0].born < traces[$1].born }) {
            traces.remove(at: oldest)
        }
        traces.append(trace)
    }

    /// Light on the coat that comes and goes. Two in a row melt into one.
    private mutating func flash(_ strength: Float, for kind: Trace.Kind) {
        let bright: Float = switch kind {
        case .drop: 0.8
        case .land, .stomp: 0.55
        case .clap, .cheer: 0.45
        case .pose: 0.4
        default: 0
        }
        guard bright > 0, now - flashed > Self.pause else { return }
        flashed = now
        glow.flash = max(glow.flash, bright * strength)
    }

    // MARK: - The person

    /// What the person did, as far as it earns some light. When both cheer, it rains confetti.
    mutating func see(_ events: [DancerLight.Event], of dancer: Dancer, juju moment: DanceMoment?, genre: CompanionGenre) {
        guard stage == .together, !isGentle else { return }
        let place = EffectsPlace(of: dancer)
        for event in events {
            switch event {
            case .land(let strength):
                add(theirs(.land, strength, at: SIMD3(0, -0.52, 0), genre, place))
            case .clap(let hands, let strength):
                let q = (hands - place.origin) / place.unit
                add(theirs(.clap, 0.55 + 0.45 * strength, at: SIMD3(q.x, q.y, 0), genre, place))
            case .cheer: cheered = clock
            }
        }
        // They needn't start on the same beat to have cheered together.
        if moment?.kind == .cheer { answered = clock }
        if let cheered, let answered, abs(cheered - answered) < 1.4, max(cheered, answered) == clock, clock - rained > 7 {
            rained = clock
            var rain = theirs(.rain, 1, at: .zero, genre, place)
            rain.owner = .everybody
            add(rain)
        }
    }

    mutating func spin(_ side: Float, of dancer: Dancer, genre: CompanionGenre) {
        guard !isGentle else { return }
        var turn = theirs(.spin, 0.9, at: SIMD3(0, -0.52, 0), genre, EffectsPlace(of: dancer))
        turn.side = side
        // Nobody tells us when it's over. A turn takes about this long.
        turn.ended = clock + 0.7
        add(turn)
    }

    private func theirs(_ kind: Trace.Kind, _ strength: Float, at spot: SIMD3<Float>, _ genre: CompanionGenre, _ place: EffectsPlace) -> Trace {
        Trace(kind: kind, owner: .person, genre: genre, born: clock, strength: strength, from: spot, to: spot, place: place, seed: 0)
    }
}

/// Where the tip of the trunk has just been, and the disc it draws when it circles.
struct TrunkTrail: Equatable, Sendable {
    private(set) var points = [(at: SIMD3<Float>, time: Double)]()
    /// The wheel it drives: how fast, which way, and the angle of the tip.
    private(set) var wheel: (angle: Float, speed: Float, side: Float, width: Float)?
    static let lasts = 0.34

    var isEmpty: Bool { points.isEmpty && wheel == nil }

    static func == (a: Self, b: Self) -> Bool { a.points.last?.time == b.points.last?.time && a.points.count == b.points.count }

    mutating func advance(_ tip: SIMD3<Float>?, scene: CompanionScene, flight: DanceEffects.Trace?, at time: Double) {
        if let tip { points.append((tip, time)) }
        points.removeAll { time - $0.time > Self.lasts }
        guard let flight, flight.ended == nil, scene.move.y > 0.05 || scene.move.x > 0 else { wheel = nil; return }
        let whirl = scene.move.x > 0 ? DancePose.ramp(flight.progress, 0.05, 0.4) * DancePose.ramp(flight.progress, 1, 0.8) : min(1, abs(scene.trunk.w))
        guard whirl > 0.03 else { wheel = nil; return }
        // Chirp has no trunk to follow, so its wheel keeps its own time.
        let angle = scene.move.x > 0 ? Float((time * 13).truncatingRemainder(dividingBy: 2 * .pi)) * flight.side : atan2(scene.trunk.x, -scene.trunk.y)
        wheel = (angle, whirl, scene.trunk.w < 0 ? -1 : (scene.trunk.w > 0 ? 1 : flight.side), 0.25 + 0.75 * flight.strength)
    }
}

extension CompanionGenre {
    /// The light it throws on a coat. Reds lean towards amber, because big red flashes are off limits.
    var light: SIMD3<Float> {
        switch self {
        case .unmarked: SIMD3(1, 0.80, 0.56)
        case .jazz: SIMD3(1, 0.70, 0.26)
        case .hipHop: SIMD3(1, 0.46, 0.14)
        case .rap: SIMD3(0.80, 0.36, 1)
        case .classical: SIMD3(1, 0.76, 0.32)
        case .electronic: SIMD3(0.24, 0.80, 1)
        case .rock: SIMD3(1, 0.52, 0.12)
        case .pop: SIMD3(1, 0.40, 0.78)
        case .ambient: SIMD3(0.34, 1, 0.72)
        case .soul: SIMD3(1, 0.62, 0.50)
        case .folk: SIMD3(1, 0.80, 0.30)
        case .percussion: SIMD3(1, 0.70, 0.16)
        }
    }
}
