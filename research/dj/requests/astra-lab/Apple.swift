import Foundation
import FoundationModels

@main
struct Apple {
    static func main() async throws {
        guard SystemLanguageModel.default.isAvailable else { print("unavailable"); return }
        let song = Track(id:"Fast Car", uri:"ytm:track:Fast Car", title:"Fast Car", artist:"Tracy Chapman", album:"Tracy Chapman", durationSeconds:240, provider:.youtubeMusic, releaseYear:1988)
        let before = Track(id:"Nightcall", uri:"ytm:track:Nightcall", title:"Nightcall", artist:"Kavinsky", album:"OutRun", durationSeconds:240, provider:.youtubeMusic)
        let scene = FollowUp.Scene(playing:song, before:before, direction:nil)
        while let row = readLine() {
            let item = row.components(separatedBy: "|")
            let start = ContinuousClock.now
            let action: String
            do {
                let meaning = try await Understanding.of(Phrase.withoutName(item[2]), after: ConversationHistory(), in:scene)
                action = switch meaning.kind {
                case .play, .queue: "music"
                case .answer, .other(.name), .other(.nameNext): "info"
                case .pause: "pause"
                case .resume: "resume"
                default: "other"
                }
            } catch { 
                print("\(item[0])|error|\(start.duration(to: .now))")
                break
            }
            print("\(item[0])|\(action)|\(start.duration(to: .now))")
        }
    }
}
