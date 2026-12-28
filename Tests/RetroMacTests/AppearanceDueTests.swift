import XCTest
@testable import RetroMac

/// What a pass over the theme still has to write and announce to every app (GitHub #21).
final class AppearanceDueTests: XCTestCase {

    private func due(_ accent: String?, _ style: String?, _ now: [String: String]) -> [Bool] {
        let r = AppearanceAdapter.due(accent: accent, style: style) { now[$0] }
        return [r.accent, r.style]
    }
    private let blue = ["AppleAccentColor": "4", "AppleAquaColorVariant": "1"]

    func testNothingIsDueOnceTheThemesLookIsThere() {
        XCTAssertEqual(due("blue", "light", blue), [false, false])
        XCTAssertEqual(due("Blue", "dark", blue.merging(["AppleInterfaceStyle": "Dark"]) { $1 }), [false, false])
        XCTAssertEqual(due(nil, nil, [:]), [false, false])
    }

    func testOnlyWhatDiffersIsDue() {
        XCTAssertEqual(due("blue", "light", [:]), [true, false])
        XCTAssertEqual(due("blue", "dark", blue), [false, true])
        XCTAssertEqual(due("blue", "light", blue.merging(["AppleInterfaceStyle": "Dark"]) { $1 }), [false, true])
        // Blue has no highlight of its own: one left over from another accent still has to go.
        XCTAssertEqual(due("blue", "light", blue.merging(["AppleHighlightColor": "1.0 0.8 0.7 Orange"]) { $1 }), [true, false])
    }

    func testAutoIsAlwaysDueAsTheEveningWouldChangeIt() {
        XCTAssertEqual(due("blue", "light", blue.merging(["AppleInterfaceStyleSwitchesAutomatically": "1"]) { $1 }), [false, true])
    }

    /// Remembered at night, given back by day: on Auto the Mac decides, not the remembered value.
    func testOnAutoTheMacDecidesWhatItGetsBack() {
        func given(auto: Bool, works: Bool = true) -> [String] {
            var did: [String] = []
            AppearanceAdapter.giveBack(dark: true, auto: auto, decideAgain: { did.append("mac"); return works },
                                       set: { did.append($0 ? "dark" : "light") })
            return did
        }
        XCTAssertEqual(given(auto: true), ["mac"])
        XCTAssertEqual(given(auto: false), ["dark"])
        XCTAssertEqual(given(auto: true, works: false), ["mac", "dark"], "without the Mac's own way, as before")
    }
}
