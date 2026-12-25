import Foundation

/// Turns a line meant for the screen into sentences meant for the ear.
enum SpokenText {
    static func prepare(_ text: String) -> [String] {
        var line = text
        for (written, spoken) in [
            ("[\u{2018}\u{2019}]", "'"), ("[\u{201C}\u{201D}\"]", ""),
            (#"\s*[\u2013\u2014]\s*"#, ", "), (#"\s*…\s*"#, ". "),
            (#"\s*&\s*"#, " and "), (#"(?i)\b(?:feat|ft)\.\s*"#, "featuring "), (#"(?i)\bvs\.\s*"#, "versus "),
            // A bracketed edition such as "(Remastered 2011)" isn't worth saying.
            (#"\s*[\(\[][^\)\]]*[\)\]]"#, "")
        ] {
            line = line.replacingOccurrences(of: written, with: spoken, options: .regularExpression)
        }
        line = spellNumbers(line).split(whereSeparator: \.isWhitespace).joined(separator: " ")

        var sentences: [String] = []
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { sentence, _, _, _ in
            guard let sentence else { return }
            var trimmed = sentence.trimmingCharacters(in: .whitespaces)
            guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { return }
            while let last = trimmed.last, ",;:-".contains(last) { trimmed.removeLast() }
            if let last = trimmed.last, !".!?".contains(last) { trimmed.append(".") }
            sentences.append(trimmed.prefix(1).uppercased() + trimmed.dropFirst())
        }
        return sentences
    }

    /// Say 1999 as a year, 80s as a decade and 9:30 as a time.
    static func spellNumbers(_ text: String) -> String {
        text.replacing(/\b(\d{1,2}):(\d{2})\b/) { match in
            guard let hour = Int(match.1), let minute = Int(match.2) else { return String(match.0) }
            return minute == 0 ? words(hour) + " o'clock" : words(hour) + (minute < 10 ? " oh " : " ") + words(minute)
        }
        .replacing(/['’]?(\d{2,4})s\b/) { match in
            guard let number = Int(match.1), number.isMultiple(of: 10) else { return String(match.0) }
            return plural(year(number))
        }
        .replacing(/\b(\d+)%/) { match in Int(match.1).map { words($0) + " percent" } ?? String(match.0) }
        .replacing(/\b(\d{1,3}(?:,\d{3})+|\d+)(st|nd|rd|th)?\b/) { match in
            guard let number = Int(match.1.replacing(",", with: "")) else { return String(match.0) }
            if match.2 != nil { return ordinal(number) }
            return match.1.contains(",") ? words(number) : year(number)
        }
    }

    private static func year(_ number: Int) -> String {
        guard (1100..<2100).contains(number), !(2000..<2010).contains(number), number != 1000 else { return words(number) }
        let (century, rest) = number.quotientAndRemainder(dividingBy: 100)
        if rest == 0 { return words(century) + " hundred" }
        return words(century) + (rest < 10 ? " oh " : " ") + words(rest)
    }

    private static func plural(_ word: String) -> String {
        word.hasSuffix("y") ? word.dropLast() + "ies" : word + "s"
    }

    private static func ordinal(_ number: Int) -> String {
        var parts = words(number).components(separatedBy: " ")
        let last = parts.removeLast()
        let irregular = ["one": "first", "two": "second", "three": "third", "five": "fifth",
                         "eight": "eighth", "nine": "ninth", "twelve": "twelfth"]
        parts.append(irregular[last] ?? (last.hasSuffix("y") ? last.dropLast() + "ieth" : last + "th"))
        return parts.joined(separator: " ")
    }

    private static func words(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .spellOut
        return (formatter.string(from: number as NSNumber) ?? String(number)).replacingOccurrences(of: "-", with: " ")
    }
}
