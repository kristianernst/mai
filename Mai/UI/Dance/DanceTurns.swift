import simd

/// Whose turn it is. When somebody leads, Mai joins in for as long as they keep going, and
/// sometimes goes one better afterwards. In between it shows moves of its own, a bigger one
/// each time, and now and then it stops and waits for them to have a go.
struct DanceTurns: Sendable {
    enum Call: Equatable, Sendable {
        case follow(CompanionStep, side: Float), dance(CompanionStep, side: Float)
        /// Over to you, and well done.
        case yours, bravo
    }

    let isBird: Bool
    private let isGentle: Bool
    /// What they're leading right now, while Mai is with them.
    private(set) var lead: DanceLead?
    /// Part of the groove, so it never takes a turn away from the dancer.
    private(set) var freestyle: DancePartner.Freestyle?
    private var random: DanceRandom, remaining = [DancePartner.Freestyle]()
    private var previous: DancePartner.Freestyle?, changeAt = 0.0, resumeAt = 0.0
    private var began = 0.0, last = 0.0, joined = 0, isCopying = false
    /// What Mai showed them, and until when it waits for them to try it.
    private var offer: (kind: DanceLead.Kind, until: Double)?, isOffering = false
    private var answer: Call?
    private var repertoire: Repertoire, phrase = 0, plan = [CompanionStep.Size](), due: Double?, beat = 0.0
    private var spirit: Float = 0, side: Float = 1

    /// Seconds from one move to the next: just nodding along, dancing, and going all out.
    private static let pause = (nodding: 15.0, dancing: 9.5, wild: 6.2)

    init(isBird: Bool, isGentle: Bool, seed: UInt64) {
        (self.isBird, self.isGentle) = (isBird, isGentle)
        repertoire = Repertoire(seed: seed)
        random = DanceRandom(seed: seed)
    }

    /// Once for every frame. `isFree` is false while Mai is in the middle of something.
    mutating func next(_ now: Double, beats: Double, lead led: DanceLead?, energy: Float, isFree: Bool, isInTheAir: Bool, isWith: Bool, dt: Double) -> Call? {
        // A beat that passed between two frames counts as well.
        let isOnBeat = beats.rounded(.down) > beat
        beat = beats.rounded(.down)
        spirit += (energy - spirit) * Float(1 - exp(-dt / 1.6))
        // Give a run of claps or repeated gestures room to finish. Otherwise
        // we'd start another variation for only a few frames between claps.
        if !isFree || led != nil { resumeAt = beats + 1 }
        if beats < resumeAt || energy <= 0.10 { freestyle = nil }

        if let led, let step = Self.step(for: led, isGentle: isGentle) {
            if lead?.kind == led.kind { last = now }
            if lead?.kind == led.kind, isWith { lead?.pace = led.pace; return nil }
            // Whatever else was due can wait. Only the floor can't. It never comes down while it holds on to another lead.
            guard !isInTheAir else {
                if lead?.kind != led.kind { lead = nil }
                return nil
            }
            if lead?.kind != led.kind {
                (began, last, joined) = (now, now, joined + 1)
                isCopying = offer.map { $0.kind == led.kind && now < $0.until } == true
            }
            (lead, answer, offer, isOffering, plan) = (led, nil, nil, false, [])
            let own = step.suited(bird: isBird)
            repertoire.note(own)
            return .follow(own, side: led.side)
        }
        if let ended = lead {
            // At the end of a glide or halfway through a turn there's always a breath.
            guard now - last > ([.slide, .openTurn].contains(ended.kind) ? 1.1 : 0.05) || !isWith else { return nil }
            lead = nil
            if isCopying { answer = .bravo }
            else if now - began > 1.8, joined.isMultiple(of: 3), !isGentle { answer = .dance(repertoire.pick(from: Self.better(than: ended.kind), bird: isBird), side: -ended.side) }
            isCopying = false
            due = now + Self.pause.dancing
        }
        guard isFree else { return nil }
        if isOffering {
            isOffering = false
            // Long enough to try it.
            due = now + 5.5
            return .yours
        }
        guard isOnBeat else { return nil }
        if let answer {
            self.answer = nil
            return answer
        }
        if let call = show(now) {
            freestyle = nil
            return call
        }
        if !isGentle, beats >= resumeAt, spirit > 0.14, energy > 0.10, freestyle == nil || beat >= changeAt {
            // Four counts per move. Use the whole bag before refilling, and don't
            // start the next bag with the move that ended the last one.
            if remaining.isEmpty {
                remaining = DancePartner.Freestyle.allCases.shuffled(using: &random)
                if remaining.last == previous { remaining.swapAt(0, remaining.count - 1) }
            }
            let move = remaining.removeLast()
            (freestyle, previous, changeAt) = (move, move, beat + 4)
        }
        return nil
    }

    /// They stopped dancing, or left. What was planned makes no sense any more.
    mutating func rest() {
        (due, answer, offer, isOffering, plan) = (nil, nil, nil, false, [])
        (freestyle, spirit, lead, isCopying) = (nil, 0, nil, false)
    }

    private mutating func show(_ now: Double) -> Call? {
        guard !isGentle, spirit > 0.07 else { return nil }
        guard let due else { self.due = now + 5; return nil }
        // The rest of a combination starts with a bar. If that one went by, the next beat will do.
        if let size = plan.first, Int(beat) % 4 == 0 || now >= due {
            plan.removeFirst()
            return dance(size, now)
        }
        // Going all out brings the next one closer.
        let isWild = spirit > 0.74
        guard plan.isEmpty, now >= due - (isWild ? Self.pause.dancing - Self.pause.wild : 0) else { return nil }
        phrase += 1
        if spirit < 0.22 { return phrase % 4 == 0 ? offerSomething(now) : dance(.small, now) }
        // Two or three in a row get bigger and bigger. The best trick comes second, and then every now and then.
        switch phrase % 7 {
        case 2: return perform(.signature(bird: isBird), now)
        case 3 where !isWild, 6: return offerSomething(now)
        case 4: plan = [.medium, .big]; return dance(.small, now)
        case 5: plan = [isWild ? .big : .medium]; return dance(.small, now)
        case 0: plan = [.big]; return dance(isWild ? .medium : .small, now)
        default: return dance(isWild && phrase > 1 ? .big : .medium, now)
        }
    }

    private mutating func dance(_ size: CompanionStep.Size, _ now: Double) -> Call {
        let isBird = isBird
        let steps = CompanionStep.allCases.filter { $0.size == size && $0.suited(bird: isBird) == $0 && $0 != .signature(bird: isBird) }
        return perform(repertoire.pick(from: steps, bird: isBird), now)
    }

    private mutating func offerSomething(_ now: Double) -> Call {
        let kinds = DanceLead.Kind.allCases.filter(\.isEasy)
        func own(_ kind: DanceLead.Kind) -> CompanionStep? { Self.step(for: DanceLead(kind: kind), isGentle: false)?.suited(bird: isBird) }
        let step = repertoire.pick(from: kinds.compactMap(own), bird: isBird)
        (offer, isOffering) = (kinds.first { own($0) == step }.map { ($0, now + 13) }, true)
        return perform(step, now)
    }

    private mutating func perform(_ step: CompanionStep, _ now: Double) -> Call {
        repertoire.note(step)
        // After a long one there's as much dancing as after any other.
        due = now + (spirit > 0.22 ? Self.pause.dancing : Self.pause.nodding) + max(0, step.seconds - 4.3)
        side = -side
        return .dance(step, side: side)
    }

    // MARK: - What answers what

    /// The same thing back.
    static func step(for lead: DanceLead, isGentle: Bool) -> CompanionStep? {
        // With both feet on the floor the coolest thing left is a nod.
        if isGentle, lead.kind == .feet { return .headbang }
        if isGentle, ![.bow, .armWave, .hips, .robot, .headbang, .twerk, .dive, .lean].contains(lead.kind) { return nil }
        switch lead.kind {
        case .circle: return .helicopter
        case .slide: return .moonwalk
        case .robot: return .robot
        case .scratch: return .scratch
        case .armWave: return .wave
        case .hips: return .samba
        case .kicks: return lead.isBig ? .cancan : .charleston
        case .bow: return .bow
        case .openTurn: return .waltz
        case .headbang: return .peck
        case .point: return .disco
        case .sprinkler: return .sprinkler
        case .chicken: return .strut
        case .feet: return .cWalk
        // On its feet a wave through the body is as close as it gets.
        case .dive: return isGentle ? .wave : .worm
        case .lean: return .limbo
        // Nobody turns round with Reduce Motion, and from the front there'd be nothing to see.
        case .twerk: return isGentle ? .samba : .twerk
        }
    }

    /// What tops it.
    private static func better(than kind: DanceLead.Kind) -> [CompanionStep] {
        switch kind {
        case .circle: [.somersault, .top, .cartwheel]
        case .slide: [.pirouette, .backspin, .slip]
        case .robot: [.jelly, .shake, .splat]
        case .scratch: [.backspin, .top]
        case .armWave: [.float, .cartwheel]
        case .hips: [.tailFeather, .top, .twist, .twerk]
        case .kicks: [.cartwheel, .stageDive, .frog]
        case .bow: [.somersault, .splat]
        case .openTurn: [.pirouette, .float]
        case .headbang: [.stageDive, .trumpet]
        case .point: [.jump, .splat]
        case .sprinkler: [.sneeze, .shake]
        case .chicken: [.tailFeather, .frog]
        case .feet: [.backspin, .top, .splat]
        case .dive: [.stageDive, .backspin, .splat]
        case .lean: [.slip, .splat]
        case .twerk: [.splat, .jelly, .top]
        }
    }
}

private extension DanceLead.Kind {
    /// Everybody can do these after seeing them once, on a chair as well.
    var isEasy: Bool { [.robot, .scratch, .armWave, .headbang, .point, .sprinkler, .chicken, .bow].contains(self) }
}
