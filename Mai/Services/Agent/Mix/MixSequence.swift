import Foundation

extension MixTaste {
    private struct Sound {
        let styles: Set<Int>
        let energy: Double?
        let pace: Double?

        init(_ track: Track, _ facts: SongFacts?) {
            if track.provider.allowsLearning {
                var labels = Set((facts?.genres ?? []).compactMap { StyleBook.index($0.name) })
                if labels.isEmpty { labels = CatalogueEar.shared.styles(of: track.leadKey) }
                styles = labels.reduce(into: labels) { $0.formUnion(StyleBook.family($1)) }
            } else {
                styles = []
            }
            energy = facts?.energy?.value
            pace = facts?.pace?.value
        }

        func affinity(_ other: Sound) -> Double {
            var fit = 0.0
            if !styles.isEmpty, !other.styles.isEmpty { fit += styles.isDisjoint(with: other.styles) ? -1 : 1 }
            if let energy, let next = other.energy { fit += 0.35 - abs(energy - next) * 1.6 }
            if let pace, let next = other.pace { fit += 0.25 - abs(pace - next) }
            return fit
        }
    }

    private struct Choice {
        let pick: PersonalMix.Pick
        let artist: String
        let billing: String
        let title: String
        let family: String
        let sound: Sound
        let score: Double
        let continuation: Bool
    }

    private static let filler = try! NSRegularExpression(
        pattern: #"(?i)\b(?:workout|fitness|gym mix|treadmill|karaoke|sped[ -]?up|sleep (?:music|sounds?)|sleeping music|brown noise|white noise|rain sounds|deep sleep|lullabies|as made famous|originally performed|backing track|sound[ -]?alike|type beat)\b"#)

    private func choices(_ replies: [(Source, [Track])]) -> [Choice] {
        let knowledge = context.knowledge ?? RecordShop()
        let moment = TasteMoment(context.multimodal, timeOfDay: context.timeOfDayLabel)
        let like = context.taste.localModel
        let lastYear = Calendar.current.component(.year, from: now) - 1
        var options = [Choice]()
        var seen = Set<String>()
        let artists = Set(names.keys).union(replies.flatMap { $0.1.map(\.leadKey) })
        func admit(_ song: Track, from source: Source?, rank: Int) {
            guard song.provider == history.provider, !song.id.isEmpty, !seen.contains(song.id),
                  !song.artist.isEmpty, !bans.matches(song), (song.durationSeconds ?? 180) >= 70,
                  !LocalHeuristicAgent.isLongFormOrMixSpam(song), !LocalHeuristicAgent.isHardUnofficialVariant(song),
                  !song.isChristmas else { return }
            let label = [song.title, song.artist, song.album ?? ""].joined(separator: " ")
            guard Self.filler.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)) == nil else { return }
            let artist = song.leadKey, title = Self.title(song.title)
            guard !title.isEmpty, !artist.isEmpty, !artists.contains(title),
                  !excluded.contains(title), !avoided.contains(Self.billing(artist)),
                  known[title]?.contains(artist) != false else { return }
            let learns = history.provider.allowsLearning
            if learns {
                if let last = context.taste.lastPlayed(song), now.timeIntervalSince(last) < 36 * 3600 { return }
                if title != artist, CatalogueEar.shared.knows(artist: title) { return }
            }

            var family = artist
            let why: Reason
            let continuation: Bool
            switch source {
            case .radio(let seed):
                family = seed.leadKey
                continuation = seed.id == follows?.id
                why = continuation ? .follows(seed.leadArtist) : .related(seed.plainTitle)
            case .artist(let name):
                guard artist == SongTitle.fold(name) else { return }
                continuation = artist == follows?.leadKey
                why = continuation ? .follows(name) : .artist(song.leadArtist)
            case .standard(let style, let name):
                guard artist == SongTitle.fold(name) else { return }
                continuation = false
                why = styles.contains(style) ? .preference(style) : .first(style)
            case .list(let list):
                family = list
                continuation = false
                why = styles.contains(list) ? .preference(list) : .first(list)
            case nil:
                guard let reason = proof[song.id] else { return }
                continuation = artist == follows?.leadKey
                why = reason
            }
            let familiar = known[title]?.contains(artist) == true
            let facts = learns ? knowledge.facts(for: song) : nil
            let sound = Sound(song, facts)
            var score = 0.0
            if learns {
                let item = CandidateTrack(track: song, source: familiar ? .core : .discoveryBridge)
                score += like.adjustment(for: item, facts: facts, moment: moment)
                score += 5 * (feel?.bonus(for: facts) ?? 0)
                score -= min(1.5, context.taste.artistSkipPenalties[song.primaryArtistNormalized, default: 0])
                if styles.contains(where: { StyleBook.index($0).map(sound.styles.contains) == true }) { score += 1 }
                if regulars.contains(artist) { score += 0.7 }
                if !sound.styles.isEmpty { score += 0.18 }
            }
            if explore, !familiar, let year = song.releaseYear, year >= lastYear { score += 3 }
            if proof[song.id] == .heart { score += 0.48 }
            if names[artist] != nil { score += 0.25 }
            if !familiar, !names.keys.contains(artist), !SongTitle(song.title).performance.isEmpty { score -= 0.85 }
            if case .list(let name) = source, history.danish && name == "danske hits" { score += 0.35 }
            if case .radio = source, !familiar { score += 0.34 }
            score -= Double(rank) * 0.035
            let reason: Reason = regulars.contains(artist) && !continuation ? .time(context.timeOfDayLabel) : proof[song.id] ?? why
            let pick = PersonalMix.Pick(song: song, reason: reason, discovery: !familiar)
            options.append(Choice(pick: pick, artist: artist, billing: Self.billing(artist), title: title, family: family, sound: sound,
                                  score: score, continuation: continuation))
            seen.insert(song.id)
        }
        // Keep the relationship to the requested recording even when its
        // neighbours appear in several searches.
        for (request, songs) in replies {
            for (index, t) in songs.prefix(20).enumerated() { admit(t, from: request, rank: index) }
        }
        for t in anchors { admit(t, from: nil, rank: 0) }
        return options
    }

    func sequence(_ replies: [(Source, [Track])]) -> [PersonalMix.Pick] {
        let pool = choices(replies)
        var queue = [Choice]()
        var recent = previous
        var titles = Set<String>()
        let target = min(context.songCount, 30)
        let surprise = explore || skipped != nil
        let lastPlayed = refilling && history.provider.allowsLearning ? context.currentTrack.map {
            Sound($0, (context.knowledge ?? RecordShop()).facts(for: $0))
        } : nil
        let first = pool.filter { choice in
            if follows != nil { return choice.continuation }
            if surprise { return choice.pick.discovery }
            return !choice.pick.discovery && (regulars.isEmpty || regulars.contains(choice.artist))
        }.sorted {
            if surprise || follows != nil { return $0.score > $1.score }
            return $0.pick.song.id < $1.pick.song.id
        }
        let start = first.isEmpty ? nil : first[history.turn % min(first.count, 8)].pick.song.id
        while queue.count < target {
            let slot = queue.count
            let fresh = surprise ? slot % 5 != 3 : slot % 2 == 1
            var best = -Double.infinity, next: Choice?
            for (i, option) in pool.enumerated() {
                guard !titles.contains(option.title),
                      recent.prefix(9).filter({ $0 == option.billing }).count < 2 else { continue }
                var score = option.score
                if option.billing == recent.first { score -= 7 }
                else if recent.prefix(4).contains(option.billing) { score -= 1.15 }
                if option.pick.discovery == fresh { score += 1.65 }
                if slot == 0 {
                    if let lastPlayed, follows == nil {
                        score += 1.8 * lastPlayed.affinity(option.sound)
                    } else if option.pick.song.id == start { score += 4 }
                    if !surprise && names[option.artist] != nil { score += 1 }
                }
                if slot == 0, follows == nil, !surprise, !regulars.isEmpty, regulars.contains(option.artist) {
                    score += 2
                }
                if option.continuation { score += slot < 3 ? 6 : slot == 3 ? 0.5 : -1.5 }
                if let last = queue.last {
                    score += 1.35 * last.sound.affinity(option.sound)
                    if queue.count > 1 {
                        score += 0.65 * queue[slot - 2].sound.affinity(option.sound)
                    }
                    if last.family == option.family { score += 0.9 }
                    // When the listener keeps two sounds at different times,
                    // avoid hopping across that divide every other song.
                    if !regulars.isEmpty, !last.continuation, !option.continuation,
                       regulars.contains(last.family) != regulars.contains(option.family) {
                        score -= 2.5
                    }
                }
                // Rotate equally good cuts across starts. Keep this independent
                // of network ordering and don't persist a play until it happens.
                score += Double((i * 43 + history.turn * 29) % 97) / 97
                if score > best { best = score; next = option }
            }
            guard let next else { break }
            queue.append(next)
            recent.insert(next.billing, at: 0)
            titles.insert(next.title)
        }
        return queue.map(\.pick)
    }
}
