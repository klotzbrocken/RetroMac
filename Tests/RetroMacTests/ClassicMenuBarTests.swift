import XCTest
@testable import RetroMac

final class ClassicMenuBarTests: XCTestCase {
    private func menu(_ slot: Int, _ title: String, x: CGFloat = 0) -> RealMenu {
        RealMenu(slot: slot, title: title, frame: CGRect(x: x, y: 0, width: 40, height: 24))
    }

    func testHelpMovesToTheRightWhenItIsTheLastTitle() {
        let menus = [menu(1, "Finder"), menu(2, "Ablage"), menu(3, "Hilfe")]
        let split = ClassicMenuBarController.split(menus, helpTitles: ["Help", "Hilfe"])
        XCTAssertEqual(split.titles.map(\.title), ["Finder", "Ablage"])
        XCTAssertEqual(split.help?.slot, 3)
    }

    func testAppWithoutHelpKeepsAllTitles() {
        let menus = [menu(1, "App"), menu(2, "Window")]
        let split = ClassicMenuBarController.split(menus, helpTitles: ["Help"])
        XCTAssertEqual(split.titles.count, 2)
        XCTAssertNil(split.help)
    }

    func testProfilesForTheClassicMacThemes() {
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.system6"), .system6)
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.system7-authentic"), .system7)
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.copland"), .copland)
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.macos9"), .macOS9)
        XCTAssertNil(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.rhapsody-dr2"))   // has its own bar
        XCTAssertTrue(ClassicMenuBarProfile.system7.movesHelpRight)
        XCTAssertFalse(ClassicMenuBarProfile.macOS9.movesHelpRight)   // Help is an ordinary title in Mac OS 9
        XCTAssertEqual(ClassicMenuBarProfile.system6.parts, [])
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.aqua-cheetah")?.parts, [.clock])   // no Spotlight before 10.4
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.mavericks")?.parts, [.clock, .spotlight])
        XCTAssertEqual(ClassicMenuBarProfile.tiger.parts, [.displays, .clock, .spotlight])
        XCTAssertFalse(ClassicMenuBarProfile.tiger.movesHelpRight)
    }
}
