import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// Windows XP · Aqua: who gets the room on the bar, the tray, the Start menu's two columns, the
/// Explorer's page and where a window flies. With RETROMAC_SNAPSHOT_DIR set everything is drawn
/// there at 1x and 2x.
final class XPAquaTests: XCTestCase {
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
        let items = ["com.apple.Safari", "com.apple.mail", "com.apple.TextEdit", "com.apple.QuickTimePlayerX", "com.apple.calculator"].enumerated()
            .map { DockApp(bundleID: $1, customIconPath: nil, order: $0) }
        try JSONEncoder().encode(DockAppsConfig(items: items)).write(to: pins)
        userPins = AppManager.shared.useForTesting(pins)
        try use("WindowsXP-Aqua")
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
            var e = MinimizedWindowTracker.Entry(pid: pid_t(90000 + $0), bundleID: apps($0), title: $0 == 0 ? "My Computer" : "Window \($0 + 1)", window: AXUIElementCreateApplication(pid_t(90000 + $0)))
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
    private func snapshot(_ view: NSView, _ name: String, over colour: NSColor = .fromHex("#4A7FC0")) throws {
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

    // MARK: A01: the Start menu

    private func menu(_ onDismiss: @escaping () -> Void = {}) -> XPAquaStartMenuView {
        typealias MI = StartMenuPanel.MenuItem
        func icon(_ f: String) -> NSImage? { ThemeManager.shared.activeTheme?.iconResource(f).flatMap { XPAqua.icon(contentsOf: $0) } }
        let rule = MI(separator: true)
        let left = [MI(title: "Internet", icon: icon("safari.png"), action: {}), MI(title: "E-mail", icon: icon("mail.png"), action: {}), MI(title: "Notepad", icon: icon("textedit.png"), action: {}), rule,
                    MI(title: "RetroMac Settings", icon: icon("systempreferences.png"), action: {}), MI(title: "Task Manager", icon: icon("task-manager.png"), action: {}), MI(title: "Help and Support", icon: icon("help.png"), action: {})]
        let right = [MI(title: "My Computer", icon: icon("finder.png"), action: {}), MI(title: "My Documents", icon: icon("documents.png"), action: {}), MI(title: "My Pictures", icon: icon("pictures.png"), action: {}),
                     MI(title: "My Music", icon: icon("music.png"), submenuItems: [MI(title: "Stream", action: {})]), MI(title: "Shared Documents", icon: icon("shared.png"), action: {}), rule,
                     MI(title: "Control Panel", icon: icon("systempreferences.png"), action: {}), MI(title: "Network", icon: icon("networkutility.png"), action: {}), rule,
                     MI(title: "Search…", icon: icon("sherlock.png"), action: {}), MI(title: "Run…", icon: icon("terminal.png"), action: {})]
        let data = StartMenuPanel.XPMenuData(leftItems: left, rightItems: right, allProgramsItems: (0..<20).map { MI(title: "App \($0)", icon: icon("generic.png"), action: {}) }, allProgramsAction: nil,
                                             logOffAction: { [unowned self] in ran.append(.logOff) }, shutDownAction: { [unowned self] in ran.append(.shutDown) }, userName: "Guest", logOffIcon: nil, shutDownIcon: nil)
        let v = XPAquaStartMenuView(data: data); v.onDismiss = onDismiss
        window.setContentSize(v.frame.size); window.contentView = v
        return v
    }

    func testTheMenusColumnsStandClearOfEachOther() throws {
        let v = menu()
        XCTAssertEqual(v.frame.width, 395, accuracy: 4)
        XCTAssertEqual(v.frame.height, 290, accuracy: 30)
        for (i, a) in v.rects.enumerated() { for b in v.rects[(i + 1)...] { XCTAssertFalse(a.rect.intersects(b.rect), "\(a.row) \(b.row)") } }
        XCTAssertTrue(v.rects.allSatisfy { v.bounds.contains($0.rect) })
        XCTAssertEqual(v.rect(of: .allPrograms).maxY, v.rects.filter { if case .right = $0.row { return true }; return false }.map(\.rect.maxY).max())
        v.setKeyHighlight(try XCTUnwrap(v.rects.firstIndex { $0.row == .allPrograms }))
        try snapshot(v, "aqua-menu")
    }

    func testTheKeysCrossTheColumnsAndTheFootRunsOnce() throws {
        var closed = 0
        let v = menu { closed += 1 }
        func at() -> String? { v.keyHighlight.map { v.keyRows[$0].label } }
        v.setKeyHighlight(0); XCTAssertEqual(at(), "Internet")
        v.keyForward(); XCTAssertEqual(at(), "My Computer")
        v.keyForward(); XCTAssertEqual(at(), "My Computer", "nothing further right")
        v.keyBack(); XCTAssertEqual(at(), "Internet")
        XCTAssertEqual(v.keyRows.suffix(2).map(\.label), ["Log Out Guest…", "Shut Down…"])
        XCTAssertTrue(v.keyRows.first { $0.label == "All Programs" }!.submenu)
        v.activateKeyRow(v.rects.count - 1)
        XCTAssertEqual(ran, [.shutDown]); XCTAssertEqual(closed, 1)
        let spoken = (v.accessibilityChildren() ?? []).compactMap { ($0 as? AccessibleHotspot)?.accessibilityLabel() }
        XCTAssertEqual(spoken.count, v.rects.count); XCTAssertTrue(spoken.contains("Shared Documents"))
    }

    func testAListBesideTheMenuLeavesItFreeAndStaysOnTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let menu = NSRect(x: 0, y: 36, width: 396, height: 290), row = NSRect(x: 0, y: 96, width: 197, height: 23)
        let f = SubmenuContentView.aquaPlace(size: NSSize(width: 214, height: 200), row: row, menu: menu, screen: screen)
        XCTAssertEqual(f.minX, menu.maxX - 1); XCTAssertEqual(f.minY, 36, "down to the menu's foot"); XCTAssertEqual(f.height, 200)
        let tall = SubmenuContentView.aquaPlace(size: NSSize(width: 214, height: 4000), row: row, menu: menu, screen: screen)
        XCTAssertEqual(tall.height, screen.maxY - menu.minY); XCTAssertTrue(screen.contains(tall))
        let edge = NSRect(x: 1040, y: 36, width: 396, height: 290)
        let left = SubmenuContentView.aquaPlace(size: NSSize(width: 214, height: 200), row: row, menu: edge, screen: screen)
        XCTAssertEqual(left.maxX, edge.minX + 1)
        for (w, h) in [(1280, 720), (1366, 768), (1440, 900)] {
            let s = NSRect(x: 0, y: 0, width: w, height: h - 25)
            XCTAssertTrue(s.contains(SubmenuContentView.aquaPlace(size: NSSize(width: 420, height: 900), row: row, menu: menu, screen: s)), "\(w)")
        }
    }

    /// Marc's video: the way to the list led over Run…, which closed it at once.
    func testAllProgramsLiesOnTheRightColumnAndOutlivesACrossedRow() throws {
        window.setFrameOrigin(try XCTUnwrap(NSScreen.main).visibleFrame.origin)   // clear of the Mac's Dock
        for kind in [XPAquaStartMenuView.self, XPBeOSStartMenuView.self] {
            let v = kind.init(data: menu().data)
            var at = NSPoint(x: -9999, y: -9999)
            v.pointer = { at }
            window.setContentSize(v.frame.size); window.contentView = v
            func move(_ row: XPAquaStartMenuView.Row) throws {
                let r = v.rect(of: row), p = v.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
                v.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
            }
            func wait() { RunLoop.main.run(until: Date() + XPAquaStartMenuView.menuShowDelay + 0.15) }

            try move(.allPrograms)
            XCTAssertNil(v.submenuPanel, "not before the delay")
            wait()
            let list = try XCTUnwrap(v.submenuPanel), row = window.convertToScreen(v.convert(v.rect(of: .allPrograms), to: nil))
            XCTAssertEqual(list.frame.minX, row.maxX - 1, accuracy: 1, "no row between")
            XCTAssertEqual(list.frame.minY, row.minY, accuracy: 1, "the ways out below stay free")

            try move(.left(0)); XCTAssertNotNil(v.submenuPanel, "a row crossed")
            try move(.allPrograms); wait(); XCTAssertTrue(v.submenuPanel === list, "and back")
            try move(.left(0)); at = NSPoint(x: list.frame.midX, y: list.frame.midY); wait()
            XCTAssertTrue(v.submenuPanel === list, "the pointer is in the list"); XCTAssertEqual(v.selected, .allPrograms)
            at = NSPoint(x: -9999, y: -9999)
            try move(.left(0)); wait(); XCTAssertNil(v.submenuPanel, "resting on a row closes it")

            v.choose(.allPrograms); XCTAssertNotNil(v.submenuPanel, "a click opens at once")
            v.dismissSubmenu()
            try move(.allPrograms); v.dismissSubmenu(); wait(); XCTAssertNil(v.submenuPanel, "nothing opens after the menu has gone")
        }
    }

    /// Marc's second mail: under plain Windows XP the list never came, as it opened on a click alone.
    func testPlainXPOpensAllProgramsUnderARestingPointer() throws {
        window.setFrameOrigin(try XCTUnwrap(NSScreen.main).visibleFrame.origin)
        let v = XPStartMenuContentView(data: menu().data)
        var at = NSPoint(x: -9999, y: -9999)
        v.pointer = { at }
        window.setContentSize(v.fittingSize); window.contentView = v
        let row = v.allProgramsRect()
        let programs = NSPoint(x: row.midX, y: row.midY), above = NSPoint(x: row.midX, y: row.maxY + 10)
        func move(_ p: NSPoint, _ type: NSEvent.EventType = .mouseMoved) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        }
        func wait() { RunLoop.main.run(until: Date() + XPAquaStartMenuView.menuShowDelay + 0.15) }

        v.mouseMoved(with: try move(programs)); XCTAssertNil(v.submenuPanel, "not before the delay")
        wait()
        let list = try XCTUnwrap(v.submenuPanel)
        v.mouseDown(with: try move(programs, .leftMouseDown)); XCTAssertTrue(v.submenuPanel === list, "a click leaves it open")

        v.mouseMoved(with: try move(above)); at = NSPoint(x: list.frame.midX, y: list.frame.midY); wait()
        XCTAssertTrue(v.submenuPanel === list, "the pointer is in the list")
        at = NSPoint(x: -9999, y: -9999)
        v.mouseMoved(with: try move(above)); wait(); XCTAssertNil(v.submenuPanel, "resting on a row closes it")

        v.mouseDown(with: try move(programs, .leftMouseDown)); XCTAssertNotNil(v.submenuPanel, "a click opens at once")
        v.dismissSubmenu()
        v.mouseMoved(with: try move(programs)); v.dismissSubmenu(); wait(); XCTAssertNil(v.submenuPanel, "nothing opens after the menu has gone")
    }

    func testAWhiteListWithStatesShortcutsAndDisabledRows() throws {
        typealias MI = StartMenuPanel.MenuItem
        var items = [MI(title: "Wi-Fi: connected"), MI(separator: true), MI(title: "Window 4", action: {}), MI(title: "Window 5", action: {}), MI(title: "More", submenuItems: [MI(title: "x", action: {})])]
        items[0].isEnabled = false; items[2].isChecked = true; items[3].detail = "minimized"
        XCTAssertEqual(items[3].spoken, "Window 5, minimized")
        let (v, size) = SubmenuContentView.aqua(items)
        XCTAssertEqual(size.height, 10 + 9 + 4 * 22)
        window.setContentSize(size); window.contentView = v
        v.setKeyHighlight(3)
        try snapshot(v, "aqua-list")
    }

    func testTheQuestionIsAquasAndCancelChangesNothing() throws {
        for kind in [XPSessionDialog.Kind.turnOff, .logOff] {
            XPSessionDialog.shared.show(kind)
            let v = try XCTUnwrap(XPSessionDialog.shared.view as? AquaSessionView)
            XCTAssertEqual(v.focus, v.buttons.count - 1); XCTAssertEqual(v.buttons.last?.label, "Cancel")
            XCTAssertEqual(v.buttons.first?.label, kind == .turnOff ? "Restart" : "Switch User")
            for (i, b) in v.buttons.enumerated() { XCTAssertTrue(v.bounds.contains(b.frame)); for c in v.buttons[(i + 1)...] { XCTAssertFalse(b.frame.intersects(c.frame)) } }
            try snapshot(v, kind == .turnOff ? "aqua-shutdown" : "aqua-logout")
            v.buttons.last?.press()
            XCTAssertFalse(XPSessionDialog.shared.isVisible)
        }
        XCTAssertEqual(ran, [])
        XPSessionDialog.shared.show(.turnOff)
        XPSessionDialog.shared.view?.buttons.first { $0.label == "Restart" }?.press()
        XCTAssertEqual(ran, [.restart])
    }

    // MARK: A02: the taskbar

    func testRoomIsTakenFromStartersThenFromWholeWindows() {
        typealias A = XPAqua
        XCTAssertEqual(A.strip(room: 1200, quick: 5, windows: 3), .init(quick: 5, visible: 3, width: 160, overflow: false))
        for windows in [0, 1, 3, 15, 30] {
            for quick in [0, 3, 8] {
                for room in stride(from: CGFloat(40), through: 1700, by: 9) {
                    let s = A.strip(room: room, quick: quick, windows: windows)
                    let starters = CGFloat(s.quick) * A.quickCell + (s.quick < quick ? A.more : 0)
                    let used = (starters > 0 ? starters + A.groupGap : 0) + (s.visible > 0 ? CGFloat(s.visible) * (s.width + A.gap) - A.gap : 0)
                        + (s.overflow ? A.more + (s.visible > 0 ? A.gap : 0) : 0)
                    if room > 150 { XCTAssertLessThanOrEqual(used, room + 0.01, "\(room) \(quick) \(windows)") }
                    if s.visible > 0 { XCTAssertGreaterThanOrEqual(s.width, A.minButton, "only whole buttons: \(room) \(windows)"); XCTAssertLessThanOrEqual(s.width, A.maxButton) }
                    XCTAssertEqual(s.overflow, s.visible < windows)
                }
            }
        }
    }

    func testEveryWindowHasItsOwnButtonAndNoneReachesTheClock() throws {
        for (width, n) in [(1280, 15), (1366, 15), (1440, 15), (1440, 30), (2560, 30), (700, 4)] as [(CGFloat, Int)] {
            windows(n, minimized: [1], apps: { $0 < 9 ? "com.apple.TextEdit" : "com.example.app\($0)" })
            let v = bar(width), b = buttons(v)
            let clock = try XCTUnwrap((v.accessibilityChildren() ?? []).compactMap { $0 as? AccessibleHotspot }.first { ($0.accessibilityLabel() ?? "").hasPrefix("Show hidden") })
            XCTAssertLessThan(all(v).map(\.frame.maxX).max() ?? 0, window.convertFromScreen(clock.accessibilityFrame()).minX)
            let more = all(v).first { ($0.toolTip ?? "").hasPrefix("More windows") }
            XCTAssertEqual(more != nil, b.count < n)
            if let t = more?.toolTip { XCTAssertEqual(t, "More windows (\(n - b.count))") }
            XCTAssertFalse(b.contains { $0.windowCount != nil }, "no grouping")
            for (x, y) in zip(b, b.dropFirst()) { XCTAssertLessThanOrEqual(x.frame.maxX, y.frame.minX) }
            if b.count > 1 { XCTAssertTrue(b[1].isAway); XCTAssertFalse(b[0].isAway) }
        }
    }

    func testTheBarAt1xAnd2x() throws {
        windows(3, minimized: [2])
        let v = bar()
        XCTAssertEqual(buttons(v).map(\.frame.height), [28, 28, 28])
        XCTAssertEqual(buttons(v).map(\.frame.width), [160, 160, 160])
        try snapshot(v, "aqua-bar")
        windows(30)
        try snapshot(bar(1280), "aqua-bar-30")
    }

    /// » stands in for the windows behind it and for no other.
    func testAWindowFliesToItsOwnButtonOnly() throws {
        windows(30)
        let v = bar(1280)
        let shown = buttons(v).count
        func rect(_ i: Int) -> NSRect? { v.taskButtonScreenRect(for: AXUIElementCreateApplication(pid_t(90000 + i))) }
        window.orderBack(nil); defer { window.orderOut(nil) }
        let all = (0..<30).compactMap(rect)
        XCTAssertEqual(all.count, 30)
        XCTAssertEqual(all.filter { $0.width < 30 }.count, 30 - shown); XCTAssertEqual(Set(all.filter { $0.width < 30 }.map(\.minX)).count, 1)
        XCTAssertEqual(Set(all.filter { $0.width > 30 }.map(\.minX)).count, shown, "each its own")
        XCTAssertNil(rect(99), "a window the bar does not know has no target")
        XCTAssertFalse(MinimizeZoom.intoDockIcon); XCTAssertFalse(MinimizeZoom.windowIntoButton); XCTAssertTrue(MinimizeZoom.wanted)
        XCTAssertNil(v.taskButtonScreenRect(forOwn: window))
    }

    /// Nothing to fly with: what was asked for happens at once and once, and nothing stays.
    func testWithoutATargetTheWindowJustGoes() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: .borderless, backing: .buffered, defer: true)
        var done: [Bool] = []
        MinimizeZoom.shared.fly(w, out: true) { done.append($0) }
        MinimizeZoom.shared.fly(w, out: false) { done.append($0) }
        XCTAssertEqual(done, [true, false]); XCTAssertFalse(MinimizeZoom.shared.flies(w))
        XCTAssertFalse(MinimizeZoom.shared.clickedInFlight(4711))
    }

    func testTheGenieEndsInsideAWideButton() {
        let window = CGRect(x: 300, y: 250, width: 900, height: 500), button = CGRect(x: 173, y: 4, width: 160, height: 28)
        let end = Genie.strips(window: window, tile: button, edge: "bottom", progress: 1, count: 100)
        XCTAssertTrue(end.allSatisfy { button.insetBy(dx: -1, dy: -1).contains($0.bounds) })
        let start = Genie.strips(window: window, tile: button, edge: "bottom", progress: 0, count: 100).map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(start.width, 900, accuracy: 1); XCTAssertEqual(start.height, 500, accuracy: 1)
    }

    // MARK: A04: another program's window

    func testAnotherProgramsTitleBar() throws {
        XCTAssertEqual(TitleBarOverlayController.style(for: RetroFrameTheme.key()), .aqua)
        XCTAssertEqual(TitleBarOverlayController.Style.aqua.doubleClickAction, .zoom, "XP's double-click")
        for front in [true, false] {
            let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: 420, height: TitleBarOverlayController.stripHeight(.aqua)))
            v.configure(style: .aqua, title: "Untitled \u{2014} TextEdit", icon: ThemeManager.shared.icon(for: "com.apple.TextEdit", size: 16), isFront: front, lights: [:], deadZoneWidth: 0, zoomed: false)
            XCTAssertEqual(v.frame.height, 23)
            try snapshot(v, "aqua-title-\(front ? "front" : "behind")")
        }
        try use("MacOSX-Cheetah")
        XCTAssertEqual(TitleBarOverlayController.Style.aqua.doubleClickAction, .minimize)
    }

    // MARK: A03: the tray

    func testTheTrayGivesUpSignsBeforeItTouchesTheClock() {
        let full = XPAqua.tray(present: XPAqua.TrayRole.allCases, width: 1440)
        XCTAssertEqual(full.hidden, []); XCTAssertEqual(full.shown.first, .more)
        let small = XPAqua.tray(present: XPAqua.TrayRole.allCases, width: 640)
        XCTAssertFalse(small.hidden.isEmpty); XCTAssertEqual(small.shown.first, .more)
        XCTAssertEqual(Set(small.shown + small.hidden), Set(XPAqua.TrayRole.allCases))
        let menu = XPAqua.statusMenu(hidden: small.hidden)
        XCTAssertFalse(menu.isEmpty)
    }

    func testEveryStateHasItsPicture() {
        var roles = ["tray-overflow", "usb", "usb-error"]
        roles += [(false, false), (true, false), (true, true), (false, true)].flatMap { c, w in [0.1, 0.5, 0.9].map { XPAqua.networkRole(connected: c, wifi: w, wifiOn: w, strength: $0) } }
        roles.append(XPAqua.networkRole(connected: false, wifi: true, wifiOn: false, strength: 0))
        roles += [nil, 0, 0.2, 0.6, 1].flatMap { l in [true, false].map { XPAqua.volumeRole(level: l, muted: $0) } }
        roles += [0, 0.1, 0.4, 0.7, 1].flatMap { f in [true, false].map { XPAqua.batteryRole(fraction: f, charging: $0) } }
        for r in Set(roles) { for white in [true, false] { XCTAssertNotNil(XPAqua.glyph(r, white: white), r) } }
    }

    func testADriveThatWillNotGoStaysAndSaysSo() {
        let drives = EjectableDrives(), url = URL(fileURLWithPath: "/Volumes/None"), done = expectation(description: "eject")
        drives.eject(url) { XCTAssertFalse($0); done.fulfill() }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(reports, 1); XCTAssertTrue(drives.failed.contains(url))
        XCTAssertFalse(EjectableDrives.canEject(URL(fileURLWithPath: "/")))
    }

    // MARK: The pictures

    func testEveryIconOfTheThemeIsThere() throws {
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
        for (id, file) in theme.config.iconMappings { XCTAssertNotNil(theme.iconResource(file), "\(id) \(file)") }
        for (xp, own) in XPAqua.aliases { XCTAssertNotNil(theme.iconResource(xp), xp); XCTAssertTrue(FileManager.default.fileExists(atPath: theme.iconsDirectory.appendingPathComponent(own + ".png").path), own) }
        let tuned = try XCTUnwrap(theme.iconResource("music.png").flatMap { XPAqua.icon(contentsOf: $0) })
        tuned.size = NSSize(width: 17, height: 17)
        for (scale, px) in [(1, 17), (2, 34)] as [(CGFloat, Int)] {
            let rep = tuned.bestRepresentation(for: NSRect(x: 0, y: 0, width: 17, height: 17), context: nil, hints: [.ctm: AffineTransform(scale: scale) as NSAffineTransform])
            XCTAssertEqual(rep?.pixelsWide, px, "the picture drawn for that size")
        }
    }

    // MARK: The pages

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

    func testRunAndTheTaskManagerWearOneAquaTitleBar() throws {
        let frames = "[...document.querySelectorAll('.w98-title,.xp-title')].filter(e=>e.offsetHeight).length"
        let dialog = try load("Run/Run.html", NSSize(width: 420, height: 170))
        _ = run("window.setTheme('\(RetroFrameTheme.widgetKey())');window.setHistory([]);1", in: dialog)
        XCTAssertEqual(run(frames, in: dialog) as? Int, 0)
        let r = run("window.regions()", in: dialog) as? [Double] ?? []
        XCTAssertEqual(r.count, 8); XCTAssertEqual(r[3], 23); XCTAssertEqual(r[6], 13)
        try shoot(dialog, "aqua-run")
        let tasks = try load("TaskManager/TaskManager.html", NSSize(width: 410, height: 470))
        _ = run("window.setTheme('\(RetroFrameTheme.key())');window.setActive(true);1", in: tasks)
        XCTAssertEqual(run(frames, in: tasks) as? Int, 0)
        XCTAssertEqual((run("window.regions()", in: tasks) as? [Double])?.count, 16)
        _ = run("for(let i=0;i<90;i++)window.update({cpu:30+20*Math.sin(i/7),kernel:9,cores:[],handles:1,threads:2000,processes:412,physTotal:16e6,physAvail:4e6,sysCache:2e6,commit:9e6,commitLimit:2e7,commitPeak:1e7,kTotal:1,kPaged:1,kNonpaged:1});1", in: tasks)
        try shoot(tasks, "aqua-tasks")
        _ = run("document.querySelector('[data-page=procs]').dispatchEvent(new MouseEvent('mousedown',{bubbles:true}));window.lists({procs:[1,2,3,4].map(i=>({pid:i,name:'program'+i,user:'guest',cpu:i,mem:i*900}))});document.querySelectorAll('#t-procs tr')[1].dispatchEvent(new MouseEvent('mousedown',{bubbles:true}));1", in: tasks)
        try shoot(tasks, "aqua-tasks-processes")
        _ = run("window.setTheme('winxp');1", in: tasks)
        XCTAssertEqual(run(frames, in: tasks) as? Int, 1, "XP keeps its own"); XCTAssertEqual(run("document.querySelector('.aq-title').offsetHeight", in: tasks) as? Int, 0)
    }

    func testTheVolumeAndAltTab() throws {
        try snapshot(VolumePopupView(frame: NSRect(x: 0, y: 0, width: 68, height: 152)), "aqua-volume")
        windows(9)
        let v = CoolSwitchView(targets: MinimizedWindowTracker.shared.allWindows, look: .aqua); v.select(1)
        XCTAssertEqual(v.layout.size, CoolSwitchLayout(look: .luna, count: 9).size)
        try snapshot(v, "aqua-alttab")
    }

    // MARK: A06: My Computer

    func testTheExplorersPage() throws {
        let web = try load("Explorer/Explorer.html", NSSize(width: 920, height: 428))
        func js(_ code: String) -> Any? { run(code, in: web) }
        func shoot(_ name: String) throws { try self.shoot(web, name) }
        _ = js("window.sent=[]; post=function(m){sent.push(m)}; 1")
        XCTAssertEqual(RetroFrameTheme.widgetKey(), "macosx")
        _ = js(RetroFrameTheme.widgetThemeJS("macosx") + ";window.setEra95(false,true);window.setSeven(false,false);window.setMax(false,0);window.setView('icons');1")
        let drives: [[String: Any]] = [
            ["name": "Local Disk (C:)", "path": "/", "folder": true, "icon": "drive", "size": -1, "type": "Local Disk", "mod": 0, "total": 100, "freeBytes": 40],
            ["name": "TravelDisk (E:)", "path": "/Volumes/TravelDisk", "folder": true, "icon": "removable", "size": -1, "type": "Removable Disk", "mod": 0, "total": 100, "freeBytes": 40, "eject": true],
            ["name": "Control Panel", "path": "", "special": "control", "folder": false, "icon": "control", "size": -1, "type": "System Folder", "mod": 0]]
        var page: [String: Any] = ["title": "My Computer", "address": "My Computer", "path": "", "free": "", "canBack": false, "canForward": false, "canUp": false, "canPaste": false,
                                   "undo": ["can": false, "title": "Undo"], "icons": [:] as [String: Any], "select": ["/Volumes/TravelDisk"], "items": drives]
        page = ExplorerListing.aqua(page, at: nil)
        func render() throws { _ = js("window.render(\(String(decoding: try JSONSerialization.data(withJSONObject: page), as: UTF8.self)));1") }
        func dis(_ c: String) -> Bool? { js("document.querySelector('#aqtools [data-c=\"\(c)\"]').classList.contains('dis')") as? Bool }
        try render()
        let count = (page["items"] as? [Any])?.count ?? 0
        XCTAssertEqual(js("$('st1').textContent") as? String, "1 of \(count) selected")
        XCTAssertEqual(js("[...document.querySelectorAll('.w98-title,.xp-title,.side,.addr,#toolbar,#menubar')].filter(e=>e.offsetHeight).length") as? Int, 0, "nothing of XP's frame")
        XCTAssertEqual(js("[...document.querySelectorAll('#list img')].filter(i=>i.complete&&!i.naturalWidth).length") as? Int, 0)
        XCTAssertEqual(dis("eject"), false); XCTAssertEqual(dis("back"), true)
        try shoot("aqua-explorer")
        _ = js("document.querySelector('#aqeject').click();1")
        XCTAssertEqual(js("JSON.stringify(sent.pop())") as? String, #"{"a":"eject","path":"/Volumes/TravelDisk"}"#)
        _ = js("sel=new Set(['/']);draw();1"); XCTAssertEqual(dis("eject"), true)
        _ = js("sel=new Set();draw();1"); XCTAssertEqual(js("$('st1').textContent") as? String, "\(count) items"); XCTAssertEqual(dis("eject"), true)
        // One menu at a time, and what is grey does nothing.
        _ = js("sent.length=0;const M=document.querySelectorAll('#aqmenu .m');M[0].dispatchEvent(new MouseEvent('mousedown',{bubbles:true}));M[3].dispatchEvent(new MouseEvent('mousedown',{bubbles:true}));1")
        XCTAssertEqual(js("[...document.querySelectorAll('.m.open')].map(m=>m.firstChild.textContent).join()") as? String, "Go")
        try shoot("aqua-explorer-go")
        _ = js("document.querySelector('#aqmenu [data-c=back]').click();1"); XCTAssertEqual(js("sent.length") as? Int, 0)
        // The view keeps its three ways.
        _ = js("closeMenus();document.querySelector('#aqtools [data-c=\"view:details\"]').click();1")
        XCTAssertEqual(js("$('list').className") as? String, "details"); XCTAssertEqual(js("document.querySelectorAll('#aqtools .on').length") as? Int, 1)
        try shoot("aqua-explorer-details")
        // A folder: the way up in the path's list, back, the pill.
        page["path"] = "/Users/guest/Documents"; page["title"] = "Documents"; page["address"] = "C:\\Users\\guest\\Documents"; page["canBack"] = true; page["canUp"] = true; page["items"] = [] as [Any]; page["select"] = [] as [Any]
        try render()
        XCTAssertEqual(js("$('st1').textContent") as? String, "0 items"); XCTAssertEqual(dis("back"), false)
        _ = js("$('aqloc').dispatchEvent(new MouseEvent('mousedown',{bubbles:true}));1")
        XCTAssertEqual(js("[...document.querySelectorAll('#ctx .mi')].map(m=>m.textContent).join('|')") as? String, "Documents|guest|Users|Local Disk (C:)|My Computer|Go to Folder…")
        _ = js("document.querySelectorAll('#ctx .mi')[4].click();1")
        XCTAssertEqual(js("JSON.stringify(sent.pop())") as? String, #"{"a":"nav","path":""}"#)
        _ = js("$('aqpill').click();1"); XCTAssertEqual(js("$('aqtools').offsetHeight") as? Int, 0)
        // Where the native drag area lies: right of the gems up to the pill.
        let r = (js("window.regions()") as? [Double]) ?? []
        XCTAssertEqual(r.count, 8); XCTAssertLessThan(r[0], 100); XCTAssertGreaterThan(r[4], 850); XCTAssertEqual(r[3], 23)
        _ = js("window.msgBox({id:1,title:'Rename',text:'That name is taken.',icon:'error',buttons:['OK','Cancel']});1")
        try shoot("aqua-explorer-message")
        // The Save As dialog: the same window with its foot, without the tools and the two gems it cannot use.
        page["path"] = ""; page["title"] = "My Computer"; page["items"] = drives
        _ = js("document.getElementById('mshade').style.display='none';setTools(true);window.setDialog({save:true,name:'Untitled.txt',types:['txt']});1")
        try render()
        XCTAssertEqual(js("[$('aqmenu'),$('aqpill')].filter(e=>e.offsetHeight).length") as? Int, 0)
        XCTAssertGreaterThan(js("document.querySelector('.footer').offsetHeight") as? Int ?? 0, 30)
        try shoot("aqua-dialog")
    }

    func testTheOtherThemesKeepTheirOwn() throws {
        try use("WindowsXP")
        XCTAssertFalse(XPAqua.isOn); XCTAssertTrue(MinimizeZoom.windowIntoButton)
        XPSessionDialog.shared.show(.turnOff)
        XCTAssertFalse(XPSessionDialog.shared.view is AquaSessionView)
        try use("MacOSX-Cheetah")
        XCTAssertFalse(XPAqua.isOn); XCTAssertTrue(MinimizeZoom.intoDockIcon)
    }
}
