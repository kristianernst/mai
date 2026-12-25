@preconcurrency import AVFoundation
import Foundation
import Speech

/// Only one language writes partial words. Resolve the name once, when listening ends.
final class SpeechTranscription: Sendable {
    let updates: AsyncStream<String>
    private let analyzer: SpeechAnalyzer
    private let feed: SpeechFeed
    private let primary: Task<SpeechGuess, Never>
    private let secondary: Task<SpeechGuess, Never>?
    private let danishFirst: Bool
    private let names: SpokenName
    private let confirmation: Task<String, Never>?

    init(hints: [String]) async throws {
        var locales = Self.locales(installed: await DictationTranscriber.installedLocales, current: .current)
        if locales.isEmpty {
            // They've just asked to talk, and nobody can without it. iOS usually has it already.
            let own = Locale.current.language.languageCode == .danish ? "da_DK" : "en_US"
            if let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: own)) {
                try await AssetInventory.assetInstallationRequest(supporting: [DictationTranscriber(locale: locale, preset: .progressiveShortDictation)])?.downloadAndInstall()
                locales = Self.locales(installed: await DictationTranscriber.installedLocales, current: .current)
            }
        }
        guard let first = locales.first else {
            throw MaiError.speechUnavailable("Add English or Danish Dictation in Keyboard Settings to talk to Juju.")
        }
        danishFirst = first.language.languageCode == .danish
        names = SpokenName(hints: hints)
        var modules = locales.map {
            DictationTranscriber(
                locale: $0, contentHints: [.shortForm], transcriptionOptions: [],
                reportingOptions: [.volatileResults, .frequentFinalization, .alternativeTranscriptions],
                attributeOptions: [.transcriptionConfidence]
            )
        }
        // A second English reading can confirm a difficult name. Use only assets
        // already on the device, and let dictation work on its own when needed.
        var secondOpinion: SpeechTranscriber?
        if SpeechTranscriber.isAvailable, let en = locales.first(where: { $0.language.languageCode == .english }),
           await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == en.identifier }) {
            secondOpinion = SpeechTranscriber(locale: en, transcriptionOptions: [],
                                               reportingOptions: [.fastResults], attributeOptions: [])
        }
        var all: [any SpeechModule] = modules
        if let secondOpinion { all.append(secondOpinion) }
        var format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: all)
        if format == nil, secondOpinion != nil {
            secondOpinion = nil
            all = modules
            format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: all)
        }
        if format == nil, modules.count > 1 {
            modules.removeLast()
            all = modules
            format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: all)
        }
        guard let format else { throw MaiError.speechUnavailable("Speech recognition isn’t ready on this device.") }
        try Task.checkCancellation()
        analyzer = SpeechAnalyzer(modules: all, options: .init(priority: .userInitiated, modelRetention: .lingering))
        let (inputs, input) = AsyncStream<AnalyzerInput>.makeStream()
        feed = SpeechFeed(format: format, input: input)
        let (updates, update) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.updates = updates
        confirmation = secondOpinion.map { module in
            Task {
                var words = ""
                do {
                    for try await part in module.results where part.isFinal { words += String(part.text.characters) }
                } catch {}
                return Self.tidy(words)
            }
        }
        primary = Self.read(modules[0], update: update)
        secondary = modules.dropFirst().first.map { Self.read($0) }
        do {
            try await analyzer.start(inputSequence: inputs)
        } catch {
            await cancel()
            throw error
        }
    }

    /// Dictation languages are managed by the listener in iOS Settings.
    static func prepare() async {
        _ = await DictationTranscriber.installedLocales
        SpokenName.prepare()
    }

    static func locales(installed: [Locale], current: Locale) -> [Locale] {
        let english = installed.filter { $0.language.languageCode == .english }
        let en = english.first { $0.region == current.region } ?? english.first { $0.region == .unitedStates } ?? english.first
        let da = installed.first { $0.language.languageCode == .danish }
        return (current.language.languageCode == .danish ? [da, en] : [en, da]).compactMap { $0 }
    }

    func append(_ buffer: AVAudioPCMBuffer) { feed.append(buffer) }

    func finish(previous: SpokenRequest.Correction? = nil) async -> SpokenRequest {
        // With no input, Speech can finish the analyzer without closing its result streams.
        guard feed.finish() else {
            await cancel()
            return SpokenRequest(text: "")
        }
        let limit = Task {
            try await Task.sleep(for: .seconds(2.5))
            await cancel()
        }
        defer { limit.cancel() }
        do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { await analyzer.cancelAndFinishNow() }
        let main = await primary.value
        let other = await secondary?.value
        if danishFirst && (other?.text.isEmpty ?? true) { return names.resolve(main, previous: previous) }
        var english = danishFirst ? other ?? main : main
        if let words = await confirmation?.value, !words.isEmpty {
            english.alternatives.insert(words, at: 0)
        }
        return names.resolve(english, danish: danishFirst ? main : other, previous: previous)
    }

    func cancel() async {
        feed.finish()
        primary.cancel()
        confirmation?.cancel()
        secondary?.cancel()
        await analyzer.cancelAndFinishNow()
    }

    private static func read(_ dictation: DictationTranscriber,
                             update: AsyncStream<String>.Continuation? = nil) -> Task<SpeechGuess, Never> {
        Task {
            defer { update?.finish() }
            var settled = "", latest = ""
            var alternatives = [String]()
            var confidence: Double?
            do {
                for try await result in dictation.results {
                    let text = String(result.text.characters)
                    if result.isFinal {
                        // Each result covers only one stretch of audio, including its alternatives.
                        alternatives = alternatives.map { $0 + text }
                        for alternative in result.alternatives.prefix(5) {
                            let words = String(alternative.characters)
                            if words != text { alternatives.append(settled + words) }
                        }
                        alternatives = Array(alternatives.suffix(5))
                        confidence = result.text.runs.compactMap { $0.transcriptionConfidence }.last
                        settled += text
                        latest = ""
                    } else {
                        latest = text
                    }
                    update?.yield(tidy(settled + latest))
                }
            } catch {} // Keep what was heard before an interruption.
            return SpeechGuess(text: tidy(settled + latest),
                               alternatives: latest.isEmpty ? alternatives.map(tidy) : [],
                               confidence: latest.isEmpty ? confidence : nil)
        }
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
    private var hasInput = false

    init(format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation) {
        self.format = format
        self.input = input
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard isOpen, let converted = convert(buffer) else { return }
            hasInput = true
            input.yield(AnalyzerInput(buffer: converted))
        }
    }

    @discardableResult
    func finish() -> Bool {
        let received = lock.withLock {
            isOpen = false
            return hasInput
        }
        input.finish()
        return received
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
