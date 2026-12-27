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
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: "com.retromac.apple.mavericks")?.parts, [.wifi, .volume, .battery, .clock, .spotlight, .notifications])
        XCTAssertEqual(ClassicMenuBarProfile.tiger.parts, [.wifi, .displays, .volume, .battery, .clock, .spotlight])
        XCTAssertFalse(ClassicMenuBarProfile.tiger.movesHelpRight)
    }

    func testStatusItemsFollowHardwareAndEra() {
        let desktop = MenuHardwareStatus(wifiPowered: nil, wifiSignal: 0, route: "en2", wifiInterface: nil,
                                         battery: nil, charging: false, volume: nil, muted: false)
        XCTAssertEqual(ClassicMenuBarProfile.tiger.visibleParts(for: desktop), [.displays, .clock, .spotlight])
        let laptop = MenuHardwareStatus(wifiPowered: false, wifiSignal: 0, route: nil, wifiInterface: "en0",
                                        battery: 0.53, charging: true, volume: 0.4, muted: true)
        XCTAssertEqual(laptop.wifiLabel, "Off")
        XCTAssertEqual(laptop.batteryLabel, "Battery — 53% (charging)")
        XCTAssertEqual(laptop.speakerGlyph, "speaker.slash.fill")
        XCTAssertEqual(laptop.wifiStrength, 0)
        XCTAssertEqual(ClassicMenuBarProfile.snowLeopard.visibleParts(for: laptop), [.wifi, .volume, .battery, .clock, .spotlight])
        XCTAssertEqual(ClassicMenuBarProfile.mountainLion.visibleParts(for: laptop), [.wifi, .battery, .volume, .clock, .spotlight, .notifications])
        XCTAssertEqual(ClassicMenuBarProfile.macOS9.visibleParts(for: laptop), [.clock, .appNamed])
        XCTAssertNotNil(laptop.aquaBattery(ink: .black).tiffRepresentation)
    }

    func testWirelessPrimaryRouteWithoutSignalReading() {
        let status = MenuHardwareStatus(wifiPowered: true, wifiSignal: 0, route: "en0", wifiInterface: "en0",
                                        battery: nil, charging: false, volume: 0.7, muted: false)
        XCTAssertTrue(status.wifiConnected)
        XCTAssertEqual(status.networkLabel, "Network — Wi-Fi")
        XCTAssertEqual(status.wifiLabel, "Connected")
    }

    func testStatusAssignmentOfEveryBundledDesktopTheme() throws {
        let themes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Themes")
        let bundles = try FileManager.default.contentsOfDirectory(at: themes, includingPropertiesForKeys: nil)
        for bundle in bundles where bundle.pathExtension == "retromactheme" {
            let manifest = try Data(contentsOf: bundle.appendingPathComponent("theme.json"))
            let theme = try JSONDecoder().decode(DockThemeConfig.self, from: manifest)
            if theme.family?.id == "apple" {
                if theme.id == "com.retromac.apple.rhapsody-dr2" { continue }
                XCTAssertNotNil(ClassicMenuBarProfile.forTheme(id: theme.id), bundle.lastPathComponent)
            } else if bundle.lastPathComponent.hasPrefix("Windows") {
                if theme.chrome?.style == "win31" { XCTAssertFalse(theme.hasClock) }
                else {
                    XCTAssertTrue(theme.hasClock, bundle.lastPathComponent)
                    XCTAssertTrue(["win98", "winxp", "win7", "xpaqua", "xpbeos"].contains(theme.chrome?.style ?? ""), bundle.lastPathComponent)
                }
            }
        }
    }

}
