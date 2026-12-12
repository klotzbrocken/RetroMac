import AppKit
import XCTest
@testable import RetroMac

/// Lastenheft 59, stage B: what Firefox is told, who may listen, and that the three themes stay legible.
final class FirefoxMatchTests: XCTestCase {
    private let addon = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/FirefoxAddon")

    func testOnlyThreeThemesHaveAProfile() {
        XCTAssertEqual(FirefoxMatch.profile(forTheme: "Snow Leopard"), "snowleopard")
        XCTAssertEqual(FirefoxMatch.profile(forTheme: "Windows XP"), "xp")
        XCTAssertEqual(FirefoxMatch.profile(forTheme: "Windows 7"), "win7")
        for other in ["Windows Vista", "Mac OS X Tiger", "Mavericks", nil] { XCTAssertNil(FirefoxMatch.profile(forTheme: other)) }
    }

    /// Firefox's framing: a 32-bit length, then the JSON with the profile, a version and the state.
    func testTheMessageCarriesProfileVersionAndStateOnly() throws {
        for (profile, active) in [("xp", true), ("", false)] {
            let data = FirefoxHost.message(profile: profile)
            let length = data.prefix(4).withUnsafeBytes { $0.load(as: UInt32.self) }
            XCTAssertEqual(Int(length), data.count - 4)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data.dropFirst(4)) as? [String: Any])
            XCTAssertEqual(Set(json.keys), ["version", "profile", "active"])
            XCTAssertEqual(json["active"] as? Bool, active)
            XCTAssertEqual(json["profile"] as? String, active ? profile : nil)
        }
    }

    func testTheHostOnlyTalksToRetroMacsAddon() throws {
        let manifest = FirefoxMatch.hostManifest(executable: "/Applications/RetroMac.app/Contents/MacOS/RetroMac")
        XCTAssertEqual(manifest["allowed_extensions"] as? [String], [FirefoxMatch.addonID])
        XCTAssertEqual(manifest["name"] as? String, FirefoxMatch.hostName)
        let addonManifest = try JSONSerialization.jsonObject(with: Data(contentsOf: addon.appendingPathComponent("manifest.json"))) as? [String: Any]
        let gecko = (addonManifest?["browser_specific_settings"] as? [String: Any])?["gecko"] as? [String: Any]
        XCTAssertEqual(gecko?["id"] as? String, FirefoxMatch.addonID)
        XCTAssertEqual(addonManifest?["optional_permissions"] as? [String], ["nativeMessaging"], "asked for only after a click")
        XCTAssertFalse(FirefoxHost.isLaunchedByFirefox)
    }

    func testFirefoxLosesTheBarOnlyWhileItMatches() {
        XCTAssertEqual(TitleBarOverlayController.excluded(["com.apple.Terminal"], matchFirefox: true), ["com.apple.Terminal", "org.mozilla.firefox"])
        XCTAssertEqual(TitleBarOverlayController.excluded(["com.apple.Terminal"], matchFirefox: false), ["com.apple.Terminal"])
        XCTAssertEqual(TitleBarOverlayController.excluded(["org.mozilla.firefox"], matchFirefox: false), ["org.mozilla.firefox"], "an exception of the user's own stays")
    }

    /// Text on the tab strip, active and inactive, at 4.5:1 or more below the gloss of the top rows
    /// (the frame colour under the theme's translucent picture, as Firefox lays them).
    func testTabTextStaysLegible() throws {
        let themes = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: addon.appendingPathComponent("themes.json"))) as? [String: [String: Any]])
        XCTAssertEqual(Set(themes.keys), ["snowleopard", "xp", "win7"])
        for (name, theme) in themes {
            let colors = try XCTUnwrap(theme["colors"] as? [String: String])
            let file = try XCTUnwrap((theme["images"] as? [String: [String]])?["additional_backgrounds"]?.first)
            let rows = try overlayRows(addon.appendingPathComponent(file))
            let text = try rgb(XCTUnwrap(colors["tab_background_text"]))
            for frameKey in ["frame", "frame_inactive"] {
                let frame = try rgb(XCTUnwrap(colors[frameKey]))
                for (y, px) in rows.enumerated() where y >= 4 {
                    let a = px[3]
                    let bg = (0..<3).map { frame[$0] * (1 - a) + px[$0] * a }
                    XCTAssertGreaterThanOrEqual(contrast(bg, text), 4.5, "\(name) \(frameKey) row \(y)")
                }
            }
            XCTAssertGreaterThanOrEqual(contrast(try rgb(XCTUnwrap(colors["tab_selected"])), try rgb(XCTUnwrap(colors["tab_text"]))), 4.5, name)
            XCTAssertGreaterThanOrEqual(contrast(try rgb(XCTUnwrap(colors["toolbar_field"])), try rgb(XCTUnwrap(colors["toolbar_field_text"]))), 4.5, name)
        }
    }

    private func rgb(_ hex: String) -> [Double] {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0
        return [Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255]
    }

    private func luminance(_ c: [Double]) -> Double {
        let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
    }

    private func contrast(_ a: [Double], _ b: [Double]) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The first column of the picture, straight (not premultiplied) RGBA in 0…1, raw bytes.
    private func overlayRows(_ url: URL) throws -> [[Double]] {
        let rep = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: url)))
        XCTAssertEqual(rep.samplesPerPixel, 4)
        let data = try XCTUnwrap(rep.bitmapData)
        return (0..<rep.pixelsHigh).map { y in
            let p = data + y * rep.bytesPerRow
            let a = Double(p[3]) / 255
            let premultiplied = !rep.bitmapFormat.contains(.alphaNonpremultiplied)
            return (0..<3).map { premultiplied && a > 0 ? Double(p[$0]) / 255 / a : Double(p[$0]) / 255 } + [a]
        }
    }
}
