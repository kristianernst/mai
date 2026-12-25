import Foundation

/// “🔥🎸”, “▶️”, “☔️☕️📖”: what someone sends instead of words, put into words.
enum Emoji {
    /// Nil when there are words as well, or nothing that means anything here.
    static func words(in utterance: String, isPlaying: Bool) -> String? {
        let signs = utterance.filter { !$0.isWhitespace && !$0.isPunctuation }
        // Stomp, stomp, clap. Also in “it goes 🥁🥁👏”.
        if signs.contains("🥁🥁👏") { return "play We Will Rock You by Queen" }
        guard !signs.isEmpty, !signs.contains(where: { $0.isLetter || $0.isNumber && $0.isASCII }) else { return nil }
        // Skin and gender make no difference to the music.
        let kinds = signs.map { String($0.unicodeScalars.filter { $0.value != 0xFE0F && !(0x1F3FB...0x1F3FF).contains($0.value) }.map(Character.init)).replacingOccurrences(of: "\u{200D}[♀♂]$", with: "", options: .regularExpression) }
        if Set(kinds).count == 1, let button = buttons[kinds[0]], isPlaying || !needsSong.contains(kinds[0]) { return button }

        var moods: [String] = [], styles: [String] = [], moments: [String] = []
        for kind in kinds {
            if let nation = nation(of: kind) { moods.append(nation); continue }
            guard let meaning = meanings[kind] else { continue }
            switch meaning {
            case .whole(let request): return request
            case .mood(let word) where !moods.contains(word): moods.append(word)
            case .style(let word) where !styles.contains(word): styles.append(word)
            case .moment(let word) where !moments.contains(word): moments.append(word)
            default: break
            }
        }
        guard !moods.isEmpty || !styles.isEmpty || !moments.isEmpty else { return nil }
        return "play " + (moods.prefix(2) + [styles.isEmpty ? "music" : styles.prefix(2).joined(separator: " and ")]).joined(separator: " ")
            + (moments.first.map { " for " + $0 } ?? "")
    }

    private enum Meaning { case mood(String), style(String), moment(String), whole(String) }

    private static let buttons: [String: String] = {
        var buttons: [String: String] = [:]
        for (signs, words) in [
            ("▶ ⏯", "resume"), ("⏸ ⏹ ✋ 🛑", "pause"), ("⏭ ⏩ 👎", "skip this"), ("⏮", "previous song"), ("⏪", "go back 15 seconds"), ("🔀", "shuffle the queue"),
            ("🔁 🔂", "repeat this"), ("🔊 📢", "louder"), ("🔉 🔈", "quieter"), ("🔇 🤫 🤐", "shh"), ("❤ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 🩷 🩵 👍 😍 🫶 💯", "i love this"), ("🔙", "previous song"), ("❓ ❔ 🤔", "what song is this")
        ] { for sign in signs.split(separator: " ") { buttons[String(sign)] = words } }
        return buttons
    }()
    /// With nothing on, a heart is a wish for love songs.
    private static let needsSong: Set<String> = ["❤", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "🤎", "🩷", "🩵", "👍", "😍", "🫶", "💯", "👎", "❓", "❔", "🤔"]

    private static let meanings: [String: Meaning] = {
        var meanings: [String: Meaning] = [:]
        func add(_ signs: String, _ meaning: Meaning) { for sign in signs.split(separator: " ") { meanings[String(sign)] = meaning } }
        add("🎸", .style("rock")); add("🤘", .style("metal")); add("🎷 🎺", .style("jazz")); add("🎹", .style("piano")); add("🎻", .style("classical")); add("🪩", .style("disco"))
        add("🤠 🐎", .style("country")); add("👽 🛸 🚀 🪐", .style("ambient")); add("🪕", .style("folk")); add("🪘", .style("afrobeats")); add("🎤", .style("hip hop")); add("🌿 🟢", .style("reggae"))
        add("🔥 ⚡ 💥 🤯 🥁", .mood("energetic")); add("😢 😭 🥲 💔 😞 😔", .mood("sad")); add("😊 😀 😃 😄 🙂 😁 🤩 ☀ 🌞 🌈 🥹", .mood("happy")); add("😡 🤬 😤", .mood("angry"))
        add("😌 🌙 🌃 🌌 🌜 ☔ 🌧 🌦 ⛈ ☁ 🐱 🐈", .mood("calm")); add("☕ 🫖 🧣 ❄ ☃ ⛄ 🧦", .mood("cozy")); add("😈 👿 🖤 👻 🎃 🦇", .mood("dark")); add("🎉 🥳 🍾 🥂 🍻 🎊", .mood("party"))
        add("🥰 ❤ 💘 💕 🌹 💋 😍 💞 💗", .moment("romance")); add("😴 🛌 💤 🛏", .moment("sleep")); add("📖 📚", .moment("reading")); add("🏃 👟", .moment("running")); add("🏋 💪", .moment("the gym"))
        add("🍝 🍽 🍷 🕯 🥘", .moment("dinner")); add("🍳 👨‍🍳 🧑‍🍳 👩‍🍳", .moment("cooking")); add("🧹 🧽 🧼 🫧", .moment("cleaning")); add("🚿 🛁", .moment("the shower"))
        add("🚗 🚙 🛣 🚘 🚐", .moment("driving")); add("💻 🧑‍💻 👩‍💻 👨‍💻 📝 🧠", .moment("focus")); add("🕺 💃 👯", .moment("dancing"))
        add("🎄 🎅 🤶 🧑‍🎄", .whole("play christmas songs")); add("🌊", .whole("play ocean sounds")); add("👶 🍼 🧸", .whole("play lullabies")); add("🏖 🌴 🏝 🍹", .whole("play summer hits")); add("🧘", .whole("play calm music for yoga"))
        add("🎧 🎵 🎶 🎼 📻", .whole("play my mix")); add("🎲 🎁", .whole("surprise me")); add("🍆 🍑", .whole("play slow jams"))
        return meanings
    }()

    /// “🇩🇰” is two letters in disguise.
    private static func nation(of flag: String) -> String? {
        let letters = flag.unicodeScalars.compactMap { (0x1F1E6...0x1F1FF).contains($0.value) ? Character(Unicode.Scalar(65 + $0.value - 0x1F1E6)!) : nil }
        guard letters.count == 2 else { return nil }
        return ["DK": "Danish", "SE": "Swedish", "NO": "Norwegian", "FI": "Finnish", "IS": "Icelandic", "DE": "German", "FR": "French", "IT": "Italian", "ES": "Spanish", "PT": "Portuguese", "BR": "Brazilian", "CU": "Cuban", "GB": "British",
                "IE": "Irish", "US": "American", "AU": "Australian", "JP": "Japanese", "KR": "Korean", "NG": "Nigerian", "JM": "Jamaican", "BE": "Belgian", "GR": "Greek", "TR": "Turkish", "NL": "Dutch"][String(letters)]
    }
}
