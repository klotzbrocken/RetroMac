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
}
