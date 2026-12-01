import XCTest
@testable import RetroMac

/// Win9x to XP: the TV icon opens the Explorer on one .asx per channel.
final class TVFolderTests: XCTestCase {
    func testChannelsBecomeFilesThatLeadBackToTheirBookmark() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = TVBookmark(name: "Tagesschau 24", url: "https://example.com/a.m3u8?x=1&y=2")
        let b = TVBookmark(name: "A/B", url: "https://example.com/b")
        TVFolder.sync([a, b, TVBookmark(name: "A/B", url: "https://example.com/c")], into: dir)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(files, ["A-B (2).asx", "A-B.asx", "Tagesschau 24.asx"])
        XCTAssertEqual(TVFolder.bookmarkID(of: dir.appendingPathComponent("Tagesschau 24.asx"), in: dir), a.id.uuidString)
        XCTAssertTrue(try String(contentsOf: dir.appendingPathComponent("Tagesschau 24.asx"), encoding: .utf8).contains("x=1&amp;y=2"))
        TVFolder.sync([a], into: dir)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["Tagesschau 24.asx"], "a deleted channel's file goes")
        XCTAssertNil(TVFolder.bookmarkID(of: URL(fileURLWithPath: "/tmp/elsewhere.asx"), in: dir))
        XCTAssertEqual(ExplorerListing.kind(nil, ext: "asx"), "video")
    }
}
