import XCTest
import AppKit
@testable import RetroMac

/// The Printer on the desktop (document 60): a picture in every theme, on where the theme has a desktop,
/// a cell of its own beside the theme's icons, and GEM and Program Manager keeping it themselves.
@MainActor
final class RetroPrinterTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static var themes: URL { root.appendingPathComponent("Resources/Themes") }
    private func theme(_ dir: String) throws -> ThemeBundle {
        try ThemeBundle(url: Self.themes.appendingPathComponent("\(dir).retromactheme"), isBuiltIn: true)
    }

    /// D01: every bundle has its printer, transparent around the device, and the picture the desktop loads is it.
    func testEveryThemeHasItsPrinter() throws {
        let dirs = try FileManager.default.contentsOfDirectory(atPath: Self.themes.path).filter { $0.hasSuffix(".retromactheme") }
        XCTAssertEqual(dirs.count, 38)
        for dir in dirs {
            let url = Self.themes.appendingPathComponent(dir).appendingPathComponent("icons/retro-printer.png")
            let rep = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)), dir)
            XCTAssertTrue(rep.hasAlpha, dir)
            XCTAssertEqual(rep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01, "\(dir): the corner is see-through")
            XCTAssertGreaterThanOrEqual(rep.pixelsWide, 48, dir)
        }
    }

    /// On by default where the theme has a desktop, GEM and Program Manager included; not on empty desktops (D08).
    func testOnByDefaultWhereThereIsADesktop() throws {
        let old = try JSONDecoder().decode(DesktopStore.ThemeCustom.self, from: Data(#"{"added":[],"iconOverrides":{},"positions":{},"removed":[]}"#.utf8))
        XCTAssertNil(old.printer)
        for dir in ["WindowsXP", "MacOS9-Authentic", "AtariTOS404", "Windows31"] {
            XCTAssertTrue(DesktopIconsController.printerOn(old, config: try theme(dir).config), dir)
        }
        for dir in ["NeXTSTEP", "Solaris8-CDE", "SGI-IRIX", "QNX621-Photon", "MacOSX-Mavericks"] {
            XCTAssertFalse(DesktopIconsController.printerOn(old, config: try theme(dir).config), dir)
        }
        for dir in ["WindowsVista", "Windows7"] {   // not unasked, but there once chosen
            let config = try theme(dir).config
            XCTAssertFalse(DesktopIconsController.printerOn(old, config: config), dir)
            var chosen = old; chosen.printer = true
            XCTAssertEqual(DesktopIconsController.printer(chosen, config: config).count, 1, dir)
        }
        var off = old; off.printer = false
        XCTAssertTrue(DesktopIconsController.printer(off, config: try theme("WindowsXP").config).isEmpty)
        XCTAssertEqual(DesktopIconsController.printerEntry.name, "Printer")
    }

    /// A free cell, its place kept by name, and the theme's own icons where they were.
    func testItTakesAFreeCellBesideTheThemesIcons() throws {
        let xp = try theme("WindowsXP"), entries = DesktopIconsController.entries(for: xp)
        let grid = DesktopIconsController.Grid(xp.config, scale: 1), area = NSRect(x: 0, y: 30, width: 1470, height: 900)
        var custom = DesktopStore.ThemeCustom(); custom.printer = false
        let without = DesktopIconsController.layout(entries, custom: custom, config: xp.config, grid: grid, area: area)
        custom.printer = true
        let with = DesktopIconsController.layout(entries, custom: custom, config: xp.config, grid: grid, area: area)
        XCTAssertEqual(with.count, without.count + 1)
        XCTAssertEqual(Array(with.prefix(without.count)).map(\.frame), without.map(\.frame), "nothing else moves")
        let printer = try XCTUnwrap(with.last)
        XCTAssertEqual(printer.entry.type, "retroprinter")
        for other in without { XCTAssertFalse(other.frame.insetBy(dx: 8, dy: 8).intersects(printer.frame), other.entry.name) }
        custom.positions[printer.entry.name] = [700, 400]
        let moved = DesktopIconsController.layout(entries, custom: custom, config: xp.config, grid: grid, area: area)
        XCTAssertEqual(moved.last?.frame.origin, NSPoint(x: 700, y: 400))
    }

    /// System 7.1 with more and more disks: the column fills up to the Trash, and nothing lies on it.
    func testNothingLandsOnTheTrashHoweverManyDisks() throws {
        let seven = try theme("MacOS7-Authentic"), grid = DesktopIconsController.Grid(seven.config, scale: 1)
        let area = NSRect(x: 0, y: 0, width: 1440, height: grid.cellHeight * 8 + 40)
        for disks in 0...12 {
            var entries = (seven.config.desktopIcons ?? []).filter { $0.type != "volumes" && $0.type != "appfolder" }
            for (row, name) in ((0..<disks).map { "Disk \($0)" } + ["Applications", "Read Me"]).enumerated() {
                var e = DockThemeConfig.DesktopIconEntry(name: name, icon: "folder.png", type: "folder")
                e.gridX = 0; e.gridY = row + 1
                entries.append(e)
            }
            let placed = DesktopIconsController.layout(entries, custom: .init(), config: seven.config, grid: grid, area: area)
            XCTAssertEqual(placed.count, entries.count + 1, "the Printer is there too")
            for (i, a) in placed.enumerated() {
                for b in placed.dropFirst(i + 1) {
                    XCTAssertFalse(a.frame.insetBy(dx: 8, dy: 8).intersects(b.frame.insetBy(dx: 8, dy: 8)), "\(disks) disks: \(a.entry.name) on \(b.entry.name)")
                }
            }
        }
    }

    /// An empty list (NeXT) shows the layer for it; GEM and Program Manager keep it themselves (D08).
    func testWhereTheLayerShowsIt() throws {
        var custom = DesktopStore.ThemeCustom(); custom.printer = true
        let next = try theme("NeXTSTEP"), atari = try theme("AtariTOS404"), win31 = try theme("Windows31")
        XCTAssertTrue(DesktopIconsController.hasIcons(entries: [], saved: custom, config: next.config))
        XCTAssertFalse(DesktopIconsController.hasIcons(entries: [], saved: custom, config: atari.config))
        XCTAssertFalse(DesktopIconsController.hasIcons(entries: [], saved: custom, config: win31.config))
        let group = try XCTUnwrap(win31.config.programManager?.groups.first { $0.name == "RetroMac" })
        let items = ProgramGroupView.entries(of: group, custom: .init(), printer: [DesktopIconsController.printerEntry], appURL: { _ in nil }, installed: { [] })
        XCTAssertEqual(items.filter { $0.type == "retroprinter" }.count, 1)
        XCTAssertTrue(items.contains { $0.type == "printqueue" } == false, "Print Manager stays in Main")
        XCTAssertTrue(win31.config.programManager?.groups.contains { $0.items.contains { $0.type == "printqueue" } } == true)
        XCTAssertNotNil(atari.iconResource("printer.png"), "GEM's own printer")
    }
}
