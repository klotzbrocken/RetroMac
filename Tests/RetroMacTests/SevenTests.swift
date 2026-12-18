import XCTest
import ObjectiveC
@testable import RetroMac

/// Windows 7 (document 78): the Superbar's cards and what they keep hold of, Aero Peek's one
/// owner, the player's keys, Start and a new desktop. With RETROMAC_SNAPSHOT_DIR set the pieces
/// are drawn there at 1x and 2x.
final class SevenTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private var original: Method?, saved: IMP?
    private var scale: Float = 1, peekOn = true, userPins: URL?
    private let pins = FileManager.default.temporaryDirectory.appendingPathComponent("pins-\(UUID().uuidString).json")
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    private let scenes = AeroPeek.shared.scenes
    private let preview = SuperbarPreview.shared, peek = AeroPeek.shared
    private let finder = "com.apple.finder"

    override func setUpWithError() throws {
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        scale = AppSettings.shared.dockIconScale; peekOn = AppSettings.shared.win7Peek
        let items = ["com.apple.Safari", finder, "com.apple.Music"].enumerated().map { DockApp(bundleID: $1, customIconPath: nil, order: $0) }
        try JSONEncoder().encode(DockAppsConfig(items: items)).write(to: pins)
        userPins = AppManager.shared.useForTesting(pins)
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/Windows7.retromactheme"), isBuiltIn: true))
        AppSettings.shared.dockIconScale = 1
        if !AppSettings.shared.win7Peek { AppSettings.shared.win7Peek = true }
        peek.scenes = { t in [AeroPeek.Scene(screen: NSScreen.screens[0])] }
        windows([])
    }
    override func tearDown() {
        JumpListPanel.shared.hide(); preview.hide(); peek.end(); peek.scenes = scenes
        if let original, let saved { method_setImplementation(original, saved) }
        MinimizedWindowTracker.shared.useForTesting(nil)
        ThemeManager.shared.useForTesting(nil)
        AppSettings.shared.dockIconScale = scale
        if AppSettings.shared.win7Peek != peekOn { AppSettings.shared.win7Peek = peekOn }
        if let userPins { _ = AppManager.shared.useForTesting(userPins) }
        try? FileManager.default.removeItem(at: pins)
    }

    /// Windows by number; each keeps its element for as long as the test names it.
    private func windows(_ list: [(wid: Int, title: String)], app: String? = nil, front: Int? = nil) {
        MinimizedWindowTracker.shared.useForTesting(list.map {
            var e = MinimizedWindowTracker.Entry(pid: pid_t(90000 + $0.wid), bundleID: app ?? finder, title: $0.title, window: AXUIElementCreateApplication(pid_t(90000 + $0.wid)))
            e.isFocused = $0.wid == front; e.wid = CGWindowID($0.wid)
            return e
        })
    }
    private var asked: [String] { MinimizedWindowTracker.shared.testLog }
    private func bar(_ width: CGFloat = 1366) -> DockView {
        let view = DockView(frame: NSRect(x: 0, y: 0, width: width, height: 40))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        window.setContentSize(host.frame.size); window.contentView = host; host.addSubview(view)
        view.rebuildItems()
        return view
    }
    private func button(_ v: DockView, _ id: String) throws -> TaskButtonView { try XCTUnwrap(v.subviews.compactMap { $0 as? TaskButtonView }.first { $0.bundleID == id }) }
    private func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    private var monitors: Int { (Mirror(reflecting: preview).descendant("monitors") as? [Any])?.count ?? -1 }
    private var hasTimer: Bool { Mirror(reflecting: preview).descendant("timer", "some") != nil }
    private let two = [(wid: 501, title: "Libraries"), (wid: 502, title: "Computer")]

    private func snapshot(_ view: NSView, _ name: String, over colour: NSColor = .fromHex("#4E90BC")) throws {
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

    // MARK: W01

    func testOnePinForEveryExplorerWindow() throws {
        for (name, list, front, hover) in [("closed", [], nil, false), ("background", [two[0]], nil, false), ("active", [two[0]], 501, false), ("two", two, 502, false), ("hover", two, 502, true)]
            as [(String, [(wid: Int, title: String)], Int?, Bool)] {
            windows(list, front: front)
            let v = bar(), all = v.subviews.compactMap { $0 as? TaskButtonView }
            XCTAssertEqual(all.map(\.bundleID), ["com.apple.Safari", finder, "com.apple.Music"], name)
            XCTAssertEqual(all[1].windowCount, list.count); XCTAssertEqual(all[1].frame.height, 36)
            if hover { all[1].mouseEntered(with: try event(.mouseMoved, in: v, at: NSPoint(x: all[1].frame.midX, y: 20))) }
            try snapshot(v, "seven-bar-\(name)")
            if hover { all[1].onHover?(false) }
        }
    }
    private func event(_ t: NSEvent.EventType, in v: NSView, at p: NSPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: t, location: v.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
    }

    // MARK: W02, W03: the window under the card

    func testACardPeeksAtItsWindowAndChangesNothing() throws {
        windows(two, front: 502)
        let v = bar(), b = try button(v, finder)
        b.onHover?(true); wait(0.2); XCTAssertFalse(preview.isVisible)
        wait(0.35); XCTAssertTrue(preview.isVisible); XCTAssertFalse(preview.sticky)
        XCTAssertEqual(preview.cardViews.map(\.card.title), ["Libraries", "Computer"]); XCTAssertFalse(preview.cardViews.contains { $0.lit })
        let (left, right) = (preview.cardViews[0], preview.cardViews[1])
        left.point(.body)
        XCTAssertTrue(left.lit); XCTAssertEqual(peek.target, .window(501)); XCTAssertFalse(peek.isVisible)
        wait(0.65); XCTAssertTrue(peek.isVisible)
        // The other card: the first view goes at once and the second waits for itself.
        left.point(nil); right.point(.body)
        XCTAssertFalse(peek.isVisible); XCTAssertEqual(peek.target, .window(502)); XCTAssertFalse(left.lit)
        wait(0.65); XCTAssertTrue(peek.isVisible)
        right.point(nil)
        XCTAssertFalse(peek.isVisible); XCTAssertNil(peek.owner); XCTAssertTrue(preview.isVisible)
        XCTAssertEqual(asked, [], "looking asks nothing of any window")
        // Choosing takes everything down, then brings the one window.
        left.point(.body); wait(0.65); left.onChoose?(left.card)
        XCTAssertFalse(peek.isVisible); XCTAssertFalse(preview.isVisible); XCTAssertEqual(asked, ["activate 501"])
        XCTAssertFalse(hasTimer)
    }

    /// From one button to the next the box slides with the new cards in it, and it fades once the pointer is away.
    func testTheBoxSlidesToTheNextButtonAndFades() throws {
        MinimizedWindowTracker.shared.useForTesting([(501, finder), (502, finder), (503, "com.apple.Safari")].map { wid, app in
            var e = MinimizedWindowTracker.Entry(pid: pid_t(90000 + wid), bundleID: app, title: "W", window: AXUIElementCreateApplication(pid_t(90000 + wid))); e.wid = CGWindowID(wid); return e })
        let v = bar(), explorer = try button(v, finder), other = try button(v, "com.apple.Safari")
        explorer.onHover?(true); wait(0.8)
        let panel = try XCTUnwrap(Mirror(reflecting: preview).descendant("panel", "some") as? NSPanel), first = panel.frame
        explorer.onHover?(false); other.onHover?(true)
        wait(0.15); XCTAssertEqual(preview.owner, finder, "the next one waits a little too")
        wait(0.25); XCTAssertEqual(preview.owner, "com.apple.Safari"); XCTAssertEqual(preview.cardViews.count, 1)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let under = panel.frame
        wait(0.6); let last = panel.frame
        XCTAssertLessThan(last.width, first.width); XCTAssertLessThan(last.width, under.width, "on its way"); XCTAssertEqual(last.minY, first.minY)
        XCTAssertEqual(preview.cardViews[0].superview?.alphaValue, 1); XCTAssertEqual(preview.cardViews[0].superview?.superview?.subviews.count, 1, "nothing of the old cards stays")
        preview.hide(fading: true)
        XCTAssertFalse(preview.isVisible); XCTAssertTrue(panel.isVisible); XCTAssertNil(preview.owner)
        wait(0.3); XCTAssertFalse(panel.isVisible)
        // Opened again while it fades, it is there.
        explorer.onClick?(); preview.hide(fading: true); explorer.onClick?()
        XCTAssertTrue(preview.isVisible); wait(0.4); XCTAssertTrue(panel.isVisible); XCTAssertEqual(panel.frame, first)
    }

    func testTenQuickChangesShowNothingLate() throws {
        windows(two)
        var made: [AeroPeek.Target] = []
        peek.scenes = { t in   // pictures that come slowly
            try? await Task.sleep(nanoseconds: 300_000_000)
            await MainActor.run { made.append(t) }
            return [AeroPeek.Scene(screen: NSScreen.screens[0])]
        }
        let v = bar(); try button(v, finder).onClick?()
        let c = preview.cardViews
        for i in 0..<10 { c[i % 2].point(.body); wait(0.05); XCTAssertFalse(peek.isVisible); c[i % 2].point(nil) }
        // One is being made when the pointer moves on.
        c[0].point(.body); wait(0.6); c[0].point(nil); c[1].point(.body); wait(0.35)
        XCTAssertEqual(made, [.window(501)]); XCTAssertFalse(peek.isVisible, "the late picture is not shown")
        wait(0.6); XCTAssertEqual(peek.target, .window(502)); XCTAssertTrue(peek.isVisible)
        // The close box ends only the waiting and closes only its own window.
        c[1].point(.close); XCTAssertTrue(peek.isVisible)
        c[1].point(nil); c[1].point(.body); c[1].point(.close); XCTAssertNil(peek.owner)
        c[1].onClose?(c[1].card); XCTAssertEqual(asked, ["close 502"]); XCTAssertTrue(preview.isVisible)
    }

    // MARK: W04, W05: what is open

    func testAGroupFilledAgainKeepsOnePairOfMonitors() throws {
        windows(two)
        let v = bar(); try button(v, finder).onClick?()
        XCTAssertTrue(preview.sticky); XCTAssertEqual(monitors, 2)
        preview.setKeyHighlight(1)
        for i in 0..<20 {
            windows(i % 2 == 0 ? [(503, "New"), two[0], two[1]] : two); v.rebuildItems()
            XCTAssertEqual(monitors, 2); XCTAssertEqual(preview.cardViews.count, i % 2 == 0 ? 3 : 2)
            XCTAssertEqual(preview.selected, "window:502", "the choice follows the window, not its place")
        }
        // The same windows under new titles keep their views, so a press under way is not lost.
        let before = preview.cardViews
        windows([(501, "Documents"), two[1]]); v.rebuildItems()
        XCTAssertTrue(zip(before, preview.cardViews).allSatisfy { $0 === $1 }); XCTAssertEqual(preview.cardViews[0].card.title, "Documents")
        // Many windows become the list, which takes no pictures.
        let many = (0..<30).map { (wid: 600 + $0, title: "Folder \($0)") }
        windows(many); v.rebuildItems()
        let list = try XCTUnwrap(preview.listView)
        XCTAssertFalse(hasTimer); XCTAssertEqual(monitors, 2)
        list.setKeyHighlight(25); let top = list.visibleRect.minY
        windows(Array(many.dropLast())); v.rebuildItems()
        XCTAssertEqual(preview.listView?.keyHighlight, 25); XCTAssertEqual(preview.listView?.visibleRect.minY ?? 0, top, accuracy: 27)
        // The last window goes, and the program's cards with it.
        windows([]); v.rebuildItems()
        XCTAssertFalse(preview.isVisible); XCTAssertEqual(monitors, 0); XCTAssertFalse(hasTimer); XCTAssertFalse(HeldKeys.isHeld)
    }

    func testAProgramThatIsNotPinnedTakesItsCardsAlong() throws {
        windows(two, app: "com.example.app")
        let v = bar(); try button(v, "com.example.app").onClick?()
        XCTAssertTrue(preview.isVisible)
        windows([]); v.rebuildItems()
        XCTAssertFalse(preview.isVisible); XCTAssertEqual(monitors, 0)
    }

    func testAClickedGroupStaysUntilItsJumpListComes() throws {
        MinimizedWindowTracker.shared.useForTesting([(501, finder), (502, finder), (503, "com.apple.Safari")].map { wid, app in
            var e = MinimizedWindowTracker.Entry(pid: pid_t(90000 + wid), bundleID: app, title: "W", window: AXUIElementCreateApplication(pid_t(90000 + wid))); e.wid = CGWindowID(wid); return e })
        let v = bar(), explorer = try button(v, finder), other = try button(v, "com.apple.Safari")
        explorer.onClick?()
        other.onHover?(true); wait(0.6); XCTAssertEqual(preview.owner, finder)
        other.onHover?(false); wait(0.5); XCTAssertEqual(preview.owner, finder)
        explorer.onClick?(); XCTAssertFalse(preview.isVisible, "a second click closes it")
        // A preview on its way does not cover the list.
        other.onHover?(true); wait(0.1); other.onJumpList?(false); wait(1.5)
        XCTAssertFalse(preview.isVisible); XCTAssertEqual(JumpListPanel.shared.owner, "com.apple.Safari")
        explorer.onHover?(true); wait(0.6); XCTAssertFalse(preview.isVisible)
    }

    // MARK: W06: the window, not its name

    func testAnotherWindowOfTheSameNameIsLeftAlone() throws {
        windows([two[0]])
        let v = bar(), b = try button(v, finder)
        b.onHover?(true); wait(0.55)
        let card = try XCTUnwrap(preview.cardViews.first?.card)
        windows([(777, "Libraries")])
        card.close?(); card.activate()
        XCTAssertEqual(asked, [])
        // In front by the time of the click: it stays there and is not minimised.
        windows([two[0]], front: 501)
        card.activate()
        XCTAssertEqual(asked, ["activate 501"])
    }

    // MARK: W07, W08: one owner, and Peek can be off

    func testPeekHasOneOwnerAndAnOffSwitch() throws {
        windows(two)
        let v = bar(); try button(v, finder).onClick?()
        preview.cardViews[0].point(.body); wait(0.65); XCTAssertTrue(peek.isVisible)
        peek.rest(on: .window(502), owner: .switcher); XCTAssertFalse(peek.isVisible)
        wait(0.65); XCTAssertTrue(peek.isVisible)
        preview.cardViews[0].point(nil); XCTAssertTrue(peek.isVisible, "not the card's to end")
        peek.hover(true); XCTAssertEqual(peek.owner, .strip); wait(0.65); XCTAssertTrue(peek.isVisible)
        HeldKeys.pressForTesting(.escape); XCTAssertFalse(peek.isVisible)
        // No picture of the target: no view, and the card still chooses.
        peek.scenes = { _ in [] }
        preview.cardViews[1].point(.body); wait(0.65); XCTAssertFalse(peek.isVisible)
        preview.cardViews[1].point(nil)
        AppSettings.shared.win7Peek = false
        preview.cardViews[1].point(.body); XCTAssertNil(peek.owner); XCTAssertTrue(preview.cardViews[1].lit)
        preview.cardViews[1].onChoose?(preview.cardViews[1].card); XCTAssertEqual(asked, ["activate 502"])
        XCTAssertFalse(HeldKeys.isHeld)
    }

    // MARK: W10: the keyboard

    func testTheArrowsWalkTheCards() throws {
        let three = two + [(wid: 503, title: "Music")]
        windows(three)
        let v = bar(); try button(v, finder).onClick?()
        HeldKeys.pressForTesting(.right); XCTAssertEqual(preview.selected, "window:501")
        HeldKeys.pressForTesting(.right); XCTAssertEqual(preview.selected, "window:502")
        XCTAssertEqual(preview.keyRows[1].label, "Windows Explorer, Computer")
        // The marked one goes: its neighbour is marked.
        windows([three[0], three[2]]); v.rebuildItems()
        XCTAssertEqual(preview.selected, "window:503")
        HeldKeys.pressForTesting(.left); XCTAssertEqual(preview.selected, "window:501")
        HeldKeys.pressForTesting(.enter); XCTAssertEqual(asked, ["activate 501"]); XCTAssertFalse(preview.isVisible)
        try button(v, finder).onClick?(); HeldKeys.pressForTesting(.escape); XCTAssertFalse(preview.isVisible); XCTAssertEqual(asked, ["activate 501"])
    }

    // MARK: W11: the player

    private final class Player: SuperbarPlayer {
        var playerState = StreamPlayerState(), sourceFormat: String?, log: [String] = []
        func previewFrame(fitting size: NSSize, scale: CGFloat) -> NSImage? { nil }
        func togglePlay() { log.append("play"); playerState.playing.toggle(); playerState.status = playerState.playing ? "Buffering…" : "" }
        func stop() { log.append("stop"); playerState.playing = false; playerState.status = "" }
        func toggleMute() { log.append("mute"); playerState.muted.toggle() }
    }

    func testThePlayersThreeKeys() throws {
        let p = Player(); p.playerState.playing = true; p.sourceFormat = "AAC · 128 kbit/s"
        var chosen = 0, closed = 0
        var card = SuperbarPreview.Card(id: "window:own:1", title: "Radio Paradise", icon: ThemeManager.shared.icon(for: "com.apple.Music", size: 32), activate: { chosen += 1 }, close: { closed += 1 })
        card.player = p; card.wid = 1
        let screen = try XCTUnwrap(NSScreen.screens.first).frame
        preview.show([card], owner: "com.retromac.tvplayer", anchor: NSRect(x: screen.midX, y: 2, width: 61, height: 36), barTop: 40, sticky: false)
        let v = try XCTUnwrap(preview.cardViews.first), box = try XCTUnwrap(v.superview)
        XCTAssertEqual(box.frame.size, NSSize(width: 229, height: 194)); XCTAssertEqual(v.frame.size, NSSize(width: 213, height: 175)); XCTAssertEqual(v.pictureRect.size, NSSize(width: 197, height: 114))
        XCTAssertFalse(v.pictureRect.intersects(v.keyRect(.play)))
        func click(_ part: SuperbarPreviewCardView.Part) throws {
            let r = v.keyRect(part), at = NSPoint(x: r.midX, y: r.midY); XCTAssertEqual(r.size, NSSize(width: 24, height: 26)); XCTAssertEqual(v.part(at: at), part)
            v.mouseDown(with: try event(.leftMouseDown, in: v, at: at)); v.mouseUp(with: try event(.leftMouseUp, in: v, at: at))
        }
        try snapshot(box, "seven-radio-playing")
        // On the keys no window is peeked at; on the picture it is.
        v.point(.play); XCTAssertNil(peek.owner); v.point(.body); XCTAssertEqual(peek.owner, .card); v.point(.mute); XCTAssertNil(peek.owner)
        v.point(nil)
        try click(.mute); XCTAssertTrue(v.state.muted); try snapshot(box, "seven-radio-muted")
        try click(.play); XCTAssertFalse(v.state.playing); XCTAssertTrue(v.state.muted, "the sound is its own switch"); XCTAssertEqual(v.accessibilityValue() as? String, L("Paused"))
        XCTAssertEqual(v.accessibilityCustomActions()?.map(\.name), ["Stop Radio Paradise", "Resume Radio Paradise", "Unmute Radio Paradise", "Close window"].map { L($0) })
        try snapshot(box, "seven-radio-paused")
        // Asked to play, and again before it does: once.
        try click(.play); XCTAssertTrue(v.connecting); try click(.play); XCTAssertEqual(p.log, ["mute", "play", "play"])
        try snapshot(box, "seven-radio-connecting")
        p.playerState.status = ""; wait(0.25); XCTAssertFalse(v.connecting, "the card follows by itself"); XCTAssertEqual(v.accessibilityValue() as? String, L("Playing"))
        try click(.stop); XCTAssertEqual(p.log.last, "stop"); XCTAssertEqual([chosen, closed], [0, 0]); XCTAssertTrue(preview.isVisible)
        v.mouseDown(with: try event(.leftMouseDown, in: v, at: NSPoint(x: 100, y: 90))); v.mouseUp(with: try event(.leftMouseUp, in: v, at: NSPoint(x: 100, y: 90)))
        XCTAssertEqual([chosen, closed], [1, 0]); XCTAssertFalse(preview.isVisible); XCTAssertFalse(hasTimer)
    }

    // MARK: W02: the pictures

    func testTheCardsAndTheViewAreDrawn() throws {
        func picture(_ size: NSSize, _ colour: NSColor) -> NSImage { NSImage(size: size, flipped: false) { r in NSColor.white.setFill(); r.fill(); colour.setFill(); NSRect(x: 0, y: r.maxY - 20, width: r.width, height: 20).fill(); return true } }
        windows(two, front: 502)
        let v = bar(); try button(v, finder).onClick?()
        let c = preview.cardViews, box = try XCTUnwrap(c[0].superview)
        for (i, x) in c.enumerated() { x.picture = picture(NSSize(width: 174, height: 106), i == 0 ? .systemTeal : .systemBlue) }
        c[0].point(.body)
        try snapshot(box, "seven-cards")
        let s = NSScreen.screens[0].frame.size
        var scene = AeroPeek.Scene(screen: NSScreen.screens[0])
        scene.ground = NSImage(contentsOf: Self.resources.appendingPathComponent("Themes/Windows7.retromactheme/wallpaper.jpg"))
        scene.outlines = [NSRect(x: s.width * 0.4, y: s.height * 0.15, width: s.width * 0.55, height: s.height * 0.6)]
        scene.still = NSImage(size: s, flipped: false) { _ in picture(NSSize(width: 700, height: 420), .systemTeal).draw(in: NSRect(x: 90, y: s.height * 0.3, width: s.width * 0.55, height: s.height * 0.6)); return true }
        try snapshot(AeroPeek.PeekView(scene: scene), "seven-peek")
    }

    // MARK: W13, W14: Start and the desktop

    func testTheSearchKeepsItsTextOnAClick() throws {
        let data = StartMenuPanel.XPMenuData(leftItems: [], rightItems: [], allProgramsItems: [], allProgramsAction: nil, logOffAction: nil, shutDownAction: nil,
                                             userName: "Maik", logOffIcon: nil, shutDownIcon: nil, shutDownOptions: [])
        let (menu, type) = StartMenuPanel.aeroViewForTesting(data, room: 870) {}
        window.setContentSize(menu.frame.size); window.contentView = menu
        func press(_ l: String) throws { _ = try XCTUnwrap((menu.accessibilityChildren() ?? []).compactMap { $0 as? AccessibleHotspot }.first { $0.accessibilityLabel() == l }, l).accessibilityPerformPress() }
        type("zz"); try press("Search: zz"); try press("Search: zz"); try press("Clear search"); try press("Search programs and files")
        XCTAssertTrue((menu.accessibilityChildren() ?? []).compactMap { ($0 as? AccessibleHotspot)?.accessibilityLabel() }.contains("Shut down options"))
    }

    func testANewDesktopHasTheRecycleBinAlone() throws {
        var config = try XCTUnwrap(ThemeManager.shared.activeTheme?.config)
        config.id = "test.seven.\(UUID().uuidString)"
        let key = config.settingsKey
        defer { UserDefaults.standard.removeObject(forKey: "desktopCustom.\(key)") }
        DesktopStore.seedAero(config)
        let removed = DesktopStore.load(theme: key).removed
        XCTAssertEqual((config.desktopIcons ?? []).map(\.name).filter { !removed.contains($0) }, ["Recycle Bin"])
    }
}
