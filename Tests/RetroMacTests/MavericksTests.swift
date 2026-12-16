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
}
