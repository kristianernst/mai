import Foundation

struct SpeechGuess: Sendable {
    let text: String
    var alternatives: [String] = []
    var confidence: Double?
}

struct SpokenRequest: Sendable {
    let text: String
    var correction: Correction?

    struct Correction: Sendable {
        let heard: String
        let shown: String
    }
}

/// Only reconsider a complete name in a request. Never scan ordinary speech for artists.
struct SpokenName: Sendable {
    private let near: [Name]

    static func prepare() { _ = artists }

    init(hints: [String]) {
        near = hints.prefix(100).filter { $0 != "Juju" }.map(Name.init)
    }

    func resolve(_ guess: SpeechGuess, danish: SpeechGuess? = nil,
                 previous: SpokenRequest.Correction? = nil) -> SpokenRequest {
        let chosen = Self.preferDanish(guess, danish) ? danish ?? guess : guess
        let text = chosen.text
        let unchanged = SpokenRequest(text: text)
        guard let slot = Slot(text) else { return unchanged }
        let key = slot.key
        let retry = slot.isRetry ? previous : nil
        if let retry, key == Self.key(retry.heard) { return unchanged }

        func replace(_ name: String) -> SpokenRequest {
            guard name != slot.heard, name != retry?.shown else { return unchanged }
            let result = text.replacingCharacters(in: slot.range, with: name)
            return SpokenRequest(text: result, correction: .init(heard: slot.heard, shown: name))
        }

        // Preserve exact names, even if a more familiar one sounds similar.
        if let exact = match(key) {
            guard exact.lowercased() != slot.heard.lowercased() else { return unchanged }
            return replace(exact)
        }
        if let alias = Self.readings[key], !slot.isTitle,
           slot.isArtist || near.contains(where: { $0.display == alias }) {
            return replace(alias)
        }
        guard !slot.isOrdinary, let confidence = chosen.confidence, confidence < 0.72 else { return unchanged }

        // Another spelling actually heard by the recognizer beats a phonetic guess.
        let otherNames = Set(chosen.alternatives.prefix(5).compactMap { words -> String? in
            guard let other = Slot(words), slot.prefix == other.prefix,
                  other.key.count >= 5, !other.isOrdinary,
                  let name = match(other.key), name != retry?.shown else { return nil }
            if near.contains(where: { $0.display == name }), SongRequest.likeness(key, other.key) >= 0.4 { return name }
            return !slot.isTitle && Self.soundsAlike(key, other.key) ? name : nil
        })
        if otherNames.count == 1, let name = otherNames.first { return replace(name) }
        guard otherNames.isEmpty, key.count >= 6, confidence < 0.58 else { return unchanged }

        let sound = Self.sound(key)
        let close = near.filter { $0.sound == sound && SongRequest.likeness(key, $0.key) >= 0.72 }
        if close.count == 1, let name = close.first { return replace(name.display) }
        guard close.isEmpty, slot.isArtist, key.count >= 8 else { return unchanged }
        let matches = Self.artists.bySound[sound] ?? []
        guard matches.count == 1, let name = matches.first, Self.soundsAlike(key, name.key) else { return unchanged }
        return replace(name.display)
    }

    private func match(_ key: String) -> String? {
        near.first { $0.key == key }?.display ?? Self.artists.byKey[key]
    }

    private static func preferDanish(_ english: SpeechGuess, _ danish: SpeechGuess?) -> Bool {
        guard let danish, !danish.text.isEmpty else { return false }
        let da = SongTitle.fold(danish.text) + " "
        let en = SongTitle.fold(english.text) + " "
        guard danishStarts.contains(where: da.hasPrefix), da.split(separator: " ").count > 1 else { return false }
        if englishStarts.contains(where: en.hasPrefix) {
            return (danish.confidence ?? 0) > (english.confidence ?? 1) + 0.20
        }
        return true
    }

    private static let danishStarts = [
        "spil ", "afspil ", "noget ", "lidt ", "sæt ", "nej jeg ", "kan du ", "kan vi ", "hvad ",
        "hvem ", "skru ", "næste ", "jeg ", "mere af ", "giv mig ", "skift sang "
    ]
    private static let englishStarts = [
        "play ", "please ", "who ", "put on ", "something ", "more ", "no ", "what ", "i ",
        "queue ", "skip ", "make ", "turn ", "give ", "can ", "a ", "stop ", "tell "
    ]

    private struct Slot {
        let prefix: String
        let range: Range<String.Index>
        let heard: String
        let key: String
        var isRetry: Bool { prefix.hasSuffix("i said") || prefix.hasSuffix("jeg sagde") }
        var isArtist: Bool { prefix.hasSuffix(" by") || prefix.hasSuffix(" med") || prefix.hasSuffix(" like") }
        var isTitle: Bool { prefix.hasSuffix("song") || prefix.hasSuffix("sangen") || prefix.hasSuffix("sings") || prefix.hasSuffix("synger") }
        var isOrdinary: Bool {
            !Set(SongTitle.fold(heard).split(separator: " ")).isDisjoint(with: SpokenName.ordinary)
        }

        init?(_ text: String) {
            guard text.utf8.count <= 256, let match = SpokenName.frame.firstMatch(
                in: text, range: NSRange(text.startIndex..., in: text)
            ), let range = Range(match.range(at: 1), in: text) else { return nil }
            prefix = SongTitle.fold(String(text[..<range.lowerBound]))
            self.range = range
            heard = String(text[range])
            let folded = SpokenName.key(heard)
            guard (3...48).contains(folded.count), heard.split(separator: " ").count <= 5 else { return nil }
            key = folded
        }
    }

    private static let frame = try! NSRegularExpression(pattern:
        #"(?i)^(?:(?:hey |hej )?(?:juju|mai)[, ]+)?(?:please )?(?:play (?:something |a song |.+? )by|(?:play )?something like|more by|play the song|who sings|put on|queue|play|no,? i said|(?:spil )?noget med|mere med|spil sangen|hvem synger|spil|nej,? jeg sagde) +([^!?.,]+?)[.!?]*$"#)
    private static let ordinary: Set<Substring> = [
        "it", "that", "this", "something", "anything", "my", "me", "more", "less", "like", "next", "again",
        "the", "a", "some", "for", "to", "please", "in", "on", "and", "then", "but", "slower", "faster",
        "down", "up", "music", "mix", "song", "songs", "jazz", "pop", "rock", "house", "dance", "live",
        "noget", "den", "det", "mere", "igen", "næste", "min", "lidt", "musik", "med", "til", "og", "men"
    ]

    private struct Name: Sendable {
        let display: String
        let key: String
        let sound: String
        init(_ text: String) {
            display = text
            key = SpokenName.key(text)
            sound = SpokenName.sound(key)
        }
    }

    private static let artists: (byKey: [String: String], bySound: [String: [Name]]) = {
        var names = Set(SongEarArtists.additional.values.joined())
        for row in StyleData.rows.split(separator: "\n") {
            guard let field = row.split(separator: "|", omittingEmptySubsequences: false).last else { continue }
            names.formUnion(field.split(separator: "\t").map(String.init))
        }
        var byKey = [String: String](), bySound = [String: [Name]]()
        for value in names.sorted() {
            let name = Name(value)
            guard name.key.count >= 5, byKey[name.key] == nil else { continue }
            byKey[name.key] = value
            if name.key.count >= 8 { bySound[name.sound, default: []].append(name) }
        }
        return (byKey, bySound)
    }()

    // Stylized spellings whose spoken form can't be inferred from the letters.
    private static let readings = [
        "churches": "CHVRCHES", "deadmouse": "deadmau5", "inexcess": "INXS",
        "theweekend": "The Weeknd", "shahday": "Sade", "sizza": "SZA"
    ]

    private static func key(_ text: String) -> String {
        SongTitle.fold(text.replacingOccurrences(of: "&", with: " and ")).filter { !$0.isWhitespace }
    }

    private static func sound(_ key: String) -> String {
        var word = key
        for (a, b) in [("ph", "f"), ("ck", "k"), ("sch", "s"), ("sh", "s"), ("ch", "s"),
                       ("c", "k"), ("z", "s"), ("v", "f"), ("y", "i")] {
            word = word.replacingOccurrences(of: a, with: b)
        }
        var result = ""
        for letter in word {
            let next: Character = "aeiouøæå".contains(letter) ? "a" : letter
            if result.last != next { result.append(next) }
        }
        return result
    }

    private static func soundsAlike(_ a: String, _ b: String) -> Bool {
        guard abs(a.count - b.count) <= 2, min(a.count, b.count) >= 5,
              sound(a) == sound(b) else { return false }
        return SongRequest.likeness(a, b) >= 0.72
    }
}
