import XCTest
@testable import RetroMac

/// The shared mirror of the front app's real menus: who counts as in front, and where GEM draws the titles.
final class RealMenuMirrorTests: XCTestCase {
    private func classify(_ front: pid_t?, ownKey: Bool = false, finder: Bool = false, finderWindow: Bool = false,
                          fullScreen: Bool = false) -> RealMenuMirror.Front {
        RealMenuMirror.classify(front: front, own: 1, ownDesktopKey: ownKey, isFinder: finder,
                                finderWindowInFront: finderWindow, fullScreen: fullScreen)
    }

    func testFrontClassification() {
        XCTAssertEqual(classify(nil), .desktop, "nothing in front: the desktop")
        XCTAssertEqual(classify(1, ownKey: true), .desktop, "RetroMac with a desktop window key")
        XCTAssertEqual(classify(1), .macBar, "RetroMac's other windows: the Mac's bar")
        XCTAssertEqual(classify(7, finder: true), .desktop, "the Finder without a window in front is the desktop")
        XCTAssertEqual(classify(7, finder: true, finderWindow: true), .app(7), "a Finder window gets the Finder's menus")
        XCTAssertEqual(classify(9), .app(9), "another app keeps the bar with its menus")
        XCTAssertEqual(classify(9, fullScreen: true), .macBar, "a full-screen Space gets the Mac's bar")
        XCTAssertEqual(classify(7, finder: true, fullScreen: true), .desktop, "the bare Finder stays the desktop")
    }

    func testTheMenusAreThoseOfTheAppWithTheMenuBar() {
        XCTAssertEqual(RealMenuMirror.menuPID(front: 9, owner: 9, own: 1), 9)
        XCTAssertEqual(RealMenuMirror.menuPID(front: 5, owner: 9, own: 1), 9, "an agent in front leaves the bar to the app before")
        XCTAssertEqual(RealMenuMirror.menuPID(front: 1, owner: 9, own: 1), 1, "RetroMac in front: its desktop, not the last app")
        XCTAssertEqual(RealMenuMirror.menuPID(front: 9, owner: nil, own: 1), 9)
        XCTAssertNil(RealMenuMirror.menuPID(front: nil, owner: 9, own: 1), "nothing in front: the desktop")
    }

    func testAnAppWithoutMenusIsAskedAgainAFewTimes() {
        var r = RealMenuMirror.Retry()
        XCTAssertEqual((0..<5).map { _ in r.delay(afterNoMenusOf: 9) }, [0.25, 0.5, 1, 2, nil])
        XCTAssertEqual(r.delay(afterNoMenusOf: 8), 0.25, "another app starts over")
        r.foundMenus()
        XCTAssertEqual(r.delay(afterNoMenusOf: 8), 0.25)
    }

    /// On this Mac, read only: whoever has the clock on this macOS, it is found and can be pressed.
    func testTheMacsClockIsFound() throws {
        try XCTSkipUnless(AXIsProcessTrusted(), "needs Accessibility")
        let clock = try XCTUnwrap(ClassicMenuBarView.hostClock())
        var names: CFArray?
        AXUIElementCopyActionNames(clock, &names)
        XCTAssertTrue((names as? [String] ?? []).contains(kAXPressAction))
    }

    private func menu(_ slot: Int, _ title: String, x: CGFloat, w: CGFloat) -> RealMenu {
        RealMenu(slot: slot, title: title, frame: CGRect(x: x, y: 0, width: w, height: 24))
    }

    func testGEMKeepsDeskLeftAndTheRealPlaces() {
        let menus = [menu(1, "Safari", x: 43, w: 61), menu(2, "File", x: 104, w: 36)]
        for scale: CGFloat in [1, 2] {
            let r = GEMMenuBarView.appRects(menus, scale: scale)
            XCTAssertEqual(r.count, 3, "Desk and the two titles")
            XCTAssertEqual(r[0].minX, 0, "Desk at the left")
            XCTAssertEqual(r[0].maxX, 43 / scale, "Desk ends where the app's first title begins: no overlap")
            XCTAssertEqual(r[1].minX, 43 / scale); XCTAssertEqual(r[1].width, 61 / scale)
            XCTAssertEqual(r[2].minX, 104 / scale, "each title where the real one is, so its menu drops under it")
        }
    }

    func testGEMDeskNeverWiderThanOnTheDesktop() {
        let r = GEMMenuBarView.appRects([menu(1, "Odd", x: 400, w: 30)], scale: 1)
        XCTAssertEqual(r[0].maxX, GEMMenuBarView.titleRect(0).maxX)
    }
}
