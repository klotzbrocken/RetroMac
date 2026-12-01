import XCTest
@testable import RetroMac

/// Rhapsody's bar over another app: which of the app's real menu titles it draws, and where.
final class RhapsodyRealMenuTests: XCTestCase {
    private func item(_ slot: Int, _ title: String, x: CGFloat, w: CGFloat = 50, y: CGFloat = 0) -> RhapsodyRealMenu {
        RhapsodyRealMenu(slot: slot, title: title, frame: CGRect(x: x, y: y, width: w, height: 24))
    }

    func testDropsTheAppleAndUntitledAndKeepsTheRealX() {
        let raw = [item(0, "Apple", x: 10, w: 33), item(1, "Safari", x: 43, w: 61), item(2, "", x: 104, w: 0),
                   item(3, "Ablage", x: 104, w: 60)]
        let bar = RhapsodyRealMenu.onBar(raw, barWidth: 1512)
        XCTAssertEqual(bar.map(\.title), ["Safari", "Ablage"])
        XCTAssertEqual(bar.map(\.slot), [1, 3], "the slot presses the right real item")
        XCTAssertEqual(bar.map(\.frame.minX), [43, 104], "drawn where the real title is, so its menu drops under ours")
    }

    func testOnlyTitlesInTheMainDisplaysBar() {
        let raw = [item(0, "Apple", x: 10), item(1, "Mail", x: 43), item(2, "Window", x: 1500, w: 40),
                   item(3, "Help", x: 1600, y: -1080)]
        XCTAssertEqual(RhapsodyRealMenu.onBar(raw, barWidth: 1512).map(\.title), ["Mail"])
    }

    func testNoMenusLeavesTheBarEmpty() {
        XCTAssertTrue(RhapsodyRealMenu.onBar([item(0, "Apple", x: 10)], barWidth: 1512).isEmpty, "an empty list hands the Mac its bar back")
    }
}
