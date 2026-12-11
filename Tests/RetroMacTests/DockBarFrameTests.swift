import XCTest
@testable import RetroMac

/// Windows keep clear of the shelf, not of the room the dock's window keeps for magnified icons:
/// a window dragged down a little in Mac OS X stayed where it was dropped (Maik, 2026-12-01).
final class DockBarFrameTests: XCTestCase {
    func testAquaDockIsOnlyItsShelf() {
        let screen = NSRect(x: 0, y: 0, width: 1470, height: 956)
        // The logged Mac OS X dock: a window 161 pt tall at the bottom, 100 pt of it magnification room.
        let bar = DockController.barFrame(window: NSRect(x: 10, y: 0, width: 1450, height: 161), screen: screen, mag: 100, ends: 40)
        XCTAssertEqual(bar, NSRect(x: 50, y: 0, width: 1370, height: 61))
        // A window whose bottom reaches 81 pt above the screen's bottom edge is clear of it now.
        let visible = CGRect(x: 0, y: 33, width: 1470, height: 923)                 // AX, y down
        let axBar = CGRect(x: bar.minX, y: screen.height - bar.maxY, width: bar.width, height: bar.height)
        XCTAssertNil(WorkArea.adjusted(frame: CGRect(x: 201, y: 280, width: 1024, height: 595), visible: visible, bar: axBar))
        // A taskbar without magnification is the whole window.
        XCTAssertEqual(DockController.barFrame(window: NSRect(x: 0, y: 0, width: 1470, height: 30), screen: screen, mag: 0, ends: 0),
                       NSRect(x: 0, y: 0, width: 1470, height: 30))
        // A dock on the left keeps its room on the right.
        XCTAssertEqual(DockController.barFrame(window: NSRect(x: 0, y: 100, width: 150, height: 700), screen: screen, mag: 90, ends: 0),
                       NSRect(x: 0, y: 100, width: 60, height: 700))
    }

    /// The green button's window (AppKit, y up) ends on the shelf, and beside a dock at the side it
    /// keeps its full height (GitHub #18).
    func testZoomedWindowReachesTheShelf() {
        let screen = NSRect(x: 0, y: 0, width: 1470, height: 956), visible = NSRect(x: 0, y: 0, width: 1470, height: 923)
        let bottom = DockController.barFrame(window: NSRect(x: 10, y: 0, width: 1450, height: 161), screen: screen, mag: 100, ends: 40)
        XCTAssertEqual(WorkArea.usable(visible: visible, bar: bottom), NSRect(x: 0, y: 61, width: 1470, height: 862))
        let left = DockController.barFrame(window: NSRect(x: 0, y: 100, width: 160, height: 756), screen: screen, mag: 100, ends: 0)
        XCTAssertEqual(WorkArea.usable(visible: visible, bar: left), NSRect(x: 60, y: 0, width: 1410, height: 923))
    }

    /// The 3D shelves listen only where drawn: the lower 55 %, the ends leaning in.
    func testThe3DShelfIsOnlyWhereItIsDrawn() {
        let bar = NSRect(x: 0, y: 0, width: 600, height: 80)
        for frosted in [false, true] {
            let shelf = DockView.shelfPath(bar, frosted: frosted)
            XCTAssertTrue(shelf.contains(NSPoint(x: 300, y: 10)), "the shelf's front")
            XCTAssertFalse(shelf.contains(NSPoint(x: 300, y: 60)), "above the shelf, between the icons")
            XCTAssertFalse(shelf.contains(NSPoint(x: 3, y: 40)), "beside the slanted left end")
            XCTAssertFalse(shelf.contains(NSPoint(x: 597, y: 40)), "beside the slanted right end")
        }
    }
}
