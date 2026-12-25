import Foundation

/// Where a song comes from. The names are stored, so they never change.
enum MusicProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case appleMusic = "apple_music"
    case spotify = "spotify"
    case youtubeMusic = "youtube_music"
    #if DEBUG
    case ambient = "ambient"
    #endif

    var id: String { rawValue }

    var service: MusicService {
        switch self {
        case .appleMusic: .appleMusic
        case .spotify: .spotify
        case .youtubeMusic: .youtubeMusic
        #if DEBUG
        case .ambient: .preview
        #endif
        }
    }

    var displayName: String { service.name }
    /// May what plays there teach Juju anything?
    var allowsLearning: Bool { service.terms.learning }

    /// What somebody can choose from today, the best first.
    static var choices: [MusicProviderKind] { choices(on: MusicService.today) }

    static func choices(on day: Date, isPersonal: Bool = isPersonalBuild) -> [MusicProviderKind] {
        allCases.filter { $0.service.isOpen(on: day) && (isPersonal || $0.service.terms.publishing) }
    }

    /// Only project-personal.yml opts in to the other services.
    static var isPersonalBuild: Bool {
        #if PERSONAL
        true
        #else
        false
        #endif
    }

    /// Keep a personal selection on disk, but never activate it in a build without that service.
    static func chosen(in defaults: UserDefaults, isPersonal: Bool = isPersonalBuild, on day: Date = MusicService.today) -> MusicProviderKind {
        let saved = defaults.string(forKey: "mai.musicProvider").flatMap(MusicProviderKind.init)
        let legacy = isPersonal && defaults.string(forKey: "mai.ytmBridgeURL") != nil
        let kind = saved ?? (legacy ? .youtubeMusic : .defaultForBuild)
        return choices(on: day, isPersonal: isPersonal).contains(kind) ? kind : .appleMusic
    }

    static var defaultForBuild: MusicProviderKind { .appleMusic }
}

/// A music service, described once: what it can do, and what its terms allow. The rest of the app
/// asks these questions and never which service is on. New terms, or a new service, are a change here.
struct MusicService: Sendable {
    let name: String
    /// What somebody needs before it plays.
    let needs: String
    /// “tidal”, “youtube”: how people call it when they talk.
    let spokenNames: [String]
    /// What Juju looks at in the listener's account and what becomes of it, as the privacy page says it.
    let reads: String

    // MARK: What it can do

    /// Who makes the sound, and with it has the lock screen and the volume.
    var player: Player
    enum Player: Sendable {
        /// Juju, which can also dance to it.
        case juju
        /// The service's own player, inside this app.
        case beside
        /// Another app.
        case elsewhere
    }
    var hasOwnPlayer: Bool { player != .juju }

    /// Songs that wait can be moved, swapped and taken out. Otherwise the player only takes more of
    /// them, and a new order starts the song that's on over at the same second.
    var hasOpenQueue: Bool
    /// Every look at its player is a request that counts. Juju looks seldom, and counts along in between.
    var countsLooks: Bool
    /// Playlists that other people made can be found and read.
    var hasPublicLists: Bool
    /// Its search finds a song by a line of its words. Otherwise the words have to come from somewhere else.
    var knowsWords: Bool

    // MARK: What it allows

    let terms: Terms

    struct Terms: Sendable {
        /// Plays and likes may teach Juju somebody's taste.
        var learning: Bool
        /// A language model may know which songs these are.
        var models: Bool
        /// Likes and plays may go along to OpenAI when it picks music by itself.
        var sharingTaste: Bool
        /// Juju may talk while a song plays. Otherwise they take turns.
        var talkingOver: Bool
        /// Words from somewhere else may run along with a song.
        var lyrics: Bool
        /// A video may have the song in it.
        var filming: Bool
        /// Covers may become round, or lose a corner.
        var croppedCovers: Bool
        /// It may be part of an app that everybody can get.
        var publishing: Bool
        /// From this day on, its terms don't allow an app like Juju at all.
        var closes: Date?
        /// Where that is written.
        var written: [String]
        /// When somebody last read it.
        var read: String
    }

    func isOpen(on day: Date = today) -> Bool { terms.closes.map { day < $0 } ?? true }

    /// The day that counts for the terms. The tests always run on the same one, or they'd fail when a service closes.
    static var today: Date {
        #if DEBUG
        if let day = ProcessInfo.processInfo.environment["MAI_TODAY"], let date = try? Date(day, strategy: .iso8601.year().month().day()) { return date }
        #endif
        return .now
    }

    let songURI: String
    let songPage: String?

    func uri(for id: String) -> String { songURI + id }
    /// Where anyone can open the song.
    func page(for id: String) -> URL? { songPage.flatMap { URL(string: $0 + (id.components(separatedBy: ":").last ?? id)) } }
}

// MARK: - The services

extension MusicService {
    static let appleMusic = MusicService(
        name: "Apple Music",
        needs: "Needs an Apple Music subscription",
        spokenNames: ["apple music", "apple"],
        reads: "What you played lately and your favourite songs, so Juju chooses better. Those lists stay on this iPhone. In a private session, Apple Music doesn’t note what plays either, from iOS 26.4.",
        player: .beside, hasOpenQueue: true, countsLooks: false, hasPublicLists: true, knowsWords: true,
        terms: Terms(
            learning: true,
            models: true,
            // “Metadata from users (such as playlists and favorites) may be used only to provide a service or function that is
            // clearly disclosed”. So it helps Juju choose on this phone, and that's where it stays. Their own AI sees what's on,
            // what waits and what played in Juju, because they've said yes to exactly that.
            sharingTaste: false,
            // “MusicKit Content cannot be synchronized with any other content, unless otherwise permitted by Apple”
            talkingOver: false,
            lyrics: false,
            // “… to create audio or video files that can be shared to social media, you'll need to contact rights-holders directly”
            filming: false,
            croppedCovers: true,
            publishing: true,
            closes: nil,
            written: ["Apple Developer Program License Agreement, 3.3.6 D", "App Review Guidelines, 4.5.2"],
            read: "2026-12-25"),
        songURI: "applemusic:song:",
        songPage: "https://music.apple.com/\(Locale.current.region?.identifier.lowercased() ?? "us")/song/")

    static let spotify = MusicService(
        name: "Spotify",
        needs: "Needs Spotify Premium",
        spokenNames: ["spotify"],
        reads: "Your liked songs and what you played lately, to play them for you. Juju learns nothing from them.",
        player: .elsewhere, hasOpenQueue: false, countsLooks: true, hasPublicLists: false, knowsWords: false,
        terms: Terms(
            // “Do not analyze the Spotify Content …, or building profiles of users”
            learning: false,
            // “… or otherwise ingest Spotify Content into a machine learning or AI model”
            models: false,
            sharingTaste: false,
            // “Do not permit any device or system to segue, mix, re-mix, or overlap any Spotify Content with any other audio content”
            talkingOver: false,
            // “… integrated with streams or any other content from another service, including but not limited to song lyrics”
            lyrics: false,
            // “Do not synchronize any sound recordings with any visual media”
            filming: false,
            croppedCovers: false,
            publishing: false,
            // “Do not create an agent or assistant (including any AI agent or AI assistant)”, from 7 January 2027
            closes: DateComponents(calendar: Calendar(identifier: .gregorian), year: 2027, month: 1, day: 7).date,
            written: ["https://developer.spotify.com/policy", "https://developer.spotify.com/terms"],
            read: "2026-12-24"),
        songURI: "spotify:track:",
        songPage: "https://open.spotify.com/track/")

    static let youtubeMusic = MusicService(
        name: "YouTube Music",
        needs: "Search here or play through a Mac",
        spokenNames: ["youtube music", "youtube"],
        reads: "Your liked songs and what you played lately, if your Mac is signed in, so Juju chooses better.",
        player: .juju, hasOpenQueue: true, countsLooks: false, hasPublicLists: true, knowsWords: false,
        // There's no agreement for apps. It plays through a program at home, for one listener.
        terms: Terms(learning: true, models: true, sharingTaste: true, talkingOver: true, lyrics: true, filming: true, croppedCovers: true,
                     publishing: false, closes: nil, written: ["https://www.youtube.com/t/terms"], read: "2026-12-23"),
        songURI: "ytm:track:",
        songPage: "https://music.youtube.com/watch?v=")

    #if DEBUG
    /// Sounds the app makes itself, to look at the screens without any account.
    static let preview = MusicService(
        name: "Preview", needs: "No account needed", spokenNames: [], reads: "",
        player: .juju, hasOpenQueue: true, countsLooks: false, hasPublicLists: true, knowsWords: false,
        terms: Terms(learning: true, models: true, sharingTaste: true, talkingOver: true, lyrics: true, filming: true, croppedCovers: true,
                     publishing: false, closes: nil, written: [], read: ""),
        songURI: "mai:ambient:", songPage: nil)
    #endif
}

extension Track {
    /// Where anyone can open the song.
    var link: URL? { provider.service.page(for: id) }

    /// A song by its name alone, from nowhere in particular. It can be looked up, but not played.
    init(named title: String, by artist: String, id: String = "", album: String? = nil, durationSeconds: Double? = nil, releaseYear: Int? = nil) {
        self.init(id: id, uri: "", title: title, artist: artist, album: album, durationSeconds: durationSeconds, provider: .youtubeMusic, releaseYear: releaseYear)
    }
}
