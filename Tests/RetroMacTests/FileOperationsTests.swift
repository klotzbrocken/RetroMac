import XCTest
@testable import RetroMac

/// The file windows' operations (after retro98's FilesCore): nothing is ever written over, and
/// every change can be taken back. All in a temporary folder, with a Trash of its own.
final class FileOperationsTests: XCTestCase {
    private var root: URL!
    private var trash: URL!
    private var ops = FileOperations()
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("rm-fileops-\(UUID().uuidString)")
        trash = root.appendingPathComponent("Trash")
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
        let t = trash!
        ops.moveToTrash = { url in
            let target = t.appendingPathComponent(FileNames.available(url.lastPathComponent, isFolder: false,
                                                                      existing: FileOperations.names(in: t)))
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
    }
    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    private func file(_ path: String, _ text: String = "x") throws -> URL {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    private func folder(_ path: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    func testCopyNamesFollowTheFinder() {
        let u = URL(fileURLWithPath: "/x/photo.jpg")
        XCTAssertEqual(FileNames.copyName(for: u, isFolder: false, existing: []), "photo copy.jpg")
        XCTAssertEqual(FileNames.copyName(for: u, isFolder: false, existing: ["photo copy.jpg", "PHOTO COPY 2.JPG"]), "photo copy 3.jpg")
        XCTAssertEqual(FileNames.copyName(for: URL(fileURLWithPath: "/x/v1.2"), isFolder: true, existing: []), "v1.2 copy")
        XCTAssertEqual(FileNames.available("New Folder", isFolder: true, existing: ["new folder"]), "New Folder 2")
    }

    func testCopyIntoTheSameFolderMakesACopyAndUndoTrashesIt() throws {
        let a = try file("A/note.txt", "hello")
        let out = ops.transfer(.copy, [a], to: a.deletingLastPathComponent(), control: OperationControl(), resolve: { _ in .cancel }, progress: { _ in })
        XCTAssertNil(out.failure)
        let copy = root.appendingPathComponent("A/note copy.txt")
        XCTAssertEqual(text(copy), "hello")
        let undone = ops.revert(out.changes, control: OperationControl())
        XCTAssertNil(undone.failure)
        XCTAssertFalse(fm.fileExists(atPath: copy.path))
        XCTAssertEqual(text(a), "hello", "the original stays")
    }

    func testReplaceSendsTheOldItemToTheTrashAndUndoBringsItBack() throws {
        let src = try file("A/note.txt", "new")
        let old = try file("B/note.txt", "old")
        var asked = 0
        let out = ops.transfer(.copy, [src], to: old.deletingLastPathComponent(), control: OperationControl(),
                               resolve: { _ in asked += 1; return .replace }, progress: { _ in })
        XCTAssertNil(out.failure); XCTAssertEqual(asked, 1)
        XCTAssertEqual(text(old), "new")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: trash.path).count, 1, "the replaced item went to the Trash")
        _ = ops.revert(out.changes, control: OperationControl())
        XCTAssertEqual(text(old), "old", "undo puts the replaced item back")
    }

    func testSkipAndCancelLeaveTheExistingItem() throws {
        let src = try file("A/note.txt", "new")
        let old = try file("B/note.txt", "old")
        for choice in [ConflictChoice.skip, .cancel] {
            let out = ops.transfer(.copy, [src], to: old.deletingLastPathComponent(), control: OperationControl(), resolve: { _ in choice }, progress: { _ in })
            XCTAssertTrue(out.changes.isEmpty)
            XCTAssertEqual(text(old), "old")
        }
    }

    func testMoveIntoItselfIsRefused() throws {
        let f = try folder("F")
        let inner = try folder("F/Inner")
        let out = ops.transfer(.move, [f], to: inner, control: OperationControl(), resolve: { _ in .cancel }, progress: { _ in })
        XCTAssertEqual(out.failure, .intoItself(f))
        XCTAssertTrue(fm.fileExists(atPath: inner.path))
    }

    /// A folder dropped on a Dock stack of its own subfolder: a plain copyItem copied it into
    /// its own copy, level after level, until the path grew too long.
    func testCopyIntoItselfIsRefused() throws {
        let f = try folder("Documents")
        let inbox = try folder("Documents/Inbox")
        let out = ops.transfer(.copy, [f], to: inbox, control: OperationControl(), resolve: { _ in .cancel }, progress: { _ in })
        XCTAssertEqual(out.failure, .intoItself(f))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: inbox.path), [])
    }

    /// The game and ROM imports skip a file that is already where it would go, else removing
    /// the "old" one first erases the only copy. Another letter case is the same file here.
    func testTheSameFileIsRecognisedWhateverCaseSpellsIt() throws {
        let wad = try file("Games/doom.wad")
        XCTAssertTrue(FileOperations.sameFolder(wad, root.appendingPathComponent("Games/DOOM.WAD")))
        XCTAssertFalse(FileOperations.sameFolder(wad, try file("Games/doom2.wad")))
    }

    func testMoveRenameAndNewFolderAreUndoneInOrder() throws {
        let a = try file("A/doc.txt", "d")
        let b = try folder("B")
        let moved = ops.transfer(.move, [a], to: b, control: OperationControl(), resolve: { _ in .cancel }, progress: { _ in })
        let at = b.appendingPathComponent("doc.txt")
        XCTAssertEqual(moved.results, [at])
        let renamed = ops.rename(at, to: "Doc.txt")
        XCTAssertNil(renamed.failure, "a change of case alone works")
        let made = ops.newFolder(in: b, base: "New Folder")
        XCTAssertEqual(made.results.first?.lastPathComponent, "New Folder")
        for step in [made, renamed, moved] { XCTAssertNil(ops.revert(step.changes, control: OperationControl()).failure) }
        XCTAssertEqual(text(a), "d", "everything is back where it started")
        XCTAssertFalse(fm.fileExists(atPath: b.appendingPathComponent("New Folder").path))
    }

    func testTrashIsUndoable() throws {
        let a = try file("A/gone.txt", "g")
        let out = ops.trash([a], control: OperationControl(), progress: { _ in })
        XCTAssertFalse(fm.fileExists(atPath: a.path))
        _ = ops.revert(out.changes, control: OperationControl())
        XCTAssertEqual(text(a), "g")
    }

    /// Audit 46: a name taken by someone else while the copy ran keeps its bytes, the operation
    /// reports the conflict, and a failed move across volumes keeps its source.
    func testARivalThatTakesTheNameDuringTheCopyKeepsIt() throws {
        let source = try file("a/report.txt", "mine")
        let dest = try folder("b")
        let target = dest.appendingPathComponent("report.txt")
        for kind in [FileOperationKind.copy, .move] {
            ops.isSameVolume = { _, _ in false }
            ops.beforePublish = { try? "theirs".write(to: $0, atomically: false, encoding: .utf8) }
            let outcome = ops.transfer(kind, [source], to: dest, control: OperationControl(), resolve: { _ in .cancel }, progress: { _ in })
            guard case .alreadyExists(let u)? = outcome.failure else { return XCTFail("\(kind): \(String(describing: outcome.failure))") }
            XCTAssertEqual(u.lastPathComponent, "report.txt")
            XCTAssertEqual(text(target), "theirs")
            XCTAssertEqual(text(source), "mine")
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: dest.path), ["report.txt"])   // no staged copy left
            try fm.removeItem(at: target)
        }
    }

    // MARK: Lastenheft 51, A: a "Replace" holds for exactly one file

    private func transfer(_ kind: FileOperationKind, _ item: URL, to folder: URL, _ choice: @escaping (FileConflict) -> ConflictChoice = { _ in .replace }) -> OperationOutcome {
        ops.transfer(kind, [item], to: folder, control: OperationControl(), resolve: choice, progress: { _ in })
    }
    private func names(_ folder: URL) -> [String] { FileOperations.names(in: folder).sorted() }
    private func conflict(_ failure: OperationFailure?, _ file: StaticString = #filePath, _ line: UInt = #line) {
        if case .conflict? = failure { return }
        if case .alreadyExists? = failure { return }
        XCTFail("no conflict reported: \(String(describing: failure))", file: file, line: line)
    }
    /// Puts another file at `url`, with the first one kept under another name, as the Finder would.
    private func exchange(_ url: URL, _ text: String, keeping name: String) throws {
        try fm.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
        try text.write(to: url, atomically: false, encoding: .utf8)
    }

    /// A1: a third version takes the name once the old one is in the Trash.
    func testReplaceLeavesARivalThatCameAfterTheTrashAlone() throws {
        let toTrash = ops.moveToTrash
        for kind in [FileOperationKind.copy, .move] {
            let source = try file("\(kind)/A/Report.txt", "new"), target = try file("\(kind)/B/Report.txt", "old")
            var trashed: URL?
            ops.moveToTrash = { let t = try toTrash($0); trashed = t; try "third".write(to: $0, atomically: false, encoding: .utf8); return t }
            let out = transfer(kind, source, to: target.deletingLastPathComponent())
            conflict(out.failure)
            XCTAssertEqual(text(target), "third")
            XCTAssertEqual(text(source), "new", "the incoming file is back where it was")
            XCTAssertEqual(trashed.flatMap(text), "old")
            XCTAssertEqual(names(target.deletingLastPathComponent()), ["Report.txt"], "nothing hidden is left")
            XCTAssertEqual(out.changes.count, 1, "only the trip to the Trash happened")
            try fm.removeItem(at: target)
            XCTAssertNil(ops.revert(out.changes, control: OperationControl()).failure)
            XCTAssertEqual(text(target), "old")
        }
    }

    /// A1: the incoming file's own place is taken as well, so its new one is named and recorded.
    func testReplaceNamesWhereTheIncomingFileIsWhenItCantGoBack() throws {
        let source = try file("A/Report.txt", "new"), target = try file("B/Report.txt", "old")
        let toTrash = ops.moveToTrash
        ops.moveToTrash = {
            let t = try toTrash($0)
            for (url, text) in [($0, "third"), (source, "fourth")] { try text.write(to: url, atomically: false, encoding: .utf8) }
            return t
        }
        let out = transfer(.move, source, to: target.deletingLastPathComponent())
        let kept = root.appendingPathComponent("A/Report 2.txt")
        XCTAssertEqual([text(target), text(source), text(kept)], ["third", "fourth", "new"])
        XCTAssertTrue(out.failure?.message.contains(kept.path) == true, out.failure?.message ?? "")
        XCTAssertEqual(out.results, [kept])
    }

    /// A2: the item is exchanged after the question, then at the very moment it goes to the Trash.
    func testReplaceLeavesAnItemNobodyWasAskedAbout() throws {
        let toTrash = ops.moveToTrash
        for late in [false, true] {
            for kind in [FileOperationKind.copy, .move] {
                let source = try file("\(late)\(kind)/A/Report.txt", "new"), target = try file("\(late)\(kind)/B/Report.txt", "old")
                ops.moveToTrash = { if late { try self.exchange($0, "third", keeping: "Old.txt") }; return try toTrash($0) }
                let out = transfer(kind, source, to: target.deletingLastPathComponent()) { c in
                    if !late { try? self.exchange(c.existing, "third", keeping: "Old.txt") }
                    return .replace
                }
                conflict(out.failure)
                XCTAssertTrue(out.changes.isEmpty)
                XCTAssertEqual(text(target), "third"); XCTAssertEqual(text(source), "new")
                XCTAssertEqual(names(target.deletingLastPathComponent()), ["Old.txt", "Report.txt"])
                XCTAssertEqual(names(trash), [])
            }
        }
    }

    /// A3: the free name is taken just before the rename; a change of case alone still works.
    func testRenameNeverWritesOverARival() throws {
        let item = try file("A/one.txt", "mine")
        ops.beforePublish = { try? "theirs".write(to: $0, atomically: false, encoding: .utf8) }
        let out = ops.rename(item, to: "two.txt")
        conflict(out.failure)
        XCTAssertEqual(text(item), "mine"); XCTAssertEqual(text(root.appendingPathComponent("A/two.txt")), "theirs")
        ops.beforePublish = { _ in }
        let cased = ops.rename(item, to: "ONE.txt")
        XCTAssertNil(cased.failure)
        XCTAssertEqual(names(item.deletingLastPathComponent()), ["ONE.txt", "two.txt"])
        XCTAssertNil(ops.revert(cased.changes, control: OperationControl()).failure)
        XCTAssertEqual(names(item.deletingLastPathComponent()), ["one.txt", "two.txt"])
    }

    /// A4: replacing without a rival, undone, redone and undone; across volumes the source survives a rival.
    func testReplaceIsUndoneAndRedone() throws {
        for kind in [FileOperationKind.copy, .move] {
            let source = try file("\(kind)/A/n.txt", "new"), target = try file("\(kind)/B/n.txt", "old")
            let out = transfer(kind, source, to: target.deletingLastPathComponent())
            XCTAssertNil(out.failure); XCTAssertEqual(text(target), "new")
            let undone = ops.revert(out.changes, control: OperationControl())
            XCTAssertNil(undone.failure); XCTAssertEqual(text(target), "old"); XCTAssertEqual(text(source), "new")
            let redone = ops.revert(undone.changes, control: OperationControl())
            XCTAssertNil(redone.failure); XCTAssertEqual(text(target), "new")
            XCTAssertNil(ops.revert(redone.changes, control: OperationControl()).failure); XCTAssertEqual(text(target), "old")
        }
        ops.isSameVolume = { _, _ in false }
        let source = try file("A/far.txt", "new"), target = try file("B/far.txt", "old")
        let toTrash = ops.moveToTrash
        ops.moveToTrash = { let t = try toTrash($0); try "third".write(to: $0, atomically: false, encoding: .utf8); return t }
        conflict(transfer(.move, source, to: target.deletingLastPathComponent()).failure)
        XCTAssertEqual(text(source), "new"); XCTAssertEqual(text(target), "third")
    }

    /// A move across volumes removes the file it copied, never one that took its place meanwhile.
    func testAMoveAcrossVolumesLeavesAnExchangedSource() throws {
        let source = try file("A/far.txt", "mine"), dest = try folder("B")
        ops.isSameVolume = { _, _ in false }
        ops.beforePublish = { _ in try? self.exchange(source, "theirs", keeping: "mine.txt") }
        conflict(transfer(.move, source, to: dest).failure)
        XCTAssertEqual(text(source), "theirs"); XCTAssertEqual(text(dest.appendingPathComponent("far.txt")), "mine")
    }

    /// Audit 68 P1-01: a source written to while it was copied (same length, in place) or a folder
    /// that got a new file stays, with its newest data; the copy is kept and recorded for undo.
    func testAMoveAcrossVolumesKeepsASourceChangedDuringTheCopy() throws {
        ops.isSameVolume = { _, _ in false }
        let source = try file("A/far.txt", "old")
        ops.beforePublish = { _ in
            let handle = try? FileHandle(forWritingTo: source)
            try? handle?.write(contentsOf: Data("new".utf8)); try? handle?.close()
        }
        let out = transfer(.move, source, to: try folder("B"))
        conflict(out.failure)
        XCTAssertEqual(text(source), "new"); XCTAssertEqual(text(root.appendingPathComponent("B/far.txt")), "old")
        XCTAssertEqual(out.changes.count, 1)
        if case .created? = out.changes.first {} else { XCTFail("the copy is recorded: \(out.changes)") }

        let tree = try folder("A/tree"); _ = try file("A/tree/sub/one", "1")
        ops.beforePublish = { _ in try? "late".write(to: tree.appendingPathComponent("sub/two"), atomically: false, encoding: .utf8) }
        conflict(transfer(.move, tree, to: root.appendingPathComponent("B")).failure)
        XCTAssertEqual(text(tree.appendingPathComponent("sub/two")), "late")

        ops.beforePublish = { _ in }
        let calm = try file("A/calm.txt", "c")
        XCTAssertNil(transfer(.move, calm, to: root.appendingPathComponent("B")).failure)
        XCTAssertFalse(fm.fileExists(atPath: calm.path))
    }

    // MARK: D: undo and redo know the item they worked on

    /// D1: the copy was renamed and a file like it, to the byte, has its name.
    func testUndoLeavesAnotherFileOfTheSameNameAlone() throws {
        let photo = try file("A/Photo", "same"), copy = root.appendingPathComponent("B/Photo")
        let out = transfer(.copy, photo, to: try folder("B"))
        try exchange(copy, "same", keeping: "Photo old")
        let undone = ops.revert(out.changes, control: OperationControl())
        conflict(undone.failure)
        XCTAssertTrue(undone.changes.isEmpty); XCTAssertEqual(undone.remaining, out.changes, "it can be tried again")
        XCTAssertEqual(names(copy.deletingLastPathComponent()), ["Photo", "Photo old"]); XCTAssertEqual(names(trash), [])
        // The conflict out of the way, the same step works.
        try fm.removeItem(at: copy)
        try fm.moveItem(at: root.appendingPathComponent("B/Photo old"), to: copy)
        XCTAssertNil(ops.revert(undone.remaining, control: OperationControl()).failure)
        XCTAssertFalse(fm.fileExists(atPath: copy.path))
    }

    /// D1 and D2 for a move: the moved item was exchanged before undo, the restored one before redo,
    /// and one in the Trash before it is put back.
    func testMovesAndPutBacksLeaveOtherItemsAlone() throws {
        let doc = try file("A/doc", "d"), there = root.appendingPathComponent("B/doc")
        let moved = transfer(.move, doc, to: try folder("B"))
        let aside = root.appendingPathComponent("B/aside")
        func blocked(_ changes: [FileChange], at url: URL) throws -> OperationOutcome {
            let hidden = url.deletingLastPathComponent().appendingPathComponent(aside.lastPathComponent)
            try exchange(url, "d", keeping: aside.lastPathComponent)
            let stopped = ops.revert(changes, control: OperationControl())
            conflict(stopped.failure)
            XCTAssertTrue(stopped.changes.isEmpty); XCTAssertEqual(text(url), "d"); XCTAssertEqual(text(hidden), "d")
            try fm.removeItem(at: url); try fm.moveItem(at: hidden, to: url)
            return ops.revert(stopped.remaining, control: OperationControl())
        }
        let undone = try blocked(moved.changes, at: there)
        XCTAssertNil(undone.failure); XCTAssertEqual(text(doc), "d")
        let redone = try blocked(undone.changes, at: doc)
        XCTAssertNil(redone.failure); XCTAssertEqual(text(there), "d")

        let binned = ops.trash([there], control: OperationControl(), progress: { _ in })
        XCTAssertNil(try blocked(binned.changes, at: trash.appendingPathComponent("doc")).failure)
        XCTAssertEqual(text(there), "d")
        // The place it came from is taken: nothing is written over.
        let again = ops.trash([there], control: OperationControl(), progress: { _ in })
        try "other".write(to: there, atomically: false, encoding: .utf8)
        conflict(ops.revert(again.changes, control: OperationControl()).failure)
        XCTAssertEqual(text(there), "other"); XCTAssertEqual(text(trash.appendingPathComponent("doc")), "d")
    }

    /// A3, A4 and D3 on real disks: `RETROMAC_TEST_VOLUMES=/Volumes/One:/Volumes/Two swift test …`.
    /// FAT and exFAT have no exclusive rename and make up the number of an empty file.
    func testCopyMoveRenameAndReplaceOnOtherVolumes() throws {
        guard let list = ProcessInfo.processInfo.environment["RETROMAC_TEST_VOLUMES"] else { throw XCTSkip("needs test volumes") }
        for volume in list.split(separator: ":").map({ URL(fileURLWithPath: String($0)) }) {
            XCTAssertFalse(ops.isSameVolume(volume, root))
            let disk = volume.appendingPathComponent("rm-\(UUID().uuidString)"), bin = disk.appendingPathComponent("Trash")
            try fm.createDirectory(at: bin, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: disk) }
            ops.beforePublish = { _ in }
            ops.moveToTrash = { url in
                let t = (url.path.hasPrefix(disk.path) ? bin : self.trash!).appendingPathComponent(UUID().uuidString)
                try FileManager.default.moveItem(at: url, to: t); return t
            }
            func there(_ n: String) -> URL { disk.appendingPathComponent(n) }
            for contents in ["full", ""] {
                let here = try file("V/item.txt", contents)
                for kind in [FileOperationKind.copy, .move] {
                    var out = transfer(kind, here, to: disk)
                    XCTAssertNil(out.failure, "\(volume.path) \(kind)"); XCTAssertEqual(text(there("item.txt")), contents)
                    for expected in [nil, contents, nil] {   // undo, redo, undo
                        out = ops.revert(out.changes, control: OperationControl())
                        XCTAssertNil(out.failure, "\(volume.path) \(kind)"); XCTAssertEqual(text(there("item.txt")), expected)
                    }
                    XCTAssertEqual(text(here), contents)
                }
                // On the disk itself: rename, change of case, replace, and a rival for each name.
                try contents.write(to: there("a.txt"), atomically: false, encoding: .utf8)
                for name in ["b.txt", "A.txt"] {
                    let out = ops.rename(there("a.txt"), to: name)
                    XCTAssertNil(out.failure, volume.path); XCTAssertTrue(names(disk).contains(name))
                    XCTAssertNil(ops.revert(out.changes, control: OperationControl()).failure, volume.path); XCTAssertTrue(names(disk).contains("a.txt"))
                }
                try fm.createDirectory(at: there("F"), withIntermediateDirectories: true)
                try contents.write(to: there("F/a.txt"), atomically: false, encoding: .utf8)
                let replaced = transfer(.move, there("F/a.txt"), to: disk)
                XCTAssertNil(replaced.failure, volume.path)
                XCTAssertNil(ops.revert(replaced.changes, control: OperationControl()).failure, volume.path)
                XCTAssertEqual(text(there("F/a.txt")), contents); XCTAssertEqual(text(there("a.txt")), contents)
                ops.beforePublish = { try? "theirs".write(to: $0, atomically: false, encoding: .utf8) }
                conflict(ops.rename(there("a.txt"), to: "c.txt").failure)
                XCTAssertEqual(text(there("a.txt")), contents); XCTAssertEqual(text(there("c.txt")), "theirs")
                ops.beforePublish = { _ in }
                // Folders too; one that a rival filled stays.
                let moved = ops.rename(there("F"), to: "G")
                XCTAssertNil(moved.failure, volume.path); XCTAssertEqual(text(there("G/a.txt")), contents)
                XCTAssertNil(ops.revert(moved.changes, control: OperationControl()).failure, volume.path)
                for n in ["a.txt", "c.txt", "F"] { try fm.removeItem(at: there(n)) }
            }
            XCTAssertEqual(names(disk).filter { !$0.hasPrefix("._") }, ["Trash"])
        }
    }

    // MARK: E: a stopped undo goes on where it stopped

    /// Runs a step of FileOps' own history to its end and returns what the user was told.
    private func run(_ files: FileOps, _ step: () -> Void) -> String {
        var said = ""
        files.report = { said = $0 + ": " + $1 }
        let done = expectation(forNotification: .fileOperationsDidChange, object: nil)
        step()
        wait(for: [done], timeout: 10)
        return said
    }
    private func places(_ folder: String) -> String {
        ["a", "b", "c"].filter { text(root.appendingPathComponent(folder).appendingPathComponent($0)) == $0 }.joined()
    }

    /// E1 and E2: C comes back, B is blocked; redo takes C again, undo goes on with B and A.
    func testAStoppedUndoAndRedoGoOnWhereTheyStopped() throws {
        for redoFirst in [false, true] {
            let base = "\(redoFirst)", to = try folder(base + "/To")
            let items = try ["a", "b", "c"].map { try file(base + "/From/" + $0, $0) }
            let files = FileOps(); files.operations = ops
            XCTAssertEqual(run(files) { files.move(items, to: to) }, "")
            try "in the way".write(to: items[1], atomically: false, encoding: .utf8)
            let said = run(files) { files.undo() }
            XCTAssertTrue(said.contains("\u{201C}b\u{201D}") && said.contains("1 of 3 steps done") && said.contains("Undo Move") && said.contains("2 left"), said)
            XCTAssertEqual(places(base + "/From"), "c"); XCTAssertEqual(places(base + "/To"), "ab")
            XCTAssertEqual(files.undoActions.map(\.changes.count), [2]); XCTAssertEqual(files.redoActions.map(\.changes.count), [1])
            if redoFirst {
                XCTAssertEqual(run(files) { files.redo() }, "")
                XCTAssertEqual(places(base + "/To"), "abc"); XCTAssertEqual(files.undoActions.map(\.changes.count), [3]); XCTAssertFalse(files.canRedo)
            }
            try fm.removeItem(at: items[1])
            XCTAssertEqual(run(files) { files.undo() }, "")
            XCTAssertEqual(places(base + "/From"), "abc"); XCTAssertEqual(places(base + "/To"), ""); XCTAssertFalse(files.canUndo)
            // Redo, blocked at B the same way, then finished.
            try "in the way".write(to: to.appendingPathComponent("b"), atomically: false, encoding: .utf8)
            XCTAssertTrue(run(files) { files.redo() }.contains("1 of 3 steps done"))
            XCTAssertEqual(places(base + "/To"), "a"); XCTAssertEqual(files.undoActions.map(\.changes.count), [1]); XCTAssertEqual(files.redoActions.map(\.changes.count), [2])
            try fm.removeItem(at: to.appendingPathComponent("b"))
            XCTAssertEqual(run(files) { files.redo() }, "")
            XCTAssertEqual(places(base + "/To"), "abc"); XCTAssertEqual(places(base + "/From"), "")
            XCTAssertEqual(files.undoActions.map(\.changes.count), [3]); XCTAssertFalse(files.canRedo)
            XCTAssertEqual(names(to), ["a", "b", "c"], "no duplicates")
        }
    }

    /// E3: stopped before the first step, the whole action stays; a replace stopped between its two
    /// file changes goes on with the second.
    func testAnUndoStoppedAtOnceOrWithinAReplaceKeepsTheRest() throws {
        let source = try file("A/n", "new"), target = try file("B/n", "old")
        let out = transfer(.copy, source, to: target.deletingLastPathComponent())
        let stopped = OperationControl(); stopped.cancel()
        let none = ops.revert(out.changes, control: stopped)
        XCTAssertEqual(none.failure, .cancelled); XCTAssertTrue(none.changes.isEmpty); XCTAssertEqual(none.remaining, out.changes)

        let files = FileOps()
        var all = ops
        all.moveToTrash = { [trash = ops.moveToTrash] in   // a rival follows on the new file's way out
            let t = try trash($0)
            if self.text(t) == "new" { try "third".write(to: $0, atomically: false, encoding: .utf8) }
            return t
        }
        files.operations = all
        files.run(.copy, title: "") { _, _, _, _ in out }
        _ = run(files) {}
        XCTAssertTrue(run(files) { files.undo() }.contains("1 of 2 steps done"))
        XCTAssertEqual(text(target), "third")
        XCTAssertTrue(run(files) { files.undo() }.contains("0 of 1 steps done"), "nothing done, nothing lost")
        try fm.removeItem(at: target)
        XCTAssertEqual(run(files) { files.undo() }, "")
        XCTAssertEqual(text(target), "old")
        XCTAssertFalse(files.canUndo)
        XCTAssertEqual(run(files) { files.redo() }, "")
        XCTAssertEqual(text(target), "new"); XCTAssertFalse(files.canRedo)
    }

    func testRenameRules() {
        XCTAssertEqual(RenameRules.check(original: "a.txt", typed: " a.txt ", isFolder: false), .unchanged)
        XCTAssertEqual(RenameRules.check(original: "a.txt", typed: "b.txt", isFolder: false), .accept("b.txt"))
        XCTAssertEqual(RenameRules.check(original: "a.txt", typed: "b.md", isFolder: false), .confirmExtensionChange(from: ".txt", to: ".md"))
        if case .invalid = RenameRules.check(original: "a", typed: "x/y", isFolder: true) {} else { XCTFail("a slash is refused") }
    }
}
