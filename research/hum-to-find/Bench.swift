import Foundation

/// Binary pipe for fixtures only. Header: count, template ID (-1 for query),
/// format (0 for PCM, 1 for frames), reserved, then count little endian Float32.
@main enum Bench {
    static func main() {
        var bank: [String: Hum] = [:]
        while true {
            var header = [Int32](repeating: 0, count: 4)
            guard fread(&header, 4, 4, stdin) == 4 else { break }
            let count = Int(header[0])
            guard count > 0 && count <= 240000 else { break }
            var values = [Float](repeating: 0, count: count)
            guard fread(&values, 4, count, stdin) == count else { break }
            let start = DispatchTime.now().uptimeNanoseconds
            let hum = header[2] == 0 ? Hum(samples: values) : Hum(frames: values)
            if header[1] >= 0 { bank[String(header[1])] = hum }
            let hits = header[1] < 0 ? hum?.search(bank) : nil
            let guess = hits?.suggestion ?? "-"
            let elapsed = DispatchTime.now().uptimeNanoseconds-start
            let row = hits?.ranked.map { "\($0.song)=\($0.distance)" }.joined(separator:" ") ?? ""
            print(elapsed, hum != nil ? 1 : 0, guess, row)
            fflush(nil)
        }
    }
}
