import XCTest
@testable import RetroMac

/// The ROM library in a folder of its own.
final class ROMLibraryTests: XCTestCase {
    private var dir: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        dir = fm.temporaryDirectory.appendingPathComponent("rm-roms-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: dir) }

    /// Audit 68 P1-03: a file kept by "Remove (keep file)" survives a new import of that name,
    /// whether the copy fails, brings the same bytes or different ones.
    func testReimportNeverDeletesAKeptFile() throws {
        let library = ROMLibrary(retroMacDir: dir.appendingPathComponent("RetroMac"))
        let source = dir.appendingPathComponent("test.nes")
        try Data("kept".utf8).write(to: source)
        let first = try XCTUnwrap(library.addROM(from: source, system: .nes))
        library.removeROM(id: first.id, deleteFile: false)
        let kept = URL(fileURLWithPath: first.path)

        try fm.removeItem(at: source)   // gone before the copy
        XCTAssertNil(library.addROM(from: source, system: .nes))
        XCTAssertEqual(try Data(contentsOf: kept), Data("kept".utf8))

        try Data("kept".utf8).write(to: source)   // the same bytes: the kept file is taken up again
        let same = try XCTUnwrap(library.addROM(from: source, system: .nes))
        XCTAssertEqual(same.path, kept.path)
        library.removeROM(id: same.id, deleteFile: false)

        try Data("other".utf8).write(to: source)   // other bytes: a name of its own
        let other = try XCTUnwrap(library.addROM(from: source, system: .nes))
        XCTAssertNotEqual(other.path, kept.path)
        XCTAssertEqual(try Data(contentsOf: kept), Data("kept".utf8))
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: other.path)), Data("other".utf8))
    }
}
