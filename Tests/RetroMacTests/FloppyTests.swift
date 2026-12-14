import XCTest
@testable import RetroMac

final class FloppyTests: XCTestCase {
    override func setUp() { FloppyPace.enabled = false }
    override func tearDown() { FloppyPace.enabled = true }
    private func e(_ name: String, _ size: Int64) -> FAT12.Node { .file(name, size) }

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

    /// A folder is a file of entries itself: one root entry, and at least one cluster of its own
    /// for ".", ".." and one entry per name; what is inside never touches the root's 224.
    func testFoldersTakeClustersNotRootEntries() {
        XCTAssertEqual(FAT12.usage([.folder("DOCS", [])]), FAT12.Usage(clusters: 1, entries: 2))
        let fifteen = (0..<15).map { e("F\($0).TXT", 0) }
        XCTAssertEqual(FAT12.clusters(.folder("DOCS", fifteen)), 2)            // 17 entries × 32 bytes = 544
        let many = (0..<500).map { e("F\($0).TXT", 0) }
        let root = (0..<222).map { e(String(format: "R%03d.TXT", $0), 0) }
        XCTAssertEqual(FAT12.check(existing: root, adding: [.folder("MANY", many)]), .ok)   // 224th root entry
        XCTAssertEqual(FAT12.check(existing: root + [e("X.TXT", 0)], adding: [.folder("MANY", many)]), .directoryFull(name: "MANY"))
    }

    func testCopyIntoAFolderOnTheDisk() {
        let tree: [FAT12.Node] = [.folder("DOCS", [e("A.TXT", 1000)])]
        XCTAssertEqual(FAT12.check(existing: tree, adding: [e("B.TXT", 1000)], at: ["docs"]), .ok)   // FAT ignores case
        XCTAssertEqual(FAT12.check(existing: tree, adding: [e("B.TXT", FAT12.capacity)], at: ["DOCS"]), .notEnoughSpace(name: "B.TXT"))
        XCTAssertEqual(FAT12.check(existing: tree, adding: [e("B.TXT", 1)], at: ["NOPE"]), .unsupported(name: "B.TXT"))
        let inserted = FAT12.inserting([e("A.TXT", 5)], at: ["DOCS"], into: tree)
        XCTAssertEqual(inserted, [.folder("DOCS", [e("A.TXT", 5)])], "same name replaced")
        XCTAssertEqual(FAT12.removing(["DOCS", "A.TXT"], from: tree), [.folder("DOCS", [])])
    }

    /// Moving within the disk frees the old place first; a longer name can overflow a full root.
    func testMoveAndRenameOnTheDisk() throws {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }
        let disk = try FloppyLibrary.create(label: "Tree")
        let docs = disk.files.appendingPathComponent("DOCS")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        let big = disk.files.appendingPathComponent("BIG.BIN")
        try Data(count: Int(FAT12.capacity) - 4 * 512).write(to: big)
        FloppyDrive.shared.insert(disk)

        XCTAssertEqual(disk.contents().count, 2)
        XCTAssertEqual(FloppyDrive.shared.check([big], into: docs, moving: false), .notEnoughSpace(name: "BIG.BIN"), "a copy needs room twice")
        XCTAssertEqual(FloppyDrive.shared.check([big], into: docs, moving: true), .ok, "a move does not")
        XCTAssertEqual(FloppyDrive.shared.check(newFolder: "New Folder", in: docs), .ok)

        for i in 0..<221 { try Data().write(to: disk.files.appendingPathComponent(String(format: "R%03d.TXT", i))) }
        XCTAssertEqual(disk.usage.entries, 224)
        XCTAssertEqual(FloppyDrive.shared.check(rename: disk.files.appendingPathComponent("R000.TXT"), to: "R001X.TXT"), .ok)
        XCTAssertEqual(FloppyDrive.shared.check(rename: disk.files.appendingPathComponent("R000.TXT"), to: "A rather long name.txt"),
                       .directoryFull(name: "A rather long name.txt"))

        let link = tmp.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: big)
        XCTAssertNil(FAT12.node(link))
        XCTAssertEqual(FloppyDrive.shared.check([link], into: docs), .unsupported(name: "link"))
    }

    /// Drive A's GEM window opens a folder in place, the path in its title; the close box goes back up.
    func testGEMDriveWindowWalksFolders() throws {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }
        let disk = try FloppyLibrary.create(label: "Walk")
        let docs = disk.files.appendingPathComponent("DOCS")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try Data(count: 10).write(to: docs.appendingPathComponent("NOTE.TXT"))
        try Data().write(to: disk.files.appendingPathComponent("A.TXT"))
        FloppyDrive.shared.insert(disk)

        let view = GEMFolderView(frame: NSRect(origin: .zero, size: GEMView.points(NSSize(width: 400, height: 260))))
        view.reload()
        XCTAssertEqual(view.files.map(\.lastPathComponent), ["DOCS", "A.TXT"], "folders first")
        XCTAssertEqual(view.title, "A:\\*.*")
        view.enter(docs)
        XCTAssertEqual(view.title, "A:\\DOCS\\*.*")
        XCTAssertEqual(view.info, "10 bytes used in 1 item.")
        view.up()
        XCTAssertNil(view.folder)
        XCTAssertEqual(view.files.count, 2)
    }

    /// TOS's New Folder name: GEMDOS characters, eight and three, shown in "________.___".
    func testGEMFolderNameField() {
        XCTAssertEqual(GEMDialogView.template(""), "________.___")
        XCTAssertEqual(GEMDialogView.template("DOCS.TXT"), "DOCS____.TXT")
        XCTAssertTrue(GEMDialogView.accepts("A", after: "ABCDEFG"))
        XCTAssertFalse(GEMDialogView.accepts("A", after: "ABCDEFGH"), "eight before the dot")
        XCTAssertTrue(GEMDialogView.accepts(".", after: "ABCDEFGH"))
        XCTAssertFalse(GEMDialogView.accepts(".", after: ""))
        XCTAssertFalse(GEMDialogView.accepts(".", after: "A.B"))
        XCTAssertFalse(GEMDialogView.accepts("X", after: "A.BCD"), "three after it")
        XCTAssertFalse(GEMDialogView.accepts(" ", after: "A"))
    }

    /// The SuperDrive Macs: the disk sits on the desktop, no drive letter; the Finder's "additional K".
    func testMacDesktopsAndOverrun() throws {
        XCTAssertTrue(FloppyDrive.macThemeIDs.contains("com.retromac.apple.system6"))
        XCTAssertTrue(FloppyDrive.macThemeIDs.contains("com.retromac.apple.system7-authentic"))
        XCTAssertNil(FloppyDrive.driveLetter(forThemeID: "com.retromac.apple.system6"))
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        defer { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) }
        let disk = try FloppyLibrary.create(label: "Mac")
        FloppyDrive.shared.insert(disk)
        let big = tmp.appendingPathComponent("BIG.BIN")
        try Data(count: Int(FAT12.capacity) + 7 * 1024).write(to: big)
        XCTAssertEqual(FloppyDrive.shared.overrun([big], into: disk.files), 7 * 1024)
        XCTAssertEqual(FloppyDrive.shared.overrun([tmp.appendingPathComponent("nothing")], into: disk.files), 0)
    }

    // MARK: Audit 24

    private func scratchLibrary() -> (URL, () -> Void) {
        let old = FloppyLibrary.root
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("floppies-\(UUID())")
        FloppyLibrary.root = tmp
        return (tmp, { FloppyDrive.shared.eject(); FloppyLibrary.root = old; try? FileManager.default.removeItem(at: tmp) })
    }

    /// P2.1: a duplicate in its own folder is a new file, not its namesake replaced.
    func testADuplicateInPlaceNeedsRoomOfItsOwn() throws {
        let (_, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "Full")
        let big = disk.files.appendingPathComponent("BIG.BIN")
        try Data(count: Int(FAT12.capacity) / 2 + 512).write(to: big)
        FloppyDrive.shared.insert(disk)
        XCTAssertEqual(FloppyDrive.shared.check([big], into: disk.files), .notEnoughSpace(name: "BIG copy.BIN"))
    }

    /// P2.1, P2.2: a running copy holds its room, the disk can't be deleted under it, and a disk
    /// put in meanwhile goes in once the copy is done.
    func testARunningCopyHoldsItsRoomAndTheDisk() throws {
        let (tmp, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "Busy"), other = try FloppyLibrary.create(label: "Next")
        FloppyDrive.shared.insert(disk)
        let a = tmp.appendingPathComponent("A.BIN"), b = tmp.appendingPathComponent("B.BIN")
        try Data(count: Int(FAT12.capacity) * 2 / 3).write(to: a)
        try Data(count: Int(FAT12.capacity) / 2).write(to: b)
        XCTAssertEqual(FloppyDrive.shared.check([b], into: disk.files), .ok, "fits on its own")

        let done = expectation(description: "copied")
        FloppyDrive.shared.write([a], into: disk.files) { o in XCTAssertNil(o.failure); done.fulfill() }
        XCTAssertTrue(FloppyDrive.shared.isWriting)
        XCTAssertEqual(FloppyDrive.shared.check([b], into: disk.files), .notEnoughSpace(name: "B.BIN"), "the first copy's room is taken")
        XCTAssertThrowsError(try FloppyLibrary.delete(disk))
        FloppyDrive.shared.insert(other)
        XCTAssertEqual(FloppyDrive.shared.inserted?.id, disk.id, "the new disk waits for the copy")
        wait(for: [done], timeout: 10)
        XCTAssertFalse(FloppyDrive.shared.isWriting)
        XCTAssertEqual(FloppyDrive.shared.inserted?.id, other.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: disk.files.appendingPathComponent("A.BIN").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disk.folder.path).filter { $0.hasPrefix(".snapshot") }, [])
    }

    /// P2.4: a write that stops half-way is put back to the disk as it was.
    func testSnapshotPutsTheDiskBack() throws {
        let (_, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "Whole")
        try Data("one".utf8).write(to: disk.files.appendingPathComponent("ONE.TXT"))
        let snap = try FloppyDrive.snapshot(disk)
        try Data("half".utf8).write(to: disk.files.appendingPathComponent("TWO.TXT"))
        try Data("changed".utf8).write(to: disk.files.appendingPathComponent("ONE.TXT"))
        try FloppyDrive.restore(disk, from: snap)
        XCTAssertEqual(disk.contents(), [.file("ONE.TXT", 3)])
        XCTAssertFalse(FileManager.default.fileExists(atPath: snap.path))
    }

    /// A snapshot that couldn't be put back after a failed write is put back before the next one.
    func testALeftSnapshotIsPutBackBeforeTheNextWrite() throws {
        let (_, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "Left")
        try Data("one".utf8).write(to: disk.files.appendingPathComponent("ONE.TXT"))
        _ = try FloppyDrive.snapshot(disk)
        try Data("half".utf8).write(to: disk.files.appendingPathComponent("TWO.TXT"))
        try FloppyDrive.restoreLeftover(disk)
        XCTAssertEqual(disk.contents(), [.file("ONE.TXT", 3)])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disk.folder.path).filter { $0.hasPrefix(".snapshot") }, [])
        XCTAssertNoThrow(try FloppyDrive.restoreLeftover(disk), "nothing left, nothing to do")
    }

    /// Audit 68 P1-02: a write's snapshot that can't be removed after success never takes the disk
    /// back to before it; several kept states block writing and stay; an unlistable disk is an error.
    func testASucceededWritesSnapshotIsNeverPutBack() throws {
        let (tmp, cleanup) = scratchLibrary()
        let fm = FileManager.default
        defer {   // the read-only folders below would stop the cleanup
            for case let u as URL in fm.enumerator(at: tmp, includingPropertiesForKeys: nil) ?? FileManager.DirectoryEnumerator() {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
            }
            cleanup()
        }
        let disk = try FloppyLibrary.create(label: "Kept")
        let locked = disk.files.appendingPathComponent("LOCKED")
        try fm.createDirectory(at: locked, withIntermediateDirectories: false)
        try Data("a".utf8).write(to: locked.appendingPathComponent("A.TXT"))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)   // its copy in the snapshot can't be emptied
        FloppyDrive.shared.insert(disk)
        let b = tmp.appendingPathComponent("B.TXT"); try Data("b".utf8).write(to: b)
        let done = expectation(description: "written")
        FloppyDrive.shared.write([b], into: disk.files) { o in XCTAssertNil(o.failure); done.fulfill() }
        wait(for: [done], timeout: 10)
        try FloppyDrive.restoreLeftover(disk)
        XCTAssertTrue(fm.fileExists(atPath: disk.files.appendingPathComponent("B.TXT").path), "the confirmed write stays")

        for _ in 0..<2 { try fm.createDirectory(at: disk.folder.appendingPathComponent(".snapshot-\(UUID())"), withIntermediateDirectories: false) }
        XCTAssertThrowsError(try FloppyDrive.restoreLeftover(disk))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: disk.folder.path).filter { $0.hasPrefix(".snapshot-") }.count, 2, "both kept")
        XCTAssertTrue(fm.fileExists(atPath: disk.files.appendingPathComponent("B.TXT").path))
    }

    /// Audit 68 P2-01: the write is recorded for undo after the drive's last word, with its 8.3 names.
    func testUndoOfADOSWriteKnowsTheShortName() throws {
        let (tmp, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "DOS")
        FloppyDrive.shared.insert(disk)
        let long = tmp.appendingPathComponent("Long name.text"); try Data("x".utf8).write(to: long)
        let done = expectation(description: "written")
        FloppyDrive.shared.write([long], into: disk.files, dos: true) { o in XCTAssertNil(o.failure); done.fulfill() }
        wait(for: [done], timeout: 10)
        guard case .created(let u, _)? = FileOps.shared.undoActions.last?.changes.first else { return XCTFail("not recorded") }
        XCTAssertNotEqual(u.lastPathComponent, "Long name.text")
        XCTAssertTrue(FileManager.default.fileExists(atPath: u.path), u.path)
    }

    /// An empty drive searches first and says so once, however often it was asked meanwhile.
    func testAnEmptyDriveAnswersAfterItsSearch() {
        let was = FloppySound.emptySearch; FloppySound.emptySearch = 0.2; defer { FloppySound.emptySearch = was }
        var answers = 0
        let done = expectation(description: "answered")
        let start = Date()
        FloppySound.shared.searchEmpty(FloppySound.hourglass) { answers += 1; done.fulfill() }
        FloppySound.shared.searchEmpty(FloppySound.hourglass) { answers += 1 }
        wait(for: [done], timeout: 2)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.2)
        XCTAssertEqual(answers, 1)
        XCTAssertEqual(FloppySound.hourglass.count, 2)
    }

    /// Lastenheft 25: the four passed recordings ship under the names FloppySound asks for.
    func testTheDriveSoundsShip() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Crashes")
        let lengths: [FloppySound.Clip: Double] = [.insert: 0.602, .access: 1.380, .ejectManual: 0.270, .ejectMac: 1.300]
        for (clip, seconds) in lengths {
            let sound = try XCTUnwrap(NSSound(contentsOf: dir.appendingPathComponent("\(clip.rawValue).wav"), byReference: true), clip.rawValue)
            XCTAssertEqual(sound.duration, seconds, accuracy: 0.01, clip.rawValue)
        }
    }

    /// Nachaudit 27: writes to one disk run one after another, so each can be put back alone.
    func testWritesToTheDiskRunInTurn() throws {
        let (tmp, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "Turns")
        FloppyDrive.shared.insert(disk)
        let a = tmp.appendingPathComponent("A.TXT"), b = tmp.appendingPathComponent("B.TXT")
        try Data("a".utf8).write(to: a); try Data("b".utf8).write(to: b)
        var order: [String] = []
        let both = expectation(description: "both"); both.expectedFulfillmentCount = 2
        FloppyDrive.shared.write([a], into: disk.files) { _ in order.append("A"); both.fulfill() }
        FloppyDrive.shared.write([b], into: disk.files) { _ in order.append("B"); both.fulfill() }
        wait(for: [both], timeout: 10)
        XCTAssertEqual(order, ["A", "B"])
        XCTAssertFalse(FloppyDrive.shared.isWriting)
        XCTAssertEqual(Set(disk.contents().map(\.name)), ["A.TXT", "B.TXT"])
    }

    /// Nachaudit 27 P1.2: a second export over the first is a whole, unpackable ZIP of the new state.
    func testExportOverAnOlderZIPUnpacks() throws {
        let (tmp, cleanup) = scratchLibrary(); defer { cleanup() }
        let disk = try FloppyLibrary.create(label: "Zip")
        try Data("one".utf8).write(to: disk.files.appendingPathComponent("ONE.TXT"))
        let zip = tmp.appendingPathComponent("disk.zip")
        try FloppyLibrary.exportZIP(disk, to: zip)
        try Data("two".utf8).write(to: disk.files.appendingPathComponent("TWO.TXT"))
        try FloppyLibrary.exportZIP(disk, to: zip)
        let out = tmp.appendingPathComponent("out")
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", zip.path, out.path]
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let found = FileManager.default.enumerator(atPath: out.path)?.compactMap { ($0 as? String).map { ($0 as NSString).lastPathComponent } } ?? []
        XCTAssertTrue(found.contains("ONE.TXT") && found.contains("TWO.TXT"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: tmp.path).filter { $0.contains(".tmp-") }, [])
    }
}
