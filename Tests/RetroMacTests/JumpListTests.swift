import XCTest
@testable import RetroMac

/// Windows 7's jump list (Lastenheft 38, W03): Frequent from macOS's per-app recent documents,
/// and the groups laid out as 7-Sprungliste.png.
final class JumpListTests: XCTestCase {
    func testFrequentReadsTheAppsRecentDocumentsAndDropsMissingOnes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("JumpListTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let kept = dir.appendingPathComponent("Brief.txt"), gone = dir.appendingPathComponent("Alt.txt")
        try "a".write(to: kept, atomically: true, encoding: .utf8)
        try "b".write(to: gone, atomically: true, encoding: .utf8)
        let items = try [gone, kept].map { ["Bookmark": try $0.bookmarkData()] }
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.encode(["items": items] as NSDictionary, forKey: "root")
        archiver.finishEncoding()
        try archiver.encodedData.write(to: dir.appendingPathComponent("com.example.editor.sfl4"))
        try FileManager.default.removeItem(at: gone)

        let docs = JumpList.recentDocuments(bundleID: "com.example.Editor", folder: dir.path)
        XCTAssertEqual(docs.count, 1, "a document that is gone is left out")
        XCTAssertTrue(docs[0].path.hasSuffix("/Brief.txt"))
        XCTAssertTrue(JumpList.recentDocuments(bundleID: "com.example.none", folder: dir.path).isEmpty)
    }

    func testGroupsHeadingsAndFoot() {
        let item = { (t: String) in JumpList.Row(kind: .item, title: t, action: {}) }
        let full = JumpList.rows(frequent: [item("Brief")], tasks: [item("New Tab"), item("New Window")],
                                 app: item("Firefox"), pin: item("Unpin"), close: item("Close window"))
        XCTAssertEqual(full.map(\.kind), [.header, .item, .gap, .header, .item, .item, .separator, .item, .item, .item])
        XCTAssertEqual(full.filter { $0.kind == .header }.map(\.title), ["Frequent", "Tasks"])
        // No history and no tasks: only the foot, without a line above it.
        let bare = JumpList.rows(frequent: [], tasks: [], app: item("Firefox"), pin: item("Pin"), close: nil)
        XCTAssertEqual(bare.map(\.kind), [.item, .item])
    }

    func testTheTasksAreTheShortcutsForSomethingNew() {
        XCTAssertEqual(JumpList.taskKeys.map { ($0.shift ? "⇧" : "") + "⌘" + $0.char }, ["⌘T", "⌘N", "⇧⌘N"])
    }
}
