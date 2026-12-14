import XCTest
@testable import RetroMac

/// The Mac's Dock counts as out only on a screen and in the half along its edge (review of 14 December 2026).
final class MacDockVisibilityTests: XCTestCase {
    let primary = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let below = CGRect(x: 0, y: -1080, width: 1920, height: 1080)   // AppKit: under the primary
    let beside = CGRect(x: 1920, y: 0, width: 1920, height: 1080)

    func testBottomDockOutAndHidden() {
        XCTAssertTrue(CoreDockBridge.isOut(list: CGRect(x: 779, y: 1040, width: 362, height: 30), edge: "bottom", screens: [primary]))
        XCTAssertFalse(CoreDockBridge.isOut(list: CGRect(x: 779, y: 1080, width: 362, height: 30), edge: "bottom", screens: [primary]))
    }

    func testHiddenDockOnTheScreenBelowIsNotOut() {
        XCTAssertFalse(CoreDockBridge.isOut(list: CGRect(x: 779, y: 1080, width: 362, height: 30), edge: "bottom", screens: [primary, below]))
        XCTAssertTrue(CoreDockBridge.isOut(list: CGRect(x: 779, y: 1040, width: 362, height: 30), edge: "bottom", screens: [primary, below]))
    }

    func testSideDocks() {
        XCTAssertTrue(CoreDockBridge.isOut(list: CGRect(x: 4, y: 300, width: 40, height: 400), edge: "left", screens: [primary]))
        XCTAssertFalse(CoreDockBridge.isOut(list: CGRect(x: -40, y: 300, width: 40, height: 400), edge: "left", screens: [primary]))
        // Hidden past the primary's right edge, it lies on the left edge of the screen beside: not out.
        XCTAssertFalse(CoreDockBridge.isOut(list: CGRect(x: 1920, y: 300, width: 40, height: 400), edge: "right", screens: [primary, beside]))
        XCTAssertTrue(CoreDockBridge.isOut(list: CGRect(x: 3836, y: 300, width: 40, height: 400), edge: "right", screens: [primary, beside]))
    }
}
