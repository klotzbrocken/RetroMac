import XCTest
@testable import RetroMac

/// BeOS R5 (Lastenheft 33): the compact Deskbar's size, the desktop's first row and the
/// 13 standard apps' icon pairs.
final class BeOSDeskbarTests: XCTestCase {
    private let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes/BeOSClassic.retromactheme")

    func testDeskbarIsTheTemplatesSize() {
        XCTAssertEqual(BeOSDeskbarView.barWidth, 164)
        XCTAssertEqual(BeOSDeskbarView.barHeight, 2 + 40 + 6 + 40 + 2, "status row, grip, logo row")
    }

    func testDesktopRowAndAppIconPairs() throws {
        let c = try ThemeBundle(url: bundle, isBuiltIn: true).config
        let icons = try XCTUnwrap(c.desktopIcons)
        let row = icons.filter { $0.gridY == 0 }.sorted { ($0.gridX ?? 0) < ($1.gridX ?? 0) }.map(\.name)
        XCTAssertEqual(row, ["Boot Disk", "home", "Trash"])
        XCTAssertEqual(icons.first { $0.type == "clock" }?.icon, "clock.png")
        let theme = try ThemeBundle(url: bundle, isBuiltIn: true)
        for id in ["com.microsoft.m365copilot", "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint",
                   "com.microsoft.Outlook", "com.microsoft.onenote.mac", "com.apple.iWork.Keynote", "com.apple.iWork.Pages",
                   "com.apple.iWork.Numbers", "com.apple.reminders", "com.apple.MobileSMS", "com.openai.chat",
                   "com.anthropic.claudefordesktop"] {
            let file = try XCTUnwrap(c.iconMappings[id], id)
            XCTAssertNotNil(theme.iconResource(file), file)
            XCTAssertNotNil(theme.iconResource("mini/" + file), "\(file) has no 48-px menu picture")
        }
    }
}
