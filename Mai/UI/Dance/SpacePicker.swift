import simd
import SwiftUI

/// Somewhere to dance: your own room, or one of the worlds.
struct SpaceStop: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// deep, body, accent, glow and spark, linear.
    var colours: [SIMD3<Float>] = []

    static let room = SpaceStop(id: "room", name: String(localized: "My room"))
    var isRoom: Bool { id == Self.room.id }
}

/// Whoever draws space. The picker says where to go and never draws any of it.
@MainActor
protocol SpaceScenery: AnyObject {
    /// Every world, the one the song wants first and then the ones that fit it best.
    var worlds: [SpaceStop] { get }
    /// What's on screen while nobody chooses.
    var place: (from: SpaceStop, to: SpaceStop, through: Double) { get }
    /// Shows exactly this mix. Called for every frame while somebody chooses.
    func hold(_ from: SpaceStop, _ to: SpaceStop, through: Double)
    /// Lets go, and stays there. nil follows the song again.
    func choose(_ stop: SpaceStop?)
}

// MARK: - From one world to the next

/// Where somebody is between two stops. A finger, an arm or a spring moves it, and each can take over from the others
/// halfway. The worlds sit on a wheel that turns without end, either way. The room isn't on it, so nobody ends up there
/// by swiping. The wheel rolls past every planet, but the picture only ever turns from one world into one other, or a
/// long way would flash through all of them.
struct SpaceFlight: Equatable, Sendable {
    /// A place on the wheel, counted on however often it goes round, or the room in front of that place.
    private struct Spot: Equatable, Sendable { var turn = 0, isRoom = false }
    private var here = Spot(), there = Spot(), aim = Spot()
    /// How far the picture has come from one to the other.
    private(set) var through = 0.0
    /// How far the wheel has turned, in worlds.
    private(set) var row = 0.0
    private(set) var speed = 0.0, rowSpeed = 0.0
    private(set) var isHeld = false
    /// How many worlds there are.
    let count: Int
    /// The goal when somebody took hold, how far they've gone since, and which way leads on.
    private var base = Spot(), pulled = 0.0, way = 1.0

    init(count: Int) { self.count = max(1, count) }

    private static let spring = Spring(duration: 0.62, bounce: 0), rolling = Spring(duration: 0.62, bounce: 0.16)
    /// Worlds a second. More than three would flash.
    private static let limit = 2.8

    /// Stops as the picker counts them: 0 is the room, and the worlds begin at 1.
    var from: Int { stop(here) }
    var to: Int { stop(there) }
    var goal: Int { stop(aim) }
    /// The world at the front of the wheel.
    var nearest: Int { stop(Spot(turn: Int(row.rounded()))) }
    /// How much of the room is on screen.
    var home: Double { here.isRoom ? 1 - (there.isRoom ? 0 : through) : there.isRoom ? through : 0 }
    var isMoving: Bool { isHeld || from != to || abs(row - Double(aim.turn)) > 0.002 || abs(rowSpeed) > 0.02 }

    private func stop(_ spot: Spot) -> Int { spot.isRoom ? 0 : 1 + (spot.turn % count + count) % count }
    /// Where on the wheel a world is, by the shorter way round.
    private func turn(of stop: Int, near place: Double) -> Int { stop - 1 + count * Int(((place - Double(stop - 1)) / Double(count)).rounded()) }
    /// How many worlds it is from the front to this one. Below 0 is to the left.
    func offset(of stop: Int) -> Double { stop == 0 ? 0 : Double(turn(of: stop, near: row)) - row }
    /// The neighbour of where it's going, 1 for the next.
    func neighbour(_ way: Int) -> Int { stop(Spot(turn: aim.turn + (aim.isRoom ? 0 : way))) }
    /// The place on the wheel that belongs to the picture.
    private var place: Double { Double(here.turn) + Double(there.turn - here.turn) * through }

    /// Starts from what's on screen, whoever brought it there.
    mutating func begin(from: Int, to: Int, through: Double) {
        // The room is wherever the wheel stands, or in front of the world it opens into.
        let world = from == 0 ? to : from
        here = Spot(turn: world == 0 ? Int(row.rounded()) : turn(of: world, near: row), isRoom: from == 0)
        there = Spot(turn: to == 0 ? here.turn : turn(of: to, near: Double(here.turn)), isRoom: to == 0)
        self.through = from == to ? 0 : min(1, max(0, through))
        (aim, row, speed, rowSpeed) = (there, place, 0, 0)
    }

    mutating func grab() {
        if there.turn != here.turn { way = there.turn > here.turn ? 1 : -1 }
        (isHeld, base, pulled, speed, rowSpeed) = (true, aim, 0, 0, 0)
    }

    /// As far as the finger has moved, in worlds. To the next one is positive.
    mutating func drag(by step: Double) {
        guard isHeld else { return }
        pulled += step
        var step = step
        while step != 0 {
            if here == there {
                way = step > 0 ? 1 : -1
                // Out of the room, both ways lead to the world in front.
                (there, through) = (Spot(turn: here.turn + (here.isRoom ? 0 : Int(way))), 0)
            }
            let next = through + step * way
            if next > 1 {
                step = (next - 1) * way
                (here, through, base) = (there, 0, there)
            } else if next < 0 {
                step = next * way
                (there, through, base) = (here, 0, here)
            } else {
                (through, step) = (next, 0)
            }
        }
        row = place
    }

    /// `speed` is in worlds a second. A flick goes one further, whatever the distance.
    mutating func release(speed: Double) {
        guard isHeld else { return }
        isHeld = false
        if abs(speed) > 0.7 {
            // Flicking back to where it came from only cancels.
            aim = speed * pulled < 0 ? base : Spot(turn: base.turn + (base.isRoom ? 0 : speed > 0 ? 1 : -1))
        } else {
            aim = through + speed * way * 0.18 > 0.5 ? there : here
        }
        (rowSpeed, self.speed) = (here.isRoom || there.isRoom ? 0 : speed, here == there ? 0 : speed * way)
    }

    /// Straight there, from wherever it is.
    mutating func go(to stop: Int) {
        (aim, isHeld) = (stop == 0 ? Spot(turn: Int(row.rounded()), isRoom: true) : Spot(turn: turn(of: stop, near: row)), false)
    }

    /// A finger on the wheel itself. The picture waits until it knows where to go.
    mutating func roll(to place: Double) { (row, rowSpeed) = (place, 0) }

    /// The finger lets go. The wheel runs on for a bit and comes to rest on a planet.
    mutating func spin(_ speed: Double) {
        let speed = min(40, max(-40, speed))
        (aim, rowSpeed) = (Spot(turn: Int((row + speed * 0.24).rounded())), speed)
    }

    /// `isRolling` while a finger is on the wheel.
    mutating func advance(_ dt: Double, isRolling: Bool = false) {
        guard !isHeld else { return }
        if !isRolling { Self.rolling.update(value: &row, velocity: &rowSpeed, target: Double(aim.turn), deltaTime: dt) }
        if from == to {
            // Once round the wheel it's the same world again.
            guard goal != from else { (here, there) = (aim, aim); return }
            (there, through, speed) = (aim, 0, 0)
        }
        // On the way through, it doesn't slow down for a world nobody wants any more.
        let isBack = to != goal && (from == goal || through < 0.5 && speed <= 0)
        let target = isBack ? (from == goal ? 0 : -0.5) : (to == goal ? 1 : 1.5)
        Self.spring.update(value: &through, velocity: &speed, target: target, deltaTime: dt)
        let most = Self.limit
        if abs(speed) > most { speed = speed > 0 ? most : -most }
        if to == goal && through > 0.998 || from == goal && through < 0.002 && speed <= 0.01 { (here, there, through, speed) = (aim, aim, 0, 0) }
        else if through >= 1 { (here, there, through) = (there, aim, 0) }
        else if through <= 0, from != goal { (there, through, speed) = (aim, 0, max(0, -speed)) }
    }
}

// MARK: - From three metres away

/// One arm held out for a moment and then swept across, like turning a page. Nothing in the dance
/// uses that: everything people lead with has both arms out, swings, or a hand above the shoulder.
/// Every length is in torsos.
struct SpaceReach: Sendable {
    enum Event: Equatable, Sendable {
        case took
        /// `pace` is in sweeps a second. 0 if the arm came down instead.
        case letGo(pace: Double)
    }
    /// The arm that has hold of space, -1 or 1 in the picture. A right arm sweeps to the left.
    private(set) var side: Float?
    /// How far across, 0 to 1.
    private(set) var way = 0.0

    private var still: (side: Float, at: SIMD2<Float>, since: Double, seen: Double)?
    private var start: Float = 1, taken = 0.0, seen = 0.0, last = 0.0, path = [(time: Double, way: Double)]()

    /// Long enough to mean it.
    static let patience = 0.42

    private struct Arm { var side: Float, shoulder, elbow, wrist: SIMD2<Float> }

    mutating func advance(_ body: BodyPose?, twist: Float, isLeading: Bool, time: Double) -> Event? {
        guard time > last else { return nil }
        last = time
        guard let body, let torso = body.torso, torso > 0, body.sees(.neck, .root) else { return time - seen > 0.4 ? drop() : nil }
        func arm(_ side: Float, _ s: BodyPose.Joint, _ e: BodyPose.Joint, _ w: BodyPose.Joint) -> Arm? {
            body.sees(s, e, w) ? Arm(side: side, shoulder: body.point(s) / torso, elbow: body.point(e) / torso, wrist: body.point(w) / torso) : nil
        }
        let arms = [arm(-1, .leftShoulder, .leftElbow, .leftWrist), arm(1, .rightShoulder, .rightElbow, .rightWrist)].compactMap { $0 }
        let middle = body.point(.neck).x / torso
        if let side { return sweep(arms.first { $0.side == side }, middle, time) }

        guard twist < 0.4, !isLeading, let out = arms.first(where: Self.isOut), arms.allSatisfy({ $0.side == out.side || Self.isResting($0) }) else {
            // One bad picture, or a swing of the other arm, isn't the end of it.
            if let still, time - still.seen > 0.14 { self.still = nil }
            return nil
        }
        let hand = out.wrist - out.shoulder
        guard let still, still.side == out.side, simd_distance(still.at, hand) < 0.17 else {
            still = (out.side, hand, time, time)
            return nil
        }
        self.still?.seen = time
        guard time - still.since > Self.patience else { return nil }
        (side, way, taken, seen, self.still) = (out.side, 0, time, time, nil)
        (start, path) = ((out.wrist.x - middle) * out.side, [(time, 0)])
        return .took
    }

    private mutating func sweep(_ arm: Arm?, _ middle: Float, _ time: Double) -> Event? {
        guard let arm else { return time - seen > 0.35 ? drop() : nil }
        seen = time
        let height = arm.wrist.y - arm.shoulder.y, x = (arm.wrist.x - middle) * arm.side
        // As far out as it gets counts as the start, so it never jumps.
        if way < 0.05 { start = max(start, x) }
        way = min(1, max(0, Double((start - x) / (start + 0.30))))
        path.append((time, way))
        path.removeAll { time - $0.time > 0.2 }
        let pace = path.count > 1 ? (way - path[0].way) / max(0.03, time - path[0].time) : 0
        if way > 0.62 || way > 0.36 && pace > 1.5 {
            (side, way) = (nil, 0)
            return .letGo(pace: max(1.2, pace))
        }
        // Down, up, or just standing there with an arm out.
        return abs(height) > 0.62 || time - taken > 5 ? drop() : nil
    }

    private mutating func drop() -> Event? {
        still = nil
        guard side != nil else { return nil }
        (side, way) = (nil, 0)
        return .letGo(pace: 0)
    }

    /// Straight out to the side, at the height of the shoulder.
    private static func isOut(_ arm: Arm) -> Bool {
        (arm.elbow.x - arm.shoulder.x) * arm.side > 0.33 && (arm.wrist.x - arm.elbow.x) * arm.side > 0.30 && abs(arm.wrist.y - arm.shoulder.y) < 0.34
    }
    /// Hanging, or bent the way it is while somebody dances on.
    private static func isResting(_ arm: Arm) -> Bool { arm.wrist.y < arm.shoulder.y - 0.12 && (arm.wrist.x - arm.shoulder.x) * arm.side < 0.75 }
}

// MARK: - Names

/// The names of worlds, as signs somebody flies past. They come out of the distance, stay for two
/// seconds, and pass overhead. Distances are perspective: 1 is where they can be read best.
struct SpaceSigns: Sendable {
    struct Sign: Identifiable, Equatable, Sendable {
        let id: Int, stop: Int
        fileprivate(set) var distance: Double, speed = 0.0, shows = 0.0
        fileprivate(set) var isLeaving = false, since: Double?
        /// It flew in on its own, so it doesn't slide with the wheel.
        fileprivate(set) var isFree = false
    }
    private(set) var all = [Sign]()
    private var count = 0

    /// Long enough to read it twice.
    static let stay = 2.0
    private static let near = Spring(duration: 0.75, bounce: 0.12), far = 2.6

    /// Somebody has got there by themselves.
    mutating func arrive(_ stop: Int) {
        for i in all.indices { all[i].isLeaving = true }
        add(stop, at: Self.far)
        all[all.count - 1].isFree = true
    }

    /// Somebody is choosing. The name is simply there, and the others make way.
    /// At once when they're leafing through them.
    mutating func show(_ stop: Int, atOnce: Bool = false) {
        if atOnce, all.last?.stop != stop {
            all = []
            add(stop, at: 1)
            all[0].shows = 1
        }
        // One comes and one goes. More at once would be a heap of letters.
        if all.last?.stop != stop { all.removeAll { $0.stop != stop && $0.isLeaving } }
        for i in all.indices where all[i].stop != stop { all[i].isLeaving = true; all[i].since = nil }
        if let i = all.lastIndex(where: { $0.stop == stop && $0.distance > 0.7 }) { (all[i].isLeaving, all[i].since, all[i].isFree) = (false, nil, false) } else { add(stop, at: 1.12) }
    }

    private mutating func add(_ stop: Int, at distance: Double) {
        count += 1
        all.append(Sign(id: count, stop: stop, distance: distance))
    }

    /// `isHeld` while somebody is still choosing, so nothing leaves under their finger.
    mutating func advance(_ dt: Double, at time: Double, isHeld: Bool) {
        for i in all.indices {
            var sign = all[i]
            defer { all[i] = sign }
            if sign.isLeaving {
                // Faster the closer it is, the way things do that come past.
                sign.speed -= dt * (sign.distance < 1.05 ? 4.2 : 0)
                sign.distance += sign.speed * dt
                sign.shows -= dt / (sign.distance > 1.05 ? 0.12 : 0.5)
                continue
            }
            Self.near.update(value: &sign.distance, velocity: &sign.speed, target: 1, deltaTime: dt)
            sign.shows = min(1, sign.shows + dt / 0.22)
            if isHeld { sign.since = nil } else if sign.distance < 1.1 { sign.since = sign.since ?? time }
            if let since = sign.since, time - since > Self.stay { (sign.isLeaving, sign.speed) = (true, -0.12) }
        }
        all.removeAll { $0.isLeaving && ($0.shows <= 0 || $0.distance < 0.2) }
    }
}

// MARK: - The picker

/// Which world they dance in. The song decides, unless somebody would rather have another one.
@MainActor
@Observable
final class SpacePicker {
    /// The room, and then the worlds as they sit on the wheel, beginning with the song's own.
    private(set) var stops: [SpaceStop]
    /// What somebody chose, the room included. nil follows the song.
    private(set) var choice: SpaceStop?
    /// The planet the song would fly to. The one in front, unless a new song has just begun under somebody's finger.
    private(set) var suggested = 1
    /// The wheel is on screen, or on its way there.
    private(set) var isOpen = false
    /// There's still something of it to see.
    private(set) var isShown = false
    /// Where they are, for whoever can't see it.
    private(set) var landed = 0
    /// Says that an arm can do it as well. Whoever swipes hears about it twice at most, and never again once they know.
    private(set) var teaches = false
    /// One for every planet that goes by, to be felt.
    private(set) var ticks = 0

    @ObservationIgnored private(set) var flight: SpaceFlight
    @ObservationIgnored private(set) var signs = SpaceSigns()
    /// How much of the wheel there is, and how far the planet in front is lifted above a finger.
    @ObservationIgnored private(set) var presence = 0.0
    @ObservationIgnored private(set) var lift = 0.0
    @ObservationIgnored private var speeds = (presence: 0.0, lift: 0.0)
    @ObservationIgnored private(set) var reach = SpaceReach()
    @ObservationIgnored private var reachingDancer: Int?
    /// A name keeps its place while it's there, whatever the dancer does under it.
    @ObservationIgnored fileprivate var letterings = [Int: Lettering]()
    @ObservationIgnored let scenery: any SpaceScenery
    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    /// Somebody needs more time than a glance.
    @ObservationIgnored var isPatient = false
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var last: Double?
    @ObservationIgnored private var touched = -10.0
    @ObservationIgnored private var stay = SpaceSigns.stay
    @ObservationIgnored private var pulled = 0.0
    @ObservationIgnored private var passed = 0
    /// Where the wheel stood when a finger came down, where it has turned it to, and since when it has rested there.
    @ObservationIgnored private var rolling = 0.0
    @ObservationIgnored private var rolled: Double?
    @ObservationIgnored private var rest = (at: 0.0, since: 0.0)
    /// From the first touch until it has arrived. The rest of the time space belongs to the song.
    @ObservationIgnored private var isOurs = false
    @ObservationIgnored private var isArm = false
    /// Somebody has the phone in their hand. On a table it would only rattle.
    @ObservationIgnored private var isFelt = false

    /// Only their own button leads into the room, so whoever is there wants to be. The name is new, because a swipe used to do it too.
    static let home = "mai.space.room", taught = "mai.space.taught"
    private var lessons: Int { 2 - defaults.integer(forKey: Self.taught) }

    init(_ scenery: any SpaceScenery, defaults: UserDefaults = .standard) {
        (self.scenery, self.defaults) = (scenery, defaults)
        stops = [.room] + Self.wheel(scenery.worlds)
        flight = SpaceFlight(count: scenery.worlds.count)
        // Only the room is remembered. Tomorrow's song brings its own world again.
        if defaults.bool(forKey: Self.home) { choice = .room; scenery.choose(.room) }
    }

    private func index(_ stop: SpaceStop) -> Int { stops.firstIndex { $0.id == stop.id } ?? 0 }

    /// The song's own world in front, the next best on both sides of it, and what fits least on the far side.
    static func wheel(_ worlds: [SpaceStop]) -> [SpaceStop] {
        var wheel = worlds
        for (n, world) in worlds.enumerated().dropFirst() { wheel[n.isMultiple(of: 2) ? worlds.count - n / 2 : (n + 1) / 2] = world }
        return wheel
    }
    var isRolling: Bool { rolled != nil }

    // MARK: What people do

    func grab() {
        if lessons > 0 { teaches = true }
        isFelt = true
        take()
    }

    private func take() { stay = SpaceSigns.stay; open(); isOurs = true; pulled = 0; flight.grab() }

    /// In worlds, since the finger came down. The next one is positive.
    func drag(to way: Double) {
        guard flight.isHeld else { return }
        flight.drag(by: way - pulled)
        pulled = way
        touched = last ?? 0
    }

    func release(speed: Double) {
        guard flight.isHeld else { return }
        flight.release(speed: speed)
        decide()
    }

    /// Long enough to look around and pick another one.
    private static let browsing = 3.5

    /// A finger turns the wheel, `way` worlds since it came down.
    func roll(by way: Double) {
        stay = Self.browsing
        open()
        if rolled == nil { (rolling, rest) = (flight.row, (flight.row, last ?? 0)) }
        flight.roll(to: rolling + way)
        (rolled, isOurs, isFelt) = (rolling + way, true, true)
    }

    /// It lets go, `speed` worlds a second.
    func spin(speed: Double) {
        guard rolled != nil else { return }
        rolled = nil
        flight.spin(speed)
        decide()
    }

    func go(to stop: Int) { stay = Self.browsing; open(); isOurs = true; flight.go(to: stop); decide() }
    func followTheSong() { go(to: suggested) }
    /// Into their own room, or back out of it.
    func goHome() { go(to: choice?.isRoom == true ? suggested : 0) }
    func open() { touched = last ?? 0; if !isOpen { isOpen = true } }
    /// A tap on the picture. Shows where they are without going anywhere.
    func peek() { open(); if !isOurs { signs.show(landed) } }
    /// Opens or closes the wheel from its button, with enough time to browse.
    func toggle() {
        if isOpen {
            stay = SpaceSigns.stay
            isOpen = false
        } else {
            stay = 4.5
            peek()
        }
    }

    /// The song's own planet follows the song. That way there's nothing to switch on or off.
    private func decide() {
        let stop = stops[flight.goal], next = flight.goal == suggested ? nil : stop
        if choice != next { choice = next }
        defaults.set(stop.isRoom, forKey: Self.home)
        touched = last ?? 0
    }

    // MARK: Every frame

    /// `body` is where their joints are, nil when there's nobody or it isn't time to choose.
    func tick(at time: Double, body: BodyPose? = nil, twist: Float = 0, isLeading: Bool = false, dancerID: Int? = nil) {
        let dt = min(1.0 / 15, max(0, time - (last ?? time)))
        last = time
        sort(at: time)
        // A sweep must begin and end with the same hand.
        if dancerID != reachingDancer {
            reachingDancer = dancerID
            reach = SpaceReach()
            if isArm { isArm = false; release(speed: 0) }
        }
        look(body, twist, isLeading, time)

        if isOurs { fly(dt, time) } else { follow() }
        let isChoosing = flight.isHeld || isRolling || reach.side != nil || isOurs
        if isChoosing { signs.show(flight.isHeld || isRolling ? flight.nearest : flight.goal, atOnce: isRolling) }
        signs.advance(dt, at: time, isHeld: isChoosing)
        if signs.all.isEmpty, !letterings.isEmpty { letterings = [:] }

        if isChoosing { touched = time }
        if isOpen, !isPatient, time - touched > max(stay, teaches ? 3.6 : SpaceSigns.stay) {
            stay = SpaceSigns.stay
            isOpen = false
            if teaches { teaches = false; defaults.set(3 - lessons, forKey: Self.taught) }
        }
        Self.unfold.update(value: &presence, velocity: &speeds.presence, target: isOpen ? 1 : 0, deltaTime: dt)
        Self.raise.update(value: &lift, velocity: &speeds.lift, target: isRolling ? 1 : 0, deltaTime: dt)
        if !isOpen, presence < 0.002 { (presence, speeds.presence) = (0, 0) }
        if isShown != (isOpen || presence > 0) { isShown.toggle() }
    }
    private static let unfold = Spring(duration: 0.42, bounce: 0.1), raise = Spring(duration: 0.28, bounce: 0.2)

    /// Another song has other neighbours. Nothing trades places while somebody can see it.
    private func sort(at time: Double) {
        let worlds = scenery.worlds
        guard let first = worlds.first, stops.count == worlds.count + 1 else { return }
        if suggested != index(first) { suggested = index(first) }
        let isAway = presence < 0.002 || isPatient && time - touched > 4, wheel = Self.wheel(worlds)
        guard isAway, !isOurs, signs.all.isEmpty, !stops.dropFirst().elementsEqual(wheel) else { return }
        let here = stops[landed]
        stops = [.room] + wheel
        (landed, suggested) = (index(here), 1)
    }

    private func fly(_ dt: Double, _ time: Double) {
        if let rolled {
            // Looking around. The picture goes along once the finger rests.
            if abs(rolled - rest.at) > 0.4 { rest = (rolled, time) } else if time - rest.since > 0.2, flight.goal != flight.nearest { flight.go(to: flight.nearest) }
        }
        flight.advance(dt, isRolling: isRolling)
        if flight.nearest != passed { passed = flight.nearest; if isFelt { ticks += 1 } }
        scenery.hold(stops[flight.from], stops[flight.to], through: flight.through)
        guard !flight.isMoving, !isRolling else { return }
        isOurs = false
        scenery.choose(choice)
        if landed != flight.goal { landed = flight.goal }
        announce(stops[landed].name)
    }

    /// Nobody chooses, so the song does.
    private func follow() {
        let place = scenery.place, from = index(place.from), to = index(place.to)
        flight.begin(from: from, to: to, through: place.through)
        passed = flight.nearest
        // Named once it's more there than not.
        let there = place.through > 0.6 ? to : from
        guard landed != there else { return }
        landed = there
        guard !stops[there].isRoom else { return }
        signs.arrive(there)
        announce(stops[there].name)
    }

    private func look(_ body: BodyPose?, _ twist: Float, _ isLeading: Bool, _ time: Double) {
        let side = reach.side, event = reach.advance(body, twist: twist, isLeading: isLeading, time: time)
        // A finger comes first.
        if event == .took, !flight.isHeld, !isRolling { (isArm, isFelt) = (true, false); take() }
        guard isArm else { return }
        // Like a page: a right arm sweeps to the left and brings the next one.
        if let side = reach.side { return drag(to: reach.way * Double(side)) }
        isArm = false
        guard flight.isHeld, let side, case .letGo(let pace) = event else { return }
        release(speed: pace * Double(side))
        guard pace > 0 else { return }
        defaults.set(2, forKey: Self.taught)
        teaches = false
    }
}

// MARK: - What it looks like

private func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let u = min(1, max(0, (x - a) / (b - a))); return u * u * (3 - 2 * u) }

private extension SpaceStop {
    /// 0 deep, 1 body, 2 accent, 3 glow, 4 spark.
    func colour(_ n: Int, _ light: Float = 1) -> Color {
        let c = colours.indices.contains(n) ? colours[n] : SIMD3(repeating: 0.8)
        return Color(.sRGBLinear, red: Double(c.x * light), green: Double(c.y * light), blue: Double(c.z * light))
    }
}

/// The name of the world, once, when they get there.
struct SpaceNames: View {
    let picker: SpacePicker
    /// Another one in every frame. If nothing were new, SwiftUI would leave the last picture standing.
    let time: Double
    /// Where names may be, and where the face is right now.
    let room: CGRect
    let face: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read here, so the canvas has something new to draw in every frame.
        let signs = picker.signs.all, known = signs.map(lettering), offs = signs.map { picker.flight.offset(of: $0.stop) }
        Canvas { context, _ in
            for (n, sign) in signs.enumerated() { draw(sign, known[n], offs[n], in: context) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where it can be read best: above their head, next to them on a wide screen, or in front of
    /// their legs. Never over a face.
    private func lettering(for sign: SpaceSigns.Sign) -> Lettering {
        if let known = picker.letterings[sign.id], known.room == room { return known }
        let name = picker.stops[sign.stop].name
        var places = [(CGRect(x: room.minX, y: room.minY, width: room.width, height: min(room.height, 230)), 1.0)]
        if let face {
            let reach = face.width * 2.6, half = min(room.height, max(room.height * 0.55, 150))
            func place(_ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat) -> CGRect { CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top)) }
            places = [(place(room.minX, max(room.minY, face.minY - 244), room.maxX, face.minY - 14), 1.9),
                      (place(room.minX, room.minY, face.midX - reach, room.minY + half), 1.1), (place(face.midX + reach, room.minY, room.maxX, room.minY + half), 1.1),
                      (place(room.minX, face.maxY + face.height * 0.8, room.maxX, room.maxY), 1)]
        }
        var made = places.filter { $0.0.width > 90 && $0.0.height > 44 }.map { (Lettering(name, in: $0.0), $0.1) }.max { $0.0.size * $0.1 < $1.0.size * $1.1 }?.0 ?? Lettering(name, in: room)
        made.room = room
        picker.letterings[sign.id] = made
        return made
    }

    /// Letters come out of the depth one behind the other, the middle of the word first, and the outer
    /// ones are the first to pass. Everything flies away from a point just below the name.
    private func draw(_ sign: SpaceSigns.Sign, _ letters: Lettering, _ off: Double, in context: GraphicsContext) {
        // While the wheel turns under a finger, names take turns and hardly move.
        let off = sign.isFree ? 0 : min(1.2, max(-1.2, off)) * (picker.isRolling ? 0.3 : 1), stop = picker.stops[sign.stop]
        let distance = reduceMotion ? 1 : sign.distance, size = letters.size
        var context = context
        context.opacity = sign.shows * (1 - smooth(0.1, 0.62, abs(off)))
        // Somebody who comes closer or jumps goes through it.
        if let face, letters.box.insetBy(dx: 0, dy: size * 0.12).intersects(face) { context.opacity *= 0.12 }
        guard context.opacity > 0.004 else { return }
        if !reduceMotion { context.translateBy(x: off * room.width * 0.62, y: 0) }
        if !stop.isRoom { context.addFilter(.shadow(color: stop.colour(2).opacity(0.6), radius: size * 0.28)) }
        context.addFilter(.shadow(color: .black.opacity(0.45), radius: size * 0.11, y: size * 0.03))
        let from = CGPoint(x: letters.box.midX, y: letters.box.maxY + size * 0.2)
        context.drawLayer { layer in
            for letter in letters.all {
                let away = distance > 1 ? 1 + (distance - 1) * (0.8 + 0.7 * letter.outer) : 1 - (1 - distance) * (0.9 + 0.35 * letter.outer)
                let scale = (1 - 0.16 * abs(off)) / max(0.12, away)
                var copy = layer
                copy.opacity = (1 - smooth(1.25, 2.3, away)) * smooth(0.3, 0.8, away)
                guard copy.opacity > 0.004 else { continue }
                copy.translateBy(x: from.x + (letter.at.x - from.x) * scale, y: from.y + (letter.at.y - from.y) * scale)
                copy.scaleBy(x: scale, y: scale)
                let blur = distance > 1 ? (away - 1) * 5 : (1 - away) * 9
                if blur > 0.4 { copy.addFilter(.blur(radius: blur)) }
                var text = copy.resolve(Text(letter.text).font(letters.font))
                text.shading = .linearGradient(Gradient(colors: [.white, stop.isRoom ? .white : stop.colour(4)]), startPoint: CGPoint(x: 0, y: -size * 0.3), endPoint: CGPoint(x: 0, y: size * 0.4))
                copy.draw(text, at: .zero, anchor: .center)
            }
        }
    }
}

/// A name with every letter in its place, on one line or one word a line, whichever is larger.
/// Three metres away that's the difference between a sign and a smudge.
@MainActor fileprivate struct Lettering {
    struct Letter { let text: String, at: CGPoint, outer: Double }
    let all: [Letter], size: CGFloat, font: Font, box: CGRect
    /// What it was made for.
    var room = CGRect.zero

    private static func font(_ size: CGFloat) -> UIFont {
        let plain = UIFont.systemFont(ofSize: size, weight: .heavy)
        return plain.fontDescriptor.withDesign(.rounded).flatMap { UIFont(descriptor: $0, size: size) } ?? plain
    }

    init(_ name: String, in room: CGRect) {
        func style(_ size: CGFloat) -> [NSAttributedString.Key: Any] { [.font: Self.font(size), .kern: -0.02 * size] }
        let lead = 0.86
        func fit(_ words: [String]) -> (words: [String], size: CGFloat, widest: CGFloat) {
            let widest = words.map { ($0 as NSString).size(withAttributes: style(100)).width }.max() ?? 100
            return (words, min(150, room.width / widest * 100, room.height / (lead * CGFloat(words.count) + 0.06)), widest)
        }
        let one = fit([name]), many = fit(name.split(separator: " ").map(String.init)), (words, size, widest) = many.size > one.size * 1.05 ? many : one
        // An Eclipse needs room below the line, a Supernova doesn't.
        let tail = words.last?.contains(where: "gjpqy".contains) == true ? size * 0.13 : 0
        let tall = size * lead * CGFloat(words.count), top = room.maxY - tall - tail, look = style(size)
        var all = [Letter]()
        for (n, word) in words.enumerated() {
            let wide = (word as NSString).size(withAttributes: look).width, middle = Double(word.count - 1) / 2
            for (i, letter) in word.enumerated() {
                // Measured as part of the word, so pairs stay as close as the font wants them.
                let end = (String(word.prefix(i + 1)) as NSString).size(withAttributes: look).width, own = (String(letter) as NSString).size(withAttributes: look).width
                all.append(Letter(text: String(letter), at: CGPoint(x: room.midX - wide / 2 + end - own / 2, y: top + (CGFloat(n) + 0.5) * size * lead), outer: middle > 0 ? abs(Double(i) - middle) / middle : 0))
            }
        }
        (self.all, self.size, font) = (all, size, Font(Self.font(size) as CTFont))
        box = CGRect(x: room.midX - widest / 200 * size, y: top, width: widest / 100 * size, height: tall)
    }
}

/// All planets on their orbit, seen from a little above. The one they're at is large and in front, the next best ideas
/// are right beside it, and it turns without end.
struct SpaceWheel: View {
    let picker: SpacePicker
    @State private var isTurning = false
    @GestureState private var isTouched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    static let height: CGFloat = 82, bleed: CGFloat = 40

    /// From worlds to points and back.
    struct Orbit {
        let width: Double, count: Int
        static let tilt = 32.0, large = 21.0
        var reach: Double { min(width, 560) / 2 - 34 }
        /// How far a finger moves for one world, so the planet in front stays under it.
        var step: Double { reach * 2 * .pi / Double(max(1, count)) }
        private func angle(_ off: Double) -> Double { off / Double(max(1, count)) * 2 * .pi }
        /// 1 in front, 0 at both sides, -1 on the far side.
        func depth(_ off: Double) -> Double { cos(angle(off)) }
        /// Where a planet is, `off` worlds from the front. y is how far above the front.
        func place(_ off: Double) -> CGPoint { CGPoint(x: width / 2 + reach * sin(angle(off)), y: -Self.tilt * (1 - depth(off)) / 2) }
        /// `home` is how much they're in their room, where no planet is theirs.
        func radius(_ off: Double, home: Double = 0) -> Double {
            let small = 4.4 + 6.8 * pow((1 + depth(off)) / 2, 1.3)
            return small + (Self.large - small) * exp(-off * off * 1.35) * (1 - home)
        }
        /// The planet under a finger, as its place in `offs`.
        func hit(_ point: CGPoint, _ offs: [Double]) -> Int? {
            func far(_ off: Double) -> Double { let at = place(off); return hypot(at.x - point.x, at.y - point.y) - radius(off) * 0.6 }
            return offs.indices.min { far(offs[$0]) < far(offs[$1]) }.flatMap { far(offs[$0]) < 34 ? $0 : nil }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let orbit = Orbit(width: geo.size.width, count: picker.stops.count - 1)
            TimelineView(.animation(paused: phase != .active || !picker.isShown)) { _ in
                // Read here, so the canvas has something new to draw in every frame.
                let flight = picker.flight, offs = offs, shows = picker.presence, lift = picker.lift, own = picker.suggested - 1
                Canvas { context, size in
                    var context = context
                    context.translateBy(x: 0, y: Self.bleed + Self.base)
                    draw(in: context, orbit, offs, home: flight.home, shows: shows, lift: lift, own: own)
                }
                // Light and lifted planets reach beyond the wheel.
                .padding(.vertical, -Self.bleed)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, isOn, _ in isOn = true }
                .onChanged { drag in
                    if !isTurning, abs(drag.translation.width) > 6 { isTurning = true }
                    if isTurning { picker.roll(by: -drag.translation.width / orbit.step) }
                }
                .onEnded { drag in
                    if isTurning { return picker.spin(speed: -drag.velocity.width / orbit.step) }
                    let point = CGPoint(x: drag.location.x, y: drag.location.y - Self.base)
                    if let n = orbit.hit(point, offs) { picker.go(to: n + 1) }
                })
            // Also when something else has taken the finger away.
            .onChange(of: isTouched) { _, isOn in if !isOn { picker.spin(speed: 0); isTurning = false } }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }

    /// Where the front of it is.
    private static let base: CGFloat = height - 28
    private var offs: [Double] { picker.stops.indices.dropFirst().map(picker.flight.offset) }

    private func draw(in context: GraphicsContext, _ orbit: Orbit, _ offs: [Double], home: Double, shows: Double, lift: Double, own: Int) {
        guard shows > 0.002 else { return }
        // It comes and goes with the planets on it.
        let path = Path(ellipseIn: CGRect(x: orbit.width / 2 - orbit.reach, y: -Orbit.tilt, width: 2 * orbit.reach, height: Orbit.tilt)), line = smooth(0.35, 0.95, shows)
        context.stroke(path, with: .linearGradient(Gradient(colors: [.white.opacity(0.08 * line), .white.opacity(0.30 * line)]), startPoint: CGPoint(x: 0, y: -Orbit.tilt), endPoint: .zero), lineWidth: 1)
        // The nearest come last, so they're in front.
        for n in offs.indices.sorted(by: { orbit.depth(offs[$0]) < orbit.depth(offs[$1]) }) {
            let off = offs[n], near = exp(-off * off * 1.35) * (1 - home), depth = (1 + orbit.depth(off)) / 2
            // They come up one after the other, from the front to the far side.
            let here = min(1.15, max(0, shows * 1.7 - min(0.7, abs(off) * 0.09)))
            let radius = orbit.radius(off, home: home) * (reduceMotion ? 1 : 0.5 + 0.5 * here), at = orbit.place(off)
            var copy = context
            copy.opacity = min(1, here) * min(1, shows) * (0.34 + 0.66 * depth) * (1 - 0.3 * home)
            copy.translateBy(x: at.x, y: at.y - near * (8 + 26 * lift) + (reduceMotion ? 0 : (1 - here) * 16))
            Planet.draw(picker.stops[n + 1], radius, in: copy)
            if n == own {
                var note = copy.resolve(Text(Image(systemName: "music.note")).font(.system(size: 6 + 3.5 * depth, weight: .bold)))
                note.shading = .color(.white)
                copy.draw(note, at: CGPoint(x: 0, y: radius + 5 + 3 * depth))
            }
        }
    }
}

/// Every world as a small planet, in its own colours and with something to know it by.
enum Planet {
    static func draw(_ stop: SpaceStop, _ r: Double, in context: GraphicsContext) {
        func circle(_ r: Double, x: Double = 0, y: Double = 0) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
        guard !stop.isRoom else {
            context.fill(circle(r), with: .color(.white.opacity(0.18)))
            context.stroke(circle(r), with: .color(.white.opacity(0.9)), lineWidth: max(1, r * 0.09))
            guard r > 8 else { return context.fill(circle(r * 0.34), with: .color(.white)) }
            var house = context.resolve(Text(Image(systemName: "house.fill")).font(.system(size: r * 0.86)))
            house.shading = .color(.white)
            return context.draw(house, at: CGPoint(x: 0, y: -r * 0.03))
        }
        let deep = stop.colour(0, 2), body = stop.colour(1), accent = stop.colour(2), glow = stop.colour(3), spark = stop.colour(4)
        let isClose = r > 9
        func ball(_ r: Double, _ colours: [Color], x: Double = 0, y: Double = 0, isLit: Bool = true, _ surface: (inout GraphicsContext) -> Void = { _ in }) {
            let light = CGPoint(x: x - r * 0.42, y: y - r * 0.48)
            context.fill(circle(r, x: x, y: y), with: .radialGradient(Gradient(colors: colours), center: isLit ? light : CGPoint(x: x, y: y), startRadius: 0, endRadius: r * (isLit ? 1.75 : 1)))
            var on = context
            on.clip(to: circle(r, x: x, y: y))
            surface(&on)
            guard isLit else { return }
            on.fill(circle(r * 1.02, x: x, y: y), with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0.45), .init(color: .black.opacity(0.72), location: 1)]), center: light, startRadius: 0, endRadius: r * 1.75))
        }
        func halo(_ colour: Color, _ size: Double, _ much: Double) {
            context.fill(circle(r * size), with: .radialGradient(Gradient(colors: [colour.opacity(much), colour.opacity(0)]), center: .zero, startRadius: r * 0.7, endRadius: r * size))
        }
        /// Half of a tilted ring, behind or in front of the planet.
        func ring(_ size: Double, _ flat: Double, tilt: Double, _ colour: Color, _ width: Double, front: Bool) {
            var copy = context
            copy.rotate(by: .degrees(tilt))
            copy.scaleBy(x: 1, y: flat)
            var half = Path()
            half.addArc(center: .zero, radius: r * size, startAngle: .degrees(front ? 0 : 180), endAngle: .degrees(front ? 180 : 360), clockwise: false)
            // Flattened with everything else, so it's thinner where it turns away.
            copy.stroke(half, with: .color(colour), lineWidth: r * width)
        }
        func ellipse(_ w: Double, _ h: Double) -> Path { Path(ellipseIn: CGRect(x: -w, y: -h, width: 2 * w, height: 2 * h)) }

        switch stop.id {
        case "supernova":
            halo(accent, 2.1, 0.7)
            ball(r, [spark, glow, accent, body], isLit: false)
            if isClose { for (a, size) in [(200.0, 1.24), (20, 1.34)] { context.stroke(Path { $0.addArc(center: .zero, radius: r * size, startAngle: .degrees(a), endAngle: .degrees(a + 115), clockwise: false) }, with: .color(glow.opacity(0.75)), style: StrokeStyle(lineWidth: r * 0.07, lineCap: .round)) } }
        case "pulsar":
            halo(accent, 2, 0.6)
            for way in [-1.0, 1] {
                context.fill(Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: way * r * 0.95, y: -way * r * 1.55)); $0.addLine(to: CGPoint(x: way * r * 0.62, y: -way * r * 1.7)); $0.closeSubpath() },
                             with: .linearGradient(Gradient(colors: [spark, accent.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: way * r * 0.8, y: -way * r * 1.65)))
            }
            ball(r * 0.72, [spark, glow, accent], isLit: false)
        case "mirrorball":
            halo(accent, 1.7, 0.4)
            ball(r, [spark, stop.colour(3, 0.8), accent, body]) { on in
                guard isClose else { return }
                for n in [-0.66, -0.33, 0, 0.33, 0.66] { on.fill(Path(CGRect(x: -r, y: n * r - r * 0.025, width: r * 2, height: r * 0.05)), with: .color(deep.opacity(0.55))) }
                for n in [0.28, 0.62, 0.9] { on.stroke(ellipse(r * n, r * 1.02), with: .color(deep.opacity(0.5)), lineWidth: r * 0.05) }
                on.fill(Path(CGRect(x: -r * 0.6, y: -r * 0.64, width: r * 0.3, height: r * 0.29)), with: .color(.white.opacity(0.95)))
                on.fill(Path(CGRect(x: r * 0.04, y: -r * 0.31, width: r * 0.23, height: r * 0.29)), with: .color(.white.opacity(0.6)))
            }
        case "midnight":
            ring(1.62, 0.24, tilt: -16, glow, 0.2, front: false)
            ball(r * 0.92, [stop.colour(1, 1.7), body, deep])
            ring(1.62, 0.24, tilt: -16, glow, 0.2, front: true)
        case "orrery":
            ring(1.5, 0.42, tilt: 24, accent, 0.07, front: false); ring(1.15, 0.3, tilt: -30, glow, 0.07, front: false)
            ball(r * 0.66, [spark, glow, accent, body])
            ring(1.5, 0.42, tilt: 24, accent, 0.07, front: true); ring(1.15, 0.3, tilt: -30, glow, 0.07, front: true)
            context.fill(circle(r * 0.17, x: r * 1.32, y: r * 0.72), with: .color(spark)); context.fill(circle(r * 0.12, x: -r * 0.98, y: r * 0.6), with: .color(glow))
        case "aurora":
            halo(body, 1.7, 0.35)
            ball(r, [stop.colour(0, 5), deep]) { on in
                on.addFilter(.blur(radius: r * 0.11))
                for (x, w, c) in [(-0.55, 0.34, body), (-0.08, 0.42, stop.colour(1, 1.2)), (0.42, 0.36, accent)] {
                    on.fill(Path { $0.move(to: CGPoint(x: (x - w / 2) * r, y: -r)); $0.addQuadCurve(to: CGPoint(x: (x + 0.1 - w / 2) * r, y: r * 0.55), control: CGPoint(x: (x + 0.3) * r, y: -r * 0.2)); $0.addLine(to: CGPoint(x: (x + 0.1 + w / 2) * r, y: r * 0.4)); $0.addQuadCurve(to: CGPoint(x: (x + w / 2) * r, y: -r), control: CGPoint(x: (x + 0.3 + w) * r, y: -r * 0.2)) },
                            with: .linearGradient(Gradient(colors: [c.opacity(0.15), c]), startPoint: CGPoint(x: 0, y: -r), endPoint: CGPoint(x: 0, y: r * 0.45)))
                }
            }
        case "velvet":
            halo(accent, 1.7, 0.4)
            ball(r, [glow, accent, body]) { on in
                for n in 0..<4 { let y = (Double(n) * 0.5 - 0.8) * r
                    on.stroke(Path { $0.move(to: CGPoint(x: -r, y: y + r * 0.35)); $0.addCurve(to: CGPoint(x: r, y: y - r * 0.2), control1: CGPoint(x: -r * 0.2, y: y - r * 0.5), control2: CGPoint(x: r * 0.2, y: y + r * 0.7)) }, with: .color(body.opacity(0.6)), lineWidth: r * 0.13) }
            }
        case "eclipse":
            halo(accent, 2, 0.75)
            context.fill(circle(r), with: .color(.black))
            context.stroke(circle(r * 0.97), with: .linearGradient(Gradient(colors: [spark, accent, stop.colour(1, 2)]), startPoint: CGPoint(x: -r, y: -r), endPoint: CGPoint(x: r, y: r)), lineWidth: max(1, r * 0.13))
            if isClose { ring(1.55, 0.16, tilt: -14, spark, 0.16, front: true) }
        case "boombox":
            context.fill(circle(r), with: .color(stop.colour(0, 1.4)))
            for n in [0.9, 0.78, 0.66, 0.54] where isClose { context.stroke(circle(r * n), with: .color(.white.opacity(0.16)), lineWidth: r * 0.03) }
            for a in [-62.0, 118] { context.fill(Path { $0.move(to: .zero); $0.addArc(center: .zero, radius: r * 0.98, startAngle: .degrees(a), endAngle: .degrees(a + 34), clockwise: false) }, with: .color(stop.colour(1, 1.4).opacity(0.55))) }
            context.stroke(circle(r), with: .color(stop.colour(1, 1.8)), lineWidth: max(0.8, r * 0.06))
            context.fill(circle(r * 0.42), with: .color(stop.colour(3))); context.fill(circle(r * 0.09), with: .color(deep))
        case "campfire":
            ball(r, [stop.colour(1, 2.4), body, deep]) { on in
                on.fill(circle(r * 1.2, y: r * 1.1), with: .radialGradient(Gradient(colors: [glow, accent, accent.opacity(0)]), center: CGPoint(x: 0, y: r * 1.1), startRadius: 0, endRadius: r * 1.15))
                for (x, y, s) in [(-0.4, -0.5, 0.07), (0.2, -0.62, 0.05), (0.45, -0.2, 0.06), (-0.1, -0.15, 0.045)] { on.fill(circle(r * s, x: x * r, y: y * r), with: .color(spark)) }
            }
            halo(accent, 1.5, 0.3)
        case "twinsuns":
            halo(accent, 1.9, 0.6)
            ball(r * 0.82, [spark, glow, accent], x: -r * 0.24, y: r * 0.1, isLit: false)
            ball(r * 0.46, [spark, glow, body], x: r * 0.68, y: -r * 0.52, isLit: false)
        case "retrosun":
            halo(accent, 1.8, 0.5)
            context.fill(circle(r), with: .linearGradient(Gradient(colors: [spark, accent, body]), startPoint: CGPoint(x: 0, y: -r), endPoint: CGPoint(x: 0, y: r)))
            var cut = context
            cut.clip(to: circle(r))
            for (y, h) in [(0.02, 0.07), (0.27, 0.1), (0.53, 0.13), (0.8, 0.17)] { cut.fill(Path(CGRect(x: -r, y: y * r, width: 2 * r, height: h * r)), with: .color(deep)) }
        case "bubblegum":
            ball(r, [spark, stop.colour(1, 1.1), body]) { on in
                on.rotate(by: .degrees(-32))
                for (y, c) in [(-0.62, accent), (0.0, glow), (0.6, accent)] { on.fill(Path(CGRect(x: -r * 1.2, y: (y - 0.13) * r, width: r * 2.4, height: r * 0.27)), with: .color(c)) }
            }
            context.fill(ellipse(r * 0.26, r * 0.15).applying(CGAffineTransform(rotationAngle: -0.7).translatedBy(x: -r * 0.02, y: -r * 0.66)), with: .color(.white.opacity(0.9)))
        case "snowglobe":
            halo(glow, 1.6, 0.35)
            ball(r, [stop.colour(4, 0.9), stop.colour(1, 1.6), body]) { on in
                on.fill(ellipse(r * 1.1, r * 0.5).offsetBy(dx: 0, dy: r * 0.92), with: .color(.white.opacity(0.95)))
                for (x, y, s) in [(-0.45, -0.05, 0.1), (0.05, -0.45, 0.08), (0.42, 0.1, 0.1), (0.5, -0.4, 0.06), (-0.1, 0.18, 0.07)] { on.fill(circle(r * s, x: x * r, y: y * r), with: .color(.white)) }
            }
            context.stroke(circle(r * 0.98), with: .color(.white.opacity(0.75)), lineWidth: max(0.7, r * 0.05))
        case "fireworks":
            halo(accent, 1.8, 0.45)
            for n in 0..<12 {
                let a = Double(n) / 12 * 2 * .pi, c = n.isMultiple(of: 3) ? accent : glow, long = n.isMultiple(of: 2) ? 1.12 : 0.84, dot = CGPoint(x: cos(a) * r * long, y: sin(a) * r * long)
                context.stroke(Path { $0.move(to: CGPoint(x: cos(a) * r * 0.3, y: sin(a) * r * 0.3)); $0.addLine(to: dot) }, with: .color(c), style: StrokeStyle(lineWidth: r * 0.09, lineCap: .round))
                if isClose { context.fill(circle(r * 0.09, x: dot.x, y: dot.y), with: .color(spark)) }
            }
            context.fill(circle(r * 0.2), with: .color(spark))
        case "whale":
            halo(accent, 1.6, 0.3)
            ball(r, [glow, accent, body, deep]) { on in
                // A tail going under.
                let tail = Path { $0.move(to: CGPoint(x: 0, y: r * 0.95)); $0.addQuadCurve(to: CGPoint(x: -r * 0.66, y: -r * 0.3), control: CGPoint(x: -r * 0.02, y: r * 0.02)); $0.addQuadCurve(to: CGPoint(x: 0, y: -r * 0.02), control: CGPoint(x: -r * 0.2, y: -r * 0.4)); $0.addQuadCurve(to: CGPoint(x: r * 0.66, y: -r * 0.3), control: CGPoint(x: r * 0.2, y: -r * 0.4)); $0.addQuadCurve(to: CGPoint(x: 0, y: r * 0.95), control: CGPoint(x: r * 0.02, y: r * 0.02)) }
                on.fill(tail, with: .color(spark.opacity(0.92)))
            }
        case "rain":
            let drop = Path { $0.move(to: CGPoint(x: 0, y: -r * 1.12)); $0.addCurve(to: CGPoint(x: 0, y: r), control1: CGPoint(x: r * 0.5, y: -r * 0.3), control2: CGPoint(x: r * 1.45, y: r)); $0.addCurve(to: CGPoint(x: 0, y: -r * 1.12), control1: CGPoint(x: -r * 1.45, y: r), control2: CGPoint(x: -r * 0.5, y: -r * 0.3)) }
            halo(accent, 1.5, 0.3)
            context.fill(drop, with: .linearGradient(Gradient(colors: [spark.opacity(0.9), stop.colour(1, 2.2), glow]), startPoint: CGPoint(x: 0, y: -r), endPoint: CGPoint(x: 0, y: r)))
            context.fill(circle(r * 0.15, x: -r * 0.28, y: r * 0.22), with: .color(.white.opacity(0.9)))
        case "powder":
            for (x, y, s, c) in [(-0.42, 0.22, 0.72, body), (0.46, 0.3, 0.66, accent), (0.02, -0.42, 0.7, glow), (0.04, 0.12, 0.46, spark)] {
                context.fill(circle(r * s, x: x * r, y: y * r), with: .radialGradient(Gradient(stops: [.init(color: c, location: 0), .init(color: c.opacity(0.8), location: 0.5), .init(color: c.opacity(0), location: 1)]), center: CGPoint(x: x * r, y: y * r), startRadius: 0, endRadius: r * s))
            }
        case "arcade":
            halo(accent, 1.7, 0.4)
            // A planet of blocks, lit from the upper left.
            let side = r * 2 / 6
            for y in 0..<6 { for x in 0..<6 where hypot(Double(x) - 2.5, Double(y) - 2.5) < 3.1 {
                let light = Double(x + y) / 10, c = light < 0.25 ? spark : light < 0.5 ? glow : light < 0.78 ? accent : body
                context.fill(Path(CGRect(x: -r + Double(x) * side, y: -r + Double(y) * side, width: side * 0.9, height: side * 0.9)), with: .color(c))
            } }
        default:
            ring(1.5, 0.3, tilt: 20, glow, 0.13, front: false)
            ball(r * 0.86, [spark, accent, body])
            ring(1.5, 0.3, tilt: 20, glow, 0.13, front: true)
        }
    }
}

/// Shows the current world and opens the wheel with all of them.
struct SpaceButton: View {
    let picker: SpacePicker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let stop = current
        Button { picker.toggle() } label: {
            HStack(spacing: 6) {
                Canvas { context, size in
                    var copy = context
                    copy.translateBy(x: size.width / 2, y: size.height / 2)
                    Planet.draw(stop, 8.5, in: copy)
                }
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
                Text(stop.name)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .rotationEffect(.degrees(picker.isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(.leading, 10)
            .padding(.trailing, 13)
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(depth: 0.95))
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : MaiTaste.Motion.morph, value: picker.isOpen)
        .animation(.easeInOut(duration: 0.2), value: stop.id)
        .sensoryFeedback(.selection, trigger: picker.isOpen)
        .accessibilityLabel("Worlds")
        .accessibilityValue(stop.name)
        .accessibilityHint(picker.isOpen ? "Hides the worlds." : "Shows all worlds to choose from.")
        .environment(\.colorScheme, .dark)
    }

    private var current: SpaceStop {
        if let choice = picker.choice { return choice }
        if picker.stops.indices.contains(picker.landed), !picker.stops[picker.landed].isRoom {
            return picker.stops[picker.landed]
        }
        if picker.stops.indices.contains(picker.suggested) {
            return picker.stops[picker.suggested]
        }
        return picker.stops.first ?? .room
    }
}

/// Everything somebody can touch: the wheel, their own room, and the way back to the song.
struct SpaceChoices: View {
    let picker: SpacePicker
    /// Where Juju isn't.
    var side = HorizontalAlignment.center
    /// How much of the screen's width a finger crosses from one world to the next.
    static let reach = 0.62
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOpen = picker.isOpen, isChosen = isOpen && picker.choice != nil, teaches = isOpen && picker.teaches
        VStack(alignment: side, spacing: 8) {
            if teaches {
                Text("Or hold an arm out and sweep it across")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                    .padding(.horizontal, 24)
                    .transition(.opacity)
            }
            HStack(spacing: 10) {
                if isOpen { room }
                if isChosen { song }
            }
            .padding(.horizontal, 18)
            .accessibilityHidden(true)
            SpaceWheel(picker: picker).allowsHitTesting(isOpen)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : MaiTaste.Motion.morph, value: isOpen)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : MaiTaste.Motion.morph, value: isChosen)
        .animation(.easeInOut(duration: 0.25), value: teaches)
        .environment(\.colorScheme, .dark)
        // The wheel comes and goes. For whoever can't see it, or works with a switch, this stays.
        .background { SpaceDial(picker: picker) }
        .sensoryFeedback(.selection, trigger: picker.ticks)
    }

    private var arrival: AnyTransition { reduceMotion ? .opacity : .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity) }

    /// Their own room, without any space. It's a button, so nobody loses the world by accident.
    private var room: some View {
        let isHome = picker.choice?.isRoom == true
        return Button { picker.goHome() } label: {
            Image(systemName: "house.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isHome ? .black : .white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .glassEffect(isHome ? .regular.tint(.white).interactive() : .regular.interactive(), in: .circle)
        .animation(.easeOut(duration: 0.2), value: isHome)
        .transition(arrival)
    }

    private var song: some View {
        Button { picker.followTheSong() } label: {
            Label("Follow the song", systemImage: "music.note")
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(depth: 0.95))
        .glassEffect(.regular.interactive(), in: .capsule)
        .transition(arrival)
    }
}

/// The same choice as one dial: up and down for the next world, and two shortcuts.
private struct SpaceDial: View {
    let picker: SpacePicker

    var body: some View {
        Color.clear
            .accessibilityElement()
            .accessibilityLabel("World")
            .accessibilityValue(value)
            .accessibilityHint("The song chooses it, unless you do.")
            .accessibilityAdjustableAction { way in
                switch way {
                case .increment: picker.go(to: picker.flight.neighbour(1))
                case .decrement: picker.go(to: picker.flight.neighbour(-1))
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Follow the song") { picker.followTheSong() }
            .accessibilityAction(named: "My room") { picker.go(to: 0) }
    }

    private var value: String {
        let name = picker.stops[picker.landed].name
        return picker.choice == nil && picker.landed == picker.suggested ? String(localized: "\(name), follows the song") : name
    }
}

/// How much alike the music of two worlds is, for their order on the wheel.
enum SpaceKin {
    /// From acoustic to electronic, from calm to wild, from dark to playful.
    private static let sound: [String: SIMD3<Double>] = [
        "supernova": [0.35, 0.95, 0.25], "pulsar": [1, 0.85, 0.35], "mirrorball": [0.7, 0.7, 0.85], "midnight": [0.15, 0.3, 0.35], "orrery": [0, 0.15, 0.3],
        "aurora": [0.65, 0.05, 0.35], "velvet": [0.35, 0.35, 0.55], "eclipse": [0.7, 0.7, 0.15], "boombox": [0.6, 0.65, 0.4], "campfire": [0.05, 0.2, 0.5],
        "twinsuns": [0.4, 0.55, 0.9], "retrosun": [0.85, 0.6, 0.6], "bubblegum": [0.8, 0.75, 1], "snowglobe": [0.2, 0.3, 0.9], "fireworks": [0.75, 0.9, 0.9],
        "whale": [0.4, 0.4, 0.3], "rain": [0.25, 0.1, 0.15], "powder": [0.6, 0.85, 1], "arcade": [1, 0.8, 0.8], "stardust": [0.5, 0.4, 0.5]
    ]

    static func distance(_ one: String, _ other: String) -> Double {
        // Guitars or machines says more about a song than how loud it is.
        let middle = SIMD3(0.5, 0.5, 0.5), gap = ((sound[one] ?? middle) - (sound[other] ?? middle)) * SIMD3(1.4, 0.8, 0.8)
        // Christmas, New Year and the unknown have their songs. Next to all others they come last.
        return (gap * gap).sum().squareRoot() + (["snowglobe", "fireworks", "stardust"].contains(other) ? 0.35 : 0)
    }
}

/// The lower half of a folded phone, flat on the table: the ground they stand on, coming closer.
/// On every beat a ring of light spreads from their feet and one from Juju's, in the light of the world.
struct SpaceGround: View {
    let session: DanceSession, picker: SpacePicker
    /// The light of their own room.
    let hue: Double
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("mai.companion") private var savedLook = Data()

    var body: some View {
        let look = (try? JSONDecoder().decode(CompanionLook.self, from: savedLook)) ?? CompanionLook(), rgb = look.pads.rgb(SIMD3(0.4, 0.6, 1))
        let home = Light(hue, Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z)))
        TimelineView(.animation(minimumInterval: session.pace, paused: phase != .active)) { _ in
            // Read here, so the canvas has something new to draw in every frame.
            let floor = session.floor, partner = floor.partner, frame = floor.frame, flight = picker.flight
            let light = Light(picker.stops[flight.from], home).mixed(with: Light(picker.stops[flight.to], home), flight.through)
            Canvas { context, size in
                func across(_ x: Float) -> CGFloat { CGFloat((x - frame.left) / max(0.01, frame.width)) * size.width }
                // Brightest at the fold, where it goes on in the picture above.
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(stops: [
                    .init(color: light.near.opacity(light.shows), location: 0), .init(color: light.far.opacity(light.shows), location: 0.5), .init(color: .black, location: 1)
                ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                let energy = Double(partner.energy)
                rings(context, size, at: across(floor.standing.x), light.juju, partner.beats, energy)
                if !partner.isGone { rings(context, size, at: across(floor.dancer.centre), light.yours, partner.beats, energy) }
            }
        }
        .background(.black)
        .accessibilityHidden(true)
    }

    private struct Light {
        var near: Color, far: Color, yours: Color, juju: Color, shows = 1.0

        /// In their own room it's dark, with the light of the song and of Juju's pads.
        init(_ hue: Double, _ pads: Color) { (near, far, yours, juju, shows) = (.black, .black, Color(hue: hue, saturation: 0.72, brightness: 1), pads, 0) }

        init(_ stop: SpaceStop, _ home: Light) {
            guard !stop.isRoom else { self = home; return }
            (near, far, yours, juju) = (stop.colour(1, 0.5), stop.colour(0, 1.6), stop.colour(3), stop.colour(2))
        }

        func mixed(with other: Light, _ t: Double) -> Light {
            var new = self
            (new.near, new.far) = (near.mix(with: other.near, by: t), far.mix(with: other.far, by: t))
            (new.yours, new.juju, new.shows) = (yours.mix(with: other.yours, by: t), juju.mix(with: other.juju, by: t), shows + (other.shows - shows) * t)
            return new
        }
    }

    private func rings(_ context: GraphicsContext, _ size: CGSize, at x: CGFloat, _ color: Color, _ beats: Double, _ energy: Double) {
        var context = context
        context.blendMode = .plusLighter
        // Lying flat on the table, seen from where they dance.
        context.translateBy(x: x, y: 0)
        context.scaleBy(x: 1, y: 0.62)
        func ring(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)) }
        let pool = size.width * 0.42
        context.fill(ring(pool), with: .radialGradient(Gradient(colors: [color.opacity(0.26 + 0.34 * energy), color.opacity(0)]), center: .zero, startRadius: 0, endRadius: pool))
        guard !reduceMotion else { return }
        let since = beats - beats.rounded(.down), lasts = 3
        for beat in 0..<lasts {
            let age = (Double(beat) + since) / Double(lasts), fade = pow(1 - age, 1.7) * min(1, age * 14)
            let radius = size.width * (0.05 + (0.34 + 0.3 * energy) * (1 - pow(1 - age, 1.8)))
            context.stroke(ring(radius), with: .color(color.opacity(fade * (0.12 + 0.88 * energy))), lineWidth: 2 + (5 + 9 * energy) * (1 - age))
        }
    }
}

// MARK: - The Director

/// The Director behind the picker. Before the dance, and in “My room”, there's no space at all.
@MainActor
final class DirectedSpace: SpaceScenery {
    private(set) var worlds = [SpaceStop]()
    /// From zero on.
    var isOn = false { didSet { director.isHome = !isOn || prefersRoom } }
    private let director: SpaceDirector, song: () -> Track?
    private var prefersRoom = false, sorted: (world: String, song: String?)?

    init(_ director: SpaceDirector, song: @escaping () -> Track?) {
        (self.director, self.song) = (director, song)
        director.isHome = true
        sort()
    }

    /// The song's own world, then the ones its styles vote for, then those that sound most like it.
    private func sort() {
        let first = director.suggested.id, song = song()
        guard sorted?.world != first || sorted?.song != song?.id else { return }
        sorted = (first, song?.id)
        var votes = [String: Double]()
        for (style, weight) in song.map({ SpaceDirector.know($0).styles }) ?? [:] {
            for (world, share) in SpaceAtlas.home(of: style) { votes[world, default: 0] += share * weight }
        }
        let most = max(1e-6, votes.values.max() ?? 0)
        func distance(_ id: String) -> Double { id == first ? -9 : SpaceKin.distance(first, id) - 0.7 * (votes[id] ?? 0) / most }
        worlds = SpaceWorld.all.sorted { (distance($0.id), $0.id) < (distance($1.id), $1.id) }
            .map { SpaceStop(id: $0.id, name: String(localized: String.LocalizationValue($0.name)), colours: $0.colours) }
    }

    private func stop(_ world: SpaceWorld) -> SpaceStop { worlds.first { $0.id == world.id } ?? worlds[0] }
    private func world(_ stop: SpaceStop) -> SpaceWorld? { SpaceWorld.named(stop.id) }

    var place: (from: SpaceStop, to: SpaceStop, through: Double) {
        sort()
        let here = stop(director.world)
        guard let flight = director.flight else { let at = director.isHome ? .room : here; return (at, at, 0) }
        return switch flight.kind {
        case .liftOff: (.room, here, Double(flight.through))
        case .landing: (here, .room, Double(flight.through))
        case .passage: (here, director.next.map { stop($0.world) } ?? here, Double(flight.through))
        }
    }

    func hold(_ from: SpaceStop, _ to: SpaceStop, through: Double) { director.hold(world(from), world(to), through: Float(through)) }

    func choose(_ stop: SpaceStop?) {
        prefersRoom = stop?.isRoom == true
        if !prefersRoom { director.choose(stop.flatMap(world)) }
        director.isHome = !isOn || prefersRoom
    }
}
