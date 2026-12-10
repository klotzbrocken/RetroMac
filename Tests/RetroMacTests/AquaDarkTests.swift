import XCTest
import WebKit
import SwiftUI
@testable import RetroMac

/// Dark Aqua for Cheetah, Snow Leopard and Mavericks (document 52, dark mode): the choice per theme,
/// contrast, opaque materials, and that Tiger and Mountain Lion stay as they are. With
/// RETROMAC_SNAPSHOT_DIR set every surface is written as PNGs at 1x and 2x.
@MainActor
final class AquaDarkTests: XCTestCase {
    private let suite = "AquaDarkTests"
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static func bundle(_ dir: String) throws -> ThemeBundle {
        try ThemeBundle(url: root.appendingPathComponent("Resources/Themes/\(dir).retromactheme"), isBuiltIn: true)
    }
    private let dirs: [AquaDark.Theme: String] = [.cheetah: "MacOSX-Cheetah", .snowLeopard: "MacOSX-SnowLeopard", .mavericks: "MacOSX-Mavericks"]
    private var dock = false, transparency: Float = 1

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        AquaDark.defaults = UserDefaults(suiteName: suite)!
        dock = AppSettings.shared.dockEnabled
    }
    override func tearDown() {
        AquaDark.forced = nil
        AquaDark.defaults = .standard
        UserDefaults().removePersistentDomain(forName: suite)
        ThemeManager.shared.useForTesting(nil)
        AppSettings.shared.dockEnabled = dock
    }

    // MARK: The choice

    func testLightIsTheDefaultAndEachThemeKeepsItsOwn() {
        for t in AquaDark.Theme.allCases { XCTAssertEqual(AquaDark.mode(t), .light) }
        AquaDark.store(.dark, for: .snowLeopard)
        AquaDark.store(.system, for: .mavericks)
        AquaDark.defaults = UserDefaults(suiteName: suite)!   // read again, as after a restart
        XCTAssertEqual(AquaDark.Theme.allCases.map(AquaDark.mode), [.light, .dark, .system])
        XCTAssertFalse(AquaDark.isDark(.mavericks, systemDark: false))
        XCTAssertTrue(AquaDark.isDark(.mavericks, systemDark: true))
        XCTAssertFalse(AquaDark.isDark(.cheetah, systemDark: true), "Light stays light on a dark Mac")
    }

    func testWindowsAndBackRestoresTheChoiceAndTheOthersStayLight() throws {
        AppSettings.shared.dockEnabled = true
        for t in AquaDark.Theme.allCases { AquaDark.store(.dark, for: t) }
        for (t, dir) in dirs {
            ThemeManager.shared.useForTesting(try Self.bundle(dir))
            XCTAssertEqual(AquaDark.current?.theme, t)
            ThemeManager.shared.useForTesting(try Self.bundle("Windows98"))
            XCTAssertNil(AquaDark.current)
            XCTAssertNil(AquaDark.appearance)
            ThemeManager.shared.useForTesting(try Self.bundle(dir))
            XCTAssertEqual(AquaDark.current?.theme, t)
        }
        for other in ["MacOSX-Tiger", "MacOSX-Aqua"] {   // 10.4 and 10.8 share the drawing
            ThemeManager.shared.useForTesting(try Self.bundle(other))
            XCTAssertNil(AquaDark.current, other)
            XCTAssertTrue(WindowsAppearance.widgetJS(RetroFrameTheme.key()).contains("textContent=``"), other)
        }
    }

    func testMacOSFollowsTheChoiceAndFollowSystemLeavesItAlone() throws {
        let config = try Self.bundle("MacOSX-Mavericks").config
        XCTAssertEqual(AppearanceAdapter.wantedStyle(for: config, dark: .light), "light")
        XCTAssertEqual(AppearanceAdapter.wantedStyle(for: config, dark: .dark), "dark")
        XCTAssertNil(AppearanceAdapter.wantedStyle(for: config, dark: .system))
        XCTAssertEqual(AppearanceAdapter.wantedStyle(for: config, dark: nil), "light")
    }

    // MARK: Contrast

    private func luminance(_ c: NSColor) -> Double {
        let s = c.usingColorSpace(.sRGB)!
        func l(_ v: CGFloat) -> Double { v <= 0.03928 ? Double(v) / 12.92 : pow((Double(v) + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(s.redComponent) + 0.7152 * l(s.greenComponent) + 0.0722 * l(s.blueComponent)
    }
    private func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testTextKeepsItsContrastOnEverySurface() {
        for t in AquaDark.Theme.allCases {
            let d = AquaDark(t, solid: false)
            func check(_ ink: UInt32, _ ground: NSColor, _ least: Double, _ what: String) {
                XCTAssertGreaterThanOrEqual(contrast(.fromRGB(ink), ground), least, "\(t) \(what)")
            }
            // A menu and a stack over pure white, the lightest thing they can lie on.
            let menu = NSColor.white.blended(withFraction: d.menuAlpha, of: d.color(\.menu))!
            let stack = NSColor.white.blended(withFraction: d.glass(0.9), of: d.color(\.content))!
            let pill = NSColor.white.blended(withFraction: d.glass(0.85), of: d.color(\.content))!
            for (n, g) in [("content", d.color(\.content)), ("field", d.color(\.field)), ("menu", menu), ("stack", stack), ("fan label", pill),
                           ("idle row", d.color(\.selectionInactive))] {
                check(d.text, g, 4.5, n)
                if n != "fan label", n != "idle row" { check(d.textSecondary, g, 4.5, "secondary on \(n)") }
            }
            for (n, run) in [("selection", d.selectionRun), ("bar", d.bar(active: true)), ("button", d.buttonRun)] {
                for s in run.stops { check(d.text, .fromRGB(s.1), 4.5, "\(n) \(s.0)") }
            }
            for s in d.bar(active: false).stops { check(d.titleInactive, .fromRGB(s.1), 4.5, "title behind") }
            // The focus contour is seen against what it lies on.
            for g in [d.content, d.field, d.bar, d.selection] { check(d.focus, .fromRGB(g), 3, "focus") }
            let sat = { (v: UInt32) in NSColor.fromRGB(v).saturationComponent }
            XCTAssertLessThan(sat(d.bar(active: false).stops[0].1), sat(d.bar(active: true).stops[1].1) + 0.001, "\(t): a window behind is greyer")
            XCTAssertEqual(d.bar(active: true).stops.contains { $0.1 == d.bar }, true, "the concept's bar colour is in the run")
        }
    }

    func testReducedTransparencyIsOpaque() {
        for t in AquaDark.Theme.allCases {
            let d = AquaDark(t, solid: true)
            XCTAssertEqual(d.menuAlpha, 1)
            let rep = picture(NSSize(width: 200, height: 60), 1, .white) { r in
                d.drawDock(rect: r, path: NSBezierPath(rect: r), edge: "bottom", alpha: 0.5)
            }
            // Beside the strip and the front face nothing of the white behind comes through.
            XCTAssertLessThan(luminance(rep.colorAt(x: 100, y: 20)!), 0.1, "\(t)")
        }
    }

    /// Two themes' bars, menus and docks are told apart without any content.
    func testTheThreeMaterialsDiffer() {
        let shots = AquaDark.Theme.allCases.map { t in
            picture(NSSize(width: 60, height: 80), 1, .gray) { _ in
                let d = AquaDark(t, solid: false)
                d.drawTitleBar(NSRect(x: 0, y: 58, width: 60, height: 22), active: true, flipped: false)
                d.drawMenu(NSRect(x: 0, y: 30, width: 60, height: 26))
                d.drawDock(rect: NSRect(x: 0, y: 0, width: 60, height: 28), path: NSBezierPath(rect: NSRect(x: 0, y: 0, width: 60, height: 28)), edge: "bottom", alpha: 1)
            }.tiffRepresentation
        }
        XCTAssertEqual(Set(shots).count, 3)
    }

    func testTheMacsOwnMenusFollow() {
        let m = NSMenu(), sub = NSMenu()
        m.addItem(withTitle: "a", action: nil, keyEquivalent: "").submenu = sub
        AquaDark.dress(m)
        XCTAssertNil(m.appearance, "untouched in Light")
        AquaDark.forced = AquaDark(.mavericks)
        AquaDark.dress(m)
        XCTAssertEqual(m.appearance?.name, .darkAqua)
        XCTAssertEqual(sub.appearance?.name, .darkAqua)
    }

    func testDarkIconsGetALightBehindThem() {
        func disc(_ c: NSColor) -> NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in c.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 6, dy: 6)).fill(); return true }
        }
        XCTAssertTrue(DockItemView.hasDarkOutline(disc(NSColor(white: 0.1, alpha: 1))))
        XCTAssertFalse(DockItemView.hasDarkOutline(disc(.white)))
        XCTAssertFalse(DockItemView.hasDarkOutline(disc(NSColor(srgbRed: 0.2, green: 0.5, blue: 1, alpha: 1))))
    }

    // MARK: Pictures

    private var out: URL? { ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) } }

    private func picture(_ size: NSSize, _ scale: CGFloat, _ ground: NSColor, _ draw: (NSRect) -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            .retagging(with: .sRGB)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let r = NSRect(origin: .zero, size: size)
        ground.setFill(); r.fill()
        draw(r)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    private func write(_ rep: NSBitmapImageRep, _ name: String) throws {
        try rep.representation(using: .png, properties: [:])?.write(to: out!.appendingPathComponent(name + ".png"))
    }
    private func shoot(_ v: NSView, _ name: String) throws {
        for scale in [1, 2] as [CGFloat] {
            v.layoutSubtreeIfNeeded()
            let rep = picture(v.bounds.size, scale, .clear) { _ in }
            v.cacheDisplay(in: v.bounds, to: rep)
            try write(rep, "\(name)@\(Int(scale))x")
        }
    }

    func testPictures() async throws {
        guard out != nil else { throw XCTSkip("pictures only with RETROMAC_SNAPSHOT_DIR") }
        let row = NSHostingView(rootView: AquaModeRow(theme: .cheetah).padding(16).frame(width: 460))
        row.frame = NSRect(origin: .zero, size: row.fittingSize)
        let host = NSWindow(contentRect: row.frame, styleMask: .borderless, backing: .buffered, defer: true)
        host.contentView = row
        try shoot(row, "settings-row")
        AppSettings.shared.dockEnabled = true
        for t in AquaDark.Theme.allCases {
            let theme = try Self.bundle(dirs[t]!)
            ThemeManager.shared.useForTesting(theme)
            for mode in [AquaDark.Mode.dark, .light] {
                AquaDark.store(mode, for: t)
                let n = "\(dirs[t]!.dropFirst(7))-\(mode.rawValue)"
                for active in [true, false] {
                    let chrome = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 420, height: 150), title: "Documents")
                    chrome.windowControls = true
                    let w = NSWindow(contentRect: chrome.frame, styleMask: .borderless, backing: .buffered, defer: true)
                    if !active { w.contentView = chrome }   // a window that is not key
                    try shoot(chrome, "\(n)-window-\(active ? "active" : "behind")")
                }
                let menu = [PlatinumMenuItem](AppleMenuController.shared.macOSXItems())
                if let rep = PlatinumMenuController.shared.snapshot(menu, look: t == .cheetah ? .aqua : .lion, hovered: 3) { try write(rep, "\(n)-menu") }
                let bar = ClassicMenuBarView(frame: NSRect(x: 0, y: 0, width: 900, height: 24))
                bar.appMenus = [RealMenu(slot: 1, title: "File", frame: CGRect(x: 120, y: 0, width: 40, height: 24)),
                                RealMenu(slot: 2, title: "Edit", frame: CGRect(x: 160, y: 0, width: 40, height: 24))]
                bar.realOpen = 2
                try shoot(bar, "\(n)-menubar")
                // A dark pinned bar over a program's light toolbar.
                let pinned = picture(NSSize(width: 420, height: 60), 1, NSColor(white: 0.95, alpha: 1)) { r in
                    AquaChrome.titleBar(NSRect(x: 0, y: 37, width: r.width, height: 23), active: true, flipped: false)
                    AquaChrome.title("Documents", bar: NSRect(x: 0, y: 37, width: r.width, height: 23), active: true, flipped: false, minX: 80, maxX: 400)
                }
                if t == .cheetah { try write(pinned, "\(n)-pinned") }
                let about = t == .cheetah ? ClassicAbout.makeView(.macOSX) : nil
                if let about { try shoot(about, "\(n)-about") }
                let spot = SpotlightPanel()
                if let v = spot.contentView { try shoot(v, "\(n)-spotlight") }
                let finder = FinderView(frame: NSRect(x: 0, y: 0, width: 640, height: 320))
                if t == .snowLeopard { finder.appearance = AquaDark.appearance; finder.setSnow(true); try shoot(finder, "\(n)-finder") }

                let stack = DockStackView(frame: .zero)
                stack.chrome = t == .cheetah ? "macosx" : "snowleopard"
                stack.files = ["/Applications/Safari.app", "/Applications", "/System/Applications/Mail.app", "/System/Applications/Notes.app",
                               "/System/Applications/Calendar.app", "/System/Applications/Music.app"].map { URL(fileURLWithPath: $0) }
                stack.iconSize = 56; stack.cols = 3; stack.gap = 8; stack.headerH = 24; stack.footerH = 24; stack.pad = 12; stack.cellW = 98; stack.cellH = 76
                stack.contentRows = 2; stack.folderURL = URL(fileURLWithPath: "/Applications")
                stack.frame = NSRect(x: 0, y: 0, width: 24 + 3 * 98 + 2 * 8, height: 24 + 12 + 2 * 76 + 8 + 24 + 12)
                try shoot(stack, "\(n)-stack")

                for (g, ground) in [("bright", NSColor(white: 0.96, alpha: 1)), ("wall", nil), ("dim", NSColor(white: 0.06, alpha: 1))] {
                    let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 110))
                    host.wantsLayer = true
                    if let ground { host.layer?.backgroundColor = ground.cgColor }
                    else {
                        let iv = NSImageView(frame: NSRect(x: 0, y: 0, width: 1000, height: 625))
                        iv.image = NSImage(contentsOf: theme.url.appendingPathComponent("wallpaper.jpg")); iv.imageScaling = .scaleAxesIndependently
                        host.addSubview(iv)
                    }
                    let dock = DockView(frame: NSRect(x: 0, y: 0, width: 1000, height: theme.config.dock.height * CGFloat(AppSettings.shared.dockIconScale)))
                    host.addSubview(dock)
                    let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
                    w.contentView = host
                    dock.rebuildItems()
                    try await Task.sleep(nanoseconds: 250_000_000)
                    try shoot(host, "\(n)-dock-\(g)")
                }
                let positions = AppSettings.shared.themeDockPositionOverride
                for side in ["left", "right"] {
                    AppSettings.shared.themeDockPositionOverride[theme.config.settingsKey] = side
                    let dock = DockView(frame: NSRect(x: 0, y: 0, width: theme.config.dock.height * CGFloat(AppSettings.shared.dockIconScale), height: 700))
                    let w = NSWindow(contentRect: dock.frame, styleMask: .borderless, backing: .buffered, defer: true)
                    w.contentView = dock
                    dock.rebuildItems()
                    try await Task.sleep(nanoseconds: 200_000_000)
                    try shoot(dock, "\(n)-dock-\(side)")
                }
                AppSettings.shared.themeDockPositionOverride = positions
            }
        }
    }

    func testThePagesTakeTheColours() async throws {
        let widgets = Self.root.appendingPathComponent("Resources/Widgets")
        for page in ["Notepad", "Calculator", "CPUMonitor", "AppFolder", "Clock"] {
            let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
            w.loadFileURL(widgets.appendingPathComponent("\(page)/\(page).html"), allowingReadAccessTo: widgets)
            for _ in 0..<100 where w.isLoading || w.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
            for t in AquaDark.Theme.allCases {
                AquaDark.forced = AquaDark(t)
                let key = t == .cheetah ? "macosx" : "snowleopard"
                _ = try await w.evaluateJavaScript(RetroFrameTheme.widgetThemeJS(key) + ";0")
                let title = try await w.evaluateJavaScript("""
                    getComputedStyle(document.querySelector('.mx-cap,.mx-caption')).color
                    """) as? String
                let c = NSColor.fromRGB(AquaDark(t).text)
                XCTAssertEqual(title, "rgb(\(Int(c.redComponent * 255 + 0.5)), \(Int(c.greenComponent * 255 + 0.5)), \(Int(c.blueComponent * 255 + 0.5)))", "\(page) \(t)")
                if out != nil, let tiff = try? await w.takeSnapshot(configuration: nil).tiffRepresentation, let r = NSBitmapImageRep(data: tiff) {
                    try write(r, "page-\(page)-\(t)")
                }
            }
            AquaDark.forced = nil
            _ = try await w.evaluateJavaScript(RetroFrameTheme.widgetThemeJS("snowleopard") + ";0")
            let rules = try await w.evaluateJavaScript("document.getElementById('rm-appearance').textContent.length") as? Int
            XCTAssertEqual(rules, 0, "\(page): back to Light leaves nothing over the page's own look")
        }
    }
}
