import CryptoKit
import Foundation

/// A census of both local tables. The bytes contain folded keys, not display metadata.
private func rows(_ table: String, visit: ([Substring]) throws -> Void) throws {
    let url = URL(fileURLWithPath: "Mai/Resources/Songs/\(table).bin")
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    func offset(_ index: Int) -> Int {
        data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self))) }
    }
    for i in 0..<offset(1) {
        let line = String(decoding: data[offset(i + 2)..<offset(i + 3)], as: UTF8.self)
        try visit(line.split(separator: "\t", omittingEmptySubsequences: false))
    }
}

private func track(_ key: Substring) -> Track {
    let credit = key.split(separator: "|", maxSplits: 1)
    return Track(id: String(key), uri: "", title: String(credit[1]), artist: String(credit[0]),
                 album: nil, durationSeconds: 180, provider: .youtubeMusic)
}

private let start = Date(timeIntervalSince1970: 1_767_225_600)
private let privacy = DreamPrivacy(key: SymmetricKey(data: Data(repeating: 3, count: 32)))

private func play(_ track: Track, at: Date, requested: Bool = false, skip: Bool = false) -> RecallPlay {
    RecallPlay(id: UUID(), track: track, startedAt: at, session: nil, position: nil,
               requested: requested, heard: skip ? 12 : 180, end: skip ? .skipped : .completed)
}

private struct Census {
    var songs = [Track]()
    var styles = [String: [Track]]()

    init() throws {
        var raw = [DreamSound: Int](), anySound = 0, withStyle = 0
        try rows("SongLibrary") { row in
            let song = track(row[0])
            songs.append(song)
            let genres = row[3].split(separator: ",")
            if !genres.isEmpty { withStyle += 1 }
            for style in genres { styles[String(style), default: []].append(song) }
            // Read the stored row even when feeding a normalized title back through
            // SongTitle would remove a suffix again. Replay below uses the app lookup.
            let source: SongFacts.Source = row[9] == "m" ? .measured : .catalogue
            func level(_ i: Int) -> SongFacts.Level? {
                Int(row[i]).map { .init(value: Double($0) / 100, source: source) }
            }
            let feels = row[6].split(separator: ",").map {
                SongFacts.Label(name: String($0), weight: source == .measured ? 0.65 : 0.85, source: source)
            }
            let labels = DreamSound.sounds(in: SongFacts(feels: feels, pace: level(4), energy: level(5)))
            if !labels.isEmpty { anySound += 1 }
            for sound in labels { raw[sound, default: 0] += 1 }
        }
        precondition(SongLibrary.shared.count == songs.count, "Put both .bin links beside the executable")
        try rows("SongEar") { row in
            guard row[0].contains("|") else { return }
            for field in row[2].split(separator: ",") {
                let name = StyleBook.all[Int(field)! / 10].name
                if ["lo-fi", "children's music"].contains(name) { styles[name, default: []].append(track(row[0])) }
            }
        }
        let all = songs.map { play($0, at: start, requested: true) }
        let safe = try DreamJournal.replay(all, hearts: [], banned: [], corrections: [:])
        print("rows", songs.count, "genres", withStyle, "accepted", safe.count, "named", safe.filter(\.reviewed).count,
              "accepted style", safe.filter { !$0.styles.isEmpty }.count)
        print("any sound", anySound, "accepted", safe.filter { !$0.sounds.isEmpty }.count)
        for sound in DreamSound.allCases {
            print(sound.rawValue, raw[sound, default: 0], "accepted", safe.filter { $0.sounds.contains(sound) }.count)
        }
        for name in ["soul", "metal", "folk", "country", "jazz", "lo-fi", "children's music"] {
            print(name, styles[name]!.count, "replayed genre", safe.filter { $0.styles.contains(name) }.count)
        }
        for (artist, title, known) in [("Ace", "How Long", true), ("Ace", "No such title 82", false),
                                       ("Metallica", "No such title 82", true), ("Gummibär", "New", false)] {
            let review = DreamCatalogue.review(artist, title: title)
            precondition((review == .artist) == known, "\(artist), \(title), \(review)")
        }
        let kids = styles["children's music"]!.map { play($0, at: start, requested: true) }
        let replayed = try DreamJournal.replay(kids, hearts: [], banned: [], corrections: [:])
        precondition(replayed.isEmpty)
    }
}

private enum Profile: String, CaseIterable {
    case soul, metal, loFi, family, passive, hearts

    func truth(_ day: Int) -> String? {
        switch self {
        case .soul: day <= 45 ? "soul" : "folk"
        case .metal: day <= 60 ? "metal" : "country"
        case .loFi: "lo-fi"
        case .family: "jazz"
        case .passive: nil
        case .hearts: "metal"
        }
    }
}

private struct ListenerRun {
    let catalogue: Census
    let profile: Profile
    var state: UInt64 = 0
    var book = DreamBook()
    var asks = [RecallAsk]()
    var history = [DreamPlay]()
    var first: Int?, firstTrue: Int?
    var right = 0, stale = 0, dull = 0, other = 0
    var passives = 0, likes = 0, skips = 0, requests = 0
    var mornings = [String]()
    var earlier = Set<String>()

    mutating func draw(_ style: String?) -> Track {
        let pool = style.map { catalogue.styles[$0]! } ?? catalogue.songs
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return pool[Int(state >> 32) % pool.count]
    }

    mutating func run() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        for day in 1...90 {
            let at = start.addingTimeInterval(Double(day - 1) * 86400 + 19 * 3600)
            let now = at.addingTimeInterval(4 * 3600)
            let style = profile.truth(day)
            let active = profile == .family ? day % 7 < 4 : day % 7 < 6
            let deliberate = profile == .passive ? day % 15 == 1 : active
            var rows = [RecallPlay](), hearts = [RecallHeart]()
            func request(_ subject: String) {
                let topic = DreamTopic.style(subject)
                if !topic.isOffLimits { asks.append(RecallAsk(id: UUID(), at: at, topic: topic)) }
            }
            if profile == .family {
                request("kids music")
                rows.append(play(draw("children's music"), at: at.addingTimeInterval(-3600), requested: true))
            }
            if deliberate, profile != .hearts { request(style ?? "jazz") }
            for j in 0..<18 {
                let time = at.addingTimeInterval(Double(j + 1) * 185)
                let want = deliberate && j == 0 && profile != .loFi
                let liked = want && (profile == .hearts || day % 3 == 0)
                let skip = j == 8 && day % 2 == 0
                let target = j < 12 && deliberate ? style : nil
                let song = draw(target)
                if liked {
                    hearts.append(RecallHeart(id: UUID(), provider: .youtubeMusic, song: song.id,
                                              at: time.addingTimeInterval(40), isLoved: true, current: true))
                    likes += 1
                } else if skip { skips += 1 }
                else if want { requests += 1 }
                else { passives += 1 }
                rows.append(play(song, at: time, requested: want && !liked, skip: skip))
            }
            // Each simulated day arrives once. Previously seen rows stay untouched.
            history += try DreamJournal.replay(rows.reversed(), hearts: hearts, banned: [], corrections: [:])
            history.removeAll { $0.at <= now.addingTimeInterval(-14 * 86400) }
            let input = DreamInput(now: now, calendar: calendar, revision: UInt64(day), retentionDays: 14,
                                   enabled: true, isPrivate: false, notes: [], plays: history, asks: asks)
            if let next = try book.dreaming(input, privacy: privacy) { book = next }
            for item in book.night(at: now, calendar: calendar)?.memories ?? [] {
                if first == nil { first = day }
                let name = item.topic.name
                if name == style && item.kind == .choice {
                    right += 1
                    if firstTrue == nil { firstTrue = day }
                } else if earlier.contains(name) && name != style { stale += 1 }
                else if ["rock", "pop"].contains(name) { dull += 1 }
                else {
                    other += 1
                    print("  extra", day, item.sentence)
                }
            }
            if let style { earlier.insert(style) }
            if let morning = book.takeMorning(at: now, calendar: calendar) { mornings.append("\(day) \(morning.sentence)") }
            if day % 30 == 0 {
                print(profile.rawValue, day, "first", first ?? 0, "true day", firstTrue ?? 0,
                      "true", right, "stale", stale, "dull", dull, "other", other)
            }
        }
        print("  asks", asks.count, "named", requests, "hearts", likes, "skips", skips, "passive", passives)
        print("  mornings", mornings)
    }
}

@main
struct RealStudy {
    static func main() throws {
        let catalogue = try Census()
        let seeds = CommandLine.arguments.dropFirst().map { UInt64($0)! }
        for seed in seeds.isEmpty ? [27_001] : seeds {
            print("base", seed)
            for (index, profile) in Profile.allCases.enumerated() {
                var run = ListenerRun(catalogue: catalogue, profile: profile, state: seed + UInt64(index))
                try run.run()
            }
        }
    }
}
