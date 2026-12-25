import Foundation

/// What an agent can ask the app for. The answer is always a list of real songs from the
/// listener's own service, so a model picks from what exists and can't make a song up.
enum MusicTool: Equatable, Sendable {
    /// Public playlists by exactly this name: “rainy day”, “James Bond themes”.
    case list(String)
    case years(ClosedRange<Int>)
    case charts(isDanish: Bool)
    case style(Direction)
    case artist(String)
    case album(String)
    /// A number the model has seen, or “title by artist”.
    case like(Track?, words: String)
    case search(String)
    case newReleases
    /// Stays on the phone. A model outside it never gets this one.
    case liked

    /// What Juju is doing meanwhile, for the stage.
    var doing: String {
        switch self {
        case .list(let name): "Going through “\(name)”"
        case .years(let years): years.count == 1 ? "Going back to \(years.lowerBound)" : "Going through \(years.lowerBound) to \(years.upperBound)"
        case .charts(let isDanish): isDanish ? "Checking what Denmark plays" : "Checking the charts"
        case .style(let direction): "Digging for \(direction.text)"
        case .artist(let name): "Pulling out \(name)"
        case .album(let name): "Opening \(name)"
        case .like(let song, let words): "Finding songs like \(song?.plainTitle ?? words)"
        case .search(let words): "Looking for \(words)"
        case .newReleases: "Checking what’s new"
        case .liked: "Going through what you like"
        }
    }

    /// “Slow”, “jazz”, “Danish”, “the 60s”, “no singing”: what a model fills in, as one direction.
    static func direction(style: String, mood: String?, country: String?, language: String?, era: String?, voice: String?, without: [String]) -> Direction {
        let sung = ["women": "with a female singer", "men": "with a male singer", "none": "without singing", "any": nil][voice?.lowercased() ?? "any"] ?? nil
        let words = [mood, country, style, language.map { "in " + $0 }, era.map { "from the " + $0.replacing(#/(?i)^(?:the|from the) /#, with: "") }, sung].compactMap(\.self) + without.map { "without " + $0 }
        // Every part the app understands counts, and the style is the last to go.
        if let whole = Direction.understand(words.joined(separator: " ")) { return Direction(whole) }
        var direction = Direction.understand(style).map { Direction($0) } ?? Direction(style: style.lowercased())
        for word in words { if let steer = Direction.understand("music " + word), steer.style == nil { direction = direction.following(steer) } }
        return direction
    }
}

/// The songs a model has seen, by number. Numbers are short, and a model can't misspell them.
struct SongPile: Sendable {
    /// So many songs of the queue a model sees, with the first numbers.
    static let waiting = 40

    private(set) var songs: [Track]
    private var numbers: [String: Int] = [:]

    /// The numbers of a queue are the places in it, also when it has two editions of one song.
    init(queue: [Track] = []) {
        songs = queue
        for (index, song) in queue.enumerated() {
            numbers[song.id] = index + 1
            numbers[song.normalizedDedupKey] = numbers[song.normalizedDedupKey] ?? index + 1
        }
    }

    /// “14 Take On Me by a-ha, 1984, in English”, a line for each song.
    mutating func show(_ found: [Track], limit: Int = 14, knowledge: (any SongKnowledge)? = nil) -> String {
        let lines = found.prefix(limit).map { song in
            let number = numbers[song.id] ?? numbers[song.normalizedDedupKey] ?? songs.count + 1
            if number > songs.count {
                songs.append(song)
                numbers[song.normalizedDedupKey] = number
            }
            let facts = knowledge?.facts(for: song)
            var line = "\(number) \(song.plainTitle) by \(song.leadArtist)"
            if let year = facts?.year ?? song.releaseYear { line += ", \(year)" }
            if let language = facts?.language.flatMap({ Locale(identifier: "en_US").localizedString(forLanguageCode: $0) }) { line += ", in \(language)" }
            return line
        }
        return lines.isEmpty ? "Nothing found. Try other words." : lines.joined(separator: "\n")
    }

    func song(_ number: Int) -> Track? { songs.indices.contains(number - 1) ? songs[number - 1] : nil }

    /// In the order the model wants them, without the numbers it made up.
    func picked(_ wanted: [Int]) -> [Track] {
        var seen = Set<Int>()
        return wanted.compactMap { seen.insert($0).inserted ? song($0) : nil }
    }
}
