// Adapted from FluidAudio (Apache-2.0, Fluid Inference).
// See Mai/Resources/PhononVoice/NOTICE.md.

import Foundation

/// Splits text into the subword pieces Phonon was trained on, choosing the
/// most likely segmentation (SentencePiece's unigram model).
struct SentencePieceTokenizer: Sendable {
    enum Failure: Error { case malformedModel }

    private var scores: [Float] = []
    private var ids: [String: Int] = [:]
    private var bytes: [UInt8: Int] = [:]
    private var unknown: Int?
    private var longest = 1
    private var unknownScore: Float = 0

    init(modelData: Data) throws {
        var reader = Reader(bytes: Array(modelData))
        var lowest: Float = 0
        while !reader.isAtEnd {
            let (field, value) = try reader.next()
            guard field == 1, case .bytes(let message) = value else { continue }
            var piece = "", score: Float = 0, kind = 1
            var inner = Reader(bytes: Array(message))
            while !inner.isAtEnd {
                switch try inner.next() {
                case (1, .bytes(let text)): piece = String(decoding: text, as: UTF8.self)
                case (2, .fixed32(let bits)): score = Float(bitPattern: bits)
                case (3, .varint(let raw)): kind = Int(raw)
                default: break
                }
            }
            let id = scores.count
            switch kind {
            case 1, 4: // Normal or user-defined
                ids[piece] = id
                longest = max(longest, piece.unicodeScalars.count)
                if kind == 4 { score = 0.1 * Float(piece.utf8.count - 1) } else { lowest = min(lowest, score) }
            case 2: unknown = unknown ?? id
            case 6: // A raw byte, written as <0xHH>
                if let byte = UInt8(piece.dropFirst(3).dropLast(), radix: 16) { bytes[byte] = id }
            default: break // Control and unused pieces never match input text.
            }
            scores.append(score)
        }
        guard !ids.isEmpty else { throw Failure.malformedModel }
        unknownScore = lowest - 10
    }

    func encode(_ text: String) -> [Int] {
        guard !text.isEmpty else { return [] }
        let scalars = Array(("\u{2581}" + text.replacingOccurrences(of: " ", with: "\u{2581}")).unicodeScalars)
        var best = [Float](repeating: -.infinity, count: scalars.count + 1)
        var from = [(id: Int?, start: Int)](repeating: (nil, 0), count: scalars.count + 1)
        best[0] = 0
        for start in scalars.indices {
            var candidate = ""
            var covered = false
            for end in start..<min(scalars.count, start + longest) {
                candidate.unicodeScalars.append(scalars[end])
                guard let id = ids[candidate] else { continue }
                covered = covered || end == start
                if best[start] + scores[id] > best[end + 1] {
                    best[end + 1] = best[start] + scores[id]
                    from[end + 1] = (id, start)
                }
            }
            // Step over a character the vocabulary lacks without losing the rest.
            if !covered, best[start] + unknownScore > best[start + 1] {
                best[start + 1] = best[start] + unknownScore
                from[start + 1] = (nil, start)
            }
        }

        var result: [Int] = []
        var end = scalars.count
        while end > 0 {
            let (id, start) = from[end]
            if let id {
                result.append(id)
            } else {
                let fallback = Array(String(scalars[start]).utf8).compactMap { bytes[$0] }
                if !fallback.isEmpty { result += fallback.reversed() }
                else if let unknown, result.last != unknown { result.append(unknown) }
            }
            end = start
        }
        return result.reversed()
    }

    /// Just enough protocol buffer decoding to read the vocabulary.
    private struct Reader {
        enum Value { case varint(UInt64), fixed32(UInt32), fixed64, bytes(ArraySlice<UInt8>) }
        let bytes: [UInt8]
        var offset = 0
        var isAtEnd: Bool { offset >= bytes.count }

        mutating func next() throws -> (Int, Value) {
            let tag = try varint()
            let field = Int(tag >> 3)
            switch tag & 7 {
            case 0: return (field, .varint(try varint()))
            case 1: _ = try take(8); return (field, .fixed64)
            case 2:
                guard let count = Int(exactly: try varint()) else { throw Failure.malformedModel }
                return (field, .bytes(try take(count)))
            case 5: return (field, .fixed32(try take(4).reversed().reduce(0) { $0 << 8 | UInt32($1) }))
            default: throw Failure.malformedModel
            }
        }

        private mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, count <= bytes.count - offset else { throw Failure.malformedModel }
            defer { offset += count }
            return bytes[offset..<offset + count]
        }

        private mutating func varint() throws -> UInt64 {
            var value: UInt64 = 0
            for shift in stride(from: UInt64(0), to: 64, by: 7) {
                guard offset < bytes.count else { throw Failure.malformedModel }
                let byte = bytes[offset]
                offset += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return value }
            }
            throw Failure.malformedModel
        }
    }
}
