import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// Chicago in System 6, Charcoal's free stand-in in Mac OS 9, Lucida Grande in Mac OS X: nowhere today's system
/// font. With RETROMAC_SNAPSHOT_DIR set a title bar, a menu, a desktop name, the widgets and the
/// Read Mes are drawn there.
final class MacFontsTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private static let fonts = ["Fonts/ClioSans97-RetroMac.otf", "Fonts/ChiKareGo2.ttf", "Themes/MacOS6-Classic.retromactheme/fonts/Chicago-12.ttf"].map(resources.appendingPathComponent)
    private var original: Method?, saved: IMP?
    private var out: URL? { ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) } }

    override func setUpWithError() throws {
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        for f in Self.fonts { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
    }
    override func tearDown() {
        if let original, let saved { method_setImplementation(original, saved) }
        for f in Self.fonts { CTFontManagerUnregisterFontsForURL(f as CFURL, .process, nil) }
        ThemeManager.shared.useForTesting(nil)
    }
    private func use(_ name: String) throws {
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/\(name).retromactheme"), isBuiltIn: true))
    }
    private func label(_ name: String = "Macintosh HD") throws -> DesktopIconView {
        DesktopIconView(entry: .init(name: name, icon: "", type: "drive"), image: NSImage(size: NSSize(width: 32, height: 32)), fullImage: nil,
                        iconSize: 32, isPixelated: false, labelStyle: ThemeManager.shared.activeTheme?.config.desktopLabel)
    }
    private func name(in v: DesktopIconView) -> String? { v.subviews.compactMap { ($0 as? NSTextField)?.font?.fontName }.first }

    func testEachMacWritesInItsOwnFace() throws {
        let charcoal = "ClioSans97-RetroMac"
        for (theme, face, desktop) in [("MacOS6-Classic", "ChiKareGo2", "ChiKareGo2"), ("MacOS9-Authentic", charcoal, charcoal), ("MacOS9-Classic", charcoal, charcoal),
                                       ("MacOSX-Cheetah", "LucidaGrande", "LucidaGrande"), ("MacOSX-Tiger", "LucidaGrande", "LucidaGrande"),
                                       ("MacOSX-SnowLeopard", "LucidaGrande", "LucidaGrande"), ("MacOSX-Aqua", "LucidaGrande", "LucidaGrande"),
                                       ("MacOSX-Mavericks", "LucidaGrande", "LucidaGrande"), ("MacOSX-Luna", "Tahoma", "Tahoma")] {
            try use(theme)
            XCTAssertEqual(RetroFonts.mac(12)?.fontName, face, theme)
            XCTAssertEqual(name(in: try label()), desktop, theme)
        }
        try use("MacOS6-Classic"); XCTAssertEqual(name(in: try label("Büro")), charcoal)   // ChiKareGo2 has no ü
        try use("MacOS9-Authentic"); XCTAssertEqual(PlatinumMenuController.font.fontName, charcoal)
        let letters = CTFontCopyCharacterSet(RetroFonts.charcoal(12)) as CharacterSet
        XCTAssertEqual("ÄÖÜäöüßéèêçñåøæœłžşğ„“‚‘»«·×€°".unicodeScalars.filter { !letters.contains($0) }.map(String.init), [])
        for other in ["MacOS7-Authentic", "MacOS8-Copland", "RhapsodyDR2"] {   // Chicago's menus stay
            try use(other); XCTAssertNil(RetroFonts.mac(12), other); XCTAssertEqual(PlatinumMenuController.font.fontName, "ChiKareGo2", other)
        }
        try use("WindowsXP"); XCTAssertNil(RetroFonts.mac(12))
    }

    private func page(_ path: String, _ size: NSSize, js: String? = nil) async throws -> WKWebView {
        let w = WKWebView(frame: NSRect(origin: .zero, size: size))
        let url = Self.resources.appendingPathComponent(path)
        w.loadFileURL(url, allowingReadAccessTo: js == nil ? Self.resources : url.deletingLastPathComponent())
        repeat { try await Task.sleep(nanoseconds: 100_000_000) } while w.isLoading
        if let js { _ = try await w.evaluateJavaScript(js + ";0") }
        return w
    }
    private func has(_ w: WKWebView, _ face: String) async throws -> Bool {
        try await w.callAsyncJavaScript("await document.fonts.load('16px '+f); return [...document.fonts].some(x=>x.family.replace(/\"/g,'')===f&&x.status==='loaded')",
                                        arguments: ["f": face], contentWorld: .page) as? Bool ?? false
    }
    private func shoot(_ w: WKWebView, _ name: String) async throws {
        guard let out else { return }
        let image = try await w.takeSnapshot(configuration: nil)
        try image.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }

    /// A widget page may read only its own folder, a Read Me the app's resources: both get the font.
    @MainActor func testPagesGetTheFont() async throws {
        for (theme, face) in [("MacOS6-Classic", "Chicago"), ("MacOS9-Authentic", "Charcoal"), ("MacOS9-Classic", "Charcoal"), ("MacOSX-Cheetah", nil), ("MacOSX-Tiger", nil), ("MacOSX-SnowLeopard", nil)] as [(String, String?)] {
            try use(theme)
            let key = RetroFrameTheme.widgetKey()
            for (widget, size) in [("Calculator/Calculator", NSSize(width: 260, height: 320)), ("Notepad/Notepad", NSSize(width: 420, height: 300)), ("Clock/Clock", NSSize(width: 220, height: 240)),
                                   ("AppFolder/AppFolder", NSSize(width: 520, height: 320)), ("CPUMonitor/CPUMonitor", NSSize(width: 360, height: 300)), ("TicTacToe/index", NSSize(width: 180, height: 220))] {
                let w = try await page("Widgets/\(widget).html", size, js: "window.setTheme&&setTheme('\(key)');" + RetroFrameTheme.widgetThemeJS(key) + Win98Scheme.widgetOverrideJS(key: key))
                if let face { let got = try await has(w, face); XCTAssertTrue(got, "\(theme) \(widget)") }
                _ = try await w.evaluateJavaScript("window.render&&!document.querySelector('.be-grid')&&render();0")
                if out != nil { try await Task.sleep(nanoseconds: 1_200_000_000) }   // the clock draws once a second
                try await shoot(w, "\(theme)-\(widget.prefix { $0 != "/" })")
            }
            for lang in ["", ".ja"] {
                let w = try await page("Themes/\(theme).retromactheme/readme\(lang).html", NSSize(width: 640, height: 700))
                if let face { let got = try await has(w, face); XCTAssertTrue(got, "\(theme) readme\(lang)") }
                try await shoot(w, "\(theme)-readme\(lang)")
            }
        }
    }

    func testSnapshots() throws {
        guard let out else { throw XCTSkip("RETROMAC_SNAPSHOT_DIR not set") }
        for theme in ["MacOS6-Classic", "MacOS9-Authentic", "MacOS9-Classic", "MacOSX-Cheetah", "MacOSX-Tiger"] {
            try use(theme)
            let v = try label(); v.frame = NSRect(x: 0, y: 0, width: 100, height: 80); v.layoutSubtreeIfNeeded()
            let bar = ClassicMenuBarView(frame: NSRect(x: 0, y: 0, width: 700, height: 24))
            for (view, n) in [(v, "label"), (bar, "menubar")] as [(NSView, String)] {
                for s in [1, 2] {
                    let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * s, pixelsHigh: Int(view.bounds.height) * s, bitsPerSample: 8,
                                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                    rep.size = view.bounds.size
                    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                    NSColor.fromHex("#4A7FC0").setFill(); view.bounds.fill()
                    NSGraphicsContext.restoreGraphicsState()
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(theme)-\(n)@\(s)x.png"))
                }
            }
        }
    }
}
