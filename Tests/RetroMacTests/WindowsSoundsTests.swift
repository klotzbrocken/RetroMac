import XCTest
@testable import RetroMac

/// The downloadable Windows sounds: every Windows theme has its folder, every file its hash, the
/// versions only the sounds their default schemes had, and old sound settings still read.
final class WindowsSoundsTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func testEveryWindowsThemeHasItsFolder() throws {
        let dir = Self.root.appendingPathComponent("Resources/Themes")
        var ids: [String] = []
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) where name.hasSuffix(".retromactheme") {
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("\(name)/theme.json"))) as? [String: Any]
            if let id = json?["id"] as? String, id.hasPrefix("com.retromac.microsoft.") { ids.append(id) }
        }
        // Windows 3.0 had no sounds but the beep; 3.x's folder is 3.1's (Lastenheft 65, 7).
        XCTAssertEqual(Set(ids).subtracting([Win30.themeID]), Set(WindowsSounds.folders.keys))
        for folder in Set(WindowsSounds.folders.values) { XCTAssertNotNil(WindowsSounds.catalog[folder], folder) }
    }

    func testEveryFileHasItsHashAndNoMore() {
        let files = Set(WindowsSounds.catalog.flatMap { folder, sounds in sounds.values.map { "\(folder)/\($0)" } })
        XCTAssertEqual(files, Set(WindowsSounds.hashes.keys))
        let keys = Set(["startup", "shutdown", "logon", "logoff", "deviceIn", "deviceOut", "recycle"])
        for (folder, sounds) in WindowsSounds.catalog { XCTAssertTrue(Set(sounds.keys).isSubset(of: keys), folder) }
        XCTAssertFalse(WindowsSounds.verify(Data("RIFF".utf8), path: "(2001) Windows XP/Windows XP Startup.wav"))
        XCTAssertEqual(WindowsSounds.remoteURL("(2001) Windows XP/Windows XP Startup.wav").absoluteString,
                       "https://raw.githubusercontent.com/MCPlayer2015/all-windows-sounds/\(WindowsSounds.commit)/(2001)%20Windows%20XP/Windows%20XP%20Startup.wav")
    }

    /// The sounds each version had by default: XP, Vista and 7 all seven, 3.1 and 95 start and end only.
    func testOnlyTheSoundsEachVersionHad() {
        for v in ["(2001) Windows XP", "(2006) Windows Vista", "(2009) Windows 7"] { XCTAssertEqual(WindowsSounds.catalog[v]?.count, 7, v) }
        for v in ["(1992) Windows 3x", "(1995) Windows 95"] { XCTAssertEqual(Set(WindowsSounds.catalog[v]?.keys ?? [:].keys), ["startup", "shutdown"], v) }
        XCTAssertNil(WindowsSounds.catalog["(1998) Windows 98"]?["deviceIn"])
        XCTAssertEqual(WindowsSounds.catalog["(1998) Windows 98"]?["recycle"], "RECYCLE.WAV")
        XCTAssertNil(WindowsSounds.file("startup", themeID: "com.retromac.apple.macos9-authentic"), "no Mac theme")
    }

    /// Complete the look writes the same six switches as Settings ▸ Sounds, through Apply.
    func testCompleteTheLookOffersTheSix() {
        XCTAssertEqual(WindowsSounds.Event.startup.setting, \AppSettings.sounds.windows.startup)
        for e in WindowsSounds.Event.allCases { XCTAssertTrue(LookOption.all.contains { $0.path == e.setting }, e.rawValue) }
        XCTAssertTrue(LookOption.all.contains { $0.path == \AppSettings.sounds.enabled })
        XCTAssertEqual(Set(LookOption.all.map(\.id)).count, LookOption.all.count, "ids stay unique")
    }

    func testChoicesDefaultOnAndOldSettingsStillRead() throws {
        let old = try XCTUnwrap(SoundPrefs.load(Data(#"{"enabled":true,"volume":0.3}"#.utf8)))
        XCTAssertEqual(old.windows, WindowsSoundChoices())
        for e in WindowsSounds.Event.allCases { XCTAssertTrue(old.windows[keyPath: e.choice], e.rawValue) }
        var p = old; p.enabled = false
        XCTAssertFalse(WindowsSounds.allowed(.startup, p), "Sounds off silences them too")
        p.enabled = true; p.windows.recycle = false
        XCTAssertFalse(WindowsSounds.allowed(.recycle, p))
    }
}
