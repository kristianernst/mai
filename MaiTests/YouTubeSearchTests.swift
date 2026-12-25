import Foundation
import XCTest
@testable import Mai

final class YouTubeSearchTests: XCTestCase {
    @MainActor
    func testSearchIsAvailableWithoutProbingAnUnconfiguredBridge() async {
        let settings = AppSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!, useKeychain: false)
        let api = YouTubeMusicProvider(baseURLProvider: { XCTFail("Opening search should not contact a bridge"); return "" },
                                       tokenProvider: { XCTFail("Search needs no token"); return "" },
                                       audioDirector: AudioDirector(), session: MockURLProtocol.makeSession())
        let account = BridgeAccount(api: api, settings: settings)
        await account.refresh()
        XCTAssertNil(account.answers)
        XCTAssertFalse(account.status.isReady)
        XCTAssertEqual(account.status.step, .page("Search or connect"))
    }

    func testBlankSearchHasNoDestination() {
        for blank in ["", " \t\n", "\u{00a0}"] {
            XCTAssertNil(YouTubeSearch.url(for: blank))
        }
    }

    func testOnlyTheTypedWordsReachTheSearchPage() throws {
        let url = try XCTUnwrap(YouTubeSearch.url(for: "  Björk + R&B #1\n"))
        XCTAssertEqual(url.absoluteString, "https://music.youtube.com/search?q=Bj%C3%B6rk%20%2B%20R%26B%20%231")
    }

    func testPastedTextCannotAddParametersOrAFragment() throws {
        let text = "東京 &q=second&v=123#chorus %2B"
        let url = try XCTUnwrap(YouTubeSearch.url(for: text))
        let link = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(link.queryItems, [URLQueryItem(name: "q", value: text)])
        XCTAssertNil(link.fragment)
    }
}
