import XCTest
@testable import RetroMac

final class AmigaWorkbenchTests: XCTestCase {

    private var bundle: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Themes/AmigaWorkbench41.retromactheme")
    }

    /// "RAM:" is the private RAM Disk in the user's own temp folder, never the shared /tmp;
    /// every other path is expanded as before.
    func testRAMDiskIsPrivate() {
        let ram = AmigaRAMDisk.resolve("RAM:")
        XCTAssertTrue(ram.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertFalse(ram.hasPrefix("/tmp"))
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: ram, isDirectory: &isDir) && isDir.boolValue, "made on first use")
        for d in AmigaRAMDisk.standardDrawers {
            XCTAssertTrue(FileManager.default.fileExists(atPath: ram + "/" + d), "RAM:\(d), as AmigaOS makes it at boot")
        }
        XCTAssertEqual(AmigaRAMDisk.resolve("~"), NSHomeDirectory())
        XCTAssertEqual(AmigaRAMDisk.resolve("/"), "/")
    }

    /// ENV: holds the Mac's answers under AmigaOS's names: the language in its own words.
    func testEnvironmentVariables() {
        let env = AmigaRAMDisk.environment(languageCode: "de", appVersion: "3.0.6",
                                           os: OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
        XCTAssertEqual(env["Language"], "deutsch")
        XCTAssertEqual(env["Workbench"], "RetroMac 3.0.6")
        XCTAssertEqual(env["Kickstart"], "macOS 27.3")
        XCTAssertEqual(Set(env.keys), ["Language", "Workbench", "Kickstart"])
    }

    /// The screen bar counts like the Workbench: thousands with commas, whatever the locale.
    func testBytesFreeGrouping() {
        XCTAssertEqual(AmigaScreenBarController.grouped(178_593_792), "178,593,792")
        XCTAssertEqual(AmigaScreenBarController.grouped(512), "512")
    }

    /// A window reaching up under a bar at the top of the work area comes down below it,
    /// though it does not touch the dock at the bottom.
    func testWindowsKeepOutOfTheScreenBar() {
        let visible = CGRect(x: 0, y: 31, width: 1440, height: 869)   // AX coordinates: the bar above y 31
        let dock = CGRect(x: 900, y: 836, width: 540, height: 64)
        let under = CGRect(x: 100, y: 10, width: 600, height: 400)
        XCTAssertEqual(WorkArea.adjusted(frame: under, visible: visible, bar: dock)?.minY, 31)
        XCTAssertNil(WorkArea.adjusted(frame: CGRect(x: 100, y: 40, width: 600, height: 400), visible: visible, bar: dock))
    }

    /// So does the title bar drawn above a window, and a maximised window of RetroMac's own.
    func testTitleBarsBeginUnderTheScreenBar() throws {
        let s = AppSettings.shared, was = (s.dockEnabled, s.dockOnly), theme = ThemeManager.shared.activeTheme
        defer { (s.dockEnabled, s.dockOnly) = was; ThemeManager.shared.useForTesting(theme) }
        ThemeManager.shared.useForTesting(try ThemeBundle(url: bundle, isBuiltIn: true))
        (s.dockEnabled, s.dockOnly) = (true, false)
        let screen = try XCTUnwrap(NSScreen.screens.first), bar = try XCTUnwrap(AmigaScreenBarController.reservedFrame(on: screen))
        XCTAssertLessThanOrEqual(WorkArea.topEdge(of: screen), bar.minY)
        XCTAssertLessThanOrEqual(WorkArea.maximized(on: screen).maxY, bar.minY)
        s.dockOnly = true   // no screen bar: up to the Mac's menu bar again
        XCTAssertEqual(WorkArea.topEdge(of: screen), WorkArea.visible(of: screen).maxY)
    }

    /// Every desktop and dock icon the theme names exists, each with its selected state; the
    /// pictures are the theme's own (drawn by Scripts/amiga-assets.swift).
    func testManifestPicturesExist() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let cfg = theme.config
        XCTAssertEqual(cfg.chrome?.style, "amiga")
        XCTAssertTrue(cfg.isAmiga)
        XCTAssertEqual(cfg.dock.labelsBelow, true)
        XCTAssertNotNil(theme.rootResource(cfg.wallpaper ?? ""), "the default wallpaper")
        let icons = (cfg.desktopIcons ?? []).map(\.icon) + Array(cfg.iconMappings.values)
        XCTAssertFalse(icons.isEmpty)
        for name in icons {
            XCTAssertNotNil(theme.iconResource(name), "\(name) missing")
            let sel = (name as NSString).deletingPathExtension + "-sel.png"
            XCTAssertNotNil(theme.iconResource(sel), "\(sel) missing")
        }
        XCTAssertEqual(cfg.desktopIcons?.first { $0.name == "RAM Disk" }?.path, AmigaRAMDisk.token)
        XCTAssertNil(cfg.desktopIcons?.first { $0.type == "tvfolder" || $0.type == "cpumonitor" }, "no widgets on the Workbench")
    }
}

final class AmigaDockyTests: XCTestCase {
    /// The Dockies follow the pinned apps and come before the running ones, and only where asked.
    func testDockiesSitAfterThePinnedApps() {
        let apps = [DockApp(bundleID: "com.apple.finder", order: 0), DockApp(bundleID: "com.apple.Safari", order: 1)]
        let tiles = DockView.iconDockTiles(taskbar: false, showQuickLaunch: false, apps: apps, transients: ["com.example.run"],
                                           stacksOnRight: false, hasDashboard: false, hasShowDesktop: false,
                                           hasUrlLauncher: false, hasTrash: false, hasDoomLauncher: false,
                                           dockies: ["clock", "cpu", "winbar"], iconSize: 40, spacing: 12, doomWidth: 40)
        XCTAssertEqual(tiles.map(\.id), ["com.apple.finder", "com.apple.Safari", "__docky_clock__", "__docky_cpu__", "__docky_winbar__", "com.example.run"])
        XCTAssertEqual(AmigaDockies.name(of: "__docky_cpu__"), "cpu")
        XCTAssertNil(AmigaDockies.name(of: "com.apple.finder"))
        let plain = DockView.iconDockTiles(taskbar: false, showQuickLaunch: false, apps: apps, transients: [],
                                           stacksOnRight: false, hasDashboard: false, hasShowDesktop: false,
                                           hasUrlLauncher: false, hasTrash: false, hasDoomLauncher: false,
                                           iconSize: 40, spacing: 12, doomWidth: 40)
        XCTAssertFalse(plain.contains { AmigaDockies.name(of: $0.id) != nil }, "no dockies unless the theme names them")
    }

    /// The sub-docks sit between the apps and the Dockies; the shipped theme fills them, carries
    /// the AmiDock of a fresh install and hides running apps.
    func testSubdocksFollowTheAppsAndTheThemeDeclaresThem() throws {
        let apps = [DockApp(bundleID: "com.apple.finder", order: 0)]
        let tiles = DockView.iconDockTiles(taskbar: false, showQuickLaunch: false, apps: apps, transients: [],
                                           stacksOnRight: false, hasDashboard: false, hasShowDesktop: false,
                                           hasUrlLauncher: false, hasTrash: false, hasDoomLauncher: false,
                                           subdocks: ["Extras", "Internet"], dockies: ["clock"], iconSize: 40, spacing: 12, doomWidth: 40)
        XCTAssertEqual(tiles.map(\.id), ["com.apple.finder", "__subdock_Extras__", "__subdock_Internet__", "__docky_clock__"])
        XCTAssertEqual(AmigaSubdock.name(of: "__subdock_Players__"), "Players")
        XCTAssertNil(AmigaSubdock.name(of: "__docky_clock__"))

        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Themes/AmigaWorkbench41.retromactheme")
        let dock = try ThemeBundle(url: url, isBuiltIn: true).config.dock
        XCTAssertEqual(dock.apps?.first, "com.apple.TextEdit")
        XCTAssertEqual(dock.subdocks?.map(\.name), ["Extras", "Internet", "Players"])
        XCTAssertEqual(dock.showRunning, false)
        let inBoth = Set(dock.apps ?? []).intersection((dock.subdocks ?? []).flatMap(\.apps))
        XCTAssertTrue(inBoth.isEmpty, "an app in the main row and a sub-dock: \(inBoth)")
    }

    /// The Final Edition's screen title: the machine in one line, from this Mac.
    func testSystemScreenTitle() {
        let t = AmigaScreenBarController.systemTitle
        XCTAssertTrue(t.hasPrefix("AmigaOS Release 4.1. "), t)
        XCTAssertTrue(t.hasSuffix(" RAM"), t)
    }

    func testDockyPicturesDraw() {
        for name in ["clock", "cpu", "winbar"] {
            let img = AmigaDockies.image(name, size: 40, load: [10, 50, 90])
            XCTAssertNotNil(img.cgImage(forProposedRect: nil, context: nil, hints: nil), name)
        }
    }
}

final class AmigaDrawerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("AmigaDrawerTests-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("Docs"), withIntermediateDirectories: true)
        try "hello".write(to: dir.appendingPathComponent("ReadMe.txt"), atomically: true, encoding: .utf8)
        try Data([0, 1, 2]).write(to: dir.appendingPathComponent("blob.xyz123"))
        try Data([3]).write(to: dir.appendingPathComponent("game.xyz456"))
        try Data([4]).write(to: dir.appendingPathComponent("game.xyz456.info"))
        try Data([5]).write(to: dir.appendingPathComponent(".hidden.txt"))
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// Only icons: the drawer, the text project and the object with its .info; never the .info
    /// itself or a hidden file. All files adds the unknown blob, still no .info, nothing hidden.
    func testShowOnlyIconsAndAllFiles() {
        let only = AmigaDrawer.items(in: dir, allFiles: false)
        XCTAssertEqual(only.map(\.name), ["Docs", "game.xyz456", "ReadMe.txt"])
        XCTAssertEqual(only.first { $0.name == "Docs" }?.kind, .drawer)
        XCTAssertEqual(only.first { $0.name == "game.xyz456" }?.info?.lastPathComponent, "game.xyz456.info")
        XCTAssertNil(only.first { $0.name == "ReadMe.txt" }?.info)
        let all = AmigaDrawer.items(in: dir, allFiles: true)
        XCTAssertEqual(all.map(\.name), ["blob.xyz123", "Docs", "game.xyz456", "ReadMe.txt"])
        XCTAssertFalse(all.contains { $0.name.hasSuffix(".info") || $0.name.hasPrefix(".") })
    }

    func testSnapshotRoundTrip() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "AmigaDrawerTests"))
        defer { d.removePersistentDomain(forName: "AmigaDrawerTests") }
        XCTAssertEqual(AmigaDrawer.loadSnapshot("/x", d), AmigaDrawer.Snapshot())
        let s = AmigaDrawer.Snapshot(frame: [10, 20, 300, 200], icons: ["Docs": [6, 6]], allFiles: true)
        AmigaDrawer.saveSnapshot(s, "/x", d)
        XCTAssertEqual(AmigaDrawer.loadSnapshot("/x", d), s)
        AmigaDrawer.saveSnapshot(AmigaDrawer.Snapshot(), "/x", d)   // Unsnapshot of everything: nothing kept
        XCTAssertNil(d.object(forKey: AmigaDrawer.defaultsKey("/x")))
    }

    /// "Demo.app" and a drawer "Demo" both show as "Demo" but keep apart: each its own place, and
    /// Delete takes an object's .info along.
    func testSameShownNameKeepsObjectsApart() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("Demo"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Demo.app"), withIntermediateDirectories: true)
        let demos = AmigaDrawer.items(in: dir, allFiles: false).filter { $0.name == "Demo" }
        XCTAssertEqual(demos.count, 2)
        XCTAssertEqual(Set(demos.map { AmigaDrawer.placeKey(path: $0.url?.path, name: $0.name) }), ["Demo", "Demo.app"])
        XCTAssertNotEqual(AmigaDrawer.placeKey(path: nil, name: "0"), AmigaDrawer.placeKey(path: dir.appendingPathComponent("0").path, name: "0"))
        let game = try XCTUnwrap(AmigaDrawer.items(in: dir, allFiles: false).first { $0.name == "game.xyz456" })
        XCTAssertEqual(AmigaDrawer.trashURLs(for: [game]).map(\.lastPathComponent), ["game.xyz456", "game.xyz456.info"])
    }

    /// The System drawer is a fixed list: Prefs, Utilities, Tools, Fonts, Trashcan and the
    /// startup disk, nothing outside it.
    func testSystemDrawerIsTheFixedList() {
        let items = AmigaDrawer.systemItems()
        XCTAssertEqual(Array(items.map(\.name).prefix(5)), ["Prefs", "Utilities", "Tools", "Fonts", "Trashcan"])
        XCTAssertEqual(items.count, 6)
        XCTAssertEqual(Set(items.compactMap { $0.url?.path }.filter { !$0.hasSuffix(".app") }),
                       ["/Applications/Utilities", "/Applications", "/Library/Fonts", "/"])
        XCTAssertEqual(AmigaRAMDisk.resolve(AmigaDrawer.systemToken), "/")
    }
}
