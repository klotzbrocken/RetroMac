import XCTest
import ApplicationServices
@testable import RetroMac

/// Audit 45 point 2: a click on an app's dock tile brings back only the window minimized last,
/// and nothing while one of its windows is still open.
final class DockClickRestoreTests: XCTestCase {
    private func window(_ id: Int32, minimized: Bool) -> MinimizedWindowTracker.Entry {
        .init(pid: id, bundleID: "com.example.app", title: "W\(id)", window: AXUIElementCreateApplication(id), isMinimized: minimized)
    }

    func testAnOpenWindowKeepsTheMinimizedOnesInTheDock() {
        let a = window(9001, minimized: false), b = window(9002, minimized: true), c = window(9003, minimized: true)
        XCTAssertNil(MinimizedWindowTracker.windowToRestore([a, b, c], minimizedAt: [:]))
    }

    func testOnlyTheLastMinimizedComesBack() {
        let b = window(9002, minimized: true), c = window(9003, minimized: true)
        let now = Date()
        let at: [MinimizedWindowTracker.WindowKey: Date] = [.init(window: b.window): now, .init(window: c.window): now.addingTimeInterval(-5)]
        XCTAssertEqual(MinimizedWindowTracker.windowToRestore([b, c], minimizedAt: at)?.pid, 9002, "B went to the dock after C")
        XCTAssertEqual(MinimizedWindowTracker.windowToRestore([b, c], minimizedAt: [:])?.pid, 9003, "no times known: the last in the list")
        XCTAssertNil(MinimizedWindowTracker.windowToRestore([], minimizedAt: [:]))
    }
}
