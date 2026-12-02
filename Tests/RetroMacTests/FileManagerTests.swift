import XCTest
@testable import RetroMac

/// Windows 3.1's File Manager: DOS names on the floppy, the tree, the drive bar.
final class FileManagerTests: XCTestCase {
    func testDOSNames() {
        XCTAssertEqual(FAT12.dosName("readme.txt", taken: []), "README.TXT", "8.3 only changes case")
        XCTAssertEqual(FAT12.dosName("README.TXT", taken: ["README.TXT"]), "README.TXT", "and still replaces its namesake")
        XCTAssertEqual(FAT12.dosName("Urlaub am Meer.jpg", taken: []), "URLAUBAM.JPG")
        XCTAssertEqual(FAT12.dosName("Urlaub am Meer 2.jpg", taken: ["URLAUBAM.JPG"]), "URLAUBA1.JPG")
        XCTAssertEqual(FAT12.dosName("archive.tar.gz", taken: []), "ARCHIVET.GZ")
        XCTAssertEqual(FAT12.dosName("Präsentation.key", taken: []), "PRSENTAT.KEY")
        XCTAssertEqual(FAT12.dosName("...", taken: []), "FILE")
        let nodes = FAT12.dosNodes([.folder("My Photos", [.file("Beach day.jpg", 1), .file("Beach night.jpg", 1)])], taken: [])
        XCTAssertEqual(nodes, [.folder("MYPHOTOS", [.file("BEACHDAY.JPG", 1), .file("BEACHNIG.JPG", 1)])])
        XCTAssertEqual(FAT12.usage(nodes).entries, 2, "8.3 names need no long entries")
    }

    func testCopyOntoTheFloppyTakesDOSNames() throws {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fm-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }
        let disk = try FloppyLibrary.create(label: "DOS")
        FloppyDrive.shared.insert(disk)
        let src = tmp.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: src.appendingPathComponent("My Photos"), withIntermediateDirectories: true)
        try Data(count: 3).write(to: src.appendingPathComponent("Urlaub am Meer.jpg"))
        try Data(count: 3).write(to: src.appendingPathComponent("My Photos/Beach day.jpg"))
        try Data(count: 3).write(to: src.appendingPathComponent("note.txt"))
        let sources = ["Urlaub am Meer.jpg", "My Photos", "note.txt"].map { src.appendingPathComponent($0) }

        let renames = FloppyDrive.shared.renames(sources, into: disk.files)
        XCTAssertEqual(renames.map(\.to), ["URLAUBAM.JPG", "MYPHOTOS"], "note.txt only changes case and isn't listed")

        // What the copy does afterwards, on copies made by hand here.
        for u in sources { try FileManager.default.copyItem(at: u, to: disk.files.appendingPathComponent(u.lastPathComponent)) }
        for u in sources { FloppyDrive.makeDOSNames(disk.files.appendingPathComponent(u.lastPathComponent)) }
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: disk.files.path))
        XCTAssertEqual(names, ["URLAUBAM.JPG", "MYPHOTOS", "NOTE.TXT"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disk.files.appendingPathComponent("MYPHOTOS").path), ["BEACHDAY.JPG"])
    }

    func testTreeOpensTheWayDown() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fmtree-\(UUID())")
        defer { try? FileManager.default.removeItem(at: tmp) }
        for p in ["a/x", "a/y", "b"] { try FileManager.default.createDirectory(at: tmp.appendingPathComponent(p), withIntermediateDirectories: true) }
        try Data().write(to: tmp.appendingPathComponent("a/file.txt"))
        let rows = ExplorerListing.tree(for: tmp.appendingPathComponent("a/y"), root: tmp)
        XCTAssertEqual(rows.dropFirst().map { $0["name"] as? String }, ["a", "x", "y", "b"])
        XCTAssertEqual(rows.dropFirst().map { $0["depth"] as? Int }, [1, 2, 2, 1])
        XCTAssertEqual(rows.dropFirst().map { $0["open"] as? Bool }, [true, false, true, false])
        XCTAssertEqual(rows.compactMap { ($0["cur"] as? Bool) == true ? $0["name"] as? String : nil }, ["y"])
    }

    func testDriveBarAndThemeRouting() {
        let drives = ExplorerListing.fileManagerDrives()
        XCTAssertEqual(drives.first { ($0["path"] as? String) == "/" }?["letter"] as? String, "c")
        XCTAssertEqual(FloppyDrive.driveLetter(forThemeID: "com.retromac.microsoft.windows31"), "A")
        let page = ExplorerListing.fileManagerPage(URL(fileURLWithPath: "/"))
        XCTAssertEqual(page["drive"] as? String, "c")
        XCTAssertTrue((page["space"] as? String)?.hasPrefix("C: ") == true)
        XCTAssertTrue((page["space"] as? String)?.hasSuffix("KB total") == true)
    }
}
