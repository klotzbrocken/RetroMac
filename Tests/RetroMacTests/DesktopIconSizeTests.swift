import XCTest
@testable import RetroMac

/// The Mac OS X themes no longer borrow their dock's 52 to 60 pt for the desktop: their icons are
/// as large as Windows XP's, Vista's and 7's (Maik, 8 December 2026).
final class DesktopIconSizeTests: XCTestCase {
    private static let themesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Themes")

    func testMacOSXDesktopIconsMatchModernWindows() throws {
        let size = { (folder: String) in
            try ThemeBundle(url: Self.themesDir.appendingPathComponent(folder + ".retromactheme"), isBuiltIn: true).config.desktopIconSize
        }
        let windows = try size("WindowsXP")
        XCTAssertEqual(windows, 48)
        for folder in ["MacOSX-Cheetah", "MacOSX-Tiger", "MacOSX-SnowLeopard", "MacOSX-Aqua", "MacOSX-Mavericks",
                       "Futurama", "Halloween", "MaiksFavourite", "MaiksFavouriteII"] {
            XCTAssertEqual(try size(folder), windows, folder)
        }
    }
}
