import AppKit

/// The outer Windows 3.1 Program Manager frame: beveled border, title bar, a menu bar
/// (File/Options/Window/Help with working popups), and a gray workspace hosting the
/// group windows. Draggable by its title bar.
final class ProgramManagerView: NSView {

    private let config: DockThemeConfig.ProgramManagerConfig
    private let themeBundle: ThemeBundle?

    // Lastenheft 35's template: 28-px title and menu bars at 1280 points, a little less here.
    private let titleBarHeight: CGFloat = 26
    private let menuBarHeight: CGFloat = 26
    private let borderWidth: CGFloat = 4
    private let captionButtonW: CGFloat = 20

    private let workspace = WorkspaceView(frame: .zero)
    private var groups: [ProgramGroupView] = []
    private weak var activeGroup: ProgramGroupView?

    /// Windows 3.0's look (Lastenheft 65), in its reference pixels.
    private let win30 = Win30.isActive
    private var grid: Win30.Grid { Win30.Grid(bounds, scale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2) }

    // Minimized group slot scales with the icon-size slider; 3.0's are 75 apart.
    private var minIconW: CGFloat { win30 ? 75 * Win30.u : max(103, ProgramItemView.iconSize + 28) }
    private var minIconH: CGFloat { win30 ? 48 * Win30.u : ProgramItemView.iconSize + 26 }
    private var minIconTop: CGFloat { workspace.bounds.height - (win30 ? 57 * Win30.u : minIconH + 6) }   // 3.0's group icon starts 3 rows down
    private var minIconX: CGFloat { win30 ? 1.5 * Win30.u : 8 }
    private var minIconGap: CGFloat { win30 ? 0 : 8 }

    private var dragOffset: NSPoint?
    private var didPosition = false

    // PM self-minimize state (#6)
    private var isMinimized = false
    private var isMaximized = false
    private var savedPMFrame: NSRect = .zero
    private var restoredFrame: NSRect = .zero   // the frame before Maximize
    private var pendingSystemMenu: DispatchWorkItem?
    /// The Program Manager went to or came back from its desktop icon.
    var onMinimizedChange: ((Bool) -> Void)?
    private let pmIcon: NSImage?
    private let animator = ZoomRectAnimator()

    // Menu label hit rects (self coords), filled during draw
    private var menuRects: [(String, NSRect)] = []

    init(config: DockThemeConfig.ProgramManagerConfig, themeBundle: ThemeBundle?, frame: NSRect) {
        self.config = config
        self.themeBundle = themeBundle
        self.pmIcon = themeBundle.flatMap {
            NSImage(contentsOf: $0.iconsDirectory.appendingPathComponent("progman.png"))
        }
        super.init(frame: frame)
        addSubview(workspace)
        for g in config.groups where g.onDemand != true { addGroup(g) }
        ProgramItemView.didLaunch = { [weak self] in
            if ProgramManagerStore.minimizeOnUse { self?.minimizePM() }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    private func addGroup(_ g: DockThemeConfig.ProgramGroup) -> ProgramGroupView {
        let gv = ProgramGroupView(group: g, themeBundle: themeBundle)
        gv.onActivate = { [weak self] grp in self?.activate(grp) }
        gv.onStateChange = { [weak self] _ in self?.layoutMinimizedIcons() }
        gv.onMinimizeRequested = { [weak self] grp in self?.minimizeGroup(grp) }
        gv.onRestoreRequested = { [weak self] grp in self?.restoreGroup(grp) }
        gv.onActivateNext = { [weak self] grp in self?.activateNext(after: grp) }
        gv.onCloseRequested = { [weak self] grp in self?.closeGroup(grp) }
        workspace.addSubview(gv)
        groups.append(gv)
        return gv
    }

    /// 3.0's Applications…: the group window on demand, at its place from the manifest.
    private func openOnDemand(_ g: DockThemeConfig.ProgramGroup) {
        if let gv = groups.first(where: { $0.group.name == g.name }) {
            if gv.isMinimized { restoreGroup(gv) } else { activate(gv) }
            return
        }
        let gv = addGroup(g)
        let k = win30 ? Win30.u : 1
        gv.frame = NSRect(x: CGFloat(g.x ?? 0) * k, y: CGFloat(g.y ?? 0) * k, width: CGFloat(g.width ?? 456) * k, height: CGFloat(g.height ?? 218) * k)
        gv.relayout()
        activate(gv)
        layoutMinimizedIcons()
    }

    #if DEBUG
    func qaApplications() {
        if let main = groups.first, !main.isMinimized { main.minimize(); layoutMinimizedIcons() }
        guard let g = config.groups.first(where: { $0.onDemand == true }) else { return P120.qa("no on-demand group") }
        openOnDemand(g)
        let gv = groups.first { $0.group.name == g.name }
        gv?.selectItem(named: "Word")
        P120.qa("applications open \(gv?.frame ?? .zero) in \(frame)")
    }
    #endif

    private func closeGroup(_ grp: ProgramGroupView) {
        grp.removeFromSuperview()
        groups.removeAll { $0 === grp }
        if activeGroup === grp { activeGroup = nil; if let next = groups.last(where: { !$0.isMinimized }) { activate(next) } }
        layoutMinimizedIcons()
    }

    override var isFlipped: Bool { false }

    // MARK: - Layout

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutWorkspace()
    }

    /// Called by the controller once the view is in the hierarchy at its final size.
    func performInitialLayout() {
        layoutWorkspace()
    }

    private func layoutWorkspace() {
        workspace.frame = win30 ? grid.r(4, 42, grid.w - 8, grid.h - 46) : NSRect(x: borderWidth, y: borderWidth,
                                 width: bounds.width - borderWidth * 2,
                                 height: bounds.height - titleBarHeight - menuBarHeight - borderWidth * 2)
        positionGroupsIfNeeded()
    }

    private func positionGroupsIfNeeded() {
        guard !didPosition, workspace.bounds.width > 0 else { return }
        didPosition = true
        var fallback: CGFloat = 12
        let k = win30 ? Win30.u : 1   // 3.0's groups are given in reference pixels
        for (i, gv) in groups.enumerated() {
            let g = gv.group
            let w = CGFloat(g.width ?? 280), h = CGFloat(g.height ?? 180)
            let x = CGFloat(g.x ?? Int(fallback))
            let y = CGFloat(g.y ?? Int(12 + CGFloat(i) * 26))
            if g.x == nil { fallback += 28 }
            gv.frame = NSRect(x: x * k, y: y * k, width: w * k, height: h * k)   // flipped workspace → top-left origin
            gv.relayout()
            if g.minimized == true { gv.minimize() }
        }
        if let first = groups.first(where: { !$0.isMinimized }) ?? groups.first {
            activate(first)
            if win30 { first.selectFirstItem() }   // 3.0's first start: File Manager's name chosen
        }
        layoutMinimizedIcons()
    }

    private func layoutMinimizedIcons() {
        var x = minIconX
        let y = minIconTop   // flipped → bottom
        for gv in groups where gv.isMinimized {
            gv.frame = NSRect(x: x, y: y, width: minIconW, height: minIconH)
            x += minIconW + minIconGap
        }
    }

    private func activate(_ grp: ProgramGroupView) {
        // Clear minimized-icon selection on all other groups
        for other in groups where other !== grp { other.setMinimizedSelected(false) }
        if activeGroup !== grp {
            activeGroup?.setActive(false)
            activeGroup = grp
            grp.setActive(true)
        }
        workspace.addSubview(grp)   // bring to front
    }

    private func activateNext(after grp: ProgramGroupView) {
        guard let idx = groups.firstIndex(where: { $0 === grp }), groups.count > 1 else { return }
        let next = groups[(idx + 1) % groups.count]
        if next.isMinimized { restoreGroup(next) } else { activate(next) }
    }

    private func nextMinimizedSlot() -> NSRect {
        let count = groups.filter { $0.isMinimized }.count
        return NSRect(x: minIconX + CGFloat(count) * (minIconW + minIconGap), y: minIconTop, width: minIconW, height: minIconH)
    }

    private func minimizeGroup(_ grp: ProgramGroupView) {
        guard !grp.isMinimized else { return }
        let target = nextMinimizedSlot()
        animator.animate(in: workspace, from: grp.frame, to: target) { [weak self] in
            grp.minimize()
            self?.layoutMinimizedIcons()
        }
    }

    private func restoreGroup(_ grp: ProgramGroupView) {
        guard grp.isMinimized else { return }
        let target = grp.savedFrame != .zero ? grp.savedFrame : grp.frame
        animator.animate(in: workspace, from: grp.frame, to: target, speedMultiplier: 1.25) { [weak self] in
            grp.restore()
            self?.activate(grp)
            self?.layoutMinimizedIcons()
        }
    }

    // MARK: - PM self-minimize (#6)

    private var pmIconSlot: NSRect {
        let w = max(100, ProgramItemView.iconSize + 36)
        let h = ProgramItemView.iconSize + 28
        return NSRect(x: 24, y: 24, width: w, height: h)   // bottom-left of the desktop overlay
    }

    private func minimizePM() {
        guard !isMinimized, let parent = superview else { return }
        savedPMFrame = frame
        animator.animate(in: parent, from: frame, to: pmIconSlot) { [weak self] in
            guard let self = self else { return }
            self.isMinimized = true
            self.workspace.isHidden = true
            self.frame = self.pmIconSlot
            self.needsDisplay = true
            self.onMinimizedChange?(true)
        }
    }

    private func restorePM() {
        guard isMinimized, let parent = superview else { return }
        let target = savedPMFrame != .zero ? savedPMFrame : frame
        animator.animate(in: parent, from: frame, to: target, speedMultiplier: 1.25) { [weak self] in
            guard let self = self else { return }
            self.isMinimized = false
            self.frame = target
            self.workspace.isHidden = false
            self.needsDisplay = true
            self.onMinimizedChange?(false)
        }
    }

    /// Switch To on the Task List's Program Manager row.
    func restoreFromTaskList() { if isMinimized { restorePM() } }

    /// Maximize fills the screen's visible area; again (or Restore) goes back to the frame before.
    private func toggleMaximizePM() {
        guard !isMinimized, let parent = superview, let win = window, let screen = win.screen ?? NSScreen.main else { return }
        if isMaximized {
            frame = restoredFrame
        } else {
            restoredFrame = frame
            let vf = screen.visibleFrame
            frame = parent.convert(win.convertFromScreen(vf), from: nil).integral
        }
        isMaximized.toggle()
        needsDisplay = true
    }

    /// Restore / Move / Size / Minimize / Maximize / Close / Switch To, from the system box.
    private func showSystemMenu() {
        guard let host = window?.contentView else { return }
        let tl = convert(NSPoint(x: systemBoxRect.minX, y: systemBoxRect.minY), to: host)
        Win31Menu.present(items: [
            Win31MenuItem("&Restore", enabled: isMaximized) { [weak self] in self?.toggleMaximizePM() },
            Win31MenuItem("&Move", enabled: !isMaximized),
            Win31MenuItem("&Size", enabled: !isMaximized),
            Win31MenuItem("Mi&nimize") { [weak self] in self?.minimizePM() },
            Win31MenuItem("Ma&ximize", enabled: !isMaximized) { [weak self] in self?.toggleMaximizePM() },
            .separator,
            Win31MenuItem("&Close", accelerator: "Alt+F4") { [weak self] in self?.confirmExit() },
            .separator,
            Win31MenuItem("S&witch To...", accelerator: "Ctrl+Esc") { Win31TaskList.shared.show() },
        ] + config.groups.filter { $0.onDemand == true }.flatMap { g in   // RetroMac's addition, set apart
            [.separator, Win31MenuItem("&\(g.name)...") { [weak self] in self?.openOnDemand(g) }]
        }, topLeft: tl, in: host)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        if isMinimized {
            let iconSize = ProgramItemView.iconSize
            let iconRect = NSRect(x: (bounds.width - iconSize) / 2, y: bounds.height - iconSize - 6,
                                  width: iconSize, height: iconSize)
            if let img = pmIcon {
                NSGraphicsContext.current?.imageInterpolation = .none
                img.draw(in: iconRect, from: .zero, operation: .sourceOver,
                         fraction: 1.0, respectFlipped: true, hints: nil)
            }
            Win31Chrome.drawText(config.title, in: NSRect(x: 0, y: 2, width: bounds.width, height: 16),
                                 size: 13, color: .black, centered: true, bold: false)
            return
        }

        if win30 {
            let parts = Win30.drawWindow(in: bounds, view: self, title: config.title, active: !Win30.dialogOpen,
                                         menu: ["File", "Options", "Window", "Help"], largeSystemBox: true, maximized: isMaximized)
            menuRects = parts.menu
            return
        }
        Win31Chrome.face.setFill()
        bounds.fill()
        Win31Chrome.drawWindowFrame(bounds, border: borderWidth)

        let tb = titleBarRect
        Win31Chrome.drawTitleBar(tb, active: true)
        Win31Chrome.drawSystemBox(systemBoxRect)
        Win31Chrome.drawText(config.title, in: tb, size: 14, color: Win31Chrome.titleText, centered: true)
        Win31Chrome.drawCaptionButton(pmMinimizeRect, glyph: .minimize)
        Win31Chrome.drawCaptionButton(pmMaximizeRect, glyph: isMaximized ? .restore : .maximize)

        // Menu bar: white, a black line under it (Win 3.1's window colour, not the face grey).
        let mb = menuBarRect
        NSColor.white.setFill(); mb.fill()
        NSColor.black.setFill()
        NSRect(x: mb.minX, y: mb.minY, width: mb.width, height: 1).fill()
        menuRects.removeAll()
        var mx = mb.minX + 4
        for label in ["File", "Options", "Window", "Help"] {
            let w = (label as NSString).size(withAttributes: [.font: Win31Chrome.font(size: 14, bold: false)]).width.rounded(.up) + 22
            let r = NSRect(x: mx, y: mb.minY + 1, width: w, height: mb.height - 1)
            Win31Chrome.drawText(label, in: r, size: 14, color: .black, centered: true, bold: false)
            menuRects.append((label, r))
            mx += w
        }
    }

    // MARK: - Hit rects

    private var titleBarRect: NSRect {
        if win30 { return grid.r(4, 4, grid.w - 8, 18) }
        return NSRect(x: borderWidth, y: bounds.maxY - borderWidth - titleBarHeight,
               width: bounds.width - borderWidth * 2, height: titleBarHeight)
    }
    private var menuBarRect: NSRect {
        NSRect(x: borderWidth, y: titleBarRect.minY - menuBarHeight,
               width: bounds.width - borderWidth * 2, height: menuBarHeight)
    }
    private var systemBoxRect: NSRect {
        if win30 { return grid.r(4, 4, 18, 18) }
        return NSRect(x: titleBarRect.minX + 2, y: titleBarRect.minY + 3,
               width: titleBarHeight - 6, height: titleBarHeight - 6)
    }
    private var pmMaximizeRect: NSRect {
        if win30 { return grid.r(grid.w - 22, 4, 18, 18) }
        return NSRect(x: titleBarRect.maxX - captionButtonW - 2, y: titleBarRect.minY + 3,
               width: captionButtonW, height: titleBarHeight - 6)
    }
    private var pmMinimizeRect: NSRect {
        if win30 { return grid.r(grid.w - 41, 4, 18, 18) }
        return NSRect(x: pmMaximizeRect.minX - captionButtonW - 1, y: titleBarRect.minY + 3,
               width: captionButtonW, height: titleBarHeight - 6)
    }

    // MARK: - Mouse: menus + title-bar drag

    override func mouseDown(with event: NSEvent) {
        // Minimized PM: double-click restores; single click can drag the icon
        if isMinimized {
            if event.clickCount >= 2 { restorePM() }
            else {
                let pParent = superview?.convert(event.locationInWindow, from: nil) ?? .zero
                dragOffset = NSPoint(x: pParent.x - frame.minX, y: pParent.y - frame.minY)
            }
            return
        }

        let p = convert(event.locationInWindow, from: nil)

        // Resize from border edges/corners (PM is non-flipped in a non-flipped parent)
        let e = pmResizeEdges(at: p)
        if e.any, !isMaximized {
            resizeEdges = e
            resizeStartFrame = frame
            return
        }

        // Caption buttons
        if pmMinimizeRect.contains(p) { minimizePM(); return }
        if pmMaximizeRect.contains(p) { toggleMaximizePM(); return }
        if systemBoxRect.contains(p) {
            // A double-click is Exit Windows; the menu waits out the double-click time so the
            // second click does not land on it.
            pendingSystemMenu?.cancel()
            if event.clickCount >= 2 { confirmExit(); return }
            let work = DispatchWorkItem { [weak self] in self?.showSystemMenu() }
            pendingSystemMenu = work
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
            return
        }

        // Menu bar clicks
        for (label, r) in menuRects where r.contains(p) {
            showMenu(label, at: NSPoint(x: r.minX, y: r.minY))
            return
        }

        if titleBarRect.contains(p) {
            if event.clickCount >= 2 { toggleMaximizePM(); return }
            guard !isMaximized else { return }
            let pParent = superview?.convert(event.locationInWindow, from: nil) ?? .zero
            dragOffset = NSPoint(x: pParent.x - frame.minX, y: pParent.y - frame.minY)
        }
    }

    private struct PMEdges { var left = false; var right = false; var top = false; var bottom = false
        var any: Bool { left || right || top || bottom } }
    private var resizeEdges: PMEdges?
    private var resizeStartFrame: NSRect = .zero
    private let pmResizeMargin: CGFloat = 6
    private let minPMSize = NSSize(width: 420, height: 320)

    private func pmResizeEdges(at p: NSPoint) -> PMEdges {
        var e = PMEdges()
        e.left = p.x <= pmResizeMargin
        e.right = p.x >= bounds.width - pmResizeMargin
        e.top = p.y >= bounds.height - pmResizeMargin     // self maxY == visual top
        e.bottom = p.y <= pmResizeMargin
        return e
    }

    override func mouseDragged(with event: NSEvent) {
        guard let parent = superview else { return }
        let p = parent.convert(event.locationInWindow, from: nil)

        if let e = resizeEdges {
            let sf = resizeStartFrame
            var f = sf
            if e.right  { f.size.width  = max(minPMSize.width,  p.x - sf.minX) }
            if e.top    { f.size.height = max(minPMSize.height, p.y - sf.minY) }   // bottom fixed
            if e.left   { let nx = min(p.x, sf.maxX - minPMSize.width);  f.origin.x = nx; f.size.width  = sf.maxX - nx }
            if e.bottom { let ny = min(p.y, sf.maxY - minPMSize.height); f.origin.y = ny; f.size.height = sf.maxY - ny }
            frame = f
            needsDisplay = true
            return
        }

        guard let off = dragOffset else { return }
        var o = NSPoint(x: p.x - off.x, y: p.y - off.y)
        o.x = max(-frame.width + 120, min(o.x, parent.bounds.width - 120))
        o.y = max(-frame.height + 120, min(o.y, parent.bounds.height - 40))
        setFrameOrigin(o)
    }

    override func mouseUp(with event: NSEvent) { dragOffset = nil; resizeEdges = nil }

    // MARK: - Menus

    private func showMenu(_ label: String, at point: NSPoint) {
        guard let host = window?.contentView else { return }
        let tl = convert(point, to: host)
        var items: [Win31MenuItem] = []
        switch label {
        case "File":
            items = [
                Win31MenuItem("&Run…") { [weak self] in self?.menuRun() },
                .separator,
                Win31MenuItem("E&xit Windows…") { [weak self] in self?.menuExit() },
            ]
        case "Options":
            var auto = Win31MenuItem("&Auto Arrange") { [weak self] in
                ProgramManagerStore.autoArrange.toggle()
                self?.groups.forEach { $0.relayout() }
            }
            auto.checked = ProgramManagerStore.autoArrange
            var minimize = Win31MenuItem("&Minimize on Use") { ProgramManagerStore.minimizeOnUse.toggle() }
            minimize.checked = ProgramManagerStore.minimizeOnUse
            items = [auto, minimize]
        case "Window":
            items = [
                Win31MenuItem("&Cascade", accelerator: "Shift+F5") { [weak self] in self?.menuCascade() },
                Win31MenuItem("&Tile", accelerator: "Shift+F4") { [weak self] in self?.menuTile() },
                Win31MenuItem("&Arrange Icons") { [weak self] in self?.menuArrange() },
                .separator,
            ]
            for (i, gv) in groups.enumerated() {
                items.append(Win31MenuItem("\(i + 1) \(gv.group.name)") { [weak self] in
                    if gv.isMinimized { self?.restoreGroup(gv) } else { self?.activate(gv) }
                })
            }
        case "Help":
            items = [
                Win31MenuItem("&Contents") { [weak self] in self?.menuAbout() },
                .separator,
                Win31MenuItem("&About Program Manager…") { [weak self] in self?.menuAbout() },
            ]
        default: break
        }
        Win31Menu.present(items: items, topLeft: tl, in: host)
    }

    private func menuRun() {
        // 3.0's own dialog over every group's starters; 3.1 still opens the Finder to pick from.
        if win30 { return Win30Run.show(entries: config.groups.flatMap { ProgramGroupView.entries(of: $0, theme: ThemeManager.shared.activeTheme?.config.name ?? "?") }) }
        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory()))
    }
    func confirmExit() { menuExit() }

    @objc private func menuExit() {
        let a = NSAlert()
        a.messageText = "This will end your Windows session."
        a.informativeText = "Exit Windows?"
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn {
            AppDelegate.shared?.deactivateActiveTheme()
        }
    }
    @objc private func menuArrange() {
        activeGroup?.relayout()
        layoutMinimizedIcons()
    }
    @objc private func menuCascade() {
        var off: CGFloat = 0
        for gv in groups where !gv.isMinimized {
            gv.frame = NSRect(x: 12 + off, y: 12 + off, width: 300, height: 200)
            gv.relayout()
            off += 26
        }
        layoutMinimizedIcons()
    }
    @objc private func menuTile() {
        let visible = groups.filter { !$0.isMinimized }
        guard !visible.isEmpty else { return }
        let cols = Int(ceil(sqrt(Double(visible.count))))
        let rows = Int(ceil(Double(visible.count) / Double(cols)))
        let availH = workspace.bounds.height - (groups.contains { $0.isMinimized } ? minIconH + 12 : 0)
        let w = workspace.bounds.width / CGFloat(cols)
        let h = availH / CGFloat(rows)
        for (i, gv) in visible.enumerated() {
            let c = i % cols, r = i / cols
            gv.frame = NSRect(x: CGFloat(c) * w + 2, y: CGFloat(r) * h + 2, width: w - 4, height: h - 4)
            gv.relayout()
        }
        layoutMinimizedIcons()
    }
    @objc private func menuAbout() {
        let a = NSAlert()
        a.messageText = "Program Manager"
        a.informativeText = "RetroMac — \(ThemeManager.shared.activeTheme?.config.name ?? "Windows 3.1")\nMicrosoft Windows-style desktop\n\nA faithful Program Manager recreation."
        a.runModal()
    }
}

/// Flipped workspace view that draws the gray well + sunken bevel and hosts groups.
final class WorkspaceView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        if Win30.isActive {   // 3.0: white with yellow dots, the pattern fixed to the work area
            Win30.fill(bounds, with: Win30.workspacePattern(scale: window?.backingScaleFactor ?? 2), phase: .zero, in: self)
            return
        }
        Win31Chrome.workspace.setFill()
        bounds.fill()
        Win31Chrome.drawSunkenBevel(bounds, thickness: 1)
    }
}
