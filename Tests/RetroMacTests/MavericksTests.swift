import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// OS X 10.9 (document 76): its own lights in every state, the set refused when it is not whole,
/// the bar's and the dock's measures, and nothing of it under the neighbouring themes. With
/// RETROMAC_SNAPSHOT_DIR set the pieces are drawn there at 1x and 2x.
final class MavericksTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private static let art = resources.appendingPathComponent("Chrome/mavericks")
    private var original: Method?, saved: IMP?

    override func setUpWithError() throws {
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        MavericksLook.testSet = .some(try XCTUnwrap(MavericksLook.LightSet(directory: Self.art)))
        try use("Mavericks")
    }
    override func tearDown() {
        if let original, let saved { method_setImplementation(original, saved) }
        MavericksLook.testSet = nil
        ThemeManager.shared.useForTesting(nil)
    }
    private func use(_ name: String) throws {
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/MacOSX-\(name).retromactheme"), isBuiltIn: true))
    }
    private func bitmap(_ size: NSSize, _ scale: Int, _ draw: () -> Void) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(); NSGraphicsContext.current?.flushGraphics(); NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    private func bytes(_ rep: NSBitmapImageRep) -> Data { Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh) }
    private func save(_ rep: NSBitmapImageRep, _ name: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    // MARK: M1, M9: the set

    func testEveryLightHasFivePicturesThatDifferInBothDensities() throws {
        let set = try XCTUnwrap(MavericksLook.lights)
        XCTAssertEqual(set.data.count, 30)
        for scale in ["", "@2x"] {
            for light in [SnowLeopardChrome.Light.close, .minimize, .zoom] {
                let five = try MavericksLook.LightState.allCases.map { try XCTUnwrap(set.data[MavericksLook.fileName(light, $0) + scale + ".png"]) }
                XCTAssertEqual(Set(five).count, 5, "\(light)\(scale)")
            }
        }
    }

    func testASetThatIsNotWholeIsRefusedAndTheSharedLightsStay() throws {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("mavericks-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        func fresh() throws { try? fm.removeItem(at: dir); try fm.copyItem(at: Self.art, to: dir) }
        try fresh(); XCTAssertNotNil(MavericksLook.LightSet(directory: dir))
        try fm.removeItem(at: dir.appendingPathComponent("zoom-hover@2x.png"))
        XCTAssertNil(MavericksLook.LightSet(directory: dir), "a 2x picture is missing")
        try fresh()
        try Data(contentsOf: dir.appendingPathComponent("close.png")).write(to: dir.appendingPathComponent("min.png"))
        XCTAssertNil(MavericksLook.LightSet(directory: dir), "a picture was changed")
        try fresh(); XCTAssertNil(MavericksLook.LightSet(directory: dir, build: "13A603"), "another build's")
        try Data("{".utf8).write(to: dir.appendingPathComponent("set.json"))
        XCTAssertNil(MavericksLook.LightSet(directory: dir))

        MavericksLook.testSet = .some(nil)
        XCTAssertFalse(MavericksLook.drawLights([], tracker: ChromeButtonTracker(), active: true))
        XCTAssertFalse(Win98Scheme.widgetOverrideJS(key: "snowleopard").contains("lights-hot"))
    }

    // MARK: M2 to M4: states

    func testTheStateTable() {
        func s(_ e: Bool, _ a: Bool, _ o: Bool, _ p: Bool) -> MavericksLook.LightState { MavericksLook.lightState(enabled: e, active: a, overGroup: o, pressed: p) }
        for over in [false, true] { for pressed in [false, true] {
            XCTAssertEqual(s(false, true, over, pressed), .disabled); XCTAssertEqual(s(false, false, over, pressed), .disabled)
            XCTAssertEqual(s(true, false, over, pressed), .inactive)
        } }
        XCTAssertEqual(s(true, true, false, false), .normal)
        XCTAssertEqual(s(true, true, true, false), .hover)
        XCTAssertEqual(s(true, true, true, true), .pressed)
    }

    func testTheGroupHoversTogetherAndAPressFiresOnceOrNotAtAll() {
        var t = ChromeButtonTracker()
        let at: [ChromeButtonKind: CGFloat] = [.close: 14, .minimize: 34, .zoom: 54]
        for (k, x) in at { t.add(k, CGRect(x: x - 7, y: 4, width: 14, height: 14), interactive: true) }
        XCTAssertTrue(t.mouseMoved(to: CGPoint(x: 14, y: 11))); XCTAssertTrue(t.overLights)
        _ = t.mouseMoved(to: CGPoint(x: 24, y: 11)); XCTAssertTrue(t.overLights, "the gap belongs to the group")
        _ = t.mouseMoved(to: CGPoint(x: 80, y: 11)); XCTAssertFalse(t.overLights)

        _ = t.mouseDown(at: CGPoint(x: 34, y: 11)); XCTAssertEqual(t.state(for: .minimize), .pressed)
        XCTAssertEqual(t.state(for: .close), .normal)
        _ = t.mouseDragged(to: CGPoint(x: 120, y: 40)); XCTAssertNotEqual(t.state(for: .minimize), .pressed)
        _ = t.mouseDragged(to: CGPoint(x: 34, y: 11)); XCTAssertEqual(t.state(for: .minimize), .pressed)
        XCTAssertEqual(t.mouseUp(at: CGPoint(x: 34, y: 11)).fire, .minimize)
        XCTAssertNil(t.mouseUp(at: CGPoint(x: 34, y: 11)).fire, "once")

        _ = t.mouseDown(at: CGPoint(x: 14, y: 11)); XCTAssertNil(t.mouseUp(at: CGPoint(x: 54, y: 11)).fire, "let go on another light")
        _ = t.mouseDown(at: CGPoint(x: 14, y: 11)); t.cancelPress()
        XCTAssertNil(t.mouseUp(at: CGPoint(x: 14, y: 11)).fire, "the window lost the front")
    }

    @MainActor func testTheWidgetsPagesShowTheSameStates() async throws {
        let widgets = Self.resources.appendingPathComponent("Widgets")
        for page in ["AppFolder", "Notepad", "CPUMonitor", "Clock", "Calculator"] {
            let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
            w.loadFileURL(widgets.appendingPathComponent("\(page)/\(page).html"), allowingReadAccessTo: widgets)
            for _ in 0..<100 where w.isLoading || w.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
            _ = try await w.evaluateJavaScript(RetroFrameTheme.widgetThemeJS("snowleopard") + Win98Scheme.widgetOverrideJS(key: "snowleopard") + ";0")
            let r = try await w.callAsyncJavaScript("""
                const b=c=>getComputedStyle(document.querySelector('.mx-lights '+c)).backgroundImage, C=document.body.classList;
                C.remove('rm-blur');
                const off=['.mx-min','.mx-zoom'].map(c=>!document.querySelector('.mx-lights '+c).id);
                const n=b('.mx-close'), dis=b('.mx-min');
                setBtnState('lights','hover'); const h=b('.mx-close'), dis2=b('.mx-min');
                setBtnState('close','press'); const p=b('.mx-close'), other=b('.mx-zoom'); setBtnState('close','normal');
                const back=b('.mx-close')===h; setBtnState('lights','normal'); const rest=b('.mx-close')===n;
                C.add('rm-blur'); const i=b('.mx-close'), i2=b('.mx-zoom'); C.remove('rm-blur');
                const dead=off[0] ? dis===dis2 : dis!==dis2;
                return [new Set([n,h,p,i]).size===4, n.includes('image-set'), back, rest, dead].join();
                """, contentWorld: .page) as? String
            XCTAssertEqual(r, "true,true,true,true,true", page)
            if ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] != nil, let tiff = try? await w.takeSnapshot(configuration: nil).tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try save(rep, "mavericks-page-\(page).png")
            }
        }
    }

    // MARK: M5, M12: measures, and nothing carried over

    func testTheSmallBarsMeasuresAreMavericksAloneAndTheLargeOnesShared() throws {
        func centres() -> [CGFloat] { SnowLeopardChrome.lightOrigins().map { $0 + SnowLeopardChrome.lightD / 2 } }
        XCTAssertEqual(centres(), [14, 34, 54]); XCTAssertEqual(ChromeStyleFactory.snowLeopard().cornerRadius, 4)
        XCTAssertEqual(DockView.frostedFrontHeight, 4)
        for other in ["Aqua", "SnowLeopard"] {
            try use(other)
            XCTAssertNil(MavericksLook.lights, other)
            XCTAssertEqual(centres(), [15, 36, 57], other); XCTAssertEqual(ChromeStyleFactory.snowLeopard().cornerRadius, 5, other)
            XCTAssertEqual(DockView.frostedFrontHeight, 5, other)
        }
    }

    func testChangingThemesBackAndForthLeavesEachWindowAsItWas() throws {
        func window() throws -> Data {
            let v = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 300, height: 80), title: "Documents"); v.windowControls = true
            return bytes(try bitmap(v.bounds.size, 1) { v.displayIgnoringOpacity(v.bounds, in: NSGraphicsContext.current!) })
        }
        var first: [String: Data] = [:]
        for _ in 0..<3 {
            for t in ["Aqua", "Mavericks", "SnowLeopard", "Mavericks"] {
                try use(t)
                let d = try window()
                if let f = first[t] { XCTAssertEqual(f, d, t) } else { first[t] = d }
            }
        }
        XCTAssertNotEqual(first["Aqua"], first["Mavericks"])
    }

    // MARK: M6: the dock

    @MainActor func testTheShelfsFaceMarksAndReflection() throws {
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
        let face = try bitmap(NSSize(width: 200, height: 43), 1) { DockView.drawFrostedShelf(NSRect(x: 0, y: 0, width: 200, height: 43), alpha: 1) }
        let white = try XCTUnwrap(face.colorAt(x: 100, y: 42 - 3)?.usingColorSpace(.sRGB)), grey = try XCTUnwrap(face.colorAt(x: 100, y: 41)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(white.redComponent, 0.97); XCTAssertEqual(grey.redComponent, 0.54, accuracy: 0.06)

        let dock = DockView(frame: NSRect(x: 0, y: 0, width: 420, height: 120))
        let item = DockItemView(bundleID: "com.apple.finder", frame: NSRect(x: 30, y: 78 * 0.55 - 26, width: 52, height: 52))
        dock.addSubview(item)
        item.updateTheme(theme.config)
        let bare = item.layer?.sublayers?.count ?? 0
        item.setRunningIndicator(visible: false, theme: theme.config); XCTAssertEqual(item.layer?.sublayers?.count ?? 0, bare, "pinned, not running: no light")
        item.setRunningIndicator(visible: true, theme: theme.config); item.setRunningIndicator(visible: true, theme: theme.config)
        XCTAssertEqual(item.layer?.sublayers?.count, bare + 1, "running: one")
        let light = try XCTUnwrap(item.layer?.sublayers?.last)
        XCTAssertEqual(light.frame.size, NSSize(width: 28, height: 12)); XCTAssertEqual(light.frame.midX, item.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(item.frame.minY + light.frame.midY, 6, accuracy: 0.5)
        if let strip = item.reflectionLayer { XCTAssertEqual(strip.opacity, 0.315) }
        XCTAssertEqual(MavericksLook.runningLight(tile: 27).size.width, 24); XCTAssertEqual(MavericksLook.runningLight(tile: 28).size.width, 28)
    }

    // MARK: Pictures

    @MainActor func testPictures() async throws {
        guard ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] != nil else { throw XCTSkip("pictures only with RETROMAC_SNAPSHOT_DIR") }
        let set = try XCTUnwrap(MavericksLook.lights)
        for scale in [1, 2] {
            try save(try bitmap(NSSize(width: 190, height: 100), scale) {
                NSColor(white: 0.87, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 190, height: 100).fill()
                for (r, l) in [SnowLeopardChrome.Light.zoom, .minimize, .close].enumerated() {
                    for (c, s) in MavericksLook.LightState.allCases.enumerated() { MavericksLook.draw(l, s, in: NSRect(x: 15 + c * 35, y: 12 + r * 30, width: 14, height: 14), from: set) }
                }
            }, "mavericks-lights@\(scale)x.png")
            for controls in [true, false] {
                let v = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 420, height: 120), title: "Documents"); v.windowControls = controls
                try save(try bitmap(v.bounds.size, scale) { v.displayIgnoringOpacity(v.bounds, in: NSGraphicsContext.current!) }, "mavericks-window-\(controls)@\(scale)x.png")
            }
            let tv = SnowLeopardTVChromeView(frame: NSRect(x: 0, y: 0, width: 320, height: 60)); tv.title = "Television"
            try save(try bitmap(tv.bounds.size, scale) { tv.displayIgnoringOpacity(tv.bounds, in: NSGraphicsContext.current!) }, "mavericks-tv@\(scale)x.png")
        }
        let enabled = AppSettings.shared.dockEnabled, positions = AppSettings.shared.themeDockPositionOverride
        defer { AppSettings.shared.dockEnabled = enabled; AppSettings.shared.themeDockPositionOverride = positions }
        AppSettings.shared.dockEnabled = true
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
        for name in ["Mavericks", "Aqua"] {
            try use(name)
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 110)); host.wantsLayer = true
            let iv = NSImageView(frame: NSRect(x: 0, y: 0, width: 1000, height: 625))
            iv.image = NSImage(contentsOf: theme.url.appendingPathComponent("wallpaper.jpg")); iv.imageScaling = .scaleAxesIndependently
            host.addSubview(iv)
            let dock = DockView(frame: NSRect(x: 0, y: 0, width: 1000, height: theme.config.dock.height)); host.addSubview(dock)
            let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true); w.contentView = host
            dock.rebuildItems()
            try await Task.sleep(nanoseconds: 300_000_000)
            for scale in [1, 2] {
                host.layoutSubtreeIfNeeded()
                let rep = try bitmap(host.bounds.size, scale) {}
                host.cacheDisplay(in: host.bounds, to: rep)
                try save(rep, "mavericks-dock-\(name)@\(scale)x.png")
            }
        }
    }

    // MARK: P2 — M7, M8: stacks

    private func folder(_ colours: [NSColor]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stack-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (i, c) in colours.enumerated() {
            let png = try bitmap(NSSize(width: 64, height: 64), 1) { c.setFill(); NSRect(x: 0, y: 0, width: 64, height: 64).fill() }
            let url = dir.appendingPathComponent(String(format: "%02d.png", i))
            try XCTUnwrap(png.representation(using: .png, properties: [:])).write(to: url)
            // Names run forwards, dates backwards: the last name is the newest.
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(i * 60 - 3600))], ofItemAtPath: url.path)
        }
        return dir
    }
    private func forget(_ dir: URL) {
        var all = UserDefaults.standard.dictionary(forKey: "dockStackOptions") ?? [:]
        all[dir.path] = nil
        UserDefaults.standard.set(all, forKey: "dockStackOptions")
        try? FileManager.default.removeItem(at: dir)
        StackPreview.shared.keep(only: [])
    }
    /// The pile's middle, once its previews are there: the front thing's colour.
    private func front(_ dir: URL, is colour: (NSColor) -> Bool) -> Bool {
        let until = Date().addingTimeInterval(8)
        repeat {
            if let pile = StackPreview.shared.icon(for: dir.path, size: 52, density: 2, zoom: 1.8),
               let rep = pile.representations.first as? NSBitmapImageRep,
               let c = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB), c.alphaComponent > 0.9, colour(c) { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        } while Date() < until
        return false
    }
    private let red: (NSColor) -> Bool = { $0.redComponent > 0.8 && $0.greenComponent < 0.35 && $0.blueComponent < 0.35 }
    private let blue: (NSColor) -> Bool = { $0.blueComponent > 0.8 && $0.redComponent < 0.35 && $0.greenComponent < 0.35 }

    func testTheClosedStackLeadsWithWhatItsSortPutsFirst() throws {
        let srgb = { NSColor(srgbRed: $0, green: $1, blue: $2, alpha: 1) }
        for n in [1, 3, 4, 20] {
            let dir = try folder((0..<n).map { $0 == 0 ? srgb(1, 0, 0) : $0 == n - 1 ? srgb(0, 0, 1) : srgb(0, 1, 0) })
            defer { forget(dir) }
            StackOptions.save(StackOptions(sort: .name), for: dir.path)
            XCTAssertTrue(front(dir, is: red), "\(n) by name")
            StackOptions.save(StackOptions(sort: .dateModified), for: dir.path)
            XCTAssertTrue(front(dir, is: n == 1 ? red : blue), "\(n) by date")
        }
        let empty = try folder([]); defer { forget(empty) }
        XCTAssertNil(StackPreview.shared.icon(for: empty.path, size: 52), "an empty folder is shown as the folder")
    }

    func testAPileIsPaintedOnceAndLetGo() throws {
        let dir = try folder([.red, .green, .blue, .yellow]); defer { forget(dir) }
        XCTAssertTrue(front(dir) { _ in true })
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))   // the last preview is in
        for density in [1, 2] as [CGFloat] {
            let first = try XCTUnwrap(StackPreview.shared.icon(for: dir.path, size: 52, density: density, zoom: 1.8))
            if density == 1 { RunLoop.main.run(until: Date().addingTimeInterval(1.5)) }
            let ready = StackPreview.shared.icon(for: dir.path, size: 52, density: density, zoom: 1.8)
            for _ in 0..<20 { XCTAssertTrue(StackPreview.shared.icon(for: dir.path, size: 52, density: density, zoom: 1.8) === ready) }
            XCTAssertEqual(first.representations.map(\.pixelsWide).sorted(), [Int(52 * density), Int((52 * 1.8 * density).rounded())],
                           "one picture at rest, one for the full zoom")
        }
        for _ in 0..<10 {
            StackPreview.shared.keep(only: [])
            XCTAssertTrue(StackPreview.shared.watchedFolders.isEmpty)
            _ = StackPreview.shared.icon(for: dir.path, size: 52)
            XCTAssertEqual(StackPreview.shared.watchedFolders, [dir.path])
        }
    }

    func testASideDocksGridStandsBesideItsTileOnItsDisplay() throws {
        let visible = NSRect(x: 1470, y: 0, width: 1920, height: 1055), size = NSSize(width: 500, height: 400)
        for y in [10, 500, 1000] as [CGFloat] {
            let l = NSRect(x: 1474, y: y, width: 52, height: 52), r = NSRect(x: 3334, y: y, width: 52, height: 52)
            let left = DockStackController.gridBeside(l, size: size, dock: "left", visible: visible)
            let right = DockStackController.gridBeside(r, size: size, dock: "right", visible: visible)
            XCTAssertEqual(left.minX, l.maxX + 6); XCTAssertEqual(right.maxX, r.minX - 6)
            XCTAssertTrue(visible.contains(left) && visible.contains(right))
        }
        for (edge, name) in [(NSRectEdge.minX, "left"), (.maxX, "right"), (.minY, "bottom")] {
            let grid = DockStackView(frame: .zero)
            grid.chrome = "snowleopard"; grid.openTile = true; grid.canGoBack = true
            grid.folderURL = URL(fileURLWithPath: "/Library"); grid.files = (0..<20).map { URL(fileURLWithPath: "/Library/Item \($0)") }
            grid.iconSize = 56; grid.cols = 6; grid.gap = 8; grid.labelH = 14; grid.headerH = 24; grid.footerH = 0; grid.pad = 12
            grid.cellW = 98; grid.cellH = 76; grid.contentRows = 4
            grid.noseH = 13; grid.noseEdge = edge; grid.noseCenter = 120
            let side = edge != .minY
            grid.frame = NSRect(x: 0, y: 0, width: 24 + 6 * 98 + 40 + (side ? 13 : 0), height: 24 + 24 + 2 * 76 + 8 + (side ? 0 : 13))
            // The place in the grid is kept for the way back, as far as there is something to scroll.
            grid.place = DockStackView.Place(scroll: 90, hovered: 9)
            XCTAssertEqual(grid.place.scroll, 90); XCTAssertEqual(grid.place.hovered, 9)
            let rep = try bitmap(grid.bounds.size, 2) {}
            grid.cacheDisplay(in: grid.bounds, to: rep)
            try save(rep, "mavericks-stack-\(name).png")
            // The nose is drawn on its edge, at its height, and nowhere else.
            func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat { rep.colorAt(x: Int(x * 2), y: Int(y * 2))?.alphaComponent ?? 0 }
            let w = grid.frame.width, h = grid.frame.height
            XCTAssertTrue(alpha(6, 120) > 0.5)
            XCTAssertEqual(alpha(6, 30) > 0.5, edge != .minX)
            XCTAssertEqual(alpha(w - 6, 30) > 0.5, edge != .maxX)
            XCTAssertTrue(alpha(w - 8, 120) > 0.5)
            XCTAssertTrue(alpha(120, h - 8) > 0.5)
            XCTAssertEqual(alpha(300, h - 6) > 0.5, edge != .minY)
        }
    }

    // MARK: M10, M13: displays and the wave

    func testTheDockComesOnlyForASecondPushAtAnOuterLowerEdge() {
        let displays = [(id: "main", frame: CGRect(x: 0, y: 0, width: 1470, height: 956)),
                        (id: "right", frame: CGRect(x: 1470, y: 100, width: 1920, height: 1080)),
                        (id: "above", frame: CGRect(x: 0, y: 956, width: 1470, height: 900))]
        XCTAssertEqual(DockPull.edge(at: CGPoint(x: 2000, y: 100.5), displays: displays), "right")
        XCTAssertNil(DockPull.edge(at: CGPoint(x: 2000, y: 300), displays: displays))
        XCTAssertNil(DockPull.edge(at: CGPoint(x: 700, y: 956.5), displays: displays), "the pointer goes on to the display below")
        var pull = DockPull()
        XCTAssertFalse(pull.move(down: 400, on: "right", now: 0), "arriving with a swing")
        XCTAssertFalse(pull.move(down: 0, on: "right", now: 1))
        XCTAssertFalse(pull.move(down: 40, on: "right", now: 1.1))
        XCTAssertFalse(pull.move(down: 0, on: nil, now: 1.2), "left the edge: counted anew")
        XCTAssertFalse(pull.move(down: 40, on: "right", now: 1.3))
        XCTAssertFalse(pull.move(down: 40, on: "right", now: 1.7))
        XCTAssertTrue(pull.move(down: 40, on: "right", now: 1.8), "a deliberate push")
    }

    func testTheOtherDisplaysBarShowsTheSameTitlesFaintly() throws {
        XCTAssertTrue(ClassicMenuBarController.dims("AB-1", active: "AB-2"))
        XCTAssertFalse(ClassicMenuBarController.dims("AB-1", active: "ab-1"))
        XCTAssertFalse(ClassicMenuBarController.dims("AB-1", active: nil), "unknown: none is dimmed")
        // The active display lies left of and above the main one: the titles count from its corner.
        let app = AXUIElementCreateSystemWide()
        let raw = [0, 1, 2].map { RealMenu(slot: $0, title: ["Apple", "Finder", "File"][$0], frame: CGRect(x: -1910 + $0 * 60, y: -300, width: 50, height: 24), element: app) }
        let shown = RealMenu.onBar(raw, display: CGRect(x: -1920, y: -300, width: 1920, height: 1080))
        XCTAssertEqual(shown.map(\.title), ["Finder", "File"]); XCTAssertEqual(shown.first?.frame.minX, 70)
        XCTAssertTrue(RealMenu.onBar(raw, display: CGRect(x: 0, y: 0, width: 1470, height: 956)).isEmpty)
        var darkest: [CGFloat] = []
        for dimmed in [false, true] {
            let v = ClassicMenuBarView(frame: NSRect(x: 0, y: 0, width: 1200, height: 24)); v.appMenus = shown; v.dimmed = dimmed
            let rep = try bitmap(v.bounds.size, 2) { v.displayIgnoringOpacity(v.bounds, in: NSGraphicsContext.current!) }
            try save(rep, "mavericks-bar-\(dimmed ? "dimmed" : "active").png")
            darkest.append((130..<400).flatMap { x in (8..<40).map { rep.colorAt(x: x, y: $0)?.usingColorSpace(.sRGB)?.brightnessComponent ?? 1 } }.min() ?? 1)
            XCTAssertEqual(rep.colorAt(x: 1000, y: 44)?.alphaComponent ?? 0, 1, accuracy: 0.01, "the bar itself stays solid")
        }
        XCTAssertLessThan(darkest[0], 0.2); XCTAssertGreaterThan(darkest[1], 0.35)
    }

    func testTheWaveFillsWideAndTallerScreensEvenly() throws {
        let wave = Self.resources.appendingPathComponent("Themes/MacOSX-Mavericks.retromactheme/wallpaper.jpg")
        XCTAssertEqual(SecondaryMenuBarCover.topBand(of: wave, screen: CGSize(width: 1920, height: 1080), height: 22)?.width, 3840, "16:9 whole")
        XCTAssertEqual(Double(SecondaryMenuBarCover.topBand(of: wave, screen: CGSize(width: 2560, height: 1600), height: 22)?.width ?? 0), 3456, accuracy: 1, "16:10 cut at the sides alone")
    }

    /// Its desktop is empty, but the layer that takes the right-click is there; no other empty desktop gets it.
    func testTheEmptyDesktopHasItsMenuAndItsPictures() throws {
        func bundle(_ dir: String) throws -> ThemeBundle { try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/\(dir).retromactheme"), isBuiltIn: true) }
        let mavericks = try bundle("MacOSX-Mavericks")
        XCTAssertTrue(DesktopIconsController.entries(for: mavericks).isEmpty)
        XCTAssertTrue(DesktopIconsController.isBareMac(mavericks.config))
        for dir in ["MacOSX-SnowLeopard", "NeXTSTEP", "AtariTOS404", "Solaris8-CDE", "Windows31"] { XCTAssertFalse(DesktopIconsController.isBareMac(try bundle(dir).config), dir) }
        XCTAssertFalse(DesktopIconsController.isBareMac(nil))
        let options = mavericks.wallpaperOptions()
        XCTAssertEqual(options.count, mavericks.config.wallpapers?.count, "every picture in the list is there")
        for o in options { XCTAssertNotNil(NSImage(contentsOf: o.url), o.name) }
    }
}
