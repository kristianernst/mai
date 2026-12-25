import os
import QuartzCore
import SwiftUI

/// One dance, from the first look at the camera to the video at the end.
@MainActor
@Observable
final class DanceSession {
    enum Step: Equatable {
        /// Once, before the camera is ever used.
        case intro
        case finding, counting(Int), dancing
        /// The film is being finished.
        case developing
        case finished(URL)
        case blocked(CameraAccess)
        case over
    }

    private(set) var step = Step.finding
    private(set) var hint = Hint.come
    /// Asked for before the dance starts, every time anew.
    private(set) var wantsFilm = false
    /// The microphone hears the room for it.
    private(set) var hears = false
    private(set) var isFilming = false
    /// Mai stands in the light of the room.
    private(set) var isDark = false
    /// Width of the camera's picture over its height.
    private(set) var aspect: Float = 0.75

    private(set) var dancerCount = 0
    var isAlone: Bool { dancerCount == 0 }
    /// The phone is hot, so nothing is drawn more often than the camera sees something.
    private(set) var isHot = false
    /// Seconds between two pictures of the dance. 120 a second would only make the phone hot, because the camera has 30.
    var pace: Double { isHot ? 1.0 / 30 : 1.0 / 60 }

    enum Hint: Equatable { case come, back, dark, ready }

    /// Moves every frame, so nobody observes it. The timeline asks for it instead.
    @ObservationIgnored private(set) var floor: DanceFloor
    @ObservationIgnored let source: any MotionSource
    @ObservationIgnored private let permission: CameraPermission
    @ObservationIgnored private let microphone: MicrophonePermission
    /// Makes room for the microphone next to the music, or takes it back.
    @ObservationIgnored var tune: (@MainActor (Bool) async -> Void)?
    /// Some music may not be in a video. Then the microphone stays off.
    @ObservationIgnored var mayHear: @MainActor () -> Bool = { true }
    @ObservationIgnored private var tuning: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Double
    @ObservationIgnored private var film: DanceFilm?
    @ObservationIgnored private var limit = FilmLimit()
    /// It ended before the dance did, so nobody needs the microphone any more.
    @ObservationIgnored private var isFilmOver = false
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var counting: Task<Void, Never>?
    @ObservationIgnored private var steady: Double?
    @ObservationIgnored private var isWaking = false
    @ObservationIgnored private var light: Float = 0.5
    @ObservationIgnored private var began = 0.0
    /// Prepares a film when it's time to. Tests can do without one.
    @ObservationIgnored var makeFilm: (@MainActor () async -> DanceFilm?)?
    /// Says something out loud for people who can't see the screen.
    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }

    static let introduced = "mai.dance.introduced"
    /// With nobody in the picture for this long, the camera goes off by itself.
    static let patience = 40.0

    init(source: any MotionSource, isGentle: Bool = false, isBird: Bool = false, permission: CameraPermission = .live, microphone: MicrophonePermission = .live,
         defaults: UserDefaults = .standard, now: @escaping () -> Double = CACurrentMediaTime) {
        self.source = source
        self.permission = permission
        self.microphone = microphone
        self.defaults = defaults
        self.now = now
        floor = DanceFloor(isGentle: isGentle, isBird: isBird, seed: .random(in: 0 ... .max))
        if !defaults.bool(forKey: Self.introduced) || permission.current() == .unasked { step = .intro }
    }

    // MARK: - Steps

    func open() async {
        DanceFilm.sweep()
        if step != .intro { await begin() }
    }

    /// From the button on the first screen, or straight away once that has been read.
    func begin() async {
        var access = permission.current()
        if access == .unasked { access = await permission.ask() ? .allowed : .denied }
        guard access == .allowed else { step = .blocked(access); return }
        defaults.set(true, forKey: Self.introduced)
        await look()
    }

    func again() async {
        DanceFilm.sweep()
        floor = DanceFloor(isGentle: floor.partner.isGentle, isBird: floor.isBird, seed: .random(in: 0 ... .max))
        (wantsFilm, isFilmOver, steady) = (false, false, nil)
        await look()
    }

    private func look() async {
        guard watching == nil, !isWaking else { return }
        (step, hint, dancerCount, began, isWaking) = (.finding, .come, 0, now(), true)
        defer { isWaking = false }
        do {
            let samples = try await source.start()
            // Closed while the camera was still waking up.
            guard step == .finding else { source.stop(); return }
            // One serial consumer, with backpressure from the camera's newest-only stream.
            watching = Task.detached(priority: .userInitiated) { [weak self] in
                var group = DanceGroup()
                for await sample in samples {
                    guard !Task.isCancelled else { break }
                    let members = group.read(sample)
                    await self?.see(sample, members: members)
                }
            }
        } catch {
            step = .blocked(.missing)
        }
    }

    func wantFilm(_ isWanted: Bool) {
        wantsFilm = isWanted
        listen()
    }

    /// One change after the other, because the phone may have to ask first and they can change their mind meanwhile.
    /// Without a microphone it's a film without sound.
    private func listen() {
        let before = tuning
        tuning = Task {
            await before?.value
            let isOn = needsSound ? await microphone.ask() && needsSound : false
            guard isOn != hears else { return }
            hears = isOn
            if isOn { await tune?(true) }
            source.hears = isOn
            if !isOn { await tune?(false) }
        }
    }

    private var needsSound: Bool { wantsFilm && !isFilmOver && step.usesCamera && mayHear() }

    /// Ends the dance. With a film there's something to look back on.
    func stop() async {
        rest()
        guard let film else { step = .over; listen(); return }
        self.film = nil
        isFilming = false
        step = .developing
        listen()
        let made = await film.finish()
        step = made.map(Step.finished) ?? .over
    }

    /// Closes everything at once and keeps nothing.
    func leave() {
        rest()
        film?.cancel()
        film = nil
        isFilming = false
        step = .over
        listen()
        DanceFilm.sweep()
    }

    private func rest() {
        source.stop()
        watching?.cancel()
        counting?.cancel()
        (watching, counting) = (nil, nil)
        floor.isOn = false
    }

    // MARK: - Watching

    func see(_ sample: MotionSample, members: [DanceMember]? = nil) {
        guard !Task.isCancelled, step.usesCamera else { return }
        let before = floor.partner
        floor.see(sample, members: members)
        if abs(aspect - sample.aspect) > 0.01 { aspect = sample.aspect }
        light += (sample.light - light) * 0.08
        if light < 0.2, !isDark { isDark = true } else if light > 0.3, isDark { isDark = false }

        let dancer = floor.dancer
        if dancerCount != floor.people.count { dancerCount = floor.people.count }
        if let members { source.space?.follow(members, focus: floor.dancerID, at: sample.time) }
        if step == .finding {
            let next: Hint = !dancer.isHere ? (light < 0.07 ? .dark : .come) : (dancer.isClose ? .back : .ready)
            if hint != next { hint = next }
            steady = next == .ready ? steady ?? sample.time : nil
            // Hands-free from here. Mai starts counting once it has had a good look.
            if let steady, sample.time - steady > 1.1 { count() }
        } else if step == .dancing {
            if let cue = floor.partner.cue, cue.id != described { described = cue.id; describe(cue.reply) }
            if floor.partner.isGone, !before.isGone { announce("Juju is looking for you") }
        }
    }

    private func count() {
        guard counting == nil else { return }
        // At once, or the next picture would start a second countdown.
        step = .counting(3)
        announce("Juju sees you")
        counting = Task {
            for number in [3, 2, 1] {
                step = .counting(number)
                floor.nod()
                try? await Task.sleep(for: .seconds(0.85))
                guard !Task.isCancelled else { return }
            }
            // Without room for a film they still get their dance.
            if wantsFilm, !limit.hasRoom { wantFilm(false) }
            let film = wantsFilm ? await makeFilm?() : nil
            guard !Task.isCancelled else { film?.cancel(); return }
            (self.film, source.film, isFilming) = (film, film, film != nil)
            limit.start(at: now())
            step = .dancing
            floor.isOn = true
            counting = nil
        }
    }

    /// Everything Mai needs for the frame that's about to be drawn.
    func tick(levels: SIMD3<Float>?) -> DancePartner {
        let time = now(), warmth = EffectsBudget.Warmth.now
        if isHot != (warmth == .serious || warmth == .critical) { isHot.toggle() }
        floor.advance(to: time, levels: levels)
        // The film has an end, the dance doesn't. What's filmed by then is kept.
        if isFilming, limit.isReached(at: time) || film?.isCapped == true {
            (source.film, isFilming, isFilmOver) = (nil, false, true)
            listen()
        }
        if step == .dancing, time - (floor.seen ?? time) > Self.patience { Task { await stop() } }
        if step == .finding, time - max(floor.seen ?? 0, began) > Self.patience * 3 { Task { await stop() } }
        return floor.partner
    }

    func show(_ frame: DanceFrame) { if floor.frame != frame { floor.frame = frame } }

    func shoot(_ scene: CompanionScene) {
        film?.show(DanceFilm.Shot(scene: scene, spot: floor.standing))
    }

    private func describe(_ reply: DancePartner.Reply) {
        #if DEBUG
        danced = danced ?? now()
        log.debug("\(String(format: "%6.1f s", self.now() - self.danced!), privacy: .public) \("\(reply)".replacingOccurrences(of: "Mai.CompanionStep.", with: ""), privacy: .public)")
        #endif
        switch reply {
        case .jump: tell("Juju jumps with you")
        case .spin: tell("Juju spins")
        case .wave: tell("Juju waves back")
        case .low: tell("Juju gets low")
        case .cheer: tell("Juju cheers")
        case .dizzy: tell("Juju is dizzy")
        case .greet: tell("Juju sees you again")
        case .invite: tell("Juju wants you to dance")
        case .follow(let step): tell("Juju follows you: \(step.name)")
        case .step(let step): tell("Juju’s move: \(step.name)")
        case .clap, .hop: break
        }
    }

    @ObservationIgnored private var told = -10.0
    @ObservationIgnored private var described: Int?
    #if DEBUG
    @ObservationIgnored private var danced: Double?
    @ObservationIgnored private let log = Logger(subsystem: "com.mai.agent", category: "Dance")
    #endif
    private func tell(_ text: String) {
        // The song matters more. One line now and then is enough.
        guard now() - told > 4 else { return }
        told = now()
        announce(text)
    }
}
