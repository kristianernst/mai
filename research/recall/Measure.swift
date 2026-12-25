import Foundation

private struct Library: SongKnowledge {
    var songs: [Track] = []
    var labels: [String:SongFacts] = [:]
    func facts(for track: Track) -> SongFacts? { labels[track.id] }

    init(_ records: [[Any]]) {
        for (i, row) in records.enumerated() {
            let id = String(i)
            songs.append(Track(id: id, uri: "ytm:track:" + id, title: row[0] as! String, artist: row[1] as! String,
                               album: nil, durationSeconds: 220, provider: .youtubeMusic))
            func tags(_ index: Int) -> [SongFacts.Label] {
                (row[index] as! String).split(separator: "|").map { .init(name: String($0), weight: 0.9, source: .catalogue) }
            }
            func level(_ index: Int) -> SongFacts.Level? {
                (row[index] as? Double).map { .init(value: $0, source: .measured) }
            }
            labels[id] = SongFacts(genres: tags(2), feels: tags(3), sounds: tags(4), pace: level(5), energy: level(6))
        }
    }
}

private struct Scores {
    var one = 0, three = 0, rr = 0.0, count = 0
    mutating func add(_ id: String, _ guesses: [String]) {
        count += 1
        if let index = guesses.prefix(3).firstIndex(of: id) {
            if index == 0 { one += 1 }
            three += 1
            rr += 1 / Double(index + 1)
        }
    }
    func report(_ label: String) {
        print(label, "top1",one,"top3",three,"of",count,"MRR@3",String(format:"%.3f",rr / Double(count)))
    }
}

private func baseline(_ intent: RecallIntent?, _ plays: [RecallPlay], _ library: Library, _ calendar: Calendar) -> ([String],[String]) {
    guard case .find(let query) = intent else { return ([],[]) }
    var seen = Set<String>()
    let pool = plays.filter {
        (query.range?.contains($0.startedAt) ?? true) &&
        (query.hours?.contains(calendar.component(.hour, from:$0.startedAt)) ?? true) &&
        seen.insert($0.track.id).inserted
    }
    let labels = pool.map { ($0,query.affinity($0.track, facts:library.facts(for:$0.track))) }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.startedAt > $1.0.startedAt }
    return (pool.map { $0.track.id }, labels.map { $0.0.track.id })
}

private func report(_ label: String, _ samples: [Double]) {
    let sorted = samples.sorted()
    func percentile(_ p: Double) -> Double { sorted[Int(ceil(p * Double(samples.count))) - 1] }
    print(label, samples.count, String(format:"p50 %.4f p95 %.4f max %.4f ms",percentile(0.5),percentile(0.95),sorted.last!))
}

private func ms(_ start: ContinuousClock.Instant) -> Double {
    let t = (ContinuousClock.now - start).components
    return Double(t.seconds)*1e3 + Double(t.attoseconds)*1e-15
}

// Check screen evidence against the saved rows, independently of the ranker.
private func supported(_ match: RecallMatch, intent: RecallIntent, plays: [RecallPlay],
                       hearts: [RecallHeart], calendar: Calendar) -> Bool {
    guard case .find(let query) = intent, let row = plays.first(where: { $0.id == match.id }),
          row.track == match.track, row.startedAt == match.startedAt else { return false }
    let parts = match.reason.components(separatedBy: " · ")
    guard (2...3).contains(parts.count) else { return false }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: query.danish ? "da_DK" : "en_GB")
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
    guard parts[0] == formatter.string(from: row.startedAt) else { return false }
    let hours = ["morning":5..<12,"morgen":5..<12,"afternoon":12..<18,"eftermiddag":12..<18,
                 "evening":18..<23,"aften":18..<23]
    let hour = calendar.component(.hour, from:row.startedAt)
    if let range = hours[parts[1]] {
        if !range.contains(hour) { return false }
    } else if !["night","nat"].contains(parts[1]) || (5..<23).contains(hour) { return false }
    if parts.count == 2 { return true }
    func inScope(_ date: Date) -> Bool {
        (query.range?.contains(date) ?? true) && (query.hours?.contains(calendar.component(.hour,from:date)) ?? true)
    }
    switch parts[2] {
    case "you asked for it","dit ønske": return row.requested == true
    case "skipped","sprunget over": return row.end == .skipped
    case "hearted","med hjerte":
        return hearts.contains { $0.song == row.track.id && $0.current && $0.isLoved && inScope($0.at) }
    default:
        let count = plays.filter { $0.track.id == row.track.id && inScope($0.startedAt) }.count
        let expected = count == 2 ? ["played twice","spillet to gange"] : ["played \(count) times","spillet \(count) gange"]
        return count >= 2 && expected.contains(parts[2])
    }
}

@main
struct Measure {
    static func main() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let root = try JSONSerialization.jsonObject(with: data) as! [String:Any]
        let now = Date(timeIntervalSince1970: root["now"] as! Double)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "da_DK")
        calendar.timeZone = TimeZone(identifier:"Europe/Copenhagen")!
        calendar.firstWeekday = 2
        let profiles = root["profiles"] as! [[String:Any]]
        let questions = root["questions"] as! [[Any]]
        var ordinary = Scores(), labels = Scores(), recall = Scores()
        var languages: [String:Scores] = [:]
        var blanks = 0, absent = 0, rejected = 0, wrongActions = 0, ungrounded = 0, clarifications = 0
        var times: [Double] = [], searches: [Double] = []
        var reasonCount = 0
        for (profile, source) in profiles.enumerated() {
            let journal = try ListeningJournal(inMemory: true, now: { now })
            let library = Library(source["library"] as! [[Any]])
            var sessions: [Int:UUID] = [:]
            for row in source["plays"] as! [[Any]] {
                let date = Date(timeIntervalSince1970: row[0] as! Double)
                let group = row[1] as! Int, position = row[2] as! Int, track = library.songs[row[3] as! Int]
                let event = row[4] as! String, heard = row[5] as! Double
                let playID = UUID()
                if sessions[group] == nil { sessions[group] = UUID() }
                try await journal.start(track, id: playID, session: sessions[group]!, position: position, requested:event=="request", at:date)
                try await journal.update(playID, heard:heard, end:event=="skip" ? .skipped : .completed)
                if event=="heart" { try await journal.heart(track, isLoved:true, at:date.addingTimeInterval(32)) }
            }
            let plays = try await journal.plays(), hearts = try await journal.hearts()
            precondition(plays.count == (source["plays"] as! [[Any]]).count)
            for (i,row) in questions.enumerated() where row[0] as! Int == profile {
                let lang = row[1] as! String, expected = row[2] as! String, text = row[3] as! String
                let start = ContinuousClock.now
                let intent = RecallIntent.parse(text, now:now, calendar:calendar)
                times.append(ms(start))
                var guesses: [String] = []
                if let intent {
                    let before = ContinuousClock.now
                    let result = try await journal.answer(intent, provider:.youtubeMusic, knowledge:library, calendar:calendar)
                    searches.append(ms(before))
                    if result.action != .show { wrongActions += 1 }
                    if result.message.hasSuffix("?") { clarifications += 1 }
                    for match in result.matches {
                        reasonCount += 1
                        if !supported(match, intent:intent, plays:plays, hearts:hearts, calendar:calendar) { ungrounded += 1 }
                    }
                    guesses = result.matches.map { $0.track.id }
                    precondition(guesses.count <= 3 && Set(guesses).count == guesses.count)
                } else { rejected += 1 }
                if expected == "-" {
                    absent += 1
                    if intent != nil && guesses.isEmpty { blanks += 1 }
                    else { print("false or unrouted",i+1, text, guesses) }
                } else {
                    let (recent, byLabel) = baseline(intent, plays, library, calendar)
                    ordinary.add(expected, recent)
                    labels.add(expected, byLabel)
                    recall.add(expected, guesses)
                    languages[lang,default:Scores()].add(expected,guesses)
                    if !guesses.contains(expected) { print("miss",i+1,text,"expected",expected,"got",guesses,"routed",intent != nil) }
                }
            }
        }
        precondition(recall.count==108 && absent==36)
        ordinary.report("Most recent")
        labels.report("Labels only")
        recall.report("Recall")
        for key in languages.keys.sorted() { languages[key]!.report(key) }
        print("Empty with explanation",blanks,"of",absent,"unrouted",rejected,"unwanted actions",wrongActions,
              "unsupported reasons",ungrounded,"of",reasonCount,"clarifications",clarifications)
        report("Parse",times)
        report("Lookup",searches)
        let controls = ["play jazz", "what was that last song?", "play that again", "you played this already",
                        "spil noget pop", "turn it up", "please play Yesterday", "I love this", "what's next?", "pause"]
        var controlsTime: [Double] = []
        for i in 0..<1000 {
            let start = ContinuousClock.now
            let intent = RecallIntent.parse(controls[i % controls.count],now:now,calendar:calendar)
            controlsTime.append(ms(start))
            precondition(intent == nil)
        }
        report("Ordinary",controlsTime)
        if CommandLine.arguments.count > 2 {
            try await heavy(now, calendar:calendar, path:CommandLine.arguments[2], library:Library(profiles[0]["library"] as! [[Any]]))
        }
    }

    private static func heavy(_ now: Date, calendar: Calendar, path: String, library: Library) async throws {
        let url = URL(fileURLWithPath:path)
        precondition(!FileManager.default.fileExists(atPath:path))
        let journal = try ListeningJournal(file:url, now:{ now })
        try await journal.setRetention(.days365)
        try await journal.seedYear(now, library.songs)
        let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize!
        print("Year",size,"bytes")
        let requests = ["what was that soul pop one I liked last week", "den rolige fra i går aftes", "the one I loved on Thursday",
                        "what was that song I asked for last week", "what did I hear last month", "that one I loved with piano"]
        for (index, request) in requests.enumerated() {
            let intent = RecallIntent.parse(request,now:now,calendar:calendar)!
            var times: [Double] = []
            let n = index == 5 ? 7 : 31
            for i in 0...n {
                let start = ContinuousClock.now
                let answer = try await journal.answer(intent, provider:.youtubeMusic, knowledge:YearFacts(library:library), calendar:calendar)
                let elapsed = ms(start)
                precondition(!answer.matches.isEmpty)
                if i > 0 { times.append(elapsed) }
            }
            report(request,times)
        }
    }
}

private struct YearFacts: SongKnowledge {
    let library: Library
    func facts(for track: Track) -> SongFacts? { library.labels[String(Int(track.id)! % library.songs.count)] }
}

extension ListeningJournal {
    /// Bulk load to keep this a read benchmark. Use the same on-disk columns, including JSON.
    fileprivate func seedYear(_ now: Date, _ library: [Track]) throws {
        try database.transaction {
            let songs: [String] = try (0..<7300).map { i in
                let base = library[i % library.count]
                let song = Track(id:String(i), uri:"ytm:track:\(i)",title:base.title+" \(i)",artist:base.artist,album:"Samples",
                                 durationSeconds:210,provider:.youtubeMusic)
                return String(decoding:try JSONEncoder().encode(song),as:UTF8.self)
            }
            for d in 0..<365 {
                let session = UUID().uuidString
                for p in 0..<100 {
                    let i = (d*100+p)%songs.count
                    let date = now.addingTimeInterval(-Double(d*86400 + (p + 1)*840))
                    try database.run("INSERT INTO plays VALUES (?,?,?,?,?,?,?,?,?,?)",
                                     [.text(UUID().uuidString),.text("youtube_music"),.text(String(i)),.text(songs[i]),
                                      .date(date),.text(session),.number(Double(99-p)),.number(p%9==0 ? 1:0),.number(195),.text("completed")])
                    if d < 73 && p%19==0 {
                        try database.run("INSERT INTO hearts VALUES (?,?,?,?,?,?)",
                                         [.text(UUID().uuidString),.text("youtube_music"),.text(String(i)),.date(date),.number(1),.number(1)])
                    }
                }
            }
        }
        precondition(tryCount() == 36500)
    }

    private func tryCount() -> Int { (try? database.integer("SELECT COUNT(*) FROM plays")) ?? 0 }
}
