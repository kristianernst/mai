import Foundation

enum DreamSound: String, CaseIterable, Codable, Sendable {
    case slow, upbeat, calm, fun
}

enum DreamContext: String, CaseIterable, Codable, Sendable {
    case evening, weekendMorning, headphones, moving
}

enum DreamTopic: Hashable, Codable, Sendable {
    case artist(String)
    case album(artist: String, title: String)
    case song(artist: String, title: String)
    case sound(DreamSound)
    case style(String)

    var name: String {
        switch self {
        case .artist(let artist): artist
        case let .album(artist, title), let .song(artist, title): "“\(title)” by \(artist)"
        case .sound(let sound): "\(sound.rawValue) songs"
        case .style(let name): name
        }
    }

    var artist: String? {
        switch self {
        case .artist(let name), .album(let name, _), .song(let name, _): name
        default: nil
        }
    }

    var key: String {
        let parts = switch self {
        case .artist(let name): ["artist", name]
        case let .album(artist, title): ["album", artist, title]
        case let .song(artist, title): ["song", artist, title]
        case .sound(let sound): ["sound", sound.rawValue]
        case .style(let name): ["style", StyleBook.style(named: name)?.name ?? name]
        }
        return parts.map(Self.fold).joined(separator: "\u{1f}")
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }
}

/// A view of the listener's own rows. Neither snapshot stores these words.
struct DreamNote: Identifiable, Equatable, Sendable {
    enum Rule: Equatable, Sendable { case like, avoid, wrong, only(DreamContext) }

    let id: Int
    let topic: DreamTopic
    let words: String
    let rule: Rule
    let at: Date
    var until: Date?

    /// Input order breaks timestamp ties, oldest insert first.
    static func current(_ notes: [Self], at now: Date) -> [Self] {
        var latest = [String: Self]()
        for note in notes where note.at <= now && (note.until.map { now < $0 } ?? true) {
            let key = note.topic.key
            if let other = latest[key], other.at > note.at { continue }
            latest[key] = note
        }
        return latest.values.sorted { $0.at == $1.at ? $0.id < $1.id : $0.at > $1.at }
    }
}

struct DreamEvidence: Codable, Equatable, Sendable {
    let first: Date
    let last: Date
    let days: Int
    var earlierDays = 0
    var heart: Date?
    var askedDays: Int?
}

struct DreamMemory: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case choice, cooling, fullAlbum, rediscovery }

    let topic: DreamTopic
    let kind: Kind
    let context: DreamContext?
    let evidence: DreamEvidence
    let expires: Date

    var id: String { topic.key }

    var sentence: String {
        let days = evidence.days
        switch kind {
        case .choice:
            let picked = evidence.askedDays == days ? "You asked for \(topic.name)" : "You picked \(topic.name)"
            switch context {
            case .evening: return "\(picked) on \(days) evenings."
            case .weekendMorning: return "\(picked) on \(days) weekend mornings."
            case .headphones: return "\(picked) on headphones on \(days) different days."
            case .moving: return "\(picked) while moving on \(days) different days."
            case nil: return "\(picked) on \(days) different days."
            }
        case .cooling:
            return "You picked \(topic.name) on \(evidence.earlierDays) days, then skipped early on \(days)."
        case .fullAlbum:
            return "You finished \(topic.name) on \(days) different days."
        case .rediscovery:
            return "You liked \(topic.name) and its last recorded play was over three weeks ago."
        }
    }
}

struct DreamNight: Codable, Equatable, Sendable {
    let date: Date
    let memories: [DreamMemory]
    let morning: DreamMemory?

    /// The DJ resolves these threads against today's allowed choices at playback time.
    var mix: [DreamMemory] {
        var artists = Set<String>()
        var result = [DreamMemory]()
        for item in memories where item.kind != .cooling {
            if let artist = item.topic.artist, !artists.insert(DreamTopic.fold(artist)).inserted { continue }
            result.append(item)
            if result.count == 3 { break }
        }
        return result
    }
}
