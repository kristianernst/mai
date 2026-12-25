import simd

/// Watches the dancers, keeps the beat, and decides
/// how Mai answers and where Mai stands. It has no clock, camera or screen of its own.
struct DanceFloor: Sendable {
    private(set) var partner = DancePartner()
    private(set) var spot = DanceSpot()
    private(set) var clock = BeatClock()
    /// Whether the dance is on. Before that Mai only watches and bobs along.
    var isOn = false
    var frame = DanceFrame()
    private(set) var dancer = Dancer()
    private(set) var people = [Dancer]()
    private var focus = DanceFocus()
    var dancerID: Int? { focus.id }
    /// What they're leading, whether or not Mai has got around to it.
    private(set) var lead: DanceLead?
    /// Where their joints are right now, nil when nobody's there.
    private(set) var body: BodyPose?
    /// When somebody was last in the picture.
    private(set) var seen: Double?

    /// Only synchronous rehearsals need a local reader. The live session sends
    /// observations already processed on its own task.
    private var rehearsal: DanceGroup?
    private var lastSample: Double?
    private var now = 0.0, last: Double?
    private var busy = 0.0, reply: DancePartner.Reply?, replied = -10.0, cheered = -30.0
    /// The step Mai is in, run here as well to know when it's back on the floor.
    private var player: StepPlayer?, turns: DanceTurns
    /// The dancer without their every step, for finding a place next to them.
    private var usual: Dancer?, footing: Float = 0
    private var moved = 0.0, invited = 0.0, invitations = 0
    private var spins = [Double](), frozen: Double?
    private var jumpOnLanding: DanceCue?
    /// A bar is wider than Juju. Next to an edge the limbo happens this far over to the free side.
    private var aside: Float = 0
    private var hop: (from: DanceSpot, began: Double)?, side: Float = 1, settled = -10.0, crowded: Double?
    private var isPlaced = false

    /// How long Mai is in the air on the way to another spot, after asking to go.
    static let flight = (from: 0.07, to: 0.41)

    /// Another seed is another order of moves.
    init(isGentle: Bool = false, isBird: Bool = false, seed: UInt64 = 0x5EED) {
        partner.isGentle = isGentle
        turns = DanceTurns(isBird: isBird, isGentle: isGentle, seed: seed)
    }
    var isBird: Bool { turns.isBird }

    // MARK: - Watching

    mutating func see(_ sample: MotionSample, members: [DanceMember]? = nil) {
        guard lastSample.map({ sample.time > $0 }) ?? true else { return }
        lastSample = sample.time
        now = max(now, sample.time)
        if members == nil, rehearsal == nil { rehearsal = DanceGroup() }
        let group = members ?? rehearsal?.read(sample) ?? []
        let before = dancerID
        let chosen = focus.choose(group, at: sample.time, beats: clock.beats, free: isFree)
        if before != dancerID {
            usual = nil
            spins.removeAll()
            thaw()
        }
        people = group.map(\.dancer)
        dancer = chosen?.dancer ?? Dancer(time: sample.time)
        body = chosen?.body
        lead = chosen?.lead
        // Don't average opposite sways or dilute a small dancer with bystanders.
        let active = group.filter { !$0.isPassing && sample.time - $0.seen < 0.2 }
        if group.count > 1 || chosen?.isPassing == true {
            dancer.energy = active.map(\.dancer.energy).max() ?? 0
            dancer.isMoving = active.contains { $0.dancer.isMoving }
        }
        clock.feel(dancer.bounce, at: sample.time)
        let wasHere = !partner.isGone
        // A visible torso keeps the session alive while a new track settles,
        // including after the camera pauses or switches across the fold.
        if dancer.isHere || sample.bodies.contains(where: { ($0.torso ?? 0) > 0.04 }) { seen = sample.time }
        if dancer.isHere {
            if partner.isGone { partner.isGone = false }
            if !wasHere, isOn { say(.greet, for: 0.8) }
        } else if let seen, sample.time - seen > 0.4 {
            partner.isGone = true
        }
        // Lean where they're going to be by the time this is on screen.
        partner.sway = min(1.1, max(-1.1, dancer.sway + dancer.swaying * 0.055))
        partner.crouch = dancer.crouch
        partner.twist = dancer.twist
        partner.reach = dancer.reach
        guard isOn else { return }
        // One answer per group gesture. Don't freeze for one person while
        // another is still dancing, or lose a jump just because someone else led.
        let cues = group.flatMap(\.cues)
        if let jump = cues.filter({ $0.move == .jump }).max(by: { $0.strength < $1.strength }) {
            answer(jump)
        } else if let spin = cues.first(where: { $0.move == .spin }) {
            answer(spin)
        } else if let cue = chosen?.cues.first(where: { $0.move != .freeze || !dancer.isMoving }) {
            answer(cue)
        }
        if frozen != nil, group.count > 1, dancer.isMoving { thaw() }
        if dancer.energy > 0.10 || lead != nil { moved = now; invitations = 0 }
    }

    private mutating func answer(_ cue: DanceCue) {
        let lean: Float = dancer.sway < 0 ? -1 : 1
        if frozen != nil, cue.move != .freeze { thaw() }
        let isLed = lead != nil
        let canAnswer = isFree || (player?.isLed == false && !isInTheAir)
        switch cue.move {
        // Nobody gets up from leaning back without a jolt.
        case .jump where turns.lead?.kind == .lean: break
        case .jump where turns.lead == nil || cue.strength > 0.25:
            // A hop to make room for a neighbour shouldn't swallow their jump.
            if reply == .hop, isInTheAir { jumpOnLanding = cue }
            else { say(.jump, for: 0.42, strength: cue.strength, side: lean) }
        case .jump: break
        case .spin where turns.lead?.kind == .openTurn: break
        case .spin:
            spins = spins.filter { now - $0 < 7 } + [now]
            say(.spin, for: 0.7, side: lean)
        case .clap: if canAnswer { say(.clap, for: 0.15, strength: cue.strength) }
        case .wave: if canAnswer, reply != .wave || now - replied > 2.5 { say(.wave, for: 1.5, side: cue.side) }
        case .squat: if canAnswer { say(.low, for: 0.5) }
        case .armsUp: if canAnswer, now - cheered > 9 { say(.cheer, for: 0.5); cheered = now }
        case .freeze where !partner.isGentle && !isLed: frozen = now; partner.isFrozen = true
        case .freeze: break
        }
    }

    /// Mai puffs its pads on every number before the dance.
    mutating func nod() { say(.clap, for: 0.1) }

    /// Landing comes first. Mai can't change its mind up there.
    private var isInTheAir: Bool { player?.isInTheAir ?? (reply.map([.jump, .spin, .hop].contains) == true && now < busy) }
    private var isFree: Bool { now >= busy && player == nil }

    private mutating func say(_ reply: DancePartner.Reply, for seconds: Double, strength: Float = 1, side: Float = 1) {
        if isInTheAir { return }
        self.reply = reply
        replied = now
        busy = now + seconds
        player = reply.step.map { StepPlayer($0, beats: partner.beats, tempo: partner.tempo, side: side, isLed: reply.isFollowing) }
        partner.cue = DancePartner.Cue(id: (partner.cue?.id ?? 0) + 1, reply: reply, strength: strength, side: side)
    }

    private mutating func thaw() {
        frozen = nil
        partner.isFrozen = false
    }

    private mutating func say(_ call: DanceTurns.Call) {
        switch call {
        case .follow(let step, let side): say(.follow(step), for: 0.3, side: side)
        case .dance(let step, let side): say(.step(step), for: 0.3, side: side)
        case .yours: say(.invite, for: 2.2, side: dancer.centre < spot.x ? -1 : 1)
        case .bravo: say(.cheer, for: 1.1)
        }
    }

    // MARK: - Dancing

    /// Once for every frame on screen. `levels` is what the song sounds like right now.
    mutating func advance(to time: Double, levels: SIMD3<Float>?) {
        let dt = min(0.1, max(0, time - (last ?? time)))
        last = time
        now = time
        if let levels { clock.hear(levels, at: time) }
        partner.beats = clock.advance(to: time)
        partner.tempo = Float(clock.tempo)
        defer { partner.freestyle = isOn ? turns.freestyle : nil }
        partner.lead = turns.lead?.pace
        player?.advance(to: partner.beats, tempo: partner.tempo, pace: reply?.isFollowing == true ? partner.lead : nil, slowed: partner.isFrozen ? 0.08 : 1)
        if player?.isOver == true { player = nil }

        let energy = dancer.isHere ? dancer.energy : 0
        partner.energy = max(energy, isOn && time - moved < 3 && !partner.isGone ? 0.10 : 0.05)
        place(dt)
        let eyes = SIMD2(spot.x, spot.floor + spot.size * 0.55)
        // Half of Mai, pads and all, is two thirds of a unit wide.
        let unit = spot.size * DanceSpot.unit, room = SIMD2(spot.x - frame.left, frame.right - spot.x) / unit - 0.66
        partner.room = simd_clamp(room, SIMD2(repeating: 0.04), SIMD2(repeating: 0.3))
        let over = player?.step == .limbo ? player!.pose(bird: isBird, style: .unmarked).bar.makesRoom : 0, free = 0.9 * (partner.room.y - partner.room.x)
        aside += (min(0.14, max(-0.14, free)) * over - aside) * Float(1 - exp(-dt * 24))
        partner.gaze = simd_clamp((dancer.head - eyes) / 0.3, SIMD2(repeating: -1), SIMD2(repeating: 1))
        if partner.isGone { partner.gaze = .zero }
        guard isOn else { moved = time; return }

        if let jump = jumpOnLanding, !isInTheAir {
            jumpOnLanding = nil
            if dancer.isHere, now - jump.time < 0.5 { answer(jump) }
        }
        if let began = frozen, time - began > 2.8 || lead != nil || energy > 0.5 && time - began > 0.6 && dancer.isMoving { thaw() }
        if !partner.isGone { encourage(time, energy: energy) }
        if spins.count >= 3, now >= busy {
            spins = []
            if !partner.isGentle { say(.dizzy, for: 1.9) }
        }
        guard !partner.isGone, frozen == nil, time - moved < 2.6 else { return turns.rest() }
        // Whoever has just walked in isn't sliding.
        let hasArrived = reply != .greet || time - replied > 2
        if let call = turns.next(time, beats: partner.beats, lead: hasArrived ? lead : nil, energy: energy, isFree: isFree, isInTheAir: isInTheAir,
                                 isWith: reply?.isFollowing == true && player != nil, dt: dt) { say(call) }
    }

    /// Standing around for a while earns a small invitation, then fewer and fewer.
    private mutating func encourage(_ time: Double, energy: Float) {
        let wait = 2.6 + Double(invitations) * 5
        guard time - moved > 2.6, time - max(moved, invited) > wait, now >= busy, invitations < 5 else { return }
        thaw()
        invitations += 1
        invited = time
        say(.invite, for: 2.2, side: dancer.centre < spot.x ? -1 : 1)
    }

    // MARK: - Finding a place

    /// Mai's place at this moment, halfway through a hop as well.
    var standing: DanceSpot {
        var place = moving
        place.x += aside * place.size * DanceSpot.unit
        return place
    }

    private var moving: DanceSpot {
        guard let hop else { return spot }
        if partner.isGentle { return now - hop.began < Self.fade / 2 ? hop.from : spot }
        let u = Float(min(1, max(0, (now - hop.began - Self.flight.from) / (Self.flight.to - Self.flight.from))))
        let k = u * u * (3 - 2 * u)
        return DanceSpot(x: hop.from.x + (spot.x - hop.from.x) * k, floor: hop.from.floor + (spot.floor - hop.from.floor) * k,
                         size: hop.from.size + (spot.size - hop.from.size) * k)
    }

    /// With Reduce Motion Mai fades over to the next spot, and hops there otherwise.
    var presence: Double {
        guard partner.isGentle, let hop else { return 1 }
        return min(1, abs(1 - 2 * (now - hop.began) / Self.fade))
    }
    private static let fade = 0.7

    private mutating func place(_ dt: Double) {
        if let hop, now - hop.began > (partner.isGentle ? Self.fade : Self.flight.to) { self.hop = nil }
        guard dancer.isHere, hop == nil else { return }
        var usual = usual ?? dancer
        let k = Float(1 - exp(-dt / 1.1))
        usual.centre += (dancer.centre - usual.centre) * k
        usual.head.x += (dancer.head.x - usual.head.x) * k
        // A head that goes down counts at once. It may well go there again.
        usual.head.y += (dancer.head.y - usual.head.y) * (dancer.head.y < usual.head.y ? Float(1 - exp(-dt * 12)) : k)
        usual.floor += (dancer.floor - usual.floor) * k
        usual.width += (dancer.width - usual.width) * k
        usual.headSize = dancer.headSize
        // Feet at the edge of the picture come and go. Mai shouldn't.
        footing = isPlaced ? footing + ((dancer.seesFeet ? 1 : 0) - footing) * k : (dancer.seesFeet ? 1 : 0)
        usual.seesFeet = footing > (usual.seesFeet ? 0.25 : 0.75)
        // Stay clear of the whole stretch they dance across, not only of where they are now.
        usual.span = min(0.25 * frame.width, max(usual.span * Float(exp(-dt / 2.5)), abs(dancer.centre - usual.centre)))
        self.usual = usual
        let coversFace = people.contains(where: spot.covers)
        let inTheWay = isPlaced && (coversFace || people.count > 1 && !spot.fits(in: frame))
        crowded = inTheWay ? crowded ?? now : nil
        let isUrgent = crowded.map { now - $0 > 0.05 } ?? false

        // Only change sides when the other one is clearly better. Before getting pushed
        // into a corner, cross over to where they are heading away from.
        let centre = isUrgent ? dancer.centre : usual.centre, room = SIMD2(centre - frame.left, frame.right - centre)
        let better: Float = room.x > room.y ? -1 : 1
        if better != side, room.max() - room.min() > frame.width * 0.16 { side = better }
        var goal = DanceSpot.beside(usual, in: frame, side: side, roomy: isUrgent, current: isPlaced ? spot : nil)
        if isUrgent, !goal.isBeside(dancer) {
            let other = DanceSpot.beside(usual, in: frame, side: -side, roomy: true, current: spot)
            if other.isBeside(dancer) { (goal, side) = (other, -side) }
        }
        goal = goal.avoidingFaces(of: people, in: frame, current: isPlaced ? spot : nil)
        guard isPlaced else {
            (spot, isPlaced, settled) = (goal, true, now)
            return
        }
        let away = max(abs(goal.x - spot.x) / 0.55, abs(goal.floor - spot.floor) / 0.35, abs(goal.size - spot.size) / 0.35) / spot.size
        // Someone who's still on their way isn't there yet. And never hop to a place
        // that's just as bad.
        let hasArrived = abs(usual.centre - dancer.centre) < 0.4 * dancer.width && goal.isBeside(dancer) == goal.isBeside(usual)
        guard goal != spot, coversFace || !isUrgent || goal.fits(in: frame) else { return }
        guard isUrgent ? !isInTheAir && (!people.contains(where: goal.covers) || now - settled > 2.5) : away > 1 && hasArrived && now - settled > 3 && isFree && !partner.isFrozen else { return }
        hop = (spot, now)
        if !partner.isGentle, !isInTheAir { say(.hop, for: Self.flight.to, side: goal.x < spot.x ? -1 : 1) }
        (spot, settled) = (goal, now)
    }
}
