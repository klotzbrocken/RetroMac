import XCTest
import WebKit
@testable import RetroMac

/// The colour choice of XP, Vista and 7: the palettes, what is stored per system, the fallback and
/// what is drawn. With RETROMAC_SNAPSHOT_DIR set the previews, bars and pages are written as PNGs.
@MainActor
final class WindowsAppearanceTests: XCTestCase {
    private let suite = "WindowsAppearanceTests"

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        WindowsAppearance.defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() {
        WindowsAppearance.forced = nil
        WindowsAppearance.defaults = .standard
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testPalettesInTheOriginalOrder() {
        XCTAssertEqual(WindowsAppearance.vistaColors.map(\.name), ["Default", "Graphite", "Blue", "Teal", "Red", "Orange", "Pink", "Frost"])
        XCTAssertEqual(WindowsAppearance.sevenColors.map(\.name), ["Sky", "Twilight", "Sea", "Leaf", "Lime", "Sun", "Pumpkin", "Ruby",
                                                                    "Fuchsia", "Blush", "Violet", "Lavender", "Taupe", "Chocolate", "Slate", "Frost"])
        for p in [WindowsAppearance.vistaColors, WindowsAppearance.sevenColors] { XCTAssertEqual(Set(p.map(\.id)).count, p.count) }
    }

    func testAnExistingInstallKeepsItsLookUntilAChoice() {
        for era in [WindowsAppearance.Era.xp, .vista, .seven] { XCTAssertNil(WindowsAppearance.chosen(era)) }
        XCTAssertTrue(WindowsAppearance.widgetJS("winxp").contains("textContent=``"), "no layer over the page's own look")
        WindowsAppearance.seedNewInstall()
        XCTAssertEqual(WindowsAppearance.chosen(.vista)?.colorName, "Default")
        XCTAssertEqual(WindowsAppearance.chosen(.seven)?.colorName, "Sky")
        XCTAssertEqual(WindowsAppearance.chosen(.xp)?.luna, .blue)
    }

    func testEachSystemKeepsItsOwnChoice() {
        var xp = WindowsAppearance(.xp); xp.luna = .silver
        var vista = WindowsAppearance(.vista); vista.pick(WindowsAppearance.vistaColors[1])
        var seven = WindowsAppearance(.seven); seven.pick(WindowsAppearance.sevenColors[7]); seven.intensity = 0.3; seven.transparency = false
        [xp, vista, seven].forEach(WindowsAppearance.save)
        WindowsAppearance.defaults = UserDefaults(suiteName: suite)!   // read again, as after a restart
        XCTAssertEqual(WindowsAppearance.chosen(.xp), xp)
        XCTAssertEqual(WindowsAppearance.chosen(.vista)?.colorName, "Graphite")
        XCTAssertEqual(WindowsAppearance.chosen(.seven)?.colorName, "Ruby")
        XCTAssertEqual(WindowsAppearance.chosen(.seven)?.intensity, 0.3)
        XCTAssertEqual(WindowsAppearance.chosen(.seven)?.transparency, false)
        WindowsAppearance.seedNewInstall()
        XCTAssertEqual(WindowsAppearance.chosen(.xp)?.luna, .silver, "a choice is never overwritten")
    }

    func testBasicRemembersTheGlassColourAndTheMixSurvives() {
        var a = WindowsAppearance(.seven)
        a.remix(.init(hue: 0.5, saturation: 0.25, brightness: 0.75)); a.basic = true
        WindowsAppearance.save(a)
        WindowsAppearance.defaults = UserDefaults(suiteName: suite)!
        var b = WindowsAppearance.chosen(.seven)!
        XCTAssertTrue(b.basic)
        b.basic = false
        XCTAssertEqual(b.colorName, "Custom")
        XCTAssertEqual(b.mix, .init(hue: 0.5, saturation: 0.25, brightness: 0.75))
    }

    func testBrokenValuesFallBackToTheErasDefault() {
        let unknown = WindowsAppearance(.vista, stored: ["color": "sky", "intensity": 0.9])   // a colour of 7's, not Vista's
        XCTAssertEqual(unknown.colorName, "Default")
        XCTAssertEqual(unknown.intensity, Double(0x45) / 255, accuracy: 0.001)
        let wild = WindowsAppearance(.seven, stored: ["color": "custom", "mix": [2.0, -1.0, 0.5], "intensity": 7.0, "basic": "yes"])
        XCTAssertEqual(wild.mix, .init(hue: 1, saturation: 0, brightness: 0.5))
        XCTAssertEqual(wild.intensity, 1)
        XCTAssertFalse(wild.basic)
        XCTAssertEqual(WindowsAppearance(.seven, stored: ["color": "custom"]).colorName, "Sky")
        XCTAssertEqual(WindowsAppearance(.xp, stored: ["scheme": "royale"]).luna, .blue)
        WindowsAppearance.defaults.set(["some.other.theme": ["basic": true], WindowsAppearance.Era.xp.rawValue: 3], forKey: WindowsAppearance.storageKey)
        XCTAssertNil(WindowsAppearance.chosen(.xp))
    }

    func testReduceTransparencyWinsWithoutTouchingTheChoice() {
        let a = WindowsAppearance(.seven)
        XCTAssertTrue(AeroLook(a, reduceTransparency: false).glass)
        let solid = AeroLook(a, reduceTransparency: true)
        XCTAssertFalse(solid.glass)
        XCTAssertEqual(solid.frame(active: true).alphaComponent, 1)
        var basic = a; basic.basic = true
        XCTAssertFalse(AeroLook(basic, reduceTransparency: false).glass)
        XCTAssertTrue(a.transparency)
    }

    // MARK: Pictures

    private var out: URL? { ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) } }
    private func write(_ rep: NSBitmapImageRep, _ name: String) throws {
        if let out { try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png")) }
    }
    private func rep(_ v: NSView) throws -> NSBitmapImageRep {
        let r = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
        v.cacheDisplay(in: v.bounds, to: r)
        return r
    }

    private var cases: [(String, WindowsAppearance)] {
        var out: [(String, WindowsAppearance)] = WindowsAppearance.Luna.allCases.map { var a = WindowsAppearance(.xp); a.luna = $0; return ("xp-\($0)", a) }
        for (era, ids) in [(WindowsAppearance.Era.vista, ["default", "graphite", "frost"]), (.seven, ["sky", "ruby", "frost"])] {
            for id in ids { var a = WindowsAppearance(era); a.pick(WindowsAppearance.colors(era).first { $0.id == id }!); out.append(("\(era)-\(id)", a)) }
            var solid = WindowsAppearance(era); solid.transparency = false; out.append(("\(era)-solid", solid))
            var basic = WindowsAppearance(era); basic.basic = true; out.append(("\(era)-basic", basic))
        }
        return out
    }

    func testThePreviewAndTheBarsFollowTheChoice() throws {
        var seen = Set<Data>()
        for (name, a) in cases {
            let p = try rep(WindowsAppearancePreview(a))
            XCTAssertTrue(seen.insert(try XCTUnwrap(p.tiffRepresentation)).inserted, "\(name) looks like another")
            try write(p, "preview-" + name)
            WindowsAppearance.forced = a
            for (front, zoomed) in [(true, false), (false, false), (true, true)] {
                let style: TitleBarOverlayController.Style = a.era == .xp ? .luna : .aero
                let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: 420, height: TitleBarOverlayController.stripHeight(style)))
                v.configure(style: style, title: "Untitled — TextEdit", icon: nil, isFront: front, lights: [:], deadZoneWidth: 0, zoomed: zoomed)
                try write(rep(v), "bar-\(name)-\(zoomed ? "max" : front ? "front" : "behind")")
            }
        }
    }

    /// Every page RetroMac dresses takes the layer, and its frame changes colour with it.
    func testThePagesTakeTheColours() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Widgets")
        for page in ["Explorer", "Notepad", "Calculator", "CPUMonitor", "AppFolder", "Clock", "Run", "TaskManager"] {
            let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 360))
            let url = root.appendingPathComponent("\(page)/\(page).html")
            w.loadFileURL(url, allowingReadAccessTo: root)
            for _ in 0..<100 where w.isLoading || w.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
            for (name, a) in cases where ["xp-blue", "xp-olive", "xp-silver", "seven-ruby", "seven-basic"].contains(name) {
                WindowsAppearance.forced = a
                let key = a.era == .xp ? "winxp" : "win7"
                _ = try? await w.evaluateJavaScript("window.setTheme && window.setTheme('\(page == "Run" ? "winxp" : key)');0")
                if page == "Explorer" { _ = try await w.evaluateJavaScript("document.body.classList.toggle('w7',\(key == "win7"));0") }
                _ = try await w.evaluateJavaScript(WindowsAppearance.widgetJS(key) + ";0")
                let css = try await w.evaluateJavaScript("document.getElementById('rm-appearance').textContent.length") as? Int ?? 0
                XCTAssertEqual(css > 0, name != "xp-blue", "\(page) \(name)")
                if out != nil, let img = try? await w.takeSnapshot(configuration: nil), let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t) {
                    try write(r, "page-\(page)-\(name)")
                }
            }
        }
    }
}
