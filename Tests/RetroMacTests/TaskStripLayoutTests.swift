import XCTest
@testable import RetroMac

/// Audit 30, "Fensterüberlauf": the Windows 98 acceptance example at Standard (u = 1.25).
final class TaskStripLayoutTests: XCTestCase {
    func testTwelveWindowsIn420GiveSevenAndOverflow() {
        let l = DockView.taskStripLayout(available: 420, count: 12, unit: 1.25)
        XCTAssertEqual(l.visible, 7)
        XCTAssertTrue(l.overflow)
        XCTAssertGreaterThanOrEqual(l.width, 50)   // the rest is shared among the seven
        XCTAssertLessThanOrEqual(7 * l.width + 7 * 3.75 + 27.5, 420.001)
    }

    func testThreshold() {
        let fits = DockView.taskStripLayout(available: 641.25, count: 12, unit: 1.25)
        XCTAssertEqual(fits.visible, 12)
        XCTAssertFalse(fits.overflow)
        XCTAssertEqual(fits.width, 50, accuracy: 0.001)
        let tight = DockView.taskStripLayout(available: 640, count: 12, unit: 1.25)
        XCTAssertTrue(tight.overflow)
        XCTAssertEqual(tight.visible, 11)
    }

    func testFewWindowsStopAtMaximumAndNoRoomListsAll() {
        let one = DockView.taskStripLayout(available: 800, count: 1, unit: 1)
        XCTAssertEqual(one.width, 160)
        XCTAssertFalse(one.overflow)
        let none = DockView.taskStripLayout(available: 60, count: 3, unit: 1)
        XCTAssertEqual(none.visible, 0)
        XCTAssertTrue(none.overflow)
    }

    func testOverflowTitles() {
        let t = DockView.overflowTitles([("Untitled", "TextEdit"), ("Untitled", "TextEdit"),
                                         ("Untitled", "Preview"), ("Mail", "Mail")])
        XCTAssertEqual(t, ["Untitled – TextEdit (1)", "Untitled – TextEdit (2)", "Untitled – Preview", "Mail"])
    }
}
