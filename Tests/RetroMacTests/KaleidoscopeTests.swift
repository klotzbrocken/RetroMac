import XCTest
@testable import RetroMac

/// Lastenheft Kaleidoscope: the choice is kept per 9.2 theme, nothing else gets one, and the widgets
/// only wear a scheme while it is chosen for the active theme.
final class KaleidoscopeTests: XCTestCase {
    private let authentic = "com.retromac.apple.macos9-authentic"
    private let classic = "com.retromac.apple.macos9"

    override func tearDown() {
        for id in [authentic, classic, "com.retromac.apple.copland"] { UserDefaults.standard.removeObject(forKey: "kaleidoscope." + id) }
    }

    func testTheChoiceIsKeptPerTheme() {
        XCTAssertNil(Kaleidoscope.scheme(for: classic), "a fresh profile shows the theme's own Platinum")
        Kaleidoscope.choose(Kaleidoscope.denim, for: classic)
        XCTAssertEqual(Kaleidoscope.scheme(for: classic), Kaleidoscope.denim)
        XCTAssertNil(Kaleidoscope.scheme(for: authentic), "the other 9.2 theme keeps its own choice")
        Kaleidoscope.choose(nil, for: classic)
        XCTAssertNil(Kaleidoscope.scheme(for: classic))
    }

    func testOnlyTheTwoNinePointTwoThemesAndOnlyKnownSchemes() {
        UserDefaults.standard.set("denim", forKey: "kaleidoscope.com.retromac.apple.copland")
        XCTAssertNil(Kaleidoscope.scheme(for: "com.retromac.apple.copland"), "Copland shares the window style, not the release")
        UserDefaults.standard.set("no-longer-known", forKey: "kaleidoscope." + authentic)
        XCTAssertNil(Kaleidoscope.scheme(for: authentic), "an unknown scheme falls back to Platinum")
        XCTAssertNil(Kaleidoscope.scheme(for: nil))
    }

    func testWidgetsWearDenimOnlyWhileItIsChosen() {
        XCTAssertNil(Kaleidoscope.widgetJS, "no 9.2 theme active in the tests")
        XCTAssertFalse(Win98Scheme.widgetOverrideJS(key: "macos9").contains("#EDDBB8"))
        let css = Denim.css
        for part in [".m9-title", ".m9-plaque", ".m9-close", ".sb-thumb", "rm-blur"] { XCTAssertTrue(css.contains(part), part) }
    }

    func testDenimsPartsShip() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (name, px) in [("twill", 128), ("rivet", 40)] {
            let rep = try XCTUnwrap(NSImageRep(contentsOf: root.appendingPathComponent("Resources/Chrome/kaleidoscope/denim/\(name).png")), name)
            XCTAssertEqual(rep.pixelsWide, px, name)
        }
    }
}
