import XCTest
@testable import RetroMac

/// Windows "Longhorn" 4051 (Lastenheft „Windows Longhorn 4051“): the manifest on XP's chrome,
/// the 4051 icons it names, the Sidebar's tiles and the build stamp.
final class LonghornTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/WindowsLonghorn4051.retromactheme")

    func testManifestAndEveryIconItNames() throws {
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        let c = theme.config
        XCTAssertEqual(c.id, "com.retromac.microsoft.longhorn4051")
        XCTAssertEqual(c.chrome?.style, "winxp", "XP's taskbar, tray, Start menu and bars, recoloured in Slate")
        XCTAssertTrue(c.isXPStartMenu); XCTAssertTrue(c.hasTaskButtons)
        XCTAssertEqual(c.sidebar?.skin, "longhorn")
        XCTAssertEqual(c.sidebar?.gadgets, SidebarController.longhornGadgets.map(\.id))
        XCTAssertEqual(c.desktopIcons?.map(\.name), ["Recycle Bin"], "Bild 4: the Recycle Bin alone, top left")
        XCTAssertNotNil(SwitcherCapability.matrix[c.id ?? ""])
        let files = Set(c.iconMappings.values) + [c.fallbackIcon ?? "?", c.dock.startButtonImage ?? "?", "recycle_empty.png", "recycle_full.png"]
            + ["documents", "recent", "photos", "music", "computer", "controlpanel", "printers", "hardware", "help", "search", "run", "logoff", "shutdown", "folder"].map { "lh_\($0).png" }
        for f in files { XCTAssertNotNil(theme.iconResource(f), f) }
        let sprite = try XCTUnwrap(theme.iconResource("start_slate.png").flatMap { NSImageRep(contentsOf: $0) })
        XCTAssertEqual(sprite.pixelsHigh, 3 * 23, "normal, hover and pressed, imageres.dll 1157, 1158 and 1156")
        XCTAssertEqual(c.wallpapers?.count, 2)
    }

    func testSlateButtonsAndTheClockFaceShip() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for b in ["min", "max", "restore", "close"] { for s in ["", "-hover", "-active"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Resources/Chrome/slate/\(b)\(s)@2x.png").path), b + s)
        } }
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Resources/Widgets/Sidebar/longhorn-clock.png").path))
    }

    func testSlideShowFindsPicturesOneLevelDown() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("lh-slides-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        for p in ["a.jpg", "Trip/b.PNG", "Trip/Deeper/c.jpg", "notes.txt"] {
            try fm.createDirectory(at: dir.appendingPathComponent(p).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: dir.appendingPathComponent(p))
        }
        XCTAssertEqual(Set(SidebarController.pictures(in: dir).map(\.lastPathComponent)), ["a.jpg", "b.PNG"])
        XCTAssertTrue(SidebarController.pictures(in: dir.appendingPathComponent("none")).isEmpty, "no source: the show waits")
    }

    func testBuildStamp() {
        XCTAssertEqual(LonghornWatermark.lines.1, "Evaluation copy. Build 4051.idx02.031001-1340")
    }
}
