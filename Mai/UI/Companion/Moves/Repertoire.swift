/// Separate draws keep the order of the highlights independent of the groove.
struct DanceRandom: RandomNumberGenerator, Sendable {
    var seed: UInt64

    mutating func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed
    }
}

/// Picks the next move. Whatever came up lately has to wait, so nothing comes twice in a row.
struct Repertoire: Sendable {
    private var recent = [CompanionStep](), random: DanceRandom

    init(seed: UInt64 = 0x5EED) { random = DanceRandom(seed: seed) }

    mutating func pick(from steps: [CompanionStep], bird: Bool) -> CompanionStep {
        var choices = [CompanionStep]()
        for step in steps.map({ $0.suited(bird: bird) }) where !choices.contains(step) { choices.append(step) }
        // The longer the list, the longer it takes until a move is back.
        let fresh = choices.filter { !recent.suffix(choices.count * 2 / 3).contains($0) }
        let step = fresh[Int(random.next() >> 33) % fresh.count]
        note(step)
        return step
    }

    /// Something else decided on this one.
    mutating func note(_ step: CompanionStep) {
        guard recent.last != step else { return }
        recent.append(step)
        if recent.count > 24 { recent.removeFirst() }
    }
}

extension CompanionGenre {
    /// Steps that belong to a style. They take turns.
    var accents: [CompanionStep] {
        switch self {
        case .unmarked: [.wave, .twist, .skater, .disco]
        case .jazz: [.charleston, .twist, .wave, .cancan]
        case .hipHop: [.scratch, .robot, .wave, .moonwalk, .cWalk]
        case .rap: [.scratch, .wave, .headbang, .strut, .cWalk]
        case .classical: [.waltz, .bow, .skater, .float]
        case .electronic: [.robot, .wave, .jelly, .sprinkler]
        case .rock: [.headbang, .wave, .twist, .jelly]
        case .pop: [.moonwalk, .disco, .twist, .sprinkler]
        case .ambient: [.wave, .float, .skater]
        case .soul: [.wave, .moonwalk, .disco, .skater]
        case .folk: [.jig, .cancan, .crab, .frog]
        case .percussion: [.samba, .crab, .jelly, .tailFeather, .twerk]
        }
    }

    /// For the rare big moments.
    var highlights: [CompanionStep] {
        switch self {
        case .unmarked, .pop: [.jump, .cartwheel, .somersault, .top, .limbo]
        case .jazz: [.pirouette, .top, .slip]
        case .hipHop, .rap: [.backspin, .cartwheel, .splat, .worm, .twerk]
        case .classical: [.pirouette, .top, .float]
        case .electronic: [.jump, .top, .backspin, .worm]
        case .rock: [.stageDive, .jump, .splat, .limbo]
        case .ambient: [.float, .pirouette, .waltz]
        case .soul: [.pirouette, .top, .cartwheel, .worm]
        case .folk, .percussion: [.jump, .cartwheel, .top, .limbo]
        }
    }
}
