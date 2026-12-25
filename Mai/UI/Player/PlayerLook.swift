import Foundation

/// The disc someone has chosen. IDs are stored as text, so one that a newer version
/// has saved, or one that is gone, keeps its place and shows the standard disc.
struct PlayerLook: Codable, Equatable, Sendable {
    var disc: PlayerItem.ID = PlayerCatalog.defaultDisc.id
    var discItem: PlayerItem { PlayerCatalog.disc(disc) }
}

extension PlayerLook {
    init(saved data: Data) { self = (try? JSONDecoder().decode(PlayerLook.self, from: data)) ?? PlayerLook() }
}

/// One disc on the shelf. The ID is permanent and also names its file.
struct PlayerItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// One line, told by the object.
    let story: String
    /// Read aloud in place of the picture.
    let looks: String
}

enum PlayerCatalog {
    static let discs: [PlayerItem] = [
        PlayerItem(id: "long-player", name: "Long Player",
                   story: "Black, twelve inches, and not a scratch on it.",
                   looks: "A black vinyl record"),
        PlayerItem(id: "brilliant", name: "Brilliant",
                   story: "One stone, 337 facets.",
                   looks: "A record cut from a single diamond"),
        PlayerItem(id: "margherita", name: "Margherita",
                   story: "Twelve inches, like all the best records.",
                   looks: "A pizza with mozzarella and basil"),
        PlayerItem(id: "deep-end", name: "Deep End",
                   story: "Four lanes. The duck swims against the current.",
                   looks: "A round swimming pool with a rubber duck in it"),
        PlayerItem(id: "southerly", name: "Southerly",
                   story: "Storms turn clockwise down there, same as records.",
                   looks: "A hurricane seen from above, with the label in its eye"),
        PlayerItem(id: "raked", name: "Raked",
                   story: "Grooves, made the slow way.",
                   looks: "A raked sand garden with three stones"),
    ]

    static let defaultDisc = discs[0]

    /// An unknown one shows the black record.
    static func disc(_ id: PlayerItem.ID) -> PlayerItem { discs.first { $0.id == id } ?? defaultDisc }
}
