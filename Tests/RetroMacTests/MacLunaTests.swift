import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// Mac OS X · Luna: the corner's menu, the measures of the bar, the windows' buttons in their four
/// states, the Finder's places, the Dock's right end and the apartness from Cheetah and XP. With
/// RETROMAC_SNAPSHOT_DIR set everything is drawn there at 1x and 2x.
final class MacLunaTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private var original: Method?, saved: IMP?
    private var scale: Float = 1, userPins: URL?
    private let pins = FileManager.default.temporaryDirectory.appendingPathComponent("pins-\(UUID().uuidString).json")
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)

    override func setUpWithError() throws {
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        scale = AppSettings.shared.dockIconScale
        let items = ["com.apple.finder", "com.apple.Safari", "com.apple.mail", "com.apple.QuickTimePlayerX", "com.apple.TextEdit", "com.apple.systempreferences"].enumerated()
            .map { DockApp(bundleID: $1, customIconPath: nil, order: $0) }
        try JSONEncoder().encode(DockAppsConfig(items: items)).write(to: pins)
        userPins = AppManager.shared.useForTesting(pins)
        try use("MacOSX-Luna")
        AppSettings.shared.dockIconScale = 1
        MinimizedWindowTracker.shared.useForTesting([])
    }
    override func tearDown() {
        if let original, let saved { method_setImplementation(original, saved) }
        MinimizedWindowTracker.shared.useForTesting(nil)
        ThemeManager.shared.useForTesting(nil)
        AppSettings.shared.dockIconScale = scale
        if let userPins { _ = AppManager.shared.useForTesting(userPins) }
        try? FileManager.default.removeItem(at: pins)
    }
    private final class Front: NSWindow { override var isKeyWindow: Bool { true } }
    private func use(_ name: String) throws {
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/\(name).retromactheme"), isBuiltIn: true))
    }
    private var out: URL? { ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) } }
    private func snapshot(_ view: NSView, _ name: String, over colour: NSColor = .fromHex("#4A7FC0")) throws {
        guard let out else { return }
        for s in [1, 2] {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * s, pixelsHigh: Int(view.bounds.height) * s, bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = view.bounds.size
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            colour.setFill(); view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name)@\(s)x.png"))
        }
    }

    // MARK: The theme stands for itself

    func testItIsAThemeOfItsOwnUnderWhatIf() throws {
        XCTAssertTrue(MacLuna.isOn)
        XCTAssertEqual(ThemeManager.category(of: try XCTUnwrap(ThemeManager.shared.activeTheme)), "What if")
        XCTAssertEqual(ClassicMenuBarProfile.forTheme(id: MacLuna.id), .luna)
        XCTAssertEqual(DockBadges.style(forThemeID: MacLuna.id), .cheetah)
        XCTAssertNotNil(ThemeManager.menuBarStyle(for: try XCTUnwrap(ThemeManager.shared.activeTheme).config))
        XCTAssertEqual(AquaChrome.barHeight, 31)
        for other in ["MacOSX-Cheetah", "WindowsXP", "MacOSX-Cheetah"] {   // case 1: there and back
            try use(other)
            XCTAssertFalse(MacLuna.isOn); XCTAssertNotEqual(AquaChrome.barHeight, 31)
            XCTAssertNotEqual(ClassicMenuBarProfile.forTheme(id: ThemeManager.shared.activeTheme?.config.id ?? ""), .luna)
            XCTAssertTrue(RetroFrameTheme.widgetThemeJS(RetroFrameTheme.key()).contains("toggle('luna',false)"))
            try use("MacOSX-Luna")
            XCTAssertTrue(RetroFrameTheme.widgetThemeJS("macosx").contains("toggle('luna',true)")); XCTAssertEqual(AquaChrome.barHeight, 31)
        }
    }

    // MARK: §1: the bar and the corner's menu (its rows are read, never run: Restart speaks to the Mac itself)

    func testTheCornersMenu() throws {
        let rows = AppleMenuController.shared.items()
        let titles = rows.map(\.title)
        XCTAssertEqual(Array(titles.prefix(7)), ["About This Mac", "", "System Preferences\u{2026}", "Dock", "Location", "", "Recent Items"])
        XCTAssertFalse(titles.contains { $0.contains("Get Mac OS X Software") || $0.contains("Spotlight") })
        XCTAssertEqual(rows.first { $0.title.hasPrefix("Force Quit") }?.shortcut, "\u{2325}\u{2318}\u{238B}")
        XCTAssertTrue(titles.last?.hasPrefix("Log Out") == true)
        if let out {
            let shown = rows.map { r -> PlatinumMenuItem in r.title.hasPrefix("Log Out") ? .action("Log Out Guest\u{2026}", shortcut: r.shortcut ?? "") {} : r }
            try PlatinumMenuController.shared.snapshot(shown, look: .luna, hovered: 3)?.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("luna-system.png"))
        }
    }

    func testTheBarsTitlesStandClearOfTheFlag() throws {
        let app = AXUIElementCreateSystemWide()
        var x: CGFloat = 44
        let menus = ["Finder", "File", "Edit", "View", "Go", "Window", "Help"].enumerated().map { i, t -> RealMenu in
            let w = CGFloat(t.count) * 8 + 18; defer { x += w }
            return RealMenu(slot: i + 1, title: t, frame: CGRect(x: x, y: 0, width: w, height: 29), element: app)
        }
        let v = ClassicMenuBarView(frame: NSRect(x: 0, y: 0, width: 1440, height: 29)); v.appMenus = menus
        let spoken = (v.accessibilityChildren() ?? []).compactMap { $0 as? AccessibleHotspot }
        XCTAssertEqual(spoken.first?.accessibilityLabel(), "System menu")
        try snapshot(v, "luna-bar")
    }

    func testTheDocksMenu() throws {
        guard let out else { return }
        var rows: [PlatinumMenuItem] = [.action("Inbox", ticked: true) {}, .action("Re: Lunch on Friday") {}, .separator(), .action("Keep In Dock") {}, .action("Show In Finder") {}, .separator(), .action("Quit") {}]
        for i in 0..<2 { rows[i].indented = true }
        try PlatinumMenuController.shared.snapshot(rows, look: .luna, hovered: 4, pointer: 60)?.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("luna-hold.png"))
    }

    // MARK: §2 and §4.2: buttons and windows

    func testEveryControlHasItsFourPictures() {
        let names = ["back", "forward", "icons", "list", "columns", "location", "close", "minimize", "zoom", "restore", "toolbar"]
        for n in names {
            let plain = MacLuna.control(n), off = MacLuna.control(n, enabled: false, pressed: true, active: false)
            XCTAssertNotNil(plain, n); XCTAssertEqual(plain?.representations.count, 2, "\(n): 1x and 2x")
            XCTAssertTrue(off === MacLuna.control(n, enabled: false), "\(n): disabled comes first")
            XCTAssertFalse(MacLuna.control(n, pressed: true) === plain); XCTAssertFalse(MacLuna.control(n, active: false) === plain)
        }
        XCTAssertEqual(MacLuna.name(of: .zoom), "zoom"); XCTAssertEqual(MacLuna.name(of: .zoom, zoomed: true), "restore")
    }

    func testAnotherProgramsTitleBar() throws {
        XCTAssertEqual(TitleBarOverlayController.style(for: RetroFrameTheme.key()), .aqua)
        XCTAssertEqual(TitleBarOverlayController.stripHeight(.aqua), 31)
        for (n, front, zoomed, title) in [("front", true, false, "Untitled \u{2014} TextEdit"), ("behind", false, true, "A very long name of a document that does not fit into its title bar.rtf")] {
            let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: 420, height: 31))
            v.configure(style: .aqua, title: title, icon: ThemeManager.shared.icon(for: "com.apple.TextEdit", size: 16), isFront: front, lights: [:], deadZoneWidth: 0, zoomed: zoomed, disabled: front ? [] : [.zoom])
            v.configure(pill: front ? .hide : .locked)
            try snapshot(v, "luna-title-\(n)")
        }
    }

    // MARK: §3: the Dock

    func testTheDock() async throws {
        try await MainActor.run {
            let config = try XCTUnwrap(ThemeManager.shared.activeTheme).config
            XCTAssertEqual(config.dock.height, 70)
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 120))
            let dock = DockView(frame: NSRect(x: 0, y: 0, width: 1000, height: config.dock.height)); host.addSubview(dock)
            window.setContentSize(host.frame.size); window.contentView = host
            dock.rebuildItems()
            let items = dock.subviews.compactMap { $0 as? DockItemView }.sorted { $0.frame.minX < $1.frame.minX }
            XCTAssertGreaterThanOrEqual(items.count, 8)
            items.prefix(2).forEach { $0.setRunningIndicator(visible: true, theme: config) }
            for (a, b) in zip(items, items.dropFirst()) { XCTAssertLessThanOrEqual(a.frame.maxX, b.frame.minX + 0.5, "\(a.bundleID) \(b.bundleID)") }
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        try await MainActor.run { try snapshot(window.contentView!, "luna-dock") }
    }

    // MARK: §2 and §4.1: the Finder

    func testThePlacesHavePicturesOfTheirOwn() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = ["/", "/Applications", "/Users", "/System", "/Library"].map { MacLuna.iconFile(for: URL(fileURLWithPath: $0)) } + [MacLuna.iconFile(for: home), "home.png", "computer.png"]
        XCTAssertFalse(files.contains { $0 == nil })
        XCTAssertEqual(Set(files.compactMap { $0 }).count, files.count, "each can be told from the other: \(files)")
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
        for f in files.compactMap({ $0 }) { XCTAssertNotNil(theme.iconResource(f), f); XCTAssertNotNil(MacLuna.icon(f), f) }
        for (id, file) in theme.config.iconMappings { XCTAssertNotNil(theme.iconResource(file), "\(id) \(file)") }
        XCTAssertEqual(LunaToolbar.locations(of: URL(fileURLWithPath: "/Users/Shared")).map(\.path), ["/Users/Shared", "/Users", "/", "/Volumes"])
    }

    @MainActor
    func testTheFindersWindow() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Macintosh HD")
        let fm = FileManager.default
        for n in ["Applications", "Library", "System", "Users"] { try fm.createDirectory(at: dir.appendingPathComponent(n), withIntermediateDirectories: true) }
        try Data(count: 2048).write(to: dir.appendingPathComponent("Read Me.txt"))
        defer { try? fm.removeItem(at: dir) }
        let f = TigerFinder()
        f.wire(); f.go(to: dir, record: false)
        let chrome = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 746, height: 400), title: "Macintosh HD", showNav: false)
        chrome.iconImage = MacLuna.icon("harddisk.png")
        chrome.onToolbar = {}
        chrome.embed(f.view)
        chrome.windowControls = true
        let front = Front(contentRect: chrome.frame, styleMask: .borderless, backing: .buffered, defer: true); front.isReleasedWhenClosed = false
        front.contentView = chrome
        for (m, name) in [(TigerFinder.Mode.icons, "icons"), (.list, "list"), (.columns, "columns")] {
            f.setMode(m)
            chrome.layoutSubtreeIfNeeded()
            f.view.icons.collectionViewLayout?.invalidateLayout()
            f.view.icons.layoutSubtreeIfNeeded()
            try snapshot(chrome, "luna-finder-\(name)")
        }
        XCTAssertTrue(f.view.status.stringValue.hasPrefix("5 items"), f.view.status.stringValue)
        XCTAssertEqual(chrome.contentRect().minY, 31); XCTAssertEqual(chrome.contentRect().minX, 3)
        chrome.zoomed = true
        window.setContentSize(chrome.frame.size); window.contentView = chrome
        try snapshot(chrome, "luna-finder-behind")
        let about = ClassicAbout.makeView(.macOSX); front.setContentSize(about.frame.size); front.contentView = about
        try snapshot(about, "luna-about")
    }

    // MARK: The pages

    func testTheWidgetsWearTheBlueBar() throws {
        for (page, size, zoom) in [("AppFolder/AppFolder.html", NSSize(width: 460, height: 330), "zoom.png"), ("Calculator/Calculator.html", NSSize(width: 260, height: 340), "zoom-disabled.png"),
                                   ("Notepad/Notepad.html", NSSize(width: 420, height: 320), "zoom-disabled.png"), ("CPUMonitor/CPUMonitor.html", NSSize(width: 420, height: 320), "zoom.png"), ("Clock/Clock.html", NSSize(width: 240, height: 270), "zoom-disabled.png")] {
            let web = WKWebView(frame: NSRect(origin: .zero, size: size))
            window.setContentSize(size); window.contentView = web
            web.loadFileURL(Self.resources.appendingPathComponent("Widgets/" + page), allowingReadAccessTo: Self.resources)
            let end = Date().addingTimeInterval(10)
            while Date() < end, run("document.readyState==='complete'&&!!document.querySelector('.mx-title')", in: web) as? Bool != true { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            _ = run(RetroFrameTheme.widgetThemeJS("macosx") + ";1", in: web)
            let picture = run("getComputedStyle([...document.querySelectorAll('.mx-zoom')].find(e=>e.offsetWidth)).backgroundImage", in: web) as? String ?? ""
            XCTAssertTrue(picture.contains("macluna/" + zoom), "\(page): \(picture)")
            XCTAssertEqual(run("getComputedStyle([...document.querySelectorAll('.mx-cap,.mx-caption')].find(e=>e.offsetWidth)).fontWeight", in: web) as? String, "700", page)
            if let out {
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                let done = expectation(description: "picture"); var image: NSImage?
                web.takeSnapshot(with: nil) { i, _ in image = i; done.fulfill() }
                wait(for: [done], timeout: 10)
                try image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])?
                    .write(to: out.appendingPathComponent("luna-\(page.split(separator: "/")[0]).png"))
            }
        }
    }
    private func run(_ code: String, in web: WKWebView) -> Any? {
        let done = expectation(description: "js"); var out: Any?
        web.evaluateJavaScript(code) { r, e in out = r; if let e { XCTFail("\(e)") }; done.fulfill() }
        wait(for: [done], timeout: 10); return out
    }
}
