import AppKit

/// Drive A on the Falcon desktop: the same disks as the PC themes' A:, in GEM's words.
enum GEMFloppy {
    /// The disk in the drive opens in its window; an empty drive answers as TOS did, and Retry looks again.
    static func open(on screen: NSScreen?) {
        CrashSound.shared.playFloppySeek(seconds: 0.5)
        if FloppyDrive.shared.inserted != nil { GEMFolderWindowController.shared.show(on: screen); return }
        // Draft wording, to check against TOS 4.04 itself.
        GEMDialog.show([.text("Drive A: is not responding."), .text("Please check the disk drive,"), .text("or insert a disk.")],
                       buttons: ["Retry", "Cancel"]) { if $0 == 0 { open(on: screen) } }
    }

    /// Onto the disk only what fits, all of it or nothing.
    static func copy(_ urls: [URL]) {
        let lines: [GEMDialog.Line]
        switch FloppyDrive.shared.check(urls) {
        case .ok: FloppyDrive.shared.write(urls); return
        case .notEnoughSpace(let n): lines = [.text("There is not enough room"), .text("on the disk in drive A:"), .text("for \(short(n)).")]
        case .directoryFull: lines = [.text("The directory of the disk"), .text("in drive A: is full.")]
        case .unsupported(let n): lines = [.text("\(short(n)) is not a file."), .text("Only files fit on the disk.")]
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
            w.title = "A:\\*.*"
            w.contentView = GEMFolderView(frame: NSRect(origin: .zero, size: frame.size))
            window = w
        }
        view?.reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.orderOut(nil) }
}

/// The disk's window in GEM's furniture: the close box, the title bar with the path, the info line
/// with the bytes used, the files as icons. Files dragged in are copied onto the disk, files
/// dragged out copied off it; Delete throws the selected one away after asking.
final class GEMFolderView: GEMView {
    private(set) var files: [URL] = []
    private var selected: URL? { didSet { needsDisplay = true } }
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

    func reload() {
        let dir = FloppyDrive.shared.inserted?.files
        files = dir.map { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [] }?
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } ?? []
        if let s = selected, !files.contains(s) { selected = nil }
        needsDisplay = true
    }

    // MARK: Geometry (units)

    private var g: CGFloat { Self.g }
    private var closeBox: NSRect { NSRect(x: 0, y: 0, width: g, height: g) }
    private var titleBar: NSRect { NSRect(x: g - 1, y: 0, width: bounds.width - g + 1, height: g) }
    private var infoLine: NSRect { NSRect(x: 0, y: g - 1, width: bounds.width, height: 20) }
    private var contentBox: NSRect { NSRect(x: 0, y: infoLine.maxY - 1, width: bounds.width, height: bounds.height - infoLine.maxY + 1) }
    private var columns: Int { max(1, Int((contentBox.width - 2) / GEMChrome.cellW)) }
    private func layout(_ i: Int) -> GEMChrome.IconLayout {
        let cell = NSRect(x: contentBox.minX + 1 + CGFloat(i % columns) * GEMChrome.cellW, y: contentBox.minY + 5 + CGFloat(i / columns) * GEMChrome.cellH,
                          width: GEMChrome.cellW, height: GEMChrome.cellH)
        return GEMChrome.iconLayout(cell: cell, name: files[i].lastPathComponent, isApp: false)
    }

    private func picture(_ u: URL, selected: Bool) -> NSImage? {
        let isText = ["txt", "md", "rtf", "csv", "log"].contains(u.pathExtension.lowercased())
        let file = (isText ? "text" : "document") + (selected ? "_sel" : "") + ".png"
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
        gadget(titleBar)
        let title = "A:\\*.*"
        GEMChrome.text(title, at: NSPoint(x: (titleBar.midX - GEMChrome.textWidth(title) / 2).rounded(), y: titleBar.minY + 2), color: ink)
        NSColor.white.setFill(); infoLine.fill(); GEMChrome.outline(infoLine)
        GEMChrome.text(info, at: NSPoint(x: infoLine.minX + 8, y: infoLine.minY + 2), color: active ? .black : GEMChrome.shade)
        NSColor.white.setFill(); contentBox.fill(); GEMChrome.outline(contentBox)
        NSGraphicsContext.current?.saveGraphicsState()
        contentBox.insetBy(dx: 1, dy: 1).clip()
        for (i, u) in files.enumerated() {
            let l = layout(i)
            guard l.frame.intersects(dirtyRect) else { continue }
            let sel = u == selected
            GEMChrome.drawIcon(picture(u, selected: sel), letter: nil, layout: l, selected: sel)
        }
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    private func gadget(_ r: NSRect) { GEMChrome.outline(r); GEMChrome.raised(r.insetBy(dx: 1, dy: 1)) }

    // MARK: Mouse and keys

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if closeBox.contains(p) { GEMFolderWindowController.shared.close(); return }
        if titleBar.contains(p) { window?.performDrag(with: event); return }
        guard let i = files.indices.first(where: { layout($0).contains(p) }) else { selected = nil; return }
        selected = files[i]
        if event.clickCount == 2 { NSWorkspace.shared.open(files[i]); return }
        dragOut(event, file: files[i])
    }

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
        case 36, 76: if let s = selected { NSWorkspace.shared.open(s) }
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
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        info.draggingSource as? GEMFolderView === self || urls(info).isEmpty ? [] : .copy
    }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let u = urls(info)
        guard !u.isEmpty, info.draggingSource as? GEMFolderView !== self else { return false }
        GEMFloppy.copy(u)
        return true
    }

    // MARK: VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Drive A, \(info)" }
    override func accessibilityChildren() -> [Any]? {
        axParts = [AccessibleHotspot.make(in: self, label: "Close", rect: closeBox) { GEMFolderWindowController.shared.close() }]
            + files.indices.map { i in AccessibleHotspot.make(in: self, label: files[i].lastPathComponent, rect: layout(i).frame) { NSWorkspace.shared.open(self.files[i]) } }
        return axParts
    }
}

extension GEMFolderView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}
