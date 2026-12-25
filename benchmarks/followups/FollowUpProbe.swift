import Foundation
import FoundationModels
enum MusicProviderKind: Sendable { case youtubeMusic, spotify }
struct Track: Equatable, Sendable { var id: String; var uri: String; var title: String; var artist: String; var album: String?; var durationSeconds: Double?; var provider: MusicProviderKind; var playerTitle: String { title } }
struct Turn: Codable { let said: String, played: String }
struct Case: Codable { let history: [Turn], playing: String, before: String, said: String, kind: String, has: [String], hasnt: [String] }
func track(_ s: String) -> Track { let s = s.replacingOccurrences(of: " is queued next", with: ""); let r = s.range(of: " by ", options: .backwards)!; return Track(id: s, uri: "", title: String(s[..<r.lowerBound]), artist: String(s[r.upperBound...]), album: nil, durationSeconds: nil, provider: .youtubeMusic) }
@main struct Main { static func main() async throws {
    let args = CommandLine.arguments
    let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
    var out: [[String: String]] = [], times: [Double] = [], byCode = 0
    for c in cases {
        var h = ConversationHistory(), direction: Direction?
        for t in c.history {
            if let f = FollowUp(t.said, after: h, in: .init(playing: h.last?.song, before: nil, direction: direction)), case .steer(let d, _) = f { direction = d }
            else if let s = Direction.understand(t.said) { direction = Direction(s) } else { direction = Direction(artist: track(t.played).artist) }
            h.begin(t.said); let d = direction
            h.note { $0.song = track(t.played); $0.isQueued = t.played.contains("queued"); $0.direction = d }
        }
        let scene = FollowUp.Scene(playing: track(c.playing), before: track(c.before), direction: direction)
        func put(_ f: FollowUp, _ by: String) {
            switch f {
            case .steer(let d, _): out.append(["kind": "play", "request": d.text, "by": by])
            case .request(let r): out.append(["kind": r.hasPrefix("queue") ? "queue" : "play", "request": r, "by": by])
            case .more(let a): out.append(["kind": "queue", "request": "queue more by \(a)", "by": by])
            case .replay: out.append(["kind": "repeatSong", "request": "", "by": by])
            case .undo: out.append(["kind": "undo", "request": "", "by": by])
            case .name: out.append(["kind": "nameEarlierSong", "request": "", "by": by])
            case .nameNext: out.append(["kind": "sayWhatIsNext", "request": "", "by": by])
            case .skip: out.append(["kind": "skip", "request": "", "by": by])
            case .thanks: out.append(["kind": "thanks", "request": "", "by": by])
            }
        }
        if let f = FollowUp(c.said, after: h, in: scene) { put(f, "code"); byCode += 1; continue }
        if let s = Direction.understand(c.said) { out.append(["kind": "play", "request": Direction(s).text, "by": "code"]); byCode += 1; continue }
        let start = ContinuousClock.now
        do {
            let u = try await Understanding.of(c.said, after: h, in: scene)
            switch u.kind {
            case .other(let f): put(f, "model")
            case .play: out.append(["kind": "play", "request": u.direction?.text ?? u.request, "by": "model", "artists": u.artists.joined(separator: ", ")])
            case .queue: out.append(["kind": "queue", "request": u.direction?.text ?? u.request, "by": "model", "artists": u.artists.joined(separator: ", ")])
            default: out.append(["kind": "\(u.kind)", "request": u.request, "by": "model"])
            }
        } catch { out.append(["kind": "error", "request": String("\(error)".prefix(160)), "by": "model"]) }
        let d = start.duration(to: .now); times.append(Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18)
    }
    try JSONEncoder().encode(out).write(to: URL(fileURLWithPath: args[2]))
    times.sort(); print("\(byCode) by code, \(times.count) by the model", times.isEmpty ? "" : String(format: "median %.2f s, p95 %.2f s", times[times.count/2], times[Int(Double(times.count) * 0.95)]))
} }
