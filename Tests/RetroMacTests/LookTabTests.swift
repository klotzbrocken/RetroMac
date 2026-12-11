import AVFoundation
import SwiftUI
import XCTest
@testable import RetroMac

/// The page itself: it fits its 700 × 640 window, and what it offers follows the theme. With
/// RETROMAC_LOOK=<folder> it writes the pictures.
final class LookTabTests: XCTestCase {
    private static let themesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Themes")
    private func theme(_ folder: String) throws -> ThemeBundle {
        try ThemeBundle(url: Self.themesDir.appendingPathComponent(folder + ".retromactheme"), isBuiltIn: true)
    }
    private struct Store: LookStore {
        var activeThemeID: String?
        var lastThemeID: String? { activeThemeID }
        func read(_ t: ThemeBundle) -> LookTheme {
            LookTheme(source: .widgets, removed: [], sidebar: false, wallpaper: .standard,
                      style: WindowsAppearance.Era(rawValue: t.stableID).map { WindowsAppearance($0) },
                      scales: .init(dock: 1, desktop: 1, linked: true), boot: "full")
        }
        func readGlobal() -> LookGlobal { LookGlobal(bios: BIOSPrefs(), clock: false, pins: ["com.apple.Safari", "com.apple.mail", DockApp.folderPrefix + "/Applications"]) }
        func write(_ t: ThemeBundle, from base: LookTheme, to draft: LookTheme, fields: Set<String>) -> String? { nil }
        func writeGlobal(_ draft: LookGlobal, base: LookGlobal, fields: Set<String>, switching: Bool) {}
        func activate(_ t: ThemeBundle) {}
        func deactivate() {}
    }

    func testThePageFitsItsWindow() throws {
        let out = ProcessInfo.processInfo.environment["RETROMAC_LOOK"].map { URL(fileURLWithPath: $0) }
        let folded = AppSettings.shared.settingsSidebarCollapsed
        defer { AppSettings.shared.settingsSidebarCollapsed = folded }
        for (folder, width) in [("WindowsXP", 499.0), ("Windows7", 499), ("WindowsXP", 643), ("MacOSX-SnowLeopard", 643), ("MacOS9-Classic", 643), ("MaiksFavouriteII", 643), ("GamingPC1999", 499), ("GamingPC1999", 643), ("Windows98", 643), ("AtariTOS404", 643)] {
            AppSettings.shared.settingsSidebarCollapsed = width > 600
            guard let t = try? theme(folder) else { XCTFail("no theme \(folder)"); continue }
            let s = LookSession(store: Store(activeThemeID: t.stableID))
            s.lookup = { $0 == t.stableID ? t : nil }
            s.choose(t)
            var pages: [(String, LookSession.Page, LookTab.Chooser?)] = LookSession.Page.allCases.map { ($0.rawValue, $0, nil) }
            if folder == "WindowsXP" {
                pages += [("theme", .overview, .theme), ("library", .overview, .library), ("zoom", .overview, .zoom),
                          ("setup", .startup, .setup), ("game", .extras, .game("quake"))]
            }
            if folder == "GamingPC1999" { pages.append(("hardware", .extras, .hardware)) }
            for (name, page, open) in pages {
                s.page = page
                // The window's height, and for the pictures one that shows the whole of a page.
                for height in out == nil ? [592.0] : [592, 2400] {
                    let view = NSHostingView(rootView: LookTab(session: s, open: open).frame(width: width, height: height).background(Color.rmBg).preferredColorScheme(.light))
                    view.appearance = NSAppearance(named: .aqua)
                    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
                    window.contentView = view
                    view.layoutSubtreeIfNeeded()
                    XCTAssertLessThanOrEqual(view.fittingSize.width, width, "\(folder) \(name)")
                    guard let out else { continue }
                    let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                        .write(to: out.appendingPathComponent("page-\(folder)-\(Int(width))-\(name)\(height > 600 ? "-tall" : "").png"))
                }
            }
        }
    }

    func testTheStartInWords() throws {
        XCTAssertEqual(LookBootPlayer.title(try theme("WindowsXP").config, .full), "BIOS \u{2192} OS start \u{2192} Desktop")
        XCTAssertEqual(LookBootPlayer.title(try theme("WindowsXP").config, .desktop), "Straight to the desktop")
        XCTAssertTrue(LookBootPlayer.title(try theme("AmigaWorkbench41").config, .full).hasPrefix("U-Boot \u{2192} "))
        XCTAssertEqual(LookBootPlayer.phases(try theme("MacOSX-Tiger").config, .full).first, .chime)
    }

    func testOffersExistAndAreNamed() {
        let offers = LookOffer.fitting(themeID: "com.retromac.microsoft.windows98")
        XCTAssertGreaterThan(offers.count, 3)
        for o in offers { XCTAssertFalse(o.name.isEmpty || o.purpose.isEmpty, o.id); XCTAssertFalse(o.isGame && o.game == nil) }
        XCTAssertTrue(LookOffer.fitting(themeID: "no.such.theme").isEmpty)
    }

    func testTheMixHoldsEverySoundThatIsOn() throws {
        let click = try XCTUnwrap(DeviceSounds.chime(connect: true) as AVAudioPCMBuffer?)
        let both = try XCTUnwrap(SoundEngine.mix([(click, 0.5), (click, 0.25)]))
        XCTAssertEqual(both.frameLength, click.frameLength)
        let i = Int(click.frameLength) / 8, a = try XCTUnwrap(click.floatChannelData)[0][i], m = try XCTUnwrap(both.floatChannelData)[0][i]
        XCTAssertEqual(m, max(-1, min(1, a * 0.75)), accuracy: 0.001)
        XCTAssertNil(SoundEngine.mix([]))
    }

    func testAFreeEpisodeIsNoFullVersion() throws {
        let doom = try XCTUnwrap(InternetArchive.title(id: "doom")), quake = try XCTUnwrap(InternetArchive.title(id: "quake"))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func file(_ name: String, _ bytes: UInt64) throws -> URL {
            let u = dir.appendingPathComponent(name)
            FileManager.default.createFile(atPath: u.path, contents: nil)
            let h = try FileHandle(forWritingTo: u)
            try h.truncate(atOffset: bytes); try h.close()
            return u
        }
        let small = try file("doom.wad", 4_196_020)
        XCTAssertFalse(InternetArchive.isFullVersion(doom, [small]))
        XCTAssertTrue(InternetArchive.isFullVersion(doom, [try file("doom.wad", 12_408_292)]))
        let pak = try file("pak0.pak", 18_689_235)
        XCTAssertFalse(InternetArchive.isFullVersion(quake, [pak]))
        _ = try file("PAK1.PAK", 34_257_856)
        XCTAssertTrue(InternetArchive.isFullVersion(quake, [pak]))
    }
}
