import AppKit

/// The NeXTSTEP "File Viewer" — the workspace's file/app browser, rebuilt from the original: a
/// shelf of category folders (Me / NextApps / Demos) across the top, a status line, and a grid of
/// icons for the selected shelf item. Wrapped in `NextWindowFrameView` (black title bar,
/// miniaturize-left / close-right, chiseled frame). Opened from the dock's Workspace tile and the
/// Workspace menu.
///
///  • **Me**       — no function (a placeholder home shelf, as requested)
///  • **NextApps** — every installed application; a click selects it, a double-click launches it
///  • **Demos**    — the TV/stream bookmarks; a double-click starts the stream in Tube mode
final class NextAppsWindowController {

    static let shared = NextAppsWindowController()
    private var window: NSPanel?
    private init() {}

    private var viewer: NextFileViewerView?

    func toggle() { if window?.isVisible == true { close() } else { show() } }

    /// NeXTSTEP is on: folders open in the File Viewer, not in the Mac's Finder.
    static var isEnabled: Bool { ThemeManager.shared.activeTheme?.config.isNextStep == true }

    /// The File Viewer at `url` (a desktop shortcut, a dock folder).
    func show(folder url: URL) { show(); viewer?.open(url) }

    /// File ▸ New Folder: in the folder the File Viewer has open.
    func newFolder() { if viewer?.newFolder() != true { NSSound.beep() } }

    func show() {
        if let w = window {
            NextMiniwindowsController.shared.removeOwn(id: Self.miniID)
            w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return
        }
        let panel = KeyableWidgetPanel(contentRect: NSRect(x: 0, y: 0, width: 452, height: 524),
                                       styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .normal   // an ordinary window: it covers loose icons, the Dock covers it
        let root = NextWindowFrameView(title: "File Viewer", onClose: { [weak self] in self?.close() },
                                       onMiniaturize: { [weak self] in self?.miniaturize() })
        let v = NextFileViewerView(frame: root.contentRect())
        viewer = v
        root.embed(v)
        panel.contentView = root
        if let f = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: f.midX - 226, y: f.midY - 262)) }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = panel
    }
    func close() {
        NextMiniwindowsController.shared.removeOwn(id: Self.miniID)
        window?.orderOut(nil); window = nil; viewer = nil
    }

    private static let miniID = "retromac.nextstep.fileviewer"

    /// Into a miniwindow beside the Dock; a double-click on it brings the same window back.
    private func miniaturize() {
        guard let w = window else { return }
        w.orderOut(nil)
        let icon = ThemeManager.shared.activeTheme?.iconResource("nx_workspace.png").flatMap { NSImage(contentsOf: $0) }
        NextMiniwindowsController.shared.addOwn(id: Self.miniID, title: "File Viewer", icon: icon) { [weak self] in self?.show() }
    }

    /// The File Viewer's selected item, for the Workspace menu's Open.
    func openSelection() -> Bool { viewer?.openSelection() ?? false }
}

// MARK: - File Viewer content (shelf + status + path + icon grid)

struct NextFileItem { let name: String; let icon: NSImage; var url: URL? = nil; let action: () -> Void }

/// The folders the user dragged onto the File Viewer's shelf, after me, NextApps and Demos.
enum NextShelf {
    private static let key = "nextShelfFolders"
    static var folders: [URL] {
        get { (UserDefaults.standard.stringArray(forKey: key) ?? []).map { URL(fileURLWithPath: $0) } }
        set { UserDefaults.standard.set(newValue.map(\.path), forKey: key) }
    }
    static func add(_ url: URL) { if !folders.contains(url) { folders.append(url) } }
    static func remove(_ url: URL) { folders.removeAll { $0 == url } }
}

final class NextFileViewerView: NSView {
    enum Place: Equatable { case me, apps, demos, folder(URL)
        var label: String {
            switch self {
            case .me: return "me"
            case .apps: return "NextApps"
            case .demos: return "Demos"
            case .folder(let u): return u.path == NSHomeDirectory() ? "me" : FileManager.default.displayName(atPath: u.path)
            }
        }
    }

    private(set) var place: Place = .apps
    private let shelfH: CGFloat = 74
    private let statusH: CGFloat = 18
    private let pathH: CGFloat = 84      // the "current location" pane (host + the folders down to the open one)
    private let paneInset: CGFloat = 2
    private var itemCount = 0
    /// Said in the status line instead of the count: a folder that could not be read, a folder not made.
    private var message: String?

    private let scroll = NSScrollView()
    private let grid = NextFileGridView(frame: .zero)
    private let scroller = NextScroller()
    private let scrollerW: CGFloat = 18

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        scroll.hasVerticalScroller = false      // the native scroller is replaced by NextScroller (left)
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = false
        scroll.drawsBackground = true
        scroll.backgroundColor = NeXTChrome.face
        scroll.borderType = .noBorder
        grid.opensOnDoubleClick = true
        scroll.documentView = grid
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        scroller.attach(to: scroll)             // authentic NeXT scroller on the LEFT
        addSubview(scroller)
        registerForDraggedTypes([.fileURL])     // a folder dropped on the shelf stays there
        layoutScroll()
        reload()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); layoutScroll() }
    private func pathPaneRect() -> NSRect { NSRect(x: 2, y: shelfH + statusH, width: bounds.width - 4, height: pathH - 2) }
    private func contentPaneRect() -> NSRect {
        let top = shelfH + statusH + pathH
        return NSRect(x: 2, y: top, width: bounds.width - 4, height: bounds.height - top - 2)
    }
    private func layoutScroll() {
        let pane = contentPaneRect().insetBy(dx: paneInset, dy: paneInset)
        scroller.frame = NSRect(x: pane.minX, y: pane.minY, width: scrollerW, height: pane.height)
        scroll.frame = NSRect(x: pane.minX + scrollerW, y: pane.minY, width: pane.width - scrollerW, height: pane.height)
        grid.relayout(width: scroll.contentSize.width)
        scroller.refresh()
    }

    private func themeIcon(_ name: String) -> NSImage {
        ThemeManager.shared.activeTheme?.iconResource(name).flatMap { NSImage(contentsOf: $0) } ?? NSImage()
    }

    /// Opens `url` in the viewer; a folder that cannot be read leaves the viewer where it was and says why.
    func open(_ url: URL) {
        guard (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil else {
            message = String(format: L("Cannot open “%@”: RetroMac may not read this folder."), FileManager.default.displayName(atPath: url.path))
            needsDisplay = true; return
        }
        go(.folder(url))
    }

    private func go(_ p: Place) { place = p; message = nil; reload() }

    private func reload(select: URL? = nil) {
        let items: [NextFileItem]
        switch place {
        case .me:    items = []
        case .apps:  items = installedApps()
        case .demos: items = AppSettings.shared.tvBookmarks.map { bm in
            NextFileItem(name: bm.name, icon: themeIcon("nx_media.png"),
                         action: { AppDelegate.shared?.tvBrowser.open(bookmark: bm, mode: "theme") }) }
        case .folder(let u): items = folderItems(u)
        }
        itemCount = items.count
        grid.setItems(items, emptyDash: place == .me)
        grid.relayout(width: scroll.contentSize.width)
        if let select { grid.select(url: select) } else { scroll.contentView.scroll(to: .zero) }   // top on a new place
        scroller.refresh()
        needsDisplay = true
    }

    func openSelection() -> Bool { grid.openSelection() }

    /// Every app RetroMac's start menus know (AllPrograms: ~/Applications, the Utilities, makers'
    /// folders), each opening the copy that was found.
    private func installedApps() -> [NextFileItem] {
        let apps = AllPrograms.apps()
        return zip(apps, Self.labels(apps)).map { app, label in
            let icon = ThemeManager.shared.icon(for: app.bundleID, size: 48)
            icon.size = NSSize(width: 48, height: 48)
            let url = URL(fileURLWithPath: app.path)
            return NextFileItem(name: label, icon: icon, url: url, action: { NSWorkspace.shared.open(url) })
        }
    }

    /// Apps that share a name carry the folder they were found in, so each copy can be told apart.
    static func labels(_ apps: [AllPrograms.App]) -> [String] {
        let counts = Dictionary(apps.map { ($0.name, 1) }, uniquingKeysWith: +)
        return apps.map { app in
            guard counts[app.name, default: 0] > 1 else { return app.name }
            let parent = URL(fileURLWithPath: app.path).deletingLastPathComponent()
            let place = parent.path == NSHomeDirectory() + "/Applications" ? "~/Applications" : parent.lastPathComponent
            return "\(app.name) (\(place))"
        }
    }

    /// A real folder's contents, by name: folders open here, an app as one whole, files in their app.
    private func folderItems(_ dir: URL) -> [NextFileItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.map { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            if v?.isDirectory == true, v?.isPackage != true {
                return NextFileItem(name: u.lastPathComponent, icon: themeIcon("nx_folder_free.png"), url: u, action: { [weak self] in self?.open(u) })
            }
            let icon: NSImage
            if u.pathExtension == "app" {
                let bid = Bundle(url: u)?.bundleIdentifier ?? ""
                icon = ThemeManager.shared.hasThemedIcon(for: bid) ? ThemeManager.shared.icon(for: bid, size: 48) : NSWorkspace.shared.icon(forFile: u.path)
            } else {
                icon = themeIcon("file.png")
            }
            return NextFileItem(name: u.pathExtension == "app" ? u.deletingPathExtension().lastPathComponent : u.lastPathComponent,
                                icon: icon, url: u, action: { NSWorkspace.shared.open(u) })
        }
    }

    /// File ▸ New Folder: in the open folder when it can be written to.
    func newFolder() -> Bool {
        guard case .folder(let dir) = place, FileManager.default.isWritableFile(atPath: dir.path) else {
            message = L("New Folder needs an open folder you may write to."); needsDisplay = true; return false
        }
        var url = dir.appendingPathComponent("New Folder"), n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = dir.appendingPathComponent("New Folder \(n)"); n += 1 }
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) } catch {
            message = error.localizedDescription; needsDisplay = true; return false
        }
        message = nil
        reload(select: url)
        return true
    }

    // MARK: Shelf

    private var shelf: [Place] { [.me, .apps, .demos] + NextShelf.folders.map { .folder($0) } }

    // shortcut: the shelf shows what fits across the window, a sixth folder and on are not drawn; a scrolling shelf when someone has that many.
    private func shelfRects() -> [(Place, NSRect)] {
        let fit = max(3, Int((bounds.width - 12) / 92))
        return shelf.prefix(fit).enumerated().map { i, p in (p, NSRect(x: 12 + CGFloat(i) * 92, y: 8, width: 80, height: shelfH - 10)) }
    }

    private func shelfIcon(_ p: Place) -> NSImage {
        switch p {
        case .me: return themeIcon("nx_home_free.png")
        case .folder(let u) where u.path == NSHomeDirectory(): return themeIcon("nx_home_free.png")
        default: return themeIcon("nx_folder_free.png")
        }
    }

    // MARK: Path

    /// The location strip above the grid: the machine, then each folder down to the open one
    /// (home as "me"); the last three when the way is longer. Each one opens on a click.
    private func pathStops() -> [(label: String, icon: NSImage, place: Place)] {
        let host = (label: hostName(), icon: themeIcon("disk.png"), place: Place.folder(URL(fileURLWithPath: "/")))
        guard case .folder(let u) = place else { return [host, (place.label, shelfIcon(place), place)] }
        var stops: [URL] = []
        var cur = u.standardizedFileURL
        while cur.path != "/" {
            stops.insert(cur, at: 0)
            if cur.path == NSHomeDirectory() { break }
            cur = cur.deletingLastPathComponent()
        }
        let tail = stops.suffix(3).map { url -> (label: String, icon: NSImage, place: Place) in
            let p = Place.folder(url)
            return (p.label, shelfIcon(p), p)
        }
        return [host] + tail
    }

    private func pathRects() -> [NSRect] {
        let pane = pathPaneRect()
        return pathStops().indices.map { NSRect(x: pane.minX + 18 + CGFloat($0) * 104 - 20, y: pane.minY + 8, width: 88, height: 64) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.face.setFill(); ctx.fill(bounds)
        let shelfRect = NSRect(x: 0, y: 0, width: bounds.width, height: shelfH)
        NeXTChrome.bevel(shelfRect, raised: false, flipped: true, in: ctx)
        for (p, r) in shelfRects() {
            // Free (tile-less) variants: the shelf drawers/house float on the grey face, as the
            // original File Viewer showed them (no silver dock tile behind).
            shelfIcon(p).draw(in: NSRect(x: r.midX - 24, y: r.minY, width: 48, height: 48))
            if p == place { NeXTChrome.black.withAlphaComponent(0.10).setFill(); ctx.fill(NSRect(x: r.midX - 34, y: r.minY + 50, width: 68, height: 15)) }
            drawLabel(p.label, x: r.midX - 44, w: 88, y: r.minY + 50, align: .center)
        }
        drawLabel(message ?? statusText(), x: 10, w: bounds.width - 20, y: shelfH + 2, align: .left)
        let pp = pathPaneRect()
        NeXTChrome.face.setFill(); ctx.fill(pp)
        NeXTChrome.bevel(pp, raised: false, flipped: true, in: ctx)
        for (stop, r) in zip(pathStops(), pathRects()) {
            stop.icon.draw(in: NSRect(x: r.midX - 24, y: r.minY, width: 48, height: 48))
            drawLabel(stop.label, x: r.minX, w: r.width, y: r.minY + 50, align: .center)
        }
        // Content pane (recessed border; the scroller + grid fill its interior).
        NeXTChrome.bevel(contentPaneRect(), raised: false, flipped: true, in: ctx)
    }

    private func hostName() -> String {
        let n = Host.current().localizedName ?? "NeXT"
        return n.count > 12 ? String(n.prefix(12)) : n
    }

    private func statusText() -> String {
        switch place {
        case .apps:   return "\(itemCount) applications"
        case .demos:  return "\(itemCount) streams"
        case .me:     return diskFree()
        case .folder: return itemCount == 1 ? "1 item" : "\(itemCount) items"
        }
    }
    private func diskFree() -> String {
        if let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let bytes = v.volumeAvailableCapacity { return "\(bytes / 1_000_000_000) GB available on hard disk" }
        return "available on hard disk"
    }
    private func drawLabel(_ s: String, x: CGFloat, w: CGFloat, y: CGFloat, align: NSTextAlignment) {
        let p = NSMutableParagraphStyle(); p.alignment = align; p.lineBreakMode = .byTruncatingTail
        let a: [NSAttributedString.Key: Any] = [.font: NeXTChrome.labelFont(12), .foregroundColor: NSColor.black, .paragraphStyle: p]
        (s as NSString).draw(in: NSRect(x: x, y: y, width: w, height: 14), withAttributes: a)
    }

    private func go(to p: Place) { if case .folder(let u) = p { open(u) } else { go(p) } }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for (place, r) in shelfRects() where r.insetBy(dx: -6, dy: -4).contains(p) {
            // NeXT: an icon dragged off the shelf leaves it; a click opens it.
            if case .folder(let u) = place, NextShelf.folders.contains(u), draggedOffShelf() { NextShelf.remove(u); needsDisplay = true; return }
            go(to: place); return
        }
        for (stop, r) in zip(pathStops(), pathRects()) where r.contains(p) { go(to: stop.place); return }
    }

    /// Follows the mouse until it is let go; true when that was outside the shelf.
    private func draggedOffShelf() -> Bool {
        var moved = false
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseDragged { moved = true; continue }
            return moved && convert(e.locationInWindow, from: nil).y > shelfH
        }
        return false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        guard let (place, _) = shelfRects().first(where: { $0.1.contains(p) }), case .folder(let u) = place, NextShelf.folders.contains(u) else { return nil }
        let m = NSMenu()
        m.addItem(ClosureMenuItem(title: "Remove from Shelf") { [weak self] in NextShelf.remove(u); self?.needsDisplay = true })
        return m
    }

    // A folder dropped on the shelf (from the grid or the Finder) is kept there; the folder stays where it is.
    private func droppedFolder(_ info: NSDraggingInfo) -> URL? {
        guard convert(info.draggingLocation, from: nil).y <= shelfH,
              let url = (info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first,
              let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), v.isDirectory == true, v.isPackage != true else { return nil }
        return url
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { droppedFolder(sender) == nil ? [] : .link }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { droppedFolder(sender) == nil ? [] : .link }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = droppedFolder(sender) else { return false }
        NextShelf.add(url); needsDisplay = true; return true
    }
}

/// Scrollable icon grid — the File Viewer's document view. Sizes itself to its content height so
/// the surrounding `NSScrollView` scrolls when there are more items than fit.
final class NextFileGridView: NSView, NSDraggingSource {
    private let cell = NSSize(width: 96, height: 74)
    private var items: [NextFileItem] = []
    private var emptyDash = false
    private var cols = 4
    private var hover: Int? = nil
    private var selected: Int? = nil
    /// The File Viewer: one click selects, a double-click opens (NeXT). The icon picker takes one click.
    var opensOnDoubleClick = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect); wantsLayer = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func setItems(_ i: [NextFileItem], emptyDash: Bool) { items = i; self.emptyDash = emptyDash; selected = nil; needsDisplay = true }

    func openSelection() -> Bool {
        guard let i = selected, items.indices.contains(i) else { return false }
        items[i].action(); return true
    }

    /// Selects the item for `url` (a folder just made) and scrolls it into view.
    func select(url: URL) {
        guard let i = items.firstIndex(where: { $0.url == url }) else { return }
        selected = i; needsDisplay = true
        scrollToVisible(itemRect(i).insetBy(dx: -6, dy: -6))
    }

    func relayout(width: CGFloat) {
        guard width > 0 else { return }
        cols = max(1, Int(width / cell.width))
        let rows = max(1, Int(ceil(Double(items.count) / Double(cols))))
        setFrameSize(NSSize(width: width, height: max(1, CGFloat(rows) * cell.height)))
        needsDisplay = true
    }

    private func itemRect(_ i: Int) -> NSRect {
        let c = i % cols, r = i / cols
        return NSRect(x: CGFloat(c) * cell.width + 6, y: CGFloat(r) * cell.height + 6, width: cell.width - 12, height: cell.height - 12)
    }

    override func draw(_ dirtyRect: NSRect) {
        NeXTChrome.face.setFill(); dirtyRect.fill()
        for (i, it) in items.enumerated() {
            let r = itemRect(i); guard r.intersects(dirtyRect) else { continue }
            if selected == i { NeXTChrome.white.setFill(); r.insetBy(dx: -2, dy: -2).fill() }
            else if hover == i { NeXTChrome.black.withAlphaComponent(0.10).setFill(); r.insetBy(dx: -2, dy: -2).fill() }
            it.icon.draw(in: NSRect(x: r.midX - 24, y: r.minY, width: 48, height: 48))
            let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byTruncatingTail
            let a: [NSAttributedString.Key: Any] = [.font: NeXTChrome.labelFont(12), .foregroundColor: NSColor.black, .paragraphStyle: p]
            (it.name as NSString).draw(in: NSRect(x: r.midX - 44, y: r.minY + 50, width: 88, height: 14), withAttributes: a)
        }
        if items.isEmpty && emptyDash {
            let p = NSMutableParagraphStyle(); p.alignment = .center
            ("\u{2014}" as NSString).draw(in: NSRect(x: 0, y: 30, width: bounds.width, height: 16),
                withAttributes: [.font: NeXTChrome.labelFont(14), .foregroundColor: NeXTChrome.darkGray, .paragraphStyle: p])
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = items.indices.first { itemRect($0).insetBy(dx: -2, dy: -2).contains(p) }
        if idx != hover { hover = idx; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let i = items.indices.first { itemRect($0).contains(p) }
        guard opensOnDoubleClick else { if let i { items[i].action() }; return }
        selected = i; needsDisplay = true
        if let i, event.clickCount >= 2 { items[i].action(); return }
        dragStart = i == nil ? nil : p
    }

    // A file or folder dragged out of the grid, to the File Viewer's shelf; RetroMac only links, it never moves.
    private var dragStart: NSPoint?
    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, let i = selected, let url = items[i].url else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard hypot(p.x - start.x, p.y - start.y) > 4 else { return }
        dragStart = nil
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let r = itemRect(i)
        item.setDraggingFrame(NSRect(x: r.midX - 24, y: r.minY, width: 48, height: 48), contents: items[i].icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .link : []
    }
    override var acceptsFirstResponder: Bool { opensOnDoubleClick }
    override func keyDown(with event: NSEvent) {
        if opensOnDoubleClick, event.keyCode == 36 || event.keyCode == 76, openSelection() { return }   // Return opens
        super.keyDown(with: event)
    }
}

// MARK: - Authentic NeXT scroller (left side, arrows grouped at the bottom)

/// The NeXTSTEP vertical scroller, rebuilt from the reference File Viewer: a recessed well filled
/// with a 50% grey dither, a raised knob with a centre dimple, and — the signature detail — both
/// arrow buttons STACKED at the very bottom (up above down). It drives an `NSScrollView`'s clip view
/// directly (the native scroller is hidden) so it can sit on the LEFT of the content, as NeXT did.
final class NextScroller: NSView {
    private weak var scrollView: NSScrollView?
    private let arrowH: CGFloat = 15
    private let inset: CGFloat = 2
    private let minKnob: CGFloat = 24
    private let lineStep: CGFloat = 32

    // A 2×2 checkerboard of #555/#AAA — the classic NeXT scroller trough stipple.
    private static let dither: NSColor = {
        let img = NSImage(size: NSSize(width: 2, height: 2))
        img.lockFocus()
        NeXTChrome.face.setFill();     NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        NeXTChrome.darkGray.setFill(); NSRect(x: 0, y: 0, width: 1, height: 1).fill(); NSRect(x: 1, y: 1, width: 1, height: 1).fill()
        img.unlockFocus()
        return NSColor(patternImage: img)
    }()

    override var isFlipped: Bool { true }

    func attach(to sv: NSScrollView) {
        scrollView = sv
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
            name: NSView.boundsDidChangeNotification, object: sv.contentView)
    }
    @objc private func scrolled() { needsDisplay = true }
    func refresh() { needsDisplay = true }

    // MARK: geometry
    private struct Regions { let up: NSRect; let down: NSRect; let trough: NSRect; let knob: NSRect }

    private func metrics() -> (visible: CGFloat, total: CGFloat, offset: CGFloat, maxOff: CGFloat) {
        guard let clip = scrollView?.contentView, let doc = scrollView?.documentView else { return (0, 0, 0, 0) }
        let visible = clip.bounds.height, total = max(doc.frame.height, visible)
        return (visible, total, clip.bounds.origin.y, max(0, total - visible))
    }

    private func regions() -> Regions {
        let iX = inset, iW = bounds.width - inset * 2
        let down = NSRect(x: iX, y: bounds.height - inset - arrowH, width: iW, height: arrowH)
        let up   = NSRect(x: iX, y: down.minY - arrowH, width: iW, height: arrowH)
        let trough = NSRect(x: iX, y: inset, width: iW, height: up.minY - 1 - inset)
        let m = metrics()
        let knobLen = m.total > m.visible ? max(minKnob, trough.height * m.visible / m.total) : trough.height
        let frac = m.maxOff > 0 ? m.offset / m.maxOff : 0
        let knobY = trough.minY + frac * (trough.height - knobLen)
        let knob = NSRect(x: iX, y: knobY, width: iW, height: knobLen)
        return Regions(up: up, down: down, trough: trough, knob: knob)
    }

    // MARK: drawing
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.face.setFill(); ctx.fill(bounds)
        NeXTChrome.bevel(bounds, raised: false, flipped: true, in: ctx)   // recessed outer well
        let R = regions()
        // Trough stipple.
        Self.dither.setFill(); ctx.fill(R.trough)
        // Knob: raised grey tile with a centre dimple.
        let fits = metrics().total <= metrics().visible
        NeXTChrome.tile(R.knob, raised: true, flipped: true, in: ctx)
        if !fits { drawDimple(R.knob, ctx: ctx) }
        // Arrow buttons (up above down), both grouped at the bottom.
        NeXTChrome.tile(R.up, raised: pressed != .up, flipped: true, in: ctx);   drawTriangle(R.up, up: true)
        NeXTChrome.tile(R.down, raised: pressed != .down, flipped: true, in: ctx); drawTriangle(R.down, up: false)
    }

    private func drawDimple(_ knob: NSRect, ctx: CGContext) {
        let d: CGFloat = 7
        let c = NSRect(x: knob.midX - d/2, y: knob.midY - d/2, width: d, height: d)
        NeXTChrome.darkGray.setFill(); ctx.fillEllipse(in: c)                        // recessed hole
        NeXTChrome.white.setFill(); ctx.fillEllipse(in: c.offsetBy(dx: 1.5, dy: 1.5).insetBy(dx: 1.5, dy: 1.5)) // lower-right highlight
    }

    private func drawTriangle(_ r: NSRect, up: Bool) {
        let m = r.insetBy(dx: 4, dy: 4)
        let p = NSBezierPath()
        if up {   // apex at the visual top (minY in a flipped view)
            p.move(to: NSPoint(x: m.midX, y: m.minY)); p.line(to: NSPoint(x: m.maxX, y: m.maxY)); p.line(to: NSPoint(x: m.minX, y: m.maxY))
        } else {
            p.move(to: NSPoint(x: m.minX, y: m.minY)); p.line(to: NSPoint(x: m.maxX, y: m.minY)); p.line(to: NSPoint(x: m.midX, y: m.maxY))
        }
        p.close(); NeXTChrome.black.setFill(); p.fill()
    }

    // MARK: interaction
    private enum Part { case up, down, none }
    private var pressed: Part = .none

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let R = regions()
        if R.up.contains(p)   { pressArrow(up: true); return }
        if R.down.contains(p) { pressArrow(up: false); return }
        if R.knob.contains(p) { dragKnob(from: p); return }
        if R.trough.contains(p) { page(up: p.y < R.knob.minY); return }
    }

    private func pressArrow(up: Bool) {
        pressed = up ? .up : .down; needsDisplay = true
        scrollBy(up ? -lineStep : lineStep)
        NSEvent.startPeriodicEvents(afterDelay: 0.35, withPeriod: 0.05)
        loop: while let e = window?.nextEvent(matching: [.leftMouseUp, .periodic]) {
            switch e.type {
            case .periodic: scrollBy(up ? -lineStep : lineStep)
            case .leftMouseUp: break loop
            default: break
            }
        }
        NSEvent.stopPeriodicEvents()
        pressed = .none; needsDisplay = true
    }

    private func page(up: Bool) {
        let vis = metrics().visible
        scrollBy(up ? -vis * 0.9 : vis * 0.9)
    }

    private func dragKnob(from start: NSPoint) {
        let R = regions()
        let travel = R.trough.height - R.knob.height
        guard travel > 0 else { return }
        let m = metrics()
        let startFrac = m.maxOff > 0 ? m.offset / m.maxOff : 0
        loop: while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break loop }
            let p = convert(e.locationInWindow, from: nil)
            let frac = min(1, max(0, startFrac + (p.y - start.y) / travel))
            setOffset(frac * metrics().maxOff)
        }
    }

    private func scrollBy(_ dy: CGFloat) { setOffset(metrics().offset + dy) }
    private func setOffset(_ y: CGFloat) {
        guard let clip = scrollView?.contentView else { return }
        let clamped = min(metrics().maxOff, max(0, y))
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: clamped))
        scrollView?.reflectScrolledClipView(clip)
        needsDisplay = true
    }
}

// MARK: - Reusable NeXT window frame (chrome around arbitrary content)

/// A borderless-panel content view that paints the NeXT window chrome (title bar + buttons +
/// chiseled frame) and hosts a single embedded content view below the title bar.
final class NextWindowFrameView: NSView {
    private let title: String
    private let onClose: () -> Void
    private let onMiniaturize: (() -> Void)?
    private let titleH: CGFloat = 22
    private let border: CGFloat = 2
    private var closeRect: NSRect = .zero
    private var miniRect: NSRect = .zero
    private var hosted: NSView?
    private var keyObservers: [NSObjectProtocol] = []

    init(title: String, onClose: @escaping () -> Void, onMiniaturize: (() -> Void)? = nil) {
        self.title = title; self.onClose = onClose; self.onMiniaturize = onMiniaturize
        super.init(frame: NSRect(x: 0, y: 0, width: 452, height: 460))
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func contentRect() -> NSRect {
        NSRect(x: border, y: border + titleH, width: bounds.width - border * 2,
               height: bounds.height - border * 2 - titleH)
    }
    func embed(_ v: NSView) { hosted?.removeFromSuperview(); v.frame = contentRect(); v.autoresizingMask = [.width, .height]; addSubview(v); hosted = v }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); hosted?.frame = contentRect() }

    /// Only the window that has the keyboard wears the black title bar; the others the grey one.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObservers.forEach { NotificationCenter.default.removeObserver($0) }
        keyObservers = []
        guard let w = window else { return }
        keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: w, queue: .main) { [weak self] _ in self?.needsDisplay = true }
        }
    }
    deinit { keyObservers.forEach { NotificationCenter.default.removeObserver($0) } }

    private var state: NeXTChrome.WindowState {
        guard let w = window, w.canBecomeKey else { return .key }   // a window that never takes the keyboard keeps the old look
        return w.isKeyWindow ? .key : .inactive
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.face.setFill(); ctx.fill(bounds)
        NeXTChrome.bevel(bounds, raised: true, width: 2, flipped: true, in: ctx)
        let bar = NSRect(x: border, y: border, width: bounds.width - border * 2, height: titleH)
        NeXTChrome.titleBar(bar, title: title, state: state, in: ctx)
        let s: CGFloat = 16
        let by = bar.midY - s / 2
        miniRect = NSRect(x: bar.minX + 3, y: by, width: s, height: s)
        NeXTChrome.button(miniRect, kind: .miniaturize, flipped: true, in: ctx)
        closeRect = NSRect(x: bar.maxX - 3 - s, y: by, width: s, height: s)
        NeXTChrome.button(closeRect, kind: .close, flipped: true, in: ctx)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if closeRect.insetBy(dx: -2, dy: -2).contains(p) { onClose(); return }
        if let onMiniaturize, miniRect.insetBy(dx: -2, dy: -2).contains(p) { onMiniaturize(); return }
        if p.y <= border + titleH { window?.dragWithMouse(from: event) }   // drag by the title bar
    }
}

// MARK: - Icon picker (bundled NeXT "Fleet" set + a custom-file fallback)

/// The "Change Icon…" chooser used by both docks and the running-app tiles. Instead of jumping
/// straight to an open panel, it shows the bundled NeXT icon set (`icons/fleet/`) in a scrollable
/// grid so a tile can be re-skinned with one click; an "Eigene…" button still opens the file
/// picker for a custom image. Wrapped in the standard NeXT window chrome.
final class NextIconPickerController {

    static let shared = NextIconPickerController()
    private var window: NSPanel?
    private init() {}

    /// `done(path, fillWhole)` — `fillWhole` is the state of the "Ganze Fläche füllen" checkbox:
    /// true → the pick fills the whole dock tile edge-to-edge (for the full-tile Fleet art), false
    /// → it sits inset on the silver dock tile (for a motif or custom photo).
    func present(done: @escaping (String, Bool) -> Void) {
        close()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 428, height: 460),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .modalPanel
        let root = NextWindowFrameView(title: "Choose Icon", onClose: { [weak self] in self?.close() })
        let picker = NextIconPickerView(icons: Self.bundledIcons(), frame: root.contentRect(),
                                        done: { [weak self] path, fill in self?.close(); done(path, fill) },
                                        onCustom: { [weak self] fill in self?.pickCustom(fill, done) })
        root.embed(picker)
        panel.contentView = root
        if let f = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: f.midX - 214, y: f.midY - 230)) }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = panel
    }

    private func pickCustom(_ fill: Bool, _ done: @escaping (String, Bool) -> Void) {
        close()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .icns, .image]
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { done(url.path, fill) }
    }

    func close() { window?.orderOut(nil); window = nil }

    /// The bundled NeXT icon set shipped in the active theme (`icons/fleet/*.png`), sorted.
    static func bundledIcons() -> [String] {
        guard let dir = ThemeManager.shared.activeTheme?.iconsDirectory.appendingPathComponent("fleet") else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension.lowercased() == "png" }.map { $0.path }.sorted()
    }
}

/// Picker body: the bundled-icon grid (scrolled by the authentic left `NextScroller`) plus a
/// bottom bar with a "Ganze Fläche füllen" checkbox and an "Eigene…" button (file picker).
final class NextIconPickerView: NSView {
    private let scroll = NSScrollView()
    private let grid = NextFileGridView(frame: .zero)
    private let scroller = NextScroller()
    private let scrollerW: CGFloat = 18
    private let barH: CGFloat = 40
    private let paneInset: CGFloat = 2
    private var customRect: NSRect = .zero
    private var checkRect: NSRect = .zero
    private var fillWhole = true      // Fleet art is full tiles → fill the cell by default
    private let done: (String, Bool) -> Void
    private let onCustom: (Bool) -> Void

    init(icons: [String], frame: NSRect, done: @escaping (String, Bool) -> Void, onCustom: @escaping (Bool) -> Void) {
        self.done = done; self.onCustom = onCustom
        super.init(frame: frame)
        wantsLayer = true
        scroll.hasVerticalScroller = false; scroll.hasHorizontalScroller = false
        scroll.drawsBackground = true; scroll.backgroundColor = NeXTChrome.face; scroll.borderType = .noBorder
        scroll.documentView = grid
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        scroller.attach(to: scroll); addSubview(scroller)
        let items = icons.map { path in
            NextFileItem(name: "", icon: NSImage(contentsOfFile: path) ?? NSImage(),
                         action: { [weak self] in self?.done(path, self?.fillWhole ?? true) })
        }
        grid.setItems(items, emptyDash: false)
        layoutBits()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); layoutBits() }

    private func contentPane() -> NSRect { NSRect(x: 2, y: 2, width: bounds.width - 4, height: bounds.height - 4 - barH) }
    private func layoutBits() {
        let pane = contentPane().insetBy(dx: paneInset, dy: paneInset)
        scroller.frame = NSRect(x: pane.minX, y: pane.minY, width: scrollerW, height: pane.height)
        scroll.frame = NSRect(x: pane.minX + scrollerW, y: pane.minY, width: pane.width - scrollerW, height: pane.height)
        grid.relayout(width: scroll.contentSize.width)
        scroller.refresh()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.face.setFill(); ctx.fill(bounds)
        NeXTChrome.bevel(contentPane(), raised: false, flipped: true, in: ctx)
        let by = bounds.height - barH + 8
        // "Ganze Fläche füllen" checkbox (left).
        checkRect = NSRect(x: 12, y: by, width: 16, height: 16)
        NeXTChrome.tile(checkRect, raised: !fillWhole, flipped: true, in: ctx)
        if fillWhole {
            let m = checkRect.insetBy(dx: 4, dy: 4); let p = NSBezierPath(); p.lineWidth = 2
            NeXTChrome.black.setStroke()
            p.move(to: NSPoint(x: m.minX, y: m.midY)); p.line(to: NSPoint(x: m.midX - 1, y: m.maxY)); p.line(to: NSPoint(x: m.maxX, y: m.minY)); p.stroke()
        }
        label("Ganze Fläche füllen", in: NSRect(x: 34, y: by, width: 180, height: 16), align: .left)
        // "Eigene…" button (right).
        customRect = NSRect(x: bounds.width - 122, y: by, width: 110, height: barH - 16)
        NeXTChrome.tile(customRect, raised: true, flipped: true, in: ctx)
        label("Eigene\u{2026}", in: customRect, align: .center)
    }
    private func label(_ s: String, in r: NSRect, align: NSTextAlignment) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        let a: [NSAttributedString.Key: Any] = [.font: NeXTChrome.labelFont(12), .foregroundColor: NSColor.black, .paragraphStyle: p]
        let sz = (s as NSString).size(withAttributes: a)
        (s as NSString).draw(in: NSRect(x: r.minX, y: r.midY - sz.height / 2, width: r.width, height: sz.height), withAttributes: a)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if checkRect.insetBy(dx: -4, dy: -4).contains(p) || (p.y >= checkRect.minY - 4 && p.y <= checkRect.maxY + 4 && p.x < 220) {
            fillWhole.toggle(); needsDisplay = true; return
        }
        if customRect.contains(p) { onCustom(fillWhole) }
    }
}
