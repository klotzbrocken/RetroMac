import AppKit

/// A custom, BeOS-styled pop-up menu (light-gray face, chiselled bevels, icon rows,
/// fly-out submenus) — deliberately NOT an NSMenu so it matches the original Deskbar look.
struct BeOSMenuItem {
    enum Kind {
        case action(() -> Void)
        case submenu([BeOSMenuItem])
        case separator
    }
    var title: String
    var icon: NSImage?
    var kind: Kind
    /// App bundle id — enables the right-click "Set Custom Icon…" context menu.
    var bundleID: String? = nil
    /// Dimmed and passed over, as R5 showed Show All while nothing was hidden.
    var enabled = true

    static func separator() -> BeOSMenuItem { BeOSMenuItem(title: "", icon: nil, kind: .separator) }
    static func action(_ title: String, icon: NSImage? = nil, bundleID: String? = nil, enabled: Bool = true, _ run: @escaping () -> Void) -> BeOSMenuItem {
        BeOSMenuItem(title: title, icon: icon, kind: .action(run), bundleID: bundleID, enabled: enabled)
    }
    static func submenu(_ title: String, icon: NSImage? = nil, _ items: [BeOSMenuItem]) -> BeOSMenuItem {
        BeOSMenuItem(title: title, icon: icon, kind: .submenu(items))
    }
}

final class BeOSMenuController {
    static let shared = BeOSMenuController()
    private var panels: [BeOSMenuPanel] = []
    private var globalMonitor: Any?
    private var localMonitor: Any?
    var onDismiss: (() -> Void)?
    private init() {}

    /// Display sizing scaled up a touch from the macOS default (the user wants larger entries).
    static var rowHeight: CGFloat = 26
    static var fontSize: CGFloat = 14.5
    static var menuWidth: CGFloat = 220
    /// BeOS used Swiss 721 BT (a Helvetica clone). Helvetica is the closest match shipping
    /// on macOS; fall back to the system font if unavailable.
    static var menuFont: NSFont { NSFont(name: "Helvetica", size: fontSize) ?? .systemFont(ofSize: fontSize) }
    /// A window whose clicks the dismiss-monitor should IGNORE (the Be button), so clicking
    /// the button while the menu is open closes it via the button's own toggle instead of
    /// being dismissed here and immediately reopened.
    weak var ignoreClickWindow: NSWindow?

    var isOpen: Bool { !panels.isEmpty }
    /// A submenu of the open menu is showing.
    var hasSubmenu: Bool { panels.count > 1 }
    fileprivate private(set) var submenusOnClick = false

    /// `title` is what VoiceOver calls the menu; nothing shows it. The Deskbar sits bottom left,
    /// so the menu opens above its button, left-aligned with it, first entry on top.
    /// `submenusOnClick`: an entry's submenu opens on a click, not on the pointer passing over it
    /// (the blackboard's window lists). `keepOpen`: swaps the root menu's entries in place, so the
    /// menu stays open and its owner is not told it closed.
    func show(_ items: [BeOSMenuItem], title: String = "Menu", above anchor: NSRect, submenusOnClick: Bool = false, keepOpen: Bool = false) {
        let reopen = keepOpen && isOpen
        if reopen { panels.forEach { $0.orderOut(nil) }; panels.removeAll() } else { dismissAll() }
        self.submenusOnClick = submenusOnClick
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) ?? NSScreen.screens.first!
        let vf = screen.visibleFrame
        let panel = makePanel(items: items, title: title, level: 0, maxHeight: vf.height - 4)
        let size = panel.contentSize
        let x = min(max(anchor.minX, vf.minX + 2), vf.maxX - size.width - 2)
        let y = max(vf.minY + 2, min(anchor.maxY, vf.maxY - size.height - 2))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
        panels = [panel]
        if reopen { return }
        installMonitors()
        MenuKeyboard.attach("beos", levels: { [weak self] in self?.panels.compactMap { $0.contentView as? BeOSMenuView } ?? [] },
                            close: { [weak self] level in
            guard let self else { return }
            if level == 0 { self.dismissAll() } else { self.closeDeeperThan(level - 1) }
        })
    }

    /// A submenu opens right of its parent (left if the screen ends), its top on the parent row's top, pushed up
    /// only as far as the screen's bottom needs (the Applications cascade in the Lastenheft 33 template).
    fileprivate func openSubmenu(_ items: [BeOSMenuItem], title: String, from parent: BeOSMenuPanel, rowRectInScreen: NSRect, level: Int) {
        while panels.count > level { panels.removeLast().orderOut(nil) }
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(rowRectInScreen) }) ?? NSScreen.screens.first!
        let vf = screen.visibleFrame
        let panel = makePanel(items: items, title: title, level: level, maxHeight: vf.height - 4)
        let size = panel.contentSize
        var x = parent.frame.maxX - 2
        if x + size.width > vf.maxX - 2 { x = parent.frame.minX - size.width + 2 }
        x = max(x, vf.minX + 2)
        let y = max(vf.minY + 2, min(rowRectInScreen.maxY - size.height, vf.maxY - size.height - 2))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
        panels.append(panel)
    }

    /// QA: opens the submenu of the root entry with this title, as a click on it would.
    func openSubmenu(named title: String) {
        (panels.first?.contentView as? BeOSMenuView)?.openSubmenu(named: title)
    }

    fileprivate func closeDeeperThan(_ level: Int) {
        while panels.count > level + 1 { panels.removeLast().orderOut(nil) }
    }

    func dismissAll() {
        let wasOpen = !panels.isEmpty
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
        MenuKeyboard.detach("beos")
        if wasOpen { let cb = onDismiss; onDismiss = nil; cb?() }
    }

    private func makePanel(items: [BeOSMenuItem], title: String, level: Int, maxHeight: CGFloat) -> BeOSMenuPanel {
        let view = BeOSMenuView(items: items, level: level, controller: self)
        view.maxHeight = maxHeight
        let panel = BeOSMenuPanel(contentRect: NSRect(origin: .zero, size: view.intrinsicSize),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: 26)
        panel.title = title
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        view.frame = NSRect(origin: .zero, size: view.intrinsicSize)
        panel.contentView = view
        panel.contentSize = view.intrinsicSize
        view.ownerPanel = panel
        return panel
    }

    fileprivate func panel(at level: Int) -> BeOSMenuPanel? { level < panels.count ? panels[level] : nil }

    private func installMonitors() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismissAll()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self else { return event }
            if let w = event.window as? BeOSMenuPanel, self.panels.contains(w) { return event }  // click inside menu
            if let ignore = self.ignoreClickWindow, event.window === ignore { return event }      // Be button toggles itself
            self.dismissAll()
            return event
        }
    }
}

final class BeOSMenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    var contentSize: NSSize = .zero
}

private final class BeOSMenuView: NSView {
    private let items: [BeOSMenuItem]
    private let level: Int
    private weak var controller: BeOSMenuController?
    weak var ownerPanel: BeOSMenuPanel?
    private var hovered = -1
    private var trackingArea: NSTrackingArea?
    /// Taller than the screen's work area: the menu stops there and scrolls (wheel, or the keyboard highlight).
    var maxHeight: CGFloat = .greatestFiniteMagnitude
    private var scroll: CGFloat = 0
    private var contentHeight: CGFloat { pad * 2 + items.reduce(0) { $0 + (isSeparator($1) ? 6 : rowH) } }

    private let rowH = BeOSMenuController.rowHeight
    private let pad: CGFloat = 2
    private let face = NSColor(calibratedWhite: 0.855, alpha: 1)
    private let hi   = NSColor(calibratedWhite: 0.52, alpha: 1)   // the marked entry: dark grey, white text (Lastenheft 33 templates)
    private let light = NSColor(calibratedWhite: 1.0, alpha: 1)
    private let dark  = NSColor(calibratedWhite: 0.45, alpha: 1)

    var intrinsicSize: NSSize {
        let font = BeOSMenuController.menuFont
        var maxW: CGFloat = 120
        for it in items where it.title.isEmpty == false {
            let w = it.title.size(withAttributes: [.font: font]).width
            maxW = max(maxW, w + 64)
        }
        return NSSize(width: min(max(maxW, 180), 320), height: min(contentHeight, maxHeight))
    }

    init(items: [BeOSMenuItem], level: Int, controller: BeOSMenuController) {
        self.items = items; self.level = level; self.controller = controller
        super.init(frame: NSRect(origin: .zero, size: NSSize(width: 200, height: 200)))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func isSeparator(_ it: BeOSMenuItem) -> Bool { if case .separator = it.kind { return true }; return false }
    private func isChoosable(_ i: Int) -> Bool { !isSeparator(items[i]) && items[i].enabled }

    private func rowRect(_ i: Int) -> NSRect {
        var y = pad - scroll
        for j in 0..<i { y += isSeparator(items[j]) ? 6 : rowH }
        let h = isSeparator(items[i]) ? 6 : rowH
        return NSRect(x: pad, y: y, width: bounds.width - pad * 2, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .none   // the 16-px menu pictures stay pixels
        face.setFill(); bounds.fill()
        // Outer chiselled border.
        light.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        dark.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()

        let font = BeOSMenuController.menuFont
        for (i, it) in items.enumerated() {
            let r = rowRect(i)
            if isSeparator(it) {
                dark.setFill(); NSRect(x: r.minX + 3, y: r.midY - 1, width: r.width - 6, height: 1).fill()
                light.setFill(); NSRect(x: r.minX + 3, y: r.midY, width: r.width - 6, height: 1).fill()
                continue
            }
            let selected = i == hovered
            if selected { hi.setFill(); r.insetBy(dx: 1, dy: 0).fill() }
            let textColor = !it.enabled ? NSColor(calibratedWhite: 0.61, alpha: 1) : selected ? .white : NSColor(calibratedWhite: 0.08, alpha: 1)
            if let icon = it.icon {
                icon.draw(in: NSRect(x: r.minX + 5, y: r.midY - 9, width: 18, height: 18),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            let ts = it.title.size(withAttributes: attrs)
            it.title.draw(at: NSPoint(x: r.minX + 28, y: r.midY - ts.height / 2), withAttributes: attrs)
            if case .submenu = it.kind {   // right-pointing triangle, white on the marked entry
                let ax = r.maxX - 12, ay = r.midY
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ax, y: ay - 4)); p.line(to: NSPoint(x: ax + 6, y: ay)); p.line(to: NSPoint(x: ax, y: ay + 4)); p.close()
                (selected ? NSColor.white : NSColor(calibratedWhite: 0.45, alpha: 1)).setFill(); p.fill()
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); trackingArea = t
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let old = hovered
        hovered = -1
        for i in items.indices where isChoosable(i) && rowRect(i).contains(p) { hovered = i }
        if old != hovered {
            needsDisplay = true
            controller?.closeDeeperThan(level)
            if hovered >= 0, controller?.submenusOnClick != true, case .submenu(let sub) = items[hovered].kind {
                openChild(sub, rowIndex: hovered)
            }
        }
    }

    override func mouseExited(with event: NSEvent) { /* keep highlight so submenu stays reachable */ }

    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for i in items.indices where rowRect(i).contains(p) {
            guard let bid = items[i].bundleID else { return }
            CustomIconPicker.present(for: bid, in: self, at: p) { [weak self] in self?.controller?.dismissAll() }
            return
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = items.indices.first(where: { rowRect($0).contains(p) }) { choose(i) }
    }

    override func scrollWheel(with event: NSEvent) {
        let limit = max(0, contentHeight - bounds.height)
        guard limit > 0 else { return }
        scroll = min(max(scroll - event.scrollingDeltaY, 0), limit)
        controller?.closeDeeperThan(level)
        needsDisplay = true
    }

    /// Brings row `i` into the part of a scrolling menu that shows.
    private func reveal(_ i: Int) {
        let r = rowRect(i)
        if r.minY < pad { scroll += r.minY - pad }
        else if r.maxY > bounds.height - pad { scroll += r.maxY - (bounds.height - pad) }
    }

    private func choose(_ i: Int) {
        guard items[i].enabled else { return }
        switch items[i].kind {
        case .action(let run): controller?.dismissAll(); run()
        case .submenu(let sub): openChild(sub, rowIndex: i)
        case .separator: break
        }
    }

    /// VoiceOver: every entry but the separators, as a menu item; pressing one chooses it, or
    /// opens its submenu. Held until the next question: the accessibility server keeps no
    /// reference of its own.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = items.indices.filter { !isSeparator(items[$0]) }.map { i in
            AccessibleHotspot.make(in: self, label: items[i].title, rect: rowRect(i), role: .menuItem) { [weak self] in self?.choose(i) }
        }
        return axParts
    }

    func openSubmenu(named title: String) {
        guard let i = items.firstIndex(where: { $0.title == title }), case .submenu(let sub) = items[i].kind else { return }
        hovered = i; needsDisplay = true
        openChild(sub, rowIndex: i)
    }

    private func openChild(_ sub: [BeOSMenuItem], rowIndex: Int) {
        guard let panel = ownerPanel else { return }
        let rr = rowRect(rowIndex)
        // row rect → screen coords
        let inWindow = convert(rr, to: nil)
        let inScreen = panel.convertToScreen(inWindow)
        controller?.openSubmenu(sub, title: items[rowIndex].title, from: panel, rowRectInScreen: inScreen, level: level + 1)
    }
}

extension BeOSMenuView: KeyMenuLevel {
    var keyRows: [KeyMenuRow] {
        items.map { it in
            if case .submenu = it.kind { return KeyMenuRow(label: it.title, submenu: true) }
            return KeyMenuRow(label: it.title, selectable: !isSeparator(it) && it.enabled)
        }
    }
    var keyHighlight: Int? { hovered >= 0 ? hovered : nil }
    func setKeyHighlight(_ i: Int) {
        controller?.closeDeeperThan(level)
        hovered = i
        reveal(i)
        needsDisplay = true
    }
    func activateKeyRow(_ i: Int) { choose(i) }
}
