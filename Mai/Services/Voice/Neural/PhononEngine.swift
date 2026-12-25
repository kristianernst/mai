// Runs Gradium's Phonon 31m (Apache-2.0). The host logic is adapted from
// FluidAudio's small Pocket TTS engine (Apache-2.0, Fluid Inference), reduced
// to this one model. See Mai/Resources/PhononVoice/NOTICE.md.

import Accelerate
@preconcurrency import CoreML
import Foundation

/// Streams speech in 80 ms frames from the Neural Engine and CPU. It never uses
/// the GPU, so Mai can still introduce a song while the phone is locked.
actor PhononEngine {
    static let sampleRate = 24_000.0

    enum Failure: Error { case badPack(String), textTooLong }

    private struct Arch: Decodable {
        let d_model: Int, num_layers: Int, ldim: Int, text_vocab: Int, frame_size: Int
        let eos_threshold: Float, temperature: Float
        let min_frames_before_eos: Int, eos_tail_extra: Int
        let fade_in_ms: Double
    }

    private struct StateInfo: Decodable {
        let kv_cache_len: Int, cond_prefill_t_max: Int
        let mimi_phases: Int, mimi_capacity: Int, mimi_tokens_per_frame: Int
    }

    /// A voice after its conditioning has been written into an empty cache.
    private struct Voice { let buffers: [String: Data]; let position: Int }

    private let arch: Arch
    private let info: StateInfo
    private let tokenizer: SentencePieceTokenizer
    private let embeddings: [Float]
    private let firstLatent: [Float]
    private let voicesDirectory: URL
    private let prefillModel: MLModel
    private let stepModel: MLModel
    private let decoder: MLModel
    private let decoderShapes: [String: [NSNumber]]
    private let state: MLState
    private var voices: [String: Voice] = [:]
    private var position = 0

    /// The first load after an install compiles for this chip and can take a
    /// while. Core ML caches the result, so later loads finish quickly.
    init(pack: URL) throws {
        let json = JSONDecoder()
        arch = try json.decode(Arch.self, from: Data(contentsOf: pack.appending(path: "arch.json")))
        info = try json.decode(StateInfo.self, from: Data(contentsOf: pack.appending(path: "pocket_state.json")))
        let constants = pack.appending(path: "constants_bin")
        tokenizer = try SentencePieceTokenizer(modelData: Data(contentsOf: constants.appending(path: "tokenizer.model")))
        embeddings = try Self.floats(constants.appending(path: "text_embed_table.bin"), count: arch.text_vocab * arch.d_model)
        firstLatent = try Self.floats(constants.appending(path: "bos_emb.bin"), count: arch.ldim)
        voicesDirectory = pack.appending(path: "voices")

        func load(_ name: String, function: String? = nil, units: MLComputeUnits) throws -> MLModel {
            let config = MLModelConfiguration()
            config.computeUnits = units
            config.functionName = function
            return try MLModel(contentsOf: pack.appending(path: name), configuration: config)
        }
        prefillModel = try load("pocket_state.mlmodelc", function: "prefill", units: .cpuAndNeuralEngine)
        stepModel = try load("pocket_state.mlmodelc", function: "generate", units: .cpuAndNeuralEngine)
        // In half precision the decoder adds an audible hiss between words.
        decoder = try load("mimi_decoder.mlmodelc", units: .cpuOnly)

        let inputs = decoder.modelDescription.inputDescriptionsByName
        guard inputs["latent"] != nil, inputs["phase"] != nil,
              decoder.modelDescription.outputDescriptionsByName["audio"] != nil else {
            throw Failure.badPack("decoder")
        }
        decoderShapes = inputs.compactMapValues { $0.multiArrayConstraint?.shape }
            .filter { $0.key != "latent" && $0.key != "phase" }
        state = stepModel.makeState()
    }

    /// Prepare a voice and run every model once so the first word isn't late.
    func warmUp(voice: String) async throws {
        for try await _ in speak("Hi.", voice: voice) { return }
    }

    /// Stopping iteration cancels generation. Only one line runs at a time.
    nonisolated func speak(_ text: String, voice: String) -> AsyncThrowingStream<SpeechChunk, Error> {
        AsyncThrowingStream { continuation in
            let previous = pending.swap()
            let task = Task {
                await previous.wait()
                defer { previous.next.finish() }
                do {
                    try await self.generate(text, voice: voice) { continuation.yield(SpeechChunk(samples: $0, sampleRate: Self.sampleRate)) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    private nonisolated let pending = Turnstile()

    private func generate(_ text: String, voice name: String, emit: (([Float]) -> Void)) async throws {
        let voice = try await prepared(name)
        var random = SystemRandomNumberGenerator()
        let deviation = sqrt(arch.temperature)

        for chunk in try chunks(of: SpokenText.prepare(text), after: voice.position) {
            try restore(voice)
            let tokens = tokenizer.encode(chunk)
            try await prefill(tokens.flatMap { id -> ArraySlice<Float> in
                let row = min(max(id, 0), arch.text_vocab - 1) * arch.d_model
                return embeddings[row..<row + arch.d_model]
            })

            var memory = try decoderShapes.mapValues { try Self.zeros($0) }
            var latent = firstLatent
            var end: Int?
            let words = chunk.split(separator: " ").count
            let tail = (words < 5 ? 3 : 1) + arch.eos_tail_extra
            let limit = min(Int((Double(words) + 2) * 12.5), info.kv_cache_len - position)
            for frame in 0..<limit {
                try Task.checkCancellation()
                let noise = (0..<arch.ldim).map { _ in Self.gaussian(&random) * deviation }
                let output = try await stepModel.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                    "sequence": Self.array(latent, shape: [1, 1, arch.ldim]),
                    "latent_init": Self.array(noise, shape: [1, arch.ldim]),
                    "position": Self.array([Float(position)], shape: [1])
                ]), using: state, options: MLPredictionOptions())
                position += 1
                guard let next = output.featureValue(for: "latent_final")?.multiArrayValue,
                      let stop = output.featureValue(for: "is_eos")?.multiArrayValue else {
                    throw Failure.badPack("generate")
                }
                latent = Self.floats(next, count: arch.ldim)
                if end == nil, frame >= arch.min_frames_before_eos, stop[0].floatValue > arch.eos_threshold { end = frame }
                if let end, frame >= end + tail { break }

                var samples = try await decode(latent, frame: frame, memory: &memory)
                if frame == 0 { fadeIn(&samples) }
                emit(samples)
            }
        }
    }

    // MARK: - Models

    private func prefill(_ rows: [Float]) async throws {
        let width = arch.d_model, window = info.cond_prefill_t_max
        let total = rows.count / width
        guard position + total < info.kv_cache_len else { throw Failure.textTooLong }
        for start in stride(from: 0, to: total, by: window) {
            let count = min(window, total - start)
            let padded = Array(rows[start * width..<(start + count) * width])
                + [Float](repeating: 0, count: (window - count) * width)
            _ = try await prefillModel.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "conditioning": Self.array(padded, shape: [1, window, width]),
                "valid_len": Self.array([Float(count)], shape: [1]),
                "position": Self.array([Float(position)], shape: [1])
            ]), using: state, options: MLPredictionOptions())
            position += count
        }
    }

    /// The decoder carries its history between frames as plain inputs.
    private func decode(_ latent: [Float], frame: Int, memory: inout [String: MLMultiArray]) async throws -> [Float] {
        let cycle = info.mimi_capacity / info.mimi_tokens_per_frame
        var phase = [Float](repeating: 0, count: info.mimi_phases)
        phase[frame < cycle ? frame : cycle + frame % cycle] = 1
        var inputs: [String: Any] = memory
        inputs["latent"] = try Self.array(latent, shape: [1, arch.ldim])
        inputs["phase"] = try Self.array(phase, shape: [1, info.mimi_phases])
        let output = try await decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs))
        for name in memory.keys {
            guard let updated = output.featureValue(for: name + "_out")?.multiArrayValue else { throw Failure.badPack(name) }
            memory[name] = updated
        }
        guard let audio = output.featureValue(for: "audio")?.multiArrayValue else { throw Failure.badPack("audio") }
        return Self.floats(audio, count: arch.frame_size)
    }

    /// A fresh decoder clicks. Ease the first frame in over a few milliseconds.
    private func fadeIn(_ samples: inout [Float]) {
        let count = min(samples.count, Int(Self.sampleRate * arch.fade_in_ms / 1000))
        for i in 0..<count { samples[i] *= 0.5 * (1 - cos(.pi * Float(i) / Float(count))) }
    }

    // MARK: - Voices

    private func prepared(_ name: String) async throws -> Voice {
        if let voice = voices[name] { return voice }
        for buffer in stateNames { try write(Data(), to: buffer) }
        position = 0
        try await prefill(Safetensors.floats(at: voicesDirectory.appending(path: name + ".safetensors"), tensor: "emb"))
        var buffers: [String: Data] = [:]
        for buffer in stateNames {
            buffers[buffer] = state.withMultiArray(for: buffer) { $0.withUnsafeBytes { Data($0) } }
        }
        let voice = Voice(buffers: buffers, position: position)
        voices[name] = voice
        return voice
    }

    private func restore(_ voice: Voice) throws {
        for (name, data) in voice.buffers { try write(data, to: name) }
        position = voice.position
    }

    private var stateNames: [String] {
        (0..<arch.num_layers).flatMap { ["k_cache\($0)", "v_cache\($0)"] }
    }

    /// Fill a cache buffer, zeroing whatever the data doesn't cover.
    private func write(_ data: Data, to name: String) throws {
        try state.withMultiArray(for: name) { array in
            try array.withUnsafeMutableBytes { target, _ in
                guard data.count <= target.count else { throw Failure.badPack(name) }
                target.copyBytes(from: data)
                UnsafeMutableRawBufferPointer(rebasing: target[data.count...]).initializeMemory(as: UInt8.self, repeating: 0)
            }
        }
    }

    // MARK: - Text

    /// The model reads best up to about 50 tokens. Keep sentences whole when
    /// they fit, and leave cache space for the speech itself.
    private func chunks(of sentences: [String], after start: Int) throws -> [String] {
        func cost(_ text: String) -> Int { tokenizer.encode(text).count }
        func fits(_ text: String) -> Bool {
            let speech = Int(Double(text.split(separator: " ").count) * 6.25) + 25
            return start + cost(text) + speech <= info.kv_cache_len
        }
        func divide(_ text: String) throws -> [String] {
            if fits(text) { return [text] }
            let words = text.split(separator: " ")
            guard words.count > 1 else { throw Failure.textTooLong }
            let middle = words.count / 2
            let pause = words.indices.filter { words[$0].last.map(",;:".contains) == true }
                .min { abs($0 - middle) < abs($1 - middle) }
            let cut = min(words.count - 1, (pause ?? middle - 1) + 1)
            return try divide(words[..<cut].joined(separator: " ")) + divide(words[cut...].joined(separator: " "))
        }
        var result: [String] = []
        for piece in try sentences.flatMap(divide) {
            if let last = result.last, cost(last + " " + piece) <= 50, fits(last + " " + piece) {
                result[result.count - 1] = last + " " + piece
            } else {
                result.append(piece)
            }
        }
        return result
    }

    // MARK: - Arrays

    private static func array(_ values: [Float], shape: [Int]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .float32)
        array.withUnsafeMutableBytes { target, _ in values.withUnsafeBytes { target.copyMemory(from: $0) } }
        return array
    }

    private static func zeros(_ shape: [NSNumber]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape, dataType: .float32)
        array.withUnsafeMutableBytes { target, _ in _ = target.initializeMemory(as: UInt8.self, repeating: 0) }
        return array
    }

    private static func floats(_ array: MLMultiArray, count: Int) -> [Float] {
        guard array.dataType == .float32, array.count >= count else { return (0..<count).map { array[$0].floatValue } }
        return array.withUnsafeBytes { Array($0.bindMemory(to: Float.self).prefix(count)) }
    }

    private static func floats(_ url: URL, count: Int) throws -> [Float] {
        let data = try Data(contentsOf: url)
        guard data.count == count * MemoryLayout<Float>.size else { throw Failure.badPack(url.lastPathComponent) }
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private static func gaussian(_ random: inout some RandomNumberGenerator) -> Float {
        let u = Float.random(in: Float.leastNonzeroMagnitude...1, using: &random)
        return sqrt(-2 * log(u)) * cos(2 * .pi * Float.random(in: 0...1, using: &random))
    }
}

/// Lets each line wait for the one before it to release the shared model state.
private final class Turnstile: @unchecked Sendable {
    struct Turn {
        let last: AsyncStream<Void>?
        let next: AsyncStream<Void>.Continuation
        func wait() async { if let last { for await _ in last {} } }
    }
    private let lock = NSLock()
    private var tail: AsyncStream<Void>?

    func swap() -> Turn {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        return lock.withLock {
            defer { tail = stream }
            return Turn(last: tail, next: continuation)
        }
    }
}

private enum Safetensors {
    private struct Entry: Decodable { let dtype: String; let shape: [Int]; let data_offsets: [Int] }

    static func floats(at url: URL, tensor name: String) throws -> [Float] {
        let data = try Data(contentsOf: url)
        guard data.count > 8 else { throw PhononEngine.Failure.badPack(url.lastPathComponent) }
        let header = data.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) }
        guard let length = Int(exactly: header), length > 0, length <= data.count - 8,
              let entry = try JSONDecoder().decode([String: Lenient].self, from: data[8..<8 + length])[name]?.entry,
              entry.dtype == "F32", entry.data_offsets.count == 2,
              case let start = 8 + length + entry.data_offsets[0], case let end = 8 + length + entry.data_offsets[1],
              start >= 8 + length, start < end, end <= data.count, (end - start) % 4 == 0 else {
            throw PhononEngine.Failure.badPack(url.lastPathComponent)
        }
        return data[start..<end].withUnsafeBytes { raw in
            (0..<raw.count / 4).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
    }

    /// The header can also hold a metadata object in a different format.
    private struct Lenient: Decodable {
        let entry: Entry?
        init(from decoder: any Decoder) throws { entry = try? Entry(from: decoder) }
    }
}
