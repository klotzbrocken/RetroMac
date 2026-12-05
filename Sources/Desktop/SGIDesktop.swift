import AppKit

// MARK: - IRIX 6.5 Indigo Magic chrome

/// The greys of IRIX 6.5's desktop and 4Dwm, measured off Lastenheft 34's two templates
/// (Find.png and Catalog.png, 1440 × 810, one template pixel per point).
enum SGIChrome {
    static let edge      = NSColor.fromHex("#454548")   // every box's dark outline
    static let light     = NSColor.fromHex("#F5F5EC")   // lit top and left
    static let face      = NSColor.fromHex("#C4C4BF")   // frames, menus, the menu bar
    static let shadow    = NSColor.fromHex("#606061")   // the shade one line in from the bottom and right
    static let sunkShade = NSColor.fromHex("#656564")   // a pressed box's top and left
    static let rowFace   = NSColor.fromHex("#D3D3CC")   // the Toolchest's rows
    static let headFace  = NSColor.fromHex("#B3B4B1")   // the Toolchest's title
    static let barFace   = NSColor.fromHex("#BEBEB9")   // a window's title bar
    static let pressed   = NSColor.fromHex("#BBBCBC")   // a Toolchest row whose menu is open
    static let menuHi    = NSColor.fromHex("#AAA9AC")   // the menu row under the pointer
    static let field     = NSColor.fromHex("#88AABE")   // the Icon Catalog's page
    static let square    = NSColor.fromHex("#C9C9C9")   // the square behind every icon
    static let thumb     = NSColor.fromHex("#AAAAA8")
    static let text      = NSColor.fromHex("#262626")
    static let disabled  = NSColor.fromHex("#8A8A87")
    static let tabFace   = NSColor.fromHex("#BCBCB7")
    static let tabFront  = NSColor.fromHex("#E2E1D9")
    static let tabEdge   = NSColor.fromHex("#565654")
    /// The page buttons down the Icon Catalog's left edge, one colour per page.
    static let pageColors = ["#C3D6E5", "#97B4CA", "#7191AC", "#918BA8"].map(NSColor.fromHex)

    /// IRIX lettered its desktop in Adobe Helvetica, oblique.
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Helvetica-BoldOblique" : "Helvetica-Oblique", size: size)
            ?? NSFontManager.shared.convert(bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size), toHaveTrait: .italicFontMask)
    }
    static func plainFont(_ size: CGFloat) -> NSFont { NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size) }

    /// A 4Dwm box: a dark outline, two lit lines along the top and left (shaded when sunken) and
    /// one shade line in from the bottom and right (lit when sunken). `flipped`: y runs down.
    static func bevel(_ r: NSRect, fill: NSColor?, sunken: Bool = false, flipped: Bool = true) {
        if let fill { fill.setFill(); r.fill() }
        let hi = sunken ? sunkShade : light, lo = sunken ? light : shadow
        func fromTop(_ k: CGFloat) -> CGFloat { flipped ? r.minY + k : r.maxY - 1 - k }
        func fromBottom(_ k: CGFloat) -> CGFloat { flipped ? r.maxY - 1 - k : r.minY + k }
        func hline(_ y: CGFloat, _ x0: CGFloat, _ x1: CGFloat) { NSRect(x: x0, y: y, width: max(0, x1 - x0), height: 1).fill() }
        hi.setFill()
        hline(fromTop(1), r.minX + 1, r.maxX - 1); hline(fromTop(2), r.minX + 1, r.maxX - 2)
        NSRect(x: r.minX + 1, y: r.minY + 1, width: 2, height: max(0, r.height - 2)).fill()
        lo.setFill()
        hline(fromBottom(2), r.minX + 3, r.maxX - 2)
        NSRect(x: r.maxX - 3, y: r.minY + (flipped ? 3 : 2), width: 1, height: max(0, r.height - 5)).fill()
        edge.setFill(); r.frame()
    }

    /// The small raised box a Toolchest row and a cascading menu entry wear at the right.
    static func cascadeBox(_ r: NSRect, flipped: Bool = true) { bevel(r, fill: face, flipped: flipped) }

    /// One line of text, vertically centred in `rect` (either way y runs).
    static func drawText(_ s: String, in rect: NSRect, font: NSFont, color: NSColor, align: NSTextAlignment = .left) {
        let st = NSMutableParagraphStyle(); st.alignment = align; st.lineBreakMode = .byTruncatingTail
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: st])
        let h = ceil(a.size().height)
        a.draw(in: NSRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h))
    }

    static func width(_ s: String, font: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font]).width) }
}

// MARK: - Controller

final class SGIDesktopController {
    static let shared = SGIDesktopController()
    private var window: NSPanel?
    private(set) var desktopView: SGIDesktopView?
    private var observers: [NSObjectProtocol] = []
    private var trashObserver: NSObjectProtocol?
    private var trashTimer: Timer?
    private(set) var trashFull = false
    private init() {}

    /// What outlives the desktop being built again (settings, screens, a theme switch and back):
    /// whether the Icon Catalog is open or minimized, its page, where it stands.
    struct CatalogState { var open = false; var minimized = false; var page = 0; var frame: NSRect?; var sortByName = false }
    var catalog = CatalogState()
    /// Desktop objects the user moved, by name.
    var movedObjects: [String: NSPoint] = [:]

    /// The launcher shortcut on IRIX: the Toolchest, for the keyboard.
    func openToolchest() -> Bool {
        guard window?.isVisible == true, let desktopView else { return false }
        desktopView.openToolchest()
        return true
    }

    /// QA (`RETROMAC_OPEN_SUBMENU`): "Icon Catalog" opens the catalog, "Find" a Toolchest row,
    /// "Find/Icon Catalog" that row with the entry lit.
    func qaOpen(_ name: String) -> Bool {
        guard window?.isVisible == true, let desktopView else { return false }
        if name == "Icon Catalog" { desktopView.openCatalog(page: nil); return true }
        let parts = name.split(separator: "/").map(String.init)
        desktopView.openRow(named: parts[0], highlight: parts.count > 1 ? parts[1] : nil)
        return true
    }

    func update() {
        // Note: for SGI IRIX the desktop IS the dock (dockStyle "none" → no DockView),
        // so it must show even in dock-only mode — not gated on dockOnly.
        guard let theme = ThemeManager.shared.activeTheme,
              let cfg = theme.config.sgiDesktop else { hide(); return }
        show(cfg: cfg, theme: theme)
    }

    func hide() {
        window?.orderOut(nil); window = nil; desktopView = nil
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        if let t = trashObserver { DistributedNotificationCenter.default().removeObserver(t); trashObserver = nil }
        trashTimer?.invalidate(); trashTimer = nil
    }

    private func show(cfg: DockThemeConfig.SGIDesktopConfig, theme: ThemeBundle) {
        // The main display (the one with the menu bar), not the one that happens to have the key window.
        guard let screen = NSScreen.screens.first else { return }
        let frame = screen.frame
        if window == nil {
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
            panel.title = "Desktop"   // what VoiceOver calls it; nothing shows it
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            panel.ignoresMouseEvents = false
            panel.contentView = NSView(frame: NSRect(origin: .zero, size: frame.size))
            self.window = panel
        }
        guard let content = window?.contentView else { return }
        window?.setFrame(frame, display: false)
        content.frame = NSRect(origin: .zero, size: frame.size)
        desktopView?.removeFromSuperview()
        KDEApps.prepare()   // the Icon Catalog's Applications page reads every installed app
        // Below the menu bar when it shows: the Toolchest and its menus stay on the usable area.
        let top = max(0, frame.maxY - screen.visibleFrame.maxY)
        let dv = SGIDesktopView(cfg: cfg, theme: theme, frame: content.bounds, topInset: top)
        dv.autoresizingMask = [.width, .height]
        content.addSubview(dv)
        desktopView = dv
        window?.orderFront(nil)
        if observers.isEmpty {
            observers.append(NotificationCenter.default.addObserver(forName: .minimizedWindowsChanged, object: nil, queue: .main) { [weak self] _ in
                self?.desktopView?.syncMinimized()
            })
            trashObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.finder.trashdirectory.changed"), object: nil, queue: .main) { [weak self] _ in
                TrashState.invalidate(); self?.refreshTrash()
            }
            trashTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.refreshTrash() }
        }
        refreshTrash()
    }

    private func refreshTrash() {
        TrashState.isEmpty { [weak self] empty in
            guard let self else { return }
            self.trashFull = !empty
            self.desktopView?.setTrashFull(!empty)
        }
    }
}

// MARK: - Desktop view (Toolchest, desktop objects, minimized windows, the Icon Catalog)

final class SGIDesktopView: NSView {
    private let cfg: DockThemeConfig.SGIDesktopConfig
    private let theme: ThemeBundle
    /// The menu bar's height when it shows: everything starts below it.
    private let topInset: CGFloat
    private var objects: [SGIIconView] = []
    private var minimized: [SGIIconView] = []
    private var minimizedSignature: String?
    private(set) var catalogView: SGICatalogView?
    private weak var selection: SGIIconView?
    private var pressedRow: Int?
    /// The keyboard's Toolchest menu stands where the stack does, and the stack steps aside.
    private var keyboardMenuOpen = false
    private var images: [String: NSImage] = [:]

    init(cfg: DockThemeConfig.SGIDesktopConfig, theme: ThemeBundle, frame: NSRect, topInset: CGFloat) {
        self.cfg = cfg; self.theme = theme; self.topInset = topInset
        super.init(frame: frame)
        buildObjects()
        syncMinimized()
        if SGIDesktopController.shared.catalog.open, !SGIDesktopController.shared.catalog.minimized { buildCatalog() }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    // MARK: Pictures

    private func themeImage(_ file: String) -> NSImage? {
        guard !file.isEmpty else { return nil }
        if let img = images[file] { return img }
        let img = NSImage(contentsOf: theme.iconsDirectory.appendingPathComponent(file))
        images[file] = img
        return img
    }

    /// The FTI renderings fill the grey square themselves; smaller pictures stand inside it.
    private func isFTI(_ img: NSImage) -> Bool { (img.representations.first?.pixelsWide ?? 0) >= 128 }

    /// An app's picture: the theme's FTI object when it maps one, else the Mac's icon.
    func appImage(bundleID: String?, path: String?) -> (NSImage?, Bool) {
        if let bid = bundleID, let file = theme.config.iconMappings[bid], let img = themeImage(file) { return (img, isFTI(img)) }
        if let path { return (NSWorkspace.shared.icon(forFile: path), false) }
        if let bid = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            return (NSWorkspace.shared.icon(forFile: url.path), false)
        }
        return (nil, false)
    }

    private func image(for e: DockThemeConfig.DesktopIconEntry) -> (NSImage?, Bool) {
        if let img = themeImage(e.icon) { return (img, isFTI(img)) }
        return e.type == "app" ? appImage(bundleID: e.bundleID, path: nil) : (nil, false)
    }

    // MARK: Desktop objects

    /// Down the right edge from the top, 100 pt apart (the template's System Disk, Home and
    /// Dumpster); then the minimized windows; a full column moves one in.
    private func slot(_ i: Int) -> NSRect {
        let rows = max(1, Int((bounds.height - topInset - 32) / 100))
        let col = i / rows, row = i % rows
        return NSRect(x: bounds.width - 120 - CGFloat(col) * 104, y: topInset + 32 + CGFloat(row) * 100, width: 100, height: 96)
    }

    private func buildObjects() {
        for (i, e) in cfg.shelf.enumerated() {
            let full = e.type == "trash" && SGIDesktopController.shared.trashFull
            let (img, fti) = full ? (themeImage(e.iconFull ?? e.icon), true) : image(for: e)
            let v = SGIIconView(name: e.name, image: img, fullBleed: fti, target: .entry(e), labelBox: true)
            v.frame = slot(i)
            if let moved = SGIDesktopController.shared.movedObjects[e.name] { v.setFrameOrigin(moved) }
            v.draggable = true
            v.onMoved = { SGIDesktopController.shared.movedObjects[$0.name] = $0.frame.origin }
            v.onSelect = { [weak self] in self?.select($0) }
            v.onOpen = { DesktopLauncher.launch(e) }
            addSubview(v, positioned: .below, relativeTo: catalogView)
            objects.append(v)
        }
    }

    func setTrashFull(_ full: Bool) {
        for v in objects {
            guard case .entry(let e) = v.target, e.type == "trash" else { continue }
            let img = themeImage(full ? (e.iconFull ?? e.icon) : e.icon)
            if v.image !== img { v.image = img }
        }
    }

    // MARK: Minimized windows

    /// Each minimized window as its own object under the desktop's, its app's picture and its
    /// title; a double-click restores that window alone. Without Accessibility the tracker only
    /// knows apps, and the objects say so.
    func syncMinimized() {
        let tracker = MinimizedWindowTracker.shared
        let wins = tracker.entries.filter { tracker.isLimited || !$0.isAppLevel }
        let catalogMin = SGIDesktopController.shared.catalog.minimized
        let signature = (catalogMin ? "catalog\n" : "") + wins.map { "\($0.pid)|\($0.title)|\(CFHash($0.window))" }.joined(separator: "\n")
        guard signature != minimizedSignature else { return }
        minimizedSignature = signature
        minimized.forEach { $0.removeFromSuperview() }
        minimized = []
        if catalogMin {
            let img = themeImage("iconbook.png")
            let v = SGIIconView(name: "Icon Catalog", image: img, fullBleed: true, target: .catalog, labelBox: true)
            v.onOpen = { [weak self] in self?.openCatalog(page: nil) }
            minimized.append(v)
        }
        var seen: [String: Int] = [:]
        for e in wins {
            let app = NSRunningApplication(processIdentifier: e.pid)?.localizedName ?? e.bundleID
            var name = e.isAppLevel || e.title.isEmpty ? app : e.title
            seen[name, default: 0] += 1
            if let n = seen[name], n > 1 { name += " (\(n))" }   // two windows of one title stay apart
            let (img, fti) = appImage(bundleID: e.bundleID, path: nil)
            let v = SGIIconView(name: name, image: img, fullBleed: fti, target: .window, labelBox: true)
            v.toolTip = e.isAppLevel ? "\(app): restoring one window needs Accessibility access for RetroMac." : "\(app): \(e.title)"
            v.onOpen = { tracker.activate(e) }
            minimized.append(v)
        }
        for (k, v) in minimized.enumerated() {
            v.frame = slot(cfg.shelf.count + k)
            v.onSelect = { [weak self] in self?.select($0) }
            addSubview(v, positioned: .below, relativeTo: catalogView)
        }
    }

    // MARK: Selection

    private func select(_ v: SGIIconView?) {
        if selection !== v { selection?.selected = false }
        selection = v
        v?.selected = true
        setNeedsDisplay(stackRect)   // Selected wakes up or greys out
    }

    private var hasSelection: Bool { selection?.window != nil }

    /// Toolchest ▸ Selected: what the selected object can do; nothing selected, nothing offered.
    func selectionItems() -> [Win31MenuItem] {
        guard let sel = selection, sel.window != nil else { return [] }
        var items = [Win31MenuItem("Open") { sel.onOpen?() }]
        switch sel.target {
        case .entry(let e) where e.type == "folder":
            let url = URL(fileURLWithPath: NSString(string: e.path ?? "~").expandingTildeInPath)
            items.append(Win31MenuItem("Open Unix Shell Here") {
                guard let term = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
                NSWorkspace.shared.open([url], withApplicationAt: term, configuration: NSWorkspace.OpenConfiguration())
            })
        case .entry(let e) where e.type == "app":
            if let bid = e.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                items.append(Win31MenuItem("Show in File Manager") { NSWorkspace.shared.activateFileViewerSelecting([url]) })
            }
        case .app(let a):
            items.append(Win31MenuItem("Show in File Manager") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) })
        default: break
        }
        return items
    }

    // MARK: Toolchest

    /// Measured off the template: the stack at 6/7, a 28 pt title, rows 33 pt apart.
    private var stackRect: NSRect {
        NSRect(x: 6, y: topInset + 7, width: 142, height: 36 + 33 * CGFloat(cfg.toolchest.count))
    }
    private var headRect: NSRect { NSRect(x: 8, y: topInset + 10, width: 138, height: 28) }
    private func rowRect(_ i: Int) -> NSRect { NSRect(x: 8, y: topInset + 39 + CGFloat(i) * 33, width: 137, height: 33) }

    private func rowEnabled(_ i: Int) -> Bool { cfg.toolchest[i].role != "selected" || hasSelection }

    override func draw(_ dirtyRect: NSRect) {
        guard dirtyRect.intersects(stackRect), !keyboardMenuOpen else { return }
        SGIChrome.bevel(stackRect, fill: SGIChrome.face)
        SGIChrome.bevel(headRect, fill: SGIChrome.headFace)
        SGIChrome.drawText("Toolchest", in: headRect.insetBy(dx: 14, dy: 0), font: SGIChrome.font(16, bold: true), color: SGIChrome.text)
        for (i, e) in cfg.toolchest.enumerated() {
            let r = rowRect(i), down = pressedRow == i
            SGIChrome.bevel(r, fill: down ? SGIChrome.pressed : SGIChrome.rowFace, sunken: down)
            SGIChrome.drawText(e.title, in: NSRect(x: r.minX + 10, y: r.minY - 2, width: r.width - 40, height: r.height),
                               font: SGIChrome.font(15), color: rowEnabled(i) ? SGIChrome.text : SGIChrome.disabled)
            SGIChrome.cascadeBox(NSRect(x: r.maxX - 20, y: (r.midY - 5).rounded(.down), width: 11, height: 10))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = cfg.toolchest.indices.first(where: { rowRect($0).contains(p) }) { openRow(i); return }
        select(nil)
    }

    /// A row's menu beside it, top-aligned with the row, the row pressed while it is open.
    func openRow(_ i: Int) {
        let e = cfg.toolchest[i]
        let items = e.role == "selected" ? selectionItems() : (e.submenu ?? []).map(toMenuItem)
        guard !items.isEmpty else { return }
        let r = rowRect(i)
        let overlay = Win31Menu.present(items: items, topLeft: NSPoint(x: stackRect.maxX - 4, y: bounds.height - r.minY),
                                        in: self, style: .sgi)
        pressedRow = i   // after present: it closed the menu before, which let go of its row
        setNeedsDisplay(stackRect)
        overlay.onDismiss = { [weak self] in
            guard let self else { return }
            self.pressedRow = nil; self.setNeedsDisplay(self.stackRect)
        }
    }

    func openRow(named title: String, highlight: String?) {
        guard let i = cfg.toolchest.firstIndex(where: { $0.title == title }) else { return }
        openRow(i)
        if let highlight, let sub = cfg.toolchest[i].submenu, let k = sub.firstIndex(where: { $0.title == highlight }) {
            Win31Menu.current?.setKeyHighlight(k)
        }
    }

    /// From the keyboard: the five rows as one menu over the stack, each opening its own.
    func openToolchest() {
        let sel = selectionItems()
        let items = cfg.toolchest.map { e -> Win31MenuItem in
            e.role == "selected" ? Win31MenuItem(e.title, enabled: !sel.isEmpty, submenu: sel)
                                 : Win31MenuItem(e.title, submenu: (e.submenu ?? []).map(toMenuItem))
        }
        let overlay = Win31Menu.present(items: items, topLeft: NSPoint(x: stackRect.minX, y: bounds.height - stackRect.minY),
                                        in: self, style: .sgi, header: "Toolchest")
        overlay.setKeyHighlight(0)
        keyboardMenuOpen = true; setNeedsDisplay(stackRect)
        overlay.onDismiss = { [weak self] in
            guard let self else { return }
            self.keyboardMenuOpen = false; self.setNeedsDisplay(self.stackRect)
        }
    }

    /// A Toolchest entry as a menu row, bound to its role first so a translated title still works.
    private func toMenuItem(_ e: DockThemeConfig.ToolchestEntry) -> Win31MenuItem {
        if let sub = e.submenu, !sub.isEmpty { return Win31MenuItem(e.title, submenu: sub.map(toMenuItem)) }
        switch e.role {
        case "search"?:
            return Win31MenuItem(e.title) { NSWorkspace.shared.showSearchResults(forQueryString: "") }
        case "catalog"?:
            return Win31MenuItem(e.title) { [weak self] in self?.openCatalog(page: nil) }
        case let r? where r.hasPrefix("catalog:"):
            let page = Int(r.dropFirst("catalog:".count)) ?? 0
            return Win31MenuItem(e.title) { [weak self] in self?.openCatalog(page: page) }
        default:
            if let it = e.item { return Win31MenuItem(e.title) { DesktopLauncher.launch(it) } }
            return Win31MenuItem(e.title, enabled: false)
        }
    }

    // MARK: Icon Catalog

    /// The one catalog: brought forward if it is open, restored if minimized, built if not;
    /// `page` nil keeps the last page.
    func openCatalog(page: Int?) {
        let c = SGIDesktopController.shared
        if let page, page < cfg.iconCatalog.count { c.catalog.page = page }
        c.catalog.open = true
        if c.catalog.minimized { c.catalog.minimized = false; syncMinimized() }
        if let v = catalogView {
            v.isHidden = false
            addSubview(v)   // to the front, inside this view
            v.show(page: c.catalog.page)
        } else {
            buildCatalog()
        }
    }

    private func buildCatalog() {
        let c = SGIDesktopController.shared
        let w = CGFloat(cfg.iconCatalog.first?.width ?? 868), h = CGFloat(cfg.iconCatalog.first?.height ?? 515)
        var f = c.catalog.frame ?? NSRect(x: 274, y: topInset + 126, width: w, height: h)
        f.size.width = min(f.width, bounds.width - 20); f.size.height = min(f.height, bounds.height - topInset - 10)
        f.origin.x = min(max(0, f.minX), bounds.width - f.width)
        f.origin.y = min(max(topInset, f.minY), bounds.height - f.height)
        let v = SGICatalogView(frame: f, pages: catalogPages(), page: min(c.catalog.page, cfg.iconCatalog.count - 1),
                               sortByName: c.catalog.sortByName)
        v.onClose = { [weak self, weak v] in
            c.catalog.open = false
            v?.removeFromSuperview(); self?.catalogView = nil
        }
        v.onMinimize = { [weak self, weak v] in
            c.catalog.minimized = true
            v?.removeFromSuperview(); self?.catalogView = nil
            self?.syncMinimized()
        }
        v.onPageChange = { c.catalog.page = $0 }
        v.onFrameChange = { c.catalog.frame = $0 }
        v.onSortChange = { c.catalog.sortByName = $0 }
        v.onSelect = { [weak self] in self?.select($0) }
        v.selectionItems = { [weak self] in self?.selectionItems() ?? [] }
        v.onRefresh = { [weak self, weak v] in
            guard let self else { return }
            KDEApps.prepare()
            v?.setPages(self.catalogPages())
        }
        v.maxFrame = { [weak self] in
            guard let self else { return .zero }
            return NSRect(x: 0, y: self.topInset, width: self.bounds.width, height: self.bounds.height - self.topInset)
        }
        addSubview(v)
        catalogView = v
    }

    /// The theme's pages, apps that are not installed left out; Applications names the apps the
    /// way the Mac does and ends with every other installed app.
    private func catalogPages() -> [SGICatalogView.Page] {
        cfg.iconCatalog.enumerated().map { index, group in
            var cells: [SGICatalogView.Cell] = []
            var listed = Set<String>()
            for e in group.items {
                var name = e.name
                if e.type == "app" {
                    guard let bid = e.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { continue }
                    listed.insert(bid)
                    if index == 0 { name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
                }
                let (img, fti) = image(for: e)
                cells.append(.init(name: name, image: img, fullBleed: fti, target: .entry(e)) { DesktopLauncher.launch(e) })
            }
            if index == 0 {
                for a in KDEApps.apps() where !(a.bundleID.map(listed.contains) ?? false) {
                    let (img, fti) = appImage(bundleID: a.bundleID, path: a.path)
                    cells.append(.init(name: a.title, image: img, fullBleed: fti, target: .app(a)) { KDEApps.open(a) })
                }
            }
            return SGICatalogView.Page(name: group.name, cells: cells)
        }
    }

    // MARK: Accessibility

    /// VoiceOver gets the Toolchest's rows besides the real subviews (objects, the catalog).
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = cfg.toolchest.indices.map { i in
            let part = AccessibleHotspot.make(in: self, label: cfg.toolchest[i].title, rect: rowRect(i), role: .menuButton) { [weak self] in self?.openRow(i) }
            part.setAccessibilityEnabled(rowEnabled(i))
            return part
        }
        return axParts + (super.accessibilityChildren() ?? [])
    }
}

// MARK: - An icon on the desktop or in the catalog

/// IRIX's object: the picture on its grey square, the name below in Helvetica oblique (on a
/// grey label on the desktop). A click selects, a double-click opens, desktop objects move.
final class SGIIconView: NSView {
    enum Target { case entry(DockThemeConfig.DesktopIconEntry), app(KDEApps.App), window, catalog }
    let name: String
    let target: Target
    var image: NSImage? { didSet { needsDisplay = true } }
    private let fullBleed: Bool
    private let labelBox: Bool
    var squareTop: CGFloat = 0 { didSet { needsDisplay = true } }
    var selected = false { didSet { if selected != oldValue { needsDisplay = true } } }
    var draggable = false
    var onSelect: ((SGIIconView) -> Void)?
    var onOpen: (() -> Void)?
    var onMoved: ((SGIIconView) -> Void)?
    private var dragOffset: NSPoint?
    private var didDrag = false

    static let square: CGFloat = 52

    init(name: String, image: NSImage?, fullBleed: Bool, target: Target, labelBox: Bool) {
        self.name = name; self.image = image; self.fullBleed = fullBleed; self.target = target; self.labelBox = labelBox
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let sq = NSRect(x: ((bounds.width - Self.square) / 2).rounded(), y: squareTop, width: Self.square, height: Self.square)
        SGIChrome.square.setFill(); sq.fill()
        image?.draw(in: fullBleed ? sq : sq.insetBy(dx: 7, dy: 7), from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)])
        let st = NSMutableParagraphStyle(); st.alignment = .center; st.lineBreakMode = .byWordWrapping
        let a = NSAttributedString(string: name, attributes: [.font: SGIChrome.font(15), .paragraphStyle: st,
                                                              .foregroundColor: selected ? SGIChrome.light : SGIChrome.text])
        let maxH = min(bounds.height - sq.maxY - 2, 36)
        let tb = a.boundingRect(with: NSSize(width: bounds.width - 8, height: maxH), options: [.usesLineFragmentOrigin])
        let label = NSRect(x: ((bounds.width - tb.width) / 2 - 4).rounded(), y: sq.maxY + 2, width: ceil(tb.width) + 8, height: min(ceil(tb.height) + 2, maxH))
        if labelBox || selected { (selected ? SGIChrome.edge : SGIChrome.square).setFill(); label.fill() }
        a.draw(with: NSRect(x: 4, y: label.minY + 1, width: bounds.width - 8, height: label.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?(self)
        didDrag = false
        if event.clickCount >= 2 { onOpen?(); return }
        if draggable, let parent = superview {
            let m = parent.convert(event.locationInWindow, from: nil)
            dragOffset = NSPoint(x: m.x - frame.minX, y: m.y - frame.minY)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard draggable, let off = dragOffset, let parent = superview else { return }
        didDrag = true
        let m = parent.convert(event.locationInWindow, from: nil)
        setFrameOrigin(NSPoint(x: max(0, min(m.x - off.x, parent.bounds.width - frame.width)),
                               y: max(0, min(m.y - off.y, parent.bounds.height - frame.height))))
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag { onMoved?(self) }
        dragOffset = nil; didDrag = false
    }

    // VoiceOver: a button that opens what a double-click opens.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { name }
    override func accessibilityHelp() -> String? { toolTip }
    override func accessibilityPerformPress() -> Bool { onOpen?(); return true }
}
