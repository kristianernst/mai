import Foundation
import XCTest
@testable import Mai

final class EarProviderTests: XCTestCase {
    @MainActor
    func testOnlyPlaylistsNamedExactlyLikeTheStyleCount() async throws {
        defer { MockURLProtocol.handler = nil }
        MockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            XCTAssertEqual(query?.first { $0.name == "q" }?.value, "mai:playlist:hard rock")
            let json = """
            {"tracks":[
              {"id":"ear00000001","title":"A","artist":"Unknown 101","playlist_exact_count":2},
              {"id":"ear00000002","title":"B","artist":"Unknown 102","playlist_count":2,"playlist_exact_count":0},
              {"id":"ear00000003","title":"C","artist":"Unknown 103"}
            ]}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let provider = YouTubeMusicProvider(baseURLProvider: { "https://example.invalid" },
                                            tokenProvider: { "" }, audioDirector: AudioDirector(),
                                            session: MockURLProtocol.makeSession())
        let tracks = try await provider.searchPlaylists("hard rock", limit: 15)
        XCTAssertEqual(tracks.count, 3)
        let style = try XCTUnwrap(StyleBook.style(named: "hard rock"))
        for ear in [CatalogueEar.shared, RecordShop()] as [any SongEar] {
            XCTAssertNotNil(ear.fit(of: tracks[0], to: style))
            XCTAssertNil(ear.fit(of: tracks[1], to: style))
            XCTAssertNil(ear.fit(of: tracks[2], to: style))
        }
        XCTAssertEqual(CatalogueEar.shared.fitEvidence(of: tracks[0], to: style)?.sources, [.publicLists(2)])
    }
}
