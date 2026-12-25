import Foundation

@main
struct Probe {
    static func main() throws {
        if CommandLine.arguments.contains("--empty") {
            precondition(ArtistHomes.origins(of: "ABBA").isEmpty)
            precondition(ArtistHomes.artists(from: "Swedish", style: nil).isEmpty)
            return
        }
        let start = DispatchTime.now().uptimeNanoseconds
        let swedish = ArtistHomes.origins(of: "ABBA")
        let loaded = DispatchTime.now().uptimeNanoseconds
        let pop = StyleBook.style(named: "pop")!
        let first = ArtistHomes.artists(from: "Swedish", style: pop)
        let ready = DispatchTime.now().uptimeNanoseconds
        print("First country call (µs)", Double(loaded - start) / 1000, "first list incl. style book (ms)", Double(ready - loaded) / 1e6)
        precondition(swedish.contains("Swedish") && swedish.contains("Nordic") && swedish.contains("Scandinavian"))
        precondition(ArtistHomes.origins(of: "  aBBa! ") == swedish)
        precondition(ArtistHomes.origins(of: "Kygo, Selena Gomez").contains("Norwegian"))
        precondition(ArtistHomes.origins(of: "Kygo feat. Selena Gomez") == ArtistHomes.origins(of: "Kygo"))
        precondition(ArtistHomes.origins(of: "No such musician 124825, Kygo").isEmpty)
        precondition(ArtistHomes.origins(of: "BJORK").contains("Icelandic"))
        precondition(ArtistHomes.origins(of: "").isEmpty)
        precondition(ArtistHomes.origins(of: "Earth, Wind & Fire").contains("American"))
        precondition(ArtistHomes.origins(of: "Eivør Pálsdóttir").contains("Faroese"))
        precondition(ArtistHomes.origins(of: "The Beatles") == ["British"])
        precondition(ArtistHomes.origins(of: "Damon Albarn").isSuperset(of: ["Icelandic", "British"]))
        precondition(ArtistHomes.artists(from: "Unknown", style: nil).isEmpty)
        precondition(["ABBA", "Robyn", "Roxette"].allSatisfy(first.contains))
        var expected = [String: [String: [String]]]()
        var names = [String]()
        let rows = try String(contentsOfFile: "base/expected.tsv", encoding: .utf8).split(separator: "\n")
        var wrong = 0
        for line in rows {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            let name = String(fields[0])
            let countries = Set(fields[1].split(separator: ",").map(String.init))
            let styles = [""] + fields[2].split(separator: ",").map(String.init)
            if ArtistHomes.origins(of: name) != countries {
                if wrong < 5 { print("Wrong directory row", name, countries, ArtistHomes.origins(of: name)) }
                wrong += 1
            }
            names.append(name)
            for c in countries {
                for style in styles { expected[c, default: [:]][style, default: []].append(name) }
            }
        }
        precondition(wrong == 0, "failed \(wrong) directory rows")
        let extra = MusicStyle(name: "new beat", parents: ["electronic"], near: [], traits: [])
        let all: [MusicStyle?] = [nil, extra] + StyleBook.all.map(Optional.some)
        if CommandLine.arguments.contains("--new-beat") {
            let parsed = StyleBook.find(in: ["belgian", "new", "beat"])
            precondition(parsed.first?.style.name == "new beat")
            precondition(StyleBook.style(named: "newbeat")?.name == "new beat")
            precondition(StyleBook.artists(for: parsed[0].style).count >= 3)
            precondition(ArtistHomes.artists(from: "Belgian", style: parsed[0].style).count >= 3)
        }
        var calls = [(String, MusicStyle?)]()
        for c in expected.keys.sorted() {
            let scans = expected[c]!
            for s in all {
                let found = ArtistHomes.artists(from: c, style: s)
                precondition(found == scans[s?.name ?? "", default: []], "different ranking for \(c) \(s?.name ?? "")")
                if !found.isEmpty { calls.append((c, s)) }
            }
        }
        print("Checked", names.count, "names and", expected.count * all.count, "lists including empty queries")
        let queries = try String(contentsOfFile: "base/queries.tsv", encoding: .utf8).split(separator: "\n")
        var output = ""
        for line in queries {
            let pair = line.split(separator: "\t")
            let origin = String(pair[0])
            let style: MusicStyle? = pair.count < 2 ? nil : (pair[1] == "new beat" ? extra : StyleBook.style(named: String(pair[1]))!)
            let list = ArtistHomes.artists(from: origin, style: style)
            output += ([origin + (style.map { " " + $0.name } ?? ""), String(list.count)] + list.prefix(15)).joined(separator: "\t") + "\n"
        }
        try output.write(toFile: "base/first.tsv", atomically: true, encoding: .utf8)
        names += ["Kygo, Selena Gomez", "Kygo feat. Selena Gomez", "No such artist in this list"]
        func timed(_ label: String, _ action: (Int) -> Int) {
            var samples = [UInt64]()
            var sum = 0
            for i in 0..<50_000 {
                let t = DispatchTime.now().uptimeNanoseconds
                sum += action(i)
                samples.append(DispatchTime.now().uptimeNanoseconds - t)
            }
            samples.sort()
            print(label, "µs mean", Double(samples.reduce(0, +)) / 5e7, "p50, p95, p99", [25_000,47_500,49_500].map { Double(samples[$0]) / 1000 }, "checksum", sum)
            precondition(samples[49_500] < 100_000)
        }
        timed("country") { ArtistHomes.origins(of: names[$0 % names.count]).count }
        timed("missing/lead") { ArtistHomes.origins(of: names[names.count - 1 - $0 % 3]).count }
        timed("ranked") {
            let q = calls[$0 % calls.count]
            return ArtistHomes.artists(from: q.0, style: q.1).count
        }
    }
}
