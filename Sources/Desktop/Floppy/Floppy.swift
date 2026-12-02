import AppKit

/// One labelled disk in the box: a folder Application Support/RetroMac/Floppies/<id>/ with
/// disk.json (the label and the media profile) and files/ (what is on it, plain files only).
struct Floppy: Codable, Equatable, Identifiable {
    let id: UUID
    var label: String
    var profile = "pc-hd-1440"

    var folder: URL { FloppyLibrary.root.appendingPathComponent(id.uuidString, isDirectory: true) }
    var files: URL { folder.appendingPathComponent("files", isDirectory: true) }

    /// Name and size of every file on the disk.
    func contents() -> [FAT12.Entry] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: files, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])) ?? []
        return urls.map { FAT12.Entry(name: $0.lastPathComponent, size: Int64((try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)) }
    }
    var usage: FAT12.Usage { FAT12.usage(contents()) }
}

/// A formatted 3½-inch HD PC disk, as FAT12 lays it out: 2,880 sectors of 512 bytes, one boot
/// sector, two FATs of nine sectors, 14 sectors of root directory (224 entries), which leaves
/// 2,847 clusters of 512 bytes for files. The free space shown and the check before a copy use
/// the same sums.
enum FAT12 {
    static let clusterSize: Int64 = 512
    static let clusters: Int64 = 2_847
    static let capacity: Int64 = clusters * clusterSize          // 1,457,664 bytes
    static let rootEntries = 224

    struct Entry: Equatable { let name: String; let size: Int64 }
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

    /// The volume label takes one root entry of its own.
    static func usage(_ files: [Entry]) -> Usage {
        Usage(clusters: files.reduce(0) { $0 + clusters(for: $1.size) },
              entries: 1 + files.reduce(0) { $0 + entries(for: $1.name) })
    }

    /// Whether all of `adding` fits beside `existing`; a file of the same name (FAT ignores case)
    /// is replaced and gives its clusters back. All or nothing: one file too many refuses the lot.
    static func check(existing: [Entry], adding: [Entry]) -> Verdict {
        let replaced = Set(adding.map { $0.name.uppercased() })
        var files = existing.filter { !replaced.contains($0.name.uppercased()) }
        for e in adding {
            files.append(e)
            let u = usage(files)
            if u.entries > rootEntries { return .directoryFull(name: e.name) }
            if u.clusters > clusters { return .notEnoughSpace(name: e.name) }
        }
        return .ok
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

    /// Into the Trash, files and all, so a slip can be undone in the Finder.
    static func delete(_ disk: Floppy) throws {
        if FloppyDrive.shared.inserted?.id == disk.id { FloppyDrive.shared.eject() }
        try FileManager.default.trashItem(at: disk.folder, resultingItemURL: nil)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// A ZIP of the files, for passing on; the Finder's own archiving does the work.
    static func exportZIP(_ disk: Floppy, to target: URL) throws {
        var failure: Error?, coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: disk.files, options: .forUploading, error: &coordError) { zip in
            do {
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.copyItem(at: zip, to: target)
            } catch { failure = error }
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
    private var writes = 0
    private var ejectWhenIdle = false
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in self?.eject() }
    }

    /// The themes whose machine had the drive (Konzept 23): Windows 95 to 2000 on a PC, the Falcon.
    static func driveLetter(forThemeID id: String?) -> String? {
        let ids: Set<String> = ["com.retromac.microsoft.windows95", "com.retromac.microsoft.windows98", "com.retromac.microsoft.windowsme",
                                "com.retromac.microsoft.windows-nt4-workstation", "com.retromac.microsoft.windows2000",
                                "com.retromac.atari.tos404"]
        return id.map(ids.contains) == true ? "A" : nil
    }
    static var isAvailable: Bool { driveLetter(forThemeID: ThemeManager.shared.activeTheme?.config.id) != nil }

    func insert(_ disk: Floppy) {
        inserted = disk
        ejectWhenIdle = false
        CrashSound.shared.playFloppySeek(seconds: 0.5)
        NotificationCenter.default.post(name: Self.changed, object: nil)
        NotificationCenter.default.post(name: .fileOperationsDidChange, object: nil)
    }

    /// Back into the box; a copy still running finishes first.
    func eject() {
        guard inserted != nil else { return }
        if writes > 0 { ejectWhenIdle = true; return }
        inserted = nil
        NotificationCenter.default.post(name: Self.changed, object: nil)
        NotificationCenter.default.post(name: .fileOperationsDidChange, object: nil)
    }

    /// Whether `sources` may go onto the disk in the drive: plain files only, all of them fitting.
    func check(_ sources: [URL]) -> FAT12.Verdict {
        guard let disk = inserted else { return .ok }
        var adding: [FAT12.Entry] = []
        for u in sources {
            let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard v?.isRegularFile == true, v?.isSymbolicLink != true else { return .unsupported(name: u.lastPathComponent) }
            adding.append(FAT12.Entry(name: u.lastPathComponent, size: Int64(v?.fileSize ?? 0)))
        }
        return FAT12.check(existing: disk.contents(), adding: adding)
    }

    /// Copies onto the disk after `check` said yes; the caller shows a refusal in its own system's words.
    func write(_ sources: [URL], done: ((OperationOutcome) -> Void)? = nil) {
        guard let disk = inserted, check(sources) == .ok else { return }
        writes += 1
        CrashSound.shared.playFloppySeek(seconds: 0.4)
        FileOps.shared.copy(sources, to: disk.files) { [weak self] o in
            guard let self else { return }
            self.writes -= 1
            if self.writes == 0, self.ejectWhenIdle { self.ejectWhenIdle = false; self.eject() }
            done?(o)
        }
    }
}
