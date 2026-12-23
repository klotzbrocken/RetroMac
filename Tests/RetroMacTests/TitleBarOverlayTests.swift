import XCTest
import AppKit
@testable import RetroMac

/// The pieces of the title-bar overlay that can be checked without a window: title bounds,
/// zoom bookkeeping, the plain/unified title bar threshold, and the lights geometry.
final class TitleBarOverlayTests: XCTestCase {

    func testOnlyTheOutlineErasDragAnOutline() {
        typealias C = TitleBarOverlayController
        XCTAssertTrue(C.dragsOutline(.platinum, themeID: nil, mode: "era"))
        XCTAssertTrue(C.dragsOutline(.win31, themeID: nil, mode: "era"))
        XCTAssertTrue(C.dragsOutline(.win98, themeID: "com.retromac.microsoft.windows95", mode: "era"))
        XCTAssertFalse(C.dragsOutline(.win98, themeID: "com.retromac.microsoft.windows98", mode: "era"))
        XCTAssertFalse(C.dragsOutline(.aqua, themeID: nil, mode: "era"))
        XCTAssertFalse(C.dragsOutline(.luna, themeID: nil, mode: "era"))
    }

    func testDragModeOverridesTheEra() {
        typealias C = TitleBarOverlayController
        XCTAssertTrue(C.dragsOutline(.luna, themeID: nil, mode: "outline"))
        XCTAssertTrue(C.dragsOutline(.aqua, themeID: nil, mode: "outline"))
        XCTAssertFalse(C.dragsOutline(.platinum, themeID: nil, mode: "live"))
        XCTAssertFalse(C.dragsOutline(.win98, themeID: "com.retromac.microsoft.windows95", mode: "live"))
    }

    /// The way back for windows moved down for their bar survives a restart, keyed by id.
    func testMovedWindowRecordsRoundTrip() throws {
        typealias R = TitleBarOverlayController.GeometryRecord
        let records: [String: R] = [
            "4711": R(before: CGRect(x: 10, y: 0, width: 800, height: 600), after: CGRect(x: 10, y: 52, width: 800, height: 600),
                      pid: 321, bundleID: "com.apple.TextEdit"),
            "nope": R(before: .zero, after: .zero, pid: 1, bundleID: ""),
        ]
        let decoded = TitleBarOverlayController.decodeGeometry(try JSONEncoder().encode(records))
        XCTAssertEqual(decoded.count, 1, "a key that is no window id is dropped")
        XCTAssertEqual(decoded[4711]?.after.minY, 52)
        XCTAssertEqual(decoded[4711]?.bundleID, "com.apple.TextEdit")
        XCTAssertTrue(TitleBarOverlayController.decodeGeometry(Data("garbage".utf8)).isEmpty)
    }

    /// The way-back record: written before the move, dropped only when nothing moved, and a
    /// put-back counts only when the window is where it was.
    func testWayBackRecordFollowsTheWindow() {
        typealias C = TitleBarOverlayController
        let before = CGRect(x: 10, y: 0, width: 800, height: 600)
        let moved = CGRect(x: 10, y: 52, width: 800, height: 600)
        XCTAssertEqual(C.recordAfterMove(hadRecord: false, before: before, now: before), .drop)
        XCTAssertEqual(C.recordAfterMove(hadRecord: false, before: before, now: nil), .drop)
        XCTAssertEqual(C.recordAfterMove(hadRecord: false, before: before, now: moved), .update(moved))
        XCTAssertEqual(C.recordAfterMove(hadRecord: true, before: before, now: before), .update(before))
        XCTAssertEqual(C.recordAfterMove(hadRecord: true, before: before, now: nil), .keep)
        XCTAssertTrue(C.restored(CGRect(x: 10.5, y: 0, width: 800, height: 600), to: before))
        XCTAssertFalse(C.restored(CGRect(x: 10, y: 52, width: 800, height: 600), to: before), "size taken, position refused")
        XCTAssertFalse(C.restored(nil, to: before))
    }

    /// Off the main thread, a burst of moves becomes one pass with the newest event per window.
    func testMoveEventsCoalesce() {
        _ = MoveCoalescer.take()
        XCTAssertTrue(MoveCoalescer.note(event: PrivateWindowAPI.EVENT_WINDOW_MOVE, wid: 1))
        XCTAssertFalse(MoveCoalescer.note(event: PrivateWindowAPI.EVENT_WINDOW_MOVE, wid: 1))
        XCTAssertFalse(MoveCoalescer.note(event: PrivateWindowAPI.EVENT_WINDOW_RESIZE, wid: 2))
        XCTAssertFalse(MoveCoalescer.note(event: PrivateWindowAPI.EVENT_WINDOW_MOVE, wid: 2))   // a resize is not downgraded
        let taken = Dictionary(uniqueKeysWithValues: MoveCoalescer.take())
        XCTAssertEqual(taken.count, 2)
        XCTAssertEqual(taken[2], PrivateWindowAPI.EVENT_WINDOW_RESIZE)
        XCTAssertTrue(MoveCoalescer.note(event: PrivateWindowAPI.EVENT_WINDOW_MOVE, wid: 1), "after the pass the next event schedules again")
        _ = MoveCoalescer.take()
    }

    /// SkyLight is linked weakly; on this macOS every function the borders and bars use is there.
    func testSkyLightFunctionsResolve() {
        XCTAssertTrue(WindowBorderController.skyLightAvailable)
    }

    func testPlatinumPlaqueNeverExceedsItsRoom() {
        let font = ChromeStyleFactory.macClassic().titleFont
        let long = "Bildschirmfoto 2026-09-15 um 13.39.42 — Kopie der Kopie der Kopie.png"
        XCTAssertGreaterThan(ClassicMacChrome.plaqueWidth(long, font: font, maxWidth: nil), 200)
        XCTAssertLessThanOrEqual(ClassicMacChrome.plaqueWidth(long, font: font, maxWidth: 120), 120)
        XCTAssertEqual(ClassicMacChrome.plaqueWidth("Hi", font: font, maxWidth: 120),
                       ClassicMacChrome.plaqueWidth("Hi", font: font, maxWidth: nil), "a short title is not touched")
    }

    func testZoomRestoreToleratesAnAppThatRefusedPartOfTheSize() {
        // The app was asked for 1920x1050 and gave 1200x1050 (a max width); that is now "zoomed".
        let reached = CGRect(x: 0, y: 30, width: 1200, height: 1050)
        XCTAssertTrue(TitleBarOverlayController.roughlySame(reached, reached.offsetBy(dx: 1, dy: -1)))
        XCTAssertFalse(TitleBarOverlayController.roughlySame(reached, CGRect(x: 0, y: 30, width: 1920, height: 1050)),
                       "the requested size is no measure of the zoomed state")
    }

    func testLightsPanelWrapsTheThreeLightsWithAir() {
        let offsets: [ChromeButtonKind: CGRect] = [
            .close: CGRect(x: 8, y: 8, width: 16, height: 16),
            .minimize: CGRect(x: 31, y: 8, width: 16, height: 16),
            .zoom: CGRect(x: 54, y: 8, width: 16, height: 16),
        ]
        let (frame, lights) = TitleBarOverlayController.lightsFrame(for: CGRect(x: 100, y: 100, width: 600, height: 400), offsets: offsets)
        XCTAssertEqual(lights.count, 3)
        for r in lights.values {
            XCTAssertEqual(r.width, TitleBarOverlayController.lightDiameter)
            XCTAssertTrue(NSRect(origin: .zero, size: frame.size).contains(r), "every orb lies inside the panel")
        }
        // The orb is centred on the real light (16 pt centre), so it covers it on every side.
        XCTAssertEqual(lights[.close]!.midX + frame.minX - 100, 16, accuracy: 0.01)
    }

    /// The bar sits above the window, so every bar style has the height of its era and the
    /// lights styles have none; every Windows and Mac chrome key resolves to a style.
    func testEveryWindowsAndMacChromeHasAStyle() {
        for key in ["macos6", "system7", "macos9", "macosx", "win31", "win98", "winxp", "win7"] {
            let style = TitleBarOverlayController.style(for: key)
            XCTAssertEqual(style?.isBar, true, "\(key) should be a bar")
            XCTAssertGreaterThan(TitleBarOverlayController.stripHeight(style!), 0)
        }
        for key in ["snowleopard"] {
            let style = TitleBarOverlayController.style(for: key)
            XCTAssertEqual(style?.isBar, false, "\(key) should be lights only")
            XCTAssertEqual(TitleBarOverlayController.stripHeight(style!), 0)
        }
        XCTAssertEqual(TitleBarOverlayController.style(for: "beos"), .beos)
        XCTAssertEqual(TitleBarOverlayController.style(for: "amiga"), .amiga)
        XCTAssertEqual(TitleBarOverlayController.stripHeight(.amiga), 31, "AmigaOS 4.1's bar, measured off the 2008 screenshots")
        XCTAssertNil(TitleBarOverlayController.style(for: "default"), "a chrome without a bar of its own runs none")
        // BeOS's tab is as wide as its title, never as wide as a wide window, never wider than a narrow one.
        let short = TitleBarOverlayController.beosTabWidth("Finder", max: 800)
        let long = TitleBarOverlayController.beosTabWidth("A much longer window title for the tab", max: 800)
        XCTAssertLessThan(short, long)
        XCTAssertLessThan(long, 800)
        XCTAssertEqual(TitleBarOverlayController.beosTabWidth("A much longer window title for the tab", max: 120), 120)
        XCTAssertEqual(TitleBarOverlayController.stripHeight(.platinum), 22, "Platinum's own height, nothing to cover any more")
        XCTAssertEqual(TitleBarOverlayController.stripHeight(.aqua), 23, "10.0's bar: edge, 21 pinstripes, the line under")
    }

    /// The Platinum bar stands a point out on each side, on the hairline macOS draws round
    /// the window, so its frame line is flush with the window as seen; other bars, and the
    /// Platinum bar with the window border on, are exactly as wide as the window.
    func testPlatinumBarOverhangsTheHairline() {
        let bounds = CGRect(x: 100, y: 200, width: 400, height: 300)   // Quartz, top-left origin
        let plain = TitleBarOverlayController.barFrame(for: bounds, style: .platinum, overhang: 0)
        let out = TitleBarOverlayController.barFrame(for: bounds, style: .platinum, overhang: 1)
        XCTAssertEqual(out.minX, plain.minX - 1)
        XCTAssertEqual(out.width, plain.width + 2)
        XCTAssertEqual(out.height, 22)
        XCTAssertEqual(out.minY, plain.minY)
        XCTAssertEqual(TitleBarOverlayController.platinumOverhang(for: .luna), 0)
        XCTAssertEqual(TitleBarOverlayController.platinumOverhang(for: .win98), 0)
        let saved = AppSettings.shared.themeWindowBorders
        defer { AppSettings.shared.themeWindowBorders = saved }
        AppSettings.shared.themeWindowBorders = false
        XCTAssertEqual(TitleBarOverlayController.platinumOverhang(for: .platinum), 1)
        AppSettings.shared.themeWindowBorders = true
        XCTAssertEqual(TitleBarOverlayController.platinumOverhang(for: .platinum), 0, "the border covers the hairline")
    }
}

final class TitleBarCornerTests: XCTestCase {
    /// The Luna/Aero clip rounds the two top corners (flipped view: y = 0 is the top) and
    /// keeps the bottom square and the full width — the earlier angle-based arc lost the
    /// bar's right end.
    func testTopCornersClipKeepsWidthAndBottom() {
        let b = NSRect(x: 0, y: 0, width: 300, height: 30)
        let p = TitleBarOverlayView.topCorners(b, radius: 8)
        XCTAssertEqual(p.bounds, b)
        XCTAssertFalse(p.contains(NSPoint(x: 0.5, y: 0.5)))       // top-left corner cut
        XCTAssertFalse(p.contains(NSPoint(x: 299.5, y: 0.5)))     // top-right corner cut
        XCTAssertTrue(p.contains(NSPoint(x: 8, y: 0.5)))          // top edge past the corner
        XCTAssertTrue(p.contains(NSPoint(x: 0.5, y: 29.5)))       // bottom-left square
        XCTAssertTrue(p.contains(NSPoint(x: 299.5, y: 29.5)))     // bottom-right square
        XCTAssertTrue(p.contains(NSPoint(x: 299.5, y: 15)))       // right end present
    }
}

final class TitleBarCornerKeyTests: XCTestCase {
    /// The global corner key is asked for under bars only (0.5 = square); the lights leave the
    /// system's rounding alone, because the key masks every window an app opens after reading
    /// it, and Webex's received video did not survive that.
    func testCornerKeyOnlyForBars() {
        for style in TitleBarOverlayController.Style.allCases {
            XCTAssertEqual(TitleBarOverlayController.cornerRadius(for: style), style.isBar ? 0.5 : nil, "\(style)")
        }
    }
}

final class TitleBarCacheTests: XCTestCase {
    /// Only a title that was actually fetched is refreshed when its window comes forward; a
    /// failure entry keeps its backoff, and a window never asked about needs nothing.
    func testTitleRefreshOnlyForFetchedTitles() {
        XCTAssertTrue(TitleBarOverlayController.refreshesTitle("Untitled.rtf"))
        XCTAssertFalse(TitleBarOverlayController.refreshesTitle(nil))
    }

    func testBarCornerRadiusPerStyle() {
        XCTAssertEqual(TitleBarOverlayController.barCornerRadius(for: .luna), 8)
        XCTAssertEqual(TitleBarOverlayController.barCornerRadius(for: .aero), 6)
        XCTAssertEqual(TitleBarOverlayController.barCornerRadius(for: .win98), 0)
        XCTAssertEqual(TitleBarOverlayController.barCornerRadius(for: .platinum), 0)
    }

    /// The glass mask for Aero: rounded at the top, square at the bottom, stretchable in width.
    func testAeroGlassMaskShape() {
        let m = TitleBarOverlayView.topCornersMask(radius: 6, height: 30)
        XCTAssertEqual(m.capInsets.top, 6); XCTAssertEqual(m.capInsets.bottom, 0)
        let rep = NSBitmapImageRep(data: m.tiffRepresentation!)!
        let w = rep.pixelsWide, h = rep.pixelsHigh
        XCTAssertLessThan(rep.colorAt(x: 0, y: 0)!.alphaComponent, 0.5)          // top-left cut (bitmap y = 0 is the top)
        XCTAssertGreaterThan(rep.colorAt(x: 0, y: h - 1)!.alphaComponent, 0.5)   // bottom-left square
        XCTAssertGreaterThan(rep.colorAt(x: w / 2, y: 0)!.alphaComponent, 0.5)   // top edge between the corners
    }

    /// Mac OS X 10.0's bar, as measured: three 13 pt gems 22 pt apart, the first centred
    /// 16.5 pt in and 10.5 pt down; the pill 8 pt in from the right; rounded top corners.
    func testAquaBarGeometry() {
        let bar = NSRect(x: 0, y: 0, width: 400, height: AquaChrome.barHeight)
        let lights = AquaChrome.lightRects(in: bar, flipped: true)
        XCTAssertEqual(lights.map(\.midX), [16.5, 38.5, 60.5])
        XCTAssertTrue(lights.allSatisfy { $0.width == 13 && $0.height == 13 && $0.midY == 10.5 })
        let pill = AquaChrome.pillRect(in: bar, flipped: true)
        XCTAssertEqual(pill.maxX, 392)
        XCTAssertEqual(pill.size, NSSize(width: 22, height: 10))
        // The same rows counted from the top in an unflipped view.
        let up = AquaChrome.lightRects(in: bar, flipped: false)
        XCTAssertEqual(up[0].maxY, bar.maxY - AquaChrome.lightTop)
        XCTAssertEqual(TitleBarOverlayController.barCornerRadius(for: .aqua), 6)
        XCTAssertEqual(TitleBarOverlayController.Style.aqua.doubleClickAction, .minimize, "10.0 minimised on a double-click")
    }
}

/// The band behind a still-rounded window takes the window's colour from a small photograph.
final class TitleBarCornerBandTests: XCTestCase {
    func testAverageColourOfASample() throws {
        let image = NSImage(size: NSSize(width: 40, height: 2), flipped: false) { r in
            NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 20, height: 2).fill()
            NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).setFill(); NSRect(x: 20, y: 0, width: 20, height: 2).fill()
            return true
        }
        let c = try XCTUnwrap(TitleBarOverlayController.averageColour(of: image)?.usingColorSpace(.sRGB))
        XCTAssertEqual(c.blueComponent, 1, accuracy: 0.02)
        XCTAssertEqual(c.redComponent, 0.5, accuracy: 0.1)
        XCTAssertEqual(c.alphaComponent, 1)
    }

    func testBandCoversTheTopOfTheWindow() {
        let band = TitleBarOverlayController.cornerFrame(for: CGRect(x: 100, y: 200, width: 640, height: 400))
        XCTAssertEqual(band.width, 640)
        XCTAssertEqual(band.height, TitleBarOverlayController.cornerBandHeight)
        XCTAssertEqual(band.minX, 100)
    }
}

/// The pill's hint and state go by which of the two titles the app's item shows (T01).
final class TitleBarPillTitleTests: XCTestCase {
    func testShowAndHideTitlesAreToldApart() {
        let t = TitleBarOverlayController.toolbarTitles
        XCTAssertTrue(t.show.contains("Show Toolbar"))
        XCTAssertTrue(t.hide.contains("Hide Toolbar"))
        XCTAssertTrue(t.show.isDisjoint(with: t.hide))
    }
}

/// Lastenheft 81, P1-01: a click on a button or a double click leaves no drag half begun, and
/// a drag starts only past 3 points, on the bar and on the patch over the real lights alike.
final class TitleBarPressTests: XCTestCase {
    private var pointer = NSPoint(x: 500, y: 500)

    private func event(_ type: NSEvent.EventType, at p: NSPoint, clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    private func bar(_ style: TitleBarOverlayController.Style) -> (TitleBarOverlayView, Log) {
        let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: 400, height: 22))
        v.configure(style: style, title: "Untitled", icon: nil, isFront: true, lights: [:], deadZoneWidth: 0, zoomed: false)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)   // lays the buttons out
        let log = Log()
        v.pointer = { [unowned self] in self.pointer }
        v.onPress = { log.press += 1 }; v.onDragEnd = { log.end += 1 }
        v.onDrag = { log.drags.append($0) }; v.onAction = { log.actions.append($0) }
        return (v, log)
    }
    final class Log { var press = 0, end = 0, drags: [NSPoint] = [], actions: [ChromeButtonKind] = [] }

    func testAButtonPreparesNoDrag() throws {
        let (v, log) = bar(.luna)
        let close = try XCTUnwrap(v.buttonRects.first { $0.0 == .close }?.1)
        let p = NSPoint(x: close.midX, y: close.midY)
        v.mouseDown(with: event(.leftMouseDown, at: p)); v.mouseUp(with: event(.leftMouseUp, at: p))
        XCTAssertEqual(log.actions, [.close]); XCTAssertEqual(log.press, 0); XCTAssertEqual(log.end, 0)
        // Pressed, dragged off and let go outside: no command and no drag.
        v.mouseDown(with: event(.leftMouseDown, at: p)); pointer.x -= 40
        v.mouseDragged(with: event(.leftMouseDragged, at: NSPoint(x: 10, y: 11)))
        v.mouseUp(with: event(.leftMouseUp, at: NSPoint(x: 10, y: 11)))
        XCTAssertEqual(log.actions, [.close]); XCTAssertEqual(log.press, 0); XCTAssertTrue(log.drags.isEmpty)
    }

    func testADoubleClickRunsOnceAndLeavesNoDrag() {
        let (v, log) = bar(.luna)
        let p = NSPoint(x: 200, y: 11)
        v.mouseDown(with: event(.leftMouseDown, at: p)); v.mouseUp(with: event(.leftMouseUp, at: p))
        XCTAssertEqual(log.press, 1); XCTAssertEqual(log.end, 1)   // a single click: begun and ended
        v.mouseDown(with: event(.leftMouseDown, at: p, clicks: 2)); v.mouseUp(with: event(.leftMouseUp, at: p, clicks: 2))
        XCTAssertEqual(log.actions, [.zoom]); XCTAssertEqual(log.press, 1); XCTAssertEqual(log.end, 1)
    }

    func testADragStartsAtThreePoints() {
        for (dx, dy, drags) in [(2.0, 2.0, false), (3.0, 0.0, true), (0.0, 3.0, true)] {
            let (v, log) = bar(.luna)
            let start = pointer
            v.mouseDown(with: event(.leftMouseDown, at: NSPoint(x: 200, y: 11)))
            pointer = NSPoint(x: start.x + dx, y: start.y + dy)
            v.mouseDragged(with: event(.leftMouseDragged, at: NSPoint(x: 200, y: 11)))
            v.mouseUp(with: event(.leftMouseUp, at: NSPoint(x: 200, y: 11)))
            XCTAssertEqual(!log.drags.isEmpty, drags, "\(dx),\(dy)"); XCTAssertEqual(log.end, 1)
            pointer = start
        }
        // The patch over the real lights keeps the same threshold.
        let patch = LightsPatchView(frame: NSRect(x: 0, y: 0, width: 60, height: 20))
        var moved = [NSPoint](), ended = 0
        patch.pointer = { [unowned self] in self.pointer }
        patch.onDrag = { moved.append($0) }; patch.onDragEnd = { ended += 1 }
        let start = pointer
        patch.mouseDown(with: event(.leftMouseDown, at: NSPoint(x: 10, y: 10)))
        pointer.x += 2; pointer.y += 2; patch.mouseDragged(with: event(.leftMouseDragged, at: .zero))
        XCTAssertTrue(moved.isEmpty)
        pointer.x += 1; patch.mouseDragged(with: event(.leftMouseDragged, at: .zero))
        XCTAssertEqual(moved, [NSPoint(x: 3, y: 2)])
        patch.mouseUp(with: event(.leftMouseUp, at: .zero)); XCTAssertEqual(ended, 1)
        pointer = start
    }
}

/// Lastenheft 81, P1-02: a patch shown over the real lights before lets the next click through
/// as soon as the lights' measurement is gone, and a late photograph cannot bring it back.
final class TitleBarPatchTests: XCTestCase {
    func testAPatchWithoutMeasurementLetsTheClickThrough() {
        typealias C = TitleBarOverlayController
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 22), styleMask: [.borderless], backing: .buffered, defer: true)
        let o = C.Overlay(panel: panel, view: TitleBarOverlayView(frame: .zero), bounds: CGRect(x: 0, y: 100, width: 400, height: 300), level: 0, pid: 1)
        let patch = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 60, height: 20), styleMask: [.borderless], backing: .buffered, defer: true)
        let view = LightsPatchView(frame: patch.contentLayoutRect)
        view.image = NSImage(size: NSSize(width: 1, height: 1))
        patch.ignoresMouseEvents = false; patch.alphaValue = 1
        o.patch = patch; o.patchView = view; o.patchSampledFront = true
        let generation = o.sampleGeneration
        // A window id nothing has measured: as after a failed measurement.
        C.shared.updatePatch(o, info: C.WindowInfo(id: 0xFFFF_FFF0, pid: 1, bounds: o.bounds, title: "", ownerName: ""), isFront: true)
        XCTAssertTrue(patch.ignoresMouseEvents); XCTAssertEqual(patch.alphaValue, 0)
        XCTAssertNil(view.image); XCTAssertNil(o.patchSampledFront)
        XCTAssertGreaterThan(o.sampleGeneration, generation)   // a photograph still on its way is not wanted
    }
}

/// Maik's acceptance of Lastenheft 81: a tab switch swaps the window, and the newcomer takes
/// over what the one before had only when it is the same app's window in the same frame, at once.
final class TitleBarHandoffTests: XCTestCase {
    func testOnlyATabOfTheSameWindowTakesOver() {
        typealias C = TitleBarOverlayController
        let t = Date()
        let h = C.Handoff(pid: 7, bounds: CGRect(x: 10, y: 50, width: 600, height: 500), offsets: [.close: .zero], disabled: nil, image: nil, at: t)
        func info(_ pid: pid_t, _ b: CGRect) -> C.WindowInfo { C.WindowInfo(id: 2, pid: pid, bounds: b, title: "", ownerName: "") }
        XCTAssertTrue(h.fits(info(7, h.bounds), now: t.addingTimeInterval(0.2)))
        XCTAssertFalse(h.fits(info(8, h.bounds), now: t), "another app")
        XCTAssertFalse(h.fits(info(7, h.bounds.offsetBy(dx: 30, dy: 0)), now: t), "another place")
        XCTAssertFalse(h.fits(info(7, CGRect(x: 10, y: 50, width: 600, height: 400)), now: t), "another size")
        XCTAssertFalse(h.fits(info(7, h.bounds), now: t.addingTimeInterval(2)), "too late: a new window, not a tab")
    }
}

/// The front window's cover stands a level higher only while nothing else lies over its lights:
/// it would show through that.
final class TitleBarLiftTests: XCTestCase {
    func testOnlyWithNothingOverTheLights() {
        typealias C = TitleBarOverlayController
        func w(_ id: CGWindowID, _ x: CGFloat) -> C.WindowInfo { C.WindowInfo(id: id, pid: 7, bounds: CGRect(x: x, y: 50, width: 600, height: 500), title: "", ownerName: "") }
        let cover = CGRect(x: 110, y: 60, width: 67, height: 21), over = CGRect(x: 100, y: 0, width: 300, height: 300)
        XCTAssertTrue(C.mayLift(1, cover: cover, windows: [w(1, 100), w(2, 90)], own: []), "the other one is behind")
        XCTAssertTrue(C.mayLift(1, cover: cover, windows: [w(2, 300), w(1, 100)], own: []), "in front, but beside the lights")
        XCTAssertFalse(C.mayLift(1, cover: cover, windows: [w(2, 90), w(1, 100)], own: []), "in front, over the lights")
        XCTAssertFalse(C.mayLift(1, cover: cover, windows: [w(1, 100)], own: [over]), "a window of RetroMac's")
        XCTAssertFalse(C.mayLift(3, cover: cover, windows: [w(1, 100)], own: []), "not on screen")
    }
}

/// Lastenheft 81, F02 and F04: no screen photograph while a window is on the move, and the
/// traffic lights measured in four Accessibility round trips, their enabled state included.
final class TitleBarCostTests: XCTestCase {
    override func tearDown() { TitleBarOverlayController.readAttributes = saved }
    private let saved = TitleBarOverlayController.readAttributes

    func testNoCaptureWhileTheMouseIsDown() {
        typealias C = TitleBarOverlayController
        XCTAssertTrue(C.capturesAllowed(dragging: false, buttons: 0))
        XCTAssertFalse(C.capturesAllowed(dragging: true, buttons: 0))
        XCTAssertFalse(C.capturesAllowed(dragging: false, buttons: 1))   // the window's own resize
    }

    func testLightsAreMeasuredInFourReads() throws {
        // Stand-ins only: creating an element asks no process anything.
        let window = AXUIElementCreateApplication(99_990)
        let buttons = (1...3).map { AXUIElementCreateApplication(99_990 + Int32($0)) }
        func point(_ x: CGFloat, _ y: CGFloat) -> CFTypeRef { var p = CGPoint(x: x, y: y); return AXValueCreate(.cgPoint, &p)! }
        func size(_ w: CGFloat) -> CFTypeRef { var s = CGSize(width: w, height: w); return AXValueCreate(.cgSize, &s)! }
        var reads = 0
        TitleBarOverlayController.readAttributes = { element, names in
            reads += 1
            if CFEqual(element, window) { return [point(100, 200)] + buttons.map { $0 as CFTypeRef } }
            let i = try! XCTUnwrap(buttons.firstIndex { CFEqual($0, element) })
            let values: [CFTypeRef?] = [point(100 + 8 + CGFloat(i) * 20, 206), size(14), (i != 2) as CFBoolean]
            return Array(values.prefix(names.count))
        }
        let plain = try XCTUnwrap(TitleBarOverlayController.measureLights(of: window, fallbackOrigin: .zero))
        XCTAssertEqual(reads, 4)
        XCTAssertEqual(plain.offsets[.close], CGRect(x: 8, y: 6, width: 14, height: 14))
        XCTAssertEqual(plain.offsets[.zoom], CGRect(x: 48, y: 6, width: 14, height: 14))
        XCTAssertTrue(plain.disabled.isEmpty)
        reads = 0
        let mavericks = try XCTUnwrap(TitleBarOverlayController.measureLights(of: window, fallbackOrigin: .zero, enabled: true))
        XCTAssertEqual(reads, 4)   // was 16: the enabled state comes with place and size
        XCTAssertEqual(mavericks.disabled, [.zoom])
    }
}
