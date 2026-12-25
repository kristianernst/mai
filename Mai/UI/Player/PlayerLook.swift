import Foundation

/// The player and disc someone has chosen. IDs are stored as text, so a look saved
/// by a newer version, or one naming an item that has gone, still opens.
struct PlayerLook: Codable, Equatable, Sendable {
    var player: PlayerItem.ID = PlayerCatalog.defaultPlayer.id
    var disc: PlayerItem.ID = PlayerCatalog.defaultDisc.id

    init(player: PlayerItem.ID = PlayerCatalog.defaultPlayer.id, disc: PlayerItem.ID = PlayerCatalog.defaultDisc.id) {
        self.player = player
        self.disc = disc
    }

    private enum CodingKeys: CodingKey { case player, disc }

    init(from decoder: any Decoder) throws {
        // Nothing in here is worth failing for. Fall back one field at a time.
        let values = try? decoder.container(keyedBy: CodingKeys.self)
        player = (try? values?.decode(String.self, forKey: .player)) ?? PlayerCatalog.defaultPlayer.id
        disc = (try? values?.decode(String.self, forKey: .disc)) ?? PlayerCatalog.defaultDisc.id
    }

    /// What to draw. An unknown ID keeps its place in the saved look and shows the standard item.
    var playerItem: PlayerItem { PlayerCatalog.item(player, .player) ?? PlayerCatalog.defaultPlayer }
    var discItem: PlayerItem { PlayerCatalog.item(disc, .disc) ?? PlayerCatalog.defaultDisc }
}

/// One thing on the shelf. The ID is permanent and also names the item's file.
struct PlayerItem: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable { case player, disc }

    let id: String
    let kind: Kind
    let name: String
    /// One line, told by the object.
    let story: String
    /// Read aloud in place of the picture.
    let looks: String

    var file: String { id + "." + kind.rawValue }
}

enum PlayerCatalog {
    /// Not shown anywhere yet. The ID is reserved, so a saved look will still mean the same.
    static let players: [PlayerItem] = [
        PlayerItem(id: "plainsong", kind: .player, name: "Plainsong",
                   story: "Round where the record is, square where the arm is.",
                   looks: "A white record player with an aluminium platter, a straight arm and one orange key"),
    ]

    static let discs: [PlayerItem] = [
        PlayerItem(id: "long-player", kind: .disc, name: "Long Player",
                   story: "Black, twelve inches, and not a scratch on it.",
                   looks: "A black vinyl record"),
        PlayerItem(id: "brilliant", kind: .disc, name: "Brilliant",
                   story: "One stone, 337 facets.",
                   looks: "A record cut from a single diamond"),
        PlayerItem(id: "margherita", kind: .disc, name: "Margherita",
                   story: "Twelve inches, like all the best records.",
                   looks: "A pizza with mozzarella and basil"),
        PlayerItem(id: "deep-end", kind: .disc, name: "Deep End",
                   story: "Four lanes. The duck swims against the current.",
                   looks: "A round swimming pool with a rubber duck in it"),
        PlayerItem(id: "southerly", kind: .disc, name: "Southerly",
                   story: "Storms turn clockwise down there, same as records.",
                   looks: "A hurricane seen from above, with the label in its eye"),
        PlayerItem(id: "raked", kind: .disc, name: "Raked",
                   story: "Grooves, made the slow way.",
                   looks: "A raked sand garden with three stones"),
    ]

    static let defaultPlayer = players[0]
    static let defaultDisc = discs[0]
    static let all = players + discs

    static func item(_ id: PlayerItem.ID, _ kind: PlayerItem.Kind) -> PlayerItem? {
        all.first { $0.id == id && $0.kind == kind }
    }
}
