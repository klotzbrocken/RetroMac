import XCTest
@testable import RetroMac

/// Lastenheft 64a W07: the free taskbar's menu per Windows, in the table's order.
final class TaskbarMenuTests: XCTestCase {
    private func lines(_ p: String, clock: Bool = false, tm: Bool = false) -> [String] {
        TaskbarMenu.rows(p, clock: clock, taskManager: tm).map { $0.map { TaskbarMenu.title($0, p, undoing: "Tile") } ?? "-" }
    }

    func testB95() {
        XCTAssertEqual(lines("Win95"), ["Cascade", "Tile Horizontally", "Tile Vertically", "Minimize All Windows", "-", "Undo Tile", "-", "Properties"])
    }

    func testB98AndClock() {
        XCTAssertEqual(lines("Win98SE", clock: true), ["Adjust Date/Time", "-", "Toolbars", "-", "Cascade Windows", "Tile Windows Horizontally",
                                                       "Tile Windows Vertically", "Minimize All Windows", "-", "Undo Tile", "-", "Properties"])
    }

    func testBXPAndB7() {
        XCTAssertEqual(lines("XP", tm: true), ["Toolbars", "-", "Cascade Windows", "Tile Windows Horizontally", "Tile Windows Vertically",
                                               "Show the Desktop", "-", "Undo Tile", "-", "Task Manager", "-", "Properties"])
        XCTAssertEqual(lines("Win7"), ["Toolbars", "-", "Cascade windows", "Show windows stacked", "Show windows side by side",
                                       "Show the desktop", "-", "Undo Tile", "-", "Properties"])
        XCTAssertEqual(TaskbarMenu.title(.showDesktop, "XP", desktopShown: true), "Show Open Windows")
        XCTAssertEqual(TaskbarMenu.title(.tileV, "Vista"), "Show Windows Side by Side")
    }

    func testStackFramesFillTheArea() {
        let area = NSRect(x: 0, y: 40, width: 1200, height: 760)
        let side = TaskbarMenu.stackFrames(count: 3, in: area, sideBySide: true)
        XCTAssertEqual(side.map(\.width).reduce(0, +), 1200)
        XCTAssertEqual(side[0].minX, 0); XCTAssertEqual(side[2].maxX, 1200)
        let stacked = TaskbarMenu.stackFrames(count: 2, in: area, sideBySide: false)
        XCTAssertEqual(stacked[0].maxY, 800); XCTAssertEqual(stacked[1].minY, 40)   // the first on top
    }
}
