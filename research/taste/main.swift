import Foundation

let heldOut = CommandLine.arguments.contains("--held-out")
let stress = CommandLine.arguments.contains("--random-check")
let seeds = stress ? 212000..<213024 : heldOut ? 85100..<85228 : 6100..<6116
for history in stress ? [.random] : Listeners.History.allCases {
    for seed in seeds {
        let data = Listeners(seed: seed, history: history)
        #if INCUMBENT
        let examples = data.plays.map {
            LocalTasteModel.Example(track: $0.track, kind: $0.kind, discovery: $0.discovery, date: $0.date)
        }
        let model = LocalTasteModel.fit(examples, now: data.now)
        #else
        let global = CommandLine.arguments.contains("--global")
        let examples = data.plays.map {
            LocalTasteModel.Example(track: $0.track, kind: $0.kind, discovery: $0.discovery, date: $0.date,
                                    moment: global ? .init() : TasteMoment($0.context))
        }
        let model = LocalTasteModel.fit(examples, now: data.now, knowledge: data.library)
        #endif
        let ranked = data.rank(model)
        let neutral = data.rank(.init())
        print(history.rawValue, seed, data.score(ranked), data.score(neutral),
              data.relevant.contains(ranked.tracks[0].id) ? 1 : 0, ranked.discoveryTrackIDs.count,
              ranked.tracks == neutral.tracks ? 0 : 1)
    }
}
