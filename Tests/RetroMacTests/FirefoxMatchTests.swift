import AppKit
import XCTest
@testable import RetroMac

/// Lastenheft 59, stage B: what Firefox is told, who may listen, and that the three themes stay legible.
final class FirefoxMatchTests: XCTestCase {
    private let addon = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/FirefoxAddon")

    /// Every theme with a profile has it in the add-on, and only those themes have one.
    func testEveryProfileIsInTheAddon() throws {
        let themes = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: addon.appendingPathComponent("themes.json"))) as? [String: Any])
        let names = ["Snow Leopard", "Windows 95", "Windows 98", "Windows Me", "Windows NT 4.0", "Windows XP", "Windows Vista", "Windows 7"]
        XCTAssertEqual(Set(names.compactMap { FirefoxMatch.profile(forTheme: $0) }), Set(themes.keys))
        for other in ["Windows 2000", "Windows Longhorn 4051", "Mac OS X Tiger", "Mavericks", nil] { XCTAssertNil(FirefoxMatch.profile(forTheme: other)) }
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

    /// Text on the tab strip of an active window at 4.5:1 or more, below the gloss of the top rows
    /// and where tab titles sit (the left three quarters of a picture stretched across the strip):
    /// the frame colour under the theme's translucent picture, as Firefox lays them. Inactive
    /// windows are held to it only where the design allows: Maik's 95, NT 4.0, 98 and Me draw white
    /// on the grey of the era's inactive caption (about 4:1, less under Me's light right end).
    func testTabTextStaysLegible() throws {
        let themes = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: addon.appendingPathComponent("themes.json"))) as? [String: [String: Any]])
        for (name, theme) in themes {
            let colors = try XCTUnwrap(theme["colors"] as? [String: String])
            let text = try rgb(XCTUnwrap(colors["tab_background_text"]))
            let picture = try (theme["images"] as? [String: [String]])?["additional_backgrounds"]?.first.map { try overlay(addon.appendingPathComponent($0)) }
            let stretched = ((theme["properties"] as? [String: Any])?["additional_backgrounds_tiling"] as? [String])?.first == "no-repeat"
            for frameKey in ["frame", "frame_inactive"] where frameKey == "frame" || !["win95", "win98", "winme", "nt4"].contains(name) {
                let frame = try rgb(XCTUnwrap(colors[frameKey]))
                let pixels: [[Double]] = picture.map { p in p.indices.filter { $0 >= 4 }.flatMap { y -> [[Double]] in Array(p[y].prefix(stretched ? p[y].count * 3 / 4 : 1)) } } ?? [[0, 0, 0, 0]]
                for px in pixels {
                    let bg = (0..<3).map { frame[$0] * (1 - px[3]) + px[$0] * px[3] }
                    XCTAssertGreaterThanOrEqual(contrast(bg, text), 4.5, "\(name) \(frameKey)")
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

    /// The picture as rows of straight (not premultiplied) RGBA in 0…1, every eighth column, raw bytes.
    private func overlay(_ url: URL) throws -> [[[Double]]] {
        let rep = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: url)))
        XCTAssertEqual(rep.samplesPerPixel, 4)
        let data = try XCTUnwrap(rep.bitmapData)
        let premultiplied = !rep.bitmapFormat.contains(.alphaNonpremultiplied)
        return (0..<rep.pixelsHigh).map { y in
            stride(from: 0, to: rep.pixelsWide, by: 8).map { x in
                let p = data + y * rep.bytesPerRow + x * 4
                let a = Double(p[3]) / 255
                return (0..<3).map { premultiplied && a > 0 ? Double(p[$0]) / 255 / a : Double(p[$0]) / 255 } + [a]
            }
        }
    }
}
