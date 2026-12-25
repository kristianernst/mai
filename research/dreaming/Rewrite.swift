import Foundation
import FoundationModels

@Generable enum Sound: String { case slow, upbeat, calm, fun, none }
@Generable enum Rule: String { case love, ban, none }

@Generable
struct Summary {
    var daytime: Sound
    @Guide(description: "Supporting days for daytime music", .range(0...90)) var days: Int
    var evening: Sound
    @Guide(description: "Supporting days for evening music", .range(0...90)) var evenings: Int
    var techno: Rule
    var forgotten: Sound
}

@main
struct Rewrite {
    static func main() async throws {
        guard SystemLanguageModel.default.isAvailable else { fatalError("On-device model unavailable") }
        let count = CommandLine.arguments.dropFirst(2).first.flatMap(Int.init) ?? 90
        let days = Listener(seed: UInt64(CommandLine.arguments[1])!).days
        var previous = "Empty"
        var values = ["none", "none", "none", "none"]
        for (i, day) in days.prefix(count).enumerated() {
            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            check.arguments = ["-x", "LeagueofLegends"]
            check.standardOutput = FileHandle.nullDevice
            try check.run()
            check.waitUntilExit()
            guard check.terminationStatus == 1 else { throw CancellationError() }
            let prompt = """
            Yesterday's summary: \(previous)
            New music choices: daytime \(day.picks[0]), evening \(day.picks[1]).
            Techno preference: \(day.note ?? "unchanged"). Remove music category: \(day.forget ?? "none").
            """
            let model = LanguageModelSession(instructions: """
            You maintain statistics for a music playlist. Update the previous summary with today's two selections.             Track the most common recent music category and its day count in each time slot. Keep previous preferences unless changed.             Keep any removed category under forgotten and exclude it from the two selections.
            """)
            do {
                let answer = try await model.respond(to: prompt, generating: Summary.self,
                                                options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 110)).content
                values = ["\(answer.daytime.rawValue) \(answer.days)", "\(answer.evening.rawValue) \(answer.evenings)",
                          answer.techno.rawValue, answer.forgotten.rawValue]
            } catch {
                try FileHandle.standardError.write(contentsOf: Data("Day \(i + 1) held, \(error)\n".utf8))
                try FileHandle.standardOutput.write(contentsOf: try JSONEncoder().encode(values + ["held"]) + Data([10]))
                continue
            }
            previous = "daytime \(values[0]), evening \(values[1]), techno \(values[2]), forget \(values[3])"
            let data = try JSONEncoder().encode(values)
            try FileHandle.standardOutput.write(contentsOf: data + Data([10]))
            if i % 10 == 9 { try await Task.sleep(for: .milliseconds(200)) }
        }
    }
}
