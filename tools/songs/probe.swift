import Foundation

// Run the same permitted lookup and clue score on all three tables. Interpretations
// are fixed by the test fixture, independent of the app's conversational parser.
@main struct Probe {
    struct Result: Encodable {
        let facts: SongFacts?
        let scores: [Int]
    }

    static func main() throws {
        let args = CommandLine.arguments
        let library = SongLibrary(url: URL(fileURLWithPath: args[1]))
        func lines(_ path: String) throws -> [String] {
            Array(try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\n").dropFirst().filter { !$0.isEmpty })
        }
        let requests = try lines(args[3]).map { line in
            var query = RecallQuery(["what", "song", "did", "i", "hear", "yesterday"], now: Date(), calendar: Calendar.current)!
            let terms = line.components(separatedBy: "|")[1].components(separatedBy: " ")
            query.clues = Set(terms.map { $0.replacingOccurrences(of: "_", with: " ") })
            return query
        }
        let encoder = JSONEncoder()
        let tracks = try lines(args[2]).map { line in
            let names = line.components(separatedBy: "\t")
            return Track(id: "fixture", uri: "", title: names[1], artist: names[0],
                         album: nil, durationSeconds: nil, provider: .youtubeMusic)
        }
        for track in tracks {
            let facts = library.facts(for: track)
            let scores = requests.map { Int(($0.affinity(track, facts: facts) * 1000).rounded()) }
            print(String(decoding: try encoder.encode(Result(facts: facts, scores: scores)), as: UTF8.self))
        }
        if args.count == 5 {
            var times = [UInt64](), matches = 0
            for _ in 0..<100 {
                for track in tracks {
                    let start = DispatchTime.now().uptimeNanoseconds
                    if library.facts(for: track) != nil { matches += 1 }
                    times.append(DispatchTime.now().uptimeNanoseconds - start)
                }
            }
            times.sort()
            let message = "n=\(times.count) hits=\(matches) p50=\(times[times.count/2]) p95=\(times[times.count*95/100]) p99=\(times[times.count*99/100]) ns\n"
            FileHandle.standardError.write(Data(message.utf8))
            precondition(times[times.count/2] < 100_000)
        }
    }
}
