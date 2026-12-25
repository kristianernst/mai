import Foundation
@main struct Bench {
    static func main() throws {
        let start = ContinuousClock.now
        guard let model = RequestHints(try Data(contentsOf: URL(fileURLWithPath:"hints.bin"),options:.mappedIfSafe)) else { return }
        var times: [Int] = []
        func micros(_ start: ContinuousClock.Instant) -> Int {
            let time = start.duration(to:.now).components
            return Int(time.seconds) * 1_000_000 + Int(time.attoseconds / 1_000_000_000_000)
        }
        let rows = try String(contentsOfFile:CommandLine.arguments[1], encoding:.utf8)
            .split(separator:"\n").map { $0.components(separatedBy:"|") }
        var sum = 0
        for pass in 0..<10 {
            for row in rows {
                let t = ContinuousClock.now
                let hint = model.hint(row[2])
                let us = micros(t)
                times.append(us)
                sum += hint?.label.rawValue ?? -1
                if pass == 0 { print("\(row[0])|\(hint.map { String(describing:$0.label) } ?? "none")|\(hint?.margin ?? 0)|\(hint?.score ?? 0)") }
            }
        }
        let cold = times[0]
        times.sort()
        let msg = "n=\(times.count), sum=\(sum), first=\(cold) μs, p50,p90,p99,max=\([50,90,99].map { times[times.count * $0 / 100] }) \(times.last!) μs, total=\(micros(start)) μs\n"
        FileHandle.standardError.write(Data(msg.utf8))
    }
}
