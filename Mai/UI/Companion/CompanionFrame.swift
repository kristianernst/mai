import SwiftUI

/// A copy of the numbers in CompanionMotion for one frame, plus what it doesn't know.
struct CompanionFrame: Equatable, Sendable {
    var genre = CompanionGenre.unmarked
    var themeSelected = true
    var track: Int?
    var bands: SIMD3<Float>?
    var energy: Float = 0.5
    var time = 0.0, beat = 0.0
    var eyes: Float = 1, dots: Float = 0, bars: Float = 0, hearts: Float = 0
    var openness: Float = 1, tilt: Float = 0, lean: Float = 0, rise: Float = 0
    var level: Float = 0, press: Float = 0, attention: Float = 0, blink: Float = 1, shake: Float = 0
    var isPlaying = false, isUneasy = false, isDark = false
    var isListening = false, isPaused = false, isSpeaking = false
    var tint = SIMD3<Float>(0.4, 0.6, 1)
    /// Whoever Mai is dancing with, in Dance with me.
    var partner: DancePartner?
    /// How far a trick someone asked for has come. 1 is no trick.
    var trick: Float = 1
    /// Which trick that is. A somersault if nobody said.
    var trickStep: CompanionStep?
    /// Turned by hand in the studio, in radians.
    var turn: Float = 0
}

extension CompanionFrame {
    /// Copies the numbers out. A view that only held the motion object would look
    /// unchanged to SwiftUI, which would then skip drawing it.
    @MainActor
    init(_ m: CompanionMotion, tint: Color, isDark: Bool, pose: CompanionMotion.Pose? = nil, turn: Double = 0) {
        self.init()
        (time, beat) = (m.time, m.beat)
        (eyes, dots, bars, hearts) = (Float(m.eyes.value), Float(m.dots.value), Float(m.bars.value), Float(m.hearts.value))
        (openness, tilt, lean, rise) = (Float(m.openness.value), Float(m.tilt.value), Float(m.lean.value), Float(m.rise.value))
        (level, press, attention) = (Float(m.level.value), Float(m.press.value), Float(m.attention.value))
        (blink, shake) = (Float(m.blink), Float(m.shake))
        isPlaying = pose?.state == .playing
        energy = Float(pose?.energy ?? 0.5)
        isListening = pose?.state == .listening
        isSpeaking = pose?.state == .speaking
        isPaused = pose?.state == .paused
        isUneasy = pose?.isUneasy ?? false
        (trick, trickStep) = (Float(m.trick), m.trickStep)
        self.isDark = isDark
        self.turn = Float(turn)
        // Keep the record colour even when love or worry changes the tint.
        let c = (pose?.tint ?? tint).resolve(in: EnvironmentValues())
        self.tint = SIMD3(c.red, c.green, c.blue)
    }
}

/// The current musical direction, separate from the saved character.
/// The DJ folds rap into hip hop. Use the listener's wording to distinguish
/// the two, and keep only this value in the animation.
enum CompanionGenre: Int, Sendable, CaseIterable {
    case unmarked, jazz, hipHop, rap, classical, electronic, rock, pop, ambient, soul, folk, percussion

    init(style: String?, request: String? = nil) {
        guard let style else { self = .unmarked; return }
        let words = style.lowercased().split { !$0.isLetter && !$0.isNumber }
        func has(_ word: Substring) -> Bool { words.contains(word) }
        if has("rap") || has("trap") || has("drill") { self = .rap }
        else if has("hiphop") || (has("hip") && has("hop")) {
            let terms = request?.lowercased().split { !$0.isLetter } ?? []
            let choice = terms.indices.last { i in
                terms[i] == "rap" || terms[i] == "hiphop" || (i > 0 && terms[i - 1] == "hip" && terms[i] == "hop")
            }
            self = choice.map { terms[$0] == "rap" } == true ? .rap : .hipHop
        } else if has("jazz") || has("swing") || has("bossa") || has("blues") { self = .jazz }
        else if has("classical") || has("opera") || has("piano") || has("orchestral") { self = .classical }
        else if has("ambient") || has("lofi") || has("chill") || (has("trip") && has("hop")) || (has("lo") && has("fi")) { self = .ambient }
        else if has("electronic") || has("electronica") || has("edm") || has("house") || has("techno")
            || has("synthwave") || has("trance") || has("garage") || has("dnb") || (has("drum") && has("bass")) { self = .electronic }
        else if has("rock") || has("metal") || has("grunge") || has("punk") || has("shoegaze") { self = .rock }
        else if has("pop") || has("disco") { self = .pop }
        else if has("reggae") || has("dub") || has("salsa") || has("reggaeton") || has("afrobeats") || has("amapiano") { self = .percussion }
        else if has("soul") || has("funk") || has("rnb") || (has("r") && has("b")) || has("gospel") { self = .soul }
        else if has("folk") || has("country") || has("acoustic") { self = .folk }
        else if has("indie") { self = .pop }
        else { self = .unmarked }
    }
}
