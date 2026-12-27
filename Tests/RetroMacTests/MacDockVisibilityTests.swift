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

    /// GitHub #20: the theme stays on and the Mac keeps its Dock, but never with nothing of the theme left.
    func testThemeCanKeepTheMacsDock() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Themes")
        func config(_ name: String) throws -> DockThemeConfig {
            try ThemeBundle(url: dir.appendingPathComponent(name + ".retromactheme"), isBuiltIn: true).config
        }
        for name in ["MacOSX-SnowLeopard", "WindowsXP"] {
            XCTAssertTrue(DockController.usesMacDock(wanted: true, dockOnly: false, config: try config(name)), name)
            XCTAssertFalse(DockController.usesMacDock(wanted: false, dockOnly: false, config: try config(name)), name)
            XCTAssertFalse(DockController.usesMacDock(wanted: true, dockOnly: true, config: try config(name)), name)
        }
        XCTAssertFalse(DockController.usesMacDock(wanted: true, dockOnly: false, config: try config("KDE1")), "its panel is the desktop")
        XCTAssertFalse(DockController.usesMacDock(wanted: true, dockOnly: false, config: nil))
    }

    func testSideDocks() {
        XCTAssertTrue(CoreDockBridge.isOut(list: CGRect(x: 4, y: 300, width: 40, height: 400), edge: "left", screens: [primary]))
        XCTAssertFalse(CoreDockBridge.isOut(list: CGRect(x: -40, y: 300, width: 40, height: 400), edge: "left", screens: [primary]))
        // Hidden past the primary's right edge, it lies on the left edge of the screen beside: not out.
        XCTAssertFalse(CoreDockBridge.isOut(list: CGRect(x: 1920, y: 300, width: 40, height: 400), edge: "right", screens: [primary, beside]))
        XCTAssertTrue(CoreDockBridge.isOut(list: CGRect(x: 3836, y: 300, width: 40, height: 400), edge: "right", screens: [primary, beside]))
    }
}
