import Foundation

enum SpokenHints {
    /// Reserve room for titles even when there are hundreds of artists in the library.
    static func make(near: [Track], loved: [Track], recent: [Track], familiar: [String]) -> [String] {
        var seen: Set<String> = ["juju"]
        var result = ["Juju"]
        func add(_ text: String) {
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.count < 100, (2...64).contains(name.count),
                  name.split(whereSeparator: \.isWhitespace).count <= 4,
                  seen.insert(name.lowercased()).inserted else { return }
            result.append(name)
        }
        let close = near.prefix(5) + loved.prefix(12)
        for track in close where track.provider.allowsLearning {
            add(track.leadArtist)
            add(track.playerTitle)
        }
        let rest = near.dropFirst(5) + loved.dropFirst(12) + recent
        for track in rest where track.provider.allowsLearning {
            add(track.leadArtist)
            if result.count >= 72 { break }
        }
        for track in rest where track.provider.allowsLearning {
            add(track.playerTitle)
            if result.count == 100 { break }
        }
        for artist in familiar {
            add(artist)
            if result.count == 100 { break }
        }
        return result
    }
}
