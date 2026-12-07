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

    func testTheRowsOfEachGeneration() {
        XCTAssertEqual(MacDockGeneration.early.rows(running: true), [.keepOrRemove, .showInFinder, .hide, .quit])
        XCTAssertEqual(MacDockGeneration.snowLeopard.rows(running: true), [.options, .showAllWindows, .hide, .quit])
        XCTAssertEqual(MacDockGeneration.lion.rows(running: false), [.options, .open])
    }
}
