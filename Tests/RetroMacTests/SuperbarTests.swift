import XCTest
@testable import RetroMac

/// Windows 7's Superbar (Lastenheft 38, W01): one place per program for its pin and its windows.
final class SuperbarTests: XCTestCase {
    private func run(_ pins: [String], _ windows: [String], previous: [String] = []) -> [(String, Bool, Int)] {
        Superbar.groups(pins: pins, items: windows, key: { $0 }, previous: previous).map { ($0.bundleID, $0.pinned, $0.items.count) }
    }

    func testAPinAndTwoWindowsAreOneButton() {
        let g = run(["ie", "explorer"], ["explorer", "explorer"])
        XCTAssertEqual(g.map(\.0), ["ie", "explorer"])
        XCTAssertEqual(g[1].2, 2)
        XCTAssertTrue(g[1].1)
    }

    func testThePinStaysAfterItsLastWindow() {
        XCTAssertEqual(run(["ie"], []).map(\.0), ["ie"])
        XCTAssertEqual(run(["ie"], []).first?.2, 0)
    }

    func testAnUnpinnedProgramGoesWithItsLastWindow() {
        let before = run(["ie"], ["word"]).map(\.0)
        XCTAssertEqual(before, ["ie", "word"])
        XCTAssertEqual(run(["ie"], [], previous: before).map(\.0), ["ie"])
    }

    func testASecondWindowKeepsTheProgramsPlace() {
        let first = run([], ["word", "excel"]).map(\.0)
        // Excel's window comes first in the window list now, and Word opens a second one.
        XCTAssertEqual(run([], ["excel", "word", "word"], previous: first).map(\.0), ["word", "excel"])
        // A newcomer goes to the end.
        XCTAssertEqual(run([], ["paint", "excel", "word"], previous: first).map(\.0), ["word", "excel", "paint"])
    }

    func testTheWindows7ThemePinsIEExplorerAndMediaPlayer() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Themes/Windows7.retromactheme")
        let config = try ThemeBundle(url: url, isBuiltIn: true).config
        XCTAssertTrue(config.isSuperbar)
        XCTAssertEqual(config.dock.apps, ["com.apple.Safari", "com.apple.finder", "com.apple.Music"])
    }

    func testThePreviewBoxIsMeasuredOnWindows7() {
        // 7-Explorer-Vorschau.png: two cards make a box of 451 x 168.
        let two = SuperbarPreview.panelSize(count: 2, pictures: true, maxWidth: 1340)
        XCTAssertEqual(two.size, NSSize(width: 451, height: 168))
        XCTAssertEqual(two.card, NSSize(width: 213, height: 149))
        XCTAssertEqual(SuperbarPreview.panelSize(count: 1, pictures: false, maxWidth: 1340).size.height, 49, "title rows alone")
        let many = SuperbarPreview.panelSize(count: 12, pictures: true, maxWidth: 1340)
        XCTAssertLessThanOrEqual(many.size.width, 1340, "the cards shrink before they leave the screen")
    }
}
