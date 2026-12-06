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

    func testTooManyWindowsForReadableCardsBecomeAList() {
        // Lastenheft 41.2: 1366 points wide, 1340 of them for the box.
        XCTAssertTrue(SuperbarPreview.cardsFit(count: 2, maxWidth: 1340))
        XCTAssertFalse(SuperbarPreview.cardsFit(count: 14, maxWidth: 1340))
        let list = SuperbarPreview.listSize(count: 14, maxHeight: 300)
        XCTAssertLessThanOrEqual(list.height, 300, "the rest scrolls")
        XCTAssertEqual(SuperbarPreview.listSize(count: 3, maxHeight: 700).height, 16 + 3 * 26)
    }

    func testTheLightTakesTheIconsMainColour() {
        // Lastenheft 41.3: a folder that is mostly yellow with a blue mark lights warm yellow.
        let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { r in
            NSColor(srgbRed: 0.95, green: 0.78, blue: 0.25, alpha: 1).setFill(); r.fill()
            NSColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 32, height: 10).fill()
            return true
        }
        let c = TaskButtonView.lightColor(of: icon)
        XCTAssertEqual(c.hueComponent * 360, 44, accuracy: 10)
        XCTAssertEqual(c.brightnessComponent, 1, accuracy: 0.01)
        let blue = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { r in
            NSColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1).setFill(); r.fill(); return true
        }
        XCTAssertEqual(TaskButtonView.lightColor(of: blue).hueComponent * 360, 219, accuracy: 10)
    }

    func testTheStartMenusLastUsedProgramsAreAppsNewestFirst() {
        // Lastenheft 41.7: measured use (Spotlight's last-used date), no helpers inside apps, no doubles.
        let ids = Win7StartMenu.lastUsedApps()
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertLessThanOrEqual(ids.count, 20)
    }
}
