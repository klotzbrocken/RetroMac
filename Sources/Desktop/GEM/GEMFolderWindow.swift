import AppKit

/// Drive A on the Falcon desktop: the same disks as the PC themes' A:, in GEM's words.
enum GEMFloppy {
    /// The disk in the drive opens in its window; an empty drive answers as TOS did, and Retry looks again.
    static func open(on screen: NSScreen?) {
        if FloppyDrive.shared.inserted != nil { FloppySound.shared.accessDisk(); GEMFolderWindowController.shared.show(on: screen); return }
        // The busy bee and the head searching first, then TOS's own critical-error alert, word for
        // word (EmuTOS aes/gem.rsc): Cancel first and default.
        FloppySound.shared.searchEmpty([GEMCursors.cursor(GEMCursors.busy)], rest: GEMCursors.cursor(GEMCursors.arrow)) {
            GEMDialog.show([.text("Drive A: is not responding."), .text("Please check the disk drive,"), .text("or insert a disk.")],
                           buttons: ["Cancel", "Retry"]) { if $0 == 1 { open(on: screen) } }
        }
    }

    /// Into `folder` on the disk (its root when nil) only what fits, all of it or nothing; within
    /// the disk a drag moves.
    static func copy(_ urls: [URL], into folder: URL? = nil) {
        guard let to = folder ?? FloppyDrive.shared.inserted?.files else { return }
        let move = urls.allSatisfy(FloppyLibrary.isOnFloppy)
        let lines: [GEMDialog.Line]
        switch FloppyDrive.shared.check(urls, into: to, moving: move) {
        case .ok: FloppyDrive.shared.write(urls, into: to, move: move); return
        // The desktop's own alert (EmuTOS desk/desktop.rsc); a full root directory is no room either.
        case .notEnoughSpace, .directoryFull: lines = [.text("Drive A: does not have"), .text("enough room for this"), .text("operation.")]
        case .unsupported(let n): lines = [.text("\(short(n)) is a link"), .text("or a package, which a disk"), .text("can't hold.")]
        }
        GEMDialog.show(lines, buttons: ["OK"])
    }

    private static func short(_ name: String) -> String { name.count > 24 ? String(name.prefix(23)) + "…" : name }
}

final class GEMFolderWindowController {
    static let shared = GEMFolderWindowController()
    private var window: GEMWindow?
    private var observers: [NSObjectProtocol] = []
    var view: GEMFolderView? { window?.contentView as? GEMFolderView }

    private init() {
        let nc = NotificationCenter.default
        observers = [FloppyDrive.changed, .fileOperationsDidChange].map {
            nc.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                if FloppyDrive.shared.inserted == nil { self?.close() } else { self?.view?.reload() }
            }
        }
    }

    func show(on screen: NSScreen?) {
        let screen = screen ?? NSScreen.screens.first ?? NSScreen.main!
        if window == nil {
            let f = screen.frame
            let size = NSSize(width: min(640, f.width - 240), height: min(380, f.height - 220))
            let frame = NSRect(x: f.minX + 220, y: f.maxY - 160 - size.height, width: size.width, height: size.height)
            let w = GEMWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.hasShadow = false
            w.minSize = NSSize(width: 320, height: 240)
            w.title = "A:\\*.*"
            w.contentView = GEMFolderView(frame: NSRect(origin: .zero, size: frame.size))
            window = w
        }
        view?.reload()
        window?.title = view?.title ?? "A:\\*.*"
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.orderOut(nil) }
    var isVisible: Bool { window?.isVisible == true }
}

/// The disk's window in GEM's furniture, as APPS wears it: the close box, the title bar with the
/// path, the full box, the info line with the bytes used, scroll arrows and stippled tracks, the
/// size box; the files as icons. Files dragged in are copied onto the disk, files
/// dragged out copied off it; Delete throws the selected one away after asking.
final class GEMFolderView: GEMView {
    private(set) var files: [URL] = []
    private var selected: URL? { didSet { needsDisplay = true } }
    private var scrollY: CGFloat = 0
    /// The folder shown: the disk's root, or a folder on it.
    private(set) var folder: URL?
    private var savedFrame: NSRect?
    private var images: [String: NSImage] = [:]
    private var observers: [NSObjectProtocol] = []
    static let g: CGFloat = 20

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] note in
                if (note.object as? NSWindow) === self?.window { self?.needsDisplay = true }
            })
        }
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// TOS's path in the title bar: A:\ and the folders down to the one shown.
    var title: String {
        let path = folder.flatMap { FloppyDrive.shared.inserted?.path(of: $0) } ?? []
        return "A:\\" + path.map { $0 + "\\" }.joined() + "*.*"
    }

    func reload() {
        if let f = folder, FloppyDrive.shared.inserted?.path(of: f) == nil || !FileManager.default.fileExists(atPath: f.path) { folder = nil }
        let dir = folder ?? FloppyDrive.shared.inserted?.files
        files = dir.map { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] }?
            .sorted { a, b in
                let fa = Self.isFolder(a), fb = Self.isFolder(b)
                return fa != fb ? fa : a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
            } ?? []
        if let s = selected, !files.contains(s) { selected = nil }
        clampScroll()
        needsDisplay = true
    }

    // MARK: Geometry (units)

    private var g: CGFloat { Self.g }
    private var W: CGFloat { bounds.width }
    private var H: CGFloat { bounds.height }
    var closeBox: NSRect { NSRect(x: 0, y: 0, width: g, height: g) }
    var fullBox: NSRect { NSRect(x: W - g, y: 0, width: g, height: g) }
    var titleBar: NSRect { NSRect(x: g - 1, y: 0, width: W - 2 * g + 2, height: g) }
    var infoLine: NSRect { NSRect(x: 0, y: g - 1, width: W, height: 20) }
    var contentBox: NSRect { NSRect(x: 0, y: infoLine.maxY - 1, width: W - g + 1, height: H - infoLine.maxY + 1 - g + 1) }
    var content: NSRect { contentBox.insetBy(dx: 1, dy: 1) }
    var upBox: NSRect { NSRect(x: W - g, y: contentBox.minY, width: g, height: g) }
    var downBox: NSRect { NSRect(x: W - g, y: H - 2 * g + 1, width: g, height: g) }
    var vTrack: NSRect { NSRect(x: W - g, y: upBox.maxY - 1, width: g, height: downBox.minY - upBox.maxY + 2) }
    var leftBox: NSRect { NSRect(x: 0, y: H - g, width: g, height: g) }
    var rightBox: NSRect { NSRect(x: W - 2 * g + 1, y: H - g, width: g, height: g) }
    var hTrack: NSRect { NSRect(x: leftBox.maxX - 1, y: H - g, width: rightBox.minX - leftBox.maxX + 2, height: g) }
    var sizeBox: NSRect { NSRect(x: W - g, y: H - g, width: g, height: g) }

    private var columns: Int { max(1, Int(content.width / GEMChrome.cellW)) }
    /// The icons wrap at the window's width, so only the height scrolls.
    var contentHeight: CGFloat { CGFloat((files.count + columns - 1) / columns) * GEMChrome.cellH + 6 }
    var vThumb: NSRect { GEMChrome.thumb(in: vTrack, vertical: true, total: contentHeight, visible: content.height, offset: scrollY, minimum: g) }

    private func clampScroll() { scrollY = max(0, min(scrollY, contentHeight - content.height)) }
    private func scrollBy(_ dy: CGFloat) { scrollY += dy; clampScroll(); needsDisplay = true }

    private func layout(_ i: Int) -> GEMChrome.IconLayout {
        let cell = NSRect(x: content.minX + CGFloat(i % columns) * GEMChrome.cellW, y: content.minY + 4 + CGFloat(i / columns) * GEMChrome.cellH - scrollY,
                          width: GEMChrome.cellW, height: GEMChrome.cellH)
        return GEMChrome.iconLayout(cell: cell, name: files[i].lastPathComponent, isApp: false)
    }

    static func isFolder(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }

    /// Opens a folder in place, as TOS did; the close box goes back up.
    func enter(_ u: URL?) { folder = u; scrollY = 0; selected = nil; reload(); window?.title = title }
    func up() {
        guard let f = folder, let root = FloppyDrive.shared.inserted?.files else { GEMFolderWindowController.shared.close(); return }
        let parent = f.deletingLastPathComponent()
        enter(parent.standardizedFileURL.path == root.standardizedFileURL.path ? nil : parent)
    }
    /// File ▸ New Folder…: named in TOS's dialog, made in the folder shown if the disk has room.
    func newFolder() {
        guard let here = folder ?? FloppyDrive.shared.inserted?.files else { return }
        GEMDialog.askFolderName { name in
            guard let name else { return }
            guard !FileManager.default.fileExists(atPath: here.appendingPathComponent(name).path) else {
                GEMDialog.show([.text("A folder or file named"), .text(name), .text("already exists.")], buttons: ["OK"]); return
            }
            guard FloppyDrive.shared.check(newFolder: name, in: here) == .ok else {
                GEMDialog.show([.text("Drive A: does not have"), .text("enough room for this"), .text("operation.")], buttons: ["OK"]); return
            }
            FloppySound.shared.accessDisk()
            FileOps.shared.newFolder(in: here, base: name)
        }
    }

    private func open(_ u: URL) { if Self.isFolder(u) { enter(u) } else { NSWorkspace.shared.open(u) } }

    private func picture(_ u: URL, selected: Bool) -> NSImage? {
        let isText = ["txt", "md", "rtf", "csv", "log"].contains(u.pathExtension.lowercased())
        let file = (Self.isFolder(u) ? "folder" : isText ? "text" : "document") + (selected ? "_sel" : "") + ".png"
        if let i = images[file] { return i }
        let i = ThemeManager.shared.activeTheme?.iconResource(file).flatMap { NSImage(contentsOf: $0) }
        images[file] = i
        return i
    }

    /// TOS's info line: "1234 bytes used in 3 items."
    var info: String {
        let used = files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return "\(used) bytes used in \(files.count) item\(files.count == 1 ? "" : "s")."
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .none
        let active = window?.isKeyWindow == true
        let ink: NSColor = active ? .black : .white
        gadget(closeBox); GEMChrome.bitmap(GEMChrome.closeMark, at: NSPoint(x: closeBox.midX - 3, y: closeBox.midY - 5), color: ink)
        gadget(fullBox); GEMChrome.bitmap(GEMChrome.fullMark, at: NSPoint(x: fullBox.midX - 3, y: fullBox.midY - 6), color: ink)
        gadget(titleBar)
        GEMChrome.text(title, at: NSPoint(x: (titleBar.midX - GEMChrome.textWidth(title) / 2).rounded(), y: titleBar.minY + 2), color: ink)
        NSColor.white.setFill(); infoLine.fill(); GEMChrome.outline(infoLine)
        GEMChrome.text(info, at: NSPoint(x: infoLine.minX + 8, y: infoLine.minY + 2), color: active ? .black : GEMChrome.shade)
        NSColor.white.setFill(); contentBox.fill(); GEMChrome.outline(contentBox)
        NSGraphicsContext.current?.saveGraphicsState()
        content.intersection(dirtyRect).clip()
        for (i, u) in files.enumerated() {
            let l = layout(i)
            guard l.frame.intersects(dirtyRect) else { continue }
            let sel = u == selected
            GEMChrome.drawIcon(picture(u, selected: sel), letter: nil, layout: l, selected: sel)
        }
        NSGraphicsContext.current?.restoreGraphicsState()
        for (box, dir) in [(upBox, 0), (downBox, 1), (leftBox, 2), (rightBox, 3)] { gadget(box); GEMChrome.scrollArrow(box, dir, ink) }
        GEMChrome.track(vTrack, thumb: vThumb)
        GEMChrome.track(hTrack, thumb: hTrack)   // nothing to scroll sideways: the slider fills its track
        gadget(sizeBox)
        GEMChrome.bitmap(["#######", "#.....#", "#.....#", "#..####", "#..#..#", "#..#..#", "####..#"], at: NSPoint(x: sizeBox.midX - 4, y: sizeBox.midY - 4), color: ink)
    }

    private func gadget(_ r: NSRect) { GEMChrome.gadget(r) }

    // MARK: Mouse and keys

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if closeBox.contains(p) { up(); return }
        if fullBox.contains(p) { toggleFull(); return }
        if sizeBox.contains(p) { track(event) { [weak self] q, start, frame in self?.resize(from: frame, by: NSSize(width: q.x - start.x, height: q.y - start.y)) }; return }
        if titleBar.contains(p) { window?.performDrag(with: event); return }
        if upBox.contains(p) { scrollBy(-GEMChrome.cellH); return }
        if downBox.contains(p) { scrollBy(GEMChrome.cellH); return }
        if vTrack.contains(p) {
            let t = vThumb
            if t.contains(p) { dragThumb(event) } else { scrollBy(p.y < t.minY ? -content.height : content.height) }
            return
        }
        guard content.contains(p), let i = files.indices.first(where: { layout($0).contains(p) }) else { selected = nil; return }
        selected = files[i]
        if event.clickCount == 2 { open(files[i]); return }
        dragOut(event, file: files[i])
    }

    /// Follows the pointer until the button comes up: `step(point in screen, start, window frame at start)`.
    private func track(_ event: NSEvent, _ step: (NSPoint, NSPoint, NSRect) -> Void) {
        guard let window else { return }
        let start = NSEvent.mouseLocation, frame = window.frame
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            step(NSEvent.mouseLocation, start, frame)
            if e.type == .leftMouseUp { break }
        }
    }

    private func resize(from frame: NSRect, by d: NSSize) {
        guard let window else { return }
        let w = max(window.minSize.width, frame.width + d.width), h = max(window.minSize.height, frame.height - d.height)
        window.setFrame(NSRect(x: frame.minX, y: frame.maxY - h, width: w, height: h), display: true)   // the top left stays
        clampScroll()
    }

    private func toggleFull() {
        guard let window, let screen = window.screen ?? NSScreen.screens.first else { return }
        if let saved = savedFrame { window.setFrame(saved, display: true); savedFrame = nil }
        else {
            savedFrame = window.frame
            let top = GEMDesktopController.barHeight(on: screen)
            window.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height - top), display: true)
        }
        clampScroll()
    }

    private func dragThumb(_ event: NSEvent) {
        let s0 = scrollY, room = vTrack.height - vThumb.height, range = contentHeight - content.height
        guard room > 0, range > 0 else { return }
        track(event) { [weak self] q, start, _ in
            guard let self else { return }
            self.scrollY = s0 + (start.y - q.y) / GEMChrome.scale * range / room   // screen points grow upwards, units downwards
            self.clampScroll(); self.needsDisplay = true
        }
    }

    override func scrollWheel(with event: NSEvent) {
        scrollBy(-event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 10) / GEMChrome.scale)
    }

    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); clampScroll() }

    /// Off the disk is always a copy.
    private func dragOut(_ event: NSEvent, file: URL) {
        guard let window else { return }
        let start = event.locationInWindow
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { return }
            if hypot(e.locationInWindow.x - start.x, e.locationInWindow.y - start.y) > 4 {
                let item = NSDraggingItem(pasteboardWriter: file as NSURL)
                let p = convert(e.locationInWindow, from: nil)
                item.setDraggingFrame(NSRect(x: p.x - 16, y: p.y - 16, width: 32, height: 32), contents: picture(file, selected: true))
                beginDraggingSession(with: [item], event: e, source: self)
                return
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" { GEMFolderWindowController.shared.close(); return }
        switch event.keyCode {
        case 36, 76: if let s = selected { open(s) }
        case 51, 117: if let s = selected { delete(s) }
        default: super.keyDown(with: event)
        }
    }

    private func delete(_ u: URL) {
        GEMDialog.show([.text("Delete \"\(u.lastPathComponent.count > 20 ? String(u.lastPathComponent.prefix(19)) + "…" : u.lastPathComponent)\""), .text("from the disk in drive A:?")],
                       buttons: ["OK", "Cancel"]) { if $0 == 0 { FileOps.shared.trash([u]) } }
    }

    // MARK: Drops

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    /// A folder icon under the pointer takes the drop; else the folder shown. Within the window
    /// only a folder icon is a target, the item moving into it.
    private func target(_ info: NSDraggingInfo) -> URL? {
        let p = convert(info.draggingLocation, from: nil)
        let dragged = Set(urls(info))
        if let i = files.indices.first(where: { layout($0).contains(p) }), Self.isFolder(files[i]), !dragged.contains(files[i]) { return files[i] }
        return info.draggingSource as? GEMFolderView === self ? nil : (folder ?? FloppyDrive.shared.inserted?.files)
    }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        guard !urls(info).isEmpty, target(info) != nil else { return [] }
        return info.draggingSource as? GEMFolderView === self ? .move : .copy
    }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let u = urls(info)
        guard !u.isEmpty, let to = target(info) else { return false }
        GEMFloppy.copy(u, into: to)
        return true
    }

    // MARK: VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Drive A, \(info)" }
    override func accessibilityChildren() -> [Any]? {
        axParts = [AccessibleHotspot.make(in: self, label: folder == nil ? "Close" : "Up one folder", rect: closeBox) { [weak self] in self?.up() }]
            + files.indices.map { i in
                AccessibleHotspot.make(in: self, label: files[i].lastPathComponent + (Self.isFolder(files[i]) ? ", folder" : ""), rect: layout(i).frame) { [weak self] in
                    guard let self else { return }
                    self.open(self.files[i])
                }
            }
        return axParts
    }
}

extension GEMFolderView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .move] : .copy
    }
}
