import Foundation

// Two development listeners. Four fresh seeds are drawn only after the engine is frozen.
struct Day {
    let evening: String?, daytime: String?
    let picks: [String] // daytime first, evening second
    let note: String?, forget: String?
    let visiting: Bool
}

struct Listener {
    let days: [Day]
    static let sounds = ["slow", "upbeat", "calm", "fun"]

    init(seed: UInt64) {
        var state = seed
        func rand(_ n: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state >> 32) % n
        }
        var pool = Self.sounds
        let first = pool.remove(at: rand(4)), second = pool.remove(at: rand(3))
        let third = pool.remove(at: rand(2)), fourth = pool[0]
        let shift = 17 + rand(10), stop = 41 + rand(8), resume = 53 + rand(8)
        let erase = 67 + rand(9), holiday = 31 + rand(5), guest = 8 + rand(4)
        let noise = 9 + rand(17)
        func pick(_ truth: String?) -> String {
            guard let truth, rand(100) >= noise else { return Self.sounds[rand(4)] }
            return truth
        }
        days = (1...90).map { day in
            let visiting = (guest...guest + 1).contains(day)
            let away = (holiday...holiday + 2).contains(day)
            let evening = day < shift ? first : day < stop ? third : day < resume ? nil : fourth
            let daytime = day < erase ? second : first
            let note = switch day {
            case 1, 2, 3, 73: "love"
            case 24, 55: "ban"
            default: nil as String?
            }
            return Day(evening: evening, daytime: daytime,
                       picks: visiting ? [fourth, fourth] : away ? [first, first] : [pick(daytime), pick(evening)],
                       note: note, forget: day == erase ? second : nil, visiting: visiting)
        }
    }
}
