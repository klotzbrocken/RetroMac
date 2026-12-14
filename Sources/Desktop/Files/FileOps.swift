import AppKit

extension Notification.Name {
    /// A file operation of RetroMac's file windows finished; the windows reload.
    static let fileOperationsDidChange = Notification.Name("fileOperationsDidChange")
}

/// Runs the file operations of RetroMac's file windows off the main thread: a progress window for
/// anything that takes a while, the "Confirm File Replace" question, the error, and one undo
/// history for every window (after retro98's FileUndoStack). Undo and redo wait while anything runs.
/// Used from the main thread only.
final class FileOps {
    static let shared = FileOps()
    var operations = FileOperations()

    enum Name: String { case copy = "Copy", move = "Move", rename = "Rename", newFolder = "New Folder", delete = "Delete", duplicate = "Duplicate" }
    /// What undo or redo takes back in one go. A stopped one is split between both lists under its id.
    struct Action { var id = UUID(); let name: Name; var changes: [FileChange] }
    /// Tells the user why something stopped (tests collect it instead).
    var report: (_ title: String, _ text: String) -> Void = FileOps.show

    private(set) var undoActions: [Action] = []
    private(set) var redoActions: [Action] = []
    private(set) var busy = 0
    var canUndo: Bool { busy == 0 && !undoActions.isEmpty }
    var canRedo: Bool { busy == 0 && !redoActions.isEmpty }
    var undoTitle: String { undoActions.last.map { "Undo \($0.name.rawValue)" } ?? "Can't Undo" }

    typealias Work = (FileOperations, OperationControl, _ resolve: (FileConflict) -> ConflictChoice,
                      _ progress: @escaping (OperationProgress) -> Void) -> OperationOutcome

    /// Runs `work` in the background; records it for undo, reports a failure, tells the windows.
    /// Undo and redo keep the lists themselves in `settle`, which may add to the report.
    /// `confirm` has the last word on the outcome before it is recorded (the floppy puts a failed
    /// write back and drops its changes).
    func run(_ name: Name, title: String, settle: ((OperationOutcome) -> String)? = nil, confirm: ((OperationOutcome) -> OperationOutcome)? = nil,
             done: ((OperationOutcome) -> Void)? = nil, _ work: @escaping Work) {
        busy += 1
        let control = OperationControl()
        let progress = ProgressWindow(title: title, control: control)
        let ops = operations
        // A short operation finishes before the window would have shown.
        let show = DispatchWorkItem { progress.show() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: show)
        DispatchQueue.global(qos: .userInitiated).async {
            let worked = work(ops, control, { conflict in
                DispatchQueue.main.sync { Self.ask(conflict) }
            }, { p in
                DispatchQueue.main.async { progress.update(p) }
            })
            DispatchQueue.main.async {
                do {
                    show.cancel(); progress.close()
                    self.busy -= 1
                    let outcome = confirm?(worked) ?? worked
                    let more = settle?(outcome) ?? ""
                    if settle == nil, !outcome.changes.isEmpty {
                        self.undoActions.append(Action(name: name, changes: outcome.changes))
                        self.redoActions.removeAll()
                    }
                    if let failure = outcome.failure, failure != .cancelled { self.report("\(name.rawValue) failed", failure.message + more) }
                    NotificationCenter.default.post(name: .fileOperationsDidChange, object: nil)
                    done?(outcome)
                }
            }
        }
    }

    func undo() { revert(\.undoActions, onto: \.redoActions, canUndo, "Undo") }
    func redo() { revert(\.redoActions, onto: \.undoActions, canRedo, "Redo") }

    /// Takes the last action of `list` back. What it did goes to the other list, what it did not get
    /// to stays in this one, so a conflict or a cancel can be followed by another try.
    private func revert(_ list: ReferenceWritableKeyPath<FileOps, [Action]>, onto other: ReferenceWritableKeyPath<FileOps, [Action]>,
                        _ possible: Bool, _ verb: String) {
        guard possible, let action = self[keyPath: list].last else { NSSound.beep(); return }
        run(action.name, title: "\(verb)ing \(action.name.rawValue)…", settle: { [self] outcome in
            if let i = self[keyPath: list].lastIndex(where: { $0.id == action.id }) {
                if outcome.remaining.isEmpty { self[keyPath: list].remove(at: i) } else { self[keyPath: list][i].changes = outcome.remaining }
            }
            if !outcome.changes.isEmpty {
                if let i = self[keyPath: other].lastIndex(where: { $0.id == action.id }) { self[keyPath: other][i].changes += outcome.changes }
                else { self[keyPath: other].append(Action(id: action.id, name: action.name, changes: outcome.changes)) }
            }
            let all = action.changes.count, left = outcome.remaining.count
            return "\n\n\(all - left) of \(all) steps done. \u{201C}\(verb) \(action.name.rawValue)\u{201D} continues with the \(left == 1 ? "one" : "\(left)") left."
        }) { ops, control, _, _ in ops.revert(action.changes, control: control) }
    }

    // MARK: Convenience

    /// `floppyChecked`: the floppy drive asked already, in its system's own words.
    func copy(_ items: [URL], to folder: URL, floppyChecked: Bool = false, confirm: ((OperationOutcome) -> OperationOutcome)? = nil,
              done: ((OperationOutcome) -> Void)? = nil) {
        guard !items.isEmpty else { return }
        guard floppyChecked || Self.floppyTakes(items, into: folder) else { done?(OperationOutcome(failure: .cancelled)); return }
        let disk = FloppyPace.direction(items, into: folder)
        run(.copy, title: "Copying…", confirm: confirm, done: done) { ops, c, resolve, progress in
            let files = disk == nil ? [] : FloppyPace.measure(items)
            var o = ops.transfer(.copy, items, to: folder, control: c, resolve: resolve, progress: progress)
            if let write = disk, o.failure == nil, !FloppyPace.wait(files, write: write, control: c, progress: progress) { o.failure = .cancelled }
            return o
        }
    }
    func move(_ items: [URL], to folder: URL, floppyChecked: Bool = false, confirm: ((OperationOutcome) -> OperationOutcome)? = nil,
              done: ((OperationOutcome) -> Void)? = nil) {
        guard !items.isEmpty else { return }
        guard floppyChecked || Self.floppyTakes(items, into: folder, moving: true) else { done?(OperationOutcome(failure: .cancelled)); return }
        let disk = FloppyPace.direction(items, into: folder)
        run(.move, title: "Moving…", confirm: confirm, done: done) { ops, c, resolve, progress in
            let files = disk == nil ? [] : FloppyPace.measure(items)   // before the move takes them away
            var o = ops.transfer(.move, items, to: folder, control: c, resolve: resolve, progress: progress)
            if let write = disk, o.failure == nil, !FloppyPace.wait(files, write: write, control: c, progress: progress) { o.failure = .cancelled }
            return o
        }
    }
    func trash(_ items: [URL], done: ((OperationOutcome) -> Void)? = nil) {
        guard !items.isEmpty else { return }
        run(.delete, title: "Moving to the Trash…", done: done) { ops, c, _, progress in ops.trash(items, control: c, progress: progress) }
    }
    func newFolder(in folder: URL, base: String, done: ((OperationOutcome) -> Void)? = nil) {
        run(.newFolder, title: "New Folder", done: done) { ops, _, _, _ in ops.newFolder(in: folder, base: base) }
    }
    func rename(_ item: URL, to name: String, done: ((OperationOutcome) -> Void)? = nil) {
        run(.rename, title: "Renaming…", done: done) { ops, _, _, _ in ops.rename(item, to: name) }
    }

    /// File URLs on the pasteboard (the Finder's own copy works with these too).
    static func pasteboardFiles() -> [URL] {
        (NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }
    static func putOnPasteboard(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
    }

    // MARK: Questions and errors

    /// The last guard of the virtual floppy: nothing lands on it that the FAT12 sums refuse. The
    /// file windows ask first and answer in their own system's words; this only catches the rest.
    private static func floppyTakes(_ items: [URL], into folder: URL, moving: Bool = false) -> Bool {
        guard FloppyLibrary.isOnFloppy(folder) else { return true }
        let message: String
        switch FloppyDrive.shared.check(items, into: folder, moving: moving) {
        case .ok: return true
        case .notEnoughSpace(let n): message = "\u{201C}\(n)\u{201D} does not fit on the disk."
        case .directoryFull(let n): message = "\u{201C}\(n)\u{201D}: the disk's directory is full."
        case .unsupported(let n): message = "\u{201C}\(n)\u{201D} is a link or a package, which a floppy disk can't hold."
        }
        let a = NSAlert(); a.alertStyle = .warning; a.messageText = "Copy failed"; a.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        return false
    }

    private static func ask(_ c: FileConflict) -> ConflictChoice {
        func describe(_ u: URL) -> String {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
            let size = v?.isDirectory == true ? "folder" : ByteCountFormatter.string(fromByteCount: Int64(v?.fileSize ?? 0), countStyle: .file)
            let date = v?.contentModificationDate.map { DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short) } ?? "?"
            return "\(size), modified \(date)"
        }
        let a = NSAlert()
        a.messageText = "Confirm File Replace"
        a.informativeText = "This folder already contains an item named \u{201C}\(c.existing.lastPathComponent)\u{201D}.\n\n"
            + "Would you like to replace the existing item\n(\(describe(c.existing)))\n\nwith this one?\n(\(describe(c.source)))\n\n"
            + "The existing item goes to the Trash."
        a.addButton(withTitle: "Yes")
        if c.remaining > 0 { a.addButton(withTitle: "Yes to All") }
        a.addButton(withTitle: "No")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        let r = a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        let choices: [ConflictChoice] = c.remaining > 0 ? [.replace, .replaceAll, .skip, .cancel] : [.replace, .skip, .cancel]
        return r >= 0 && r < choices.count ? choices[r] : .cancel
    }

    private static func show(_ title: String, _ text: String) {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

/// The small "Copying…" window: the item, a bar and Cancel.
private final class ProgressWindow: NSObject {
    private let title: String
    private let control: OperationControl
    private var panel: NSPanel?
    private let label = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()

    init(title: String, control: OperationControl) { self.title = title; self.control = control }

    func show() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 104), styleMask: [.titled], backing: .buffered, defer: false)
        p.title = title
        p.level = .floating
        p.hidesOnDeactivate = false
        let v = p.contentView!
        label.frame = NSRect(x: 18, y: 66, width: 324, height: 18); label.lineBreakMode = .byTruncatingMiddle
        bar.frame = NSRect(x: 18, y: 42, width: 324, height: 16); bar.isIndeterminate = false; bar.minValue = 0; bar.maxValue = 1
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.frame = NSRect(x: 252, y: 8, width: 92, height: 28); cancel.keyEquivalent = "\u{1b}"
        [label, bar, cancel].forEach { v.addSubview($0) }
        p.center()
        p.orderFrontRegardless()
        panel = p
    }
    func update(_ p: OperationProgress) {
        label.stringValue = p.item.lastPathComponent
        bar.doubleValue = p.total > 0 ? Double(p.completed) / Double(p.total) : 0
    }
    @objc private func cancel() { control.cancel() }
    func close() { panel?.orderOut(nil); panel = nil }
}

/// The floppy drive's pace (Maik, 4 December 2026): a copy to or from the disk takes as long as a
/// PC's 1.44 MB drive took, about 45 KB a second read and 30 KB written and a seek for every file,
/// so a full disk is written in some 50 seconds. The copy itself is done first (its questions come
/// at once); then the progress bar runs at the disk's pace with the head's sound, and the windows
/// show the result when it ends. Cancel stops there: what was copied stays, and a write to the disk
/// is put back whole by the drive.
enum FloppyPace {
    static let readPerSecond = 45_000.0, writePerSecond = 30_000.0, seekPerFile = 0.15
    /// Off for the tests, which copy to the disk and would wait the drive's time.
    nonisolated(unsafe) static var enabled = true

    /// true: onto the disk, false: off it, nil: the disk has no part in it.
    static func direction(_ items: [URL], into folder: URL) -> Bool? {
        FloppyLibrary.isOnFloppy(folder) ? true : items.contains(where: FloppyLibrary.isOnFloppy) ? false : nil
    }

    static func seconds(bytes: Int64, files: Int, write: Bool) -> Double {
        Double(bytes) / (write ? writePerSecond : readPerSecond) + Double(files) * seekPerFile
    }

    /// Every file in `items`, folders counted through, with its size.
    static func measure(_ items: [URL]) -> [(url: URL, size: Int64)] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        func size(_ u: URL) -> Int64 { Int64((try? u.resourceValues(forKeys: Set(keys)))?.fileSize ?? 0) }
        return items.flatMap { item -> [(url: URL, size: Int64)] in
            guard (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [(item, size(item))] }
            let all = FileManager.default.enumerator(at: item, includingPropertiesForKeys: keys)?.compactMap { $0 as? URL } ?? []
            return all.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }.map { ($0, size($0)) }
        }
    }

    /// Blocks for the drive's time, reporting progress; false when cancelled. Off the main thread.
    static func wait(_ files: [(url: URL, size: Int64)], write: Bool, control: OperationControl,
                     progress: (OperationProgress) -> Void) -> Bool {
        guard enabled, !files.isEmpty else { return true }
        let total = files.reduce(Int64(0)) { $0 + $1.size }
        let duration = seconds(bytes: total, files: files.count, write: write)
        DispatchQueue.main.async { FloppySound.shared.busy(true) }
        defer { DispatchQueue.main.async { FloppySound.shared.busy(false) } }
        let start = Date()
        while true {
            if control.isCancelled { return false }
            let frac = min(1, Date().timeIntervalSince(start) / duration)
            let done = Int64(Double(total) * frac)
            var sum: Int64 = 0
            let item = files.first { sum += $0.size; return sum >= done }?.url ?? files[files.count - 1].url
            progress(OperationProgress(item: item, completed: done, total: max(total, 1)))
            if frac >= 1 { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
}
