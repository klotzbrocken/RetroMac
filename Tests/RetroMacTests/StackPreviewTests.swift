import XCTest
@testable import RetroMac

/// Audit 46: a stack preview that failed or fell out of the cache is asked for again, and folders
/// the dock no longer piles let go of their watchers.
final class StackPreviewTests: XCTestCase {
    func testAPreviewIsAskedForAgainExceptWhileRunningOrJustFailed() {
        XCTAssertTrue(StackPreview.mayRequest(inFlight: false, failedAt: nil, now: 100))
        XCTAssertFalse(StackPreview.mayRequest(inFlight: true, failedAt: nil, now: 100))
        XCTAssertFalse(StackPreview.mayRequest(inFlight: false, failedAt: 90, now: 100))
        XCTAssertTrue(StackPreview.mayRequest(inFlight: false, failedAt: 30, now: 100))
    }

    func testFoldersNoLongerPiledStopBeingWatched() throws {
        let fm = FileManager.default
        let folders = (0..<20).map { _ in fm.temporaryDirectory.appendingPathComponent("stack-\(UUID().uuidString)") }
        defer { folders.forEach { try? fm.removeItem(at: $0) } }
        for f in folders { try fm.createDirectory(at: f, withIntermediateDirectories: true); _ = StackPreview.shared.icon(for: f.path, size: 32) }
        XCTAssertTrue(StackPreview.shared.watchedFolders.isSuperset(of: folders.map { $0.path }))
        StackPreview.shared.keep(only: [folders[0].path])
        XCTAssertTrue(StackPreview.shared.watchedFolders.isDisjoint(with: folders.dropFirst().map { $0.path }))
        XCTAssertTrue(StackPreview.shared.watchedFolders.contains(folders[0].path))
        StackPreview.shared.keep(only: [])
    }
}
