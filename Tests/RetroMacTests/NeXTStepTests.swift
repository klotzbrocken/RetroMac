import XCTest
@testable import RetroMac

/// NeXTSTEP 3.3 (Audit 42).
final class NeXTStepTests: XCTestCase {
    func testTheUsersShortcutsShowOnADesktopWithoutThemeIcons() {
        // P1: NeXT's manifest has no desktop icons; a Game Library shortcut must still appear.
        typealias E = DockThemeConfig.DesktopIconEntry
        var saved = DesktopStore.ThemeCustom()
        XCTAssertFalse(DesktopIconsController.hasIcons(entries: [], saved: saved))
        saved.added = [E(name: "Doom", icon: "", type: "doom")]
        XCTAssertTrue(DesktopIconsController.hasIcons(entries: [], saved: saved))
        saved.removed = ["Doom"]
        XCTAssertFalse(DesktopIconsController.hasIcons(entries: [], saved: saved), "one taken away again")
    }
}
