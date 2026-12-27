import XCTest
@testable import RetroMac

/// The small desktop draws for every shipped theme, and a choice shows in it. With
/// RETROMAC_LOOK=<folder> it also writes the pictures.
final class LookPreviewTests: XCTestCase {
    private static let themesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Themes")

    static func scene(_ t: ThemeBundle, _ change: (inout LookTheme) -> Void = { _ in }, menu: Bool = false) -> LookScene {
        var look = LookTheme(source: .widgets, removed: [], sidebar: false, wallpaper: .standard,
                             style: WindowsAppearance.Era(rawValue: t.stableID).map { WindowsAppearance($0) },
                             scales: .init(dock: 1, desktop: 1, linked: true), boot: nil)
        change(&look)
        return LookScene(theme: t, look: look, pins: ["com.apple.Safari", "com.apple.mail", "com.apple.finder"], clock: false, menu: menu,
                         screen: NSSize(width: 1470, height: 956))
    }
    static func png(_ s: LookScene) throws -> Data {
        let size = NSSize(width: 242, height: 157), k = 3
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 242 * k, pixelsHigh: 157 * k, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        LookMiniature.image(s, size: size).draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    func testEveryThemeHasASmallDesktopAndChoicesShow() throws {
        let out = ProcessInfo.processInfo.environment["RETROMAC_LOOK"].map { URL(fileURLWithPath: $0) }
        let folders = try FileManager.default.contentsOfDirectory(at: Self.themesDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "retromactheme" }
        XCTAssertGreaterThan(folders.count, 25)
        for f in folders {
            let t = try ThemeBundle(url: f, isBuiltIn: true)
            let plain = try Self.png(Self.scene(t))
            XCTAssertGreaterThan(plain.count, 3000, t.name)
            if LookMiniature.hasBarSize(t.config) {
                XCTAssertNotEqual(plain, try Self.png(Self.scene(t) { $0.scales.dock = 1.3 }), "\(t.name): the bar's size")
            }
            if !t.config.hidesDock, !t.config.isAmiga, t.config.dock.dockStyle != "controlStrip" {
                var bare = Self.scene(t); bare.macDock = true
                XCTAssertNotEqual(plain, try Self.png(bare), "\(t.name): without its dock")
            }
            if let aqua = AquaDark.Theme(rawValue: t.stableID) {
                let was = AquaDark.forced
                let dark = try Self.png(Self.scene(t) { $0.mode = .dark }), left = try Self.png(Self.scene(t) { $0.dockPosition = "left" })
                XCTAssertNotEqual(plain, dark, "\(aqua): dark"); XCTAssertNotEqual(plain, left, "\(aqua): the dock at the left")
                XCTAssertEqual(AquaDark.forced == nil, was == nil, "the desktop keeps its own look")
                if let out { try dark.write(to: out.appendingPathComponent("\(aqua)-dark.png")); try left.write(to: out.appendingPathComponent("\(aqua)-left.png")) }
            }
            XCTAssertNotEqual(plain, try Self.png(Self.scene(t) { $0.source = .finder }), "\(t.name): the Finder's desktop")
            if t.stableID == WindowsAppearance.Era.xp.rawValue {
                let silver = try Self.png(Self.scene(t, { $0.style?.luna = .silver }, menu: true))
                XCTAssertNotEqual(plain, silver)
                if let out { try silver.write(to: out.appendingPathComponent("XP-silver.png")) }
            }
            if let out { try plain.write(to: out.appendingPathComponent(f.deletingPathExtension().lastPathComponent + ".png")) }
        }
    }
}
