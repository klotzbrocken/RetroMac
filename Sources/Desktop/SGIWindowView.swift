import AppKit

/// IRIX 6.5's Icon Catalog in a 4Dwm frame, after Lastenheft 34's Catalog.png: the window menu
/// box, minimize and maximize in the title bar, a menu bar (Page, Selected, Sort, View, Help),
/// the light blue page with its coloured page buttons and scroll bar, the page tabs below and
/// a count of the items shown. Draggable by the title, resizable at the edges.
final class SGICatalogView: NSView {
    struct Cell {
        let name: String
        let image: NSImage?
        let fullBleed: Bool
        let target: SGIIconView.Target
        let open: () -> Void
    }
    struct Page { let name: String; let cells: [Cell] }

    private(set) var pages: [Page]
    private(set) var page: Int
    private var sortByName: Bool

    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onPageChange: ((Int) -> Void)?
    var onFrameChange: ((NSRect) -> Void)?
    var onSortChange: ((Bool) -> Void)?
    var onSelect: ((SGIIconView?) -> Void)?
    var onRefresh: (() -> Void)?
    var selectionItems: (() -> [Win31MenuItem])?
    var maxFrame: (() -> NSRect)?

    private let clip = FlippedClip(frame: .zero)
    private var cells: [SGIIconView] = []
    private var scrollY: CGFloat = 0
    private var contentH: CGFloat = 0

    private var dragOffset: NSPoint?
    private var thumbGrab: CGFloat?
    private var resizeEdges: (l: Bool, r: Bool, t: Bool, b: Bool)?
    private var resizeStart: NSRect = .zero
    private var savedFrame: NSRect?
    private let minSize = NSSize(width: 420, height: 300)

    /// The grid of the template: cells 159 × 112 pt, the square 19 pt below a row's top.
    static let cellW: CGFloat = 159, cellH: CGFloat = 112

    init(frame: NSRect, pages: [Page], page: Int, sortByName: Bool) {
        self.pages = pages; self.page = max(0, page); self.sortByName = sortByName
        super.init(frame: frame)
        clip.clipsToBounds = true
        addSubview(clip)
        rebuildCells()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    var title: String { "Icon Catalog: \(pages[page].name) (Page \(page + 1) of \(pages.count))" }
    override func accessibilityLabel() -> String? { title }

    // MARK: Pages

    func show(page p: Int) {
        guard p != page else { return }
        page = min(max(0, p), pages.count - 1)
        scrollY = 0
        rebuildCells()
        onPageChange?(page)
    }

    func setPages(_ new: [Page]) {
        pages = new
        page = min(page, pages.count - 1)
        rebuildCells()
    }

    private func rebuildCells() {
        cells.forEach { $0.removeFromSuperview() }
        let list = sortByName ? pages[page].cells.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } : pages[page].cells
        cells = list.map { c in
            let v = SGIIconView(name: c.name, image: c.image, fullBleed: c.fullBleed, target: c.target, labelBox: false)
            v.squareTop = 19
            v.onSelect = { [weak self] in self?.onSelect?($0) }
            v.onOpen = c.open
            clip.addSubview(v)
            return v
        }
        relayout()
        needsDisplay = true
    }

    // MARK: Geometry (offsets measured off the template's 868 × 515 window)

    private var titleBox: NSRect { NSRect(x: 4, y: 3, width: bounds.width - 49, height: 25) }
    private var menuBox: NSRect { NSRect(x: 8, y: 6, width: 17, height: 19) }
    private var minBox: NSRect { NSRect(x: bounds.width - 43, y: 3, width: 18, height: 25) }
    private var maxBox: NSRect { NSRect(x: bounds.width - 23, y: 3, width: 18, height: 25) }
    private var field: NSRect { NSRect(x: 6, y: 55, width: bounds.width - 26, height: bounds.height - 113) }
    private func pageButton(_ i: Int) -> NSRect { NSRect(x: 7, y: 57 + 29 * CGFloat(i), width: 24, height: 28) }
    private var gridRect: NSRect { NSRect(x: 31, y: 58, width: field.maxX - 34, height: field.height - 6) }
    private var scrollBar: NSRect { NSRect(x: bounds.width - 20, y: 55, width: 16, height: field.height + 1) }
    private var statusRect: NSRect { NSRect(x: 13, y: bounds.height - 23, width: bounds.width - 26, height: 18) }

    private let menuTitles = ["Page", "Selected", "Sort", "View"]
    private let menuX: [CGFloat] = [13, 78, 174, 237]
    private func menuRect(_ i: Int) -> NSRect {
        let font = SGIChrome.font(15)
        if i == menuTitles.count {   // Help, at the right end
            let w = SGIChrome.width("Help", font: font)
            return NSRect(x: bounds.width - 25 - w - 6, y: 28, width: w + 12, height: 27)
        }
        return NSRect(x: menuX[i] - 6, y: 28, width: SGIChrome.width(menuTitles[i], font: font) + 12, height: 27)
    }

    private func tabRect(_ i: Int) -> NSRect {
        var x: CGFloat = 11
        for k in 0..<i { x += tabWidth(k) + 6 }
        return NSRect(x: x, y: bounds.height - 51, width: tabWidth(i), height: 24)
    }
    private func tabWidth(_ i: Int) -> CGFloat { SGIChrome.width(pages[i].name, font: SGIChrome.font(15, bold: true)) + 52 }

    private var maxScroll: CGFloat { max(0, contentH - gridRect.height) }
    private var thumbRect: NSRect {
        let track = scrollBar.insetBy(dx: 2, dy: 2)
        let f = contentH > 0 ? min(1, gridRect.height / contentH) : 1
        let h = max(24, (track.height * f).rounded())
        let y = track.minY + (maxScroll > 0 ? (track.height - h) * scrollY / maxScroll : 0)
        return NSRect(x: track.minX, y: y.rounded(), width: track.width, height: h)
    }

    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); relayout() }

    private func relayout() {
        let g = gridRect
        clip.frame = g
        let cols = max(1, Int((g.width - 8) / Self.cellW))
        let rows = Int(ceil(Double(cells.count) / Double(cols)))
        contentH = CGFloat(rows) * Self.cellH + 8
        scrollY = min(max(0, scrollY), maxScroll)
        for (i, v) in cells.enumerated() {
            v.frame = NSRect(x: 8 + CGFloat(i % cols) * Self.cellW, y: CGFloat(i / cols) * Self.cellH - scrollY,
                             width: Self.cellW, height: Self.cellH)
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        SGIChrome.bevel(bounds, fill: SGIChrome.face)
        // Title bar: the window menu box, the title, minimize and maximize.
        SGIChrome.bevel(titleBox, fill: SGIChrome.barFace)
        SGIChrome.bevel(menuBox, fill: SGIChrome.face)
        NSColor.fromHex("#383838").setFill()
        NSRect(x: menuBox.minX + 3, y: menuBox.midY - 1, width: 10, height: 2).fill()
        SGIChrome.bevel(minBox, fill: SGIChrome.face)
        SGIChrome.bevel(maxBox, fill: SGIChrome.face)
        SGIChrome.drawText(title, in: NSRect(x: 32, y: titleBox.minY, width: titleBox.maxX - 40, height: titleBox.height - 1),
                           font: SGIChrome.font(15), color: SGIChrome.text)
        // Menu bar.
        for i in 0...menuTitles.count {
            let r = menuRect(i)
            SGIChrome.drawText(i == menuTitles.count ? "Help" : menuTitles[i], in: r.insetBy(dx: 6, dy: 0), font: SGIChrome.font(15), color: SGIChrome.text)
        }
        // The page, its page buttons and the scroll bar.
        SGIChrome.bevel(field, fill: SGIChrome.field, sunken: true)
        for i in pages.indices {
            SGIChrome.bevel(pageButton(i), fill: SGIChrome.pageColors[i % SGIChrome.pageColors.count], sunken: i == page)
        }
        SGIChrome.bevel(scrollBar, fill: SGIChrome.face)
        SGIChrome.bevel(thumbRect, fill: SGIChrome.thumb)
        // Tabs: trapezoids hanging under the page, the front one light and bold.
        for i in pages.indices {
            let r = tabRect(i), front = i == page
            let p = NSBezierPath()
            p.move(to: NSPoint(x: r.minX, y: r.minY + 0.5)); p.line(to: NSPoint(x: r.maxX, y: r.minY + 0.5))
            p.line(to: NSPoint(x: r.maxX - 6, y: r.maxY - 0.5)); p.line(to: NSPoint(x: r.minX + 6, y: r.maxY - 0.5)); p.close()
            (front ? SGIChrome.tabFront : SGIChrome.tabFace).setFill(); p.fill()
            SGIChrome.tabEdge.setStroke(); p.lineWidth = 1; p.stroke()
            SGIChrome.drawText(pages[i].name, in: r, font: SGIChrome.font(15, bold: front), color: SGIChrome.text, align: .center)
        }
        SGIChrome.drawText("\(cells.count) items shown", in: statusRect, font: SGIChrome.plainFont(12), color: SGIChrome.text)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        superview?.addSubview(self)   // to the front
        let p = convert(event.locationInWindow, from: nil)
        if menuBox.contains(p) { showWindowMenu(); return }
        if minBox.contains(p) { onMinimize?(); return }
        if maxBox.contains(p) { toggleMax(); return }
        if let i = (0...menuTitles.count).first(where: { menuRect($0).contains(p) }) { showMenu(i); return }
        if let i = pages.indices.first(where: { pageButton($0).contains(p) || tabRect($0).contains(p) }) { show(page: i); return }
        if thumbRect.contains(p) { thumbGrab = p.y - thumbRect.minY; return }
        if scrollBar.contains(p) { scroll(by: p.y < thumbRect.minY ? -gridRect.height : gridRect.height); return }
        if savedFrame == nil {
            let e = (l: p.x <= 5, r: p.x >= bounds.width - 5, t: p.y <= 5, b: p.y >= bounds.height - 5)
            if e.l || e.r || e.t || e.b { resizeEdges = e; resizeStart = frame; return }
        }
        if titleBox.contains(p) {
            if event.clickCount >= 2 { toggleMax(); return }
            if savedFrame == nil, let parent = superview {
                let m = parent.convert(event.locationInWindow, from: nil)
                dragOffset = NSPoint(x: m.x - frame.minX, y: m.y - frame.minY)
            }
            return
        }
        if field.contains(p) { onSelect?(nil) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let parent = superview else { return }
        if let grab = thumbGrab {
            let p = convert(event.locationInWindow, from: nil)
            let track = scrollBar.insetBy(dx: 2, dy: 2), room = track.height - thumbRect.height
            if room > 0 { scrollY = (p.y - grab - track.minY) / room * maxScroll; relayout(); needsDisplay = true }
            return
        }
        let m = parent.convert(event.locationInWindow, from: nil)   // the desktop is flipped too
        if let e = resizeEdges {
            let s = resizeStart; var f = s
            if e.r { f.size.width = max(minSize.width, m.x - s.minX) }
            if e.b { f.size.height = max(minSize.height, m.y - s.minY) }
            if e.l { let nx = min(m.x, s.maxX - minSize.width); f.origin.x = nx; f.size.width = s.maxX - nx }
            if e.t { let ny = min(m.y, s.maxY - minSize.height); f.origin.y = ny; f.size.height = s.maxY - ny }
            frame = f; needsDisplay = true
            return
        }
        guard let off = dragOffset else { return }
        setFrameOrigin(NSPoint(x: m.x - off.x, y: max(0, m.y - off.y)))
    }

    override func mouseUp(with event: NSEvent) {
        if dragOffset != nil || resizeEdges != nil { onFrameChange?(frame) }
        dragOffset = nil; resizeEdges = nil; thumbGrab = nil
    }

    override func scrollWheel(with e: NSEvent) { scroll(by: -e.scrollingDeltaY) }

    private func scroll(by dy: CGFloat) {
        scrollY = min(max(0, scrollY + dy), maxScroll)
        relayout(); needsDisplay = true
    }

    private func toggleMax() {
        if let saved = savedFrame { savedFrame = nil; frame = saved }
        else if let full = maxFrame?(), full.width > 0 { savedFrame = frame; frame = full }
        needsDisplay = true
        onFrameChange?(frame)
    }

    // MARK: Menus

    /// A point of this (flipped) view in the y-up terms of the menu overlay on the desktop.
    private func menuAnchor(_ p: NSPoint) -> NSPoint? {
        guard let host = superview else { return nil }
        let q = convert(p, to: host)
        return NSPoint(x: q.x, y: host.bounds.height - q.y)
    }

    private func present(_ items: [Win31MenuItem], under r: NSRect) {
        guard let host = superview, let tl = menuAnchor(NSPoint(x: r.minX, y: r.maxY)) else { return }
        Win31Menu.present(items: items, topLeft: tl, in: host, style: .sgi)
    }

    private func showWindowMenu() {
        present([
            Win31MenuItem("Restore", enabled: savedFrame != nil) { [weak self] in self?.toggleMax() },
            Win31MenuItem("Minimize") { [weak self] in self?.onMinimize?() },
            Win31MenuItem("Maximize", enabled: savedFrame == nil) { [weak self] in self?.toggleMax() },
            .separator,
            Win31MenuItem("Close") { [weak self] in self?.onClose?() },
        ], under: menuBox)
    }

    private func showMenu(_ i: Int) {
        let items: [Win31MenuItem]
        switch i {
        case 0:
            items = pages.indices.map { k in Win31MenuItem(pages[k].name) { [weak self] in self?.show(page: k) } }
                + [.separator, Win31MenuItem("Close") { [weak self] in self?.onClose?() }]
        case 1:
            let sel = selectionItems?() ?? []
            items = sel.isEmpty ? [Win31MenuItem("Open", enabled: false)] : sel
        case 2:
            items = [Win31MenuItem(sortByName ? "Sort By Catalog Order" : "Sort By Name") { [weak self] in
                guard let self else { return }
                self.sortByName.toggle(); self.onSortChange?(self.sortByName); self.rebuildCells()
            }]
        case 3:
            items = [Win31MenuItem("Refresh") { [weak self] in self?.onRefresh?() }]
        default:
            items = [Win31MenuItem("Icon Catalog Help") { ThemeReadmeController.shared.showForActiveTheme() }]
        }
        present(items, under: menuRect(i))
    }

    // MARK: Accessibility

    /// VoiceOver gets the title bar's boxes, the menus and the page tabs ahead of the icons
    /// (SGIIconViews, accessible themselves). Moving and resizing have no counterpart.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityChildren() -> [Any]? {
        var parts = [
            AccessibleHotspot.make(in: self, label: "Window menu", rect: menuBox) { [weak self] in self?.showWindowMenu() },
            AccessibleHotspot.make(in: self, label: "Minimize", rect: minBox) { [weak self] in self?.onMinimize?() },
            AccessibleHotspot.make(in: self, label: savedFrame != nil ? "Restore" : "Maximize", rect: maxBox) { [weak self] in self?.toggleMax() },
        ]
        for i in 0...menuTitles.count {
            parts.append(AccessibleHotspot.make(in: self, label: i == menuTitles.count ? "Help" : menuTitles[i], rect: menuRect(i), role: .menuButton) { [weak self] in self?.showMenu(i) })
        }
        for i in pages.indices {
            let tab = AccessibleHotspot.make(in: self, label: pages[i].name, rect: tabRect(i), role: .radioButton) { [weak self] in self?.show(page: i) }
            tab.setAccessibilityValue(i == page ? 1 : 0)
            parts.append(tab)
        }
        axParts = parts
        return axParts + (super.accessibilityChildren() ?? [])
    }
}
