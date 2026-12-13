import XCTest
@testable import RetroMac

/// A dock list a build cannot read is kept aside and read item by item, never written over.
final class DockListKeptTests: XCTestCase {
    func testUnreadableListIsKeptAndReadableItemsStay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("docklist-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("dock-apps.json")
        let text = #"{"version":2,"items":[{"bundleID":"com.apple.Safari","order":0},{"order":"new"}]}"#
        try Data(text.utf8).write(to: file)

        let user = AppManager.shared.useForTesting(file)
        defer { _ = AppManager.shared.useForTesting(user) }

        XCTAssertEqual(AppManager.shared.apps.map(\.bundleID), ["com.apple.Safari"])
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("unreadable") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(aside[0])), text)
    }
}
