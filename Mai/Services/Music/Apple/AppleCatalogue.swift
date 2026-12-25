import Foundation
import struct MusicKit.Album
import struct MusicKit.Artist
import struct MusicKit.MusicDataRequest
import struct MusicKit.Playlist
import struct MusicKit.Song

/// Apple Music's catalogue: what exists, who sings it, and which playlists it's on.
/// It asks Apple's web interface directly, because one request there brings songs together with their artists.
actor AppleCatalogue {
    /// The one way to Apple and back. Tests answer it themselves.
    typealias Ask = @Sendable (_ path: String, _ method: String, _ body: Data?) async throws -> Data

    private let ask: Ask
    /// Songs as Apple's player wants them, for whatever Juju has come across.
    private var known: [String: Song] = [:]
    private var artists: [String: Artist] = [:]
    private var listsFound: [String: [ListedSongs]] = [:]

    init(ask: @escaping Ask = AppleCatalogue.live) { self.ask = ask }

    static let live: Ask = { path, method, body in
        let start = path.hasPrefix("me/") ? "" : "catalog/\(try await MusicDataRequest.currentCountryCode)/"
        guard let url = URL(string: "https://api.music.apple.com/v1/" + start + path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        (request.httpMethod, request.httpBody) = (method, body)
        return try await MusicDataRequest(urlRequest: request).response().data
    }

    // MARK: - Looking things up

    func search(_ words: String, limit: Int) async throws -> [Song] {
        remember(try await find(words, "songs", limit: min(25, limit), more: "&include[songs]=artists").songs)
    }

    /// The artist people mean by that name, with their best songs and who else is like them.
    func artist(_ name: String) async throws -> Artist? {
        let key = SongTitle.fold(name)
        if let known = artists[key] { return known }
        let found = try await find(name, "artists", limit: 5).artists
        // Apple always finds somebody. “Olsen Brothers” may be Brødrene Olsen, but a trip to Skagen is nobody.
        let words = Set(key.split(separator: " ").filter { $0.count > 2 })
        guard let best = found.first(where: { SongTitle.fold($0.name) == key })
                ?? found.first(where: { !words.isDisjoint(with: SongTitle.fold($0.name).split(separator: " ")) || SongRequest.likeness($0.name, name) >= 0.7 }) else { return nil }
        let artist: Artist? = try await get("artists/\(best.id)?views=similar-artists,top-songs,latest-release").first
        artists[key] = artist
        return artist
    }

    func topSongs(by name: String) async throws -> [Song] {
        guard let artist = try await artist(name) else { return [] }
        return remember(try await get("artists/\(artist.id)/view/top-songs?limit=50&include=artists"))
    }

    func latest(by name: String, _ kind: Release) async throws -> [Song] {
        guard let artist = try await artist(name) else { return [] }
        func releases(_ view: String) async throws -> [Album] { try await get("artists/\(artist.id)/view/\(view)?limit=25") }
        let found: [Album] = switch kind {
        case .any: if let latest = artist.latestRelease, !Self.isReissue(latest) { [latest] } else { try await releases("full-albums") + releases("singles") }
        case .song: try await releases("singles")
        case .album: try await releases("full-albums")
        }
        // The anniversary edition of an old record isn't their new one.
        let new = found.filter { !Self.isReissue($0) }
        guard let newest = (new.isEmpty ? found : new).max(by: { ($0.releaseDate ?? .distantPast) < ($1.releaseDate ?? .distantPast) }) else { return [] }
        return try await songs(on: newest)
    }

    /// The best match, and the record as it came out before its deluxe edition.
    func album(_ words: String) async throws -> [Song] {
        let all = try await find(words, "albums", limit: 10).albums, wanted = Set(SongTitle.fold(words).split(separator: " "))
        // “The Wall” is also what somebody nobody knows calls a single.
        let records = all.filter { $0.isSingle != true && !$0.title.hasSuffix(" - Single") }, found = records.isEmpty ? all : records
        // A remaster is the same record.
        let plain = found.filter { album in
            let name = SongTitle(Self.recordName(album.title))
            return name.editions.allSatisfy { $0.contains("remaster") } && Set(name.base.split(separator: " ")).isSubset(of: wanted)
        }
        guard let album = plain.first ?? found.first else { return [] }
        return try await songs(on: album)
    }

    private func songs(on album: Album) async throws -> [Song] {
        remember(try await get("albums/\(album.id)/tracks?limit=100&include=artists"))
    }

    /// What similar artists are known for, the ones closest in style and time first.
    func related(to track: Track, limit: Int) async throws -> [Song] {
        guard let artist = try await artist(track.leadArtist) else { return [] }
        let near = (artist.similarArtists ?? []).prefix(10).map(\.id.rawValue)
        let others: [Artist] = near.isEmpty ? [] : try await get("artists?ids=\(near.joined(separator: ","))&views=top-songs&include[songs]=artists")
        let seed = known[track.id], styles = Set(seed?.genreNames ?? []).subtracting(["Music"]), year = track.releaseYear
        func distance(_ song: Song) -> Double {
            let years = year.flatMap { a in song.year.map { Double(abs(a - $0)) } } ?? 12
            return years / 12 + (styles.isDisjoint(with: song.genreNames) ? 1.5 : 0)
        }
        let rows = ([artist] + others).map { one in
            Array((one.topSongs ?? []).filter { SongTitle($0.title).base != SongTitle(track.title).base }.sorted { distance($0) < distance($1) }.prefix(one.id == artist.id ? 2 : 4))
        }
        return remember(Array(Topic.interleave(rows).prefix(limit)))
    }

    /// The songs themselves, for the player, in the same order. What Apple doesn't have any more is left out.
    func songs(for tracks: [Track]) async throws -> [(track: Track, song: Song)] {
        let missing = tracks.map(\.id).filter { known[$0] == nil }
        for start in stride(from: 0, to: missing.count, by: 100) {
            remember(try await get("songs?ids=\(missing[start..<min(start + 100, missing.count)].joined(separator: ","))&include=artists"))
        }
        return tracks.compactMap { track in known[track.id].map { (track, $0) } }
    }

    // MARK: - Playlists

    /// The songs of one playlist, and whether its name says exactly what was asked for.
    struct ListedSongs: Sendable {
        let name: String
        let isExact: Bool
        let songs: [Song]
    }

    /// The playlists that go by these words. Apple's own editors come first.
    func lists(called words: String, count: Int = 2) async throws -> [ListedSongs] {
        if let found = listsFound[words] { return found }
        let others = AppleLists.names(for: words), names = others ?? [words]
        var chosen: [(list: Playlist, isExact: Bool)] = []
        // All at once, because somebody is waiting.
        let searches = names.map { name in Task { try await playlists(name) } }
        for (name, search) in zip(names, searches) {
            let hits = try await search.value
            for hit in ListName.best(hits.map { ($0.name, $0.kind == .editorial) }, for: name, count: others == nil ? count : 1) where !chosen.contains(where: { $0.list.id == hits[hit.index].id }) {
                chosen.append((hits[hit.index], hit.isExact || others != nil))
            }
        }
        guard !chosen.isEmpty else { return [] }
        let full: [Playlist] = try await get("playlists?ids=\(chosen.map(\.list.id.rawValue).joined(separator: ","))&include=tracks&include[songs]=artists")
        let lists = chosen.compactMap { one in
            full.first { $0.id == one.list.id }.map { list in
                ListedSongs(name: list.name, isExact: one.isExact, songs: remember((list.tracks ?? []).compactMap { if case .song(let song) = $0 { song } else { nil } }))
            }
        }
        if listsFound.count > 60 { listsFound.removeAll() }
        listsFound[words] = lists
        return lists
    }

    private func playlists(_ words: String) async throws -> [Playlist] { try await find(words, "playlists", limit: 15).playlists }

    #if DEBUG
    /// To see what Apple calls things, for `AppleLists`. A star is one by its own editors.
    func listNames(for words: String) async throws -> [String] {
        try await playlists(words).map { ($0.kind == .editorial ? "* " : "  ") + $0.name + " (\($0.curatorName ?? "?"))" }
    }
    #endif

    // MARK: - The listener's library

    struct Library: Sendable { var recent: [Song] = [], favourites: [Song] = [] }

    /// What they played lately, and what has a star.
    func library() async throws -> Library {
        try Task.checkCancellation()
        let recent = try await owned("me/recent/played/tracks?limit=30&types=songs")
        try Task.checkCancellation()
        return Library(recent: recent, favourites: (try? await favourites()) ?? [])
    }

    /// Apple keeps them in a playlist of its own.
    private func favourites() async throws -> [Song] {
        let lists: [Playlist] = try await get("me/library/playlists?limit=100")
        try Task.checkCancellation()
        guard let list = lists.first(where: { AppleLists.favourites.contains($0.name.lowercased()) }) else { return [] }
        return try await owned("me/library/playlists/\(list.id)/tracks?limit=100")
    }

    /// A page of somebody's library or history, as the catalogue has these songs.
    private func owned(_ path: String) async throws -> [Song] {
        let page: [Owned] = try await get(path)
        try Task.checkCancellation()
        // The listener's library doesn't belong in the catalogue's shared song cache.
        let ids = page.compactMap(\.catalogID)
        guard !ids.isEmpty else { return [] }
        let songs: [Song] = try await get("songs?ids=\(ids.joined(separator: ","))&include=artists")
        let byID = Dictionary(songs.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    /// Apple's own words: adding puts it among the favourite songs, and without a rating it's no favourite.
    func setFavourite(_ isFavourite: Bool, _ id: String) async throws {
        _ = try await fetch(isFavourite ? "me/favorites?ids[songs]=\(id)" : "me/ratings/songs/\(id)", method: isFavourite ? "POST" : "DELETE")
    }

    func savePlaylist(_ name: String, of songs: [String]) async throws {
        struct Wish: Encodable {
            struct Attributes: Encodable { let name: String, description = "Made with Juju" }
            struct Relationships: Encodable { struct Tracks: Encodable { struct Song: Encodable { let id: String, type = "songs" }; let data: [Song] }; let tracks: Tracks }
            let attributes: Attributes, relationships: Relationships
        }
        let wish = Wish(attributes: .init(name: name), relationships: .init(tracks: .init(data: songs.map { .init(id: $0) })))
        _ = try await fetch("me/library/playlists", method: "POST", body: JSONEncoder().encode(wish))
    }

    private struct Owned: Decodable {
        struct Attributes: Decodable { struct Play: Decodable { let catalogId: String? }; let playParams: Play? }
        let id: String, type: String
        let attributes: Attributes?
        var catalogID: String? { attributes?.playParams?.catalogId ?? (type == "songs" ? id : nil) }
    }

    // MARK: - The people behind a song

    func credits(for track: Track) async throws -> SongCredits? {
        let found: [Song] = try await get("songs/\(track.id)?include=artists,albums")
        guard let song = found.first else { return nil }
        let artist = try? await artist(track.leadArtist)
        var credits = SongCredits()
        credits.performers = song.artists?.map(\.name) ?? [song.artistName]
        // “Benny Andersson, Björn Ulvaeus & Stig Anderson”
        credits.writers = song.composerName?.replacing(" & ", with: ", ").components(separatedBy: ", ").filter { !$0.isEmpty } ?? []
        credits.label = song.albums?.first?.recordLabelName
        credits.artist = artist.map { artist in
            .init(name: artist.name, about: (artist.editorialNotes?.standard ?? artist.editorialNotes?.short)?.replacing(/<[^>]+>/, with: ""), songs: artist.topSongs?.map(\.title) ?? [])
        }
        return credits
    }

    // MARK: - Asking

    private struct Found: Decodable {
        struct Results: Decodable { var songs: Page<Song>?, artists: Page<Artist>?, albums: Page<Album>?, playlists: Page<Playlist>? }
        let results: Results
        var songs: [Song] { results.songs?.items ?? [] }
        var artists: [Artist] { results.artists?.items ?? [] }
        var albums: [Album] { results.albums?.items ?? [] }
        var playlists: [Playlist] { results.playlists?.items ?? [] }
    }

    /// A list where one thing nobody can read, like a video among songs, doesn't spoil the others.
    private struct Page<Item: Decodable>: Decodable {
        private struct Slot: Decodable { let item: Item?; init(from decoder: any Decoder) { item = try? Item(from: decoder) } }
        private let data: [Slot]
        var items: [Item] { data.compactMap(\.item) }
    }

    private func find(_ words: String, _ type: String, limit: Int, more: String = "") async throws -> Found {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        let term = words.addingPercentEncoding(withAllowedCharacters: allowed) ?? words
        return try JSONDecoder().decode(Found.self, from: try await fetch("search?term=\(term)&types=\(type)&limit=\(limit)\(more)"))
    }

    private func get<Item: Decodable>(_ path: String) async throws -> [Item] {
        try JSONDecoder().decode(Page<Item>.self, from: try await fetch(path)).items
    }

    /// Leaves out what nobody here reads, which makes a playlist three times quicker. Apple doesn't mention it
    /// anywhere, so whenever it doesn't work the whole answer will do.
    private static let short = "&fields[artists]=name&omit[resource]=autos"

    /// Apple sometimes answers with nothing at all, and with everything a moment later.
    @discardableResult
    private func fetch(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        func encoded(_ path: String) -> String { path.replacingOccurrences(of: "[", with: "%5B").replacingOccurrences(of: "]", with: "%5D") }
        let quick = path.contains("include") ? encoded(path + Self.short) : encoded(path), path = encoded(path)
        for (attempt, pause) in [(quick, 250), (path, 700)] {
            do { return try await ask(attempt, method, body) } catch {
                try Task.checkCancellation()
                if (error as? URLError)?.code == .notConnectedToInternet { throw error }
                try await Task.sleep(for: .milliseconds(pause))
            }
        }
        return try await ask(path, method, body)
    }

    @discardableResult
    private func remember(_ songs: [Song]) -> [Song] {
        if known.count > 4000 { known.removeAll() }
        for song in songs { known[song.id.rawValue] = song }
        CatalogueEar.shared.observe(songs.map { ($0.id.rawValue, $0.genreNames, $0.hasLyrics) })
        return songs
    }

    /// “Justice & The Weeknd” are two, “Simon & Garfunkel” are one. Apple mostly says so itself. Otherwise
    /// it's two when the first of them is known alone, and nobody is known by the whole name.
    static func artists(_ name: String) -> String {
        func isKnown(_ name: String) -> Bool { Crate.entry(for: name) != nil || SongLibrary.shared.knows(artist: name) || CatalogueEar.shared.knows(artist: name) }
        let names = name.replacing(" & ", with: ", ").components(separatedBy: ", ")
        return names.count > 1 && !isKnown(name) && isKnown(names[0]) ? names.joined(separator: ", ") : name
    }

    /// “Nightcall – Single” is called Nightcall.
    private static func isReissue(_ album: Album) -> Bool { !SongTitle(recordName(album.title)).editions.isEmpty }
    static func recordName(_ title: String) -> String { title.replacing(#/ - (?:Single|EP)$/#, with: "") }
}

extension Song {
    var year: Int? { releaseDate.map { Calendar.utc.component(.year, from: $0) } }
}

extension Calendar {
    /// A song from 1 January doesn't come out a year earlier in America.
    static let utc: Calendar = { var utc = Calendar(identifier: .gregorian); utc.timeZone = .gmt; return utc }()
}

extension Track {
    init(_ song: Song) {
        let names = song.artists.map { $0.map(\.name) } ?? [], id = song.id.rawValue
        self.init(id: id, uri: MusicService.appleMusic.uri(for: id), title: song.title,
                  artist: names.isEmpty ? AppleCatalogue.artists(song.artistName) : names.joined(separator: ", "),
                  album: song.albumTitle.map(AppleCatalogue.recordName), durationSeconds: song.duration, provider: .appleMusic,
                  artworkURL: song.artwork?.url(width: 1000, height: 1000), releaseYear: song.year,
                  // Whatever is explicit has to be marked.
                  isExplicit: song.contentRating == .explicit)
    }
}
