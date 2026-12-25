import Foundation

/// Shared with the offline packer. Keep unfamiliar text, including subtitles and part numbers.
struct SongTitle: Sendable {
    let base: String
    let editions: [String]
    let guests: [String]

    private static let locale = Locale(identifier: "en_US_POSIX")
    /// What the picture is like says nothing about the song: “Official HD Video - 1981”.
    private static let picture: Set<String> = ["official", "lyric", "lyrics", "audio", "video", "visualizer", "visualiser", "hd", "hq", "4k", "uhd"]
    private static func isNoise(_ value: String) -> Bool {
        let words = value.split(separator: " ").map(String.init)
        return !words.isEmpty && words.contains(where: picture.contains) && words.allSatisfy { picture.contains($0) || $0 == "music" || $0.count == 4 && Int($0) != nil }
    }
    private static let markers: Set<String> = [
        "live", "remix", "mix", "acoustic", "unplugged", "remaster", "sped", "nightcore",
        "slowed", "reverb", "edit", "clean", "explicit", "censored", "cover", "instrumental",
        "karaoke", "demo", "version", "session", "tribute", "mashup", "reprise", "bootleg",
        "rework", "extended", "mono", "stereo", "acapella", "stripped", "dub", "alternate", "anniversary"
    ]
    private static let bareSuffix = try! NSRegularExpression(pattern:
        #" (live(?: (?:at|from|in|on) .+)?|(?:club |dance |dub |extended |radio )?(?:remix|mix|edit)|(?:\d{4} )?remaster(?: \d{4})?|sped up|nightcore|slowed(?: (?:and )?reverb)?|acoustic|unplugged|instrumental|karaoke|cover|demo|clean|explicit|reprise)(?: version)?$"#)
    private static let segment = try! NSRegularExpression(pattern: #"\(([^()]*)\)|\[([^\[\]]*)\]|\s+[-–—]\s+"#)
    private static let featuring = try! NSRegularExpression(pattern: #"(?i)\s+(?:feat(?:uring)?|ft)\.?\s+"#)

    static func fold(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) {
            var bytes = [UInt8]()
            bytes.reserveCapacity(text.utf8.count)
            var space = false
            for b in text.utf8 {
                switch b {
                case 48...57, 65...90, 97...122:
                    if space && !bytes.isEmpty { bytes.append(32) }
                    bytes.append((65...90).contains(b) ? b + 32 : b)
                    space = false
                case 39: continue
                default: space = true
                }
            }
            return String(decoding: bytes, as: UTF8.self)
        }
        let lower = text.folding(options: [.caseInsensitive, .widthInsensitive], locale: locale)
        var result = ""
        var space = false
        for c in lower {
            if c.isLetter || c.isNumber {
                if space && !result.isEmpty { result.append(" ") }
                space = false
                // Removing every combining mark would also merge distinct Japanese and Indic words.
                if !c.isASCII, let first = c.unicodeScalars.first, first.value <= 0x024F || (0x1E00...0x1EFF).contains(first.value) {
                    result += String(c).folding(options: .diacriticInsensitive, locale: locale)
                } else {
                    result.append(c)
                }
            } else if c != "'" && c != "’" && c != "ʼ" {
                space = true
            }
        }
        return result
    }

    static func credits(_ artist: String) -> [String] {
        let raw = featuring.stringByReplacingMatches(in: artist, range: NSRange(artist.startIndex..., in: artist), withTemplate: ", ")
        var names = raw.components(separatedBy: ", ").map(fold).filter { !$0.isEmpty }
        if names.starts(with: ["tyler", "the creator"]) || names.starts(with: ["earth", "wind fire"]) {
            names.replaceSubrange(0...1, with: [names[0] + " " + names[1]])
        }
        return names
    }

    init(_ title: String) {
        // Most catalogue titles have no edition. Avoid regex work on the lookup path.
        if !title.contains(where: { "([–—-".contains($0) }) {
            let plain = Self.fold(title)
            if plain.split(separator: " ").allSatisfy({ !Self.markers.contains(String($0)) &&
                !["feat", "ft", "featuring", "remastered", "rmx", "speed"].contains($0) }) {
                base = plain
                editions = []
                guests = []
                return
            }
        }
        var words = ""
        var variants = [String]()
        var features = [String]()
        func append(_ raw: Substring, qualifier: Bool) {
            let text = String(raw)
            let feat = text.contains("f") || text.contains("F") ? Self.featuring.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) : nil
            var value = Self.fold(text)
            if let feat, let range = Range(feat.range, in: text) {
                features += Self.credits(String(text[range.upperBound...]))
                value = Self.fold(String(text[..<range.lowerBound]))
            }
            guard !value.isEmpty else { return }
            if qualifier, !words.isEmpty {
                if Self.isNoise(value) { return }
                if let lead = ["feat ", "ft ", "featuring "].first(where: value.hasPrefix) {
                    features.append(String(value.dropFirst(lead.count)))
                    return
                }
                let normalized = Self.normalize(value)
                if normalized.split(separator: " ").contains(where: { Self.markers.contains(String($0)) }) {
                    variants.append(normalized)
                    return
                }
            }
            if !words.isEmpty { words += " " }
            words += value
        }

        var start = title.startIndex
        var dash = false
        for match in Self.segment.matches(in: title, range: NSRange(title.startIndex..., in: title)) {
            guard let range = Range(match.range, in: title) else { continue }
            append(title[start..<range.lowerBound], qualifier: dash)
            dash = match.range(at: 1).location == NSNotFound && match.range(at: 2).location == NSNotFound
            if !dash { append(title[range], qualifier: true) }
            start = range.upperBound
        }
        append(title[start...], qualifier: dash)
        if variants.isEmpty, words.contains(" ") {
            let normal = Self.normalize(words)
            if let suffix = Self.bareSuffix.firstMatch(in: normal, range: NSRange(normal.startIndex..., in: normal)),
               let range = Range(suffix.range(at: 1), in: normal) {
                words = String(normal[..<range.lowerBound].dropLast())
                variants.append(Self.normalize(String(normal[range])))
            }
        }
        base = words
        editions = variants.sorted()
        guests = features.sorted()
    }

    private static func normalize(_ value: String) -> String {
        var tokens = value.split(separator: " ").map(String.init)
        for i in tokens.indices {
            switch tokens[i] {
            case "remastered": tokens[i] = "remaster"
            case "rmx": tokens[i] = "remix"
            case "speed" where i + 1 < tokens.count && tokens[i + 1] == "up": tokens[i] = "sped"
            default: break
            }
        }
        if tokens == ["slowed", "and", "reverb"] { tokens.remove(at: 1) }
        if tokens == ["digitally", "remaster"] || tokens == ["digital", "remaster"] { return "remaster" }
        if tokens.count == 2, tokens.first?.count == 4, tokens.last == "remaster", Int(tokens[0]) != nil {
            tokens.reverse()
        }
        if tokens.last == "version", let first = tokens.first, first != "version", markers.contains(first) {
            tokens.removeLast()
        }
        return tokens.joined(separator: " ")
    }

    /// Keep a fuzzy spelling comparison from turning part two into part one.
    private var parts: [String] {
        let words = base.split(separator: " ")
        return words.indices.compactMap { i in
            if words[i].allSatisfy(\.isNumber) { return String(words[i]) }
            if i > 0, words[i - 1] == "part" || words[i - 1] == "pt" { return String(words[i]) }
            return nil
        }
    }

    /// A generic live request can accept a named show. A named show cannot silently change.
    /// A remaster is still the song someone asked for, unless they named another one.
    func acceptsEdition(of candidate: SongTitle) -> Bool {
        let offered = editions == performance ? candidate.performance : candidate.editions
        guard parts == candidate.parts, editions.count == offered.count else { return false }
        return zip(editions, offered).allSatisfy { wanted, found in
            if wanted == found { return true }
            guard ["live", "remix", "remaster"].contains(wanted) else { return false }
            let tokens = found.split(separator: " ").map(String.init)
            return tokens.contains(wanted) && Self.markers.intersection(tokens) == [wanted]
        }
    }

    private static let studioCuts: Set<String> = [
        "single", "album", "original", "radio", "edit", "version", "mix", "extended", "mono", "stereo", "clean", "explicit", "remaster"
    ]

    /// “Mono” or “7" Version” is the same studio recording on another pressing.
    /// Fine when nobody asked for a particular one.
    func acceptsStudioCut(of candidate: SongTitle) -> Bool {
        editions.isEmpty && parts == candidate.parts && candidate.editions.allSatisfy {
            $0.split(separator: " ").allSatisfy { Self.studioCuts.contains(String($0)) || $0.allSatisfy(\.isNumber) }
        }
    }

    /// “Sweet Dreams” for “Sweet Dreams (Are Made of This) - 2005 Remaster”.
    static func shortName(of title: String) -> String? {
        let open = title.replacingOccurrences(of: #"\([^()]*\)|\[[^\[\]]*\]"#, with: " ", options: .regularExpression)
        let name = fold(open.replacingOccurrences(of: #"(?<=\S)\s+[-–—]\s.*$"#, with: "", options: .regularExpression))
        return isShort(name, for: fold(title)) ? name : nil
    }

    /// “Killing Me Softly” opens “Killing Me Softly With His Song”.
    func opens(_ title: SongTitle) -> Bool {
        base.contains(" ") && title.base.hasPrefix(base + " ") && Self.isShort(base, for: title.base)
    }

    /// False when the words left out make it another piece of music, as in “Halo (Interlude)”.
    private static func isShort(_ name: String, for title: String) -> Bool {
        let pieces: Set<Substring> = ["interlude", "intro", "outro", "skit", "commentary", "medley", "take", "part", "pt"]
        return !name.isEmpty && pieces.isDisjoint(with: Set(title.split(separator: " ")).subtracting(name.split(separator: " ")))
    }

    /// In December, every playlist and every artist's best known songs fill up with these.
    static func isChristmas(_ title: String) -> Bool {
        title.range(of: #"(?i)\b(?:christmas|x-?mas|santa|jingle|no[eë]l|sleigh|snowman|mistletoe|rudolf|rudolph|winter wonderland|let it snow|new year’?'?s eve|jul|jule(?!s\b)\p{L}*|nisse\p{L}*|sneen falder|silent night|holy night|stille nat|navidad|weihnacht\p{L}*|drummer boy|mary[’']?s boy child|deck the halls|joy to the world|frosty|carol of the bells|herald angels|merrily on high|fairytale of new york|højt fra træets|yule\p{L}*)\b"#, options: .regularExpression) != nil
    }

    /// Reissues share a temporary cooldown. Edits and mixes still get their own.
    var performance: [String] {
        editions.filter { !$0.hasPrefix("remaster") || !$0.dropFirst(8).allSatisfy { $0 == " " || $0.isNumber } }
    }
}

extension Track {
    /// By its title, its record, or what its service says about it. In December they're everywhere.
    var isChristmas: Bool { SongTitle.isChristmas(title) || SongTitle.isChristmas(album ?? "") || CatalogueEar.shared.isChristmas(id) }

    /// The first name on the label. “Earth, Wind & Fire” is one name.
    var leadArtist: String {
        let lower = artist.lowercased()
        if let whole = Self.namesWithCommas.first(where: { lower.hasPrefix($0) }) { return String(artist.prefix(whole.count)) }
        let names = artist.components(separatedBy: ", ")
        return names.count > 1 && names[1].hasPrefix("Jr") ? names[0] + ", " + names[1] : names[0]
    }

    /// For exposure and adjacency only. Keep the provider's spelling for display and taste.
    var leadKey: String {
        let lead = leadArtist
        let folded = lead.localizedCaseInsensitiveContains(" f") ? SongTitle.credits(lead).first ?? "" : SongTitle.fold(lead)
        return folded.isEmpty ? primaryArtistNormalized : folded
    }

    private static let namesWithCommas = ["earth, wind & fire", "tyler, the creator", "crosby, stills, nash & young", "crosby, stills & nash", "emerson, lake & palmer",
                                          "blood, sweat & tears", "peter, paul & mary", "peter, paul and mary", "dave dee, dozy, beaky, mick & tich"]
}
