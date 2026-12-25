#if compiler(>=6.4)
import AppIntents
import Foundation
import MediaIntents
import MediaPlayer

// Apple’s audio schemas. They let Siri on iOS 27 understand everyday requests
// such as “play Nightcall in Mai”, “I like this song” and “play more like this”.

@available(iOS 27.0, *)
@AppEntity(schema: .audio.artist)
struct ArtistEntity {
    static let defaultQuery = ArtistQuery()
    let id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ name: String) { id = name; self.name = name }

    struct ArtistQuery: EntityQuery {
        func entities(for identifiers: [String]) async throws -> [ArtistEntity] { identifiers.map(ArtistEntity.init) }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.album)
struct AlbumEntity {
    static let defaultQuery = AlbumQuery()
    let id: String
    var title: String
    var artistName: String
    var artists: [ArtistEntity]
    var universalProductCode: String?
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)")
    }

    init(title: String, artist: String) {
        id = title + "\u{1F}" + artist
        self.title = title
        artistName = artist
        artists = [ArtistEntity(artist)]
    }

    struct AlbumQuery: EntityQuery {
        func entities(for identifiers: [String]) async throws -> [AlbumEntity] {
            identifiers.compactMap { id in
                let parts = id.components(separatedBy: "\u{1F}")
                return parts.count == 2 ? AlbumEntity(title: parts[0], artist: parts[1]) : nil
            }
        }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.song)
struct SongEntity {
    static let defaultQuery = SongQuery()
    let id: String
    var title: String
    var artistName: String
    var composerName: String?
    var albumTitle: String?
    var artists: [ArtistEntity]
    var album: AlbumEntity?
    var composers: [ArtistEntity]
    var internationalStandardRecordingCode: String?
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(artistName)")
    }

    init(_ track: Track) {
        id = Self.identifier(track)
        title = track.playerTitle
        artistName = track.artist
        albumTitle = track.album
        artists = track.artist.components(separatedBy: ", ").map(ArtistEntity.init)
        album = track.album.map { AlbumEntity(title: $0, artist: track.artist) }
        composers = []
    }

    static func identifier(_ track: Track) -> String { track.provider.rawValue + ":" + track.id }

    struct SongQuery: EntityStringQuery, IntentValueQuery {
        @Dependency private var mai: MaiOrchestrator

        @MainActor
        func entities(for identifiers: [String]) async throws -> [SongEntity] {
            var songs: [SongEntity] = []
            for id in identifiers { if let track = await mai.song(identifier: id) { songs.append(SongEntity(track)) } }
            return songs
        }

        @MainActor
        func entities(matching text: String) async throws -> [SongEntity] {
            try await mai.findSongs(text).map(SongEntity.init)
        }

        /// Siri has already worked out what was asked for. Find it.
        @MainActor
        func values(for search: AudioSearch) async throws -> [SongEntity] {
            switch search.criteria {
            case .searchQuery(let query): try await mai.findSongs(query).map(SongEntity.init)
            case .unspecified: mai.likedSongs.prefix(5).map(SongEntity.init)
            case .url: []
            @unknown default: []
            }
        }
    }
}

@available(iOS 27.0, *)
@AppEntity(schema: .audio.warmupAudioQueueResult)
struct WarmQueueEntity {
    static let defaultQuery = WarmQueueQuery()
    let id: String
    var displayRepresentation: DisplayRepresentation { "Ready to play" }
    struct WarmQueueQuery: EntityStringQuery {
        func entities(for identifiers: [String]) async throws -> [WarmQueueEntity] { [] }
        func entities(matching text: String) async throws -> [WarmQueueEntity] { [] }
    }
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.playbackAttributes)
enum PlaybackAttributes: String {
    case shuffle
    case `repeat`
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.shuffle: "Shuffle", .repeat: "Repeat"]
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.queueInsertionLocation)
enum QueueInsertionLocation: String {
    case next
    case tail
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.next: "Play Next", .tail: "Play Last"]
}

@available(iOS 27.0, *)
@AppEnum(schema: .audio.affinityState)
enum AffinityState: String {
    case like
    case dislike
    case unset
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .like: "Like", .dislike: "Dislike", .unset: "Unset"
    ]
}

@available(iOS 27.0, *)
@UnionValue
enum MaiAudio {
    case song(SongEntity)
}

@available(iOS 27.0, *)
@AppIntent(schema: .audio.playAudio)
struct PlayAudioIntent: AudioPlaybackIntent {
    var audioEntity: MaiAudio
    var playbackAttributes: Set<PlaybackAttributes>
    var warmupAudioQueueResult: WarmQueueEntity?
    var queueLocation: QueueInsertionLocation?
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        guard case .song(let song) = audioEntity, let track = await mai.song(identifier: song.id) else {
            throw SiriSession.Failure.answer("Juju can’t find that song anymore.")
        }
        try await SiriSession(mai: mai).run(.play(track, next: queueLocation != nil && mai.currentTrack != nil))
        return .result()
    }
}

/// “I like this song” while Mai is playing.
@available(iOS 27.0, *)
@AppIntent(schema: .audio.updateAudioAffinity)
struct UpdateAffinityIntent {
    var affinityState: AffinityState
    var target: MaiAudio
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        guard case .song(let song) = target else { return .result() }
        if song.id == mai.currentTrack.map(SongEntity.identifier) {
            mai.send(affinityState == .like ? .loveCurrentTrack : .unloveCurrentTrack)
        } else if let track = await mai.song(identifier: song.id) {
            if affinityState == .like { mai.addHeart(track) } else { mai.removeHeart(track) }
        }
        return .result()
    }
}

@available(iOS 27.0, *)
@AppIntent(schema: .audio.createStation)
struct CreateStationIntent {
    @Dependency private var mai: MaiOrchestrator

    @MainActor
    func perform() async throws -> some IntentResult {
        guard mai.currentTrack != nil else { throw SiriSession.Failure.nothingPlaying }
        try await SiriSession(mai: mai).run(.shortcut(.playSimilar, ""))
        return .result()
    }
}

/// Tells Siri which song “this” is.
@available(iOS 27.0, *)
enum NowPlayingEntity {
    static func identifiers(for track: Track) -> [MPAppEntityIdentifier] {
        [EntityIdentifier(for: SongEntity.self, identifier: SongEntity.identifier(track))]
            .compactMap(MPAppEntityIdentifier.init(entityIdentifier:))
    }
}
#endif
