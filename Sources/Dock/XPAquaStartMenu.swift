import AppKit

/// Windows XP · Aqua's Start menu (A01, Icons/Start.png): XP's two columns and its commands on a
/// white 10.0 menu that stands on the taskbar. Programs at the left with All Programs under them,
/// places at the right, the two ways out as words below.
class XPAquaStartMenuView: NSView, StartMenuPanel.SubmenuHost, KeyMenuLevel {
    enum Row: Equatable { case left(Int), allPrograms, right(Int), logOut, shutDown }

    static let rowHeight: CGFloat = 23, footRow: CGFloat = 22, rule: CGFloat = 9, icon: CGFloat = 17
    static let column: CGFloat = 197, pad: CGFloat = 5

    let data: StartMenuPanel.XPMenuData
    private let columnWidth: CGFloat
    /// What the screen has room for; only Be's menu scrolls inside itself, this one as a whole.
    let maxHeight: CGFloat
    var rects: [(row: Row, rect: NSRect)] = []
    private var rules: [NSRect] = []
    private var columnsHeight: CGFloat = 0
    private(set) var selected: Row?
    private(set) var submenuPanel: StartMenuPanel?
    private var open: Row?
    /// Windows waits this long before a list opens or closes under the pointer (MenuShowDelay);
    /// without it a list was gone before the pointer had crossed the rows between.
    static let menuShowDelay: TimeInterval = 0.4
    private var pending: DispatchWorkItem?
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }   // replaced in tests
    private let drag = ProgramDrag()
    var onDismiss: (() -> Void)?

    required init(data: StartMenuPanel.XPMenuData, maxWidth: CGFloat = 1000, maxHeight: CGFloat = .greatestFiniteMagnitude) {
        self.data = data
        self.maxHeight = maxHeight
        // Wider for a long name first, and only then cut.
        let font = XPAqua.font()
        let words = (data.leftItems + data.rightItems).map(\.title)
        let widest = words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        columnWidth = min(max(Self.column, ceil(12 + Self.icon + 8 + widest + 24)), 300, (maxWidth - 1) / 2)
        super.init(frame: .zero)
        layOut()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func layOut() {
        func run(_ items: [StartMenuPanel.MenuItem], x: CGFloat, _ row: (Int) -> Row) -> CGFloat {
            var y = Self.pad
            for (i, it) in items.enumerated() {
                let h = it.isSeparator ? Self.rule : Self.rowHeight
                let r = NSRect(x: x, y: y, width: columnWidth, height: h)
                if it.isSeparator { rules.append(NSRect(x: x + 10, y: y + 4, width: columnWidth - 20, height: 1)) } else { rects.append((row(i), r)) }
                y += h
            }
            return y
        }
        var left = run(data.leftItems, x: 0) { .left($0) }
        if !data.leftItems.isEmpty { rules.append(NSRect(x: 10, y: left + 4, width: columnWidth - 20, height: 1)); left += Self.rule }
        let right = run(data.rightItems, x: columnWidth + 1) { .right($0) }
        // All Programs ends the left column, level with the foot of the longer one.
        let bottom = max(left + Self.rowHeight, right)
        rects.insert((.allPrograms, NSRect(x: 0, y: bottom - Self.rowHeight, width: columnWidth, height: Self.rowHeight)), at: data.leftItems.filter { !$0.isSeparator }.count)
        columnsHeight = bottom
        let w = columnWidth * 2 + 1
        rules.append(NSRect(x: 10, y: bottom + 4, width: w - 20, height: 1))
        let foot = bottom + Self.rule
        rects.append((.logOut, NSRect(x: 0, y: foot, width: w, height: Self.footRow)))
        rects.append((.shutDown, NSRect(x: 0, y: foot + Self.footRow, width: w, height: Self.footRow)))
        setFrameSize(NSSize(width: w, height: foot + 2 * Self.footRow + Self.pad))
    }

    func rect(of row: Row) -> NSRect { rects.first { $0.row == row }?.rect ?? .zero }
    func item(_ row: Row) -> StartMenuPanel.MenuItem? {
        switch row {
        case .left(let i): return data.leftItems[i]
        case .right(let i): return data.rightItems[i]
        default: return nil
        }
    }
    func title(_ row: Row) -> String {
        switch row {
        case .allPrograms: return "All Programs"
        case .logOut: return data.userName.isEmpty ? "Log Out…" : "Log Out \(data.userName)…"
        case .shutDown: return "Shut Down…"
        default: return item(row)?.title ?? ""
        }
    }
    func submenu(_ row: Row) -> [StartMenuPanel.MenuItem]? {
        let items = row == .allPrograms ? data.allProgramsItems : item(row)?.submenuItems
        return items?.isEmpty == false ? items : nil
    }

    // MARK: Choosing

    func dismissSubmenu() {
        pending?.cancel()
        submenuPanel?.dismiss(); submenuPanel = nil; open = nil
    }

    private func showSubmenu(_ row: Row) {
        pending?.cancel()
        guard open != row, let items = submenu(row) else { return }
        dismissSubmenu()
        submenuPanel = SubmenuContentView.aquaFlyout(items, title: title(row), row: rect(of: row), in: self, over: row == .allPrograms, onDismiss: { [weak self] in self?.onDismiss?() })
        open = submenuPanel == nil ? nil : row
    }

    func choose(_ row: Row) {
        if submenu(row) != nil { showSubmenu(row); return }
        if let it = item(row), !it.isEnabled { return }
        onDismiss?()   // the action may open a window of its own
        switch row {
        case .allPrograms: data.allProgramsAction?()
        case .logOut: data.logOffAction?()
        case .shutDown: data.shutDownAction?()
        default: item(row)?.action?()
        }
    }

    private func select(_ row: Row?) {
        guard row != selected else { return }
        selected = row
        needsDisplay = true
    }

    // MARK: Pointer

    func row(at p: NSPoint) -> Row? { rects.first { $0.rect.contains(p) }?.row }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        let r = row(at: convert(event.locationInWindow, from: nil))
        guard r != selected, let r else { return }
        select(r)
        pending?.cancel()
        guard r != open else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if let list = submenuPanel, list.frame.contains(pointer()) { select(open) }   // the list lies over some rows
            else if submenu(r) != nil { showSubmenu(r) } else { dismissSubmenu() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.menuShowDelay, execute: work)
    }
    override func mouseExited(with event: NSEvent) { pending?.cancel(); select(open) }   // the pointer went into the list
    override func mouseDown(with event: NSEvent) {
        guard let r = row(at: convert(event.locationInWindow, from: nil)) else { return }
        if submenu(r) == nil, let it = item(r), drag.press(it, at: event) { return }
        choose(r)
    }
    override func mouseDragged(with event: NSEvent) { drag.dragged(event, from: self) { [weak self] in self?.onDismiss?() } }
    override func mouseUp(with event: NSEvent) {
        guard let r = row(at: convert(event.locationInWindow, from: nil)) else { return }
        if drag.release(over: item(r)?.bundleID) != nil { choose(r) }
    }
    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let r = row(at: p), let bid = item(r)?.bundleID else { return }
        CustomIconPicker.present(for: bid, in: self, at: p) { [weak self] in self?.onDismiss?() }
    }

    // MARK: Keyboard: up and down in a column and on through the foot, left and right between columns

    var keyRows: [KeyMenuRow] { rects.map { KeyMenuRow(label: title($0.row), selectable: item($0.row)?.isEnabled ?? true, submenu: submenu($0.row) != nil) } }
    var keyHighlight: Int? { selected.flatMap { s in rects.firstIndex { $0.row == s } } }
    func setKeyHighlight(_ i: Int) { dismissSubmenu(); select(rects[i].row); reveal(rects[i].row) }
    func reveal(_ row: Row) { scrollToVisible(rect(of: row)) }
    func activateKeyRow(_ i: Int) { choose(rects[i].row) }
    func keyForward() { if case .left = selected { across(right: true) } }
    func keyBack() { if case .right = selected { across(right: false) } }
    private func across(right: Bool) {
        guard let selected else { return }
        let y = rect(of: selected).midY
        let other = rects.filter { switch $0.row { case .right: return right; case .left, .allPrograms: return !right; default: return false } }
        guard let near = other.min(by: { abs($0.rect.midY - y) < abs($1.rect.midY - y) }) else { return }
        dismissSubmenu(); select(near.row)
    }

    // MARK: VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = rects.map { r in
            AccessibleHotspot.make(in: self, label: item(r.row)?.spoken ?? title(r.row), rect: r.rect, role: .menuItem) { [weak self] in self?.choose(r.row) }
        }
        return axParts
    }
    /// A name that had to be cut is read in full under the pointer.
    private var tips: [NSString] = []
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeAllToolTips()
        tips = []
        for r in rects where (title(r.row) as NSString).size(withAttributes: [.font: font(r.row)]).width > textRect(r.row, r.rect).width {
            tips.append(title(r.row) as NSString)
            addToolTip(r.rect, owner: tips.last!, userData: nil)
        }
    }

    // MARK: Drawing

    func font(_ row: Row) -> NSFont { XPAqua.font() }
    func textRect(_ row: Row, _ r: NSRect) -> NSRect {
        let x: CGFloat
        switch row {
        case .left, .right: x = r.minX + 12 + Self.icon + 8
        case .allPrograms: x = r.minX + 12
        case .logOut, .shutDown: x = r.minX + 21
        }
        return NSRect(x: x, y: r.midY - 8, width: r.maxX - x - (submenu(row) == nil ? 10 : 24), height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds.insetBy(dx: 0.5, dy: 0.5), radius: CGFloat = 5
        let path = NSBezierPath()   // rounded above, square where it stands on the bar
        path.move(to: NSPoint(x: b.minX, y: b.maxY))
        path.line(to: NSPoint(x: b.minX, y: b.minY + radius))
        path.appendArc(from: NSPoint(x: b.minX, y: b.minY), to: NSPoint(x: b.minX + radius, y: b.minY), radius: radius)
        path.line(to: NSPoint(x: b.maxX - radius, y: b.minY))
        path.appendArc(from: NSPoint(x: b.maxX, y: b.minY), to: NSPoint(x: b.maxX, y: b.minY + radius), radius: radius)
        path.line(to: NSPoint(x: b.maxX, y: b.maxY)); path.close()
        NSColor(white: 1, alpha: 0.955).setFill(); path.fill()

        let hair = 1 / (window?.backingScaleFactor ?? 2)
        NSColor.fromHex("#C5CAD1").setFill()
        NSRect(x: columnWidth, y: Self.pad, width: hair, height: columnsHeight - Self.pad).fill()
        NSColor.fromHex("#B9BEC5").setFill()
        rules.forEach { $0.fill() }

        for (row, r) in rects {
            let it = item(row), on = selected == row && (it?.isEnabled ?? true)
            if on { XPAqua.drawSelection(in: r, flipped: true) }
            let color: NSColor = on ? .white : it?.isEnabled == false ? XPAqua.ink.withAlphaComponent(0.45) : XPAqua.ink
            it?.icon?.draw(in: NSRect(x: r.minX + 12, y: (r.midY - Self.icon / 2).rounded(), width: Self.icon, height: Self.icon), from: .zero,
                           operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            (title(row) as NSString).draw(in: textRect(row, r), withAttributes: [.font: XPAqua.font(), .foregroundColor: color, .paragraphStyle: p])
            if submenu(row) != nil { XPAqua.drawArrow(at: NSPoint(x: r.maxX - 18, y: r.midY), color: color) }
        }
        NSColor.fromHex("#757E8E").setStroke(); path.lineWidth = 1; path.stroke()
    }
}
