import XCTest
@testable import RetroMac

final class FloppyTests: XCTestCase {
    private func e(_ name: String, _ size: Int64) -> FAT12.Entry { FAT12.Entry(name: name, size: size) }

    func testGeometry() {
        XCTAssertEqual(FAT12.capacity, 1_457_664)
        XCTAssertEqual(FAT12.clusters(for: 0), 0)
        XCTAssertEqual(FAT12.clusters(for: 512), 1)
        XCTAssertEqual(FAT12.clusters(for: 513), 2)
    }

    func testExactCapacityFitsAndOneByteMoreDoesNot() {
        XCTAssertEqual(FAT12.check(existing: [], adding: [e("BIG.BIN", 1_457_664)]), .ok)
        XCTAssertEqual(FAT12.check(existing: [], adding: [e("BIG.BIN", 1_457_665)]), .notEnoughSpace(name: "BIG.BIN"))
    }

    /// "Full" and "does not fit" are two cases: a refused file leaves room for a smaller one.
    func testRefusedFileLeavesRoomForASmallerOne() {
        let existing = [e("A.BIN", FAT12.capacity - 120 * 1024)]
        XCTAssertEqual(FAT12.check(existing: existing, adding: [e("B.BIN", 150 * 1024)]), .notEnoughSpace(name: "B.BIN"))
        XCTAssertEqual(FAT12.check(existing: existing, adding: [e("C.BIN", 80 * 1024)]), .ok)
    }

    func testSelectionIsAllOrNothing() {
        let half = FAT12.clusters / 2 * FAT12.clusterSize          // 1,423 clusters each, one left over
        XCTAssertEqual(FAT12.check(existing: [], adding: [e("ONE.BIN", half), e("TWO.BIN", half), e("THREE.BIN", 1)]), .ok)
        XCTAssertEqual(FAT12.check(existing: [], adding: [e("ONE.BIN", half), e("TWO.BIN", half), e("THREE.BIN", 513)]),
                       .notEnoughSpace(name: "THREE.BIN"))
    }

    func testReplacingGivesItsClustersBack() {
        let existing = [e("photo.jpg", FAT12.capacity)]
        XCTAssertEqual(FAT12.check(existing: existing, adding: [e("PHOTO.JPG", FAT12.capacity)]), .ok)
    }

    func testRootDirectoryHas224EntriesOneOfThemTheLabel() {
        let names = (0..<223).map { e(String(format: "F%03d.TXT", $0), 0) }
        XCTAssertEqual(FAT12.usage(names).entries, 224)
        XCTAssertEqual(FAT12.check(existing: names, adding: [e("LAST.TXT", 0)]), .directoryFull(name: "LAST.TXT"))
    }

    func testLongNamesNeedExtraEntries() {
        XCTAssertTrue(FAT12.isShortName("README.TXT"))
        XCTAssertFalse(FAT12.isShortName("readme.txt"))       // 95 keeps the case in a long entry
        XCTAssertFalse(FAT12.isShortName("LONGFILENAME.TXT"))
        XCTAssertEqual(FAT12.entries(for: "README.TXT"), 1)
        XCTAssertEqual(FAT12.entries(for: "Urlaub am Meer.jpg"), 3)   // 18 characters: two long entries
    }

    func testDisksAreKeptAndStaySeparate() throws {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }

        let a = try FloppyLibrary.create(label: "Für Maik")
        let b = try FloppyLibrary.create(label: "Backup")
        try Data(count: 513).write(to: a.files.appendingPathComponent("photo.jpg"))

        let disks = FloppyLibrary.all()
        XCTAssertEqual(disks.map(\.label), ["Backup", "Für Maik"])
        XCTAssertEqual(disks.first { $0.id == a.id }?.usage, FAT12.Usage(clusters: 2, entries: 3))   // label, long name, short name
        XCTAssertEqual(disks.first { $0.id == b.id }?.contents(), [])
        XCTAssertTrue(FloppyLibrary.isOnFloppy(a.files))
        XCTAssertFalse(FloppyLibrary.isOnFloppy(FileManager.default.homeDirectoryForCurrentUser))
    }

    func testDriveOnlyOnThemesWhoseComputerHadOne() {
        XCTAssertEqual(FloppyDrive.driveLetter(forThemeID: "com.retromac.microsoft.windows95"), "A")
        XCTAssertEqual(FloppyDrive.driveLetter(forThemeID: "com.retromac.atari.tos404"), "A")
        XCTAssertNil(FloppyDrive.driveLetter(forThemeID: "com.retromac.microsoft.windowsxp"))
        XCTAssertNil(FloppyDrive.driveLetter(forThemeID: nil))
    }

    /// A: is the disk in the drive; C:, D:… keep their places; an empty drive has no path.
    func testExplorerMapsTheDiskToA() throws {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }

        XCTAssertNil(ExplorerListing.fromWindows("A:\\"))
        let disk = try FloppyLibrary.create(label: "Test")
        FloppyDrive.shared.insert(disk)
        XCTAssertEqual(ExplorerListing.toWindows(disk.files), "A:\\")
        XCTAssertEqual(ExplorerListing.toWindows(disk.files.appendingPathComponent("photo.jpg")), "A:\\photo.jpg")
        XCTAssertEqual(ExplorerListing.fromWindows("a:\\")?.standardizedFileURL.path, disk.files.standardizedFileURL.path)
        XCTAssertEqual(ExplorerListing.title(disk.files), ExplorerListing.floppyName)
        XCTAssertEqual(ExplorerListing.role(disk.files), "floppy")
        XCTAssertEqual(ExplorerListing.toWindows(URL(fileURLWithPath: "/Users")), "C:\\Users")
        XCTAssertEqual(ExplorerListing.fromWindows("C:\\")?.path, "/")
        XCTAssertEqual(ExplorerListing.floppyItem()["freeBytes"] as? Int64, FAT12.capacity)

        FloppyDrive.shared.eject()
        XCTAssertEqual(ExplorerListing.floppyItem()["special"] as? String, "floppy")
        XCTAssertNil(ExplorerListing.fromWindows("A:\\"))
    }

    /// Drive A's GEM window scrolls once the files outgrow it, and only as far as they reach.
    func testGEMDriveWindowScrolls() throws {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }
        let disk = try FloppyLibrary.create(label: "Many")
        for i in 0..<40 { try Data().write(to: disk.files.appendingPathComponent("F\(i).TXT")) }
        FloppyDrive.shared.insert(disk)

        let view = GEMFolderView(frame: NSRect(origin: .zero, size: GEMView.points(NSSize(width: 400, height: 260))))
        view.reload()
        XCTAssertEqual(view.files.count, 40)
        XCTAssertGreaterThan(view.contentHeight, view.content.height)
        XCTAssertLessThan(view.vThumb.height, view.vTrack.height)
        XCTAssertEqual(view.vThumb.minY, view.vTrack.minY, "starts at the top")
        XCTAssertEqual(view.info, "0 bytes used in 40 items.")
    }
}
