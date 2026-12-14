// The file operations of RetroMac's file windows (Tiger's Finder, the Amiga drawers, the Windows
// Explorer). Adapted from retro98's Retro98FilesCore (FileOperations, FileCopy, FileRules),
// Copyright (c) 2026 matheushchaves, MIT License: github.com/matheushchaves/retro98.
import Foundation

enum FileOperationKind: Equatable { case copy, move }

enum ConflictChoice: Equatable { case replace, replaceAll, skip, cancel }

struct FileConflict: Equatable {
    let source: URL
    let existing: URL
    /// Items after this one ("Yes to All" only makes sense when > 0).
    let remaining: Int
}

/// Bytes while copying; items for everything else.
struct OperationProgress: Equatable {
    let item: URL
    let completed: Int64
    let total: Int64
}

/// Which item it is, whatever its path: device, inode and time of creation.
typealias FileID = [UInt64]

/// One top-level effect of an operation, enough to take it back. `id` is the item as this step left
/// it (Audit 50): undo and redo leave any other item alone that has its name by then.
enum FileChange: Equatable {
    /// Undo: send to the Trash.
    case created(URL, id: FileID?)
    /// Undo: move back to the exact path (also renames and put-backs).
    case moved(from: URL, to: URL, id: FileID?)
    /// Undo: put back where it was.
    case trashed(original: URL, trashed: URL, id: FileID?)
}

enum OperationFailure: Equatable {
    case cancelled
    /// The destination is the item or inside it.
    case intoItself(URL)
    /// Replacing this item would trash the very item being copied or moved.
    case replacesItsOwnSource(URL)
    case alreadyExists(URL)
    case cannotTrash([URL])
    /// The top-level item and the system's reason.
    case failed(URL, String)
    /// Something else changed the place meanwhile: the item and what became of it, in full sentences.
    case conflict(URL, String)

    var message: String {
        switch self {
        case .cancelled: "Cancelled."
        case .intoItself(let u): "\u{201C}\(u.lastPathComponent)\u{201D} can't go into itself or into a folder inside it."
        case .replacesItsOwnSource(let u): "\u{201C}\(u.lastPathComponent)\u{201D} would replace the very item being copied."
        case .alreadyExists(let u): "An item named \u{201C}\(u.lastPathComponent)\u{201D} already exists."
        case .cannotTrash(let urls): urls.map { "\u{201C}\($0.lastPathComponent)\u{201D}" }.joined(separator: ", ") + " can't be moved to the Trash."
        case .failed(let u, let reason): "\u{201C}\(u.lastPathComponent)\u{201D}: \(reason)"
        case .conflict(_, let text): text
        }
    }
    static func exchanged(_ url: URL) -> OperationFailure {
        .conflict(url, "\u{201C}\(url.lastPathComponent)\u{201D} is another item by now. It was left alone.")
    }
}

struct OperationOutcome: Equatable {
    var changes: [FileChange] = []
    var failure: OperationFailure?
    /// Of a revert: the changes it did not get to take back, in their order.
    var remaining: [FileChange] = []

    /// Items in their final place (what a window selects afterwards), in order.
    var results: [URL] {
        changes.compactMap { change in
            switch change {
            case .created(let url, _), .moved(_, let url, _): url
            case .trashed: nil
            }
        }
    }
}

final class OperationControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    func cancel() { lock.withLock { cancelled = true } }
    var isCancelled: Bool { lock.withLock { cancelled } }
}

/// Synchronous and blocking: the windows run them off the main thread, tests call them directly.
/// Nothing is ever written over: replaced items go to the Trash first, and a move across volumes
/// removes the source only after the whole item was copied.
struct FileOperations {
    /// Sends an item to the Trash and returns where it went (tests pass a folder of their own).
    var moveToTrash: (URL) throws -> URL = { url in
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        return (trashed as URL?) ?? url
    }
    var isSameVolume: (URL, URL) -> Bool = { a, b in
        func volume(_ u: URL) -> NSObject? {
            (try? u.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        }
        guard let va = volume(a), let vb = volume(b) else { return false }
        return va.isEqual(vb)
    }

    // MARK: Copy and move

    func transfer(_ kind: FileOperationKind, _ items: [URL], to destination: URL, control: OperationControl,
                  resolve: (FileConflict) -> ConflictChoice, progress: @escaping (OperationProgress) -> Void) -> OperationOutcome {
        if let item = items.first(where: { Self.contains($0, destination) }) {
            return OperationOutcome(failure: .intoItself(item))
        }
        let needsCopy = { (item: URL) in kind == .copy || !isSameVolume(item, destination) }
        let countsBytes = items.contains(where: needsCopy)
        // Each tree is measured once (Audit 46: it was walked for the total and again per item).
        let sizes = items.map { countsBytes && needsCopy($0) ? FileCopy.totalSize(of: $0, control: control) : 0 }
        let total = countsBytes ? sizes.reduce(0, +) : Int64(items.count)
        var completed: Int64 = 0
        var outcome = OperationOutcome()
        var replaceAll = false

        for (index, item) in items.enumerated() {
            if control.isCancelled { outcome.failure = .cancelled; break }
            let size = sizes[index]
            let advance = { (done: Int64) in
                completed += done
                progress(OperationProgress(item: item, completed: completed, total: total))
            }
            // The same folder can be spelled through a link or with other letter case.
            let inPlace = Self.parent(of: item) == destination.standardizedFileURL.path
                || Self.sameFolder(item.deletingLastPathComponent(), destination)
            if kind == .move && inPlace { advance(countsBytes ? size : 1); continue }
            var name = item.lastPathComponent
            if kind == .copy && inPlace {
                name = FileNames.copyName(for: item, isFolder: Self.isPlainFolder(item), existing: Self.names(in: destination))
            }
            let target = destination.appendingPathComponent(name, isDirectory: false)
            let source = Self.identity(item)
            let failure: OperationFailure?
            // The answer to the question holds for the item that was there when it was asked.
            if let existing = Self.identity(target) {
                if Self.contains(target, item) { outcome.failure = .replacesItsOwnSource(target); break }
                let choice = replaceAll ? .replace : resolve(FileConflict(source: item, existing: target, remaining: items.count - index - 1))
                if choice == .cancel { outcome.failure = .cancelled; break }
                if choice == .skip { advance(countsBytes ? size : 1); continue }
                replaceAll = replaceAll || choice == .replaceAll
                failure = replace(target, existing, with: item, source, kind: kind, control: control, onBytes: advance, changes: &outcome.changes)
            } else {
                failure = place(item, source, at: target, kind: kind, control: control, onBytes: advance, changes: &outcome.changes)
            }
            if let failure { outcome.failure = failure; break }
            if !countsBytes { advance(1) }
        }
        return outcome
    }

    /// Copies or moves one item to a free `target`; records the change, or returns why it stopped.
    /// The target was free when checked, but something else may take the name while a long copy
    /// runs (Audit 46): the copy goes in under a hidden name of its own and only takes the name
    /// if it is still free, so a cancel or failure removes nothing but that copy.
    private func place(_ item: URL, _ id: FileID?, at target: URL, kind: FileOperationKind, control: OperationControl,
                       onBytes: @escaping (Int64) -> Void, changes: inout [FileChange]) -> OperationFailure? {
        let folder = target.deletingLastPathComponent()
        let renames = kind == .move && isSameVolume(item, folder)
        let before = kind == .move && !renames ? Self.snapshot(item) : nil
        if renames {
            beforePublish(target)
            if let failure = Self.rename(item, id, to: target) { return failure }
        } else {
            let staged = folder.appendingPathComponent(".retromac-\(UUID().uuidString)", isDirectory: false)
            if let failure = put(item, id, at: staged, renaming: false, control: control, onBytes: onBytes) { return failure }
            beforePublish(target)
            if let failure = Self.publish(staged, at: target, source: item) {
                try? FileManager.default.removeItem(at: staged)   // ours: made under a fresh name above
                return failure
            }
        }
        return finish(item, id, at: target, kind: kind, renamed: renames, before: before, changes: &changes)
    }

    /// Tests only: runs just before an item takes its name, to let a rival take it first.
    var beforePublish: (URL) -> Void = { _ in }

    /// Gives `url` the name `target` unless something has it by now (rename(2) would replace it).
    static func publish(_ url: URL, at target: URL, source: URL) -> OperationFailure? {
        guard renamex_np(url.path, target.path, UInt32(RENAME_EXCL)) != 0 else { return nil }
        if errno == ENOTSUP { return publishHolding(url, at: target, source: source) }
        return errno == EEXIST ? .alreadyExists(target) : .failed(source, FileCopy.reason(errno: errno))
    }

    /// FAT and exFAT disks can't rename exclusively: an empty item of our own takes the name first,
    /// which only works while it is free, and is then renamed over. A folder never replaces one that
    /// has something in it.
    /// shortcut: a file put in the placeholder's place between the last look and the rename is lost;
    /// these file systems offer nothing that closes those microseconds.
    private static func publishHolding(_ url: URL, at target: URL, source: URL) -> OperationFailure? {
        func failed() -> OperationFailure { errno == EEXIST ? .alreadyExists(target) : .failed(source, FileCopy.reason(errno: errno)) }
        if sameFile(url, target) { return Darwin.rename(url.path, target.path) == 0 ? nil : failed() }   // letter case only
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return failed() }
        if info.st_mode & S_IFMT == S_IFDIR {
            guard mkdir(target.path, 0o755) == 0 else { return failed() }
            guard Darwin.rename(url.path, target.path) != 0 else { return nil }
            let failure = errno == ENOTEMPTY ? .alreadyExists(target) : failed()
            rmdir(target.path)   // only goes while empty
            return failure
        }
        let holder = open(target.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
        guard holder >= 0 else { return failed() }
        defer { close(holder) }
        func untouched() -> Bool {
            var held = stat(), there = stat()
            return fstat(holder, &held) == 0 && lstat(target.path, &there) == 0 && held.st_ino == there.st_ino && there.st_size == 0
        }
        guard untouched() else { return .alreadyExists(target) }
        guard Darwin.rename(url.path, target.path) != 0 else { return nil }
        let failure = failed()
        if untouched() { unlink(target.path) }
        return failure
    }

    /// Renames the item known as `id`: one that took its place meanwhile goes back to it.
    private static func rename(_ item: URL, _ id: FileID?, to target: URL) -> OperationFailure? {
        if let failure = publish(item, at: target, source: item) { return failure }
        guard isExchanged(target, id) else { return nil }
        guard publish(target, at: item, source: target) != nil else { return .exchanged(item) }
        return .conflict(item, "\u{201C}\(item.lastPathComponent)\u{201D} is another item by now. It is at \(target.path).")
    }

    /// Replacing: the new item first goes in under a hidden temporary name, so a cancel or a failure
    /// leaves the old one where it was; only then does the old item go to the Trash and the new one
    /// take its name, if that is still free.
    private func replace(_ existing: URL, _ existingID: FileID, with item: URL, _ id: FileID?, kind: FileOperationKind,
                         control: OperationControl, onBytes: @escaping (Int64) -> Void, changes: inout [FileChange]) -> OperationFailure? {
        let folder = existing.deletingLastPathComponent()
        let staged = folder.appendingPathComponent(".retromac-\(UUID().uuidString)", isDirectory: false)
        let renames = kind == .move && isSameVolume(item, folder)
        let before = kind == .move && !renames ? Self.snapshot(item) : nil
        if let failure = put(item, id, at: staged, renaming: renames, control: control, onBytes: onBytes) { return failure }
        var failure = discard(existing, existingID, changes: &changes)
        if failure == nil {
            failure = Self.publish(staged, at: existing, source: item)
            if failure == .alreadyExists(existing) {
                failure = .conflict(existing, "Another item took the name \u{201C}\(existing.lastPathComponent)\u{201D} meanwhile. It was left alone; the one you replaced is in the Trash.")
            }
        }
        guard let failure else { return finish(item, id, at: existing, kind: kind, renamed: renames, before: before, changes: &changes) }
        guard renames else {
            try? FileManager.default.removeItem(at: staged)
            return failure
        }
        guard Self.publish(staged, at: item, source: item) != nil else { return failure }
        // Its own place is taken too: a visible name beside it, or beside the target.
        var kept = staged
        for place in [item.deletingLastPathComponent(), folder] where kept == staged {
            let name = FileNames.available(item.lastPathComponent, isFolder: Self.isPlainFolder(staged), existing: Self.names(in: place))
            let free = place.appendingPathComponent(name, isDirectory: false)
            if Self.publish(staged, at: free, source: item) == nil { kept = free }
        }
        changes.append(.moved(from: item, to: kept, id: Self.identity(kept)))
        return .conflict(item, failure.message + " \u{201C}\(item.lastPathComponent)\u{201D} could not go back to its place and is now at \(kept.path).")
    }

    /// Puts `item` itself (`renaming`, a move on the same volume) or a copy of it at `target`,
    /// recording nothing. A cancelled or failed copy removes what it had written.
    private func put(_ item: URL, _ id: FileID?, at target: URL, renaming: Bool, control: OperationControl,
                     onBytes: @escaping (Int64) -> Void) -> OperationFailure? {
        if renaming { return Self.rename(item, id, to: target) }
        switch FileCopy.copy(item, to: target, control: control, onBytes: onBytes) {
        case .done: return nil
        case .cancelled:
            try? FileManager.default.removeItem(at: target)
            return .cancelled
        case .failed(let reason):
            try? FileManager.default.removeItem(at: target)
            return .failed(item, reason)
        }
    }

    /// Records what happened; a move across volumes removes the source only now that the copy is
    /// whole, and only if it is still the one that was copied, unchanged (`before`, taken before the copy).
    private func finish(_ item: URL, _ id: FileID?, at target: URL, kind: FileOperationKind, renamed: Bool,
                        before: [String: [Int]]? = nil, changes: inout [FileChange]) -> OperationFailure? {
        let placed = Self.identity(target)
        guard kind == .move else { changes.append(.created(target, id: placed)); return nil }
        if !renamed {
            do {
                guard !Self.isExchanged(item, id) else { changes.append(.created(target, id: placed)); return .exchanged(item) }
                // Audit 68 P1-01: written to meanwhile, or unreadable, it stays with its newest data.
                guard let before, Self.snapshot(item) == before else {
                    changes.append(.created(target, id: placed))
                    return .conflict(item, "\u{201C}\(item.lastPathComponent)\u{201D} changed while it was copied. It was left in its place; the copy is at \(target.path).")
                }
                try FileManager.default.removeItem(at: item)
            } catch {
                changes.append(.created(target, id: placed))
                return .failed(item, error.localizedDescription)
            }
        }
        changes.append(.moved(from: item, to: target, id: placed))
        return nil
    }

    /// Sends the item known as `id` to the Trash and records it. An item that took its place, even
    /// at the last moment, stays there.
    private func discard(_ url: URL, _ id: FileID?, changes: inout [FileChange]) -> OperationFailure? {
        guard !Self.isExchanged(url, id) else { return .exchanged(url) }
        let trashed: URL
        do { trashed = try moveToTrash(url) } catch { return .failed(url, error.localizedDescription) }
        if Self.isExchanged(trashed, id) {
            if Self.publish(trashed, at: url, source: url) == nil { return .exchanged(url) }
            changes.append(.trashed(original: url, trashed: trashed, id: Self.identity(trashed)))
            return .conflict(url, "\u{201C}\(url.lastPathComponent)\u{201D} is another item by now. It is in the Trash.")
        }
        // The Trash can be unreadable without Full Disk Access; on one volume an item stays itself.
        changes.append(.trashed(original: url, trashed: trashed, id: Self.identity(trashed) ?? id))
        return nil
    }

    // MARK: Trash, new folder, rename

    /// Items the Trash refuses are reported together.
    func trash(_ items: [URL], control: OperationControl, progress: (OperationProgress) -> Void) -> OperationOutcome {
        var outcome = OperationOutcome()
        var refused: [URL] = []
        for (index, item) in items.enumerated() {
            if control.isCancelled { outcome.failure = .cancelled; break }
            if discard(item, Self.identity(item), changes: &outcome.changes) != nil, Self.exists(item) { refused.append(item) }
            progress(OperationProgress(item: item, completed: Int64(index + 1), total: Int64(items.count)))
        }
        if outcome.failure == nil && !refused.isEmpty { outcome.failure = .cannotTrash(refused) }
        return outcome
    }

    func newFolder(in folder: URL, base: String) -> OperationOutcome {
        let url = folder.appendingPathComponent(FileNames.available(base, isFolder: true, existing: Self.names(in: folder)), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            return OperationOutcome(changes: [.created(url, id: Self.identity(url))])
        } catch {
            return OperationOutcome(failure: .failed(url, error.localizedDescription))
        }
    }

    /// A change of case alone works on case-insensitive volumes.
    func rename(_ item: URL, to name: String) -> OperationOutcome {
        let target = item.deletingLastPathComponent().appendingPathComponent(name, isDirectory: false)
        beforePublish(target)
        if let failure = Self.publish(item, at: target, source: item) { return OperationOutcome(failure: failure) }
        return OperationOutcome(changes: [.moved(from: item, to: target, id: Self.identity(target))])
    }

    // MARK: Revert

    /// Takes changes back in reverse order and stops at the first problem; the outcome lists what it
    /// did and what is left to take back.
    func revert(_ changes: [FileChange], control: OperationControl) -> OperationOutcome {
        var outcome = OperationOutcome(remaining: changes)
        while let change = outcome.remaining.last {
            if control.isCancelled { outcome.failure = .cancelled; break }
            let failure: OperationFailure?
            switch change {
            case .created(let url, let id):
                failure = Self.refusal(url, id) ?? discard(url, id, changes: &outcome.changes)
            case .moved(let from, let to, let id):
                failure = moveBack(to, id, to: from, control: control, changes: &outcome.changes)
            case .trashed(let original, let trashed, let id):
                failure = moveBack(trashed, id, to: original, control: control, changes: &outcome.changes)
            }
            if let failure { outcome.failure = failure; break }
            outcome.remaining.removeLast()
        }
        return outcome
    }

    /// Why a recorded step can't touch what is at `url` now: gone, another item, or never identified.
    private static func refusal(_ url: URL, _ id: FileID?) -> OperationFailure? {
        if isGone(url) { return .failed(url, FileCopy.reason(errno: ENOENT)) }
        guard id != nil else { return .conflict(url, "\u{201C}\(url.lastPathComponent)\u{201D} can't be told from another item of that name. It was left alone.") }
        return isExchanged(url, id) ? .exchanged(url) : nil
    }

    /// Moves `item` to the exact path `target`, recreating missing parent folders.
    private func moveBack(_ item: URL, _ id: FileID?, to target: URL, control: OperationControl, changes: inout [FileChange]) -> OperationFailure? {
        if let refusal = Self.refusal(item, id) { return refusal }
        if Self.exists(target), !Self.sameFile(item, target) { return .alreadyExists(target) }
        do { try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true) }
        catch { return .failed(item, error.localizedDescription) }
        return place(item, id, at: target, kind: .move, control: control, onBytes: { _ in }, changes: &changes)
    }

    // MARK: Paths

    /// Exists without following links (a broken link is still in the way).
    static func exists(_ url: URL) -> Bool { var info = stat(); return lstat(url.path, &info) == 0 }

    /// Known to be missing, as opposed to unreadable (the Trash without Full Disk Access).
    static func isGone(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) != 0 else { return false }
        return errno == ENOENT || errno == ENOTDIR
    }

    /// The same item whatever path spells it. The time of creation is there because FAT disks give
    /// the number of a deleted file to the next one.
    static func identity(_ url: URL, following: Bool = false) -> FileID? {
        var info = stat()
        guard (following ? stat(url.path, &info) : lstat(url.path, &info)) == 0 else { return nil }
        return [UInt64(truncatingIfNeeded: info.st_dev), info.st_ino,
                UInt64(truncatingIfNeeded: info.st_birthtimespec.tv_sec), UInt64(truncatingIfNeeded: info.st_birthtimespec.tv_nsec)]
    }
    /// Every entry of the tree by relative path, with what a write, a new name or a new child changes
    /// (number, type, size, times of modification and change); nil when any of it can't be read.
    static func snapshot(_ url: URL) -> [String: [Int]]? {
        var entries: [String: [Int]] = [:]
        func add(_ relative: String) -> Bool {
            let path = relative.isEmpty ? url.path : url.path + "/" + relative
            var info = stat()
            guard lstat(path, &info) == 0 else { return false }
            entries[relative] = [Int(bitPattern: UInt(info.st_ino)), Int(info.st_mode), Int(info.st_size),
                                 info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec, info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec]
            guard info.st_mode & S_IFMT == S_IFDIR else { return true }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
            return names.allSatisfy { add(relative.isEmpty ? $0 : relative + "/" + $0) }
        }
        return add("") ? entries : nil
    }

    /// Another item than `id` is at `url` for certain; false when either can't be read.
    /// shortcut: empty files on FAT disks get a made-up number (from the top of the range) that a
    /// rename changes, so only their time of creation counts.
    static func isExchanged(_ url: URL, _ id: FileID?) -> Bool {
        guard let id, let now = identity(url), now != id else { return false }
        let madeUp = { (id: FileID) in id[1] >= 1 << 63 }
        return !(madeUp(id) && madeUp(now) && id[0] == now[0] && id[2...] == now[2...])
    }
    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        guard let first = identity(a, following: false) else { return false }
        return first == identity(b, following: false)
    }
    static func sameFolder(_ a: URL, _ b: URL) -> Bool {
        guard let first = identity(a, following: true) else { return false }
        return first == identity(b, following: true)
    }

    /// `inner` is `outer` or inside it: by path, or by file identity when a link or another letter
    /// case spells the same place differently.
    static func contains(_ outer: URL, _ inner: URL) -> Bool {
        let outerPath = outer.standardizedFileURL.path, innerPath = inner.standardizedFileURL.path
        if innerPath == outerPath || innerPath.hasPrefix(outerPath == "/" ? "/" : outerPath + "/") { return true }
        guard let target = identity(outer, following: false) else { return false }
        var current = inner.standardizedFileURL
        if identity(current, following: false) == target { return true }
        while current.path != "/" {
            current = current.deletingLastPathComponent()
            if identity(current, following: true) == target { return true }
        }
        return false
    }

    static func parent(of url: URL) -> String { url.standardizedFileURL.deletingLastPathComponent().path }
    static func names(in folder: URL) -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) }
    static func isPlainFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }
}

/// Copies one item (file, folder or package) with copyfile(3): clones on APFS, keeps links,
/// extended attributes and permissions, and never writes over anything (COPYFILE_EXCL).
enum FileCopy {
    enum Result: Equatable { case done, cancelled, failed(String) }

    static let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_CLONE | COPYFILE_EXCL | COPYFILE_NOFOLLOW_SRC)

    /// `onBytes` gets each increment of copied bytes (a cloned file counts whole when it finishes).
    /// A failed or cancelled copy leaves a partial destination; the caller removes it.
    static func copy(_ source: URL, to destination: URL, control: OperationControl, onBytes: @escaping (Int64) -> Void) -> Result {
        let context = Context(control: control, onBytes: onBytes)
        guard let state = copyfile_state_alloc() else { return .failed(reason(errno: ENOMEM)) }
        defer { copyfile_state_free(state) }
        let callback: copyfile_callback_t = { what, stage, state, source, _, context in
            guard let context else { return COPYFILE_CONTINUE }
            return Unmanaged<Context>.fromOpaque(context).takeUnretainedValue().handle(what: what, stage: stage, state: state, source: source)
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(context).toOpaque())
        let result = withExtendedLifetime(context) { copyfile(source.path, destination.path, state, flags) }
        if result == 0 { return .done }
        if control.isCancelled { return .cancelled }
        return .failed(reason(errno: context.error ?? errno))
    }

    static func reason(errno code: Int32) -> String { NSError(domain: NSPOSIXErrorDomain, code: Int(code)).localizedDescription }

    /// Size of one item as lstat sees it (links are not followed); folders count as 0.
    static func size(ofPath path: String) -> Int64 {
        var info = stat()
        guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) != S_IFDIR else { return 0 }
        return Int64(info.st_size)
    }

    /// Total bytes of everything inside `item` (the item itself when it is a file).
    static func totalSize(of item: URL, control: OperationControl) -> Int64 {
        var total = size(ofPath: item.path)
        guard let enumerator = FileManager.default.enumerator(atPath: item.path) else { return total }
        while let relative = enumerator.nextObject() as? String, !control.isCancelled {
            total += size(ofPath: item.path + "/" + relative)
        }
        return total
    }

    private final class Context {
        let control: OperationControl
        let onBytes: (Int64) -> Void
        var reportedForFile: Int64 = 0
        var error: Int32?
        init(control: OperationControl, onBytes: @escaping (Int64) -> Void) { self.control = control; self.onBytes = onBytes }

        func handle(what: Int32, stage: Int32, state: copyfile_state_t?, source: UnsafePointer<CChar>?) -> Int32 {
            if stage == COPYFILE_ERR { error = errno; return COPYFILE_QUIT }
            if control.isCancelled { return COPYFILE_QUIT }
            switch (what, stage) {
            case (COPYFILE_RECURSE_FILE, COPYFILE_START):
                reportedForFile = 0
            case (COPYFILE_COPY_DATA, COPYFILE_PROGRESS):
                var copied: off_t = 0
                if let state, copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied) == 0, copied > reportedForFile {
                    onBytes(Int64(copied) - reportedForFile)
                    reportedForFile = Int64(copied)
                }
            case (COPYFILE_RECURSE_FILE, COPYFILE_FINISH):
                let size = source.map { FileCopy.size(ofPath: String(cString: $0)) } ?? 0
                if size > reportedForFile { onBytes(size - reportedForFile) }
                reportedForFile = 0
            default: break
            }
            return COPYFILE_CONTINUE
        }
    }
}

enum FileNames {
    /// "photo copy.jpg", "photo copy 2.jpg"… as the Finder names them. Plain folders have no
    /// extension ("v1.2 copy"); packages do ("Calc copy.app").
    static func copyName(for item: URL, isFolder: Bool, existing: Set<String>, word: String = "copy") -> String {
        let (base, ext) = split(item.lastPathComponent, isFolder: isFolder)
        return first(in: existing) { $0 == 1 ? join("\(base) \(word)", ext) : join("\(base) \(word) \($0)", ext) }
    }

    /// The name itself, or "<base> 2<.ext>", "<base> 3<.ext>"… when it is taken.
    static func available(_ name: String, isFolder: Bool, existing: Set<String>) -> String {
        let (base, ext) = split(name, isFolder: isFolder)
        return first(in: existing) { $0 == 1 ? name : join("\(base) \($0)", ext) }
    }

    private static func split(_ name: String, isFolder: Bool) -> (base: String, ext: String) {
        let ext = (name as NSString).pathExtension
        guard !isFolder, !ext.isEmpty else { return (name, "") }
        return ((name as NSString).deletingPathExtension, ext)
    }
    private static func join(_ base: String, _ ext: String) -> String { ext.isEmpty ? base : "\(base).\(ext)" }

    /// Names are compared the way APFS does: ignoring case and Unicode normalization.
    private static func first(in existing: Set<String>, _ candidate: (Int) -> String) -> String {
        let taken = Set(existing.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        var number = 1
        while taken.contains(candidate(number).precomposedStringWithCanonicalMapping.lowercased()) { number += 1 }
        return candidate(number)
    }
}

enum RenameCheck: Equatable {
    case unchanged
    case accept(String)
    case invalid(String)
    case confirmExtensionChange(from: String, to: String)
}

enum RenameRules {
    /// Trims spaces at the ends; "unchanged" uses Swift's == (NFC and NFD spellings are equal).
    static func check(original: String, typed: String, isFolder: Bool) -> RenameCheck {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != original else { return .unchanged }
        if name.contains("/") || name.contains(":") { return .invalid("A file name can't contain a slash or a colon.") }
        if name == "." || name == ".." || name.hasPrefix(".") { return .invalid("Names that begin with a dot are reserved for the system.") }
        if name.utf8.count > 255 { return .invalid("The name is too long.") }
        if !isFolder {
            let from = (original as NSString).pathExtension, to = (name as NSString).pathExtension
            if !from.isEmpty && from.lowercased() != to.lowercased() {
                return .confirmExtensionChange(from: "." + from, to: to.isEmpty ? "" : "." + to)
            }
        }
        return .accept(name)
    }
}

extension FileManager {
    /// `source` copied to `target` through a hidden neighbour, swapped in only once it is whole:
    /// a copy that fails leaves what was at `target` as it was.
    func replaceSafely(_ target: URL, with source: URL) throws {
        let tmp = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            try copyItem(at: source, to: tmp)
            if fileExists(atPath: target.path) { _ = try replaceItemAt(target, withItemAt: tmp) }
            else { try moveItem(at: tmp, to: target) }
        } catch {
            try? removeItem(at: tmp)
            throw error
        }
    }
}
