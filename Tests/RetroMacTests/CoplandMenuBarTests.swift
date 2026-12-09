import XCTest
@testable import RetroMac

final class CoplandMenuBarTests: XCTestCase {
    private func menu(_ slot: Int, _ title: String, x: CGFloat = 0) -> RealMenu {
        RealMenu(slot: slot, title: title, frame: CGRect(x: x, y: 0, width: 40, height: 24))
    }

    func testHelpMovesToTheRightWhenItIsTheLastTitle() {
        let menus = [menu(1, "Finder"), menu(2, "Ablage"), menu(3, "Hilfe")]
        let split = CoplandMenuBarController.split(menus, helpTitles: ["Help", "Hilfe"])
        XCTAssertEqual(split.titles.map(\.title), ["Finder", "Ablage"])
        XCTAssertEqual(split.help?.slot, 3)
    }

    func testAppWithoutHelpKeepsAllTitles() {
        let menus = [menu(1, "App"), menu(2, "Window")]
        let split = CoplandMenuBarController.split(menus, helpTitles: ["Help"])
        XCTAssertEqual(split.titles.count, 2)
        XCTAssertNil(split.help)
    }

    func testStatusItemsEdgeIsTheLeftmostItemInTheBar() {
        let items = [CGRect(x: 1333, y: 0, width: 22, height: 24), CGRect(x: 961, y: 4, width: 49, height: 24),
                     CGRect(x: 500, y: 900, width: 20, height: 20),    // not in the menu bar
                     CGRect(x: 2000, y: 0, width: 20, height: 24),     // another display
                     CGRect(x: 700, y: 0, width: 0, height: 24)]       // no size
        XCTAssertEqual(CoplandMenuBarController.extrasLeftEdge(items, screenWidth: 1470), 961)
        XCTAssertNil(CoplandMenuBarController.extrasLeftEdge([], screenWidth: 1470))
    }
}
