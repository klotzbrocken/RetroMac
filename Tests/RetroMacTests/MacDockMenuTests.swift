import XCTest
@testable import RetroMac

/// Audit 45 point 3: holding a tile and the tile's menu follow the Dock each theme stands for.
final class MacDockMenuTests: XCTestCase {
    func testEachMacThemeHasItsGeneration() {
        XCTAssertEqual(MacDockGeneration.of(themeID: "com.retromac.apple.aqua-cheetah"), .early)
        XCTAssertEqual(MacDockGeneration.of(themeID: "com.retromac.apple.tiger"), .early)
        XCTAssertEqual(MacDockGeneration.of(themeID: "com.retromac.apple.snow-leopard"), .snowLeopard)
        XCTAssertEqual(MacDockGeneration.of(themeID: "com.retromac.apple.mountain-lion"), .lion)
        XCTAssertEqual(MacDockGeneration.of(themeID: "com.retromac.apple.mavericks"), .lion)
        XCTAssertNil(MacDockGeneration.of(themeID: "com.retromac.microsoft.windows7"))
    }

    func testOnlySnowLeopardHoldsIntoExpose() {
        XCTAssertTrue(MacDockGeneration.snowLeopard.holdRunsExpose(appRunning: true))
        XCTAssertFalse(MacDockGeneration.snowLeopard.holdRunsExpose(appRunning: false), "an app not running has no windows to show")
        XCTAssertFalse(MacDockGeneration.lion.holdRunsExpose(appRunning: true), "Lion gave the hold back to the menu")
        XCTAssertFalse(MacDockGeneration.early.holdRunsExpose(appRunning: true))
    }

    /// Each Mac OS X Dock menu points down at its tile: inside the pointer is the menu, beside it
    /// below the box nothing. RETROMAC_SNAPSHOT_DIR keeps the pictures.
    func testDockMenusPointAtTheirTile() {
        let rows: [PlatinumMenuItem] = [.action("Untitled 3", icon: DockController.windowGlyph, ticked: true) {}, .separator(),
                                        .action("Show In Finder") {}, .action("Quit") {}]
        for look in [RetroMenuLook.aqua, .lion, .dock] {
            guard let rep = PlatinumMenuController.shared.snapshot(rows, look: look, hovered: 2, pointer: 40) else { return XCTFail("no picture") }
            let s = rep.size.height / CGFloat(rep.pixelsHigh), h = rep.size.height
            func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat { rep.colorAt(x: Int(x / s), y: Int(y / s))?.alphaComponent ?? 0 }
            XCTAssertGreaterThan(alpha(40, h - 6), 0.5, "\(look): the pointer")
            XCTAssertLessThan(alpha(10, h - 3), 0.1, "\(look): beside the pointer")
            if let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("dockmenu-\(look).png"))
            }
        }
    }

    func testTheRowsOfEachGeneration() {
        XCTAssertEqual(MacDockGeneration.early.rows(running: true), [.keepOrRemove, .openAtLogin, .showInFinder, .hide, .quit])
        XCTAssertEqual(MacDockGeneration.early.rows(running: false), [.keepOrRemove, .openAtLogin, .showInFinder, .open])
        XCTAssertEqual(MacDockGeneration.early.rows(running: true, tenZero: true), [.keepIfLoose, .showInFinder, .quit], "only what 10.0's pictures show")
        XCTAssertEqual(MacDockGeneration.snowLeopard.rows(running: true), [.options, .showAllWindows, .hide, .quit])
        XCTAssertEqual(MacDockGeneration.lion.rows(running: false), [.options, .open])
    }
}
