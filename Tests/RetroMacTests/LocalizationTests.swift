import XCTest
@testable import RetroMac

/// The Japanese table: every entry translated, and the same values filled into the same slots.
final class LocalizationTests: XCTestCase {
    private func specifiers(_ s: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"%(?:(\d)\$)?([d@])"#)
        let m = re.matches(in: s, range: NSRange(s.startIndex..., in: s))
        return m.enumerated().map { i, r in
            let pos = Range(r.range(at: 1), in: s).map { String(s[$0]) } ?? String(i + 1)
            return pos + String(s[Range(r.range(at: 2), in: s)!])
        }.sorted()
    }

    func testJapaneseTableIsCompleteAndKeepsItsPlaceholders() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Localization/ja.lproj/Localizable.strings")
        let table = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
        XCTAssertGreaterThan(table.count, 50)
        for (en, ja) in table {
            XCTAssertFalse(ja.isEmpty, en)
            XCTAssertEqual(Set(specifiers(en)), Set(specifiers(ja)), en)   // a translation may name an argument twice
        }
        XCTAssertEqual(AppLanguage.all.map(\.code), ["en", "ja"])
    }

    func testMissingTranslationFallsBackToEnglish() {
        XCTAssertEqual(L("A sentence nobody translated"), "A sentence nobody translated")
    }

    func testReadmeInTheLanguageWhenTheThemeHasOne() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: dir.appendingPathComponent("readme.html"))
        XCTAssertEqual(ThemeReadmeController.readmeURL(in: dir, language: "ja").lastPathComponent, "readme.html")
        try Data().write(to: dir.appendingPathComponent("readme.ja.html"))
        XCTAssertEqual(ThemeReadmeController.readmeURL(in: dir, language: "ja").lastPathComponent, "readme.ja.html")
        XCTAssertEqual(ThemeReadmeController.readmeURL(in: dir, language: "en").lastPathComponent, "readme.html")
    }

    /// Every picture a theme's Read Me shows is in the theme.
    func testReadMePicturesExist() throws {
        let themes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Themes")
        let img = try NSRegularExpression(pattern: "<img[^>]+src=\"([^\":]+)\"")
        for theme in try FileManager.default.contentsOfDirectory(at: themes, includingPropertiesForKeys: nil) {
            for name in ["readme.html", "readme.ja.html"] {
                guard let html = try? String(contentsOf: theme.appendingPathComponent(name), encoding: .utf8) else { continue }
                for m in img.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                    let file = String(html[Range(m.range(at: 1), in: html)!])
                    XCTAssertTrue(FileManager.default.fileExists(atPath: theme.appendingPathComponent(file).path), "\(theme.lastPathComponent)/\(name): \(file)")
                }
            }
        }
    }
}
