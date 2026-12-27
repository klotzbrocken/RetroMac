import SwiftUI
import XCTest
@testable import RetroMac

/// The tidied Settings: every page is reachable, old places lead on, and nothing that could be
/// set before went missing.
final class SettingsNavigationTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testOldPlacesLeadOn() {
        for (old, new) in [("overview", SettingsTab.look), ("dock", .look), ("desktop", .look), ("look", .look), ("advanced", .shader), ("shader", .shader),
                           ("nonsense", .look), ("", .look), ("camera", .camera), ("sounds", .sounds), ("games", .games), ("crashes", .crashes),
                           ("retroMode", .retroMode), ("general", .general), ("shortcuts", .shortcuts), ("health", .health), ("about", .about)] {
            XCTAssertEqual(SettingsTab.resolve(old), new, old)
        }
    }

    func testFourAreasHoldEveryPageOnce() {
        let all = [SettingsTab.look, .shader, .general] + SettingsTab.features + SettingsTab.generalPages
        XCTAssertEqual(all.count, SettingsTab.allCases.count)
        XCTAssertEqual(Set(all), Set(SettingsTab.allCases))
        XCTAssertEqual(SettingsTab.features.count, 8)
    }

    func testTheSidebarStartsFoldedAndOnlyItsButtonMovesIt() throws {
        XCTAssertTrue(try source("Sources/App/Settings.swift").contains("\"settingsSidebarCollapsed\") as? Bool ?? true"))
        let was = (AppSettings.shared.settingsSidebarCollapsed, AppSettings.shared.lastSettingsTab)
        defer { (AppSettings.shared.settingsSidebarCollapsed, AppSettings.shared.lastSettingsTab) = was }
        for folded in [true, false] {
            AppSettings.shared.settingsSidebarCollapsed = folded
            for tab in SettingsTab.allCases {
                AppSettings.shared.lastSettingsTab = tab.rawValue
                XCTAssertEqual(AppSettings.shared.settingsSidebarCollapsed, folded, "\(tab)")
            }
        }
        var writers: [String] = []
        for (name, text) in try settingsSources() where text.contains("settingsSidebarCollapsed.toggle()") || text.contains("settingsSidebarCollapsed = ") { writers.append(name) }
        XCTAssertEqual(writers.filter { $0 != "Settings.swift" }, ["SettingsWindow.swift"])
    }

    /// With RETROMAC_LOOK=<folder>: the sidebar both ways and the pages that moved.
    func testPictures() throws {
        guard let out = ProcessInfo.processInfo.environment["RETROMAC_LOOK"].map({ URL(fileURLWithPath: $0) }) else { throw XCTSkip("pictures only with RETROMAC_LOOK") }
        let was = AppSettings.shared.settingsSidebarCollapsed
        defer { AppSettings.shared.settingsSidebarCollapsed = was }
        func shoot<V: View>(_ name: String, _ width: CGFloat, _ height: CGFloat, _ view: V) throws {
            let v = NSHostingView(rootView: view.frame(width: width, height: height).background(Color.rmBg).preferredColorScheme(.light))
            v.appearance = NSAppearance(named: .aqua)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
            w.contentView = v
            v.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
            v.cacheDisplay(in: v.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: out.appendingPathComponent("nav-\(name).png"))
        }
        for folded in [true, false] {
            AppSettings.shared.settingsSidebarCollapsed = folded
            try shoot(folded ? "folded" : "open", folded ? 56 : 200, 640, SettingsSidebar(selectedTab: .constant(.sounds)))
        }
        try shoot("title", 643, 47, DetailTitleBar(tab: .health, back: {}))
        try shoot("general", 643, 592, GeneralListTab(selectedTab: .constant(.general)))
        for tab in [SettingsTab.startup, .spaces, .permissions] { try shoot(tab.rawValue, 643, 592, SystemSettingsTab(page: tab)) }
        try shoot("recovery", 643, 1400, HealthCheckTab())
        try shoot("shortcuts", 643, 1500, ShortcutsTab())
        try shoot("companion", 643, 900, CompanionSettingsTab())
        try shoot("sounds", 643, 900, SoundsTab())
        try shoot("favourite", 643, 700, RetroModeTab())
    }

    private func source(_ path: String) throws -> String { try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8) }
    private func settingsSources() throws -> [(String, String)] {
        var out: [(String, String)] = []
        for dir in ["Sources/App", "Sources/DesktopSettings", "Sources/DockSettings", "Sources/Sounds", "Sources/Television", "Sources/Games"] {
            for f in try FileManager.default.contentsOfDirectory(atPath: Self.root.appendingPathComponent(dir).path).sorted() where f.hasSuffix(".swift") {
                out.append((f, try source(dir + "/" + f)))
            }
        }
        return out
    }

    /// What the old Themes, Desktop and General pages could set: each has one control now, there.
    func testEveryOldControlHasExactlyOnePlace() throws {
        let pages = try settingsSources().filter { $0.0.hasSuffix("Tab.swift") || $0.0 == "LookPages.swift" || $0.0 == "LookMatches.swift" }
        func writers(_ key: String) throws -> [String] {
            let k = NSRegularExpression.escapedPattern(for: key)
            let re = try NSRegularExpression(pattern: "\\$settings\\.\(k)\\b|\\bsettings\\.\(k)(\\[[^\\]]*\\])? = |(option|sw)\\(\\\\\\.\(k)\\)|\\.\(k), \"|session\\[\\\\\\.\(k)\\] = ")
            return pages.filter { re.firstMatch(in: $0.1, range: NSRange($0.1.startIndex..., in: $0.1)) != nil }.map(\.0)
        }
        let look = """
        themeIncludeWidgets menuBarTint themeMenuBar menuBarAppleStyle dockOnly dockUseMacDock dockAutoHide dockMagnification dockTransparency dockFix dockShowRunningApps dockBadges
        clockUse24Hour dockShowDownloads dockShowApplications controlStripSide controlStripScale controlStripOffsets controlStripCollapsed controlStripVisibleWidth
        macos6UseDock macos9UseDock beosUseDock win98Scheme gemResolution themeWindowBorders themeTitleBars titleBarDragMode themeTitleBarsExcludedApps
        themeAdaptAppearance xpCursorSize themeTerminalProfile themeApplySystemTweaks applySystemIcons bootPhaseMode win7Snap win7Shake win7Peek trayMessenger
        pacmanAnimationEnabled pacmanClockMode slayerScale slayerRunSpeed slayerCombat slayerWeapon slayerDirection doomLaunchTarget gamingPCHardware
        """.split(whereSeparator: \.isWhitespace).map(String.init)
        for key in look { XCTAssertEqual(try writers(key), ["LookPages.swift"], key) }
        // The cursor is also given back, under Recovery.
        XCTAssertEqual(Set(try writers("themeAdaptCursor")), ["LookPages.swift", "SystemSettingsTab.swift"])
        for (key, page) in [("activateThemeOnLaunch", "SystemSettingsTab.swift"), ("dockModeEnabled", "SystemSettingsTab.swift"), ("launchAtLogin", "SystemSettingsTab.swift"),
                            ("dockTargetDisplayUUID", "SystemSettingsTab.swift"), ("themeOnChosenSpaces", "SystemSettingsTab.swift"),
                            ("startMenuCommandTap", "ShortcutsTab.swift"), ("shaderHidesMenuBar", "ShaderTab.swift"), ("shaderHidesDesktopIcons", "ShaderTab.swift"),
                            ("themeShaderDisabled", "ShaderTab.swift"), ("screensaverEnabled", "ScreensaverSettingsTab.swift"),
                            ("themeScreensaverOverrides", "ScreensaverSettingsTab.swift"), ("retroModeTheme", "RetroModeTab.swift")] {
            XCTAssertEqual(try writers(key), [page], key)
        }
        // The draft of a theme, and what all share besides the plain options.
        let text = try XCTUnwrap(pages.first { $0.0 == "LookPages.swift" }?.1)
        for field in ["draft.source", "draft.removed", "draft.sidebar", "draft.wallpaper", "draft.position", "draft.style", "draft.mode", "draft.scales.dock",
                      "draft.scales.desktop", "draft.scales.linked", "draft.boot", "draft.dockPosition", "draft.icons", "all.pins", "all.clock",
                      "all.bios.setupKey", "all.bios.quickPOST", "all.bios.floppySeek"] {
            XCTAssertTrue(text.contains("session." + field), field)
        }
        // Actions that write no setting.
        let every = pages.map(\.1).joined()
        for action in ["applyIconsToSystem()", "revertSystemIcons()", "importPackage(at:", "store.remove(themeID:", "userThemesDirectory", "saveExistingTheme()",
                       "saveAsNewTheme(name:", "deleteTheme(stableID:", "importThemeFile(", "restore(force: true)", "previewMix(", "restoreMacOSDefaults()"] {
            XCTAssertEqual(every.components(separatedBy: action).count, 2, action)
        }
    }

    /// The shader's rule comes and goes with it and leaves the theme's own choice alone.
    func testTheShaderHidesOnlyWhileItRuns() {
        XCTAssertTrue(ShaderHiding.wanted(shaderOn: true, rule: true))
        XCTAssertFalse(ShaderHiding.wanted(shaderOn: false, rule: true))
        XCTAssertFalse(ShaderHiding.wanted(shaderOn: true, rule: false))
    }

    /// Shader on, another theme, shader off: the menu bar is then as the theme on show wants it,
    /// not as the one did under which the shader went on.
    func testTheMenuBarFollowsTheThemeThatIsOnWhenTheShaderEnds() throws {
        func hides(_ bundle: String) throws -> Bool {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            return try ThemeBundle(url: root.appendingPathComponent("Resources/Themes/\(bundle).retromactheme"), isBuiltIn: true).config.hideMenuBarDefault ?? false
        }
        let windows = try hides("Windows98"), mac = try hides("MacOSX-SnowLeopard")
        for (first, then) in [(windows, mac), (mac, windows)] {
            let away = [(false, first), (true, first), (true, then), (false, then)].map { on, theme in
                ShaderHiding.menuBarAway(theme: theme, shader: ShaderHiding.wanted(shaderOn: on, rule: true), voiceOver: false)
            }
            XCTAssertEqual(away, [first, true, true, then])
        }
        XCTAssertNotEqual(windows, mac)
        XCTAssertFalse(ShaderHiding.menuBarAway(theme: true, shader: true, voiceOver: true))
    }
}
