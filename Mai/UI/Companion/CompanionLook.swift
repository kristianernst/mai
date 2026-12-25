import simd
import SwiftUI

/// Two silhouettes and one accent. Old wardrobe data falls back to Stereo.
struct CompanionLook: Hashable, Codable, Sendable {
    enum Character: String, CaseIterable, Sendable {
        case stereo, chirp
    }

    enum Pads: String, CaseIterable, Sendable {
        case pink, tangerine, blue, mint, album

        var name: String {
            switch self {
            case .pink: "Pink"
            case .tangerine: "Tangerine"
            case .blue: "Blue"
            case .mint: "Mint"
            case .album: "Album colour"
            }
        }

        /// Display-space sRGB, matching the layer and the swatches.
        func rgb(_ album: SIMD3<Float>) -> SIMD3<Float> {
            switch self {
            case .pink: return SIMD3(1, 0.21, 0.49)
            case .tangerine: return SIMD3(1, 0.4, 0.1)
            case .blue: return SIMD3(0.18, 0.42, 1)
            case .mint: return SIMD3(0.05, 0.78, 0.61)
            case .album:
                let rgb = simd_clamp(album, .zero, .one)
                return rgb * 0.88 + SIMD3<Float>(repeating: 0.06)
            }
        }
    }

    var character: Character = .stereo
    var pads: Pads = .pink
    init(character: Character = .stereo, pads: Pads = .pink) {
        self.character = character
        self.pads = pads
    }

    private enum CodingKeys: CodingKey { case character, pads }

    init(from decoder: any Decoder) throws {
        guard let values = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        if let value = try? values.decode(String.self, forKey: .character), let character = Character(rawValue: value) {
            self.character = character
        }
        if let value = try? values.decode(String.self, forKey: .pads), let pads = Pads(rawValue: value) {
            self.pads = pads
        }
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(character.rawValue, forKey: .character)
        try values.encode(pads.rawValue, forKey: .pads)
    }
}

/// What the world around Juju does to it. The default is a room, which does nothing at all.
struct CompanionSpace: Equatable, Sendable {
    /// How much of the room has given way, 0 to 1. Light and gravity follow it.
    var amount: Float = 0
    /// From lift-off until the landing begins. It pops on and off by itself.
    var hasHelmet = false
    /// The five colours of the world, linear.
    var deep = SIMD3<Float>(0.002, 0.003, 0.014), body = SIMD3<Float>(0.024, 0.028, 0.184), accent = SIMD3<Float>(0.584, 0.258, 1)
    var glow = SIMD3<Float>(1, 0.644, 0.254), spark = SIMD3<Float>(1, 0.905, 0.716)
    /// What the stage measured in its last picture, the pixels of its `lamp`: the way to the brightest light, its colour, the
    /// colour of everything else, a second light in another hue and the one from the floor. How strong each is stands in w.
    /// Juju follows them slowly. Without them `light` and the five colours have to do.
    struct Lamp: Equatable, Sendable {
        var way, key, rest: SIMD4<Float>
        var other = SIMD4<Float>.zero, floor = SIMD4<Float>.zero

        init?(pixels: [SIMD4<Float>]) {
            guard pixels.count > 2 else { return nil }
            (way, key, rest) = (pixels[0], pixels[1], pixels[2])
            if pixels.count > 6 { (other, floor) = (pixels[5], pixels[6]) }
            for x in [way, key, rest, other, floor] where !(x.min() > -100 && x.max() < 100) { return nil }
        }
        /// On the way to another one.
        mutating func follow(_ goal: Lamp, by k: Float) {
            for part in [\Lamp.way, \.key, \.rest, \.other, \.floor] as [WritableKeyPath<Lamp, SIMD4<Float>>] { self[keyPath: part] += (goal[keyPath: part] - self[keyPath: part]) * k }
        }
    }
    var lamp: Lamp?
    /// Towards the light of the world: x right, y up, z towards the viewer.
    var light = SIMD3<Float>(-0.62, 0.62, 0.48)
    /// How much of its own shadow Juju throws on the floor.
    var shadow: Float = 1
    /// How much larger the picture is than the square Juju dances in at home. Jumps need the room.
    var margin: Float = 1

    /// Everybody who dances, when there's more than one of them.
    struct Company: Equatable, Sendable {
        /// Where each of them is from Juju's eyes, like DancePartner.gaze. The first is whoever Juju dances with now.
        var gazes: [SIMD2<Float>]
        /// Seconds since two of them did the same move at once, and since their hands met. 0 or less for never.
        var matched: Float = -1, touched: Float = -1

        /// From the fields of a SpaceFrame. nil for one person, or nobody.
        init?(heads: [SIMD4<Float>], people: SIMD4<Float>, touch: SIMD4<Float>, juju: SIMD4<Float>) {
            let eyes = SIMD2(juju.x, juju.y + 0.05 * juju.z)
            gazes = heads.prefix(max(0, Int(people.x.rounded()))).filter { $0.w > 0.3 }.map { simd_clamp((SIMD2($0.x, $0.y) - eyes) / 0.3, SIMD2(repeating: -1), SIMD2(repeating: 1)) }
            guard gazes.count > 1 else { return nil }
            (matched, touched) = (people.w, touch.z)
        }
        init(gazes: [SIMD2<Float>], matched: Float = -1, touched: Float = -1) { (self.gazes, self.matched, self.touched) = (gazes, matched, touched) }
    }
    var company: Company?

    /// Takes `veil.x` of the next picture. The helmet goes on while the world closes in and comes off as soon as it lets go.
    mutating func fly(_ veil: Float) {
        if veil > amount { hasHelmet = hasHelmet || veil > 0.35 } else if veil < amount, veil < 0.92 { hasHelmet = false }
        amount = veil
    }

    static let room = CompanionSpace()
    /// Fits every jump, with the helmet on.
    static let wide: Float = 1.3

    var isRoom: Bool { amount <= 0 && !hasHelmet && margin == 1 }
}
