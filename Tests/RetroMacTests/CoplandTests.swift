import XCTest
import WebKit
import ObjectiveC
@testable import RetroMac

/// Copland D11E4 (document 74): real folders, naming, selection, title boxes, scroll boxes, the
/// Apple and File menus, the message, the pattern panel and the zoom. Nothing comes on screen; the
/// files are the test's own. With RETROMAC_SNAPSHOT_DIR set the pieces are drawn there at 1x and 2x.
final class CoplandTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private static let fonts = ["Fonts/ChiKareGo2.ttf", "Fonts/PixelOperator.ttf", "Fonts/DejaVuSans.ttf", "Fonts/DejaVuSans-Bold.ttf", "Fonts/DejaVuSans-Oblique.ttf",
                                "Widgets/AppFolder/FindersKeepers.woff2"].map(resources.appendingPathComponent)
    private var folder: URL!
    private var original: Method?, saved: IMP?

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("copland-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The app's own pictures and fonts: the test runner's bundle has none.
        let m = try XCTUnwrap(class_getInstanceMethod(Bundle.self, #selector(getter: Bundle.resourceURL)))
        let block: @convention(block) (Bundle) -> NSURL? = { _ in Self.resources as NSURL }
        original = m; saved = method_setImplementation(m, imp_implementationWithBlock(block))
        for f in Self.fonts { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        ThemeManager.shared.useForTesting(try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/MacOS8-Copland.retromactheme"), isBuiltIn: true))
        AppleMenuController.clearIconCache()
    }
    override func tearDown() {
        if let original, let saved { method_setImplementation(original, saved) }
        // The title bar pictures of TitleBarGalleryTests are made without them.
        for f in Self.fonts { CTFontManagerUnregisterFontsForURL(f as CFURL, .process, nil) }
        ThemeManager.shared.useForTesting(nil)
        AppleMenuController.clearIconCache()
        chmod(folder.path, 0o755)
        try? FileManager.default.removeItem(at: folder)
    }
    private func make(_ names: String..., folders: Bool = true) throws {
        for n in names {
            let u = folder.appendingPathComponent(n)
            if folders { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false) } else { try Data(n.utf8).write(to: u) }
        }
    }

    // MARK: A01 to A03, A05: the folder

    func testListingCountsWhatIsShownAndGivesTheVolumesOwnValues() throws {
        try make("Alpha", "Beta"); try make("note.txt", ".hidden", folders: false)
        var f = CoplandFolder.read(folder)
        XCTAssertEqual(f.state, .ok); XCTAssertTrue(f.writable)
        XCTAssertEqual(f.items.map(\.url.lastPathComponent), ["Alpha", "Beta", "note.txt"])
        XCTAssertEqual(f.items.map(\.icon), ["folder", "folder", "document"])
        try make("Gamma")
        f = CoplandFolder.read(folder)
        XCTAssertEqual(f.items.count, 4)
        let total = try XCTUnwrap(folder.resourceValues(forKeys: [.volumeTotalCapacityKey]).volumeTotalCapacity)
        let v = try XCTUnwrap(f.volume)
        XCTAssertEqual(v.used + v.free, Int64(total), "both from one basis")
        XCTAssertTrue(CoplandFolder.size(8_200_000).contains("MB"), "the unit that fits, not always GB")
        XCTAssertEqual(CoplandFolder.size(nil), "\u{2014}")
    }

    func testRefusedGoneAndEmptyAreToldApart() throws {
        let empty = CoplandFolder.read(folder)
        XCTAssertEqual(empty.state, .ok); XCTAssertEqual(empty.message, "This folder is empty.")
        chmod(folder.path, 0o555)
        XCTAssertFalse(CoplandFolder.read(folder).writable)
        chmod(folder.path, 0o000)
        let denied = CoplandFolder.read(folder)
        XCTAssertEqual(denied.state, .denied); XCTAssertNil(denied.volume); XCTAssertTrue(denied.message.contains("not allowed"))
        chmod(folder.path, 0o755)
        XCTAssertEqual(CoplandFolder.read(folder.appendingPathComponent("nowhere")).state, .gone)
        // An ejected disk whose folder is there again on another volume is not that folder.
        XCTAssertEqual(CoplandFolder.read(folder, device: (empty.device ?? 0) + 1).state, .gone)
        XCTAssertEqual(CoplandFolder.state(of: NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))), .failed)
    }

    func testTheSamePlaceIsOneWindow() throws {
        try make("Alpha")
        let link = folder.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appendingPathComponent("Alpha"))
        XCTAssertTrue(CoplandFolder.target(of: link).isFolder)
        XCTAssertEqual(CoplandFolder.canonicalPath(folder.appendingPathComponent("Alpha/../Alpha/")), CoplandFolder.canonicalPath(folder.appendingPathComponent("Alpha")))
    }

    func testNamingNeverWritesOverWhatIsThere() throws {
        try make("Alpha"); try make("note.txt", folders: false)
        let file = folder.appendingPathComponent("note.txt"), alpha = folder.appendingPathComponent("Alpha")
        XCTAssertNil(CoplandFolder.name(folder.appendingPathComponent("Beta"), from: nil))
        XCTAssertNotNil(CoplandFolder.name(alpha, from: nil))
        XCTAssertNotNil(CoplandFolder.name(alpha, from: file))
        XCTAssertNotNil(CoplandFolder.name(file, from: nil))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "note.txt")
        XCTAssertNil(CoplandFolder.name(folder.appendingPathComponent("letter.txt"), from: file))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["Alpha", "Beta", "letter.txt"])
    }

    // MARK: The page

    private final class Posts: NSObject, WKScriptMessageHandler {
        var all: [[String: Any]] = []
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if let d = m.body as? [String: Any] { all.append(d) } }
        func names(_ a: String) -> [[String: Any]] { all.filter { $0["a"] as? String == a } }
    }
    @MainActor private func page(_ posts: Posts, size: NSSize = NSSize(width: 426, height: 225), copland: Bool = true) async throws -> WKWebView {
        let c = WKWebViewConfiguration()
        c.userContentController.add(posts, name: "appfolder")
        let w = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: c)
        let root = Self.resources.appendingPathComponent("Widgets/AppFolder")
        w.loadFileURL(root.appendingPathComponent("AppFolder.html"), allowingReadAccessTo: root)
        for _ in 0..<100 where w.isLoading || w.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        _ = try await js(w, "setTheme('macos9'); return ''")
        if copland { _ = try await w.evaluateJavaScript(CoplandWidgetChrome.js + ";0") }
        _ = try await js(w, "await document.fonts.load('16px Geneva_9'); await document.fonts.load('16px Geneva_9_rest'); return ''")
        return w
    }
    @MainActor @discardableResult private func js(_ w: WKWebView, _ s: String) async throws -> String {
        try await w.callAsyncJavaScript(s, contentWorld: .page) as? String ?? ""
    }
    @MainActor private func fill(_ w: WKWebView, _ f: CoplandFolder, select: String? = nil) async throws {
        let icons = Dictionary(uniqueKeysWithValues: ["folder", "harddrive", "generic", "document"].map { ($0, ThemeManager.shared.iconDataURL($0 + ".png") ?? "") })
        let json = try XCTUnwrap(f.json(icons: icons, images: [:], select: select, moved: [:]))
        try await js(w, "setTitle('Copland HD'); setFolder(\(json)); return ''")
    }
    @MainActor private func save(_ w: WKWebView, _ name: String) async throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { return }
        try await Task.sleep(nanoseconds: 200_000_000)
        let c = WKSnapshotConfiguration(); c.afterScreenUpdates = false
        let img = try await w.takeSnapshot(configuration: c)
        let rep = try XCTUnwrap(img.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
    }

    /// A07: 19 px in both tracks, flush at both ends, hidden with nothing to scroll, never longer
    /// than its track; Mac OS 9's goes on following the share shown.
    @MainActor func testScrollBoxesAre19PixelsAndReachBothEnds() async throws {
        let measure = """
            const r=a=>{const t=document.querySelector('.sb-trough[data-trough='+a+']'),k=t.firstElementChild,v=a==='v';
              const b=k.getBoundingClientRect(),o=t.getBoundingClientRect();
              return [v?b.height:b.width, v?b.top-o.top:b.left-o.left, v?o.bottom-b.bottom:o.right-b.right, getComputedStyle(k).display==='none'?1:0].map(Math.round).join(',')};
            """
        let posts = Posts(), w = try await page(posts)
        var f = CoplandFolder.read(folder)
        for n in [0, 1, 60] {
            f.items = (0..<n).map { .init(url: folder.appendingPathComponent("i\($0)"), name: "Object \($0)", isFolder: true, icon: "folder") }
            try await fill(w, f)
            let top = try await js(w, measure + "return r('v')").split(separator: ",").compactMap { Int($0) }
            if n < 60 { XCTAssertEqual(top[3], 1, "nothing to scroll: an empty track"); continue }
            XCTAssertEqual(Array(top[0...1]), [19, 0]); XCTAssertEqual(top[3], 0)
            let end = try await js(w, measure + """
                const c=document.querySelector('.be-content'); c.dispatchEvent(new WheelEvent('wheel',{deltaY:1e6,bubbles:true,cancelable:true}));
                const last=[...document.querySelectorAll('.be-item')].pop().getBoundingClientRect(), v=c.getBoundingClientRect();
                return r('v')+','+(last.bottom<=v.bottom?1:0)
                """).split(separator: ",").compactMap { Int($0) }
            XCTAssertEqual(end[0], 19); XCTAssertEqual(end[2], 0); XCTAssertEqual(end[4], 1, "the last object is fully in view")
        }
        // Sideways, and a track shorter than the box.
        let narrow = try await page(posts, size: NSSize(width: 120, height: 92))
        try await fill(narrow, f)
        let h = try await js(narrow, measure + "document.querySelector('.be-content').dispatchEvent(new WheelEvent('wheel',{deltaX:1e6,deltaY:1e6,bubbles:true,cancelable:true})); return r('h')+','+r('v')").split(separator: ",").compactMap { Int($0) }
        XCTAssertEqual(h[2], 0); XCTAssertLessThanOrEqual(h[0], 19); XCTAssertGreaterThanOrEqual(h[1], 0)
        XCTAssertEqual(h[6], 0); XCTAssertGreaterThanOrEqual(h[5], 0)

        let nine = try await page(posts, copland: false)
        let apps = (0..<60).map { "{id:'\($0)',name:'n\($0)'}" }.joined(separator: ",")
        let length = try await js(nine, "setApps([\(apps)]); return String(document.querySelector('.sb-thumb[data-thumb=v]').offsetHeight)")
        XCTAssertNotEqual(length, "19", "Mac OS 9's box is as before")
    }

    /// A06: a held box shows D11E4's pressed picture and nothing once it is let go.
    @MainActor func testHeldTitleBoxesShowTheirPressedPictures() async throws {
        let w = try await page(Posts())
        for id in ["close", "collapse", "zoom"] {
            let r = try await js(w, """
                const e=document.getElementById('m9\(id)'), b=()=>getComputedStyle(e).backgroundImage, a=b();
                setBtnState('\(id)','press'); const p=b(); setBtnState('\(id)','normal'); return [a!==p, a===b(), a.length>100].join()
                """)
            XCTAssertEqual(r, "true,true,true", id)
        }
    }

    /// A02 and A05: three values; a new folder is a draft that is handed over once, Escape drops it.
    @MainActor func testNamingInThePage() async throws {
        try make("Alpha", "Beta", "Gamma", "Delta")
        let posts = Posts(), w = try await page(posts)
        try await fill(w, CoplandFolder.read(folder))
        let info = try await js(w, "return [...document.querySelectorAll('#m9info span')].map(s=>s.textContent).join('|')").split(separator: "|")
        XCTAssertEqual(info.first, "4 items"); XCTAssertTrue(info[1].hasSuffix(" in disk")); XCTAssertTrue(info[2].hasSuffix(" available"))
        try await save(w, "copland-folder.png")

        let key = "const k=n=>document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:n,bubbles:true,cancelable:true}));"
        let names = "return [...document.querySelectorAll('.be-item')].length+' '+(document.querySelector('.cop-name')||{value:'-'}).value"
        var r = try await js(w, "editName('',null); " + names)
        XCTAssertEqual(r, "5 untitled folder")
        try await save(w, "copland-naming.png")
        r = try await js(w, key + "k('Escape'); " + names)
        XCTAssertEqual(r, "4 -"); XCTAssertEqual(posts.names("name").count, 0, "Escape hands nothing over")
        r = try await js(w, key + "editName('',null); document.activeElement.value='Alpha'; k('Enter'); k('Enter'); " + names)
        XCTAssertEqual(r, "5 Alpha")
        XCTAssertEqual(posts.names("name").count, 1, "once, however often Return is pressed")
        // A listing that comes meanwhile waits; a refused name is there again as typed.
        try await fill(w, CoplandFolder.read(folder))
        r = try await js(w, "nameRefused(); " + names)
        XCTAssertEqual(r, "5 Alpha")
        r = try await js(w, "nameDone(true); " + names)
        XCTAssertEqual(r, "4 -")
        // Selecting by keyboard and by code reports the path; the empty field and Escape let go.
        _ = try await js(w, "document.body.focus(); document.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',bubbles:true})); return ''")
        XCTAssertEqual((posts.names("sel").last?["path"] as? String).map { ($0 as NSString).lastPathComponent }, "Alpha")
        try await save(w, "copland-selected.png")
        _ = try await js(w, "document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true})); return ''")
        XCTAssertEqual(posts.names("sel").last?["path"] as? String, "")
    }

    /// A03: no object and no count from a folder that cannot be read, but a way on.
    @MainActor func testAFolderThatCannotBeReadSaysSo() async throws {
        chmod(folder.path, 0o000)
        let posts = Posts(), w = try await page(posts)
        try await fill(w, CoplandFolder.read(folder))
        let r = try await js(w, "const b=[...document.querySelectorAll('.cop-btn')]; b[0].click(); return document.querySelector('#m9info span').textContent+'|'+b.map(x=>x.textContent).join()")
        XCTAssertEqual(r, "\u{2014}|Try Again,Show in Finder")
        XCTAssertEqual(posts.names("reload").count, 1)
        _ = try await js(w, "editName('',null); return ''")
        XCTAssertEqual(posts.names("draft").count, 0, "nothing is written into it")
        try await save(w, "copland-denied.png")
    }

    /// A14: 1,000 objects in one go.
    @MainActor func testAThousandObjects() async throws {
        let w = try await page(Posts())
        for i in 0..<1000 { try Data().write(to: folder.appendingPathComponent("file \(i)")) }
        let start = Date()
        let f = CoplandFolder.read(folder)
        try await fill(w, f)
        let n = try await js(w, "return String(document.querySelectorAll('.be-item').length)")
        XCTAssertEqual(n, "1000")
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    // MARK: A04: the desktop

    @MainActor func testSelectionDarkensThePictureAndKeepsTheTrashFull() throws {
        // D11E4's own pairs, off its desktop and its open disk.
        for (from, to) in [((204, 204, 255), (51, 51, 127)), ((221, 221, 221), (110, 110, 110)), ((0, 0, 0), (0, 0, 0))] {
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 8, bitsPerPixel: 32))
            let p = try XCTUnwrap(rep.bitmapData)
            for (i, v) in [from.0, from.1, from.2, 255, 0, 0, 0, 0].enumerated() { p[i] = UInt8(v) }
            let img = NSImage(size: NSSize(width: 2, height: 1)); img.addRepresentation(rep)
            let q = try XCTUnwrap((CoplandFolder.darkened(img).representations.first as? NSBitmapImageRep)?.bitmapData)
            for (i, v) in [to.0, to.1, to.2, 255].enumerated() { XCTAssertEqual(Int(q[i]), v, accuracy: 2) }
            XCTAssertEqual(q[7], 0, "what is see-through stays so")
        }
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
        func icon(_ n: String) throws -> NSImage { try XCTUnwrap(theme.iconResource(n).flatMap(NSImage.init(contentsOf:))) }
        let entry = try XCTUnwrap(theme.config.desktopIcons?.first { $0.type == "trash" })
        let empty = try icon("trash_empty.png"), full = try icon("trash_full.png")
        let v = DesktopIconView(entry: entry, image: empty, fullImage: full, iconSize: 32, isPixelated: true, labelStyle: theme.config.desktopLabel)
        v.coplandStyle = true
        v.frame = NSRect(x: 0, y: 0, width: 80, height: 72)
        func shown() -> NSImage? { v.layout(); draw(v); return v.subviews.compactMap { ($0 as? NSImageView)?.image }.first }
        XCTAssertTrue(shown() === empty)
        v.setTrashFull(true); XCTAssertTrue(shown() === full)
        v.select(); XCTAssertFalse(shown() === full); XCTAssertFalse(shown() === empty)
        v.setTrashFull(false); v.setTrashFull(true)
        v.deselect(); XCTAssertTrue(shown() === full, "let go, the Trash is still full")
    }

    @discardableResult private func draw(_ v: NSView, scale: CGFloat = 1) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * scale), pixelsHigh: Int(v.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep
    }

    // MARK: A08: the menus

    func testTheAppleMenuHasNothingFromLaterSystems() throws {
        let rows = AppleMenuController.shared.items()
        XCTAssertEqual(rows.map(\.title).filter { !$0.isEmpty },
                       ["About This Computer\u{2026}", "Applications", "Calculator", "Control Panels", "Recent Applications", "Recent Documents"])
        // Six pictures, no two alike, each with a 16 px drawing for a 1x screen.
        let pictures = try rows.filter { !$0.title.isEmpty }.map { r -> Data in
            let i = try XCTUnwrap(r.icon, r.title)
            XCTAssertEqual(i.size, NSSize(width: 16, height: 16), r.title)
            return try XCTUnwrap((i.representations.first { $0.pixelsWide == 16 } as? NSBitmapImageRep)?.tiffRepresentation, r.title)
        }
        XCTAssertEqual(Set(pictures).count, 6)
    }

    func testTheFileMenuBelongsToCoplandsWindowsOnly() throws {
        let view = ClassicAbout.makeView(.copland), w = AboutWindow.make(view, title: "About")
        XCTAssertTrue(CoplandMenus.owns(w))
        XCTAssertFalse(CoplandMenus.owns(nil)); XCTAssertFalse(CoplandMenus.owns(NSWindow()))
        let rows = CoplandMenus.items(for: w)
        XCTAssertEqual(rows.map(\.title).filter { !$0.isEmpty }, ["New Folder", "Open", "Rename", "Show in Finder", "Find\u{2026}", "Close Window"])
        XCTAssertEqual(rows.filter { !$0.dimmed && !$0.title.isEmpty }.map(\.title), ["Find\u{2026}", "Close Window"], "no folder in front: nothing to change")
        ThemeManager.shared.useForTesting(nil)
        XCTAssertFalse(CoplandMenus.owns(w))
    }

    // MARK: A11: the zoom

    func testZoomStaysOnItsScreen() {
        let right = NSRect(x: 1440, y: 100, width: 1280, height: 700)
        let z = AppFolderController.zoomed(NSRect(x: 2600, y: 200, width: 426, height: 300), in: right)
        XCTAssertTrue(right.contains(z)); XCTAssertEqual(z.size, NSSize(width: 820, height: 620))
        let tiny = NSRect(x: 0, y: 0, width: 640, height: 440)
        XCTAssertTrue(tiny.contains(AppFolderController.zoomed(NSRect(x: 300, y: 100, width: 426, height: 300), in: tiny)))
        // The display went: the window's old place is brought into the one left.
        let back = AppFolderController.fitted(NSRect(x: 2600, y: 900, width: 426, height: 300), in: tiny)
        XCTAssertTrue(tiny.contains(back)); XCTAssertEqual(back.size, NSSize(width: 426, height: 300))
        let home = NSRect(x: 50, y: 60, width: 426, height: 300)
        XCTAssertEqual(AppFolderController.fitted(home, in: tiny), home, "a window in view stays where it is")
    }

    // MARK: A12: message and control panel

    private func key(_ c: String, _ code: UInt16, in w: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil,
                                       characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code))
    }

    func testTheMessageAnswersReturnAndEscape() throws {
        var chosen: [Int] = [], closed = 0
        let v = CoplandAlert.makeView("Create the folder \u{201C}untitled folder\u{201D} before closing the window?", buttons: ["Don\u{2019}t Save", "Cancel", "Save"], standard: 2) { chosen.append($0) }
        let w = AboutWindow.make(v, title: "Message")
        w.onClose = { closed += 1 }
        XCTAssertTrue(w.performKeyEquivalent(with: try key("\r", 36, in: w)))
        XCTAssertEqual(chosen, [2], "Return is the framed button")
        w.cancelOperation(nil)
        XCTAssertEqual(closed, 1); XCTAssertEqual(chosen, [2], "Escape answers none of them")
        let frames = v.subviews.map(\.frame)
        XCTAssertTrue(frames.allSatisfy(v.bounds.contains))
        for i in frames.indices.dropLast() { XCTAssertFalse(frames[i].intersects(frames[i + 1])) }
    }

    func testPatternsChangeNothingBeforeOK() throws {
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme), options = theme.wallpaperOptions()
        XCTAssertEqual(options.count, 10)
        var applied: [String] = []
        let v = CoplandPatternView(patterns: options, current: "tile-shale.png") { applied.append($0) }
        XCTAssertEqual(v.selected, "tile-shale.png")
        var looks = Set<Data>()
        for i in options.indices {
            v.select(i)
            looks.insert(try XCTUnwrap(draw(v).tiffRepresentation))
        }
        XCTAssertEqual(looks.count, 10, "each pattern shows its own picture")
        v.cancel(); XCTAssertEqual(applied, [])
        v.ok(); XCTAssertEqual(applied, [options[9].url.lastPathComponent])
    }

    @MainActor func testSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { throw XCTSkip("RETROMAC_SNAPSHOT_DIR is not set") }
        let theme = try XCTUnwrap(ThemeManager.shared.activeTheme)
        let desk = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 80))
        desk.wantsLayer = true; desk.layer?.backgroundColor = NSColor(srgbRed: 0.4, green: 0.3, blue: 0.6, alpha: 1).cgColor
        for (i, name) in ["Trash", "Copland HD", "Mac OS 8 Applications", "Jörgs Müll", "Trash"].enumerated() {
            let e = DockThemeConfig.DesktopIconEntry(name: name, icon: "folder.png", type: "folder")
            let img = try XCTUnwrap(theme.iconResource(i == 4 ? "trash_full.png" : i == 1 ? "harddrive.png" : "folder.png").flatMap(NSImage.init(contentsOf:)))
            let v = DesktopIconView(entry: e, image: img, fullImage: nil, iconSize: 32, isPixelated: true, labelStyle: theme.config.desktopLabel)
            v.coplandStyle = true; v.frame = NSRect(x: CGFloat(i) * 84, y: 4, width: 80, height: 72); if i == 1 || i == 4 { v.select() }
            desk.addSubview(v); v.layout()
        }
        let views: [(String, NSView)] = [
            ("desktop", desk), ("about", ClassicAbout.makeView(.copland)),
            ("alert", CoplandAlert.makeView("Create the folder \u{201C}untitled folder\u{201D} before closing the window?", buttons: ["Don\u{2019}t Save", "Cancel", "Save"], standard: 2) { _ in }),
            ("patterns", CoplandPatternView(patterns: theme.wallpaperOptions(), current: "tile-copland.png") { _ in }),
        ]
        for (name, v) in views { for s in [1, 2] {
            try draw(v, scale: CGFloat(s)).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("copland-\(name)@\(s)x.png"))
        } }
    }
}
