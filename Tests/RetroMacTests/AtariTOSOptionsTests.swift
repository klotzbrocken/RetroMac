import XCTest
@testable import RetroMac

/// Atari TOS 4.04, the audit's P2 rows: widgets in GEM's furniture, the Options menu's two dialogs,
/// and GEM's mouse forms.
final class AtariTOSOptionsTests: XCTestCase {
    /// Widgets draw their Windows 98 furniture under GEM, and the GEM layer repaints it.
    func testWidgetsWearGEMFurniture() {
        XCTAssertEqual(RetroFrameTheme.widgetKey("gem"), "win98")
        XCTAssertEqual(RetroFrameTheme.widgetKey("cde"), "win98")
        XCTAssertEqual(RetroFrameTheme.widgetKey("macos6"), "macos6")
        let js = Win98Scheme.widgetOverrideJS(key: "gem")
        XCTAssertEqual(js, GEMWidgetChrome.js)
        XCTAssertTrue(js.contains("classList.add('theme-gem')"))
        XCTAssertTrue(GEMWidgetChrome.css.contains("#w98close"), "the close box")
        XCTAssertFalse(GEMWidgetChrome.css.contains("`"), "the CSS sits in a JS template literal")
        XCTAssertNotEqual(Win98Scheme.widgetOverrideJS(key: "macos6"), js)
        XCTAssertTrue(GEMWidgetChrome.svg(["#.", ".#"], ink: "black").contains("M0 0h1v1h-1zM1 1h1v1h-1z"))
    }

    func testOptionsMenuOffersTheTwoDialogs() {
        let titles = GEMMenus.items("Options").map(\.title)
        XCTAssertTrue(titles.contains("Desktop Configuration..."))
        XCTAssertTrue(titles.contains("Set Video..."))
    }

    /// The pop-up boxes sit beside their labels and above the buttons; a choice sticks.
    func testOptionsDialogLayout() {
        let v = GEMOptionsView(title: "SET VIDEO DISPLAY", rows: [.init(label: "Theme scale:", choices: ["TOS original", "50%"], value: 0)],
                               notes: ["The Mac's own resolution stays."])
        v.frame = NSRect(origin: .zero, size: GEMView.points(v.preferredSize))
        let box = v.boxRect(0)
        XCTAssertGreaterThanOrEqual(box.minX - 8 - GEMChrome.textWidth("Theme scale:"), 0)
        XCTAssertLessThanOrEqual(box.maxX + 2, v.bounds.width)
        XCTAssertLessThan(box.maxY, v.buttonRect(0).minY)
        XCTAssertFalse(v.buttonRect(0).intersects(v.buttonRect(1)))
        v.choose(0, 1)
        XCTAssertEqual(v.rows[0].value, 1)
    }

    /// EmuTOS's ARROW and HRGLASS forms: 16 × 16, hot spot at the tip and in the middle, drawn
    /// at the desktop's scale with whole pixels for every unit.
    func testCursorFormsAndHotSpots() throws {
        for f in [GEMCursors.arrow, GEMCursors.busy] {
            XCTAssertEqual(f.mask.count, 16); XCTAssertEqual(f.data.count, 16)
            for y in 0..<16 { XCTAssertEqual(f.data[y] & ~f.mask[y], 0, "row \(y): every black pixel lies on the white mask") }
        }
        XCTAssertEqual(GEMCursors.arrow.hot, .zero)
        XCTAssertEqual(GEMCursors.busy.hot, NSPoint(x: 8, y: 8))
        let before = GEMChrome.scale
        defer { GEMChrome.scale = before }
        for s: CGFloat in [1, 2] {
            GEMChrome.scale = s
            let c = GEMCursors.cursor(GEMCursors.busy)
            XCTAssertEqual(c.image.size, NSSize(width: 16 * s, height: 16 * s))
            XCTAssertEqual(c.hotSpot, NSPoint(x: 8 * s, y: 8 * s))
            let reps = c.image.representations.map(\.pixelsWide).sorted()
            XCTAssertEqual(reps, [Int(16 * s), Int(32 * s)], "1× and 2×")
        }
        let rep = try XCTUnwrap(GEMCursors.image(GEMCursors.arrow, scale: 1).representations.first as? NSBitmapImageRep)
        XCTAssertEqual(rep.colorAt(x: 0, y: 0)?.redComponent, 1, "the tip is the white mask")
        XCTAssertEqual(rep.colorAt(x: 1, y: 1)?.redComponent, 0, "black inside")
        XCTAssertEqual(rep.colorAt(x: 15, y: 0)?.alphaComponent, 0, "clear outside")
    }
}
