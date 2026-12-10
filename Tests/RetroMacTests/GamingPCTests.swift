import XCTest
import JavaScriptCore
@testable import RetroMac

/// The Gaming PC 1999 (LASTENHEFT-GAMING-PC-1999, chapter 6).
final class GamingPCTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    private func theme() throws -> ThemeBundle {
        try ThemeBundle(url: Self.resources.appendingPathComponent("Themes/GamingPC1999.retromactheme"), isBuiltIn: true)
    }

    func testDesktopCarriesTheSpecifiedLinksAndItsDummiesOpenNothing() throws {
        let t = try theme(), icons = t.config.desktopIcons ?? []
        XCTAssertEqual(icons.filter { $0.gridX == 0 }.map(\.name), ["My Computer", "My Documents", "Network Neighborhood", "Recycle Bin"])
        XCTAssertEqual(icons.filter { $0.gridX == 1 }.map(\.name), ["GLQuake", "Quake II", "Half-Life", "Age of Empires", "StarCraft", "Diablo",
                                                                    "The Curse of Monkey Island", "X-Wing Alliance", "Command & Conquer: Tiberian Sun"])
        XCTAssertEqual(icons.filter { $0.gridX == 2 }.map(\.name), ["Tweak UI", "Norton Commander", "Norton Utilities 3.0", "GameSpy 3D",
                                                                    "Nero Burning ROM", "Winamp", "Netscape Communicator 4", "SiSoft Sandra"])
        XCTAssertEqual(icons.filter { $0.type == "sandra" }.map(\.name), ["SiSoft Sandra"])
        for e in icons {
            XCTAssertNotNil(t.iconResource(e.icon), e.icon)
            XCTAssertEqual(DesktopIconsController.isShortcut(e), e.gridX != 0, "only links carry the arrow: \(e.name)")
            // Nothing a dummy could hand on: no address, path, program or argument, and a type nothing opens.
            if e.gridX == 0, e.name != "Recycle Bin" {
                XCTAssertTrue(["folder", "network"].contains(e.type), "opens the Mac's: \(e.name)")
            } else if e.type != "sandra" {
                XCTAssertTrue(["object", "shortcut"].contains(e.type), e.name)
                XCTAssertTrue(e.url == nil && e.path == nil && e.bundleID == nil && e.args == nil, e.name)
                DesktopLauncher.launch(e)
            }
        }
        XCTAssertEqual(JohnnyCastaway.desktopEntry(themeID: t.stableID)?.name, nil, "nobody else's icons")
        XCTAssertNil(AppCatalog.stressExeEntry(themeID: t.stableID))
    }

    func testWallpapersAreThereAndQuakeIsTheDefault() throws {
        let t = try theme(), files = t.config.wallpapers?.map(\.file) ?? []
        XCTAssertEqual(files.count, 8)
        XCTAssertEqual(t.config.wallpaper, "quake-2.jpg")
        for f in files { XCTAssertNotNil(t.rootResource(f).flatMap { NSImage(contentsOf: $0) }, f) }
        for w in t.config.wallpapers ?? [] { XCTAssertTrue(w.name.contains("modern") || w.name.contains("period") || w.name.contains("unknown"), "its age is named: \(w.name)") }
    }

    func testIconMappingsResolve() throws {
        let t = try theme()
        for f in Array(t.config.iconMappings.values) + ["start.png", "showdesktop.png", "volume.png", "3dfx.png", "dxdiag.png", "menu-programs.png"] {
            XCTAssertNotNil(t.iconResource(f), f)
        }
    }

    /// Every link stands on the screen at the three sizes of the acceptance list, each group in a
    /// column of its own, none on another.
    func testGroupsFlowOnEveryScreen() throws {
        let c = try theme().config
        let groups = (c.desktopIcons ?? []).map { $0.gridX ?? 0 }
        for (w, h, columns) in [(800.0, 600.0, 5), (1024.0, 768.0, 3), (1920.0, 1080.0, 3)] {
            let rows = Int((h - 28 - 16) / Double(c.desktopCellHeight ?? 0))
            let cells = DesktopIconsController.flow(groups: groups, rows: rows)
            XCTAssertEqual(cells.count, 21)
            XCTAssertEqual(Set(cells.map { "\($0.col):\($0.row)" }).count, 21, "\(w)")
            XCTAssertEqual((cells.map(\.col).max() ?? 0) + 1, columns, "\(w)")
            XCTAssertTrue(cells.allSatisfy { $0.row < rows })
            for i in groups.indices where i > 0 && groups[i] != groups[i - 1] { XCTAssertEqual(cells[i].row, 0) }
            let width = DesktopIconsController.flowWidth(cells, cell: c.desktopCellWidth ?? 0, least: 78, screen: w)
            XCTAssertLessThanOrEqual(16 + width * CGFloat(columns), w / 2 + 16, "the right half stays free at \(w)")
        }
        XCTAssertTrue(DesktopIconsController.flow(groups: [], rows: 5).isEmpty)
    }

    func testArrowKeysReachTheNextIcon() {
        // Two columns of three; the panel counts up from the bottom.
        let f = [(0, 2), (0, 1), (0, 0), (1, 2), (1, 1)].map { NSRect(x: $0.0 * 110, y: $0.1 * 78, width: 110, height: 78) }
        XCTAssertEqual(DesktopIconsController.neighbour(of: 0, in: f, dx: 0, dy: -1), 1)
        XCTAssertEqual(DesktopIconsController.neighbour(of: 1, in: f, dx: 0, dy: 1), 0)
        XCTAssertEqual(DesktopIconsController.neighbour(of: 1, in: f, dx: 1, dy: 0), 4)
        XCTAssertEqual(DesktopIconsController.neighbour(of: 4, in: f, dx: -1, dy: 0), 1)
        XCTAssertNil(DesktopIconsController.neighbour(of: 0, in: f, dx: 0, dy: 1))
        XCTAssertNil(DesktopIconsController.neighbour(of: 0, in: f, dx: -1, dy: 0))
    }

    func testWallpaperPositions() {
        let wide = CGSize(width: 1920, height: 1108), old = CGSize(width: 640, height: 480), screen = CGSize(width: 1024, height: 768)
        XCTAssertEqual(ThemeManager.wallpaperRect(image: old, screen: screen, position: "center"), CGRect(x: 192, y: 144, width: 640, height: 480))
        XCTAssertEqual(ThemeManager.wallpaperRect(image: old, screen: screen, position: "stretch"), CGRect(origin: .zero, size: screen))
        let fit = ThemeManager.wallpaperRect(image: wide, screen: screen, position: "fit")
        XCTAssertEqual(fit.width, 1024, accuracy: 0.01)
        XCTAssertEqual(fit.width / fit.height, wide.width / wide.height, accuracy: 0.01)
        XCTAssertGreaterThan(fit.minY, 80)
    }

    /// Overview and single modules agree, and say what the hardware profile says.
    func testSandraReportsOneMachine() throws {
        let source = try String(contentsOf: Self.resources.appendingPathComponent("Widgets/Sandra/modules.js"), encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.exceptionHandler = { _, e in XCTFail(e?.toString() ?? "script error") }
        js.evaluateScript(source)
        func module(_ name: String) -> String {
            js.evaluateScript("(MODULES.find(m => m.name === \"\(name)\").rows || []).map(r => r.join(\"=\")).join(\"\\n\")").toString()
        }
        XCTAssertEqual(js.evaluateScript("MODULES.length").toInt32(), 46)
        XCTAssertEqual(js.evaluateScript("Object.keys(DETAILS).every(k => NAMES.includes(k))").toBool(), true)
        XCTAssertEqual(js.evaluateScript("MODULES.filter(m => m.benchmark && !m.rows).length").toInt32(), 6)
        let expected: [String: [String]] = [
            "System Summary": ["750 MHz", "Slot A", "MS-6191", "256 MB SDRAM at 100 MHz", "Millennium II AGP", "12 MB, PCI slot 1", "12 MB, PCI slot 2",
                               "Scan-Line Interleave=Enabled", "Sound Blaster Live!, PCI slot 3", "94098U8, 40,980 MB", "4.10.2222 A"],
            "Mainboard Information": ["MS-6191", "AMD-750", "AGP=Matrox Millennium II", "PCI 1=3dfx Voodoo2", "PCI 2=3dfx Voodoo2", "PCI 3=Creative", "ES1373=Disabled"],
            "CPU & BIOS Information": ["750 MHz", "7.5×", "100 MHz", "EV6, 200 MT/s", "BIOS version=Unknown"],
            "Windows Memory Information": ["Total memory=256 MB", "128 MB", "Rated class=PC133", "Running at=100 MHz (PC100)"],
            "Video System Information": ["AGP", "4 MB WRAM", "1024 × 768, High Color (16 bit)", "12 MB on this card", "Scan-Line Interleave=Enabled"],
            "Drives Information": ["94098U8", "40,980 MB (decimal)", "38.17 GB (binary)", "FAT32", "ATA/66", "5,400 rpm", "CD-RW"],
            "Sound Card Information": ["EMU10K1", "PCI slot 3", "Joystick"],
            "DirectX Information": ["7.0", "12 MB, PCI slot 1", "Enabled"],
            "Network Information": ["Connection=Offline", "PCI network adapter=None"],
        ]
        for (name, values) in expected {
            let text = module(name)
            for v in values { XCTAssertTrue(text.contains(v), "\(name): \(v)\n\(text)") }
            XCTAssertFalse(text.contains("24 MB"), "the accelerators' memories are not added up")
        }
    }
}
