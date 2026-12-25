#if DEBUG
import Foundation

/// Stands in for a microphone in the simulator, which can't transcribe speech.
/// Launch with `MAI_SPEECH_SCRIPT="play instant crush by daft punk"`. Separate
/// several requests with `|`. An empty one says nothing.
@MainActor
final class ScriptedSpeechInput: SpeechInput {
    private var lines: [String]
    private var task: Task<Void, Never>?
    private var heard = ""

    init(lines: [String]) { self.lines = lines }

    static func fromEnvironment() -> ScriptedSpeechInput? {
        guard let script = ProcessInfo.processInfo.environment["MAI_SPEECH_SCRIPT"]
                ?? UserDefaults.standard.string(forKey: "MAI_SPEECH_SCRIPT") else { return nil }
        return ScriptedSpeechInput(lines: script.components(separatedBy: "|"))
    }

    func start(hints: [String], endsOnSilence: Bool,
               onEvent: @escaping @MainActor (SpeechEvent) -> Void) async throws {
        await cancel()
        // Opening a real microphone takes about this long.
        try await Task.sleep(for: .milliseconds(180))
        let line = lines.isEmpty ? "" : lines.removeFirst()
        if !line.isEmpty { lines.append(line) }
        heard = ""
        onEvent(.ready)
        task = Task { [weak self] in
            var turn = TurnDetector(at: ProcessInfo.processInfo.systemUptime)
            let words = line.split(separator: " ").map(String.init)
            var tick = 0
            while !Task.isCancelled, let self {
                let now = ProcessInfo.processInfo.systemUptime
                // Start after a beat, then speak about three words a second.
                let index = (tick - 24) / 11
                let talking = tick >= 24 && index < words.count
                if talking, (tick - 24) % 11 == 6 {
                    heard = words[...index].joined(separator: " ")
                    turn.hear(heard, at: now)
                    onEvent(.heard(heard))
                }
                let syllable = Float(0.5 + 0.5 * sin(Double(tick) * 0.9))
                let level = talking ? 0.3 + 0.55 * syllable : 0.03
                turn.hear(level: level, at: now)
                onEvent(.level(level))
                if endsOnSilence, turn.isFinished(at: now) { return onEvent(.ended) }
                tick += 1
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    func finish() async -> String {
        task?.cancel()
        try? await Task.sleep(for: .milliseconds(50))
        defer { heard = "" }
        return heard
    }

    func cancel() async {
        task?.cancel()
        heard = ""
    }
}
#endif
