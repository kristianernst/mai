import Foundation

/// A snapshot for one queue. In particular a skip must not become an
/// endorsement just because the provider put that track in "recent".
struct MixTaste {
    typealias Reason = PersonalMix.Reason
    typealias Source = PersonalMix.Source

    let context: DJContext
    let history: MixHistory
    let bans: DJCandidateRanker.BanFilter
    let now = Date()
    let explore: Bool
    let refilling: Bool
    var names = [String: String]()
    var styles = [String]()
    var feel: DirectionFit?
    var anchors = [Track]()
    var known = [String: Set<String>]()
    var proof = [String: Reason]()
    var strength = [String: Int]()
    var regulars = Set<String>()
    var excluded = Set<String>()
    var avoided = Set<String>()
    var skipped: Track?
    private var rejected = Set<String>()
    var previous = [String]()
    var follows: Track? { history.following }
    var hasOpener: Bool { anchors.contains { !excluded.contains(Self.title($0.title)) && !avoided.contains(Self.billing($0.leadKey)) } }

    // A broad guard just for a listening session, never a durable recording ID.
    static func title(_ title: String) -> String {
        SongTitle.shortName(of: title) ?? SongTitle(title).base
    }

    static func billing(_ name: String) -> String {
        var words = name.split(separator: " ")
        if words.count >= 3, let last = words.last, ["trio", "quartet", "quintet", "sextet"].contains(last) {
            words.removeLast()
            if words.first == "the" { words.removeFirst() }
        }
        return words.joined(separator: " ")
    }

    init(_ context: DJContext, reason: SetPlanReason, history: MixHistory) {
        self.context = context
        refilling = reason == .refill
        self.history = history
        let taste = context.taste
        bans = .init(taste.bannedArtists)
        explore = reason == .discoverFresh || history.provider.allowsLearning && taste.isStagnating
        if case .earlySkip(let song) = reason { skipped = song ?? context.currentTrack }
        if let skipped {
            avoided.insert(Self.billing(skipped.leadKey))
            excluded.insert(Self.title(skipped.title))
        }
        var seen = Set<String>()
        for song in [context.currentTrack].compactMap({ $0 }) + context.recentQueueHistory where seen.insert(song.id).inserted {
            excluded.insert(Self.title(song.title))
            if previous.count < 9 { previous.append(Self.billing(song.leadKey)) }
        }
        if history.provider.allowsLearning {
            remember(taste)
        }
        for name in history.artists.prefix(12) where !bans.matches(name) { names[SongTitle.fold(name)] = name }
        for wish in history.styles + taste.preferenceNotes.prefix(16) {
            let text = SongTitle.fold(wish)
            let words = text.components(separatedBy: " ")
            guard Set(words).isDisjoint(with: ["no","not","never","avoid","hate","dislike","dont","ikke","aldrig"]) else { continue }
            let prefixes = ["i love ", "i like ", "i prefer ", "i really like ", "i really love ", "always play ", "jeg elsker "]
            let prefix = prefixes.first(where: text.hasPrefix)
            let music = String(text.dropFirst(prefix?.count ?? 0))
            if feel == nil, let quality = Direction.understand(music)?.qualities.first {
                var wanted = Direction()
                wanted.qualities = [quality]
                feel = DirectionFit(wanted)
                if let list = wanted.lists.first { styles.append(list) }
            }
            // Only a known label or artist can leave the phone, never a note.
            for hit in StyleBook.find(in: words) where !styles.contains(hit.style.name) {
                styles.append(hit.style.name)
            }
            if prefix != nil, Crate.entry(for: music) != nil || CatalogueEar.shared.knows(artist: music) {
                names[music] = music
            }
        }
        if let follows {
            excluded.insert(Self.title(follows.title))
            if !bans.matches(follows) { names[follows.leadKey] = follows.leadArtist }
        }
        names = names.filter { !avoided.contains(Self.billing($0.key)) && !bans.matches($0.value) }
    }

    private mutating func remember(_ taste: TasteSnapshot) {
        let calendar = Calendar.current
        var here = [String: Set<Date>](), elsewhere = [String: Set<Date>]()
        var skips = [String: Set<String>](), leftOut = Set<String>()
        var seen = Set<String>()
        func add(_ t: Track, _ why: Reason, _ weight: Int) {
            guard t.provider == history.provider, !t.id.isEmpty else { return }
            guard !bans.matches(t) else { leftOut.insert(t.leadKey); return }
            let artist = t.leadKey
            let title = Self.title(t.title)
            if (taste.lastPlayed(t).map { now.timeIntervalSince($0) < 36 * 3600 }) == true {
                excluded.insert(title)
            }
            strength[artist, default: 0] += weight
            names[artist] = t.leadArtist
            known[title, default: []].insert(artist)
            guard seen.insert(t.id).inserted else { return }
            proof[t.id] = why
            anchors.append(t)
        }

        for t in taste.likedTracks.prefix(100) { add(t, .heart, 6) }
        for row in history.plays.prefix(500) where row.track.provider == history.provider {
            let t = row.track, artist = t.leadKey, title = Self.title(t.title)
            let age = now.timeIntervalSince(row.startedAt)
            if age < 36 * 3600 { excluded.insert(title) }
            if row.end == .skipped && age < 14 * 86400 {
                excluded.insert(title)
                rejected.insert(title)
                if (row.heard ?? 0) < 28 { skips[artist, default: []].insert(title) }
            }
            guard row.end == .completed || (row.requested == true && row.end != .skipped && row.end != .failed) else { continue }
            add(t, row.requested == true ? .requested : .played, row.requested == true ? 3 : 1)
            let day = calendar.startOfDay(for: row.startedAt)
            if DJContext.currentTimeOfDayLabel(date: row.startedAt) == context.timeOfDayLabel {
                here[artist, default: []].insert(day)
            } else {
                elsewhere[artist, default: []].insert(day)
            }
        }
        for (artist, days) in here where days.count >= 4 && days.count >= 3 * (elsewhere[artist]?.count ?? 0) {
            regulars.insert(artist)
        }
        for summary in taste.recentlySkipped {
            let parts = summary.components(separatedBy: " — ")
            guard let name = parts.last, parts.count > 1 else { continue }
            let title = Self.title(parts.dropLast().joined(separator: " — "))
            excluded.insert(title)
            rejected.insert(title)
            if let artist = SongTitle.credits(name).first { skips[artist, default: []].insert(title) }
        }
        for (artist, titles) in skips where titles.count >= 2 { avoided.insert(Self.billing(artist)) }
        for summary in taste.recentlyLoved + taste.recentlyCompleted {
            let parts = summary.components(separatedBy: " — ")
            guard let name = parts.last, parts.count > 1 else { continue }
            let title = Self.title(parts.dropLast().joined(separator: " — "))
            if let artist = SongTitle.credits(name).first {
                known[title, default: []].insert(artist)
                names[artist] = name.components(separatedBy: ", ").first
            }
        }
        for t in taste.recentTracks.prefix(20) where !excluded.contains(Self.title(t.title)) {
            add(t, .played, 1)
        }
        // Nobody looks for more by a quartet that only plays jazz when there's to be no jazz.
        for artist in leftOut where strength[artist] == nil { names[artist] = nil }
        // Keep all title guards, including the ones for recordings we won't use as seeds.
        anchors = Array(anchors.filter { !avoided.contains(Self.billing($0.leadKey)) }.prefix(80))
    }

    func sources() -> [Source] {
        var requests = [Source]()
        var seeds = Set<String>()
        func radio(_ t: Track) {
            guard history.provider.allowsLearning, !avoided.contains(Self.billing(t.leadKey)),
                  !rejected.contains(Self.title(t.title)), !bans.matches(t), seeds.insert(t.id).inserted else { return }
            requests.append(.radio(t))
        }
        if let follows { radio(follows) }
        if !history.provider.service.hasPublicLists {
            // No playlist lookup here. Start with artists from a declared
            // style, or a public starter set. Never profile what teaches nothing.
            let label = styles.first(where: { StyleBook.style(named: $0) != nil }) ?? ["soul", "pop", "rock"][history.turn % 3]
            var queries = names.values.sorted().prefix(6).map(Source.artist)
            if let style = StyleBook.style(named: label), names.isEmpty || !styles.isEmpty {
                for name in StyleBook.artists(for: style) where !bans.matches(name) && queries.count < 6 {
                    queries.append(.standard(label, artist: name))
                }
            }
            return queries
        }
        let groups = Dictionary(grouping: anchors, by: \.leadKey)
        let keys = names.keys.sorted { a,b in
            if regulars.contains(a) != regulars.contains(b) { return regulars.contains(a) }
            let left = strength[a, default: 0], right = strength[b, default: 0]
            return left == right ? a < b : left > right
        }
        let top = keys.prefix(12)
        let rotation = history.turn % max(1, top.count)
        let order = Array(top.dropFirst(rotation) + top.prefix(rotation))
        for key in order.prefix(4) {
            if let group = groups[key] {
                let good = group.filter { proof[$0.id] == .heart || proof[$0.id] == .requested }
                let choices = good.isEmpty ? group : good
                radio(choices[history.turn % choices.count])
            }
        }
        for style in styles.prefix(2) where !bans.matches(style) { requests.append(.list(style)) }
        if let follows, names[follows.leadKey] != nil { requests.append(.artist(follows.leadArtist)) }
        for key in order where key != follows?.leadKey && requests.count < 6 {
            if let name = names[key] { requests.append(.artist(name)) }
        }
        if requests.isEmpty {
            let themes = ["feel good classics", "soul classics", "disco classics", "rock classics", "pop hits"]
            let index = history.turn % themes.count
            let lists = (history.danish ? ["danske hits"] : []) + [themes[index], themes[(index + 1) % themes.count]]
            requests = lists.map(Source.list)
        }
        return Array(requests.prefix(8))
    }
}
