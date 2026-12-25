@preconcurrency import AVFoundation
import Foundation
import Speech

/// Transcribes one spoken request on this device. Audio can arrive in any
/// format. Keep this free of microphone and UI code so real recordings can
/// exercise the same path as a phone.
final class SpeechTranscription: Sendable {
    /// Everything heard so far, including words that may still change.
    let updates: AsyncStream<String>

    private let analyzer: SpeechAnalyzer
    private let feed: SpeechFeed
    private let transcript: Task<String, Never>

    init(hints: [String]) async throws {
        guard let locale = await Self.locale() else {
            throw MaiError.speechUnavailable("Juju can’t understand speech in this language yet.")
        }
        // Dictation accepts artist names as hints and reports each word as it
        // is spoken. The conversational model does neither.
        let dictation = DictationTranscriber(
            locale: locale, contentHints: [.shortForm], transcriptionOptions: [],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []
        )
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [dictation]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [dictation]) else {
            throw MaiError.speechUnavailable("Speech recognition isn’t ready on this device.")
        }
        try Task.checkCancellation()

        analyzer = SpeechAnalyzer(modules: [dictation], options: .init(priority: .userInitiated, modelRetention: .lingering))
        let context = AnalysisContext()
        context.contextualStrings = [.general: hints]
        try await analyzer.setContext(context)

        let (inputs, input) = AsyncStream<AnalyzerInput>.makeStream()
        feed = SpeechFeed(format: format, input: input)
        let (updates, update) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.updates = updates
        transcript = Task {
            // Each final result covers one stretch of audio. Keep them all, or
            // a pause would throw away the start of the sentence.
            var settled = "", latest = ""
            do {
                for try await result in dictation.results {
                    let text = String(result.text.characters)
                    if result.isFinal { settled += text; latest = "" } else { latest = text }
                    update.yield(Self.tidy(settled + latest))
                }
            } catch {} // Keep what was already heard if the session ends early.
            update.finish()
            return Self.tidy(settled + latest)
        }
        try await analyzer.start(inputSequence: inputs)
    }

    /// Fetch the speech model before it is needed. iOS usually has it already.
    static func prepare() async {
        guard let locale = await locale() else { return }
        let dictation = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        try? await AssetInventory.assetInstallationRequest(supporting: [dictation])?.downloadAndInstall()
    }

    func append(_ buffer: AVAudioPCMBuffer) { feed.append(buffer) }

    /// Wait for the last words, then return the whole request.
    func finish() async -> String {
        feed.finish()
        // This takes a few hundredths of a second. If it ever stalls, settle for
        // the words already heard over leaving someone waiting.
        let limit = Task { [analyzer] in
            try await Task.sleep(for: .seconds(2.5))
            await analyzer.cancelAndFinishNow()
        }
        defer { limit.cancel() }
        do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { await analyzer.cancelAndFinishNow() }
        return await transcript.value
    }

    func cancel() async {
        feed.finish()
        transcript.cancel()
        await analyzer.cancelAndFinishNow()
    }

    /// Commands are parsed in English. Use the listener's variety when there is one.
    private static func locale() async -> Locale? {
        let current = Locale.current
        if current.language.languageCode == .english,
           let match = await DictationTranscriber.supportedLocale(equivalentTo: current) { return match }
        return await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US"))
    }

    private static func tidy(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Converts audio for the speech model. `AnalyzerInput` traps on any format the
/// model doesn't support, and a phone's microphone is never in one of them.
final class SpeechFeed: @unchecked Sendable {
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var isOpen = true

    init(format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation) {
        self.format = format
        self.input = input
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard isOpen, let converted = convert(buffer) else { return }
            input.yield(AnalyzerInput(buffer: converted))
        }
    }

    func finish() {
        lock.withLock { isOpen = false }
        input.finish()
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return nil }
        // Plugging in headphones can change the format partway through.
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var pending: AVAudioPCMBuffer? = buffer
        var failure: NSError?
        let status = converter.convert(to: output, error: &failure) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        return status == .error || output.frameLength == 0 ? nil : output
    }
}

/// Decides when someone has finished asking. A tap ends after a pause. A hold
/// ends on release, with a limit in case the release never arrives.
struct TurnDetector {
    /// Long enough to think, short enough to feel attentive.
    static let pause = 0.9
    static let patience = 7.0
    static let limit = 30.0
    static let holdLimit = 60.0

    private let start: TimeInterval
    private let isHeld: Bool
    private var text = ""
    private var lastWord: TimeInterval
    private var lastSound: TimeInterval
    private var quiet: Float = 0

    init(at time: TimeInterval, isHeld: Bool = false) {
        start = time
        self.isHeld = isHeld
        lastWord = time
        lastSound = time
    }

    /// Follow the room's noise so music from the speaker doesn't count as speech.
    mutating func hear(level: Float, at time: TimeInterval) {
        quiet = level < quiet ? level : quiet + (level - quiet) * 0.02
        if level > max(0.14, quiet * 1.8) { lastSound = time }
    }

    mutating func hear(_ words: String, at time: TimeInterval) {
        guard words != text else { return }
        text = words
        lastWord = time
    }

    func isFinished(at time: TimeInterval) -> Bool {
        if isHeld { return time - start >= Self.holdLimit }
        guard time - start < Self.limit else { return true }
        guard !text.isEmpty else { return time - start >= Self.patience }
        let silence = time - lastWord
        // Steady noise can hide the end of a sentence. The words still show it.
        return silence >= allowance && (time - lastSound >= 0.5 || silence >= allowance + 1)
    }

    /// Wait longer after a word that promises more, such as “by”, and hardly at
    /// all after a command that is already complete.
    private var allowance: TimeInterval {
        let words = text.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "’" }
        if Self.openWords.contains(words.last.map(String.init) ?? "") { return 2.2 }
        return Self.commands.contains(words.joined(separator: " ")) ? 0.45 : Self.pause
    }

    private static let commands: Set<String> = [
        "skip", "skip this", "skip this song", "next", "next song", "pause", "stop", "resume", "go back", "previous",
        "restart", "surprise me", "more like this", "love this", "i love this", "love this song", "i love this song",
        "like this", "i like this", "like this song", "i like this song", "play my mix"
    ]

    private static let openWords: Set<String> = [
        "a", "an", "and", "but", "by", "for", "from", "in", "like", "maybe", "me", "more", "my", "of", "on",
        "or", "play", "queue", "some", "something", "that", "the", "then", "to", "um", "uh", "with"
    ]
}
