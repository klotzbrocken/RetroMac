import XCTest
@testable import RetroMac

/// Lastenheft 64a W02: the Alt+Tab panel's size off the two XP references, and the order.
final class CoolSwitchTests: XCTestCase {
    func testReferenceSizes() {
        let classic = CoolSwitchLayout(look: .classic, count: 21)
        XCTAssertEqual(classic.size, NSSize(width: 330, height: 193))
        XCTAssertEqual(classic.cell(1, firstRow: 0)?.minX, 58)   // the frame measured at x 58, y 19
        XCTAssertEqual(classic.cell(1, firstRow: 0)?.minY, 19)
        XCTAssertEqual(classic.titleBox.minY, 158)
        let luna = CoolSwitchLayout(look: .luna, count: 12)
        XCTAssertEqual(luna.columns, 6)
        XCTAssertEqual(luna.size, NSSize(width: 322, height: 160))
        XCTAssertEqual(luna.cell(7, firstRow: 0)?.minX, 78)   // second column, second row: the frame at x 79
    }

    func testScrollsByRows() {
        let l = CoolSwitchLayout(look: .classic, count: 30)
        XCTAssertEqual(l.rows, 3); XCTAssertEqual(l.columns, 7)
        XCTAssertEqual(l.firstRow(for: 21, current: 0), 1)   // the fourth row comes in, the selection stays visible
        XCTAssertNotNil(l.cell(21, firstRow: 1)); XCTAssertNil(l.cell(0, firstRow: 1))
        XCTAssertEqual(l.firstRow(for: 0, current: 2), 0)
    }

    func testOrderFrontToBackThenMinimized() {
        func e(_ wid: CGWindowID, _ min: Bool = false) -> MinimizedWindowTracker.Entry {
            var x = MinimizedWindowTracker.Entry(pid: 1, bundleID: "b", title: "\(wid)", window: AXUIElementCreateApplication(1))
            x.isMinimized = min; x.wid = wid
            return x
        }
        let o = CoolSwitch.ordered([e(1, true), e(2), e(3), e(4)], zOrder: [3, 2])
        XCTAssertEqual(o.map(\.title), ["3", "2", "4", "1"])
    }
}
