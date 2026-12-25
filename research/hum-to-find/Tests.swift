import Foundation

@main enum Tests {
    static func main() {
        let line: [Float] = [62, 64, 69, 67, 65, 69, 70, 64, 60, 67, 62, 69, 65, 64, 62, 60]
        let other: [Float] = [60, 67, 63, 66, 64, 62, 63, 66, 68, 61, 58, 60, 61, 66, 59, 64]
        func sing(_ notes: [Float], _ length: Int = 4800) -> [Float] {
            var samples: [Float] = []
            for p in notes {
                let step = 2 * Float.pi * 440 * exp2((p-69)/12) / 16000
                for j in 0..<length { samples.append(0.3 * sin(Float(j) * step)) }
            }
            return samples
        }
        let a = Hum(samples: sing(line))!
        let b = Hum(samples: sing(other))!
        let bank = ["A":a, "B":b]
        precondition(Hum(samples: []) == nil)
        precondition(Hum(samples: Array(repeating: 0, count: 80000)) == nil)
        precondition(Hum(samples: sing([60,60,60,60,60,60,60,60])) == nil)
        precondition(Hum(samples: [Float.nan]+sing(line)) == nil)
        precondition(Hum(samples: Array(repeating: 0.2, count: 240001)) == nil)
        precondition(a.search([:]).suggestion == nil)
        precondition(a.search(["A":a]).suggestion == nil)
        precondition(a.search(["A":a,"alias":a]).suggestion == nil)
        precondition(a.search(bank).suggestion == "A")
        precondition(b.search(bank).suggestion == "B")
        let transposed = Hum(samples: sing(line.map { $0 + 5 }, 7200))!
        precondition(transposed.search(bank).suggestion == "A")
        let whistled = Hum(samples: sing(line.map { $0 + 20 }, 3840))!
        precondition(whistled.search(bank).ranked.first?.song == "A")
        let absent = Hum(samples: sing(Array(other.reversed())))!
        precondition(absent.search(bank).suggestion == nil)
        let short = Hum(samples: sing(Array(line[4...13])))!
        precondition(short.search(bank).ranked.first?.song == "A")
        print("14 checks passed")
    }
}
