import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// The two desktops of *What if* in BeOS R5's look (Lastenheft 83): the host decides how things
/// work, `BeLook` draws. With RETROMAC_SNAPSHOT_DIR set everything is drawn there at 1x and 2x.
final class WhatIfBeOSTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private var original: Method?, saved: IMP?
    private var scale: Float = 1, userPins: URL?
    private let pins = FileManager.default.temporaryDirectory.appendingPathComponent("pins-\(UUID().uuidString).json")
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    private var ran: [SessionCommand] = [], reports = 0
    private let ask = SessionCommand.ask, perform = SessionCommand.perform, takeOut = EjectableDrives.takeOut, report = EjectableDrives.report

    override func setUpWithError() throws {
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        // Nothing here may reach the Mac.
        SessionCommand.ask = { _ in false }
        SessionCommand.perform = { [unowned self] c in ran.append(c) }
        EjectableDrives.takeOut = { _ in throw CocoaError(.fileNoSuchFile) }
        EjectableDrives.report = { [unowned self] _, _ in reports += 1 }
        scale = AppSettings.shared.dockIconScale
        let items = ["com.apple.finder", "com.apple.Safari", "com.apple.TextEdit"].enumerated()
            .map { DockApp(bundleID: $1, customIconPath: nil, order: $0) }
        try JSONEncoder().encode(DockAppsConfig(items: items)).write(to: pins)
        userPins = AppManager.shared.useForTesting(pins)
        try use("WindowsXP-BeOS")
        AppSettings.shared.dockIconScale = 1
        windows(0)
    }
    override func tearDown() {
        XPSessionDialog.shared.close()
        if let original, let saved { method_setImplementation(original, saved) }
        SessionCommand.ask = ask; SessionCommand.perform = perform
        EjectableDrives.takeOut = takeOut; EjectableDrives.report = report
        MinimizedWindowTracker.shared.useForTesting(nil)
        ThemeManager.shared.useForTesting(nil)
        AppSettings.shared.dockIconScale = scale
        if let userPins { _ = AppManager.shared.useForTesting(userPins) }
        try? FileManager.default.removeItem(at: pins)
    }
    private func use(_ name: String) throws {
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/\(name).retromactheme"), isBuiltIn: true))
    }
    private func windows(_ n: Int, minimized: Set<Int> = [], apps: (Int) -> String = { ["com.apple.finder", "com.apple.TextEdit", "com.apple.Safari"][$0 % 3] }) {
        MinimizedWindowTracker.shared.useForTesting((0..<n).map {
            var e = MinimizedWindowTracker.Entry(pid: pid_t(90000 + $0), bundleID: apps($0), title: $0 < 3 ? ["My Computer", "Letter.txt", "Be Newsletter"][$0] : "Window \($0 + 1)", window: AXUIElementCreateApplication(pid_t(90000 + $0)))
            e.isFocused = $0 == 0; e.isMinimized = minimized.contains($0); e.wid = CGWindowID(5000 + $0)
            return e
        })
    }
    private func bar(_ width: CGFloat = 1440) -> DockView {
        let view = DockView(frame: NSRect(x: 0, y: 0, width: width, height: 36 * CGFloat(AppSettings.shared.dockIconScale)))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        window.setContentSize(host.frame.size); window.contentView = host; host.addSubview(view)
        view.rebuildItems()
        return view
    }
    private func all(_ v: DockView) -> [TaskButtonView] { v.subviews.compactMap { $0 as? TaskButtonView }.sorted { $0.frame.minX < $1.frame.minX } }
    private func buttons(_ v: DockView) -> [TaskButtonView] { all(v).filter { !$0.isOverflow } }
    private func snapshot(_ view: NSView, _ name: String, over colour: NSColor = .fromHex("#316FA0")) throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
        for s in [1, 2] {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * s, pixelsHigh: Int(view.bounds.height) * s, bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = view.bounds.size
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            colour.setFill(); view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)@\(s)x.png"))
        }
    }

    private final class Front: NSWindow { override var isKeyWindow: Bool { true } }
    private var out: URL? { ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) } }
    private var config: DockThemeConfig { ThemeManager.shared.activeTheme!.config }

    // MARK: §2 and §8: the category, the host and the look

    func testTheHostActsAndTheLookDraws() throws {
        XCTAssertTrue(XPBeOS.isOn); XCTAssertTrue(XPAqua.isOn, "the flat XP bar is shared"); XCTAssertFalse(MacBeOS.isOn)
        XCTAssertEqual(BeLook.host, .xp); XCTAssertEqual(RetroFrameTheme.key(), "xpbeos"); XCTAssertEqual(RetroFrameTheme.widgetKey(), "winxp")
        XCTAssertEqual(config.hostID, "com.retromac.microsoft.windowsxp"); XCTAssertFalse(DockController.usesMacDock)
        XCTAssertEqual(TitleBarOverlayController.style(for: RetroFrameTheme.key()), .beTab); XCTAssertEqual(TitleBarOverlayController.Style.beTab.doubleClickAction, .zoom)
        XCTAssertEqual(CrashEra.current(), .winXP)
        try use("MacOSX-BeOS")
        XCTAssertEqual(CrashEra.current(), .macosxAqua)
        XCTAssertTrue(MacBeOS.isOn); XCTAssertFalse(XPAqua.isOn); XCTAssertFalse(MacLuna.isOn)
        XCTAssertEqual(BeLook.host, .mac); XCTAssertEqual(RetroFrameTheme.key(), "macosx"); XCTAssertEqual(RetroFrameTheme.widgetKey(), "macosx")
        XCTAssertEqual(config.hostID, "com.retromac.apple.aqua-cheetah"); XCTAssertEqual(DockBadges.style(forThemeID: MacBeOS.id), .cheetah)
        XCTAssertEqual(TitleBarOverlayController.style(for: RetroFrameTheme.key()), .beTab); XCTAssertEqual(TitleBarOverlayController.Style.beTab.doubleClickAction, .minimize)
        XCTAssertEqual(ClassicMenuBarProfile.active, .beos); XCTAssertTrue(MinimizeZoom.intoDockIcon)
        for own in ["BeOSClassic", "WindowsXP", "MacOSX-Cheetah", "WindowsXP-Aqua", "MacOSX-Luna"] {
            try use(own)
            XCTAssertNil(BeLook.host, own); XCTAssertNotEqual(TitleBarOverlayController.style(for: RetroFrameTheme.key()), .beTab, own)
        }
    }

    func testANameWithBeOSInItIsNoDeskbar() {
        XCTAssertEqual(RetroFrameTheme.legacyKeyFromName("BeOS"), "beos")
        XCTAssertEqual(RetroFrameTheme.legacyKeyFromName("Windows XP \u{B7} BeOS"), "xpbeos"); XCTAssertEqual(RetroFrameTheme.legacyKeyFromName("Mac OS X \u{B7} BeOS"), "macosx")
    }

    /// A host nobody knows starts no shell of another system's.
    func testAnUnknownHostIsNoHost() throws {
        let json = String(decoding: try Data(contentsOf: Self.resources.appendingPathComponent("Themes/WindowsXP-BeOS.retromactheme/theme.json")), as: UTF8.self)
            .replacingOccurrences(of: "com.retromac.microsoft.windowsxp\"", with: "com.example.other\"")
        let c = try JSONDecoder().decode(DockThemeConfig.self, from: Data(json.utf8))
        XCTAssertFalse(c.isXPBeOS); XCTAssertFalse(c.isMacBeOS); XCTAssertEqual(c.hostID, c.id)
    }

    // MARK: §5: the head of a window

    func testTheTabLeavesAirAndNarrowsToOneBar() {
        for left in [true, false] {
            func head(_ w: CGFloat, _ t: String = "Quarterly figures of the northern branch.xlsx") -> BeLook.Head {
                BeLook.head(width: w, title: t, icon: !left, left: left ? [.close, .minimize, .zoom] : [], right: left ? [.collapse] : [.minimize, .zoom, .close])
            }
            XCTAssertEqual(head(800, "A").tab.width, left ? 120 : 120); XCTAssertFalse(head(800).joined)
            for w in stride(from: CGFloat(120), through: 900, by: 7) {
                let h = head(w)
                XCTAssertLessThanOrEqual(h.tab.maxX, h.group.minX - (h.joined ? 0 : 8) + 0.01, "\(w)"); XCTAssertEqual(h.group.maxX, w)
                let zones = h.buttons.keys.map(h.zone)
                for (i, a) in zones.enumerated() { XCTAssertGreaterThanOrEqual(a.width, 20); for b in zones[(i + 1)...] { XCTAssertFalse(a.insetBy(dx: 0.01, dy: 0).intersects(b), "\(w)") } }
                if !h.joined { XCTAssertFalse(h.holds(NSPoint(x: h.tab.maxX + 4, y: 10)), "the gap is no window") }
            }
            XCTAssertTrue(head(150).joined)
        }
    }

    func testTitleBarsOfOtherPrograms() throws {
        for (theme, n) in [("WindowsXP-BeOS", "xp"), ("MacOSX-BeOS", "mac")] {
            try use(theme)
            for (kind, front, zoomed, width, title) in [("front", true, false, 460, "Untitled \u{2014} TextEdit"), ("behind", false, false, 460, "A very long name of a document that does not fit into its title bar.rtf"),
                                                        ("narrow", true, false, 170, "Untitled"), ("max", true, true, 700, "Untitled \u{2014} TextEdit")] as [(String, Bool, Bool, CGFloat, String)] {
                let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: width, height: TitleBarOverlayController.stripHeight(.beTab)))
                v.configure(style: .beTab, title: title, icon: ThemeManager.shared.icon(for: "com.apple.TextEdit", size: 16), isFront: front, lights: [:], deadZoneWidth: 0, zoomed: zoomed)
                XCTAssertEqual(v.frame.height, 24)
                try snapshot(v, "be-title-\(n)-\(kind)")
            }
        }
    }

    // MARK: §5.1: Windows XP

    func testTheTaskbar() throws {
        windows(3)
        let v = bar()
        XCTAssertEqual(buttons(v).count, 3); XCTAssertEqual(buttons(v).map(\.frame.width), [160, 160, 160])
        try snapshot(v.superview!, "be-bar")
        windows(30)
        let full = bar(1280)
        let clock = try XCTUnwrap((full.accessibilityChildren() ?? []).compactMap { $0 as? AccessibleHotspot }.first { ($0.accessibilityLabel() ?? "").hasPrefix("Show hidden") })
        XCTAssertLessThan(all(full).map(\.frame.maxX).max() ?? 0, window.convertFromScreen(clock.accessibilityFrame()).minX)
        try snapshot(full, "be-bar-30")
        for (xp, own) in XPAqua.aliases { XCTAssertNotNil(ThemeManager.shared.activeTheme?.iconResource(xp), "\(xp) \(own)") }
    }

    func testEveryStateOfTheTrayHasItsPicture() {
        var roles = ["tray-overflow", "usb", "usb-error"]
        roles += [(false, false), (true, false), (true, true), (false, true)].flatMap { c, w in [0.1, 0.5, 0.9].map { XPAqua.networkRole(connected: c, wifi: w, wifiOn: w, strength: $0) } }
        roles += [nil, 0, 0.2, 0.6, 1].flatMap { l in [true, false].map { XPAqua.volumeRole(level: l, muted: $0) } }
        roles += [0, 0.1, 0.4, 0.7, 1].flatMap { f in [true, false].map { XPAqua.batteryRole(fraction: f, charging: $0) } }
        for r in Set(roles) { for white in [true, false] { XCTAssertNotNil(XPAqua.glyph(r, white: white), r) } }
    }

    func testTheStartMenu() throws {
        typealias MI = StartMenuPanel.MenuItem
        func icon(_ f: String) -> NSImage? { ThemeManager.shared.activeTheme?.iconResource(f).flatMap { XPAqua.icon(contentsOf: $0) } }
        let left = ["Word": "word", "Excel": "excel", "PowerPoint": "powerpoint", "Outlook": "outlook", "ChatGPT": "chatgpt", "Claude": "claude"].sorted { $0.key < $1.key }.map { MI(title: $0.key, icon: icon($0.value + ".png"), action: {}) }
        let rule = MI(separator: true)
        let right = [MI(title: "My Documents", icon: icon("documents.png"), action: {}), MI(title: "My Recent Documents", icon: icon("recent.png"), submenuItems: [MI(title: "x", action: {})]), MI(title: "My Pictures", icon: icon("pictures.png"), action: {}), MI(title: "My Music", icon: icon("music.png"), action: {}),
                     MI(title: "My Computer", icon: icon("mycomputer.png"), action: {}), rule, MI(title: "Control Panel", icon: icon("controlpanel.png"), action: {}), MI(title: "RetroMac Settings", icon: icon("settings.png"), action: {}), MI(title: "Task Manager", icon: icon("task-manager.png"), action: {}),
                     MI(title: "Search", icon: icon("search.png"), action: {}), MI(title: "Help and Support", icon: icon("help.png"), action: {}), MI(title: "Run\u{2026}", icon: icon("run.png"), action: {})]
        let data = StartMenuPanel.XPMenuData(leftItems: left, rightItems: right, allProgramsItems: (0..<20).map { MI(title: "App \($0)", icon: icon("generic.png"), action: {}) }, allProgramsAction: nil,
                                             logOffAction: { [unowned self] in ran.append(.logOff) }, shutDownAction: { [unowned self] in ran.append(.shutDown) }, userName: "Guest", logOffIcon: icon("xp_logoff.png"), shutDownIcon: icon("xp_shutdown.png"))
        let v = XPBeOSStartMenuView(data: data)
        window.setContentSize(v.frame.size); window.contentView = v
        XCTAssertGreaterThanOrEqual(v.frame.width, 364)
        for (i, a) in v.rects.enumerated() { XCTAssertTrue(v.bounds.contains(a.rect)); for b in v.rects[(i + 1)...] { XCTAssertFalse(a.rect.intersects(b.rect), "\(a.row) \(b.row)") } }
        v.setKeyHighlight(0); v.keyForward()
        XCTAssertEqual(v.keyHighlight.map { v.keyRows[$0].label }, "My Documents")
        v.setKeyHighlight(try XCTUnwrap(v.keyRows.firstIndex { $0.label == "My Computer" }))
        try snapshot(v, "be-menu")
        XCTAssertTrue(v.keyRows.contains { $0.label == "All Programs" && $0.submenu })
        XCTAssertEqual((v.accessibilityChildren() ?? []).count, v.rects.count)
        let (list, size) = SubmenuContentView.aqua([MI(title: "Accessories", icon: icon("folder.png"), submenuItems: [MI(title: "x", action: {})]), MI(title: "Calculator", icon: icon("calculator.png"), action: {}), rule, MI(title: "Word", icon: icon("word.png"), action: {})])
        window.setContentSize(size); window.contentView = list; list.setKeyHighlight(1)
        try snapshot(list, "be-list")
    }

    func testTheQuestionTheVolumeAndAltTab() throws {
        for kind in [XPSessionDialog.Kind.turnOff, .logOff] {
            XPSessionDialog.shared.show(kind)
            let v = try XCTUnwrap(XPSessionDialog.shared.view)
            XCTAssertEqual(v.buttons.last?.label, "Cancel")
            XCTAssertTrue(v.buttons.contains { $0.label == (kind == .turnOff ? "Turn Off" : "Log Off") }, "\(v.buttons.map(\.label))")
            for (i, b) in v.buttons.enumerated() { XCTAssertTrue(v.bounds.contains(b.frame)); for c in v.buttons[(i + 1)...] { XCTAssertFalse(b.frame.intersects(c.frame)) } }
            try snapshot(v, kind == .turnOff ? "be-shutdown" : "be-logoff")
            v.buttons.last?.press(); XCTAssertFalse(XPSessionDialog.shared.isVisible)
        }
        XCTAssertEqual(ran, [])
        try snapshot(VolumePopupView(frame: NSRect(x: 0, y: 0, width: 68, height: 152)), "be-volume")
        windows(9)
        let v = CoolSwitchView(targets: MinimizedWindowTracker.shared.allWindows, look: .aqua); v.select(1)
        try snapshot(v, "be-alttab")
    }

    // MARK: §5.2: Mac OS X

    func testTheMenuBarAndItsMenu() throws {
        try use("MacOSX-BeOS")
        let app = AXUIElementCreateSystemWide(); var x: CGFloat = 40
        let menus = ["Finder", "File", "Edit", "View", "Go", "Window", "Help"].enumerated().map { i, t -> RealMenu in
            let w = CGFloat(t.count) * 8 + 18; defer { x += w }
            return RealMenu(slot: i + 1, title: t, frame: CGRect(x: x, y: 0, width: w, height: 24), element: app)
        }
        let v = ClassicMenuBarView(frame: NSRect(x: 0, y: 0, width: 1280, height: 24)); v.appMenus = menus
        XCTAssertEqual((v.accessibilityChildren() ?? []).compactMap { ($0 as? AccessibleHotspot)?.accessibilityLabel() }.first, "System menu")
        XCTAssertEqual(ClassicMenuBarProfile.beos.parts, [.clock], "no Spotlight before 10.4")
        try snapshot(v, "be-mac-bar")
        let rows = AppleMenuController.shared.items()
        XCTAssertEqual(rows.first?.title, "About This Mac"); XCTAssertTrue(rows.last?.title.hasPrefix("Log Out") == true)
        if let out {
            let shown = rows.map { r -> PlatinumMenuItem in r.title.hasPrefix("Log Out") ? .action("Log Out Guest\u{2026}", shortcut: r.shortcut ?? "") {} : r }
            try PlatinumMenuController.shared.snapshot(shown, look: .be, hovered: 3)?.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("be-mac-system.png"))
        }
    }

    func testTheDock() async throws {
        try await MainActor.run {
            try use("MacOSX-BeOS"); windows(0)
            XCTAssertEqual(config.dock.height, 70); XCTAssertEqual(MacDockGeneration.current, .early)
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 110))
            let dock = DockView(frame: NSRect(x: 0, y: 0, width: 900, height: config.dock.height)); host.addSubview(dock)
            window.setContentSize(host.frame.size); window.contentView = host
            dock.rebuildItems()
            let items = dock.subviews.compactMap { $0 as? DockItemView }.sorted { $0.frame.minX < $1.frame.minX }
            XCTAssertGreaterThanOrEqual(items.count, 5)
            items.prefix(2).forEach { $0.setRunningIndicator(visible: true, theme: config) }
            for (a, b) in zip(items, items.dropFirst()) { XCTAssertLessThanOrEqual(a.frame.maxX, b.frame.minX + 0.5) }
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        try await MainActor.run { try snapshot(window.contentView!, "be-mac-dock") }
    }

    @MainActor
    func testTheFindersWindow() throws {
        try use("MacOSX-BeOS")
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Be \(UUID().uuidString)/Documents")
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("Review.pptx"), withIntermediateDirectories: true)   // a folder by that name stays one
        for n in ["Letter.docx", "Budget.XLSX", "Talk.PPTX", "Paper.pdf", "Notes.txt", "Old.pptx.zip", "Unknown.qqq"] { try Data(count: 2048).write(to: dir.appendingPathComponent(n)) }
        defer { try? fm.removeItem(at: dir.deletingLastPathComponent()) }
        func file(_ n: String) -> NSImage? { FinderItem.beIcon(dir.appendingPathComponent(n)) }
        XCTAssertTrue(file("Review.pptx") === MacBeOS.icon("folder.png")); XCTAssertTrue(file("Talk.PPTX") === MacBeOS.icon("doc-pptx.png")); XCTAssertTrue(file("Budget.XLSX") === MacBeOS.icon("doc-xlsx.png"))
        XCTAssertTrue(file("Old.pptx.zip") === MacBeOS.icon("doc-zip.png")); XCTAssertTrue(file("Unknown.qqq") === MacBeOS.icon("doc-generic.png"))
        XCTAssertNil(FinderItem.beIcon(URL(fileURLWithPath: "/Applications/None.app")), "an app keeps its own picture")
        let f = TigerFinder(); f.wire(); f.go(to: dir, record: false)
        let chrome = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 760, height: 340), title: "Documents", showNav: false)
        chrome.onToolbar = {}; chrome.embed(f.view); chrome.windowControls = true
        let front = Front(contentRect: chrome.frame, styleMask: .borderless, backing: .buffered, defer: true); front.isReleasedWhenClosed = false; front.contentView = chrome
        for (m, name) in [(TigerFinder.Mode.icons, "icons"), (.list, "list"), (.columns, "columns")] {
            f.setMode(m); chrome.layoutSubtreeIfNeeded()
            f.view.icons.collectionViewLayout?.invalidateLayout(); f.view.icons.layoutSubtreeIfNeeded()
            try snapshot(chrome, "be-mac-finder-\(name)")
        }
        XCTAssertNil(chrome.hitTest(chrome.convert(NSPoint(x: 500, y: 10), to: chrome.superview)), "beside the tab lies no window")
        XCTAssertNotNil(chrome.hitTest(chrome.convert(NSPoint(x: 60, y: 10), to: chrome.superview)), "before it was ever drawn, too")
        window.setContentSize(chrome.frame.size); window.contentView = chrome
        try snapshot(chrome, "be-mac-finder-behind")
        let about = ClassicAbout.makeView(.macOSX); front.setContentSize(about.frame.size); front.contentView = about
        try snapshot(about, "be-mac-about")
    }

    func testEveryIconOfBothThemesIsThere() throws {
        for name in ["WindowsXP-BeOS", "MacOSX-BeOS"] {
            try use(name)
            let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
            for (id, file) in theme.config.iconMappings { XCTAssertNotNil(theme.iconResource(file), "\(name) \(id) \(file)") }
            for d in theme.config.desktopIcons ?? [] { XCTAssertNotNil(theme.iconResource(d.icon), "\(name) \(d.icon)") }
            for w in theme.config.wallpapers ?? [] { XCTAssertTrue(FileManager.default.fileExists(atPath: Self.resources.appendingPathComponent("Themes/\(name).retromactheme/\(w.file)").path), w.file) }
        }
    }

    // MARK: §6: the pages

    private func load(_ page: String, _ size: NSSize) throws -> WKWebView {
        let web = WKWebView(frame: NSRect(origin: .zero, size: size))
        window.setContentSize(size); window.contentView = web
        web.loadFileURL(Self.resources.appendingPathComponent("Widgets/" + page), allowingReadAccessTo: Self.resources)
        let end = Date().addingTimeInterval(10)
        while Date() < end, run("typeof window.regions==='function'&&document.readyState==='complete'", in: web) as? Bool != true { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return web
    }
    private func run(_ code: String, in web: WKWebView) -> Any? {
        let done = expectation(description: "js"); var out: Any?
        web.evaluateJavaScript(code) { r, e in out = r; if let e { XCTFail("\(e)") }; done.fulfill() }
        wait(for: [done], timeout: 10); return out
    }
    private func shoot(_ web: WKWebView, _ name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let done = expectation(description: "picture"); var image: NSImage?
        web.takeSnapshot(with: nil) { i, _ in image = i; done.fulfill() }
        wait(for: [done], timeout: 10)
        let rep = try XCTUnwrap(image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func dressed(_ page: String, _ size: NSSize, _ theme: String) throws -> WKWebView {
        let web = try load(page, size)
        _ = run(RetroFrameTheme.widgetThemeJS(theme) + BeWidgetChrome.js(BeLook.host) + ";1", in: web)
        return web
    }

    func testTheWidgetsHaveTheHostsButtonsOnATab() throws {
        let pages: [(String, NSSize, Int, Int)] = [("Clock/Clock.html", NSSize(width: 200, height: 224), 1, 1), ("Calculator/Calculator.html", NSSize(width: 236, height: 236), 2, 1),
                                                   ("Notepad/Notepad.html", NSSize(width: 480, height: 300), 3, 1), ("CPUMonitor/CPUMonitor.html", NSSize(width: 456, height: 157), 3, 2)]
        for (theme, mac) in [("WindowsXP-BeOS", false), ("MacOSX-BeOS", true)] {
            try use(theme)
            for (page, size, xpButtons, macButtons) in pages {
                let web = try dressed(page, size, RetroFrameTheme.widgetKey())
                let r = try XCTUnwrap(run("window.regions()", in: web) as? [Double])
                let boxes = stride(from: 4, to: r.count - 3, by: 4).map { NSRect(x: r[$0], y: r[$0 + 1], width: r[$0 + 2], height: r[$0 + 3]) }.filter { $0.width > 0 }
                XCTAssertEqual(boxes.count, mac ? macButtons : xpButtons, "\(theme) \(page)")
                XCTAssertEqual(r[3], 24, accuracy: 0.1, page)
                for b in boxes { XCTAssertEqual(b.width, 15, accuracy: 0.1, page); XCTAssertTrue(mac ? b.maxX < size.width / 2 : b.minX > size.width / 2, "\(theme) \(page) \(b)") }
                XCTAssertEqual(run("getComputedStyle(document.querySelector('.be-l')).backgroundColor", in: web) as? String, "rgb(255, 203, 0)")
                try shoot(web, "be-\(mac ? "mac" : "xp")-\(page.split(separator: "/")[0])")
                // Another theme on the same page gets its own back.
                _ = run(BeWidgetChrome.js(nil) + "1", in: web)
                XCTAssertNotEqual(run("getComputedStyle(document.querySelector('.be-l')).display", in: web) as? String, "flex")
            }
        }
    }

    func testXPsPagesOnATab() throws {
        let tasks = try dressed("TaskManager/TaskManager.html", NSSize(width: 410, height: 500), RetroFrameTheme.key())
        XCTAssertEqual((run("window.regions()", in: tasks) as? [Double])?.count, 16)
        XCTAssertLessThanOrEqual(run("document.querySelector('.status').getBoundingClientRect().bottom", in: tasks) as? Double ?? 999, 500)
        try shoot(tasks, "be-tasks")
        let dialog = try dressed("Run/Run.html", NSSize(width: 347, height: 167), "winxp")
        XCTAssertEqual((run("window.regions()", in: dialog) as? [Double])?[6], 15)
        try shoot(dialog, "be-run")
        let web = try dressed("Explorer/Explorer.html", NSSize(width: 920, height: 428), "winxp")
        _ = run("window.sent=[]; post=function(m){sent.push(m)}; window.setEra95(false,true);window.setSeven(false,false);window.setView('icons');1", in: web)
        let items: [[String: Any]] = ExplorerListing.xpGroups([
            ["name": "Control Panel", "path": "", "special": "control", "folder": false, "icon": "control", "size": -1, "type": "System Folder", "mod": 0],
            ["name": "TravelDisk (E:)", "path": "/Volumes/T", "folder": true, "icon": "removable", "size": -1, "type": "Removable Disk", "mod": 0, "total": 100, "freeBytes": 40],
            ["name": "Local Disk (C:)", "path": "/", "folder": true, "icon": "drive", "size": -1, "type": "Local Disk", "mod": 0, "total": 100, "freeBytes": 40]])
        XCTAssertEqual(items.compactMap { $0["group"] as? String }, ["Hard Disk Drives", "Devices with Removable Storage", "Other"])
        var page: [String: Any] = ["title": "My Computer", "address": "My Computer", "path": "", "free": "", "canBack": false, "canForward": false, "canUp": false, "canPaste": false,
                                   "undo": ["can": false, "title": "Undo"], "icons": [:] as [String: Any], "select": [] as [Any], "items": items]
        func render() throws { _ = run("window.render(\(String(decoding: try JSONSerialization.data(withJSONObject: page), as: UTF8.self)));1", in: web) }
        try render()
        XCTAssertEqual(run("$('st1').textContent", in: web) as? String, "3 objects")
        XCTAssertEqual(run("[...document.querySelectorAll('#list .grp')].map(g=>g.dataset.g).join('|')", in: web) as? String, "Hard Disk Drives|Devices with Removable Storage|Other")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(run("[...document.querySelectorAll('img')].filter(i=>i.complete&&!i.naturalWidth).length", in: web) as? Int, 0)
        try shoot(web, "be-explorer")
        _ = run("$('ticoxp').click();1", in: web); XCTAssertEqual(run("JSON.stringify(sent.pop())", in: web) as? String, #"{"a":"sysmenu"}"#)
        let r = run("window.regions()", in: web) as? [Double] ?? []
        XCTAssertGreaterThan(r[0], 20, "the drag area begins beside the picture"); XCTAssertEqual(r[3], 24)
        func doc(_ n: String, folder: Bool = false) -> [String: Any] { ["name": n, "path": "/x/" + n, "folder": folder, "icon": folder ? "folder" : "doc", "size": folder ? -1 : 2048, "type": "File", "mod": 0] }
        page["path"] = "/x"; page["title"] = "My Documents"; page["address"] = "C:\\My Documents"; page["canUp"] = true
        page["items"] = [doc("Review.pptx", folder: true), doc("Talk.PPTX"), doc("Old.pptx.zip"), doc("Unknown.qqq")]
        try render()
        XCTAssertEqual(run("[...document.querySelectorAll('#list img')].map(i=>i.src.split('/').pop()).join()", in: web) as? String, "folder.png,doc-zip.png,doc-pptx.png,doc-generic.png")
        try shoot(web, "be-explorer-docs")
    }

    func testTheInfoPagesSayItNeverExisted() throws {
        for name in ["WindowsXP-BeOS", "MacOSX-BeOS"] {
            for (file, words) in [("readme.html", "This desktop never existed."), ("readme.ja.html", "このデスクトップは実在しません。")] {
                let text = try String(contentsOf: Self.resources.appendingPathComponent("Themes/\(name).retromactheme/\(file)"), encoding: .utf8)
                XCTAssertTrue(text.contains(words), file); XCTAssertTrue(text.contains("data-readme-close"), file); XCTAssertFalse(text.contains("💯"))
            }
        }
        for t in ["WindowsXP-BeOS", "MacOSX-BeOS", "WindowsXP-Aqua", "MacOSX-Luna"] {
            try use(t); let name = try XCTUnwrap(ThemeManager.shared.activeTheme).name
            XCTAssertFalse(ThemeManager.displayName(for: name).contains("💯"), name)
        }
    }
}
