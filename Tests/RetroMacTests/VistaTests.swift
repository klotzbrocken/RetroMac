import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// Windows Vista (document 77): the ways out of the session, the 30 pt bar and its orb, who gets
/// the room, the one picture over a button and the Start menu. With RETROMAC_SNAPSHOT_DIR set the
/// bar and the menu are drawn there at 1x and 2x.
final class VistaTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private var original: Method?, saved: IMP?
    private var scale: Float = 1, userPins: URL?
    private let pins = FileManager.default.temporaryDirectory.appendingPathComponent("pins-\(UUID().uuidString).json")
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    private var asked: [String] = [], ran: [SessionCommand] = []
    private var ask = SessionCommand.ask, perform = SessionCommand.perform, canSleep = SessionCommand.canSleep

    override func setUpWithError() throws {
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        // Nothing here may reach the Mac.
        ask = SessionCommand.ask; perform = SessionCommand.perform; canSleep = SessionCommand.canSleep
        SessionCommand.ask = { [unowned self] q in asked.append(q.button); return false }
        SessionCommand.perform = { [unowned self] c in ran.append(c) }
        SessionCommand.canSleep = { true }
        scale = AppSettings.shared.dockIconScale
        let items = ["com.apple.Safari", "com.apple.mail", "com.apple.TextEdit"].enumerated().map { DockApp(bundleID: $1, customIconPath: nil, order: $0) }
        try JSONEncoder().encode(DockAppsConfig(items: items)).write(to: pins)
        userPins = AppManager.shared.useForTesting(pins)
        try use("WindowsVista")
        AppSettings.shared.dockIconScale = 1
        windows(0)
    }
    override func tearDown() {
        SuperbarPreview.shared.hide()
        if let original, let saved { method_setImplementation(original, saved) }
        SessionCommand.ask = ask; SessionCommand.perform = perform; SessionCommand.canSleep = canSleep
        MinimizedWindowTracker.shared.useForTesting(nil)
        ThemeManager.shared.useForTesting(nil)
        AppSettings.shared.dockIconScale = scale
        if let userPins { _ = AppManager.shared.useForTesting(userPins) }
        try? FileManager.default.removeItem(at: pins)
    }
    private func use(_ name: String) throws {
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/\(name).retromactheme"), isBuiltIn: true))
    }
    /// `n` windows of made-up programs; `apps` gives each its program.
    private func windows(_ n: Int, apps: (Int) -> String = { "com.example.app\($0)" }) {
        MinimizedWindowTracker.shared.useForTesting((0..<n).map {
            var e = MinimizedWindowTracker.Entry(pid: pid_t(90000 + $0), bundleID: apps($0), title: "Window \($0 + 1)", window: AXUIElementCreateApplication(pid_t(90000 + $0)))
            e.isFocused = $0 == 0; e.wid = CGWindowID(5000 + $0)
            return e
        })
    }
    private func bar(_ width: CGFloat = 1440) -> DockView {
        let k = CGFloat(AppSettings.shared.dockIconScale), over = VistaTaskbar.isOn ? VistaTaskbar.overhang * k : 0
        let view = DockView(frame: NSRect(x: 0, y: 0, width: width, height: (ThemeManager.shared.activeTheme?.config.dock.height ?? 40) * k + over))
        view.magnificationOverflow = over
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        window.setContentSize(host.frame.size); window.contentView = host; host.addSubview(view)
        view.rebuildItems()
        return view
    }
    private func buttons(_ v: DockView) -> [TaskButtonView] { v.subviews.compactMap { $0 as? TaskButtonView }.filter { !$0.isOverflow }.sorted { $0.frame.minX < $1.frame.minX } }
    private func starters(_ v: DockView) -> [DockItemView] { v.subviews.compactMap { $0 as? DockItemView }.sorted { $0.frame.minX < $1.frame.minX } }
    private func snapshot(_ view: NSView, _ name: String, over colour: NSColor = .fromHex("#3F6F7A")) throws {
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

    // MARK: A01, A02: the ways out

    func testEveryCommandDoesItselfOrNothing() {
        for c in SessionCommand.allCases { c.run() }
        // Nothing was confirmed: only sleep, which loses nothing, ran. Lock and Switch user never do.
        XCTAssertEqual(ran, [.sleep])
        XCTAssertEqual(asked, [L("Log Out"), L("Restart"), L("Shut Down")])
        SessionCommand.ask = { _ in true }
        ran = []
        for c in SessionCommand.allCases { c.run() }
        XCTAssertEqual(ran, [.logOff, .restart, .sleep, .shutDown])
    }

    func testWhatTheMacCannotDoIsGreyWithItsReasonAndHasNoSubstitute() {
        SessionCommand.canSleep = { false }
        for c in [SessionCommand.sleep, .lock, .switchUser] {
            XCTAssertNotNil(c.unavailable)
            XCTAssertFalse(c.menuItem.isEnabled)
            XCTAssertTrue(c.spoken.contains(c.unavailable!))
            c.run()
        }
        XCTAssertEqual(ran, []); XCTAssertEqual(asked, [])
        for c in [SessionCommand.logOff, .restart, .shutDown] { XCTAssertTrue(c.menuItem.isEnabled); XCTAssertNotNil(c.question) }
    }

    // MARK: A03, A14: the bar

    func testTheBarsMeasuresAtEveryFactor() throws {
        windows(2)
        for k in [0.8, 1, 1.5] as [Float] {
            AppSettings.shared.dockIconScale = k
            let v = bar(), u = CGFloat(k)
            let px = window.backingScaleFactor
            let items = starters(v), btns = buttons(v)
            XCTAssertEqual(items.map(\.bundleID).prefix(2), ["__flip3d__", "__showdesktop__"])
            XCTAssertEqual(items.count, 5)
            for (i, it) in items.enumerated() {
                XCTAssertEqual(it.frame.midX, (62 + 24 * (CGFloat(i) + 0.5)) * u, accuracy: 1 / px, "\(k)")
                XCTAssertEqual(it.frame.width - 4, 16 * u, accuracy: 1 / px)
            }
            XCTAssertEqual(btns.count, 2)
            for b in btns {
                XCTAssertEqual(b.frame.height, 26 * u, accuracy: 1 / px)
                XCTAssertEqual(b.frame.minY, 2 * u, accuracy: 1 / px)
                XCTAssertEqual(b.frame.width, 158 * u, accuracy: 1 / px)
            }
            XCTAssertEqual(btns[1].frame.minX - btns[0].frame.maxX, 4 * u, accuracy: 1.01 / px)
        }
    }

    func testTheOrbTakesClicksOnlyWhereItIsRound() {
        let v = bar()
        // Middle 30 from the left and 20 from the foot, radius 20.
        XCTAssertTrue(v.hitTest(NSPoint(x: 30, y: 20)) === v)
        XCTAssertTrue(v.hitTest(NSPoint(x: 30, y: 39)) === v)
        for p in [NSPoint(x: 12, y: 38), NSPoint(x: 48, y: 38), NSPoint(x: 400, y: 33), NSPoint(x: 1430, y: 35)] { XCTAssertNil(v.hitTest(p), "\(p)") }
    }

    // MARK: A04, A05: windows and room

    func testAProgramWithTwoWindowsHasTwoButtonsAndItsStarterStays() {
        windows(0)
        let before = starters(bar()).map(\.bundleID)
        windows(2) { _ in "com.apple.TextEdit" }
        let v = bar()
        XCTAssertEqual(starters(v).map(\.bundleID), before)
        XCTAssertEqual(buttons(v).map { $0.accessibilityLabel() }, ["Window 1", "Window 2"])
    }

    func testRoomIsTakenFromStartersThenWidthThenGroupsThenTheList() {
        typealias T = VistaTaskbar
        func strip(_ room: CGFloat, _ apps: [String], quick: Int = 8) -> T.Strip { T.strip(room: room, quick: quick, kept: 2, apps: apps) }
        let three = ["a", "b", "c"]
        let wide = strip(1200, three)
        XCTAssertEqual(wide.quick, 8); XCTAssertEqual(wide.width, 158); XCTAssertEqual(wide.places.count, 3)
        // Starters first: the buttons keep their width while there is a starter to fold away.
        let less = strip(620, three)
        XCTAssertLessThan(less.quick, 8); XCTAssertEqual(less.width, 158)
        // Then the width, alike for all.
        let narrow = strip(400, three)
        XCTAssertEqual(narrow.quick, 2); XCTAssertLessThan(narrow.width, 158); XCTAssertEqual(narrow.places.count, 3)
        // Then the program with the most windows becomes one button, the others stay.
        let many = (0..<20).map { $0 < 12 ? "a" : $0 < 16 ? "b" : "c\($0)" }
        let grouped = strip(900, many)
        XCTAssertEqual(grouped.places.first?.windows, Array(0..<12)); XCTAssertEqual(grouped.places.count, 9); XCTAssertEqual(grouped.rest, [])
        // At last the list behind the arrow, and nobody is lost.
        let single = strip(500, (0..<20).map { "x\($0)" })
        XCTAssertFalse(single.rest.isEmpty)
        for s in [wide, less, narrow, grouped, single] {
            XCTAssertEqual((s.places.flatMap(\.windows) + s.rest).sorted(), Array(0..<(s.places.flatMap(\.windows) + s.rest).count))
        }
        XCTAssertEqual(single.places.flatMap(\.windows).count + single.rest.count, 20)
        // Never past the end, and back as it was when there is room again.
        for room in stride(from: CGFloat(60), through: 1600, by: 7) {
            for apps in [three, many, (0..<20).map { "x\($0)" }] {
                let s = strip(room, apps), n = CGFloat(s.places.count)
                let used = (s.quick > 0 || 8 > s.quick ? CGFloat(s.quick) * T.quickCell + (s.quick < 8 ? T.more : 0) + T.groupGap : 0)
                    + (n > 0 ? n * (s.width + T.gap) - T.gap : 0) + (s.rest.isEmpty ? 0 : T.more + (n > 0 ? T.gap : 0))
                XCTAssertLessThanOrEqual(used, max(room, T.more * 2 + T.groupGap) + 0.01, "\(room) \(apps.count)")
            }
        }
        XCTAssertEqual(strip(1200, three), wide)
    }

    func testTwentyWindowsNeverReachTheClock() throws {
        windows(20) { $0 < 9 ? "com.apple.TextEdit" : "com.example.app\($0)" }
        for width in [1440, 1366, 900] as [CGFloat] {
            let v = bar(width)
            let clock = try XCTUnwrap((v.accessibilityChildren() ?? []).compactMap { $0 as? AccessibleHotspot }.first { ($0.accessibilityLabel() ?? "").hasPrefix("Clock") })
            let frame = window.convertFromScreen(clock.accessibilityFrame())
            let last = v.subviews.compactMap { $0 as? TaskButtonView }.map(\.frame.maxX).max() ?? 0
            XCTAssertLessThan(last, frame.minX)
            XCTAssertEqual(frame.maxX, width, accuracy: 0.5)
            let group = try XCTUnwrap(buttons(v).first { $0.isGroup })
            XCTAssertTrue((group.accessibilityLabel() ?? "").hasPrefix("9 "))
            if width == 900 { try snapshot(v, "vista-bar-20") }
        }
    }

    // MARK: A06: one picture

    func testOnlyTheWindowUnderThePointerGetsAPicture() {
        windows(3)
        let v = bar(), b = buttons(v), preview = SuperbarPreview.shared
        func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        // Twenty quick changes: none is shown on the way.
        for i in 0..<20 { b[i % 3].onHover?(true); wait(0.02); XCTAssertFalse(preview.isVisible); b[i % 3].onHover?(false) }
        wait(0.6)
        XCTAssertFalse(preview.isVisible)
        b[1].onHover?(true); wait(0.6)
        XCTAssertEqual(preview.owner, "window:5001")
        // Its window ends: the picture goes with it.
        windows(1); v.rebuildItems()
        XCTAssertFalse(preview.isVisible)
        // It ends before the wait is over: nothing comes.
        windows(3); v.rebuildItems()
        buttons(v)[2].onHover?(true); wait(0.1); windows(2); wait(0.5)
        XCTAssertFalse(preview.isVisible)
    }

    // MARK: A10: Windows 7 is another theme

    func testPeekAndTheSuperbarAreWindowsSevensAlone() throws {
        windows(2)
        for (theme, vista) in [("WindowsVista", true), ("Windows7", false), ("WindowsVista", true)] {
            try use(theme)
            XCTAssertEqual(RetroFrameTheme.isVista, vista); XCTAssertEqual(RetroFrameTheme.isSeven, !vista)
            XCTAssertEqual(RetroFrameTheme.key(), "win7")
            let v = bar()
            let peek = Mirror(reflecting: v).descendant("peekFrame") as? NSRect
            XCTAssertEqual(peek?.isEmpty, vista, theme)
            XCTAssertEqual(buttons(v).contains { $0.windowCount != nil }, !vista, theme)
            if vista { try snapshot(v, "vista-bar") }
        }
    }

    // MARK: A07: the Start menu

    func testTheMenusMeasures() {
        let m = VistaStartMenu.measure(unit: 1, room: 870)
        XCTAssertEqual(m.body, 514); XCTAssertEqual(m.rows, 11); XCTAssertEqual(m.foot, 13)
        // At every factor search and buttons stand 3 clear of the orb, and the body fits the screen.
        for (k, room) in [(0.8, 744), (1, 738), (1.5, 723), (2, 500), (1, 400)] as [(CGFloat, CGFloat)] {
            let m = VistaStartMenu.measure(unit: k, room: room)
            XCTAssertGreaterThanOrEqual(m.foot, VistaTaskbar.overhang * k + 3)
            XCTAssertLessThanOrEqual(m.body + VistaStartMenu.overhang, room)
        }
    }

    func testTheMenuHasNoJumpListsAndKeepsTheSearchOnAClick() throws {
        var closed = false
        typealias MI = StartMenuPanel.MenuItem
        func program(_ t: String, _ id: String) -> MI { MI(title: t, icon: ThemeManager.shared.icon(for: id, size: 32), action: {}, bundleID: id) }
        let left = [program("Internet Explorer", "com.apple.Safari"), program("Windows Mail", "com.apple.mail"), MI(separator: true)]
            + (0..<9).map { program("Program \($0 + 1)", "com.apple.TextEdit") }
        let icons = Self.resources.appendingPathComponent("Themes/WindowsVista.retromactheme/icons")
        func place(_ t: String, _ i: String) -> MI { MI(title: t, icon: NSImage(contentsOf: icons.appendingPathComponent("vista_\(i).png")), action: {}) }
        let right = [MI(title: "Maik", action: {})] + ["Documents", "Pictures", "Music", "Games", "Recent Items", "Computer", "Network", "Control Panel", "Default Programs", "Windows Sidebar", "Help and Support"].map { place($0, "computer") }
        let sheet = NSImage(contentsOf: icons.appendingPathComponent("startvista.png"))
        let orb = sheet.map { s in NSImage(size: NSSize(width: 128, height: 128), flipped: false) { r in s.draw(in: r, from: NSRect(x: 0, y: 0, width: s.size.width, height: s.size.height / 3), operation: .copy, fraction: 1); return true } }
        let data = StartMenuPanel.XPMenuData(leftItems: left, rightItems: right, allProgramsItems: (0..<25).map { program("App \($0)", "com.apple.TextEdit") }, allProgramsAction: nil,
                                             logOffAction: nil, shutDownAction: nil, userName: "Maik", logOffIcon: nil, shutDownIcon: nil,
                                             shutDownOptions: SessionCommand.allCases.map(\.menuItem), vista: .init(unit: 1, orb: orb))
        let (menu, type) = StartMenuPanel.aeroViewForTesting(data, room: 870) { closed = true }
        window.setContentSize(menu.frame.size); window.contentView = menu
        XCTAssertEqual(menu.frame.size, NSSize(width: 406, height: 538))
        func parts() -> [AccessibleHotspot] { (menu.accessibilityChildren() ?? []).compactMap { $0 as? AccessibleHotspot } }
        func press(_ prefix: String) throws { _ = try XCTUnwrap(parts().first { ($0.accessibilityLabel() ?? "").hasPrefix(prefix) }, prefix).accessibilityPerformPress() }
        func labels() -> [String] { parts().compactMap { $0.accessibilityLabel() } }
        XCTAssertFalse(labels().contains { $0.hasSuffix("recent items") })
        XCTAssertEqual(labels().filter { $0.hasPrefix("Program ") }.count, 9)
        for l in ["Internet Explorer", "Help and Support", "All Programs", "Start Search", "Sleep", "Lock", "Power options"] { XCTAssertTrue(labels().contains { $0.hasPrefix(l) }, l) }
        try snapshot(menu, "vista-menu")
        try press("All Programs")
        XCTAssertTrue(labels().contains("Back")); XCTAssertEqual(labels().filter { $0.hasPrefix("App ") }.count, 22)
        try snapshot(menu, "vista-programs")
        try press("Back")
        XCTAssertTrue(labels().contains("Program 9"))
        // The locked button says why and leaves the menu open; nothing ran.
        try press("Lock")
        XCTAssertFalse(closed); XCTAssertEqual(ran, []); XCTAssertEqual(asked, [])
        type("zz")
        XCTAssertTrue(labels().contains("Search: zz"))
        try press("Search: zz")
        XCTAssertTrue(labels().contains("Search: zz"), "a click in the text keeps it")
        try press("Clear search")
        XCTAssertTrue(labels().contains("Start Search"))
        try press("Sleep")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(ran, [.sleep]); XCTAssertTrue(closed)
    }

    // MARK: A08: Computer

    private let drives: [[String: Any]] = [
        ["name": "Macintosh HD (C:)", "path": "/", "folder": true, "icon": "drive", "size": -1, "type": "Local Disk", "mod": 0, "total": Int64(100_000_000_000), "freeBytes": Int64(39_700_000_000)],
        ["name": "Server (D:)", "path": "/Volumes/Server", "folder": true, "icon": "netdrive", "size": -1, "type": "Network Drive", "mod": 0, "total": Int64(0), "freeBytes": Int64(0)],
        ["name": "DVD (E:)", "path": "/Volumes/DVD", "folder": true, "icon": "cd", "size": -1, "type": "CD-ROM Disc", "mod": 0, "total": Int64(0), "freeBytes": Int64(0)],
        ["name": "Control Panel", "path": "", "special": "control", "folder": false, "icon": "control", "size": -1, "type": "System Folder", "mod": 0]]

    func testComputerGroupsTheDrivesThereAre() {
        let all = ExplorerListing.vistaComputer(["items": drives])["items"] as? [[String: Any]] ?? []
        XCTAssertEqual(all.map { $0["group"] as? String }, ["Hard Disk Drives", "Devices with Removable Storage", "Network Location"])
        let one = ExplorerListing.vistaComputer(["items": Array(drives.prefix(1))])["items"] as? [[String: Any]] ?? []
        XCTAssertEqual(one.count, 1)
        // This Mac's own page has its startup disk, with the space the volume reports.
        let mine = ExplorerListing.vistaComputer(ExplorerListing.myComputer())["items"] as? [[String: Any]] ?? []
        XCTAssertEqual(mine.first?["path"] as? String, "/")
        XCTAssertGreaterThan(mine.first?["total"] as? Int64 ?? 0, 0)
    }

    func testARemovedDiskTakesOnlyItsOwnWindowsAlong() {
        let disk = URL(fileURLWithPath: "/Volumes/Stick")
        XCTAssertTrue(ExplorerListing.isOn(URL(fileURLWithPath: "/Volumes/Stick/a/b"), volume: disk))
        XCTAssertTrue(ExplorerListing.isOn(disk, volume: disk))
        for other in [URL(fileURLWithPath: "/Volumes/Stick 2/a"), URL(fileURLWithPath: "/Users"), ExplorerListing.place("recent")] { XCTAssertFalse(ExplorerListing.isOn(other, volume: disk)) }
        XCTAssertFalse(ExplorerListing.isOn(nil, volume: disk))
    }

    func testTheExplorerPage() throws {
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 830, height: 538))
        window.setContentSize(web.frame.size); window.contentView = web
        web.loadFileURL(Self.resources.appendingPathComponent("Widgets/Explorer/Explorer.html"), allowingReadAccessTo: Self.resources)
        func js(_ code: String) -> Any? {
            let done = expectation(description: "js"); var out: Any?
            web.evaluateJavaScript(code) { r, e in out = r; if let e { XCTFail("\(e)") }; done.fulfill() }
            wait(for: [done], timeout: 10); return out
        }
        let loaded = Date().addingTimeInterval(10)
        while Date() < loaded, js("typeof window.render==='function'&&document.readyState==='complete'") as? Bool != true { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        _ = js("window.sent=[]; post=function(m){sent.push(m)}; 1")
        _ = js(RetroFrameTheme.widgetThemeJS("win7") + ";1"); _ = js("window.setSeven(true,true);window.setView('icons');1")
        WindowsAppearance.forced = WindowsAppearance(.vista); defer { WindowsAppearance.forced = nil }
        _ = js(WindowsAppearance.widgetJS("win7") + ";1")
        var page: [String: Any] = ["path": "", "free": "", "canBack": true, "canForward": false, "undo": ["can": false, "title": "Undo"], "icons": [:] as [String: Any], "select": [] as [String],
                                   "history": [["name": "Computer", "step": 0], ["name": "Documents", "step": -1]]]
        page.merge(["items": drives]) { $1 }; page.merge(ExplorerListing.seven(nil, searchIn: "", libraries: false)) { $1 }; page.merge(ExplorerListing.vistaComputer(page)) { $1 }
        page["machine"] = ["name": "RETRO-PC", "lines": ["Processor: Apple M1", "Memory: 16 GB"]]
        func render() throws { _ = js("window.render(\(String(decoding: try JSONSerialization.data(withJSONObject: page), as: UTF8.self)));1") }
        func shoot(_ name: String) throws {
            guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
            let done = expectation(description: "picture"); var image: NSImage?
            web.takeSnapshot(with: nil) { i, _ in image = i; done.fulfill() }
            wait(for: [done], timeout: 10)
            let rep = try XCTUnwrap(image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
        try render()
        XCTAssertEqual(js("[...document.querySelectorAll('.grp')].map(g=>g.textContent).join('|')") as? String, "Hard Disk Drives (1)|Devices with Removable Storage (1)|Network Location (1)")
        XCTAssertEqual(js("document.querySelectorAll('.bar7').length") as? Int, 1, "no bar where the space is unknown")
        XCTAssertEqual(js("$('w7side').offsetWidth") as? Int, 168)
        XCTAssertTrue((js("$('w7det').textContent") as? String ?? "").contains("RETRO-PC"))
        XCTAssertEqual(js("[...document.querySelectorAll('#w7side .nv')].filter(n=>n.offsetHeight).length") as? Int, 0, "no rows or gaps of 7's")
        try shoot("vista-explorer")
        // One drive chosen: its own numbers, unknown ones said to be unknown.
        _ = js("sel=new Set(['/Volumes/DVD']);draw();1")
        XCTAssertTrue((js("$('w7det').textContent") as? String ?? "").contains("Space free: Unknown"))
        _ = js("sel=new Set();document.querySelector('.grp').onmousedown({stopPropagation(){}});1")
        XCTAssertEqual(js("document.querySelectorAll('#list .it').length") as? Int, 2)
        // History, the folder tree and the disk that went.
        _ = js("$('w7hist').dispatchEvent(new MouseEvent('mousedown',{bubbles:true}));document.querySelectorAll('#ctx .mi')[1].click();1")
        XCTAssertEqual(js("JSON.stringify(sent.pop())") as? String, #"{"a":"history","step":-1}"#)
        _ = js("$('vfold').click();1")
        XCTAssertEqual(js("JSON.stringify(sent.pop())") as? String, #"{"a":"folders","open":true}"#)
        page["folders"] = true; page["gone"] = "\u{201C}Stick\u{201D} was removed."
        page["tree"] = [["name": "Desktop", "path": "/d", "depth": 0, "icon": "desktop"], ["name": "Computer", "path": "", "depth": 1, "icon": "computer", "cur": true],
                        ["name": "Macintosh HD (C:)", "path": "/", "depth": 2, "icon": "drive", "kids": true, "open": true], ["name": "Users", "path": "/Users", "depth": 3, "icon": "folder", "kids": true, "open": false]]
        try render()
        XCTAssertGreaterThan(js("$('vtree').offsetHeight") as? Int ?? 0, 60)
        XCTAssertEqual(js("$('w7head').textContent") as? String, "\u{201C}Stick\u{201D} was removed.")
        _ = js("window.setMax(true,0);1")
        try shoot("vista-explorer-max")
        // Windows 7 keeps its own.
        _ = js("window.setSeven(true,false);1")
        XCTAssertEqual(js("$('vlinks').offsetHeight+$('v1').offsetHeight") as? Int, 0)
        XCTAssertGreaterThan(js("document.querySelector('#w7side .nv').offsetHeight") as? Int ?? 0, 0)
    }

    // MARK: A09: the window frame

    func testAFreshVistaIsItsDefaultGlass() throws {
        let defaults = WindowsAppearance.defaults, on = AppSettings.shared.dockEnabled
        let name = "vista-\(UUID().uuidString)"
        WindowsAppearance.defaults = try XCTUnwrap(UserDefaults(suiteName: name)); AppSettings.shared.dockEnabled = true
        defer { WindowsAppearance.defaults.removePersistentDomain(forName: name); WindowsAppearance.defaults = defaults; AppSettings.shared.dockEnabled = on }
        XCTAssertNil(WindowsAppearance.chosen(.vista))
        let fresh = try XCTUnwrap(WindowsAppearance.active)
        WindowsAppearance.save(WindowsAppearance(.vista))
        XCTAssertEqual(fresh, WindowsAppearance.active)
        // 7 stays as it was until its user chooses.
        try use("Windows7")
        XCTAssertNil(WindowsAppearance.active)
    }

    func testTheTitleBarNormalInactiveMaximisedAndBasic() throws {
        defer { WindowsAppearance.forced = nil }
        for (i, (front, zoomed, basic)) in [(true, false, false), (false, false, false), (true, true, false), (true, false, true)].enumerated() {
            var a = WindowsAppearance(.vista); a.basic = basic; WindowsAppearance.forced = a
            let look = try XCTUnwrap(AeroLook.current)
            let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: 420, height: TitleBarOverlayController.stripHeight(.aero)))
            v.configure(style: .aero, title: "Untitled \u{2014} TextEdit", icon: nil, isFront: front, lights: [:], deadZoneWidth: 0, zoomed: zoomed)
            try snapshot(v, "vista-title\(i)", over: .fromHex("#3F8F9A"))
            let text = look.titleAttributes(VistaTaskbar.font(12), active: front, zoomed: zoomed)
            let colour = try XCTUnwrap((text[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB))
            XCTAssertEqual(colour.redComponent > 0.9, zoomed)
            if !front { XCTAssertEqual(colour.blueComponent, 0x54 / 255, accuracy: 0.01) }
            XCTAssertEqual((text[.shadow] as? NSShadow)?.shadowBlurRadius, zoomed || basic ? nil : 12)
        }
        XCTAssertEqual(AeroLook.buttonSize(.close).width, 47)
        try use("Windows7")
        XCTAssertEqual(AeroLook.buttonSize(.close).width, 29)
    }

    // MARK: A11: new and existing profiles

    func testOnlyANewProfileStartsWithTheRecycleBinAlone() throws {
        var config = try XCTUnwrap(ThemeManager.shared.activeTheme?.config)
        config.id = "test.vista.\(UUID().uuidString)"
        let key = config.settingsKey
        defer { UserDefaults.standard.removeObject(forKey: "desktopCustom.\(key)") }
        DesktopStore.seedVista(config)
        let removed = DesktopStore.load(theme: key).removed
        XCTAssertEqual((config.desktopIcons ?? []).map(\.name).filter { !removed.contains($0) }, ["Recycle Bin"])
        // Somebody's own desktop is never touched, an empty record included.
        var own = DesktopStore.ThemeCustom(); own.positions = ["TV": [10, 20]]; own.removed = ["Paint"]
        DesktopStore.save(own, theme: key)
        DesktopStore.seedVista(config)
        XCTAssertEqual(DesktopStore.load(theme: key).removed, ["Paint"]); XCTAssertEqual(DesktopStore.load(theme: key).positions["TV"], [10, 20])
    }
}
