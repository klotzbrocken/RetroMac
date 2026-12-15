import XCTest
@testable import RetroMac

/// Lastenheft 69, section 13: the 23 deck designs are real themes, and each finds a picture for
/// every one of the deck's own symbols in the shipped theme bundles.
final class StreamDeckTests: XCTestCase {
    private let themes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Themes")

    func testDesignsAreTheShippedThemes() throws {
        XCTAssertEqual(StreamDeck.designs.count, 23)
        for d in StreamDeck.designs {
            let json = themes.appendingPathComponent("\(d.key).retromactheme/theme.json")
            let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any], d.key)
            XCTAssertEqual(manifest["id"] as? String, d.id, d.key)
        }
        XCTAssertEqual(Set(StreamDeck.designs.map(\.id)).count, 23)
        XCTAssertTrue(StreamDeck.defaultThemes.allSatisfy { id in StreamDeck.designs.contains { $0.id == id } })
    }

    func testEveryDesignHasEverySymbol() {
        for key in StreamDeck.designs.map(\.key) + ["neutral"] {
            for symbol in StreamDeck.symbols {
                XCTAssertNotNil(StreamDeck.symbolURL(design: key, symbol: symbol, in: themes), "\(key) \(symbol)")
            }
        }
        // A Mac design's Crash is 9.2's stop sign, a Windows one's its own or Windows 95's.
        XCTAssertEqual(StreamDeck.symbolURL(design: "MacOSX-Tiger", symbol: "defrag", in: themes)?.lastPathComponent, "alert-stop.png")
        XCTAssertEqual(StreamDeck.symbolURL(design: "Windows30", symbol: "defrag", in: themes)?.path.contains("Windows95.retromactheme"), true)
    }

    func testLayoutKeepsSixAppsAndFourThemes() {
        let d = UserDefaults.standard
        let saved = ["deckApps", "deckThemes", "deckLayoutVersion"].map { ($0, d.object(forKey: $0)) }
        defer { for (k, v) in saved { v == nil ? d.removeObject(forKey: k) : d.set(v, forKey: k) } }
        d.removeObject(forKey: "deckApps"); d.removeObject(forKey: "deckThemes"); d.removeObject(forKey: "deckLayoutVersion")
        XCTAssertEqual(StreamDeck.layout, .init(apps: StreamDeck.defaultApps, themes: StreamDeck.defaultThemes, version: 1))
        StreamDeck.layout = .init(apps: ["a", "b", "c", "d", "e", "f"], themes: ["1", "2", "3", "4"], version: 2)
        XCTAssertEqual(StreamDeck.layout.version, 2)
        d.set(["a"], forKey: "deckApps")   // a broken list falls back to the defaults, never fewer keys
        XCTAssertEqual(StreamDeck.layout.apps, StreamDeck.defaultApps)
    }
}
