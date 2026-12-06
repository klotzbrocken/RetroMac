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
}
