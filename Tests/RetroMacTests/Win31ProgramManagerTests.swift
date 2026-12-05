import XCTest
import ApplicationServices
@testable import RetroMac

/// Windows 3.1 (Lastenheft 35): the groups of a fresh profile, Applications built from the
/// installed reference apps, the Task List's arrangement and the desktop's minimized programs.
final class Win31ProgramManagerTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/Windows31.retromactheme")

    private func groups() throws -> [DockThemeConfig.ProgramGroup] {
        try XCTUnwrap(ThemeBundle(url: bundle, isBuiltIn: true).config.programManager?.groups)
    }

    func testFreshProfileOpensMainWithTheManualsEntries() throws {
        let g = try groups()
        XCTAssertEqual(g.map(\.name), ["Main", "Accessories", "Games", "StartUp", "Applications", "RetroMac"])
        XCTAssertEqual(g.filter { $0.minimized != true }.map(\.name), ["Main"])
        XCTAssertEqual(g[0].items.map(\.name), ["File Manager", "Control Panel", "Print Manager", "Clipboard Viewer",
                                                "MS-DOS Prompt", "Windows Setup", "PIF Editor", "Read Me"])
        XCTAssertEqual(g[0].items.map(\.type), ["folder", "app", "printqueue", "clipboard", "app", "setup", "unavailable", "readme"])
        XCTAssertTrue(g[3].items.isEmpty, "StartUp starts empty")
        // RetroMac's own additions are kept out of Windows' groups.
        XCTAssertEqual(Set(g[5].items.map(\.name)), ["TV", "Clock", "CPU", "Chess", "Quake", "Quake III"])
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        for item in g.flatMap(\.items) {
            XCTAssertTrue(FileManager.default.fileExists(atPath: theme.iconsDirectory.appendingPathComponent(item.icon).path), item.icon)
        }
    }

    func testApplicationsListsTheThirteenReferenceAppsInTheTemplatesOrder() throws {
        let apps = try XCTUnwrap(groups().first { $0.name == "Applications" })
        XCTAssertEqual(apps.installedOnly, true)
        XCTAssertEqual(Array(apps.items.prefix(13)).compactMap(\.bundleID), [
            "com.microsoft.m365copilot", "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint",
            "com.microsoft.Outlook", "com.microsoft.onenote.mac", "com.apple.iWork.Keynote", "com.apple.iWork.Pages",
            "com.apple.iWork.Numbers", "com.apple.reminders", "com.apple.MobileSMS", "com.openai.chat",
            "com.anthropic.claudefordesktop"])
    }

    func testApplicationsSkipsMissingAppsMergesShortcutsAndKeepsDeletions() {
        func app(_ name: String, _ bid: String) -> DockThemeConfig.DesktopIconEntry {
            var e = DockThemeConfig.DesktopIconEntry(name: name, icon: "", type: "app"); e.bundleID = bid; return e
        }
        let group = DockThemeConfig.ProgramGroup(name: "Applications", items: [app("Word", "w"), app("", "r"), app("Gone", "g"), app("Mail", "m")],
                                                  installedOnly: true)
        var custom = ProgramManagerStore.GroupCustom()
        custom.added = [app("Microsoft Word", "w"), app("Other", "o")]
        custom.deleted = ["Mail"]
        let urls = ["w": "/Applications/Microsoft Word.app", "r": "/System/Applications/Reminders.app",
                    "m": "/System/Applications/Mail.app", "o": "/Applications/Other.app"]
        let installed = [KDEApps.App(title: "Word", path: "/Applications/Microsoft Word.app", bundleID: "w", group: ""),
                         KDEApps.App(title: "Pixelmator", path: "/Applications/Pixelmator.app", bundleID: "p", group: ""),
                         KDEApps.App(title: "Mail", path: "/System/Applications/Mail.app", bundleID: "m", group: "")]
        let names = ProgramGroupView.entries(of: group, custom: custom, appURL: { urls[$0].map(URL.init(fileURLWithPath:)) },
                                             installed: { installed }).map(\.name)
        XCTAssertTrue(names.contains("Pixelmator"), "every other installed program is reachable")
        XCTAssertEqual(names.filter { $0 == "Word" }.count, 1)
        XCTAssertEqual(names.first, "Word")
        XCTAssertFalse(names.contains("Gone"), "no dead starter for an app that is not installed")
        XCTAssertFalse(names.contains("Microsoft Word"), "a shortcut for a listed app is the same starter")
        XCTAssertFalse(names.contains("Mail"), "a deleted starter stays deleted")
        XCTAssertTrue(names.contains("Other"))
        XCTAssertFalse(names.contains(""), "a nameless starter takes the app's own name")
    }

    func testCascadeAndTileFillTheScreen() {
        let vf = NSRect(x: 0, y: 0, width: 1200, height: 800)
        let cascade = Win31TaskList.cascadeFrames(count: 3, in: vf)
        XCTAssertEqual(cascade.first?.minX, 0)
        XCTAssertEqual(cascade.first?.maxY, 800, "the first window starts top left")
        XCTAssertEqual(cascade.last.map { $0.minX - cascade[0].minX }, 56, "one title bar lower and right each")
        XCTAssertTrue(cascade.allSatisfy { vf.contains($0) })
        let tile = Win31TaskList.tileFrames(count: 3, in: vf)
        XCTAssertEqual(tile.map(\.size), Array(repeating: NSSize(width: 600, height: 400), count: 3))
        XCTAssertEqual(tile[0].origin, NSPoint(x: 0, y: 400))
        XCTAssertEqual(tile[2].origin, NSPoint(x: 0, y: 0))
    }

    func testOneDesktopIconPerProgramWithMinimizedWindows() {
        let me = NSRunningApplication.current
        let el = AXUIElementCreateApplication(me.processIdentifier)
        let entries = (0..<2).map { _ in
            MinimizedWindowTracker.Entry(pid: me.processIdentifier, bundleID: me.bundleIdentifier ?? "x", title: "Doc", window: el, isMinimized: true)
        }
        XCTAssertEqual(Win31TaskIconsView.minimizedApps(entries: entries, running: [me]).count, 1)
        XCTAssertTrue(Win31TaskIconsView.minimizedApps(entries: [], running: [me]).isEmpty, "no icon without a minimized window")
    }

    func testTaskListStartsWithTheProgramManager() {
        XCTAssertEqual(Win31TaskList.tasks(apps: [], windows: []).map(\.title), ["Program Manager"])
    }
}
