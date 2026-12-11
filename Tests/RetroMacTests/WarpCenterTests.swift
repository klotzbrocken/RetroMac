import XCTest
@testable import RetroMac

final class WarpCenterTests: XCTestCase {
    /// Every mapped app has both drawings: 64 pixels for the Programs folder, 48 for the bar.
    func testEveryMappedAppHasBothDrawings() throws {
        let theme = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Themes/OS2-Warp.retromactheme")
        let config = try JSONDecoder().decode(DockThemeConfig.self, from: Data(contentsOf: theme.appendingPathComponent("theme.json")))
        for file in Set(config.iconMappings.values) {
            for (path, side) in [("icons/" + file, 64), ("icons/mini/" + file, 48)] {
                let rep = NSBitmapImageRep(data: try Data(contentsOf: theme.appendingPathComponent(path)))
                XCTAssertEqual(rep?.pixelsWide, side, path); XCTAssertEqual(rep?.pixelsHigh, side, path)
            }
        }
    }

    /// Every button picture is a full 14 by 14 pixels, and each widget button has its pressed one.
    func testTitleBarButtonsAreWhole() {
        for mark in [OS2Bar.hide, OS2Bar.restore, OS2Bar.maximize, OS2Bar.close] {
            XCTAssertEqual(mark.map(\.count), Array(repeating: 10, count: 10))
            for pressed in [false, true] {
                XCTAssertEqual(OS2Bar.button(mark, pressed: pressed).map(\.count), Array(repeating: 14, count: 14))
            }
        }
        for id in ["w98min", "w98max", "w98close"] { XCTAssertTrue(OS2WidgetChrome.css.contains("#\(id).is-press {")) }
    }

    /// The widgets' title bar is as high as the one over an app's window.
    func testWidgetsAndAppsShareTheTitleBarHeight() {
        XCTAssertEqual(OS2WidgetChrome.bar, "\(Int(TitleBarOverlayController.stripHeight(.os2)))px")
        XCTAssertTrue(OS2WidgetChrome.css.contains("height:27px!important; flex:0 0 27px"))
    }

    /// At 640 pixels the parts stand where they stand in the Warp 4 strip.
    func testTheReferenceStrip() {
        let r = WarpCenterLayout.rects(width: 640, trayCount: 6)
        XCTAssertEqual(r.warp.minX, 1); XCTAssertEqual(r.warp.maxX, 41)
        XCTAssertEqual([r.windowList, r.lockup, r.find, r.shutdown].map(\.minX), [42, 65, 88, 111])
        XCTAssertEqual(r.drive.minX, 134); XCTAssertEqual(r.drive.maxX, 311)
        XCTAssertEqual(r.switcher.minX, 312)
        XCTAssertEqual(r.trayItems.map(\.minX), [336, 359, 382, 405, 428, 451])
        XCTAssertEqual(r.tray.maxX, 525)
        XCTAssertEqual(r.info.minX, 526); XCTAssertEqual(r.clock.minX, 549); XCTAssertEqual(r.clock.maxX, 640)
    }

    /// 0, 2 and 12 objects on several widths: no two parts overlap, every tray object sits in the
    /// tray, and the clock and info button stay put whatever the tray holds.
    func testPartsAreDisjointAndTheStatusStays() {
        for width: CGFloat in [640, 683, 853, 1280] {
            let empty = WarpCenterLayout.rects(width: width, trayCount: 0)
            for count in [0, 2, 12] {
                let r = WarpCenterLayout.rects(width: width, trayCount: count)
                let fixed = r.parts.filter { $0.0 != .tray }.map(\.1)
                for i in fixed.indices { for j in fixed.indices where i < j { XCTAssertFalse(fixed[i].intersects(fixed[j]), "\(width) \(count) \(i) \(j)") } }
                for t in r.trayItems { XCTAssertTrue(r.tray.contains(t), "\(width) \(count)") }
                XCTAssertEqual(r.clock, empty.clock); XCTAssertEqual(r.info, empty.info)
            }
        }
        // Twelve objects at 640: eight fit, the rest go on the switcher's menu.
        XCTAssertEqual(WarpCenterLayout.rects(width: 640, trayCount: 12).trayItems.count, 8)
    }

    func testAPointFindsItsPart() {
        let r = WarpCenterLayout.rects(width: 640, trayCount: 2)
        XCTAssertEqual(r.part(at: NSPoint(x: 20, y: 10)), .warp)
        XCTAssertEqual(r.part(at: NSPoint(x: 360, y: 10)), .trayItem(1))
        XCTAssertEqual(r.part(at: NSPoint(x: 450, y: 10)), .tray)
        XCTAssertEqual(r.part(at: NSPoint(x: 600, y: 10)), .clock)
    }

    /// Under the Mac's menu bar or on the bottom edge, its menus towards the free area.
    func testTheBarStandsAtEitherEdge() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900), visible = NSRect(x: 0, y: 70, width: 1440, height: 806)
        let top = WarpCenterController.barFrame(screen: screen, visible: visible, top: true)
        let bottom = WarpCenterController.barFrame(screen: screen, visible: visible, top: false)
        XCTAssertEqual(top, NSRect(x: 0, y: 843, width: 1440, height: 33))
        XCTAssertEqual(bottom, NSRect(x: 0, y: 0, width: 1440, height: 33))
        XCTAssertEqual(WarpCenterView.menuTop(bar: top, height: 200, atTop: true), 843)
        XCTAssertEqual(WarpCenterView.menuTop(bar: bottom, height: 200, atTop: false), 233)
    }

    /// New installs get Warp 4's top edge; one from before keeps the bottom, and a choice stays.
    func testAnExistingInstallKeepsItsBarAtTheBottom() throws {
        let id = "com.retromac.ibm.os2warp4", key = "themeDockPositionOverride"
        func run(_ set: (UserDefaults) -> Void) throws -> String? {
            let d = try XCTUnwrap(UserDefaults(suiteName: "WarpCenterTests"))
            d.removePersistentDomain(forName: "WarpCenterTests")
            defer { d.removePersistentDomain(forName: "WarpCenterTests") }
            set(d)
            AppSettings.keepWarpCenterAtBottom(d)
            return (d.dictionary(forKey: key) as? [String: String])?[id]
        }
        XCTAssertNil(try run { _ in })
        XCTAssertEqual(try run { $0.set("x", forKey: "dockTheme") }, "bottom")
        XCTAssertEqual(try run { $0.set("x", forKey: "dockTheme"); $0.set([id: "top"], forKey: key) }, "top")
        XCTAssertNil(try run { $0.set("x", forKey: "dockTheme"); $0.set(true, forKey: "warpCenterPositionMigrated") })
    }

    /// Each tray keeps its own objects and order across a save and load.
    func testTraysKeepTheirObjects() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "WarpCenterTests"))
        d.removePersistentDomain(forName: "WarpCenterTests")
        var t = WarpTrays(trays: [["/Applications/A.app"]], current: 0)
        t.add(["/Applications/B.app", "/Applications/A.app"])
        t.addTray()
        t.add(["/Applications/C.app"])
        XCTAssertEqual(t.trays, [["/Applications/A.app", "/Applications/B.app"], ["/Applications/C.app"]])
        t.save(d)
        var back = WarpTrays.load(d)
        XCTAssertEqual(back, t)
        back.deleteTray()
        XCTAssertEqual(back.current, 0); XCTAssertEqual(back.shown, ["/Applications/A.app", "/Applications/B.app"])
        back.deleteTray()   // the last tray stays
        XCTAssertEqual(back.trays.count, 1)
        d.removePersistentDomain(forName: "WarpCenterTests")
    }
}
