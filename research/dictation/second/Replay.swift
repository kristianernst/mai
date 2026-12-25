import Foundation

private struct Input: Decodable {
    let text: String
    let alternatives: [String]
    let confidence: Double?
    var guess: SpeechGuess { .init(text: text, alternatives: alternatives, confidence: confidence) }
}

@main struct Replay {
    static func main() throws {
        let hints = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init)
        let names = SpokenName(hints: hints)
        SpokenName.prepare()
        let decoder = JSONDecoder()
        while let line = readLine() {
            if CommandLine.arguments.contains("service") {
                let rows = try decoder.decode([[String]].self, from: Data(line.utf8))
                let text = rows[0][0]
                let results = rows.dropFirst()
                let next = SpokenName.confirmed(text, query: rows[0][1],
                    artists: results.map { $0[0].components(separatedBy: ", ").first ?? "" },
                    titles: results.map { $0[1] })
                print(next?.text ?? text)
            } else {
                let observations = try decoder.decode([Input].self, from: Data(line.utf8))
                let start = ProcessInfo.processInfo.systemUptime
                let result = names.resolve(observations[0].guess, danish: observations[1].guess)
                print(ProcessInfo.processInfo.systemUptime-start, result.text, separator: "\t")
            }
        }
    }
}
