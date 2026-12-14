import XCTest
@testable import RetroMac

/// Lastenheft 67, P22 and 12: every installed theme has exactly one front, unknown IDs the living
/// room's, the views switch with hysteresis and media keeps its shape in the opening.
final class TVBezelTests: XCTestCase {
    func testEveryInstalledThemeHasItsFront() throws {
        let themes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Themes")
        let ids = try FileManager.default.contentsOfDirectory(at: themes, includingPropertiesForKeys: nil)
            .compactMap { try? ThemeBundle(url: $0, isBuiltIn: true).config.id }
        XCTAssertEqual(ids.count, 36)
        let custom: Set = ["com.retromac.tv.futurama", "com.retromac.seasonal.halloween",
                           "com.retromac.personal.maiks-favourite", "com.retromac.personal.maiks-favourite-2"]
        for id in ids where !custom.contains(id) { XCTAssertNotEqual(TVBezel.family(for: id), .livingRoom, id) }
        XCTAssertEqual(TVBezel.family(for: "com.retromac.microsoft.windows95"), .multiscan)
        XCTAssertEqual(TVBezel.family(for: "com.retromac.microsoft.windows30"), .micro)
        XCTAssertEqual(TVBezel.family(for: "com.retromac.apple.tiger"), .aqua)
        XCTAssertEqual(TVBezel.family(for: "com.example.mine"), .livingRoom)
        XCTAssertEqual(TVBezel.family(for: nil), .livingRoom)
    }

    func testFrontsMatchTheIndex() {
        XCTAssertEqual(TVBezel.front(.compact, .portrait), .init(size: CGSize(width: 2000, height: 2320),
                                                                 opening: CGRect(x: 216, y: 216, width: 1568, height: 1176), radius: 80))
        XCTAssertEqual(TVBezel.front(.pocket, .landscape).opening, CGRect(x: 98, y: 82, width: 1804, height: 1354))
        for f in TVBezel.Family.allCases {
            for o in [TVBezel.Orientation.portrait, .landscape] {
                let b = TVBezel.front(f, o)
                XCTAssertTrue(CGRect(origin: .zero, size: b.size).contains(b.opening), "\(f) \(o)")
            }
        }
    }

    func testTheViewSwitchesWithHysteresis() {
        XCTAssertEqual(TVBezel.orientation(for: CGSize(width: 1180, height: 820), current: .portrait, family: .multiscan), .landscape)
        XCTAssertEqual(TVBezel.orientation(for: CGSize(width: 390, height: 760), current: .landscape, family: .multiscan), .portrait)
        XCTAssertEqual(TVBezel.orientation(for: CGSize(width: 1000, height: 1000), current: .portrait, family: .compact), .portrait)
        XCTAssertEqual(TVBezel.orientation(for: CGSize(width: 1000, height: 1000), current: .landscape, family: .compact), .landscape)
        // First start on a square area: the view with the larger picture, the short front for Compact.
        XCTAssertEqual(TVBezel.orientation(for: CGSize(width: 1000, height: 1000), current: nil, family: .compact), .landscape)
    }

    func testMediaKeepsItsShape() {
        let opening = CGRect(x: 0, y: 0, width: 400, height: 300)
        XCTAssertEqual(TVBezel.fit(aspect: 16.0 / 9, in: opening), CGRect(x: 0, y: 37.5, width: 400, height: 225))
        XCTAssertEqual(TVBezel.fit(aspect: 4.0 / 3, in: CGRect(x: 0, y: 0, width: 1600, height: 900)), CGRect(x: 200, y: 0, width: 1200, height: 900))
        XCTAssertEqual(TVBezel.fit(aspect: 4.0 / 3, in: opening), opening)
    }
}
