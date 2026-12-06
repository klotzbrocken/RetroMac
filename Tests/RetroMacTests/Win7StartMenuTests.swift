import XCTest
@testable import RetroMac

/// Windows 7's Start menu (Lastenheft 38, W04).
final class Win7StartMenuTests: XCTestCase {
    func testPinsComeFirstThenTheProgramsUsedLastTenInAll() {
        let col = Win7StartMenu.leftColumn(pins: ["ie", "ie"], recent: ["paint", "ie", "editor", "paint"] + (1...20).map { "app\($0)" })
        XCTAssertEqual(col.pins, ["ie"])
        XCTAssertEqual(Array(col.frequent.prefix(2)), ["paint", "editor"], "a pinned or repeated program is listed once")
        XCTAssertEqual(col.pins.count + col.frequent.count, 10)
    }

    func testShutDownAndItsArrowAreTwoPlaces() {
        let (button, arrow) = Win7StartMenu.shutDownRects(button: NSRect(x: 256, y: 8, width: 90, height: 24))
        XCTAssertFalse(button.intersects(arrow), "the arrow only opens the options, the button shuts down")
        XCTAssertEqual(arrow.minX - button.maxX, 1, "two buttons side by side, as on 7")
        XCTAssertEqual(arrow.width, 22)
    }

    func testFoldersOpenInPlace() {
        typealias MI = StartMenuPanel.MenuItem
        let items = [MI(title: "Accessories", submenuItems: [MI(title: "Paint"), MI(title: "Notepad")]), MI(separator: true), MI(title: "Safari")]
        XCTAssertEqual(Win7StartMenu.flatten(items, expanded: []).map(\.item.title), ["Accessories", "Safari"])
        let open = Win7StartMenu.flatten(items, expanded: ["/Accessories"])
        XCTAssertEqual(open.map(\.item.title), ["Accessories", "Paint", "Notepad", "Safari"])
        XCTAssertEqual(open.map(\.depth), [0, 1, 1, 0])
    }
}
