import XCTest
@testable import Mai

final class StageLayoutTests: XCTestCase {
    func testCompactCoverAndNarrowWindowKeepOnePlayer() {
        for size in [CGSize(width: 382, height: 644), CGSize(width: 320, height: 745)] {
            let layout = StageLayout(size: size)
            XCTAssertEqual(layout.mode, .single)
            XCTAssertEqual(layout.secondary, size)
            XCTAssertTrue(layout.replacesArt)
        }
    }

    func testUnfoldingMovesControlsWhenTheDividerBecomesActive() {
        let size = CGSize(width: 867, height: 635)
        let flat = StageLayout(size: size)
        XCTAssertEqual(flat.mode, .spread)
        XCTAssertTrue(flat.controlsWithArt)

        // The status rail excludes 84 points on one side of the window.
        let fold = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        let book = StageLayout(size: size, division: fold)
        XCTAssertEqual(book.mode, .book)
        XCTAssertFalse(book.controlsWithArt)
        XCTAssertEqual(book.primary.width, fold.minX)
        XCTAssertEqual(book.primary.width + book.gap, fold.maxX)
        XCTAssertEqual(book.secondary.width, size.width - fold.maxX)
    }

    func testTabletopKeepsTheDeckBelowTheFold() {
        let size = CGSize(width: 669, height: 835)
        let fold = CGRect(x: 0, y: 373.5, width: 669, height: 40)
        let layout = StageLayout(size: size, division: fold)
        XCTAssertEqual(layout.mode, .tabletop)
        XCTAssertEqual(layout.primary.height, fold.minY)
        XCTAssertEqual(layout.secondary.height, size.height - fold.maxY)
        XCTAssertFalse(layout.controlsWithArt)
        XCTAssertTrue(layout.fitsLowerSidebar)
        let flat = StageLayout(size: size)
        XCTAssertEqual(flat.mode, .portrait)
        XCTAssertTrue(flat.stacked)
        XCTAssertTrue(flat.fitsLowerSidebar)
        XCTAssertEqual(flat.primary.height + flat.secondary.height, size.height)
        XCTAssertEqual(flat.secondary.width, size.width)
        XCTAssertFalse(StageLayout(size: CGSize(width: 520, height: 835), division: fold).fitsLowerSidebar)
    }

    func testSidebarCanCloseACompactPanelWithoutEmptyingTheExpandedPane() {
        let size = CGSize(width: 867, height: 635)
        let cover = StageLayout(size: CGSize(width: 382, height: 620))
        let book = StageLayout(size: size, division: CGRect(x: 455, y: 0, width: 40, height: 635))
        XCTAssertNil(cover.activePanel(nil))
        var selection = cover.selecting(.lyrics, from: nil)
        for layout in [StageLayout(size: size), book] {
            XCTAssertEqual(layout.activePanel(nil), .queue)
            XCTAssertEqual(layout.activePanel(selection), .lyrics)
            selection = layout.selecting(.lyrics, from: selection)
            XCTAssertEqual(selection, .lyrics)
        }
        selection = cover.selecting(.queue, from: selection)
        XCTAssertEqual(selection, .queue)
        XCTAssertNil(cover.selecting(.queue, from: selection))
    }

    func testVisualizerNeedsAnActiveHorizontalFoldAndLeavesExplicitPanelsIntact() {
        let size = CGSize(width: 669, height: 835)
        let fold = CGRect(x: 0, y: 374, width: size.width, height: 40)
        let tabletop = StageLayout(size: size, division: fold)
        let flat = StageLayout(size: size) {
            XCTFail("The flat layout should never load the visualizer")
            return true
        }
        let unsupported = StageLayout(size: size, division: fold) { false }
        XCTAssertFalse(unsupported.hasVisualizer)
        XCTAssertEqual(unsupported.activePanel(nil), .queue)
        XCTAssertTrue(tabletop.hasVisualizer)
        XCTAssertFalse(flat.hasVisualizer)
        XCTAssertFalse(StageLayout(size: CGSize(width: 669, height: 680), division: fold).hasVisualizer)
        XCTAssertFalse(StageLayout(size: size, division: CGRect(x: 300, y: 0, width: 40, height: 835)).hasVisualizer)
        XCTAssertNil(tabletop.activePanel(nil))
        var selection = tabletop.selecting(.queue, from: nil)
        XCTAssertEqual(tabletop.activePanel(selection), .queue)
        selection = tabletop.selecting(.lyrics, from: selection)
        XCTAssertEqual(flat.activePanel(selection), .lyrics)
        XCTAssertEqual(tabletop.activePanel(selection), .lyrics)
        selection = tabletop.selecting(.lyrics, from: selection)
        XCTAssertNil(tabletop.activePanel(selection))
        XCTAssertEqual(flat.activePanel(selection), .queue)
    }

    func testShortLandscapeAndKeyboardNeverAllocateAZeroWidthDetailPane() {
        let size = CGSize(width: 594, height: 432)
        let layout = StageLayout(size: size)
        XCTAssertEqual(layout.mode, .landscape)
        XCTAssertTrue(layout.replacesArt)
        XCTAssertGreaterThanOrEqual(layout.secondary.width, 290)
        let keyboard = StageLayout(size: CGSize(width: 669, height: 370),
                                   division: CGRect(x: 0, y: 373.5, width: 669, height: 40))
        XCTAssertEqual(keyboard.mode, .landscape)
        XCTAssertEqual(keyboard.secondary.height, 370)
        // With the keyboard up, what's left below the fold is no place for the controls.
        let sliver = StageLayout(size: CGSize(width: 669, height: 560), division: CGRect(x: 0, y: 373.5, width: 669, height: 40))
        XCTAssertNotEqual(sliver.mode, .tabletop)
        XCTAssertGreaterThanOrEqual(sliver.secondary.height, 240)
    }

    func testJujusWordsEndAboveTheHelplineAndStayInTheMiddleWhenTheyCan() {
        // Only the text field is below them: the middle of what's left.
        XCTAssertEqual(WordsPlace.top(of: 100, in: 636, room: 548), 230)
        // The card reaches up to 270 in the same pane.
        for words in stride(from: CGFloat(20), through: 270, by: 10) {
            let top = WordsPlace.top(of: words, in: 636, room: 270)
            XCTAssertGreaterThanOrEqual(top, 0, "\(words)")
            XCTAssertLessThanOrEqual(top + words, 270, "\(words)")
        }
        XCTAssertEqual(WordsPlace.top(of: 400, in: 636, room: 270), 0, "What doesn't fit scrolls from its first word")
    }

    func testFeaturedArtistIsOnlyShortenedWhenCreditedOnArtistLine() {
        let title = "Song (feat. Guest)"
        XCTAssertEqual(Track.fixture(id: "1", title: title, artist: "Band, Guest").playerTitle, "Song")
        XCTAssertEqual(Track.fixture(id: "2", title: title, artist: "Band").playerTitle, title)
        let remix = title + " (Remix)"
        XCTAssertEqual(Track.fixture(id: "3", title: remix, artist: "Band, Guest").playerTitle, remix)
    }
}
