import XCTest
@testable import RetroMac

/// Audit 45, point 4: a file held over an app's dock icon is offered only to an app that opens it.
final class DockFileDropTests: XCTestCase {
    func testOnlyAnAppThatOpensTheFileIsATarget() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("dock-drop-\(UUID().uuidString).txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let textEdit = try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit"))
        let calculator = try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.calculator"))
        XCTAssertTrue(DockView.app(textEdit, opens: file))
        XCTAssertFalse(DockView.app(calculator, opens: file))
    }
}
