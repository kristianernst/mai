import Foundation
import simd

/// Every move there is. Each is a phrase of a few beats with a beginning and an end, and
/// `DancePose` draws any moment of it.
enum CompanionStep: String, CaseIterable, Sendable {
    case charleston, scratch, backspin, pirouette, robot, stageDive, moonwalk, float, wave, jig, samba, waltz, jump, somersault
    case twist, cancan, skater, sprinkler, headbang, disco, crab, penguin, frog, splat, top, cartwheel, shake, slip, bow, jelly, sneeze
    case cWalk
    case worm
    case limbo
    case twerk
    /// Only with a trunk.
    case helicopter, trumpet
    /// Only with a beak and a tail.
    case peck, strut, tailFeather, hummingbird

    enum Size: Int, Sendable { case small, medium, big }

    var size: Size {
        switch self {
        case .bow, .shake, .jelly, .penguin, .twist, .disco, .wave, .samba, .charleston, .waltz: .small
        case .backspin, .stageDive, .jump, .somersault, .splat, .top, .cartwheel, .slip, .helicopter, .peck, .hummingbird: .big
        case .worm: .big
        case .limbo: .big
        case .twerk: .big
        default: .medium
        }
    }

    /// The length at the pace of the main stage, where one cycle takes about 1.8 seconds.
    var cycles: Float {
        switch self {
        case .somersault: 0.95
        case .jump: 1.24
        case .bow, .shake: 1.2
        case .jelly: 1.4
        case .stageDive: 1.64
        case .moonwalk, .backspin: 2
        case .helicopter, .peck, .hummingbird: 2.4
        case .cWalk: 2.76
        case .worm: 3.3
        case .limbo: 3.48
        case .twerk: 4.32
        default: 2.16
        }
    }

    /// Counted in eight, so every accent wants a beat of its own.
    private var isCounted: Bool {
        switch self {
        case .twist, .cancan, .skater, .sprinkler, .headbang, .disco, .crab, .penguin, .frog, .splat, .cartwheel, .slip, .sneeze, .trumpet, .peck, .strut, .tailFeather: true
        case .cWalk: true
        case .worm: true
        case .limbo: true
        case .twerk: true
        default: false
        }
    }

    /// How long it takes in beats of a song, close to its own pace whether that's slow or fast.
    /// Eight counts go into four, eight or sixteen beats. Anything else ends on a beat, and longer ones on an even one.
    func beats(at tempo: Float) -> Float {
        let natural = Float(seconds) * tempo, whole: Float = natural < 5 ? 1 : 2
        return isCounted ? exp2(log2(natural).rounded()) : max(1, (natural / whole).rounded() * whole)
    }

    /// Something else for whoever hasn't got a trunk, or a beak.
    func suited(bird: Bool) -> CompanionStep {
        switch self {
        case .helicopter where bird: .hummingbird
        case .hummingbird where !bird: .helicopter
        case .trumpet where bird: .strut
        case .peck where !bird: .headbang
        case .strut where !bird: .penguin
        case .tailFeather where !bird: .shake
        default: self
        }
    }

    /// What goes around while somebody leads it.
    var loop: StepLoop? {
        switch self {
        case .helicopter: StepLoop(from: 0.44, to: 0.65, turn: 0.07)
        case .hummingbird: StepLoop(from: 0.40, to: 0.64, turn: 0.24)
        case .moonwalk: StepLoop(from: 0.19, to: 0.78, flips: true)
        case .robot: StepLoop(from: 0.06, to: 0.48, flips: true)
        case .scratch: StepLoop(from: 0.515, to: 0.658)
        case .wave: StepLoop(from: 0.13, to: 0.718, cycles: 2)
        case .samba: StepLoop(from: 0.10, to: 0.86, cycles: 2)
        case .charleston: StepLoop(from: 0.15, to: 0.625, cycles: 2)
        case .cancan: StepLoop(from: 0.25, to: 0.75, cycles: 2)
        case .bow: StepLoop(from: 0.42, to: 0.56)
        case .waltz: StepLoop(from: 0.05, to: 0.76)
        case .headbang: StepLoop(from: 0.125, to: 0.625, cycles: 4)
        case .peck: StepLoop(from: 0.14, to: 0.265, flips: true)
        case .disco: StepLoop(from: 0.25, to: 0.75, flips: true)
        case .sprinkler: StepLoop(from: 0.125, to: 0.625)
        case .penguin: StepLoop(from: 0.125, to: 0.875, cycles: 6)
        case .strut: StepLoop(from: 0.25, to: 0.75, cycles: 4, flips: true)
        case .cWalk: StepLoop(from: 1 / 16, to: 9 / 16, cycles: 4, keepsFeet: true)
        // Up and down again the other way.
        case .worm: StepLoop(from: 0.035, to: 0.87, flips: true, finishes: true)
        case .limbo: StepLoop(from: 5.4 / 16, to: 11.4 / 16, finishes: true)
        case .twerk: StepLoop(from: 0.375, to: 0.625, cycles: 4, turn: 0.125)
        default: nil
        }
    }

    /// When it's off its feet and can't be interrupted.
    var flight: ClosedRange<Float>? {
        switch self {
        case .helicopter: 0.29...0.88
        case .hummingbird: 0.15...0.88
        case .somersault: 0.08...0.90
        case .jump, .stageDive: 0.20...0.86
        case .float: 0.10...0.88
        case .backspin: 0.14...0.88
        case .cartwheel: 0.12...0.84
        case .splat: 0.12...0.31
        case .slip: 0.23...0.40
        case .top: 0.12...0.70
        case .pirouette: 0.25...0.75
        case .worm: 0.04...0.125
        default: nil
        }
    }

    static func signature(bird: Bool) -> CompanionStep { bird ? .peck : .helicopter }

    var name: String { self == .cWalk ? "C-walk" : spoken.english[0] }

    /// What to say to get it, in English and in Danish.
    var spoken: (english: [String], danish: [String]) {
        switch self {
        case .charleston: (["charleston"], ["charleston"])
        case .scratch: (["scratch", "dj scratch"], ["scratch", "scratche"])
        case .backspin: (["backspin", "head spin", "headspin", "breakdance", "handstand"], ["backspin", "hovedspin", "breakdance"])
        case .pirouette: (["pirouette"], ["piruet", "piruette"])
        case .robot: (["robot"], ["robot", "robotten"])
        case .stageDive: (["stage dive", "stagedive"], ["stagedive", "stage dive"])
        case .moonwalk: (["moonwalk", "moon walk"], ["moonwalk", "måneskridt"])
        case .float: (["float", "floating turn"], ["svæv", "svæve"])
        case .wave: (["body wave"], ["kropsbølge", "bølgen"])
        case .jig: (["jig"], ["jig", "folkedans"])
        case .samba: (["samba"], ["samba"])
        case .waltz: (["waltz"], ["vals"])
        case .jump: (["spin jump", "jump", "big jump"], ["hop", "spring", "snurrehop"])
        case .somersault: (["backflip", "back flip", "somersault", "flip"], ["baglæns salto", "saltomortale", "salto", "kolbøtte"])
        case .twist: (["twist", "the twist"], ["twist"])
        case .cancan: (["cancan", "can can"], ["cancan", "can can"])
        case .skater: (["skater", "skate"], ["skøjteløber", "skøjte"])
        case .sprinkler: (["sprinkler", "the sprinkler"], ["havevander", "vandsprederen", "sprinkler"])
        case .headbang: (["headbang", "head bang"], ["headbang", "headbange"])
        case .disco: (["disco", "disco move"], ["disko", "disco"])
        case .crab: (["crab", "crab walk"], ["krabbe", "krabben", "krabbegang"])
        case .penguin: (["penguin", "penguin walk", "waddle"], ["pingvin", "pingvinen"])
        case .frog: (["frog", "frog jump"], ["frø", "frøen", "frøhop"])
        case .splat: (["pancake", "splat", "belly flop"], ["pandekage", "mavepuster"])
        case .top: (["spinning top", "spin", "twirl"], ["snurretop", "snur rundt"])
        case .cartwheel: (["cartwheel", "barrel roll", "roll over"], ["vejrmølle", "rul rundt"])
        case .shake: (["shake", "shake it off", "wet dog"], ["ryst", "ryst dig", "våd hund"])
        case .slip: (["banana slip", "slip", "fall over"], ["bananskræl", "fald på halen"])
        case .bow: (["bow", "take a bow"], ["buk", "bukke"])
        case .jelly: (["jelly", "wobble", "jiggle"], ["gelé", "budding", "blævre"])
        case .sneeze: (["sneeze"], ["nys", "nyse"])
        case .cWalk: (["c walk", "cwalk", "crip walk", "crib walk"], ["c walk", "cwalk", "crip walk", "crib walk"])
        case .worm: (["worm", "the worm", "caterpillar"], ["orm", "ormen", "larven"])
        case .limbo: (["limbo", "limbo dance", "how low can you go"], ["limbo", "limbodans", "hvor lavt kan du komme"])
        case .twerk: (["twerk", "twerking", "booty shake", "booty dance"], ["twerk", "twerke", "numsedans", "ryst numsen"])
        case .helicopter: (["helicopter", "fly"], ["helikopter", "helikopteren", "flyv"])
        case .trumpet: (["trumpet", "elephant"], ["trompet", "elefant"])
        case .peck: (["pecker", "peck", "woodpecker"], ["hak", "hakke", "spætte", "spætten"])
        case .hummingbird: (["hummingbird", "flutter"], ["kolibri", "kolibrien"])
        case .strut: (["strut", "chicken", "chicken dance"], ["kylling", "kyllingedans", "spankulere"])
        case .tailFeather: (["tail feather", "shake your tail"], ["halefjer", "ryst halen"])
        }
    }

    /// Ways to ask for a move, for whoever listens to words that are lowercase and without punctuation.
    /// “Do the samba” wants a dance. “Play some samba” wants music and isn't in here.
    static let requests: [String] = {
        func any(_ names: [String]) -> String { "(?:" + names.sorted { $0.count > $1.count }.joined(separator: "|") + ")" }
        let english = any(allCases.flatMap(\.spoken.english)), danish = any(allCases.flatMap { $0.spoken.danish + $0.spoken.english })
        return ["(?:(?:can|could|will) you )?(?:please )?(?:(?:do|dance)(?: (?:me|us|a|an|the|your|that|another))*|(?:show me|show us|make)(?: (?:a|an|the|your|that|another))+) \(english)(?: move| dance| thing)?(?: again)?(?: for (?:me|us))?(?: please)?",
                "(?:(?:kan|vil) du )?(?:(?:lav|lave|dans|danse)(?: (?:en|et|den|det|din|dit|lige))*|(?:vis|vise) (?:mig|os)(?: (?:en|et|den|det|din|dit|lige))*) \(danish)(?: igen)?(?: for (?:mig|os))?",
                // This one is a verb as well.
                "(?:can|could|will|kan|vil) (?:you|du) (?:please |lige )?\(any(CompanionStep.cWalk.spoken.english))(?: again| igen)?(?: for (?:me|us|mig|os))?(?: please)?",
                // At a limbo people just shout it.
                "(?:the )?limbo(?: time)?|(?:so )?how low can you go|hvor lavt kan du komme",
                // People twerk, they don't do one. The word alone could be about music.
                "(?:(?:can|could|will|would) you |please )+twerk(?: again)?(?: for (?:me|us))?(?: please)?|twerk (?:again )?(?:for (?:me|us)|please)",
                "(?:kan|vil|gider) du (?:(?:lige|godt) )*twerke?(?: igen)?(?: for (?:mig|os))?|twerk (?:(?:lige|igen) )*for (?:mig|os)"]
    }()

    /// For “show me your moves”.
    static func surprise(bird: Bool) -> CompanionStep {
        allCases.filter { $0.size != .small && $0.suited(bird: bird) == $0 }.randomElement() ?? signature(bird: bird)
    }

    /// How many seconds it takes on the main stage.
    var seconds: Double { Double(cycles) * 1.78 }

    /// The move somebody asks for, wherever it is in the sentence. The longest name wins,
    /// so “stage dive” is never just a dive.
    init?(spoken request: String) {
        let plain = request.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        let words = " " + String(plain).split(separator: " ").joined(separator: " ") + " "
        var best: (step: CompanionStep, length: Int)?
        for step in Self.allCases {
            let names = step.spoken
            for name in names.english + names.danish where words.contains(" \(name) ") && name.count > (best?.length ?? 0) {
                best = (step, name.count)
            }
        }
        guard let best else { return nil }
        self = best.step
    }

    func pose(_ t: Float, bird: Bool, mirror: Float, style: CompanionGenre) -> DancePose {
        var pose = body(t, bird: bird, mirror: mirror, style: style)
        // The older steps leave their face to us.
        switch self {
        case .scratch: pose.wink = DancePose.accent(t, 0.776, 0.91)
        case .stageDive: pose.grin = DancePose.ramp(t, 0.52, 0.58) - DancePose.ramp(t, 0.672, 0.75)
        case .float: pose.grin = pose.blink
        case .jig: pose.grin = DancePose.accent(t, 0.369, 0.542)
        case .wave: pose.grin = DancePose.accent(t, 0.346, 0.552)
        case .jump: pose.grin = DancePose.accent(t, 0.669, 0.865)
        case .charleston: pose.wink = DancePose.accent(t, 0.724, 0.855)
        case .waltz, .samba, .pirouette, .backspin: pose.grin = DancePose.accent(t, 0.80, 0.99)
        default: break
        }
        return pose
    }

    private func body(_ t: Float, bird: Bool, mirror: Float, style: CompanionGenre) -> DancePose {
        switch self {
        case .moonwalk: .moonwalk(t, bird: bird, mirror: mirror)
        case .pirouette: .pirouette(t, bird: bird, mirror: mirror)
        case .waltz: .waltz(t, bird: bird, mirror: mirror)
        case .backspin: .backspin(t, bird: bird, mirror: mirror)
        case .robot: .robot(t, bird: bird, mirror: mirror)
        case .scratch: .scratch(t, bird: bird, style: style)
        case .charleston, .jig, .samba: .steps(t, bird: bird, mirror: mirror, move: self)
        case .stageDive, .jump: .leap(t, bird: bird, mirror: mirror, rock: self == .stageDive)
        case .float, .wave: .flow(t, bird: bird, mirror: mirror, floating: self == .float)
        case .somersault: .somersault(t, bird: bird)
        case .twist: .twist(t, bird: bird, mirror: mirror)
        case .cancan: .cancan(t, bird: bird, mirror: mirror)
        case .skater: .skater(t, bird: bird, mirror: mirror)
        case .sprinkler: .sprinkler(t, bird: bird, mirror: mirror)
        case .headbang: .headbang(t, bird: bird, mirror: mirror)
        case .disco: .disco(t, bird: bird, mirror: mirror)
        case .crab: .crab(t, bird: bird, mirror: mirror)
        case .penguin: .penguin(t, bird: bird, mirror: mirror)
        case .frog: .frog(t, bird: bird, mirror: mirror)
        case .splat: .splat(t, bird: bird, mirror: mirror)
        case .top: .top(t, bird: bird, mirror: mirror)
        case .cartwheel: .cartwheel(t, bird: bird, mirror: mirror)
        case .shake: .shake(t, bird: bird, mirror: mirror)
        case .slip: .slip(t, bird: bird, mirror: mirror)
        case .bow: .bow(t, bird: bird, mirror: mirror)
        case .jelly: .jelly(t, bird: bird, mirror: mirror)
        case .sneeze: .sneeze(t, bird: bird, mirror: mirror)
        case .cWalk: .cWalk(t, bird: bird, mirror: mirror)
        case .worm: .worm(t, bird: bird, mirror: mirror)
        case .limbo: .limbo(t, bird: bird, mirror: mirror)
        case .twerk: .twerk(t, bird: bird, mirror: mirror)
        case .helicopter: .helicopter(t, mirror: mirror)
        case .trumpet: .trumpet(t, mirror: mirror)
        case .peck: .peck(t, mirror: mirror)
        case .hummingbird: .hummingbird(t, mirror: mirror)
        case .strut: .strut(t, mirror: mirror)
        case .tailFeather: .tailFeather(t, mirror: mirror)
        }
    }
}
