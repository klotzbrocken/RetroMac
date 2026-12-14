import AppKit
import XCTest
@testable import RetroMac

/// Boot Phases: the move from the two boot-screen switches, what a theme actually plays, the
/// firmware declared by the themes, and the BIOS settings.
final class BootPhasesTests: XCTestCase {

    private func fresh(_ name: String = #function) -> UserDefaults {
        let suite = "BootPhasesTests.\(name)"
        UserDefaults().removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite)!
    }

    /// A new install starts on the desktop; an existing one keeps what it had.
    func testMigration() {
        let new = fresh("new")
        AppSettings.migrateBootPhases(new)
        XCTAssertEqual(new.string(forKey: "bootPhaseMode"), "desktop")

        let on = fresh("on")
        on.set("com.retromac.microsoft.windows98", forKey: "dockTheme")
        on.set(["a": false, "b": true], forKey: "themeBootscreenEnabled")
        AppSettings.migrateBootPhases(on)
        XCTAssertEqual(on.string(forKey: "bootPhaseMode"), "os", "boot screens were on by default")
        XCTAssertEqual(on.dictionary(forKey: "themeBootPhase") as? [String: String], ["a": "desktop"],
                       "a theme switched off stays off; one switched on needs no override")

        let off = fresh("off")
        off.set(true, forKey: "setupWizardComplete")
        off.set(false, forKey: "showSplashScreen")
        off.set(["b": true], forKey: "themeBootscreenEnabled")
        AppSettings.migrateBootPhases(off)
        XCTAssertEqual(off.string(forKey: "bootPhaseMode"), "desktop")
        XCTAssertNil(off.dictionary(forKey: "themeBootPhase"), "globally off meant off everywhere")

        off.set("full", forKey: "bootPhaseMode")
        AppSettings.migrateBootPhases(off)
        XCTAssertEqual(off.string(forKey: "bootPhaseMode"), "full", "runs once")
    }

    /// The choice cut down to what the theme has, and VoiceOver/Reduce Motion skip it.
    func testEffectiveMode() {
        XCTAssertEqual(BootPhaseMode.effective(.full, hasOS: true, hasFirmware: true), .full)
        XCTAssertEqual(BootPhaseMode.effective(.full, hasOS: true, hasFirmware: false), .os)
        XCTAssertEqual(BootPhaseMode.effective(.full, hasOS: false, hasFirmware: false), .desktop)
        XCTAssertEqual(BootPhaseMode.effective(.full, hasOS: false, hasFirmware: true), .full)
        XCTAssertEqual(BootPhaseMode.effective(.os, hasOS: false, hasFirmware: true), .desktop)
        XCTAssertEqual(BootPhaseMode.effective(.os, hasOS: true, hasFirmware: true), .os)
        XCTAssertEqual(BootPhaseMode.effective(.full, hasOS: true, hasFirmware: true, voiceOver: true), .desktop)
        XCTAssertEqual(BootPhaseMode.effective(.os, hasOS: true, hasFirmware: true, reduceMotion: true), .desktop)
    }

    /// Every Windows theme names its BIOS and the page knows each one; the AmigaOne has its
    /// U-Boot; a Mac may only chime.
    func testThemesDeclareKnownFirmware() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let page = try String(contentsOf: root.appendingPathComponent("Resources/Widgets/Boot/Boot.html"), encoding: .utf8)
        let dir = root.appendingPathComponent("Resources/Themes")
        var seen = 0
        for bundle in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            where bundle.pathExtension == "retromactheme" {
            let config = try JSONDecoder().decode(DockThemeConfig.self, from: Data(contentsOf: bundle.appendingPathComponent("theme.json")))
            let windows = bundle.lastPathComponent.hasPrefix("Windows")
            if config.boot?.firmware == "chime" {
                XCTAssertFalse(windows, "\(bundle.lastPathComponent): a PC has no Mac chime")
            } else if config.boot?.firmware == "uboot" {
                XCTAssertTrue(bundle.lastPathComponent.hasPrefix("Amiga"), "\(bundle.lastPathComponent): U-Boot is the AmigaOne's")
                XCTAssertTrue(page.contains("FW === 'uboot'"), "Boot.html has no U-Boot")
            } else if let fw = config.boot?.firmware {
                XCTAssertTrue(windows, "\(bundle.lastPathComponent): firmware only on PC themes")
                XCTAssertTrue(["ami92", "award451", "award600"].contains(fw), fw)
                XCTAssertTrue(page.contains("\(fw): {"), "Boot.html has no \(fw)")
                seen += 1
            } else {
                // Windows 3.0 goes straight to its desktop until a start of its own is shown (Lastenheft 65, 8).
                XCTAssertFalse(windows && bundle.lastPathComponent != "Windows30.retromactheme", "\(bundle.lastPathComponent) has no firmware")
            }
        }
        XCTAssertGreaterThanOrEqual(seen, 7)
    }

    /// Windows NT Workstation 4.0: the desktop of a fresh install in its order, 95's Start menu
    /// with NT's groups, the Award BIOS, NT's own text-mode boot and its start-up screen.
    func testWindowsNT4Theme() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bundle = root.appendingPathComponent("Resources/Themes/WindowsNT4-Workstation.retromactheme")
        let c = try JSONDecoder().decode(DockThemeConfig.self, from: Data(contentsOf: bundle.appendingPathComponent("theme.json")))
        XCTAssertEqual(c.name, "Windows NT 4.0")
        XCTAssertEqual(c.desktopIcons?.map(\.name), ["My Computer", "Network Neighborhood", "Inbox", "Internet Explorer", "Recycle Bin", "My Briefcase"])
        XCTAssertEqual(c.dock.startMenuProfile, "nt4")
        XCTAssertEqual(c.dock.showQuickLaunch, false)
        XCTAssertEqual(c.boot, DockThemeConfig.BootDecl(firmware: "award451", os: "nt4"))
        XCTAssertEqual(c.splashVideo, "boot.mp4", "NT's start-up screen follows the kernel screen")
        XCTAssertNotNil(ThemeBundle.confinedResource("boot.mp4", under: bundle))
        XCTAssertTrue(SplashController.hasOSBoot(c))
        for icon in c.desktopIcons ?? [] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("icons/\(icon.icon)").path), icon.icon)
        }
        let page = try String(contentsOf: root.appendingPathComponent("Resources/Widgets/Boot/Boot.html"), encoding: .utf8)
        XCTAssertTrue(page.contains("OS === 'nt4'"))
    }

    /// Windows 2000 Professional: the five desktop icons of a fresh install in their order, its
    /// own Start menu (Search, no Favorites or Log Off), the banner, and the plain #3A6EA5 desktop.
    func testWindows2000Theme() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bundle = root.appendingPathComponent("Resources/Themes/Windows2000.retromactheme")
        let c = try JSONDecoder().decode(DockThemeConfig.self, from: Data(contentsOf: bundle.appendingPathComponent("theme.json")))
        XCTAssertEqual(c.name, "Windows 2000")
        XCTAssertEqual(c.desktopIcons?.map(\.name), ["My Documents", "My Computer", "My Network Places", "Recycle Bin", "Internet Explorer"])
        XCTAssertEqual(c.dock.startMenuProfile, "win2000")
        XCTAssertEqual(c.dock.startMenuBanner, "Windows |2000| Professional")
        XCTAssertEqual(c.finder, "explorer")
        for icon in c.desktopIcons ?? [] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("icons/\(icon.icon)").path), icon.icon)
        }
        let wallpaper = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: bundle.appendingPathComponent("wallpaper.png"))))
        let px = try XCTUnwrap(wallpaper.cgImage?.dataProvider?.data as Data?)
        XCTAssertEqual(Array(px.prefix(3)), [0x3A, 0x6E, 0xA5])
    }

    /// The boot page's URL is an absolute file URL even from a relative resource URL: the first
    /// live Firmware boot crashed on exactly that.
    func testBootPageURLIsAFileURL() throws {
        let relative = URL(fileURLWithPath: "Contents/Resources", relativeTo: URL(fileURLWithPath: "/Applications/RetroMac.app"))
        let url = try XCTUnwrap(SplashController.bootPageURL(resources: relative, query: ["firmware": "award451"]))
        XCTAssertTrue(url.isFileURL)
        XCTAssertEqual(url.path, "/Applications/RetroMac.app/Contents/Resources/Widgets/Boot/Boot.html")
        XCTAssertEqual(url.query, "firmware=award451")
    }

    /// Settings survive a round trip, and a field the app does not know yet keeps its default.
    func testBIOSPrefs() throws {
        var p = BIOSPrefs()
        p.quickPOST = false
        p.values["award451/Virus Warning"] = "Enabled"
        let back = decodeOverDefaults(try JSONEncoder().encode(p), BIOSPrefs())
        XCTAssertEqual(back, p)
        let partial = decodeOverDefaults(Data(#"{"floppySeek":false}"#.utf8), BIOSPrefs())
        XCTAssertEqual(partial?.floppySeek, false)
        XCTAssertEqual(partial?.quickPOST, true)
        XCTAssertEqual(partial?.setupKey, "Delete", "a saved setup without the key keeps DEL")
    }

    /// The host data are whole numbers and real: memory in KiB as the POST counts it.
    func testHostData() {
        let d = BootHostData.current(now: Date(timeIntervalSince1970: 0))
        let kib = d["memoryKiB"] as? Int ?? 0
        XCTAssertGreaterThan(kib, 1024 * 1024)
        XCTAssertEqual(kib, Int((SystemSampler.sysctlUInt64("hw.memsize") ?? 0) / 1024))
        XCTAssertFalse((d["model"] as? String ?? "").isEmpty)
        XCTAssertGreaterThan(d["cores"] as? Int ?? 0, 0)
        XCTAssertEqual((d["date"] as? String)?.count, 10)
    }
}

/// The Start menu's All Programs: where an app lands.
final class AllProgramsTests: XCTestCase {
    func testFolders() {
        XCTAssertEqual(AllPrograms.folder(bundleID: "com.google.Chrome", category: "public.app-category.productivity"), .online,
                       "the known list wins over the category")
        XCTAssertEqual(AllPrograms.folder(bundleID: "com.apple.garageband10", category: nil), .multimedia)
        XCTAssertEqual(AllPrograms.folder(bundleID: "com.adobe.Photoshop", category: nil), .design)
        XCTAssertEqual(AllPrograms.folder(bundleID: "x.y", category: "public.app-category.puzzle-games"), .games)
        XCTAssertEqual(AllPrograms.folder(bundleID: "x.y", category: "public.app-category.developer-tools"), .systemTools)
        XCTAssertEqual(AllPrograms.folder(bundleID: "x.y", category: "public.app-category.social-networking"), .communication)
        XCTAssertNil(AllPrograms.folder(bundleID: "x.y", category: nil))
        XCTAssertNil(AllPrograms.folder(bundleID: "x.y", category: "public.app-category.kids"))
    }

    func testScanFindsSystemApps() {
        let apps = AllPrograms.scan()
        XCTAssertTrue(apps.contains { $0.bundleID == "com.apple.Terminal" && $0.folder == .systemTools })
        XCTAssertEqual(Set(apps.map(\.bundleID)).count, apps.count, "each app once")
    }

    func testScanReachesMakersFoldersAndKeepsEachCopysPath() throws {
        // Audit 42: an app in a maker's folder, one in ~/Applications, two of the same name elsewhere.
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("allprograms-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        func app(_ rel: String, _ id: String) throws {
            let contents = root.appendingPathComponent(rel).appendingPathComponent("Contents")
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
            try (["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"] as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        }
        try app("Apps/Top.app", "test.top")
        try app("Apps/Maker Suite/Tool.app", "test.tool")
        try app("Apps/Same.app", "test.same.a")
        try app("Home/Same.app", "test.same.b")
        try app("Home/Top.app", "test.top")
        let apps = AllPrograms.scan(roots: [root.appendingPathComponent("Apps").path, root.appendingPathComponent("Home").path])
        XCTAssertEqual(Set(apps.map(\.bundleID)), ["test.top", "test.tool", "test.same.a", "test.same.b"])
        XCTAssertEqual(apps.first { $0.bundleID == "test.tool" }?.path.hasSuffix("Maker Suite/Tool.app"), true)
        XCTAssertEqual(apps.first { $0.bundleID == "test.same.b" }?.path.hasSuffix("Home/Same.app"), true)
        XCTAssertEqual(apps.first { $0.bundleID == "test.top" }?.path.hasSuffix("Apps/Top.app"), true, "first place wins")
    }
}


/// Windows NT's Startup group: the Mac's login items out of AppleScript's answer.
final class LoginItemsTests: XCTestCase {
    func testParse() {
        let items = LoginItems.parse(#"{{"Zeta", "Alpha \"Pro\""}, {"/Applications/Zeta.app", "/Applications/Alpha.app"}}"#)
        XCTAssertEqual(items.map(\.name), ["Alpha \"Pro\"", "Zeta"])
        XCTAssertEqual(items.first?.path, "/Applications/Alpha.app")
        XCTAssertEqual(LoginItems.parse("{{}, {}}"), [])
    }
}
