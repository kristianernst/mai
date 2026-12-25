import Foundation
import NaturalLanguage
import Synchronization

/// A named style has an admission test. A playlist is a lead, a known artist
/// is stronger, and evidence about the recording can contradict both.
struct RequestedSet {
    private let direction: Direction
    private let styles: [MusicStyle]
    private let artists: [Set<String>]
    private let exclusions: [MusicStyle]
    private let excludedArtists: Set<String>
    private let playlistIDs: Set<String>
    private let seeds: Set<String>
    private let knowledge: (any SongKnowledge)?
    private let ear: (any SongEar)?
    private let languages: RecordingCheck.TitleLanguages?
    private let feel: DirectionFit?
    private let usualVoice: MusicStyle.Trait?

    init?(_ direction: Direction, knowledge: (any SongKnowledge)?, playlistIDs: Set<String>, seedArtists: [String],
          languages: RecordingCheck.TitleLanguages? = nil) {
        self.languages = languages
        let styles = direction.bookStyles
        // “No rap” and “without vocals” can stand alone. Apply the same
        // recording checks when there is no positive genre to prove.
        let performanceOnly = direction.style == nil && (!direction.exclusions.isEmpty || direction.voice == .instrumental)
        guard performanceOnly || (!styles.isEmpty && styles.count == direction.stylesRequested.count) else { return nil }
        self.direction = direction
        self.styles = styles
        self.knowledge = knowledge
        self.ear = knowledge as? any SongEar
        self.playlistIDs = playlistIDs
        seeds = Set(seedArtists.map(SongTitle.fold))
        artists = styles.map { Set(StyleBook.artists(for: $0).map(SongTitle.fold)) }
        exclusions = direction.exclusions.compactMap {
            guard case .style(let name) = $0 else { return nil }
            return StyleBook.style(named: name)
        }
        excludedArtists = Set(exclusions.flatMap { style in
            (StyleBook.artists(for: style) + (SongEarArtists.additional[style.name] ?? [])).map(SongTitle.fold)
        })
        usualVoice = styles.flatMap(\.traits).filter { $0.kind == .vocal || $0.kind == .instrumental }
            .max { $0.strength < $1.strength }
        var preferences = direction
        preferences.style = nil
        if preferences.qualities.isEmpty {
            switch direction.occasion {
            case "cooking", "romance": preferences.qualities = [.warm, .happy]
            case "sleep", "focus", "reading", "dinner": preferences.qualities = [.calm]
            case "running", "the gym", "dancing", "cleaning": preferences.qualities = [.lively]
            default: break
            }
        }
        feel = DirectionFit(preferences)
    }

    private func disallowed(_ facts: SongFacts?) -> Bool {
        for exclusion in direction.exclusions {
            switch exclusion {
            case .ballads where facts?.paceWord == "slow" || facts?.energyWord == "gentle": return true
            case .screaming where facts?.sounds.contains(where: { ["screaming", "growling", "harsh vocals"].contains($0.name) }) == true: return true
            default: break
            }
        }
        return false
    }

    private func evidence(_ candidate: CandidateTrack, title: SongTitle, facts: SongFacts?) -> Double? {
        let track = candidate.track
        let local = track.provider.allowsLearning ? ear : nil
        let onList = track.provider.allowsLearning && playlistIDs.contains(track.id)
        if styles.count == 1, styles[0].name == "solo piano" {
            let terms = Set(SongTitle.fold(track.title + " " + track.artist).split(separator: " "))
            if !terms.isDisjoint(with: ["concerto", "orchestra", "orchester", "symphony", "violin", "cello", "duet", "trio", "quartet"]) { return nil }
        }
        let artist = Crate.entry(for: track.leadArtist)
        let name = SongTitle.fold(track.leadArtist)
        let genres = facts?.genres ?? []
        // Classical recordings can put the performer before the composer.
        // Count a credited specialist at less than a primary artist's weight.
        let credited = styles.contains { $0.parents.contains("classical") } &&
            Crate.credits(SongTitle.credits(track.artist), include: seeds)
        if !exclusions.isEmpty {
            let credits = SongTitle.credits(track.artist) + title.guests
            if !excludedArtists.isDisjoint(with: credits) { return nil }
        }
        for style in exclusions {
            if let match = local?.fit(of: track, to: style), match.value >= 0.6, match.certainty >= 0.45 { return nil }
            if genres.contains(where: { $0.name == style.name && $0.weight >= 0.5 }) || artist?.plays(style.name) == true { return nil }
        }

        if direction.exclusions.contains(.christmas),
           track.isChristmas { return nil }
        var confidence = styles.isEmpty ? 0.5 : 0.0
        for (index, style) in styles.enumerated() {
            let proof = local?.styleEvidence(for: track, in: style) ?? .unknown
            if proof == .conflictingRecording { continue }
            let judgement = local?.fit(of: track, to: style)
            if let judgement, judgement.isRecording, judgement.certainty >= 0.6, judgement.value <= 0.3 { continue }
            let filed = artists[index].contains(name) || artist?.plays(style.name) == true
            let recording = genres.filter { $0.name.lowercased() == style.name.lowercased() && $0.source != .artist }
                .map(\.weight).max() ?? 0
            let match = judgement.map { $0.value >= 0.5 ? $0.value * $0.certainty : 0 } ?? 0
            // Distinguish a filing from a list vote already included in the estimate.
            let byArtist = filed ? 0.55 : seeds.contains(name) ? 0.48 : credited ? 0.4 : 0
            let supported = max(recording, match, byArtist)
            // Where a style has its own artists, an uncorroborated appearance
            // on a list is too little to displace their recordings.
            if onList, byArtist == 0, recording == 0, !seeds.isEmpty, !style.parents.isEmpty,
               proof == .unknown, judgement?.isRecording != true, direction.sound == nil,
               !direction.exclusions.contains(.screaming) { continue }
            var strength = max(supported, onList ? 0.34 : 0)
            if onList && supported > 0 { strength += 0.06 }
            // Keep the hierarchy even for a loved artist with mixed repertoire.
            // A parent genre alone contributes no recording evidence.
            if proof == .recording || recording >= 0.7 { strength += 0.75 }
            else if proof == .release { strength += 0.35 }
            else if proof == .conflictingRelease { strength = min(strength, 0.34) }
            else if artist?.styles.first == style.name { strength += 0.09 }
            confidence = max(confidence, strength)
        }
        guard confidence >= 0.3 else { return nil }

        let edition = title.editions.contains { $0.hasPrefix("instrumental") }
        let fallback = Self.voice(facts, artist: artist, instrumental: edition)
        var voice = local?.vocals(in: track)
        if let fallback, voice == nil || (voice?.isRecording == false && (fallback.isRecording || (voice?.certainty ?? 0) < 0.6)) {
            voice = fallback
        }
        if disallowed(facts) { return nil }
        guard let specificity = RecordingCheck.fit(track, title: title, facts: facts, voice: voice, direction: direction, listed: onList, cache: languages) else { return nil }
        // Each documented condition outweighs an artist or playlist prior.
        confidence += specificity * 4
        let wantsVoice = direction.isSung ? true : direction.voice.map { $0 == .vocal } ?? usualVoice.map { $0.kind == .vocal }
        if let wantsVoice {
            let required = direction.isSung || direction.voice != nil || usualVoice?.strength == 1
            let guest = !title.guests.isEmpty || SongTitle.credits(track.artist).count > 1
            if let voice, voice.certainty >= 0.4 {
                let fit = wantsVoice ? voice.value : 1 - voice.value
                // The estimate is a binary prediction. Typical traits order the
                // set, but only explicit requests and defining traits veto a song.
                if required && (fit < 0.5 || (!wantsVoice && guest && !voice.isRecording)) { return nil }
                confidence += (fit - 0.5) * voice.certainty * 0.4
            } else if required {
                // For an inherently instrumental or sung style a documented
                // artist is a prior. Never infer an explicit voice request from a list.
                let filed = artists.contains(where: { $0.contains(name) })
                // A targeted sung-language list plus a positive title-language
                // match can support an otherwise undocumented vocal. Known
                // instrumental performances have already been rejected above.
                let native = wantsVoice && direction.isSung && onList && facts?.language == nil
                guard native || (direction.voice == nil && ((filed && !guest) || (wantsVoice && onList))) else { return nil }
                confidence *= 0.85
            }
        }
        for quality in direction.qualities where quality == .female || quality == .male {
            guard artist?.has(quality) == true || (onList && artist == nil) else { return nil }
        }
        if let sound = direction.sound {
            let quartet = sound == "string quartet" && (title.base.contains("string quartet") ||
                Crate.stringQuartets.contains { SongTitle.fold($0) == name })
            if quartet || facts?.sounds.contains(where: { $0.name == sound }) == true { confidence += 0.2 }
            else if !onList { return nil }
        }
        if direction.exclusions.contains(.screaming), !onList { return nil }
        for trait in styles.flatMap(\.traits) {
            let fit: Double?
            switch trait.kind {
            case .intense: fit = facts?.energy?.value
            case .gentle: fit = facts?.energy.map { 1 - $0.value }
            case .fast: fit = facts?.pace?.value
            case .slow: fit = facts?.pace.map { 1 - $0.value }
            case .electronic, .acoustic: fit = facts?.sounds.first { $0.name == trait.kind.rawValue }?.weight
            case .instrumental, .vocal: continue
            }
            if let fit {
                if trait.strength >= 0.9 && fit < 0.25 { return nil }
                confidence += trait.strength * (fit - 0.5) * 0.3
            }
        }
        return confidence + (feel?.bonus(for: facts) ?? 0)
    }

    private static func voice(_ facts: SongFacts?, artist: Crate.Entry?, instrumental: Bool) -> Judgement? {
        if instrumental { return Judgement(value: 0, certainty: 0.9) }
        if let label = facts?.sounds.first(where: { ["vocals", "instrumental"].contains($0.name) }) {
            return Judgement(value: label.name == "vocals" ? 1 : 0, certainty: label.weight, isRecording: label.source != .artist)
        }
        if facts?.language != nil { return Judgement(value: 1, certainty: 0.85) }
        if artist?.has(.instrumental) == true { return Judgement(value: 0, certainty: 0.55, isRecording: false) }
        if artist?.has(.vocal) == true { return Judgement(value: 1, certainty: 0.55, isRecording: false) }
        return nil
    }

    func choose(_ candidates: [CandidateTrack], in scene: DJContext, afterSkip skipped: Track?, count: Int, exhausted: Bool = false) -> RankedSetResult {
        let taste = scene.taste
        let moment = TasteMoment(scene.multimodal, timeOfDay: scene.timeOfDayLabel)
        let rejected = direction.stylesRequested.reduce(into: Set<String>()) { $0.formUnion(direction.rejected[$1] ?? []) }
        let reference = direction.reference.map { TasteCues($0) }
        let recent = Set(scene.recentQueueHistory.map(\.normalizedDedupKey)).union(rejected)
        let recentTitles = Set((scene.recentQueueHistory + [scene.currentTrack, skipped].compactMap { $0 })
            .map { SongTitle($0.title).base })
        let choices = candidates.compactMap { candidate -> Choice? in
            let track = candidate.track
            guard !recent.contains(track.normalizedDedupKey) else { return nil }
            let name = SongTitle(track.title)
            guard !recentTitles.contains(name.base) else { return nil }
            let facts = track.provider.allowsLearning ? knowledge?.facts(for: track) : nil
            guard !name.base.isEmpty, let confidence = evidence(candidate, title: name, facts: facts) else { return nil }
            let artist = track.primaryArtistNormalized
            let love = taste.artistLoveAffinities[artist] ?? 0
            let skips = taste.artistSkipPenalties[artist] ?? 0
            let learned = track.provider.allowsLearning ? taste.localModel.adjustment(for: candidate, facts: facts, moment: moment) : 0
            let similarity = reference?.match(TasteCues(facts), contrast: false) ?? 0
            let preference = min(1.5, love) - min(1.5, skips) + learned + candidate.tasteProximity + similarity
            return Choice(candidate: candidate, title: name.base, artist: track.leadKey, evidence: confidence,
                          taste: preference, familiar: love > 0 || taste.recentPlayedArtistCounts[artist] != nil,
                          pace: facts?.pace?.value, energy: facts?.energy?.value)
        }
        let unique = direction.limits.rules.contains(.distinctArtists)
        let history = scene.recentQueueHistory.prefix(30)
        let movements = direction.sound == "string quartet" || styles.contains { style in
            style.name == "classical" || style.parents.contains("classical")
        }
        let songs = Self.sequence(choices, count: count, previous: scene.currentTrack?.leadKey,
                                  skipped: skipped?.leadKey, history: Array(history),
                                  unique: unique, exhausted: exhausted, movements: movements)
        return RankedSetResult(tracks: songs.map { $0.candidate.track },
                               discoveryTrackIDs: Set(songs.filter { $0.candidate.source.isDiscovery }.map { $0.candidate.track.id }))
    }

    struct Choice {
        let candidate: CandidateTrack
        let title, artist: String
        let evidence, taste: Double
        let familiar: Bool
        let pace, energy: Double?

        func distance(to other: Self) -> Double {
            func change(_ a: Double?, _ b: Double?) -> Double {
                guard let a, let b else { return 0.25 }
                return abs(a - b)
            }
            return change(pace, other.pace) + change(energy, other.energy) + (familiar == other.familiar ? 0.15 : 0)
        }
    }

    /// One block per recording, or per work when the title has a movement number.
    private struct Block {
        let songs: [Choice]
        var first: Choice { songs[0] }
        var artist: String { first.artist }
    }

    private static func movement(_ track: Track) -> (work: String, number: Int)? {
        guard let match = track.title.firstMatch(of: /(?i)^(.+?)\s*[:–—-]\s*(?:mvt\.?\s*)?(VIII|VII|VI|IV|IX|III|II|X|V|I|[1-9][0-9]?)[.:)]\s*.+/) else { return nil }
        let numerals = ["I","II","III","IV","V","VI","VII","VIII","IX","X"]
        let number = Int(match.2) ?? (numerals.firstIndex(of: match.2.uppercased()) ?? -1) + 1
        return (track.primaryArtistNormalized + "|" + SongTitle.fold(String(match.1)), number)
    }

    private static func blocks(_ choices: [Choice], history: [Track], movements: Bool) -> [Block] {
        guard movements else { return choices.map { Block(songs: [$0]) } }
        let heard = Set(history.compactMap { movement($0)?.work })
        var groups = [String: [Int: Choice]](), order = [String]()
        for choice in choices {
            let item = movement(choice.candidate.track)
            let key = item?.work ?? "song|" + choice.candidate.track.id
            if heard.contains(key) { continue }
            if groups[key] == nil { order.append(key) }
            let index = item?.number ?? 0
            if groups[key]?[index] == nil { groups[key, default: [:]][index] = choice }
        }
        return order.compactMap { key in
            guard let group = groups[key] else { return nil }
            return Block(songs: group.keys.sorted().compactMap { group[$0] })
        }
    }

    /// Keep variety across the last 30 plays. The queue history is newest first.
    /// Search more artists before spending extra slots on a small catalogue.
    static func sequence(_ choices: [Choice], count: Int, previous: String?, skipped: String?,
                         history: [Track] = [], unique: Bool = false, exhausted: Bool = false,
                         movements: Bool = false) -> [Choice] {
        let prior = history.map(\.leadKey)
        let exposure = Dictionary(grouping: prior, by: { $0 }).mapValues(\.count)
        let prefix = Array(prior.prefix(7).reversed())
        func crowded(_ recent: [String], next: String) -> Bool {
            recent.suffix(7).count(where: { $0 == next }) >= 3
        }
        func alternating(_ recent: [String], next: String) -> Bool {
            let n = recent.count
            return n >= 5 && recent[n-2] == next && recent[n-4] == next &&
                recent[n-1] == recent[n-3] && recent[n-3] == recent[n-5]
        }
        func valid(_ set: [Choice]) -> Bool {
            var tail = prefix
            for pick in set {
                if alternating(tail, next: pick.artist) || crowded(tail, next: pick.artist) { return false }
                tail.append(pick.artist)
            }
            return true
        }
        var pool = blocks(choices, history: history, movements: movements && !unique)
        var result: [Choice] = [], tail = prefix
        var used: [String: Int] = [:]
        while !pool.isEmpty, result.count < count {
            let last = result.last?.artist ?? previous
            var eligible = pool.indices.filter {
                let item = pool[$0], artist = item.artist
                let here = used[artist, default: 0]
                let total = exposure[artist, default: 0] + here
                guard artist != last, !alternating(tail, next: artist), item.songs.count <= count - result.count else { return false }
                if unique { return total == 0 }
                if item.songs.count > 1 { return total + item.songs.count <= 7 && here == 0 }
                if crowded(tail, next: artist) { return false }
                return here < (exhausted ? 3 : 2) && total < (exhausted ? 7 : 4)
            }
            // Spend the first few slots on different leads where possible.
            // If all remaining artists have appeared, range is exhausted.
            if used.count < min(5, count) {
                let best = eligible.map { pool[$0].first.evidence }.max() ?? 0
                let fresh = eligible.filter { used[pool[$0].artist] == nil && best - pool[$0].first.evidence <= 0.30 }
                if !fresh.isEmpty { eligible = fresh }
                if movements {
                    // If several complete works fit, reserve room for the
                    // remaining performers without cutting a work in half.
                    let room = count - result.count - (min(5, count) - used.count - 1)
                    let fitting = eligible.filter { pool[$0].songs.count <= room }
                    if !fitting.isEmpty { eligible = fitting }
                }
            }
            if result.isEmpty, let skipped, eligible.contains(where: { pool[$0].artist != skipped }) {
                eligible.removeAll { pool[$0].artist == skipped }
            }
            guard !eligible.isEmpty else { break }
            let first = result.isEmpty
            let strongest = eligible.map { pool[$0].first.evidence }.max() ?? 0
            var best = -Double.infinity, next = eligible[0]
            for index in eligible {
                let song = pool[index].first
                // A favourite can win within a comparable evidence band. It
                // cannot displace a substantially better supported opening.
                let difference = strongest - song.evidence
                if difference > (first ? 0.12 : 0.30) { continue }
                let move = result.last.map { song.distance(to: $0) } ?? 0
                let repeats = Double(used[song.artist, default: 0])
                let earlier = Double(exposure[song.artist, default: 0])
                let preference = song.taste * (first ? 1.65 : 1)
                let score = preference + song.evidence * 3 - repeats * 2.4 - earlier * 0.85 - move - (song.artist == skipped ? 1 : 0)
                if score > best { best = score; next = index }
            }
            let pick = pool.remove(at: next)
            used[pick.artist, default: 0] += pick.songs.count
            let titles = Set(pick.songs.map(\.title))
            pool.removeAll { other in other.songs.contains { titles.contains($0.title) } }
            result += pick.songs
            tail += pick.songs.map(\.artist)
        }
        // Rescue a stranded pair without moving the opener or splitting a work.
        guard !movements else { return result }
        if result.count >= 2, result.count < count, let last = result.last, !unique,
           used[last.artist, default: 0] < (exhausted ? 3 : 2),
           used[last.artist, default: 0] + exposure[last.artist, default: 0] < (exhausted ? 7 : 4),
           let spare = pool.first(where: { $0.artist == last.artist }) {
            for gap in result.indices.dropFirst() where result[gap-1].artist != last.artist && result[gap].artist != last.artist {
                var repaired = result
                repaired.insert(spare.first, at: gap)
                if valid(repaired) { result = repaired; break }
            }
        }
        var smoother = result
        smooth(&smoother)
        return valid(smoother) ? smoother : result
    }

    /// A 2-opt pass reconnects whole stretches of the set. Keep the opener
    /// fixed and never cross a change in evidence band.
    static func smooth(_ songs: inout [Choice]) {
        guard songs.count >= 4 else { return }
        let lift = songs.indices.map { sin(Double($0) * .pi / Double(songs.count - 1)) * 0.2 }
        func cost(_ queue: [Choice]) -> Double {
            var cost = 0.0
            for i in 1..<queue.count {
                let left = queue[i - 1], right = queue[i]
                if left.artist == right.artist { return .infinity }
                cost += left.distance(to: right)
                // A modest lift in the middle, relative to this set's own music.
                cost -= lift[i] * (right.energy ?? 0.5)
            }
            return cost
        }
        var best = cost(songs)
        for i in 1..<(songs.count - 1) {
            for j in (i + 1)..<songs.count {
                guard floor(songs[i].evidence * 4) == floor(songs[j].evidence * 4) else { break }
                songs[i...j].reverse()
                let trial = cost(songs)
                if trial < best { best = trial } else { songs[i...j].reverse() }
            }
        }
    }
}

/// A style match cannot buy its way past a condition on the performance.
/// When only the title supports a language, a documented recording goes first.
enum RecordingCheck {
    static let languages = ["Danish":"da", "French":"fr", "Swedish":"sv", "Spanish":"es",
                            "Italian":"it", "German":"de", "Norwegian":"no", "English":"en",
                            "Finnish":"fi", "Icelandic":"is", "Portuguese":"pt", "Irish":"ga",
                            "Japanese":"ja", "Korean":"ko", "Greek":"el", "Turkish":"tr", "Dutch":"nl"]

    static func fit(_ track: Track, title: SongTitle, facts: SongFacts?, voice: Judgement?, direction: Direction,
                    listed: Bool = false, cache: TitleLanguages? = nil) -> Double? {
        var bonus = 0.0
        if let origin = direction.origin {
            if !direction.isSung && home(of: track.leadArtist, includes: origin) {
                bonus += 0.45
            } else if let language = languages[origin] {
                // Even a title in the right language can be an instrumental.
                guard !title.editions.contains(where: { $0.hasPrefix("instrumental") }),
                      facts?.sounds.contains(where: { $0.name == "instrumental" && $0.source != .artist }) != true,
                      voice?.isRecording != true || (voice?.value ?? 0) >= 0.5 else { return nil }
                if let known = facts?.language {
                    guard known == language else { return nil }
                    bonus += 0.45
                } else {
                    guard plausible(track, language: language, cache: cache) else { return nil }
                }
            } else if !["Nordic", "Scandinavian", "Latin", "African"].contains(origin) {
                // For nationalities such as Belgian there is no single
                // language to substitute for evidence of the artist's home.
                return nil
            }
        }
        if let era = direction.era, era.hasSuffix("s"), let start = Int(era.dropLast()) {
            let first = start < 100 ? 1900 + start : start
            if let original = facts?.year {
                guard (first..<first+10).contains(original) else { return nil }
                bonus += 0.32
            } else if let year = track.releaseYear {
                guard (first..<first+10).contains(year), !title.editions.contains(where: { $0.contains("remaster") }) else { return nil }
                bonus += 0.12
            } else {
                // Incomplete catalogue entries need corroborating era evidence.
                let eras = Crate.entry(for: track.leadArtist)?.eras ?? []
                let regionalList = listed && direction.origin.map { home(of: track.leadArtist, includes: $0) } == true
                guard eras.contains(era) || (eras.isEmpty && regionalList) else { return nil }
            }
        }
        if direction.exclusions.contains(.live) {
            let album = " " + SongTitle.fold(track.album ?? "") + " "
            let song = " " + SongTitle.fold(track.title) + " "
            if title.editions.contains(where: { $0.split(separator: " ").contains("live") })
                || [" live at ", " live in ", " live from ", " in concert ", " live on ", " en vivo ", " live version "]
                    .contains(where: { song.contains($0) || album.contains($0) })
                || album.hasSuffix(" live ") || album.hasPrefix(" live ") || song.hasSuffix(" live ") { return nil }
        }
        let silent = direction.voice == .instrumental
        let noRap = direction.exclusions.contains(.rapping)
        guard silent || noRap else { return bonus }
        let edits = Set(title.editions.flatMap { $0.split(separator: " ") })
        let labels = Set((facts?.sounds ?? []).filter { $0.source != .artist }.map(\.name))
        let guest = !title.guests.isEmpty || SongTitle.credits(track.artist).count > 1
        let words = Set(SongTitle.fold(track.title).split(separator: " "))
        let rap = !words.isDisjoint(with: ["rap", "freestyle", "cypher"]) || !labels.isDisjoint(with: ["rapping", "rap"])
        let vocal = !words.isDisjoint(with: ["vocals", "vocal", "acapella", "spoken", "speech", "skit", "dialogue", "sampled", "sample", "samples", "voice", "voices"])
            || !labels.isDisjoint(with: ["vocals", "speech", "spoken word", "vocal sample", "choir"])
        let instrumental = edits.contains("instrumental") || labels.contains("instrumental")
        let documented = voice.map { $0.isRecording && $0.value < 0.25 && $0.certainty >= 0.8 } ?? false
        if rap || track.isExplicit == true || edits.contains("explicit") { return nil }
        if silent {
            guard !vocal, facts?.language == nil, voice?.isRecording != true || (voice?.value ?? 1) < 0.5,
                  instrumental || voice.map({ $0.value < 0.5 && $0.certainty >= 0.4 }) == true else { return nil }
        }
        if !instrumental && !documented {
            if guest { return nil }
            if noRap {
                let styles = (facts?.genres.map(\.name) ?? []) + direction.stylesRequested
                let risky = styles.contains {
                    $0.contains("hip hop") || $0.contains("rap") || $0 == "lo-fi" || $0 == "trap" || $0 == "drill"
                }
                if risky && (voice?.value ?? 1) >= 0.5 { return nil }
            }
        }
        if instrumental || documented { bonus += 0.4 }
        return bonus
    }

    static func home(of artist: String, includes origin: String) -> Bool {
        let known = ArtistHomes.origins(of: artist)
        if !known.isEmpty { return known.contains(origin) }
        return Crate.entry(for: artist)?.origins.contains(origin) == true
    }

    /// Re-ranking a growing pool should identify each title only once.
    /// The cache belongs to one plan and never sees titles that teach nothing.
    final class TitleLanguages: Sendable {
        private let codes = Mutex([String: String]())
        func code(for title: String) -> String {
            codes.withLock { values in
                if let code = values[title] { return code }
                let recognizer = NLLanguageRecognizer()
                recognizer.processString(title)
                let best = recognizer.dominantLanguage
                let strength = best.flatMap { recognizer.languageHypotheses(withMaximum: 1)[$0] } ?? 0
                let code = strength >= 0.55 ? best?.rawValue ?? "" : ""
                values[title] = code
                return code
            }
        }
    }

    /// A title in the requested language can corroborate an otherwise
    /// eligible artist or list. It never overturns a known lyric language.
    /// Recognition is local and is unavailable for what teaches nothing.
    static func plausible(_ track: Track, language: String, cache: TitleLanguages? = nil) -> Bool {
        guard track.provider.allowsLearning else { return false }
        let parsed = SongTitle(track.title)
        let title = parsed.editions.isEmpty && parsed.guests.isEmpty ? track.title : parsed.base
        guard title.count >= 4 else { return false }
        let code = (cache ?? TitleLanguages()).code(for: title)
        return (code == "nb" || code == "nn" ? "no" : code) == language
    }
}
