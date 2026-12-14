import XCTest
@testable import RetroMac

/// Windows 3.0 (Lastenheft 65): the first start's groups and entries, the reference grid's unit
/// per screen, and the work area's yellow dots.
final class Win30ProgramManagerTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/Windows30.retromactheme")

    func testFirstStartShowsMainWithSevenEntriesAndTwoGroupsBelow() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        XCTAssertEqual(theme.config.id, Win30.themeID)
        let g = try XCTUnwrap(theme.config.programManager?.groups).filter { $0.onDemand != true }
        XCTAssertEqual(g.map(\.name), ["Main", "Accessories", "Games"], "no StartUp, nothing of RetroMac's")
        XCTAssertEqual(g.filter { $0.minimized != true }.map(\.name), ["Main"])
        XCTAssertEqual(g[0].items.map(\.name), ["File Manager", "Control Panel", "Print Manager", "Clipboard",
                                                "DOS Prompt", "Windows Setup", "Read Me"])
        XCTAssertEqual(g[1].items.map(\.name), ["Write", "Paintbrush", "Terminal", "Notepad", "Recorder",
                                                "Cardfile", "Calendar", "Calculator", "Clock", "PIF Editor"])
        XCTAssertEqual(g[2].items.map(\.name), ["Solitaire", "Reversi"])
        // Nothing on the Mac answers to these, so none opens a stand-in under their names.
        XCTAssertEqual(g.flatMap(\.items).filter { $0.type == "unavailable" }.map(\.name), ["Terminal", "Recorder", "PIF Editor", "Reversi"])
        for item in g.flatMap(\.items) + [.init(name: "group", icon: "groupicon.png", type: ""), .init(name: "PM", icon: "progman.png", type: "")] {
            XCTAssertNotNil(NSImage(contentsOf: theme.iconsDirectory.appendingPathComponent(item.icon)), item.icon)
        }
        XCTAssertEqual(RetroFrameTheme.legacyKeyFromName(theme.config.name), "win31", "3.1's frames, title bars and menus, drawn as 3.0")
    }

    /// 4a: Applications opens on demand with the 13 reference apps first, only those installed,
    /// then every other installed app alphabetically, and the Retro-Printer once.
    func testApplicationsListsTheInstalledReferenceAppsFirst() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let apps = try XCTUnwrap(theme.config.programManager?.groups.first { $0.onDemand == true })
        XCTAssertEqual(apps.name, "Applications")
        XCTAssertEqual([apps.x, apps.y, apps.width, apps.height], [0, 0, 456, 218])
        XCTAssertEqual(apps.items.map(\.icon), ["m365-32.png", "word-32.png", "excel-32.png", "powerpoint-32.png", "outlook-32.png",
                                               "onenote-32.png", "keynote-32.png", "pages-32.png", "numbers-32.png", "reminders-32.png",
                                               "messages-32.png", "chatgpt-32.png", "claude-32.png"])
        for item in apps.items { XCTAssertNotNil(NSImage(contentsOf: theme.iconsDirectory.appendingPathComponent(item.icon)), item.icon) }
        let have: Set = ["com.microsoft.Word", "com.microsoft.Excel", "com.anthropic.claudefordesktop"]
        let entries = ProgramGroupView.entries(
            of: apps, custom: .init(), printer: [DesktopIconsController.printerEntry],
            appURL: { have.contains($0) ? URL(fileURLWithPath: "/Applications/\($0).app") : nil },
            installed: { [.init(title: "Atlas", path: "/a", bundleID: "x.atlas", group: ""),
                          .init(title: "Word", path: "/w", bundleID: "com.microsoft.Word", group: ""),
                          .init(title: "Zork", path: "/z", bundleID: "x.zork", group: "")] })
        XCTAssertEqual(entries.map(\.name), ["Word", "Excel", "Claude", "Atlas", "Zork", DesktopIconsController.printerEntry.name])
    }

    /// Run… opens a starter by its name or DOS file name, an installed app or an existing path,
    /// and nothing else: no shell ever sees the line.
    func testRunResolvesNamesAndPathsOnly() {
        let notepad = DockThemeConfig.DesktopIconEntry(name: "Notepad", icon: "", type: "notepad")
        let terminal = DockThemeConfig.DesktopIconEntry(name: "Terminal", icon: "", type: "unavailable")
        let apps = [KDEApps.App(title: "TextEdit", path: "/System/Applications/TextEdit.app", bundleID: "com.apple.TextEdit", group: "")]
        let r = { (s: String) in Win30Run.resolve(s, entries: [notepad, terminal], apps: apps, exists: { $0 == NSHomeDirectory() + "/a.txt" }) }
        XCTAssertEqual(r("NOTEPAD.EXE"), .entry(notepad))
        XCTAssertEqual(r("notepad"), .entry(notepad))
        XCTAssertEqual(r(" textedit "), .url(URL(fileURLWithPath: "/System/Applications/TextEdit.app")))
        XCTAssertEqual(r("~/a.txt"), .url(URL(fileURLWithPath: NSHomeDirectory() + "/a.txt")))
        XCTAssertNil(r("terminal"), "a greyed starter does not run")
        XCTAssertNil(r("/nowhere"))
        XCTAssertNil(r("rm -rf ~"))
        XCTAssertNil(r(""))
    }

    /// 3.0's Task List follows the windows on screen, front first, and ends with the Program Manager.
    func testTaskListFollowsTheWindowsOnScreen() throws {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let byName = Win31TaskList.tasks(apps: apps, windows: [], own: nil).dropFirst()
        guard byName.count > 1, let back = byName.last?.pid else { throw XCTSkip("needs two programs running") }
        let list = Win31TaskList.tasks30(apps: apps, windows: [], stacking: [back], own: nil)
        XCTAssertEqual(list.first?.pid, back)
        XCTAssertEqual(list.last, .init(title: "Program Manager", pid: nil, bundleID: nil))
        XCTAssertEqual(list.count, byName.count + 1)
    }

    /// The dialogs at one reference pixel a point, kept as pictures with RETROMAC_SNAPSHOT_DIR.
    func testDialogsKeepTheirReferenceSize() throws {
        let u = Win30.u; Win30.u = 1; defer { Win30.u = u }
        let list = Win30TaskListView(tasks: [.init(title: "Notepad - README.TXT", pid: 1, bundleID: nil), .init(title: "Calculator", pid: 2, bundleID: nil),
                                             .init(title: "Clock", pid: 3, bundleID: nil), .init(title: "Program Manager", pid: nil, bundleID: nil)], selected: 0)
        let run = Win30RunView { _ in nil }
        XCTAssertEqual(list.bounds.size, NSSize(width: 290, height: 203))
        XCTAssertEqual(run.bounds.size, NSSize(width: 290, height: 112))
        if let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] {
            for (name, v) in [("tasklist", list as NSView), ("run", run)] {
                v.layoutSubtreeIfNeeded()
                let rep = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
                v.cacheDisplay(in: v.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("w30-\(name).png"))
            }
        }
    }

    func testTheUnitFollowsTheUsableArea() {
        XCTAssertEqual(Win30.unit(for: NSSize(width: 1920, height: 1080)), 2)
        XCTAssertEqual(Win30.unit(for: NSSize(width: 1440, height: 900)), 1.5)
        XCTAssertEqual(Win30.unit(for: NSSize(width: 1280, height: 800)), 1.5)
        XCTAssertEqual(Win30.unit(for: NSSize(width: 1024, height: 700)), 1.25)
        // At 1.5 on a Retina screen a reference pixel is three device pixels, edges on whole points or halves.
        let g = Win30.Grid(NSRect(x: 0, y: 0, width: 768, height: 504), u: 1.5, scale: 2)
        XCTAssertEqual(g.r(4, 42, g.w - 8, g.h - 46), NSRect(x: 6, y: 6, width: 756, height: 435))
    }

    func testTheWorkAreaDotsFollowTheTemplate() throws {
        let t = Win30.workspacePattern(scale: 1, u: 1)
        XCTAssertEqual(t.image.width, 8)
        let rep = NSBitmapImageRep(cgImage: t.image)
        let yellow = (0..<8).flatMap { y in (0..<8).compactMap { x in rep.colorAt(x: x, y: y)!.blueComponent < 0.5 ? "\(x),\(y)" : nil } }
        XCTAssertEqual(yellow, ["0,0", "4,0", "2,2", "0,4", "4,4", "6,6"])
    }
}
