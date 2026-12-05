import XCTest
@testable import RetroMac

/// SGI IRIX 6.5 (Lastenheft 34): the Toolchest's rows and roles, the Icon Catalog's four pages,
/// the desktop's objects and the FTI pictures the templates use.
final class SGIDesktopTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/SGI-IRIX.retromactheme")

    func testToolchestCatalogAndObjects() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let cfg = try XCTUnwrap(theme.config.sgiDesktop)
        XCTAssertEqual(cfg.toolchest.map(\.title), ["Desktop", "Selected", "Find", "System", "Help"])
        XCTAssertEqual(cfg.toolchest[1].role, "selected")
        let find = try XCTUnwrap(cfg.toolchest[2].submenu)
        XCTAssertEqual(find.map(\.role), ["search", "search", "catalog", "catalog:0", "catalog:1", "catalog:2", "catalog:3"])
        XCTAssertEqual(cfg.iconCatalog.map(\.name), ["Applications", "Collaboration", "Control Panels", "Desktop Tools"])
        XCTAssertEqual(cfg.shelf.map(\.name), ["System Disk", "Home", "Dumpster"])
        XCTAssertEqual(theme.config.chrome?.style, "irix")
        for e in cfg.iconCatalog.flatMap(\.items) + cfg.shelf where !e.icon.isEmpty {
            XCTAssertNotNil(theme.iconResource(e.icon), e.icon)
        }
    }

    func testStandardAppsAndLookAlikesHaveTheirOwnPictures() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let map = theme.config.iconMappings
        let standard = ["com.microsoft.m365copilot", "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint",
                        "com.microsoft.Outlook", "com.microsoft.onenote.mac", "com.apple.iWork.Keynote", "com.apple.iWork.Pages",
                        "com.apple.iWork.Numbers", "com.apple.reminders", "com.apple.MobileSMS", "com.openai.chat",
                        "com.anthropic.claudefordesktop"]
        let files = try standard.map { try XCTUnwrap(map[$0], $0) }
        XCTAssertEqual(Set(files).count, 13, "each standard app its own motif")
        for f in files { XCTAssertNotNil(theme.iconResource(f), f) }
        // Pairs Lastenheft 34 wants told apart even small.
        XCTAssertNotEqual(map["com.apple.mail"], map["com.apple.iCal"])
        XCTAssertNotEqual(map["com.apple.Terminal"], map["com.apple.Safari"])
        let cfg = try XCTUnwrap(theme.config.sgiDesktop)
        XCTAssertNotEqual(cfg.shelf[0].icon, cfg.shelf[1].icon)
        XCTAssertNotNil(cfg.shelf[2].iconFull, "the Dumpster shows when it is full")
    }

    /// One catalog however often it opens; Selected offers nothing without a selection.
    func testOneCatalogAndSelectedNeedsASelection() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let cfg = try XCTUnwrap(theme.config.sgiDesktop)
        SGIDesktopController.shared.catalog = .init()
        let dv = SGIDesktopView(cfg: cfg, theme: theme, frame: NSRect(x: 0, y: 0, width: 1440, height: 810), topInset: 0)
        XCTAssertTrue(dv.selectionItems().isEmpty)
        for page in [nil, 2, nil, 3] as [Int?] { dv.openCatalog(page: page) }
        XCTAssertEqual(dv.subviews.filter { $0 is SGICatalogView }.count, 1)
        XCTAssertEqual(dv.catalogView?.page, 3)
        XCTAssertEqual(SGIDesktopController.shared.catalog.page, 3, "the last page is kept")
        SGIDesktopController.shared.catalog = .init()
    }
}
