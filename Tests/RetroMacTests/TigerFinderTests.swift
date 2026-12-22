import XCTest
@testable import RetroMac

/// Tiger's Finder and Spotlight: the file model, the groups, and the window drawn offscreen
/// (with RETROMAC_SNAPSHOT_DIR set, to tiger-finder-icons/list/columns.png).
final class TigerFinderTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rmfinder-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Pictures"), withIntermediateDirectories: true)
        try Data(count: 2048).write(to: dir.appendingPathComponent("Read Me.txt"))
        try Data(count: 10).write(to: dir.appendingPathComponent("item 10.txt"))
        try Data(count: 20).write(to: dir.appendingPathComponent("item 2.txt"))
        try Data().write(to: dir.appendingPathComponent(".hidden"))
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testChildrenSkipHiddenAndSortLikeFinder() {
        let names = FinderItem.children(of: dir).map(\.name)
        XCTAssertEqual(names, ["Documents", "item 2.txt", "item 10.txt", "Pictures", "Read Me.txt"])
        let bySize = FinderItem.sorted(FinderItem.children(of: dir).filter { !$0.isFolder }, by: "size", ascending: false)
        XCTAssertEqual(bySize.first?.name, "Read Me.txt")
        XCTAssertTrue(FinderItem.children(of: dir.appendingPathComponent("missing")).isEmpty)
    }

    func testUnusedNameCountsUp() throws {
        XCTAssertEqual(FinderItem.unusedURL(in: dir, base: "Documents", ext: "").lastPathComponent, "Documents 2")
        XCTAssertEqual(FinderItem.unusedURL(in: dir, base: "Read Me copy", ext: "txt").lastPathComponent, "Read Me copy.txt")
    }

    func testSpotlightGroupsInTigersOrder() {
        XCTAssertEqual(SpotlightSearch.category(["com.apple.application-bundle", "com.apple.application"]), "Applications")
        XCTAssertEqual(SpotlightSearch.category(["public.folder"]), "Folders")
        XCTAssertEqual(SpotlightSearch.category(["com.adobe.pdf", "public.content"]), "PDF Documents")
        XCTAssertEqual(SpotlightSearch.category(["public.jpeg", "public.image"]), "Images")
        XCTAssertEqual(SpotlightSearch.category(["public.plain-text", "public.text"]), "Documents")
        XCTAssertEqual(SpotlightSearch.order.first, "Applications")
    }

    @MainActor
    func testWindowDrawsInAllThreeViews() throws {
        let f = TigerFinder()
        f.wire()
        f.go(to: dir, record: false)
        let chrome = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 760, height: 470), title: "rmfinder", showNav: false)
        chrome.embed(f.view)
        for (m, name) in [(TigerFinder.Mode.icons, "icons"), (.list, "list"), (.columns, "columns")] {
            f.setMode(m)
            chrome.layoutSubtreeIfNeeded()
            f.view.icons.collectionViewLayout?.invalidateLayout()
            f.view.icons.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(chrome.bitmapImageRepForCachingDisplay(in: chrome.bounds))
            chrome.cacheDisplay(in: chrome.bounds, to: rep)
            if let out = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] {
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("tiger-finder-\(name).png"))
            }
        }
        XCTAssertEqual(f.view.status.stringValue.hasPrefix("5 items"), true, f.view.status.stringValue)
        XCTAssertEqual(f.view.list.numberOfRows, 5)
    }
}

/// Lastenheft 81, P2-02: the own Finder under Tiger and Snow Leopard has the pill that takes
/// toolbar and sidebar away, and its lights show their signs together while the pointer is over
/// the group (tiger-pill-*.png and snow-pill-*.png with RETROMAC_SNAPSHOT_DIR).
final class FinderPillTests: XCTestCase {
    private var dock = false
    override func setUp() { dock = AppSettings.shared.dockEnabled; AppSettings.shared.dockEnabled = true }
    override func tearDown() { ThemeManager.shared.useForTesting(nil); AppSettings.shared.dockEnabled = dock }

    private func picture(_ v: NSView) -> NSBitmapImageRep {
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep
    }

    @MainActor
    func testPillAndSharedLights() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (dir, name) in [("MacOSX-Tiger", "tiger"), ("MacOSX-SnowLeopard", "snow")] {
            ThemeManager.shared.useForTesting(try ThemeBundle(url: root.appendingPathComponent("Resources/Themes/\(dir).retromactheme"), isBuiltIn: true))
            let f = TigerFinder()
            f.wire()
            f.go(to: FileManager.default.temporaryDirectory, record: false)
            let size = NSSize(width: 600, height: 300)
            let chrome = WebAppChromeView(frame: NSRect(origin: .zero, size: size), title: "Documents", showNav: false)
            chrome.windowControls = true
            chrome.embed(f.view)
            chrome.layoutSubtreeIfNeeded()
            let plain = picture(chrome).tiffRepresentation
            chrome.onToolbar = {}
            let pill = picture(chrome)
            XCTAssertNotEqual(plain, pill.tiffRepresentation, "\(name): no pill drawn")
            // The pointer over the yellow light: the window shows ×, − and + at once.
            let snow = name == "snow"
            let centre = snow ? NSPoint(x: SnowLeopardChrome.windowLightCentres[1], y: SnowLeopardChrome.windowLightCentreY)
                : { let r = AquaChrome.lightRects(in: NSRect(x: 0, y: 0, width: size.width, height: AquaChrome.barHeight), flipped: true)[1]; return NSPoint(x: r.midX, y: r.midY) }()
            let moved = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: centre.x, y: size.height - centre.y), modifierFlags: [], timestamp: 0,
                                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
            chrome.mouseMoved(with: moved)
            let hover = picture(chrome)
            XCTAssertNotEqual(pill.tiffRepresentation, hover.tiffRepresentation, "\(name): no signs over the lights")
            // Toolbar and sidebar away: the files start at the top.
            f.view.toolbarHidden = true; f.view.layoutParts()
            XCTAssertTrue(f.view.toolbar.isHidden)
            let collapsed = picture(chrome)
            if let out = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map({ URL(fileURLWithPath: $0) }) {
                for (rep, n) in [(pill, "pill"), (hover, "hover"), (collapsed, "collapsed")] {
                    try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name)-pill-\(n).png"))
                }
            }
        }
    }
}

/// Tiger's About This Mac, drawn offscreen (tiger-about.png with RETROMAC_SNAPSHOT_DIR).
final class TigerAboutTests: XCTestCase {
    @MainActor
    func testAboutWindowLaysOutTigersRows() throws {
        let w = TigerAboutWindow.shared.makeWindow()
        let v = try XCTUnwrap(w.contentView)
        let texts = v.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(texts.contains("Mac OS X"))
        XCTAssertTrue(texts.contains("Processor") && texts.contains("Memory"))
        XCTAssertFalse(texts.contains("Startup Disk"), "10.4 had no startup disk row")
        XCTAssertTrue(texts.contains { $0.contains("1983\u{2013}2005 Apple Computer") })
        if let out = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"],
           let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent("tiger-about.png"))
        }
    }
}

/// Lastenheft 81, P2-04: RetroMac's own windows draw their era's look for a window behind
/// others, not always the active one (inactive-<theme>-front/behind.png with RETROMAC_SNAPSHOT_DIR).
final class InactiveChromeTests: XCTestCase {
    private var dock = false
    override func setUp() { dock = AppSettings.shared.dockEnabled; AppSettings.shared.dockEnabled = true }
    override func tearDown() { ThemeManager.shared.useForTesting(nil); AppSettings.shared.dockEnabled = dock }

    @MainActor
    func testWindowsBehindLookBehind() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let out = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
        for dir in ["NeXTSTEP", "MacOS6-Classic", "MacOS7-Authentic", "MacOS9-Authentic", "WindowsXP", "Windows7"] {
            ThemeManager.shared.useForTesting(try ThemeBundle(url: root.appendingPathComponent("Resources/Themes/\(dir).retromactheme"), isBuiltIn: true))
            var pictures: [Data?] = []
            for front in [true, false] {
                let chrome = WebAppChromeView(frame: NSRect(x: 0, y: 0, width: 360, height: 120), title: "Calculator")
                let w = NSWindow(contentRect: chrome.frame, styleMask: .borderless, backing: .buffered, defer: true)
                if !front { w.contentView = chrome }   // in a window that is not key; without one it counts as in front
                let rep = try XCTUnwrap(chrome.bitmapImageRepForCachingDisplay(in: chrome.bounds))
                chrome.cacheDisplay(in: chrome.bounds, to: rep)
                let png = rep.representation(using: .png, properties: [:])
                pictures.append(png)
                if let out { try png?.write(to: out.appendingPathComponent("inactive-\(dir)-\(front ? "front" : "behind").png")) }
            }
            XCTAssertNotEqual(pictures[0], pictures[1], "\(dir): the window behind looks like the one in front")
        }
    }
}
