import AppKit

/// What a folder's window shows under Copland D11E4: its objects, how the read went, and what its
/// volume holds and has free. Read off the main thread (document 74, P1.1).
struct CoplandFolder {
    /// `failed` covers everything that is neither a refusal nor a place that is gone.
    enum State: String { case loading, ok, denied, gone, failed }
    struct Item: Equatable {
        let url: URL
        /// The name as the Finder shows it; the file's own name is `url.lastPathComponent`.
        let name: String
        let isFolder: Bool
        /// The theme's picture: folder, harddrive, generic (a program) or document.
        let icon: String
        var bundleID: String?
    }
    let url: URL
    var title: String
    var state: State
    var message = ""
    var items: [Item] = []
    /// Both from one basis, so they add up to the volume's size; nil when the volume does not say.
    var volume: (used: Int64, free: Int64)?
    var writable = false
    /// The volume the folder lies on, to tell an ejected disk from an empty folder left in its place.
    var device: dev_t?

    /// The one spelling of a place: links resolved, as the volume writes it. A place that is gone
    /// keeps the spelling it came with.
    static func canonicalPath(_ url: URL) -> String {
        (try? url.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? url.standardizedFileURL.path
    }

    static func read(_ url: URL, device expected: dev_t? = nil) -> CoplandFolder {
        let fm = FileManager.default
        var folder = CoplandFolder(url: url, title: fm.displayName(atPath: url.path), state: .ok)
        var info = stat()
        if stat(url.path, &info) == 0 { folder.device = info.st_dev }
        if let expected, let now = folder.device, now != expected { return folder.stopped(.gone) }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isVolumeKey]
        do {
            folder.items = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]).map { child in
                var v = try? child.resourceValues(forKeys: keys)
                if v?.isSymbolicLink == true { v = try? child.resolvingSymlinksInPath().resourceValues(forKeys: keys) }
                let plain = v?.isDirectory == true && v?.isPackage != true
                let app = v?.isPackage == true && child.pathExtension.lowercased() == "app"
                return Item(url: child, name: fm.displayName(atPath: child.path), isFolder: plain,
                            icon: plain ? (v?.isVolume == true ? "harddrive" : "folder") : app ? "generic" : "document",
                            bundleID: app ? Bundle(url: child)?.bundleIdentifier : nil)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch {
            return folder.stopped(state(of: error as NSError), error.localizedDescription)
        }
        folder.volume = volume(of: url)
        let readOnly = (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
        folder.writable = !readOnly && access(url.path, W_OK) == 0
        if folder.items.isEmpty { folder.message = "This folder is empty." }
        return folder
    }

    private func stopped(_ state: State, _ reason: String = "") -> CoplandFolder {
        var f = self
        f.state = state; f.items = []; f.volume = nil; f.writable = false
        switch state {
        case .denied: f.message = "RetroMac is not allowed to look into \u{201C}\(title)\u{201D}. Nothing was changed."
        case .gone: f.message = "\u{201C}\(title)\u{201D} could not be found. The disk may have been ejected, or the folder moved."
        default: f.message = "\u{201C}\(title)\u{201D} could not be opened. \(reason)"
        }
        return f
    }

    /// A refusal, a place that is gone, or something else, from the error the read ended with.
    static func state(of error: NSError) -> State {
        let posix = error.domain == NSPOSIXErrorDomain ? error.code : (error.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? $0.code : nil }
        if let posix {
            if [Int(EACCES), Int(EPERM)].contains(posix) { return .denied }
            if [Int(ENOENT), Int(ENXIO), Int(ENODEV), Int(ESTALE)].contains(posix) { return .gone }
        }
        switch error.code {
        case NSFileReadNoPermissionError where error.domain == NSCocoaErrorDomain: return .denied
        case NSFileReadNoSuchFileError where error.domain == NSCocoaErrorDomain, NSFileNoSuchFileError where error.domain == NSCocoaErrorDomain: return .gone
        default: return .failed
        }
    }

    /// The target volume's values. What is free counts what macOS can make free, as the Finder
    /// does; a volume that does not say that (exFAT, most servers) gives its plain free space.
    static func volume(of url: URL) -> (used: Int64, free: Int64)? {
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity.map(Int64.init), total > 0 else { return nil }
        let important = v.volumeAvailableCapacityForImportantUsage ?? 0
        guard let free = important > 0 ? important : v.volumeAvailableCapacity.map(Int64.init) else { return nil }
        return (max(0, total - free), min(free, total))
    }
    /// "111.7 MB in disk" in the unit that fits; a dash for what is not known.
    static func size(_ bytes: Int64?) -> String {
        bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "\u{2014}"
    }

    /// Makes the folder `target`, or gives `old` that name; nil once done, else why not. What is
    /// there already is never written over.
    static func name(_ target: URL, from old: URL?) -> String? {
        if let old { return FileOperations().rename(old, to: target.lastPathComponent).failure?.message }
        do { try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false); return nil }
        catch CocoaError.fileWriteFileExists { return OperationFailure.alreadyExists(target).message }
        catch { return OperationFailure.failed(target, error.localizedDescription).message }
    }

    /// A selected icon as D11E4 drew it: half the brightness, a colour's saturation halfway to full,
    /// what is see-through left so. The page's `copShade` does the same.
    static func darkened(_ image: NSImage) -> NSImage {
        let out = NSImage(size: image.size)
        for rep in image.representations {
            guard let cg = rep.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cg.width, pixelsHigh: cg.height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: cg.width * 4, bitsPerPixel: 32),
                  let ctx = NSGraphicsContext(bitmapImageRep: b)?.cgContext, let px = b.bitmapData else { continue }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            ctx.flush()
            for i in stride(from: 0, to: cg.width * cg.height * 4, by: 4) {
                let c = (0..<3).map { Double(px[i + $0]) }, hi = c.max()!, lo = c.min()!
                let s = hi > 0 ? (hi - lo) / hi : 0, t = min(3 * s, (1 + s) / 2)
                for k in 0..<3 { px[i + k] = UInt8(hi / 2 * (1 - (hi > lo ? (hi - c[k]) / (hi - lo) : 0) * t)) }
            }
            b.size = rep.size
            out.addRepresentation(b)
        }
        return out
    }

    /// What an object stands for: the folder or file behind an alias or a link, without asking for
    /// a password or mounting anything.
    static func target(of url: URL) -> (url: URL, isFolder: Bool) {
        var u = url
        if (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true,
           let real = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) { u = real }
        return (u, FileOperations.isPlainFolder(u))
    }

    /// The page's `setFolder` argument. `images`: the programs' pictures known already.
    func json(icons: [String: String], images: [String: String], select: String?, moved: [String: String]) -> String? {
        let list: [[String: Any]] = items.map { i in
            var d: [String: Any] = ["path": i.url.path, "name": i.name, "file": i.url.lastPathComponent, "icon": i.icon]
            if let b = i.bundleID, let img = images[b] { d["img"] = img }
            return d
        }
        let all: [String: Any] = ["path": url.path, "state": state.rawValue, "message": message, "writable": writable, "items": list, "icons": icons,
                                  "used": Self.size(volume?.used) + " in disk", "free": Self.size(volume?.free) + " available",
                                  "select": select ?? "", "moved": moved]
        return (try? JSONSerialization.data(withJSONObject: all)).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// Copland's own File menu and its keys, for the Applications window, the folders and the theme's
/// other windows while one of them is in front (document 74, P1.5). On the desktop and in every
/// program the bar goes on showing that program's menus.
enum CoplandMenus {
    static let titles = ["File"]

    /// A window the theme drew itself.
    static func owns(_ window: NSWindow?) -> Bool {
        guard PlatinumBar.isCopland, let window else { return false }
        return window is AboutWindow || folderWindow(window) != nil
    }
    static func folderWindow(_ window: NSWindow?) -> AppFolderController? {
        guard let window else { return nil }
        return AppFolderController.shared.window === window ? .shared : AppFolderController.folders.values.first { $0.window === window }
    }

    static func items(for window: NSWindow? = NSApp.keyWindow) -> [PlatinumMenuItem] {
        let f = folderWindow(window)
        let chosen = f?.selectedPath != nil, naming = f?.isNaming == true, change = f?.canChange == true && !naming
        return [.action("New Folder", dimmed: !change, shortcut: "⌘N") { f?.newFolder() },
                .action("Open", dimmed: !chosen || naming, shortcut: "⌘O") { f?.openSelection() },
                .action("Rename", dimmed: !chosen || !change) { f?.renameSelection() },
                .action("Show in Finder", dimmed: f == nil || naming) { f?.showInFinder() },
                .separator(),
                .action("Find\u{2026}", shortcut: "⌘F") { NSWorkspace.shared.showSearchResults(forQueryString: "") },
                .separator(),
                .action("Close Window", dimmed: window == nil, shortcut: "⌘W") { if let f { f.close() } else { window?.close() } }]
    }

    /// The menu row that shows ⌘ and this key runs, as a click on it would.
    static func keyEquivalent(_ e: NSEvent, in window: NSWindow) -> Bool {
        guard owns(window), e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
              let c = e.charactersIgnoringModifiers, let row = items(for: window).first(where: { $0.shortcut == "⌘" + c.uppercased() }) else { return false }
        if !row.dimmed, case .action(let run) = row.kind { run() }
        return true
    }
}
