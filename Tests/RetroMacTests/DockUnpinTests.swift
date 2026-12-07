import XCTest
@testable import RetroMac

/// Audit 45, point 5: a pin dragged off a Mac OS X dock goes; 10.8 on, only after a moment off it.
final class DockUnpinTests: XCTestCase {
    func testOffDockStartsPastAThirdOfTheDocksDepth() {
        let dock = NSRect(x: 100, y: 0, width: 600, height: 90)
        XCTAssertFalse(DockItemView.isOffDock(NSPoint(x: 400, y: 110), dock: dock))
        XCTAssertTrue(DockItemView.isOffDock(NSPoint(x: 400, y: 200), dock: dock))
    }

    func testMountainLionWantsAHoldTheEarlyDockDoesNot() {
        XCTAssertTrue(DockItemView.removes(off: true, heldFor: 0.1, generation: .early))
        XCTAssertTrue(DockItemView.removes(off: true, heldFor: 0.1, generation: .snowLeopard))
        XCTAssertFalse(DockItemView.removes(off: true, heldFor: 0.1, generation: .lion))
        XCTAssertTrue(DockItemView.removes(off: true, heldFor: 0.7, generation: .lion))
        XCTAssertFalse(DockItemView.removes(off: false, heldFor: 5, generation: .early))
    }

    func testFinderAndTrashStay() {
        XCTAssertTrue(DockItemView.keptInDock.isSuperset(of: ["com.apple.finder", "__trash__"]))
    }
}
