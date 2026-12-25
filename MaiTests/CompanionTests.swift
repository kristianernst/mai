import UIKit
import XCTest
import simd
@testable import Mai

/// Juju on the stage, its record and what it looks like, as far as somebody sees it.
@MainActor
final class CompanionTests: XCTestCase {
    /// Lets Juju live for a while and hands out every picture of it, 60 a second.
    private func live(_ seconds: Double, still: Bool = false, _ frame: (Double, inout CompanionFrame) -> Void) -> [(scene: CompanionScene, dances: Bool)] {
        var rig = CompanionRig()
        return (0..<Int(seconds * 60)).map { i in
            let t = Double(i) / 60
            var f = CompanionFrame()
            (f.time, f.beat, f.track, f.genre) = (t, (t * 4.72).truncatingRemainder(dividingBy: 2 * .pi), 7, .rock)
            frame(t, &f)
            let scene = rig.step(f, look: CompanionLook(), still: still)
            return (scene, rig.choreography.figure != nil)
        }
    }
    private func showsEmblem(_ life: [(scene: CompanionScene, dances: Bool)]) -> Bool { life.contains { $0.scene.emblem.y > 0.5 } }

    // MARK: - The stage

    func testAnEmblemComesForAStyleSomebodyPickedAndOnlyThen() {
        XCTAssertTrue(showsEmblem(live(8) { t, f in (f.isPlaying, f.themeSelected) = (t > 1, true) }), "Picked, and then it plays")
        XCTAssertFalse(showsEmblem(live(8) { t, f in (f.isPlaying, f.themeSelected) = (t > 1, false) }), "Only the artist is known for it")
        XCTAssertFalse(showsEmblem(live(8) { _, f in (f.isPlaying, f.themeSelected) = (true, true) }), "Coming back to music that's already on isn't a new pick")
    }

    func testItDancesToMusicButNotWhenSomethingIsWrongOrMotionIsOff() {
        let music = live(120) { _, f in f.isPlaying = true }
        XCTAssertTrue(music.contains { $0.dances })
        XCTAssertFalse(live(120) { _, f in (f.isPlaying, f.isUneasy) = (true, true) }.contains { $0.dances })
        let still = live(120, still: true) { _, f in f.isPlaying = true }
        XCTAssertFalse(still.contains { $0.dances })
        XCTAssertTrue(still.allSatisfy { $0.scene.transform == still[0].scene.transform }, "Reduce Motion means a statue")
    }

    func testTheSameTrickCanBeAskedForTwice() {
        let motion = CompanionMotion()
        var pose = CompanionMotion.Pose(state: .playing), date = Date(timeIntervalSinceReferenceDate: 0)
        func wait(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { date += 1.0 / 60; motion.advance(to: date, pose: pose, sound: 0) } }
        wait(1)
        for asked in [1, 2] {
            (pose.trick, pose.trickStep) = (asked, .somersault)
            wait(0.5)
            XCTAssertTrue((0.05..<0.95).contains(motion.trick), "In the middle of number \(asked)")
            wait(4)
            XCTAssertEqual(motion.trick, 1, "Number \(asked) is over")
        }
    }

    func testStylesFindTheirDance() {
        let styles: [(style: String, said: String?, genre: CompanionGenre)] = [
            ("hip hop", "play some rap", .rap), ("hip hop", "play hip hop", .hipHop), ("hip hop", "no rap, play hip hop", .hipHop), ("hip hop", nil, .hipHop),
            ("trip hop", nil, .ambient), ("r&b", nil, .soul), ("drum and bass", nil, .electronic), ("Lo-Fi", nil, .ambient), ("bossa nova", nil, .jazz),
            ("indie rock", nil, .rock), ("indie", nil, .pop), ("polka", nil, .unmarked)
        ]
        for one in styles { XCTAssertEqual(CompanionGenre(style: one.style, request: one.said), one.genre, "\(one)") }
        XCTAssertEqual(CompanionGenre(style: nil, request: "rap"), .unmarked, "Without a style there's nothing to dance to")
    }

    func testNobodyGetsAMoveForABodyTheyDoNotHave() {
        for step in CompanionStep.allCases {
            XCTAssertFalse([.peck, .strut, .tailFeather, .hummingbird].contains(step.suited(bird: false)), "Stereo has no beak or tail: \(step)")
            XCTAssertFalse([.helicopter, .trumpet].contains(step.suited(bird: true)), "Chirp has no trunk: \(step)")
        }
    }

    // MARK: - What it says

    func testTheButtonsCallWhoTheyName() throws {
        let evening = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-23T18:30:00+01:00"))
        let card = Helpline(now: evening, region: "DK", zone: "Europe/Copenhagen").card(inDanish: false)
        XCTAssertEqual(card.phone, "70 201 201")
        XCTAssertEqual(card.call?.absoluteString, "tel:+4570201201")
        XCTAssertEqual(card.callEmergency?.absoluteString, "tel:112")
        let away = Helpline(now: evening, region: "US", zone: "America/New_York").card(inDanish: false)
        XCTAssertNil(away.call, "The Danish line is no help there")
        XCTAssertEqual(away.callEmergency?.absoluteString, "tel:911")
    }

    func testOnlyWhatChatGPTSaidIsCreditedToIt() {
        let account = ChatGPTAccount.fake(FakeOpenAI.start())
        XCTAssertNil(account.credit(for: "Okay, some jazz."))
        account.credit(.init(text: "Miles Davis made it in 1959.", sources: []))
        XCTAssertNotNil(account.credit(for: "Miles Davis made it in 1959. This is So What."))
        XCTAssertNil(account.credit(for: "Okay, some jazz."), "Juju's own words, after an answer from ChatGPT")
        XCTAssertNil(account.credit(for: nil))
    }

    // MARK: - The record

    /// Reads every disc the way the player does. One with a missing file, material or shader would stay a grey circle.
    func testEveryDiscOnTheShelfCanBeDrawn() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), shaders = Set(try XCTUnwrap(device.makeDefaultLibrary()).functionNames)
        for disc in PlayerCatalog.discs {
            let model = try PlayerPack(disc).upload(to: device)
            XCTAssertEqual(model.id, disc.id)
            XCTAssertFalse(model.meshes.isEmpty, disc.id)
            for mesh in model.meshes {
                let finish = try XCTUnwrap(model.info.finishes?[mesh.material], "\(disc.id): \(mesh.material)")
                XCTAssertTrue(shaders.contains("player" + finish.shader), "\(disc.id): \(finish.shader)")
            }
        }
    }

    func testADiscThatIsGoneShowsTheRecordAndKeepsItsPlace() {
        let look = PlayerLook(saved: Data(#"{"player":"plainsong","disc":"from-the-future"}"#.utf8))
        XCTAssertEqual(look.discItem.id, "long-player")
        XCTAssertEqual(look.disc, "from-the-future", "A newer version still finds what was chosen")
        XCTAssertEqual(PlayerLook(saved: Data(#"{"disc":"raked"}"#.utf8)).discItem.id, "raked", "What's missing doesn't take the rest along")
        XCTAssertEqual(PlayerLook(saved: Data("nonsense".utf8)).discItem.id, "long-player")
    }

    func testTheChosenDiscStaysReadyWhenNobodyShowsIt() async throws {
        let library = PlayerLibrary(), chosen = PlayerCatalog.discs[1], other = PlayerCatalog.discs[2]
        library.preload(chosen.id)
        await library.prepare([chosen, other])
        for disc in [chosen, other] { XCTAssertTrue(library.isReady(disc)); library.use(disc.id); library.leave(disc.id) }
        try await Task.sleep(for: .seconds(2.6))
        XCTAssertTrue(library.isReady(chosen))
        XCTAssertFalse(library.isReady(other), "What nobody shows gives its memory back")
    }

    // MARK: - The Home Screen

    func testEveryIconSomebodyCanChooseIsInTheApp() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let others = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        for icon in AppIcon.allCases {
            XCTAssertNotNil(UIImage(named: icon.preview), icon.name)
            if icon != .night { XCTAssertNotNil(others["Icon" + icon.name], icon.name) }
        }
        XCTAssertEqual(others.count, AppIcon.allCases.count - 1, "One that nobody can choose")
    }
}
