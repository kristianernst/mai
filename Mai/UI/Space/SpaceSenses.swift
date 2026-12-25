import simd

/// The order in which worlds are loaded: one after the other, first the ones somebody is waiting for, and none twice.
struct SpaceLine: Sendable {
    private var waiting: [SpaceWorld], asked = Set<String>(), failed = [String: Int]()

    init(_ worlds: [SpaceWorld] = SpaceWorld.all) { waiting = worlds }

    /// Goes to the front, unless it has had its turn already.
    mutating func hurry(_ world: SpaceWorld) {
        guard !asked.contains(world.id), waiting.first?.id != world.id else { return }
        waiting.removeAll { $0.id == world.id }
        waiting.insert(world, at: 0)
    }

    mutating func next() -> SpaceWorld? {
        while !waiting.isEmpty {
            let world = waiting.removeFirst()
            if asked.insert(world.id).inserted { return world }
        }
        return nil
    }

    /// It didn't work. Once more when all the others are done, and three times at most.
    mutating func again(_ world: SpaceWorld) {
        failed[world.id, default: 0] += 1
        guard failed[world.id, default: 0] < 3 else { return }
        asked.remove(world.id)
        waiting.append(world)
    }
}

/// How much of the room may go. All of it once somebody is cut out, the upper part of it when only
/// their joints are known, and nothing while nobody knows where people are.
struct SpaceTrust: Sendable {
    private(set) var given: Float = 0
    private(set) var matted = -10.0
    private var goal: Float = 0

    mutating func see(isCutOut: Bool, bodies: Int, at time: Double) {
        if isCutOut { matted = time }
        goal = isCutOut ? 1 : bodies > 0 ? 0.66 : 0
    }

    /// `isLoaded` is false until there's a first world to show.
    mutating func advance(_ dt: Float, isLoaded: Bool = true) -> Float {
        guard isLoaded else { given = 0; return 0 }
        given = goal > given ? min(goal, given + dt / 0.9) : max(goal, given - dt / 0.7)
        return given
    }
}

/// How many times brighter than white the lights may be. Follows the screen without a jump.
struct SpaceGlow: Sendable {
    private(set) var headroom: Float = 1
    /// More than this only dazzles, right in front of a face.
    static let most: Float = 4

    /// `screen` is what it can do at its brightness right now.
    mutating func advance(_ screen: Float, isAllowed: Bool, _ dt: Float) {
        let goal = isAllowed ? min(Self.most, max(1, screen)) : 1
        headroom = goal > headroom ? min(goal, headroom + dt * 1.5) : max(goal, headroom - dt * 3)
    }
}

/// Where feet have just come down, for ripples and footprints.
struct SpaceSteps: Sendable {
    /// As `ground_live` wants them: place, seconds since, and how hard, below 0 for the left foot. The last one is
    /// the drop of the song, the others take turns.
    private(set) var all = [SIMD4<Float>](repeating: .zero, count: count)
    static let count = 6
    private var feet = [Foot(), Foot()], last: Double?, turn = 0, beat = 0.0, hasDropped = false

    private struct Foot { var at: SIMD2<Float>?, speed: Float = 0, peak: Float = 0 }

    /// Once for every picture of the camera.
    mutating func see(_ frame: SpaceFrame, beats: Double, at time: Double) {
        let dt = Float(min(0.2, max(0, time - (last ?? time)))), now = beats.rounded(.down), isNew = now != beat
        (last, beat) = (time, now)
        for i in all.indices where all[i].w != 0 {
            all[i].z += dt
            if all[i].z > 6 { all[i] = .zero }
        }
        guard frame.dancer.w > 0.5 else { feet = [Foot(), Foot()]; return }
        let places = [frame.feet.lowHalf, frame.feet.highHalf], floor = frame.veil.w
        if frame.mood.z > 0, !hasDropped { all[Self.count - 1] = SIMD4((places[0].x + places[1].x) / 2, floor, 0, 2) }
        hasDropped = frame.mood.z > 0
        guard dt > 0.001 else { return }
        for (i, place) in places.enumerated() {
            let before = feet[i].at ?? place
            feet[i].at = place
            feet[i].speed += (min(4, simd_distance(place, before) / dt) - feet[i].speed) * min(1, dt * 22)
            feet[i].peak = max(feet[i].peak, feet[i].speed)
            // It was on its way, and now it stands.
            guard feet[i].peak > 0.32, feet[i].speed < feet[i].peak * 0.45, place.y < floor + 0.10 else { continue }
            mark(SIMD2(place.x, floor), min(1, 0.2 + feet[i].peak * 0.45), isLeft: i == 0)
            feet[i].peak = 0
        }
        // Somebody who only sways still touches the floor on the beat, softly.
        let i = Int(now) & 1
        guard isNew, frame.mood.y > 0.05, places[i].y < floor + 0.05, !all.contains(where: { $0.w != 0 && $0.z < 0.18 }) else { return }
        mark(SIMD2(places[i].x, floor), 0.12 + 0.38 * frame.mood.y, isLeft: i == 0)
    }

    private mutating func mark(_ at: SIMD2<Float>, _ force: Float, isLeft: Bool) {
        all[turn] = SIMD4(at.x, at.y, 0, isLeft ? -force : force)
        turn = (turn + 1) % (Self.count - 1)
    }
}

/// Which moments the echoes have kept: one every half beat, twelve of them.
struct SpaceEchoes: Sendable {
    private var kept = [(at: Double, beat: Double, speed: Float)?](repeating: nil, count: SpaceBoards.echoes)
    private var half: Int?, slice = -1, feet: (SIMD4<Float>, Double)?, speed: Float = 0
    /// The fastest moment since the last copy, because good dancers stop exactly on the beat.
    private var peak: Float = 0

    /// The slice for a new copy, when it's time for one. `beats` only ever runs forwards, unlike those of the worlds.
    mutating func next(_ frame: SpaceFrame, beats: Double, at time: Double) -> Int? {
        if let (before, then) = feet, time - then > 0.02 {
            let d = frame.feet - before, moved = max(simd_length(d.lowHalf), simd_length(d.highHalf)) / Float(time - then)
            speed += (min(6, max(moved, frame.hands[0].z, frame.hands[1].z)) - speed) * 0.4
            feet = (frame.feet, time)
        } else if feet == nil { feet = (frame.feet, time) }
        peak = max(peak, speed)
        let now = Int(beats * 2)
        guard now != half else { return nil }
        half = now
        defer { peak = 0 }
        slice = (slice + 1) % kept.count
        guard frame.dancer.w > 0.5 else { kept[slice] = nil; return nil }
        kept[slice] = (time, beats, peak)
        return slice
    }

    /// `amount` is how bright they are.
    func ages(beats: Double, amount: Float = 1, at time: Double) -> [SIMD4<Float>] {
        kept.map { $0.map { SIMD4(Float(time - $0.at), Float(beats - $0.beat), $0.speed, amount) } ?? .zero }
    }
}

extension BodyPose {
    /// Rough shapes around everything that belongs to a person, with their radius. Rather too wide than too tight.
    var limbs: [(SIMD4<Float>, Float)] {
        let tall = torso ?? 0.2
        func limb(_ a: Joint, _ b: Joint, _ wide: Float) -> (SIMD4<Float>, Float)? {
            sees(a, b) ? (SIMD4(lowHalf: point(a), highHalf: point(b)), wide * tall) : nil
        }
        return [limb(.head, .head, 0.42), limb(.head, .neck, 0.3), limb(.neck, .root, 0.42), limb(.leftShoulder, .rightShoulder, 0.3), limb(.leftHip, .rightHip, 0.3),
                limb(.leftShoulder, .leftElbow, 0.2), limb(.leftElbow, .leftWrist, 0.22), limb(.rightShoulder, .rightElbow, 0.2), limb(.rightElbow, .rightWrist, 0.22),
                limb(.leftHip, .leftKnee, 0.26), limb(.leftKnee, .leftAnkle, 0.24), limb(.rightHip, .rightKnee, 0.26), limb(.rightKnee, .rightAnkle, 0.24)].compactMap(\.self)
    }
}
