import XCTest
@testable import RetroMac

final class WarpCenterTests: XCTestCase {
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
