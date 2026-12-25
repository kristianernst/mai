import Foundation
import simd
import UIKit

/// A song as the stage hands it over. It costs nothing to make, so it can be made for every picture.
/// Another `id` is another song.
struct SpaceSong: Equatable, Sendable {
    let track: Track?
    init(_ track: Track?) { self.track = track }
    var id: String { track?.id ?? "" }
}

/// Decides which world a song gets, in which colours, and when one world turns into the next, and
/// fills in everything about the music that a picture needs. It never draws anything.
@MainActor
final class SpaceDirector {
    /// Which world is on screen. While it changes, `next` is the one that's coming.
    var world: SpaceWorld { now.world }
    var next: (world: SpaceWorld, through: Float)? { coming.map { ($0.world, Float(through)) } }
    /// What `Change.metal` draws right now: the way into space, from one world to the next, or home. Nil while nothing changes.
    /// `through` is its `how.x`, and the raw value of the kind its `how.z`. Only a passage needs both worlds.
    var flight: (kind: Flight, through: Float)? {
        if coming != nil { return (.passage, Float(through)) }
        return lift <= 0 || lift >= 1 ? nil : (way, Float(way == .landing ? 1 - lift : lift))
    }
    enum Flight: Int, Sendable { case passage = 0, liftOff = 1, landing = 3 }

    /// What the song wants, also while somebody has chosen another one.
    private(set) var suggested = SpaceWorld.unknown
    /// Where it's going, or already is.
    var goal: SpaceWorld { chosen ?? suggested }
    /// Whether a world can be drawn yet. Nobody flies into one that isn't there.
    var isReady: (SpaceWorld) -> Bool = { _ in true }
    /// Their own room, without any space. It's home until somebody lifts off.
    var isHome = true { didSet { letGo() } }
    /// How much of the room has given way, 0 to 1.
    var veil: Float { Float(lift * lift * (3 - 2 * lift)) }
    /// Reduce Motion.
    var isCalm: Bool { didSet { score.isCalm = isCalm } }

    /// One world for one song. The next song flies into a new one, even if it's the same kind of world.
    fileprivate struct Scene {
        var world: SpaceWorld, song: String, seed: Float
        /// In OKLab, on their way to `goal`.
        var colours: [SIMD3<Float>], goal: [SIMD3<Float>]
        /// Where its clocks begin: seconds, beats and the way they've flown.
        var zero = SIMD3<Double>.zero
        /// When it could first be seen.
        var began = 0.0
        var key = SpaceKey(seed: 0.37)
        /// Drops that were over before it began. They're none of its business.
        var old = 0
    }

    private var now: Scene, coming: Scene?
    /// How far into the change, how fast it goes, and the beat it opens on.
    private var through = 0.0, pace = 1.0, opening: Double?, wish = ""
    /// How many beats the change takes. Nil when nobody hears one, then it's `change` seconds.
    private var beatsLong: Double?, counted = 0.0
    private var chosen: SpaceWorld?, isHeld = false, wasHeld = false
    /// How much of the way into space, before it's made soft.
    private var lift = 0.0, way = Flight.liftOff
    private var song: SpaceSong?, seed: Float = 0, tint: SpaceTint?, painting: Task<Void, Never>?
    private(set) var score = SpaceScore()
    private var last: Double?, drops = 0
    private let look: @MainActor (Track) -> SongNature, cover: @MainActor (URL) async -> UIImage?

    static let change = 2.6, open = 0.4

    init(isCalm: Bool = false, look: @escaping @MainActor (Track) -> SongNature = SpaceDirector.know,
         cover: @escaping @MainActor (URL) async -> UIImage? = { await ArtworkCache.shared.image(for: $0) }) {
        (self.isCalm, self.look, self.cover) = (isCalm, look, cover)
        let colours = SpaceWorld.unknown.colours.map(SpaceTint.lab)
        now = Scene(world: .unknown, song: "", seed: 0.37, colours: colours, goal: colours)
        score.isCalm = isCalm
    }

    /// Everything the phone knows about a song, without asking anybody. About a millisecond, once for each song.
    static func know(_ track: Track) -> SongNature { SongNature(track, facts: shop.facts(for: track), ear: .shared) }
    private static let shop = RecordShop()

    // MARK: - Every picture

    /// `tempo` is in beats a second. Nil levels while a song plays mean that nobody can hear it, because the service plays it.
    /// `hasBeat` is false while nobody, neither the song nor the dancer, gives one.
    func hear(_ song: SpaceSong, levels: SIMD3<Float>?, beats: Double, tempo: Double, dance: Float, at time: Double, isPlaying: Bool = true, hasBeat: Bool = true) {
        let dt = min(0.1, max(0, time - (last ?? time)))
        last = time
        if song.id != self.song?.id { begin(song, at: time) }
        score.rush = coming == nil || isHeld ? 0 : Self.rush(through)
        score.hear(levels, beats: beats, tempo: tempo, dance: dance, at: time, isPlaying: isPlaying)
        let gone = score.beats - counted
        counted = score.beats
        let isDrop = score.drops != drops && !isCalm
        drops = score.drops
        if !isHeld {
            turn(dt, beats: gone, hasBeat: hasBeat && isPlaying && !isCalm)
            // One flight at a time. Whoever wants to go home in the middle of one gets there sooner.
            if coming == nil { travel(isHome ? -dt : dt) }
        }
        now.blend(dt, beats: score.beats, isDrop: isDrop)
        coming?.blend(dt, beats: score.beats, isDrop: isDrop)
    }

    /// Into space or home. Turning round halfway is the same flight backwards.
    private func travel(_ dt: Double) {
        if lift <= 0 { way = .liftOff } else if lift >= 1 { way = .landing }
        lift = min(1, max(0, lift + dt / Self.change))
    }

    /// Everything holds its breath before the opening, then lets go.
    private static func rush(_ x: Double) -> Float {
        func soft(_ a: Double, _ b: Double) -> Double { let k = min(1, max(0, (x - a) / (b - a))); return k * k * (3 - 2 * k) }
        return Float(x < open ? 1.2 * soft(0, 0.2) * (1 - soft(0.26, 0.37)) : 2.4 * exp((open - x) * 6))
    }

    /// Everything about the music, the colours and `veil.x`. `next` is for the world that's coming.
    func fill(_ frame: inout SpaceFrame, next isNext: Bool, at time: Double) {
        let scene = isNext ? coming ?? now : now, clocks = clocks - scene.zero
        // Both phases come from the beat as the shaders see it, or they'd disagree about it for one picture.
        let beat = Float(clocks.y), bar = beat / 4
        frame.time.x = Float(clocks.x)
        frame.time.y = Float(max(0, time - scene.began))
        frame.time.z = Float(clocks.z)
        frame.time.w = scene.seed
        frame.beat = SIMD4(beat - beat.rounded(.down), beat, bar - bar.rounded(.down), Float(score.tempo))
        frame.sound = score.sound
        // The free place next to the head. Never 0, which means that nobody knows.
        frame.head.w = score.drops > scene.old ? max(0.001, score.sinceDrop) : 999
        frame.mood = SIMD4(score.energy, score.dance, score.drop, score.hush)
        frame.veil.x = veil
        frame.wear(shine(scene).map(SpaceTint.linear))
    }

    /// The colours in the key they're in right now. The more energy, the more colour. A quiet song is deeper, never grey.
    private func shine(_ scene: Scene) -> [SIMD3<Float>] {
        let limit = SpaceAtlas.keys[scene.world.id] ?? -0.6...0.6, energy = score.energy
        let angle = scene.key.angle * (scene.key.angle < 0 ? -limit.lowerBound : limit.upperBound)
        return scene.colours.enumerated().map { i, colour in
            SpaceTint.turned(colour, by: angle, chroma: 1 + 0.25 * energy, light: (1...3).contains(i) ? 0.9 + 0.1 * min(1, energy / 0.5) : 1)
        }
    }

    /// For somebody who only knows the world. With the same world twice, it's the one that's here.
    func fill(_ frame: inout SpaceFrame, as world: SpaceWorld, at time: Double) {
        fill(&frame, next: world != now.world && world == coming?.world, at: time)
    }

    private var clocks: SIMD3<Double> { SIMD3(score.seconds, score.beats, score.travel) }
    /// After 1024 a clock starts again, in a new scene, where nobody sees it jump. Beats only by whole bars.
    private var zero: SIMD3<Double> {
        var zero = now.zero
        for i in 0..<3 where clocks[i] - zero[i] >= 1024 { zero[i] = i == 1 ? (clocks[i] / 4).rounded(.down) * 4 : clocks[i] }
        return zero
    }

    // MARK: - Songs

    private func begin(_ song: SpaceSong, at time: Double) {
        self.song = song
        let nature = song.track.map(look) ?? SongNature()
        suggested = SpaceWorld.named(SpaceAtlas.world(for: nature, among: Set(SpaceWorld.all.map(\.id)))) ?? .unknown
        (seed, tint) = (nature.seed, nil)
        score.begin(nature: nature.liveliness, at: time)
        painting?.cancel()
        painting = song.track?.artworkURL.map { url in
            Task { [weak self, cover] in
                guard let image = await cover(url)?.cgImage, let tint = await Self.read(image), !Task.isCancelled else { return }
                self?.wear(tint, for: song.id)
            }
        }
        if isHeld {
            // Somebody has the worlds in their hand. They stay where they are and only change their colours.
            now.song = song.id
            coming?.song = song.id
        }
    }

    @concurrent private static func read(_ image: CGImage) async -> SpaceTint? { SpaceTint(image) }

    /// A cover often comes a moment after its song. Whatever is on screen by then takes the colours on slowly.
    private func wear(_ tint: SpaceTint, for id: String) {
        guard id == song?.id else { return }
        self.tint = tint
        if now.song == id {
            now.goal = dressed(now.world)
            // While the room hides the world, its whole palette can be ready for lift-off.
            if lift == 0 { now.colours = now.goal }
        }
        if coming?.song == id { coming!.goal = dressed(coming!.world) }
    }

    private func dressed(_ world: SpaceWorld) -> [SIMD3<Float>] {
        let own = world.colours.map(SpaceTint.lab)
        return tint?.dress(own, share: SpaceAtlas.takes[world.id] ?? 0.8, wholly: world.id == "stardust") ?? own
    }
    private func scene(_ world: SpaceWorld) -> Scene {
        let colours = dressed(world)
        return Scene(world: world, song: song?.id ?? "", seed: seed, colours: colours, goal: colours, zero: zero, began: last ?? 0, key: SpaceKey(seed: seed), old: score.drops - (score.drop > 0 ? 1 : 0))
    }

    // MARK: - From one world to the next

    /// This world and no other, until it's nil. Then the song decides again.
    func choose(_ world: SpaceWorld?) {
        chosen = world
        letGo()
    }

    private func letGo() {
        wasHeld = wasHeld || isHeld
        isHeld = false
    }

    /// Exactly this mix, for as long as somebody has it in their hand. Nil is the room.
    func hold(_ from: SpaceWorld?, _ to: SpaceWorld?, through: Float) {
        let share = Double(min(1, max(0, through))), known = [now] + (coming.map { [$0] } ?? [])
        func scene(_ world: SpaceWorld) -> Scene { known.first { $0.world == world && $0.song == song?.id } ?? self.scene(world) }
        isHeld = true
        (pace, opening) = (1, nil)
        guard let first = from ?? to else { (coming, self.through, lift) = (nil, 0, 0); return }
        let one = scene(first), other = from == nil || from == to ? nil : to.map(scene)
        (now, coming, self.through) = (one, other, other == nil ? 0 : share)
        // Turned back into what `fill` makes of it, so what they see is exactly their share.
        let shown = from == nil ? share : to == nil ? 1 - share : 1
        way = from == nil ? .liftOff : .landing
        lift = shown <= 0 ? 0 : shown >= 1 ? 1 : 0.5 - sin(asin(1 - 2 * shown) / 3)
    }

    private func turn(_ dt: Double, beats gone: Double, hasBeat: Bool) {
        guard let song else { return }
        let goal = goal
        func isGoal(_ scene: Scene) -> Bool { scene.world == goal && scene.song == song.id }
        // Nobody sees it, so there's nothing to fly through.
        if lift <= 0 {
            if !isGoal(now) { now = scene(goal) }
            // Time begins when space opens.
            (now.zero, now.began) = (SIMD3(score.seconds, (score.beats / 4).rounded(.down) * 4, score.travel), last ?? 0)
            return land()
        }

        if let there = coming {
            // Something else by now? Turn round if it's behind them, or get there sooner and go on from there.
            let isBack = !isGoal(there) && isGoal(now)
            let rate = isBack ? -1.6 : !isGoal(there) || isHome ? 2.2 : wasHeld ? 1.6 : 1
            pace += (rate - pace) * (1 - exp(-dt * 9))
            // By the beat, so it opens on one even if the song slows down a little.
            through = through + ((hasBeat && score.spin >= 1 ? beatsLong.map { gone / $0 } : nil) ?? dt / Self.change) * pace
            if through >= 1 { now = there; land() } else if through <= 0, pace < 0 { land() }
            return
        }

        // A song that ends while they lift off or land has to wait.
        guard !isGoal(now), lift >= 1, !isHome, isReady(goal) else { opening = nil; return }
        guard hasBeat else { (coming, beatsLong) = (scene(goal), nil); return }
        // The way to the opening is a whole number of half beats, as near to a second as it gets.
        let half = 0.5 / max(0.5, score.tempo), before = max(1, (Self.change * Self.open / half).rounded()) / 2
        let wish = goal.id + "|" + song.id
        if opening == nil || wish != self.wish { (opening, self.wish) = (moment(after: before, onBar: now.song != song.id), wish) }
        guard let opening, score.beats >= opening - before else { return }
        // It began between two pictures.
        (coming, beatsLong, through) = (scene(goal), before / Self.open, min(0.05, (score.beats - opening + before) * Self.open / before))
        self.opening = nil
    }

    private func land() { (coming, through, pace, opening, wasHeld, beatsLong) = (nil, 0, 1, nil, false, nil) }

    /// The one of a bar, or any beat if somebody's waiting or the bar is too far away.
    private func moment(after before: Double, onBar: Bool) -> Double {
        let soonest = score.beats + before, bar = (soonest / 4).rounded(.up) * 4
        return onBar && (bar - soonest) / max(0.5, score.tempo) < 2.4 ? bar : soonest.rounded(.up)
    }
}

private extension SpaceDirector.Scene {
    mutating func blend(_ dt: Double, beats: Double, isDrop: Bool) {
        key.advance(to: beats, isDrop: isDrop)
        guard colours != goal else { return }
        let k = Float(1 - exp(-dt * 2.2))
        for i in colours.indices where i < goal.count { colours[i] += (goal[i] - colours[i]) * k }
        if zip(colours, goal).allSatisfy({ simd_distance($0, $1) < 0.0005 }) { colours = goal }
    }
}
