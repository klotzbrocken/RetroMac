import AppKit

/// One labelled disk in the box: a folder Application Support/RetroMac/Floppies/<id>/ with
/// disk.json (the label and the media profile) and files/ (what is on it: files and folders).
struct Floppy: Codable, Equatable, Identifiable {
    let id: UUID
    var label: String
    var profile = "pc-hd-1440"

    var folder: URL { FloppyLibrary.root.appendingPathComponent(id.uuidString, isDirectory: true) }
    var files: URL { folder.appendingPathComponent("files", isDirectory: true) }

    /// Everything on the disk, folders with what is in them.
    func contents() -> [FAT12.Node] { FAT12.nodes(in: files) ?? [] }
    var usage: FAT12.Usage { FAT12.usage(contents()) }

    /// `u`'s place on the disk as folder names from the root; nil when it isn't on this disk.
    func path(of u: URL) -> [String]? {
        let root = files.standardizedFileURL.pathComponents, p = u.standardizedFileURL.pathComponents
        guard p.count >= root.count, Array(p.prefix(root.count)) == root else { return nil }
        return Array(p.dropFirst(root.count))
    }
}

/// A formatted 3½-inch HD PC disk, as FAT12 lays it out: 2,880 sectors of 512 bytes, one boot
/// sector, two FATs of nine sectors, 14 sectors of root directory (224 entries), which leaves
/// 2,847 clusters of 512 bytes for files and folders. A folder is a file of 32-byte entries
/// itself: ".", "..", and one per name (more for a long one), in clusters of its own, so only
/// the root has the 224-entry limit. The free space shown and the check before a copy use the
/// same sums.
enum FAT12 {
    static let clusterSize: Int64 = 512
    static let clusters: Int64 = 2_847
    static let capacity: Int64 = clusters * clusterSize          // 1,457,664 bytes
    static let rootEntries = 224

    indirect enum Node: Equatable {
        case file(String, Int64)
        case folder(String, [Node])
        var name: String { switch self { case .file(let n, _), .folder(let n, _): return n } }
    }
    struct Usage: Equatable {
        var clusters: Int64, entries: Int
        var used: Int64 { clusters * FAT12.clusterSize }
        var free: Int64 { FAT12.capacity - used }
    }
    enum Verdict: Equatable { case ok, notEnoughSpace(name: String), directoryFull(name: String), unsupported(name: String) }

    static func clusters(for size: Int64) -> Int64 { (max(0, size) + clusterSize - 1) / clusterSize }

    /// Windows 95 writes a long-name entry for every 13 characters of a name that isn't plain
    /// upper-case 8.3, before the short entry itself.
    static func entries(for name: String) -> Int { isShortName(name) ? 1 : 1 + (name.utf16.count + 12) / 13 }

    static func isShortName(_ name: String) -> Bool {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789$%'-_@~`!(){}^#&")
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let base = parts.first, (1...8).contains(base.count) else { return false }
        let ext = parts.count == 2 ? parts[1] : ""
        guard ext.count <= 3, parts.count == 1 || !ext.isEmpty else { return false }
        return (base + ext).allSatisfy(allowed.contains)
    }

    /// The clusters a file or a folder takes, a folder's own entries included.
    static func clusters(_ n: Node) -> Int64 {
        switch n {
        case .file(_, let size): return clusters(for: size)
        case .folder(_, let kids):
            let own = Int64(2 + kids.reduce(0) { $0 + entries(for: $1.name) }) * 32
            return max(1, clusters(for: own)) + kids.reduce(0) { $0 + clusters($1) }
        }
    }

    /// The volume label takes one root entry of its own.
    static func usage(_ root: [Node]) -> Usage {
        Usage(clusters: root.reduce(0) { $0 + clusters($1) }, entries: 1 + root.reduce(0) { $0 + entries(for: $1.name) })
    }

    /// `adding` put into the folder at `path`; a name already there (FAT ignores case) is replaced.
    /// Nil when the folder isn't there.
    static func inserting(_ adding: [Node], at path: [String], into nodes: [Node]) -> [Node]? {
        guard let first = path.first else {
            let names = Set(adding.map { $0.name.uppercased() })
            return nodes.filter { !names.contains($0.name.uppercased()) } + adding
        }
        guard let i = nodes.firstIndex(where: { $0.name.uppercased() == first.uppercased() }), case .folder(let n, let kids) = nodes[i],
              let inner = inserting(adding, at: Array(path.dropFirst()), into: kids) else { return nil }
        var out = nodes; out[i] = .folder(n, inner)
        return out
    }

    /// The tree without the item at `path`.
    static func removing(_ path: [String], from nodes: [Node]) -> [Node] {
        guard let first = path.first else { return nodes }
        if path.count == 1 { return nodes.filter { $0.name.uppercased() != first.uppercased() } }
        return nodes.map { n in
            guard case .folder(let name, let kids) = n, name.uppercased() == first.uppercased() else { return n }
            return .folder(name, removing(Array(path.dropFirst()), from: kids))
        }
    }

    /// Whether all of `adding` fits into the folder at `path` beside what is there. All or
    /// nothing: the first item too many names the refusal.
    static func check(existing: [Node], adding: [Node], at path: [String] = []) -> Verdict {
        var tree = existing
        for n in adding {
            guard let t = inserting([n], at: path, into: tree) else { return .unsupported(name: n.name) }
            tree = t
            let u = usage(tree)
            if u.entries > rootEntries { return .directoryFull(name: n.name) }
            if u.clusters > clusters { return .notEnoughSpace(name: n.name) }
        }
        return .ok
    }

    // MARK: DOS names (Windows 3.1)

    /// DOS's 8.3 for a name: upper case, without the characters FAT refuses, eight and three; a
    /// long name that comes out taken gets a digit at the end of its base. A name that already is
    /// 8.3 only changes case, so a copy of it replaces its namesake as File Manager asked.
    static func dosName(_ name: String, taken: Set<String>) -> String {
        let up = name.uppercased()
        if isShortName(up) { return up }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789$%'-_@~`!(){}^#&")
        let dot = up.lastIndex(of: ".")
        var base = String((dot.map { up[..<$0] } ?? Substring(up)).filter(allowed.contains).prefix(8))
        let ext = String((dot.map { up[up.index(after: $0)...] } ?? "").filter(allowed.contains).prefix(3))
        if base.isEmpty { base = "FILE" }
        func make(_ b: String) -> String { ext.isEmpty ? b : b + "." + ext }
        var candidate = make(base), n = 1
        while taken.contains(candidate) {
            let digits = String(n)
            candidate = make(String(base.prefix(8 - digits.count)) + digits)
            n += 1
        }
        return candidate
    }

    /// `nodes` with every name in DOS form, unique in each folder; `taken`: the names already in
    /// the folder they go into.
    static func dosNodes(_ nodes: [Node], taken: Set<String>) -> [Node] {
        var used = Set(taken.map { $0.uppercased() })
        return nodes.map { n in
            let d = dosName(n.name, taken: used)
            used.insert(d)
            switch n {
            case .file(_, let size): return .file(d, size)
            case .folder(_, let kids): return .folder(d, dosNodes(kids, taken: []))
            }
        }
    }

    /// What is at `u` as nodes: a folder's contents, hidden files too (a copy takes them along).
    /// Nil when something can't go on a disk: a link or a package.
    static func nodes(in u: URL) -> [Node]? {
        let urls = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey], options: [])) ?? []
        var out: [Node] = []
        for c in urls { guard let n = node(c) else { return nil }; out.append(n) }
        return out
    }

    static func node(_ u: URL) -> Node? {
        let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey])
        if v?.isSymbolicLink == true || v?.isPackage == true { return nil }
        if v?.isRegularFile == true { return .file(u.lastPathComponent, Int64(v?.fileSize ?? 0)) }
        if v?.isDirectory == true, let kids = nodes(in: u) { return .folder(u.lastPathComponent, kids) }
        return nil
    }
}

/// The disks in the box, kept under Application Support.
enum FloppyLibrary {
    static var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("RetroMac/Floppies", isDirectory: true)
    static let changed = Notification.Name("floppyLibraryChanged")

    static func all() -> [Floppy] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return dirs.compactMap { d in
            (try? Data(contentsOf: d.appendingPathComponent("disk.json"))).flatMap { try? JSONDecoder().decode(Floppy.self, from: $0) }
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    @discardableResult
    static func create(label: String) throws -> Floppy {
        let disk = Floppy(id: UUID(), label: label)
        try FileManager.default.createDirectory(at: disk.files, withIntermediateDirectories: true)
        try save(disk)
        return disk
    }

    static func save(_ disk: Floppy) throws {
        try JSONEncoder().encode(disk).write(to: disk.folder.appendingPathComponent("disk.json"), options: .atomic)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Into the Trash, files and all, so a slip can be undone in the Finder. Not while it is written to.
    static func delete(_ disk: Floppy) throws {
        if FloppyDrive.shared.inserted?.id == disk.id {
            guard !FloppyDrive.shared.isWriting else {
                throw NSError(domain: "RetroMac", code: 21, userInfo: [NSLocalizedDescriptionKey: L("The disk is in use.")])
            }
            FloppyDrive.shared.eject()
        }
        try FileManager.default.trashItem(at: disk.folder, resultingItemURL: nil)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// A ZIP of the files, for passing on; the Finder's own archiving does the work.
    static func exportZIP(_ disk: Floppy, to target: URL) throws {
        var failure: Error?, coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: disk.files, options: .forUploading, error: &coordError) { zip in
            do { try FileManager.default.replaceSafely(target, with: zip) } catch { failure = error }
        }
        if let e = coordError ?? failure { throw e }
    }

    static func isOnFloppy(_ u: URL) -> Bool {
        u.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/")
    }
}

/// The one drive of the desktop in use and the disk in it. Nothing is remembered across a restart:
/// the disk is back in the box, the drive empty. A theme change ejects it.
final class FloppyDrive {
    static let shared = FloppyDrive()
    static let changed = Notification.Name("floppyDriveChanged")

    private(set) var inserted: Floppy?
    /// Whether the disk went into a Mac's drive: its eject is the motor's, whatever theme comes next.
    private var insertedInMac = false
    private var writes = 0
    private var ejectWhenIdle = false
    /// A disk put in while the one in the drive is written to: it goes in once that is done.
    private var insertWhenIdle: Floppy?
    /// What running copies will add, by folder: counted by `check` so two quick drops can't both
    /// take the same free space.
    private var pending: [(path: [String], nodes: [FAT12.Node])] = []
    var isWriting: Bool { writes > 0 }
    /// One write on the disk at a time; the next ones wait here, their room already held.
    private var writing = false
    private var queuedWrites: [() -> Void] = []
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in self?.eject() }
    }

    /// The themes whose machine had the drive (Konzept 23): Windows 3.1 to 2000 on a PC, the Falcon.
    static func driveLetter(forThemeID id: String?) -> String? {
        let ids: Set<String> = ["com.retromac.microsoft.windows30", "com.retromac.microsoft.windows31", "com.retromac.microsoft.windows95", "com.retromac.microsoft.windows98", "com.retromac.microsoft.gaming-pc-1999", "com.retromac.microsoft.windowsme",
                                "com.retromac.microsoft.windows-nt4-workstation", "com.retromac.microsoft.windows2000",
                                "com.retromac.atari.tos404"]
        return id.map(ids.contains) == true ? "A" : nil
    }
    /// The Macs with the 1.44 MB SuperDrive (Konzept 23, reference SE/30 and IIci): the disk sits
    /// on the Finder's desktop under the hard disk instead of behind a drive letter.
    static let macThemeIDs: Set<String> = ["com.retromac.apple.system6", "com.retromac.apple.system7-authentic"]
    static var isMacDesktop: Bool { macThemeIDs.contains(ThemeManager.shared.activeTheme?.config.id ?? "") }
    static var isAvailable: Bool { driveLetter(forThemeID: ThemeManager.shared.activeTheme?.config.id) != nil || isMacDesktop }

    func insert(_ disk: Floppy) {
        if writes > 0, inserted?.id != disk.id { insertWhenIdle = disk; ejectWhenIdle = true; return }
        let sameDisk = inserted?.id == disk.id
        inserted = disk
        ejectWhenIdle = false; insertWhenIdle = nil
        if !sameDisk { insertedInMac = Self.isMacDesktop; FloppySound.shared.insert() }
        NotificationCenter.default.post(name: Self.changed, object: nil)
        NotificationCenter.default.post(name: .fileOperationsDidChange, object: nil)
    }

    /// The disk in the drive got a new label.
    func relabelled(_ disk: Floppy) {
        guard inserted?.id == disk.id else { return }
        inserted = disk
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// Back into the box; a copy still running finishes first.
    func eject() {
        guard inserted != nil else { return }
        if writes > 0 { ejectWhenIdle = true; return }
        inserted = nil
        FloppySound.shared.eject(mac: insertedInMac)
        NotificationCenter.default.post(name: Self.changed, object: nil)
        NotificationCenter.default.post(name: .fileOperationsDidChange, object: nil)
        if let next = insertWhenIdle { insertWhenIdle = nil; insert(next) }
    }

    /// Whether `sources` may go into `folder` on the disk in the drive: files and folders, no links
    /// or packages, all of them fitting. `moving` items already on the disk leave their old place.
    func check(_ sources: [URL], into folder: URL, moving: Bool = false, dos: Bool = false) -> FAT12.Verdict {
        guard let disk = inserted, let path = disk.path(of: folder) else { return .ok }
        var adding: [FAT12.Node] = []
        var taken = FileOperations.names(in: folder)
        for u in sources {
            guard var n = FAT12.node(u) else { return .unsupported(name: u.lastPathComponent) }
            // A copy in its own folder gets a new name, as FileOperations gives it: no namesake replaced.
            if !moving, FileOperations.sameFolder(u.deletingLastPathComponent(), folder) {
                let name = FileNames.copyName(for: u, isFolder: FileOperations.isPlainFolder(u), existing: taken)
                taken.insert(name)
                switch n { case .file(_, let s): n = .file(name, s); case .folder(_, let k): n = .folder(name, k) }
            }
            adding.append(n)
        }
        if dos { adding = FAT12.dosNodes(adding, taken: Self.names(in: folder)) }
        var tree = disk.contents()
        for p in pending { tree = FAT12.inserting(p.nodes, at: p.path, into: tree) ?? tree }
        if moving { for u in sources { if let p = disk.path(of: u) { tree = FAT12.removing(p, from: tree) } } }
        return FAT12.check(existing: tree, adding: adding, at: path)
    }

    /// Whether a new empty folder, or an item renamed, still fits: a longer name can take more
    /// directory entries, in the root's 224 or a cluster more for a folder.
    func check(newFolder name: String, in folder: URL) -> FAT12.Verdict {
        guard let disk = inserted, let path = disk.path(of: folder) else { return .ok }
        return FAT12.check(existing: disk.contents(), adding: [.folder(name, [])], at: path)
    }
    func check(rename item: URL, to name: String) -> FAT12.Verdict {
        guard let disk = inserted, let p = disk.path(of: item), let node = FAT12.node(item) else { return .ok }
        let renamed: FAT12.Node
        switch node { case .file(_, let s): renamed = .file(name, s); case .folder(_, let k): renamed = .folder(name, k) }
        return FAT12.check(existing: FAT12.removing(p, from: disk.contents()), adding: [renamed], at: Array(p.dropLast()))
    }

    static func names(in folder: URL) -> Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.uppercased() })
    }

    /// How many bytes `sources` overrun the disk by in `folder`: the Finder's "additional K".
    func overrun(_ sources: [URL], into folder: URL) -> Int64 {
        guard let disk = inserted, let path = disk.path(of: folder),
              let tree = FAT12.inserting(sources.compactMap(FAT12.node), at: path, into: disk.contents()) else { return 0 }
        return max(0, FAT12.usage(tree).used - FAT12.capacity)
    }

    /// The names a Windows 3.1 copy into `folder` would change, old and new, the top level only.
    func renames(_ sources: [URL], into folder: URL) -> [(from: String, to: String)] {
        var used = Self.names(in: folder)
        return sources.compactMap { u in
            let d = FAT12.dosName(u.lastPathComponent, taken: used)
            used.insert(d)
            return d == u.lastPathComponent.uppercased() ? nil : (u.lastPathComponent, d)
        }
    }

    /// A copied item and everything in it renamed to 8.3 in place, the same names `renames` showed;
    /// returns where the item is now.
    @discardableResult
    static func makeDOSNames(_ u: URL) -> URL {
        let fm = FileManager.default
        var item = u
        let d = FAT12.dosName(u.lastPathComponent, taken: names(in: u.deletingLastPathComponent()).subtracting([u.lastPathComponent.uppercased()]))
        if d != u.lastPathComponent {
            let target = u.deletingLastPathComponent().appendingPathComponent(d)
            // Through a temporary name: a change of case alone is no move on a case-insensitive disk.
            let tmp = u.deletingLastPathComponent().appendingPathComponent(".dosname-" + UUID().uuidString)
            if (try? fm.moveItem(at: u, to: tmp)) != nil, (try? fm.moveItem(at: tmp, to: target)) != nil { item = target }
            else if fm.fileExists(atPath: tmp.path) { try? fm.moveItem(at: tmp, to: u) }
        }
        if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            for c in (try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? [] { makeDOSNames(c) }
        }
        return item
    }

    /// Copies (or, within the disk, moves) into `folder` after `check` said yes; the caller shows
    /// a refusal in its own system's words.
    /// `dos`: Windows 3.1 writing, every name made 8.3 afterwards, as `renames` previews it.
    /// All or nothing: the disk as it was is kept aside, and a copy cancelled or failed half-way
    /// puts it back, so the disk always holds its last complete state (Konzept 23). Writes to the
    /// disk run one after another, each with its own snapshot, so putting one back never takes
    /// another's files; a disk that can't be kept aside is not written to.
    func write(_ sources: [URL], into folder: URL, move: Bool = false, dos: Bool = false, done: ((OperationOutcome) -> Void)? = nil) {
        guard !sources.isEmpty, let disk = inserted, let path = disk.path(of: folder),
              check(sources, into: folder, moving: move, dos: dos) == .ok else { return }
        writes += 1
        let reservation = move ? [] : sources.compactMap(FAT12.node)
        pending.append((path, reservation))
        let job = { [weak self] in
            guard let self else { return }
            let finished: (OperationOutcome) -> Void = { o in
                if let i = self.pending.firstIndex(where: { $0.path == path && $0.nodes == reservation }) { self.pending.remove(at: i) }
                self.writing = false
                self.writes -= 1
                done?(o)
                if let next = self.queuedWrites.first { self.queuedWrites.removeFirst(); next() }
                else if self.writes == 0, self.ejectWhenIdle { self.ejectWhenIdle = false; self.eject() }
            }
            self.writing = true
            let snapshot: URL
            do { try Self.restoreLeftover(disk); snapshot = try Self.snapshot(disk) } catch {
                let a = NSAlert(); a.alertStyle = .warning
                a.messageText = L("The disk could not be written to.")
                a.informativeText = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true); a.runModal()
                finished(OperationOutcome(failure: .failed(folder, error.localizedDescription))); return
            }
            FloppySound.shared.accessDisk()   // one job, one access, after the check said yes
            // Runs before FileOps records the write for undo (Audit 68 P2-01): a write put back
            // leaves nothing to undo, and undo knows the 8.3 names.
            let wrote: (OperationOutcome) -> OperationOutcome = { o in
                var o = o
                if o.failure == nil {
                    Self.discard(snapshot)   // confirmed before the names change
                    if dos {
                        o.changes = o.changes.map { c in
                            switch c {
                            case .created(let u, let id): .created(Self.makeDOSNames(u), id: id)
                            case .moved(let from, let to, let id): .moved(from: from, to: Self.makeDOSNames(to), id: id)
                            case .trashed: c
                            }
                        }
                    }
                    return o
                }
                if (try? Self.restore(disk, from: snapshot)) == nil {
                    // The snapshot stays: the next write puts it back first or isn't done at all.
                    let a = NSAlert(); a.alertStyle = .warning
                    a.messageText = L("The disk could not be put back as it was.")
                    a.informativeText = L("It is put back before anything else is written to it.")
                    NSApp.activate(ignoringOtherApps: true); a.runModal()
                }
                o.changes = []
                return o
            }
            move ? FileOps.shared.move(sources, to: folder, floppyChecked: true, confirm: wrote, done: finished)
                 : FileOps.shared.copy(sources, to: folder, floppyChecked: true, confirm: wrote, done: finished)
        }
        if writing { queuedWrites.append(job) } else { job() }
    }

    /// A copy of the disk's files beside them (1.44 MB at most), one per write. It is made under a
    /// working name and takes a `.snapshot-` name only once whole (Audit 68 P1-02).
    static func snapshot(_ disk: Floppy) throws -> URL {
        let id = UUID().uuidString
        let work = disk.folder.appendingPathComponent(".partial-snapshot-\(id)", isDirectory: true)
        let u = disk.folder.appendingPathComponent(".snapshot-\(id)", isDirectory: true)
        do {
            try FileManager.default.copyItem(at: disk.files, to: work)
            try FileManager.default.moveItem(at: work, to: u)
        } catch { try? FileManager.default.removeItem(at: work); throw error }
        return u
    }

    /// After a write that succeeded: the snapshot is renamed out of reach first, so one that can't
    /// be removed is never put back over the newer disk.
    static func discard(_ snapshot: URL) {
        let gone = snapshot.deletingLastPathComponent().appendingPathComponent(".obsolete-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.removeItem(at: (try? FileManager.default.moveItem(at: snapshot, to: gone)) == nil ? snapshot : gone)
    }

    /// A snapshot left by a write that failed and couldn't be put back, put back now; throws if
    /// it still can't be, or the disk can't be looked at, or there are several, so nothing is
    /// written over a half-changed disk and no kept state is lost. Half-made and confirmed-old
    /// ones are cleared: the disk wasn't written while one was made.
    static func restoreLeftover(_ disk: Floppy) throws {
        let all = try FileManager.default.contentsOfDirectory(at: disk.folder, includingPropertiesForKeys: nil)
        for u in all where u.lastPathComponent.hasPrefix(".partial-snapshot-") || u.lastPathComponent.hasPrefix(".obsolete-") {
            try? FileManager.default.removeItem(at: u)
        }
        let left = all.filter { $0.lastPathComponent.hasPrefix(".snapshot-") }
        guard let only = left.first else { return }
        guard left.count == 1 else {
            throw NSError(domain: "RetroMac", code: 22, userInfo: [NSLocalizedDescriptionKey:
                String(format: L("The disk holds several earlier states. They are kept in %@; nothing is written to the disk until only one is left."), disk.folder.path)])
        }
        try restore(disk, from: only)
    }

    /// The files as the snapshot kept them.
    static func restore(_ disk: Floppy, from snapshot: URL) throws {
        _ = try FileManager.default.replaceItemAt(disk.files, withItemAt: snapshot)
        NotificationCenter.default.post(name: .fileOperationsDidChange, object: nil)
    }
}
