import UIKit
import simd

// The turntable is finished but unused. To bring it back, show a `LivePlayerStage`
// or `CollectionShelf`. To drop it, delete this folder and Resources/Player/Turntable.

/// What the turntable adds to a picture of discs.
struct TurntableSet: PlayerSet, Equatable {
    var player: PlayerScene.Player?
    var board: PlayerScene.Board?
    var sleeve: PlayerScene.Sleeve?
    var glows: [PlayerScene.Glow] = []
    var strands: [PlayerScene.Strand] = []
    var pilot: Float = 0

    func isSame(as other: any PlayerSet) -> Bool { (other as? TurntableSet) == self }
}

extension PlayerScene {
    private var turntable: TurntableSet {
        get { set?.set as? TurntableSet ?? TurntableSet() }
        set { set = SetBox(set: newValue) }
    }
    var player: Player? { get { turntable.player } set { turntable.player = newValue } }
    var board: Board? { get { turntable.board } set { turntable.board = newValue } }
    var sleeve: Sleeve? { get { turntable.sleeve } set { turntable.sleeve = newValue } }
    var glows: [Glow] { get { turntable.glows } set { turntable.glows = newValue } }
    var strands: [Strand] { get { turntable.strands } set { turntable.strands = newValue } }
    var pilot: Float { get { turntable.pilot } set { turntable.pilot = newValue } }

    struct Player: Equatable, Sendable {
        var item = PlayerCatalog.defaultPlayer.id
        var place = SIMD4<Float>(0, 0, 0, 1)
        var platter: Float = 0
        var swing: Float = 0
        var pitch: Float = 0
        var lid: Float = 0          // Radians
        var lidOpacity: Float = 1
        var key: Float = 0
        var fast: Float = 0
        var volume: Float = 0
        var stylus = SIMD4<Float>(0, 0, 0, 0)
        var reveal: Float = 1
    }

    /// The shelf. One tile for every disc, laid side by side.
    struct Board: Equatable, Sendable {
        struct Tile: Equatable, Sendable {
            var lamp: Float = 0
            var above = SIMD4<Float>.zero   // The disc in or over the well: centre and radius
        }

        var at = SIMD3<Float>.zero          // Middle of the first tile
        var tiles: [Tile] = []
        var opacity: Float = 1
        static let pitch: Float = 1.62, scale: Float = 0.70, felt: Float = 0.128, depth: Float = 0.86, end: Float = 0.26
    }

    /// The song's cover, standing behind the player where it can be seen whole.
    struct Sleeve: Equatable, Sendable {
        var cover: CoverID?
        var oldCover: CoverID?
        var coverMix: Float = 1
        static let side: Float = 2.02, lean: Float = 0.36, y: Float = 1.16, x: Float = 0.31
        static var place: simd_float4x4 { .shift([x, y, 0]) * .turn(.pi / 2 - lean, [1, 0, 0]) }
    }
}

extension PlayerScene {
    /// Fits the player into `frame`, with room for its shadow. The view itself is
    /// larger by `bleed` on every side, so a disc in flight or a flash of light
    /// is never cut off at the edge.
    static func camera(frame: CGSize, bleed: CGFloat, hasLid: Bool, hasSleeve: Bool = false, elevation: Float = 50 * .pi / 180) -> PlayerCamera {
        var camera = PlayerCamera()
        camera.elevation = elevation
        camera.target = [0.3, 0, 0.3]
        camera.size = SIMD2(Float(frame.width + bleed * 2), Float(frame.height + bleed * 2))
        // Room under the body for its shadow, none to spare elsewhere.
        let space = CGRect(x: bleed, y: bleed, width: frame.width, height: frame.height)
            .inset(by: UIEdgeInsets(top: frame.height * 0.01, left: frame.width * 0.015, bottom: frame.height * 0.045, right: frame.width * 0.015))
        camera.fit(outline + (hasLid ? lid : []) + (hasSleeve ? sleeveTop : []), in: space)
        return camera
    }

    /// Points on the player's silhouette, enough to frame it by.
    private static let outline: [SIMD3<Float>] = [
        [-1.045, 0, 0.49], [-1.026, -0.2, 0], [0, -1.045, 0.45], [1.66, -1.026, 0], [0.2, -1.026, 0], [1.66, -1.026, 0.39], [1.66, 1.026, 0.39], [0, 1.045, 0.49], [1.50, 1.0, 0.75],
    ]

    private static let sleeveTop: [SIMD3<Float>] = [-0.5, 0.5].map { (Sleeve.place * SIMD4($0 * Sleeve.side, Sleeve.side, 0, 1)).xyz }

    private static let lid: [SIMD3<Float>] = {
        let turn = simd_float4x4.shift(SIMD3<Float>(PlayerDeck.hinge)) * .turn(-lidAngle, [1, 0, 0])
        return [[-1.08, -1.05, 0.38], [0, -2.13, 0.38], [1.71, -2.13, 0.38], [1.71, 0, 0.38], [0, 0, 0.38]].map { (turn * SIMD4($0, 1)).xyz }
    }()

    static let lidAngle: Float = 57 * .pi / 180
}
