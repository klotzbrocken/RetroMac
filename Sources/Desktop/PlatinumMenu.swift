import AppKit

/// A Platinum pop-up menu, drawn by RetroMac: #DADADA face inside a black line with a
/// white/grey bevel, Charcoal 12, 16 pt icons, a tick for the chosen row, fly-out submenus.
/// Not an NSMenu — the Apple menu, the Application menu and the Control Strip modules of the
/// "Mac OS 9 (authentic)" theme wear the menus of their day, and (on this macOS) an NSMenu
/// shows no item images at all.
struct PlatinumMenuItem {
    enum Kind {
        case action(() -> Void)
        case submenu([PlatinumMenuItem])
        /// A submenu whose rows are read when it opens, not when the menu is built: the
        /// Applications folder, the recent lists and the Finder's shared files all cost a
        /// disk walk, and doing all of them up front is what made the Apple menu slow.
        case lazySubmenu(() -> [PlatinumMenuItem])
        case separator
    }
    var title: String
    var icon: NSImage? = nil
    var kind: Kind
    var ticked = false
    var dimmed = false
    /// The key equivalent shown at the row's right (Aqua menus), e.g. "⇧⌘Q".
    var shortcut: String? = nil
    /// A window in a dock menu's list, set in behind the column of ticks (Luna).
    var indented = false

    static func separator() -> PlatinumMenuItem { PlatinumMenuItem(title: "", kind: .separator) }
    static func action(_ title: String, icon: NSImage? = nil, ticked: Bool = false, dimmed: Bool = false,
                       shortcut: String? = nil, _ run: @escaping () -> Void) -> PlatinumMenuItem {
        PlatinumMenuItem(title: title, icon: icon, kind: .action(run), ticked: ticked, dimmed: dimmed, shortcut: shortcut)
    }
    static func submenu(_ title: String, icon: NSImage? = nil, _ items: [PlatinumMenuItem]) -> PlatinumMenuItem {
        PlatinumMenuItem(title: title, icon: icon, kind: .submenu(items))
    }
    /// A submenu built on the way in, when the row is hovered or clicked.
    static func submenu(_ title: String, icon: NSImage? = nil, rows: @escaping () -> [PlatinumMenuItem]) -> PlatinumMenuItem {
        PlatinumMenuItem(title: title, icon: icon, kind: .lazySubmenu(rows))
    }
    static func label(_ title: String) -> PlatinumMenuItem { PlatinumMenuItem(title: title, kind: .action({}), dimmed: true) }

    var isSubmenu: Bool {
        if case .submenu = kind { return true }
        if case .lazySubmenu = kind { return true }
        return false
    }
    /// The submenu's rows, built now for a lazy one. Empty submenus still open, with "None",
    /// so a row never looks broken.
    func submenuRows() -> [PlatinumMenuItem]? {
        switch kind {
        case .submenu(let rows): return rows
        case .lazySubmenu(let build):
            let rows = build()
            return rows.isEmpty ? [.label("None")] : rows
        default: return nil
        }
    }

    /// An NSMenu's rows as Platinum rows (a module's menu, built the AppKit way): the same
    /// titles, ticks and enabling, the action sent to its target.
    /// An alternate row (Option's "Force Quit") takes its plain row's place while Option is down
    /// as the menu opens, and is left out otherwise; hidden rows are left out.
    static func rows(of menu: NSMenu, option: Bool = NSEvent.modifierFlags.contains(.option)) -> [PlatinumMenuItem] {
        var rows: [PlatinumMenuItem] = []
        for item in menu.items where !item.isHidden {
            if item.isAlternate { if option, !rows.isEmpty { rows[rows.count - 1] = row(item, option) }; continue }
            rows.append(row(item, option))
        }
        return rows
    }
    private static func row(_ item: NSMenuItem, _ option: Bool) -> PlatinumMenuItem {
        if item.isSeparatorItem { return .separator() }
        if let sub = item.submenu { return .submenu(item.title, icon: item.image, rows(of: sub, option: option)) }
        let target = item.target, action = item.action
        return .action(item.title, icon: item.image, ticked: item.state == .on, dimmed: !item.isEnabled || action == nil) {
            if let action { NSApp.sendAction(action, to: target, from: item) }
        }
    }
}

/// How the menus are drawn: Mac OS 8/9's Platinum (and System 7), or Mac OS X 10.0's Aqua.
/// `lion`: Mountain Lion's white menu with a blue gradient highlight and thin rules between groups.
/// `amiga`: AmigaOS 4.1, in the screen bar's light bands with the window bar's blue for the chosen row.
/// `dock`: Snow Leopard's Dock menu, a dark box in a light line with a pointer to its tile. The
/// Aqua and Lion looks point at their tile too when `showDock` opens them.
/// `luna`: Mac OS X · Luna, the Aqua menu's rows in XP's white box.
/// `be`: the grey box of BeOS R5 (Lastenheft 83).
enum RetroMenuLook { case platinum, aqua, lion, luna, be, amiga, gem, dock }

final class PlatinumMenuController {
    static let shared = PlatinumMenuController()
    /// The look of the menus open now, set with each `show`.
    private(set) var look: RetroMenuLook = .platinum
    private var panels: [PlatinumMenuPanel] = []
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private init() {}

    static let rowHeight: CGFloat = 20
    static let separatorHeight: CGFloat = 9
    /// Charcoal 12 in Mac OS 9; before it Chicago 12, ChiKareGo2 at its 16 px bitmap size.
    static var font: NSFont { ClassicMenuBarProfile.active == .macOS9 ? RetroFonts.charcoal(12) : RetroFonts.chicago(16) }
    /// Mac OS X 10.0, measured from 10.0.4: 19 px rows, a blank 12 px between groups (no
    /// line), Lucida Grande 14.
    static let aquaRowHeight: CGFloat = 19
    static let aquaSeparatorHeight: CGFloat = 12
    static var aquaFont: NSFont { NSFont(name: "LucidaGrande", size: 14) ?? .menuFont(ofSize: 14) }
    /// A window whose clicks must not dismiss (the button that opens the menu toggles it itself).
    weak var ignoreClickWindow: NSWindow?
    var isOpen: Bool { !panels.isEmpty }
    /// Where the open menus lie on screen, the root first.
    var openFrames: [NSRect] { panels.map(\.frame) }
    /// Called once when the menus close, however they close (the Amiga screen bar puts its
    /// title back then).
    var onDismiss: (() -> Void)?

    /// Press, drag, release from outside the menus (AmigaOS's right button): the row under a
    /// screen point lights up as the pointer passes; `release` chooses it. False when no menu
    /// lies under the point.
    func track(screenPoint p: NSPoint) {
        guard let panel = panels.last(where: { $0.frame.contains(p) }), let v = panel.contentView as? PlatinumMenuView else { return }
        v.hover(at: v.convert(panel.convertPoint(fromScreen: p), from: nil))
    }
    @discardableResult func release(screenPoint p: NSPoint) -> Bool {
        guard let panel = panels.last(where: { $0.frame.contains(p) }), let v = panel.contentView as? PlatinumMenuView else { return false }
        v.release(at: v.convert(panel.convertPoint(fromScreen: p), from: nil))
        return true
    }

    /// Show the root menu below `anchor` (screen coordinates, AppKit), left edges aligned;
    /// above it when there is no room below (the Control Strip at the bottom of the screen).
    func show(_ items: [PlatinumMenuItem], below anchor: NSRect, look: RetroMenuLook = .platinum) {
        dismissAll()
        self.look = look
        pointer = nil
        let panel = makePanel(items: items, level: 0)
        let size = panel.contentSize
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main!
        // GEM's bar lies over the Mac's menu bar, so its pulldowns start inside the Mac bar's strip.
        let vf = look == .gem ? screen.frame : screen.visibleFrame
        var x = min(max(anchor.minX, vf.minX), vf.maxX - size.width)
        var y = anchor.minY - size.height
        if y < vf.minY { y = anchor.maxY }                          // no room below: open above
        y = max(vf.minY, min(y, vf.maxY - size.height))
        x = max(vf.minX, x)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
        panels = [panel]
        installMonitors()
        MenuKeyboard.attach("platinum", levels: { [weak self] in self?.keyLevels ?? [] }, close: { [weak self] level in
            guard let self else { return }
            if level == 0 { self.dismissAll() } else { self.closeDeeperThan(level - 1) }
        })
    }

    /// The Dock menu's pointer: where along the root menu it points down at its tile, nil for none.
    private(set) var pointer: CGFloat?
    static let dockPointerHeight: CGFloat = 14
    static let lunaPointerHeight: CGFloat = 8

    /// A Dock menu over `tile` (screen coordinates) with its pointer at the tile's middle, the tip
    /// 8 points above it: Snow Leopard's and Lion's centred, 10.0's starting at the tile with its
    /// pointer 24 in from the left (XvsXP-572). Kept inside the screen; the pointer stays on the tile.
    func showDock(_ items: [PlatinumMenuItem], over tile: NSRect, look: RetroMenuLook = .dock) {
        dismissAll()
        self.look = look
        let screen = NSScreen.screens.first { $0.frame.intersects(tile) } ?? NSScreen.main!
        pointer = 0
        let width = PlatinumMenuView(items: items, level: 0, controller: self).intrinsicSize.width
        let vf = screen.frame
        let x = max(vf.minX + 4, min(tile.midX - (look == .aqua ? 24 : width / 2), vf.maxX - 4 - width))
        pointer = max(14 + 6, min(width - 14 - 6, tile.midX - x))   // clear of the rounded corners
        let panel = makePanel(items: items, level: 0)
        panel.setFrameOrigin(NSPoint(x: x, y: tile.maxY + 8))
        panel.orderFrontRegardless()
        panels = [panel]
        installMonitors()
        MenuKeyboard.attach("platinum", levels: { [weak self] in self?.keyLevels ?? [] }, close: { [weak self] level in
            guard let self else { return }
            if level == 0 { self.dismissAll() } else { self.closeDeeperThan(level - 1) }
        })
    }

    /// The open menus as the keyboard sees them (`MenuKeyNavigator`).
    private var keyLevels: [KeyMenuLevel] { panels.compactMap { $0.contentView as? PlatinumMenuView } }

    fileprivate func openSubmenu(_ items: [PlatinumMenuItem], title: String, from parent: PlatinumMenuPanel, rowRectInScreen: NSRect, level: Int) {
        while panels.count > level { panels.removeLast().orderOut(nil) }
        let panel = makePanel(items: items, level: level)
        panel.title = title
        let size = panel.contentSize
        let screen = NSScreen.screens.first { $0.frame.intersects(rowRectInScreen) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        var x = parent.frame.maxX - 1
        if x + size.width > vf.maxX { x = parent.frame.minX - size.width + 1 }
        // The first row level with the parent row (Aqua has 4 px above its first row).
        var y = rowRectInScreen.maxY - size.height + (look == .aqua || look == .lion ? 4 : look == .luna ? 3 : 1)
        y = max(vf.minY, min(y, vf.maxY - size.height))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
        panels.append(panel)
    }

    /// A picture of a menu as it would open, hovering row `hovered` — for tests and previews;
    /// nothing is shown on screen.
    func snapshot(_ items: [PlatinumMenuItem], look: RetroMenuLook, hovered: Int = -1, pointer: CGFloat? = nil) -> NSBitmapImageRep? {
        let before = self.look, pointerBefore = self.pointer
        self.look = look; self.pointer = pointer
        defer { self.look = before; self.pointer = pointerBefore }
        let view = PlatinumMenuView(items: items, level: 0, controller: self)
        view.frame = NSRect(origin: .zero, size: view.intrinsicSize)
        view.setHovered(hovered)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    fileprivate func closeDeeperThan(_ level: Int) {
        while panels.count > level + 1 { panels.removeLast().orderOut(nil) }
    }

    func dismissAll() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        let done = onDismiss; onDismiss = nil; done?()
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
        MenuKeyboard.detach("platinum")
    }

    private func makePanel(items: [PlatinumMenuItem], level: Int) -> PlatinumMenuPanel {
        let view = PlatinumMenuView(items: items, level: level, controller: self)
        view.maxHeight = (NSScreen.main?.visibleFrame.height ?? 800) - 8
        let panel = PlatinumMenuPanel(contentRect: NSRect(origin: .zero, size: view.intrinsicSize),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .themeMenu
        panel.title = "Menu"   // what VoiceOver calls it; a submenu is renamed after its row
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = look != .platinum && look != .gem && look != .be   // Platinum's drawn 1 px shadow is its shadow; Aqua's is soft; GEM had none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        view.frame = NSRect(origin: .zero, size: view.intrinsicSize)
        panel.contentView = view
        panel.contentSize = view.intrinsicSize
        view.ownerPanel = panel
        return panel
    }

    private func installMonitors() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.dismissAll()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if let w = event.window as? PlatinumMenuPanel, self.panels.contains(w) { return event }
            if let ignore = self.ignoreClickWindow, event.window === ignore { return event }
            self.dismissAll()
            return event
        }
    }
}

final class PlatinumMenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    var contentSize: NSSize = .zero
}

final class PlatinumMenuView: NSView {
    private let items: [PlatinumMenuItem]
    private let level: Int
    private weak var controller: PlatinumMenuController?
    weak var ownerPanel: PlatinumMenuPanel?
    private var hovered = -1
    private var trackingArea: NSTrackingArea?
    /// A menu taller than the screen scrolls, the Mac OS 9 way: an arrow row at either end,
    /// hovering it rolls the rows past, one every tenth of a second.
    var maxHeight: CGFloat = .greatestFiniteMagnitude
    private var firstRow = 0
    private var scrollTimer: Timer?
    private var fullHeight: CGFloat { padTop + padBottom + items.reduce(0) { $0 + (isSeparator($1) ? sepH : rowH) } }
    private var scrolls: Bool { fullHeight > maxHeight }

    private lazy var aqua = controller?.look == .aqua || controller?.look == .lion || luna || be
    private lazy var be = controller?.look == .be
    private lazy var luna = controller?.look == .luna
    private lazy var lion = controller?.look == .lion
    private lazy var amiga = controller?.look == .amiga
    /// Atari TOS 4.04: a white box in a black line, one 16 pt row per entry, separators a dimmed row of dashes.
    private lazy var gem = controller?.look == .gem
    /// Snow Leopard's Dock menu; its root points at the tile.
    private lazy var dock = controller?.look == .dock
    private lazy var pointer: CGFloat? = level == 0 ? controller?.pointer : nil
    private var rowH: CGFloat { be ? 24 : luna ? 23 : dock ? 19 : gem ? GEMChrome.rowH : amiga ? 21 : (aqua ? PlatinumMenuController.aquaRowHeight : PlatinumMenuController.rowHeight) }
    private var sepH: CGFloat { luna || be ? 9 : dock ? 12 : gem ? GEMChrome.rowH : amiga ? 6 : (aqua ? PlatinumMenuController.aquaSeparatorHeight : PlatinumMenuController.separatorHeight) }
    private var menuFont: NSFont { be ? BeLook.font(14) : luna ? MacLuna.font(13) : dock ? Self.dockFont : amiga ? AmigaChrome.titleFont() : (aqua ? PlatinumMenuController.aquaFont : PlatinumMenuController.font) }
    /// Space above the first row and below the last.
    private var padTop: CGFloat { luna ? 3 : dock ? 7 : gem ? 1 : aqua ? 4 : 2 }
    private var padBottom: CGFloat { (pointer == nil ? 0 : pointerH) + (dock ? 7 : gem ? 1 : aqua ? 3 : 2) }
    private var pointerH: CGFloat { be ? 3 : luna ? PlatinumMenuController.lunaPointerHeight : PlatinumMenuController.dockPointerHeight }
    /// Measured on 10.6's Dock Exposé shot: "Hide" inks 25 × 10 pixels, Lucida Grande 12.
    static var dockFont: NSFont { NSFont(name: "LucidaGrande", size: 12) ?? .menuFont(ofSize: 12) }
    /// System 7.1 (authentic), at 256 colours: a white menu in a black line with a 1 px
    /// shadow, the selected row inverted, dimmed rows in #888888; else Platinum.
    private let mono = Mac256.active || ClassicMenuBarProfile.active == .system6   // System 6: black and white
    /// The rows' icons in the 256 colours, converted once per menu (the conversion walks every pixel).
    private var monoIcons: [Int: NSImage] = [:]
    private func monoIcon(_ row: Int, _ icon: NSImage) -> NSImage {
        if let c = monoIcons[row] { return c }
        let pic = Mac256.icon(icon, points: 16, scale: window?.backingScaleFactor ?? 2); monoIcons[row] = pic; return pic
    }
    private var face: NSColor { mono ? .white : NSColor(srgbRed: 0.855, green: 0.855, blue: 0.855, alpha: 1) }      // #DADADA
    private var highlight: NSColor { mono ? .black : NSColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1) }      // the Platinum "Blue" highlight
    private var textDim: NSColor { mono ? Mac256.grey88 : NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1) }
    private let iconColumn: CGFloat = 26

    var intrinsicSize: NSSize {
        // GEM sized a menu by its longest entry: two cells for the tick, the text, three to spare (View in `_3.png`: 25 cells).
        // In GEM units, drawn at `GEMChrome.scale` points each, as the GEM bar it hangs from.
        if gem { return GEMView.points(NSSize(width: CGFloat((items.map(\.title.count).max() ?? 0) + 5) * GEMChrome.charW + 2, height: fullHeight)) }
        let font = menuFont
        if dock {
            // The line 2, the text 25 in from it on either side; room for a submenu's arrow.
            let text = items.map { $0.title.size(withAttributes: [.font: font]).width + ($0.isSubmenu ? 16 : 0) }.max() ?? 0
            return NSSize(width: (text + 52).rounded(.up), height: min(fullHeight, maxHeight))
        }
        var maxW: CGFloat = 100
        let hasIcons = items.contains { $0.icon != nil }
        for it in items where !it.title.isEmpty {
            let w = it.title.size(withAttributes: [.font: font]).width
            let key = it.shortcut.map { $0.size(withAttributes: [.font: font]).width + 24 } ?? 0
            maxW = max(maxW, w + (aqua ? 22 : 16) + (it.indented ? 24 : 0) + (hasIcons ? iconColumn : 0) + (aqua ? 30 : 28) + key)   // tick column, icon, arrow room
        }
        if be { return NSSize(width: min(max(maxW.rounded(.up), 150), 380), height: min(fullHeight, maxHeight)) }
        if aqua { maxW = max(maxW, !luna ? 200 : items.first?.title == "About This Mac" ? 252 : 212) }
        let h = min(fullHeight, maxHeight)
        return NSSize(width: min(max(maxW.rounded(.up), 140), 360), height: h)
    }

    init(items: [PlatinumMenuItem], level: Int, controller: PlatinumMenuController) {
        self.items = items; self.level = level; self.controller = controller
        super.init(frame: NSRect(origin: .zero, size: NSSize(width: 200, height: 200)))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        if gem { setBoundsSize(NSSize(width: s.width / GEMChrome.scale, height: s.height / GEMChrome.scale)) }
    }

    private func isSeparator(_ it: PlatinumMenuItem) -> Bool { if case .separator = it.kind { return true }; return false }
    private var hasIcons: Bool { items.contains { $0.icon != nil } }

    /// Where a row sits; rows scrolled past sit above the top and are not drawn or hit.
    private func rowRect(_ i: Int) -> NSRect {
        var y: CGFloat = padTop + (scrolls ? rowH : 0)   // below the up-arrow row when scrolling
        for j in 0..<i { y += isSeparator(items[j]) ? sepH : rowH }
        for j in 0..<min(firstRow, items.count) { y -= isSeparator(items[j]) ? sepH : rowH }
        let h = isSeparator(items[i]) ? sepH : rowH
        if dock { return NSRect(x: 2, y: y, width: bounds.width - 4, height: h) }   // inside the line
        if luna || be { return NSRect(x: 3, y: y, width: bounds.width - 6, height: h) }   // two points of white inside the line
        if aqua { return NSRect(x: 0, y: y, width: bounds.width, height: h) }   // edge to edge: no frame
        if gem { return NSRect(x: 1, y: y, width: bounds.width - 2, height: h) }   // inside the line; no shadow
        return NSRect(x: 1, y: y, width: bounds.width - 3, height: h)   // inside the line and the shadow
    }
    private var upArrowRect: NSRect { NSRect(x: 1, y: 2, width: bounds.width - 3, height: rowH) }
    private var downArrowRect: NSRect { NSRect(x: 1, y: bounds.height - 3 - rowH, width: bounds.width - 3, height: rowH) }
    /// The band the rows may show in: between the arrow rows.
    private var rowBand: NSRect { scrolls ? NSRect(x: 0, y: upArrowRect.maxY, width: bounds.width, height: downArrowRect.minY - upArrowRect.maxY) : bounds }
    private var canScrollDown: Bool { scrolls && (rowRect(items.count - 1).maxY > rowBand.maxY + 0.5) }
    private var canScrollUp: Bool { scrolls && firstRow > 0 }

    override func draw(_ dirtyRect: NSRect) {
        if dock { drawDock(); return }
        if aqua { drawAqua(); return }
        if amiga { drawAmiga(); return }
        if gem { drawGem(); return }
        let b = bounds
        // The menu's own shadow: one dark line below and to the right, as os9.ca draws it.
        NSColor(white: 0.067, alpha: 1).setFill()
        NSRect(x: 1, y: 1, width: b.width - 1, height: b.height - 1).fill()
        let box = NSRect(x: 0, y: 0, width: b.width - 1, height: b.height - 1)
        face.setFill(); box.fill()
        NSColor.black.setFill()
        NSRect(x: box.minX, y: box.minY, width: box.width, height: 1).fill()
        NSRect(x: box.minX, y: box.maxY - 1, width: box.width, height: 1).fill()
        NSRect(x: box.minX, y: box.minY, width: 1, height: box.height).fill()
        NSRect(x: box.maxX - 1, y: box.minY, width: 1, height: box.height).fill()
        if !mono {   // the Platinum bevel; a System 7 menu is a plain black line
            NSColor.white.setFill()
            NSRect(x: 1, y: 1, width: box.width - 2, height: 1).fill()
            NSRect(x: 1, y: 1, width: 1, height: box.height - 2).fill()
            NSColor(white: 0.6, alpha: 1).setFill()
            NSRect(x: 1, y: box.maxY - 2, width: box.width - 2, height: 1).fill()
            NSRect(x: box.maxX - 2, y: 1, width: 1, height: box.height - 2).fill()
        }

        let font = menuFont
        let icons = hasIcons
        if scrolls {
            NSGraphicsContext.current?.saveGraphicsState()
            rowBand.clip()
        }
        for (i, it) in items.enumerated() {
            let r = rowRect(i)
            if scrolls, r.maxY <= rowBand.minY || r.minY >= rowBand.maxY { continue }
            if isSeparator(it) {
                if mono {
                    Mac256.grey88.setFill(); NSRect(x: r.minX + 1, y: r.midY.rounded(), width: r.width - 2, height: 1).fill()
                    continue
                }
                NSColor(white: 0.6, alpha: 1).setFill(); NSRect(x: r.minX + 1, y: r.midY.rounded() - 1, width: r.width - 2, height: 1).fill()
                NSColor.white.setFill(); NSRect(x: r.minX + 1, y: r.midY.rounded(), width: r.width - 2, height: 1).fill()
                continue
            }
            let selected = i == hovered && !it.dimmed
            if selected { highlight.setFill(); r.fill() }
            let colour = it.dimmed ? textDim : (selected ? NSColor.white : NSColor.black)
            var x = r.minX + 16   // the tick column
            if it.ticked {
                // A tick, in the row's text colour.
                let p = NSBezierPath()
                p.move(to: NSPoint(x: r.minX + 5, y: r.midY)); p.line(to: NSPoint(x: r.minX + 8, y: r.midY + 3)); p.line(to: NSPoint(x: r.minX + 13, y: r.midY - 4))
                p.lineWidth = 2; colour.setStroke(); p.stroke()
            }
            if icons {
                if let icon = it.icon {
                    // In the 256 colours the icon keeps its colours on the inverted row.
                    let pic = mono ? monoIcon(i, icon) : icon
                    pic.draw(in: NSRect(x: x, y: r.midY - 8, width: 16, height: 16), from: .zero,
                             operation: .sourceOver,
                             fraction: it.dimmed ? 0.5 : 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
                }
                x += iconColumn
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
            let ts = it.title.size(withAttributes: attrs)
            it.title.draw(at: NSPoint(x: x, y: (r.midY - ts.height / 2).rounded()), withAttributes: attrs)
            // The key equivalent at the row's right end, as Rhapsody's "Hide Workspace Manager ⌘H".
            if let key = it.shortcut {
                let ks = key.size(withAttributes: attrs)
                key.draw(at: NSPoint(x: r.maxX - 10 - ks.width, y: (r.midY - ks.height / 2).rounded()), withAttributes: attrs)
            }
            if it.isSubmenu {
                let ax = r.maxX - 12, ay = r.midY
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ax, y: ay - 4)); p.line(to: NSPoint(x: ax + 5, y: ay)); p.line(to: NSPoint(x: ax, y: ay + 4)); p.close()
                colour.setFill(); p.fill()
            }
        }
        if scrolls {
            NSGraphicsContext.current?.restoreGraphicsState()
            face.setFill(); upArrowRect.fill(); downArrowRect.fill()
            for (rect, up, on) in [(upArrowRect, true, canScrollUp), (downArrowRect, false, canScrollDown)] {
                let p = NSBezierPath()
                let cx = rect.midX, cy = rect.midY
                if up { p.move(to: NSPoint(x: cx - 4, y: cy + 2)); p.line(to: NSPoint(x: cx, y: cy - 2)); p.line(to: NSPoint(x: cx + 4, y: cy + 2)) }
                else { p.move(to: NSPoint(x: cx - 4, y: cy - 2)); p.line(to: NSPoint(x: cx, y: cy + 2)); p.line(to: NSPoint(x: cx + 4, y: cy - 2)) }
                p.close()
                (on ? NSColor.black : (mono ? Mac256.grey88 : NSColor(white: 0.6, alpha: 1))).setFill(); p.fill()
            }
        }
    }

    /// Mac OS X 10.0's menu, from 10.0.4: pinstripes on a near-white ground, a little
    /// translucent; no frame (the window's shadow is the edge); groups apart by blank space;
    /// the chosen row a pinstriped Aqua blue across the full width, its text white; submenu
    /// arrows grey; key equivalents right-aligned.
    private func drawAqua() {
        let b = bounds
        let dark = AquaDark.current
        if be {
            BeLook.drawFrame(NSRect(x: 0, y: 0, width: b.width, height: b.height - (pointer == nil ? 0 : pointerH)), flipped: true)
        } else if pointer != nil {   // a Dock menu: the ground only inside the box and its pointer
            NSGraphicsContext.current?.saveGraphicsState()
            dockShape(inset: 0, corner: lion ? 5 : 0).addClip()
        }
        if be { } else if luna {
            NSColor.white.setFill(); b.fill()
        } else if let dark {
            dark.drawMenu(b)
        } else if lion {
            // Mountain Lion: near-white, a little see-through, rounded at the bottom.
            let shape = NSBezierPath(roundedRect: b, xRadius: 5, yRadius: 5)
            NSColor(white: 0.97, alpha: 0.96).setFill(); shape.fill()
        } else {
            let ground: [CGFloat] = [0xF4, 0xEF, 0xE4, 0xEF].map { $0 / 255 }
            for y in stride(from: 0, to: Int(b.height), by: 1) {
                let v = ground[y % 4]
                NSColor(srgbRed: v, green: v + 0.008, blue: min(1, v + 0.02), alpha: 0.96).setFill()
                NSRect(x: 0, y: CGFloat(y), width: b.width, height: 1).fill()
            }
        }
        if be { } else if luna {
            if pointer != nil {   // the little pointer is a shade of grey under the white box
                MacLuna.rgb(0xD8DBE2).setFill(); NSRect(x: 0, y: b.height - pointerH - 1, width: b.width, height: pointerH + 1).fill()
                NSGraphicsContext.current?.restoreGraphicsState()
            }
            MacLuna.menuLine.setStroke()
            NSBezierPath(rect: NSRect(x: 0.5, y: 0.5, width: b.width - 1, height: b.height - 1 - (pointer == nil ? 0 : pointerH))).stroke()
        } else if pointer != nil {
            NSGraphicsContext.current?.restoreGraphicsState()
            // 10.0's 1 px #C3C3C3 line round the box and pointer (XvsXP-572); Lion's a faint grey.
            let line = dockShape(inset: 0.5, corner: lion ? 5 : 0); line.lineWidth = 1
            (lion ? NSColor(white: 0, alpha: 0.18) : NSColor(white: 195 / 255, alpha: 1)).setStroke(); line.stroke()
        }
        let font = menuFont
        let blue: [NSColor] = [0x4282CA, 0x4788CC, 0x4282CA, 0x3877C6].map {
            NSColor(srgbRed: CGFloat(($0 >> 16) & 255) / 255, green: CGFloat(($0 >> 8) & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
        }
        if scrolls { NSGraphicsContext.current?.saveGraphicsState(); rowBand.clip() }
        for (i, it) in items.enumerated() {
            let r = rowRect(i)
            if scrolls, r.maxY <= rowBand.minY || r.minY >= rowBand.maxY { continue }
            if isSeparator(it) {
                // 10.0 set groups apart with space alone; Mountain Lion drew a thin rule.
                if be { BeLook.rule(NSRect(x: r.minX + 3, y: r.midY.rounded(.down), width: r.width - 6, height: 2), flipped: true) }
                if luna { MacLuna.rgb(0xCCCCCC).setFill(); NSRect(x: r.minX + 1, y: r.midY.rounded(.down), width: r.width - 2, height: 1).fill() }
                if lion { (dark?.color(\.rule) ?? NSColor(white: 0.86, alpha: 1)).setFill(); NSRect(x: r.minX + 1, y: r.midY.rounded(), width: r.width - 2, height: 1).fill() }
                continue
            }
            let selected = i == hovered && !it.dimmed
            if selected, be {
                BeLook.selection.setFill(); r.fill()
            } else if selected, luna {
                MacLuna.selection.setFill(); r.fill()
            } else if selected, let dark {
                dark.drawSelection(r, flipped: true)
            } else if selected, lion {
                NSGradient(colors: [NSColor(srgbRed: 0.38, green: 0.56, blue: 0.97, alpha: 1),
                                    NSColor(srgbRed: 0.16, green: 0.37, blue: 0.91, alpha: 1)])?.draw(in: r, angle: 90)
            } else if selected {
                for k in 0..<Int(r.height) {
                    blue[k % 4].setFill()
                    NSRect(x: r.minX, y: r.minY + CGFloat(k), width: r.width, height: 1).fill()
                }
            }
            let colour: NSColor = dark?.color(it.dimmed ? \.textDisabled : \.text) ?? (it.dimmed ? NSColor(white: 0.6, alpha: 1) : (selected ? .white : .black))
            if it.ticked {
                let p = NSBezierPath()
                let tx = r.minX + (it.indented && luna ? 21 : 7)
                p.move(to: NSPoint(x: tx, y: r.midY)); p.line(to: NSPoint(x: tx + 3, y: r.midY + 3)); p.line(to: NSPoint(x: tx + 8, y: r.midY - 4))
                p.lineWidth = 2; colour.setStroke(); p.stroke()
            }
            var x = r.minX + (luna ? 20 : 22) + (it.indented && luna ? 24 : 0)
            if hasIcons {
                if let icon = it.icon {
                    icon.draw(in: NSRect(x: x, y: r.midY - 8, width: 16, height: 16), from: .zero, operation: .sourceOver,
                              fraction: it.dimmed ? 0.5 : 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
                }
                x += iconColumn
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
            let ts = it.title.size(withAttributes: attrs)
            it.title.draw(at: NSPoint(x: x, y: (r.midY - ts.height / 2).rounded()), withAttributes: attrs)
            if let key = it.shortcut {
                let ks = key.size(withAttributes: attrs)
                key.draw(at: NSPoint(x: r.maxX - 14 - ks.width, y: (r.midY - ks.height / 2).rounded()), withAttributes: attrs)
            }
            if it.isSubmenu {
                let ax = r.maxX - 20, ay = r.midY
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ax, y: ay - 5)); p.line(to: NSPoint(x: ax + 8, y: ay)); p.line(to: NSPoint(x: ax, y: ay + 5)); p.close()
                (selected ? NSColor.white : dark?.color(\.textSecondary) ?? NSColor(white: luna || be ? 0 : 0.4, alpha: 1)).setFill(); p.fill()
            }
        }
        if scrolls { NSGraphicsContext.current?.restoreGraphicsState() }
    }

    /// The box and its pointer as one outline, `inset` in from the outer edge.
    private func dockShape(inset d: CGFloat, corner: CGFloat = 6) -> NSBezierPath {
        let ph = pointer == nil ? 0 : pointerH
        let box = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - ph).insetBy(dx: d, dy: d)
        let r = max(0.01, corner - d)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: box.minX + r, y: box.minY))
        p.appendArc(from: NSPoint(x: box.maxX, y: box.minY), to: NSPoint(x: box.maxX, y: box.maxY), radius: r)
        p.appendArc(from: NSPoint(x: box.maxX, y: box.maxY), to: NSPoint(x: box.minX, y: box.maxY), radius: r)
        if let px = pointer {   // flipped: the pointer hangs below the box, at 45°
            let half = pointerH - d
            p.line(to: NSPoint(x: px + half, y: box.maxY))
            p.line(to: NSPoint(x: px, y: box.maxY + half))
            p.line(to: NSPoint(x: px - half, y: box.maxY))
        }
        p.appendArc(from: NSPoint(x: box.minX, y: box.maxY), to: NSPoint(x: box.minX, y: box.minY), radius: r)
        p.appendArc(from: NSPoint(x: box.minX, y: box.minY), to: NSPoint(x: box.maxX, y: box.minY), radius: r)
        p.close()
        return p
    }

    /// Snow Leopard's Dock menu, measured on 512 Pixels' 10.6 Dock Exposé shot: a near-black
    /// box (24, 23, 25, all but opaque), a 2 px line of white at a fifth, a darker pixel inside it,
    /// corners of 6, white text 25 px in. The rows' pitch, the chosen row and the rules between
    /// groups have no picture yet: the chosen row is the Aqua blue of the day's menus.
    private func drawDock() {
        NSColor(srgbRed: 24 / 255, green: 23 / 255, blue: 25 / 255, alpha: 0.95).setFill()
        dockShape(inset: 2).fill()   // inside the line, which lies over what is behind (tinted by it in the shot)
        let line = dockShape(inset: 1); line.lineWidth = 2
        NSColor(white: 1, alpha: 0.2).setStroke(); line.stroke()
        let inner = dockShape(inset: 2.5); inner.lineWidth = 1
        NSColor(srgbRed: 16 / 255, green: 15 / 255, blue: 17 / 255, alpha: 1).setStroke(); inner.stroke()
        let font = menuFont
        if scrolls { NSGraphicsContext.current?.saveGraphicsState(); rowBand.clip() }
        for (i, it) in items.enumerated() {
            let r = rowRect(i)
            if scrolls, r.maxY <= rowBand.minY || r.minY >= rowBand.maxY { continue }
            if isSeparator(it) {
                NSColor(white: 1, alpha: 0.2).setFill(); NSRect(x: r.minX + 1, y: r.midY.rounded(), width: r.width - 2, height: 1).fill()
                continue
            }
            let selected = i == hovered && !it.dimmed
            if selected {
                NSGradient(colors: [NSColor(srgbRed: 0.38, green: 0.56, blue: 0.97, alpha: 1),
                                    NSColor(srgbRed: 0.16, green: 0.37, blue: 0.91, alpha: 1)])?.draw(in: r, angle: 90)
            }
            let colour = it.dimmed ? NSColor(white: 0.5, alpha: 1) : NSColor.white
            if it.ticked {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: r.minX + 9, y: r.midY)); p.line(to: NSPoint(x: r.minX + 12, y: r.midY + 3)); p.line(to: NSPoint(x: r.minX + 17, y: r.midY - 4))
                p.lineWidth = 2; colour.setStroke(); p.stroke()
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
            let ts = it.title.size(withAttributes: attrs)
            it.title.draw(at: NSPoint(x: r.minX + 25, y: (r.midY - ts.height / 2).rounded()), withAttributes: attrs)
            if it.isSubmenu {
                let ax = r.maxX - 16, ay = r.midY
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ax, y: ay - 4)); p.line(to: NSPoint(x: ax + 6, y: ay)); p.line(to: NSPoint(x: ax, y: ay + 4)); p.close()
                colour.setFill(); p.fill()
            }
        }
        if scrolls { NSGraphicsContext.current?.restoreGraphicsState() }
    }

    /// AmigaOS 4.1: the screen bar's light bands down the menu inside a #424242 line, lit
    /// white along the top and left; the chosen row in the active window bar's blue bands, its
    /// text staying black as on the bars; DejaVu Sans 13. No 2008 screenshot shows an open
    /// menu, so the look follows the screen bar and the windows rather than a picture of one.
    private func drawAmiga() {
        let b = bounds
        AmigaChrome.drawBands(AmigaChrome.screenRows.dropLast().map { $0 } + [AmigaChrome.rgb(0xD4D2D2)], in: b)
        AmigaChrome.rgb(0x424242).setFill()
        NSRect(x: 0, y: 0, width: b.width, height: 1).fill(); NSRect(x: 0, y: b.maxY - 1, width: b.width, height: 1).fill()
        NSRect(x: 0, y: 0, width: 1, height: b.height).fill(); NSRect(x: b.maxX - 1, y: 0, width: 1, height: b.height).fill()
        NSColor.white.setFill()
        NSRect(x: 1, y: 1, width: b.width - 2, height: 1).fill(); NSRect(x: 1, y: 1, width: 1, height: b.height - 2).fill()
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        for (i, it) in items.enumerated() {
            let r = rowRect(i).insetBy(dx: 1, dy: 0)
            if isSeparator(it) {
                AmigaChrome.rgb(0x8C8D90).setFill(); NSRect(x: r.minX + 4, y: r.midY.rounded() - 1, width: r.width - 8, height: 1).fill()
                NSColor.white.setFill(); NSRect(x: r.minX + 4, y: r.midY.rounded(), width: r.width - 8, height: 1).fill()
                continue
            }
            let selected = i == hovered && !it.dimmed
            if selected { AmigaChrome.drawBands(Array(AmigaChrome.activeRows.dropFirst().dropLast()), in: r) }
            let colour: NSColor = it.dimmed ? AmigaChrome.rgb(0x8C8D90) : .black
            if it.ticked {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: r.minX + 5, y: r.midY)); p.line(to: NSPoint(x: r.minX + 8, y: r.midY + 3)); p.line(to: NSPoint(x: r.minX + 13, y: r.midY - 4))
                p.lineWidth = 2; colour.setStroke(); p.stroke()
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: menuFont, .foregroundColor: colour]
            let ts = it.title.size(withAttributes: attrs)
            it.title.draw(at: NSPoint(x: r.minX + 18, y: (r.midY - ts.height / 2).rounded()), withAttributes: attrs)
            if let key = it.shortcut {
                let ks = key.size(withAttributes: attrs)
                key.draw(at: NSPoint(x: r.maxX - 10 - ks.width, y: (r.midY - ks.height / 2).rounded()), withAttributes: attrs)
            }
            if it.isSubmenu {
                let ax = r.maxX - 12, ay = r.midY
                let p = NSBezierPath()
                p.move(to: NSPoint(x: ax, y: ay - 4)); p.line(to: NSPoint(x: ax + 5, y: ay)); p.line(to: NSPoint(x: ax, y: ay + 4)); p.close()
                colour.setFill(); p.fill()
            }
        }
    }

    /// TOS 4.04 (View in `_3.png`): the chosen row inverted edge to edge, the tick in the first
    /// cell, the text two cells in, dimmed entries and the separators' dashes stippled.
    private func drawGem() {
        NSColor.white.setFill(); bounds.fill()
        GEMChrome.outline(bounds)
        for (i, it) in items.enumerated() {
            let r = rowRect(i)
            if isSeparator(it) {
                NSColor.black.setFill()
                var x = r.minX
                while x + 8 <= r.maxX {
                    for c in 1...6 { NSRect(x: x + CGFloat(c), y: r.minY + CGFloat(6 + (c + 1) % 2), width: 1, height: 1).fill() }
                    x += 8
                }
                continue
            }
            let selected = i == hovered && !it.dimmed
            if selected { NSColor.black.setFill(); r.fill() }
            let colour: NSColor = selected ? .white : .black
            if it.ticked { GEMChrome.bitmap(GEMChrome.tick, at: NSPoint(x: r.minX + 2, y: r.minY + 2), color: colour) }
            GEMChrome.text(it.title, at: NSPoint(x: r.minX + 17, y: r.minY), color: colour)
            if it.dimmed { GEMChrome.checker(r, color: .white) }
        }
    }

    func setHovered(_ i: Int) { hovered = i; needsDisplay = true }

    private func scroll(by delta: Int) {
        let next = firstRow + delta
        guard next >= 0, next < items.count, delta < 0 || canScrollDown else { return }
        firstRow = next
        hovered = -1
        needsDisplay = true
    }

    /// VoiceOver's scroll arrows: a row further, and the row that came into view said out loud,
    /// as the Control Strip's arrows do — they turned the menu in silence.
    private func scrollAndSay(_ delta: Int) {
        let before = firstRow
        scroll(by: delta)
        NSAccessibility.post(element: self, notification: .layoutChanged)
        guard firstRow != before else {
            return MenuKeyboard.announce(delta < 0 ? "Top of the menu" : "End of the menu")
        }
        let shown = items.indices.filter { !isSeparator(items[$0]) && rowBand.contains(NSPoint(x: 1, y: rowRect($0).midY)) }
        if let i = delta < 0 ? shown.first : shown.last { MenuKeyboard.announce(items[i].title) }
    }

    private func armScroll(_ delta: Int) {
        guard scrollTimer == nil else { return }
        scroll(by: delta)
        scrollTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.scroll(by: delta) }
    }
    private func disarmScroll() { scrollTimer?.invalidate(); scrollTimer = nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = trackingArea { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(t); trackingArea = t
    }

    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }

    /// The row under `p` lights up and opens its submenu: the pointer moving over the menu, or
    /// dragging over it with a button held elsewhere (`PlatinumMenuController.track`).
    func hover(at p: NSPoint) {
        if scrolls {
            if upArrowRect.contains(p) { armScroll(-1); return }
            if downArrowRect.contains(p) { armScroll(1); return }
            disarmScroll()
        }
        let old = hovered
        hovered = -1
        for i in items.indices where !isSeparator(items[i]) && rowRect(i).contains(p) && rowBand.contains(p) { hovered = i }
        if old != hovered {
            needsDisplay = true
            controller?.closeDeeperThan(level)
            if hovered >= 0, let sub = items[hovered].submenuRows() { openChild(sub, rowIndex: hovered) }
        }
    }

    override func mouseExited(with event: NSEvent) { disarmScroll() /* the highlight stays so a submenu remains reachable */ }

    /// The trackpad rolls a long menu too: a row per 12 points of travel.
    private var wheelRemainder: CGFloat = 0
    override func scrollWheel(with event: NSEvent) {
        guard scrolls else { return }
        // Natural scrolling arrives already inverted: a positive delta means "show what
        // is above", exactly as a document scrolls.
        wheelRemainder += event.scrollingDeltaY
        let rows = Int(wheelRemainder / 12)
        if rows != 0 {
            wheelRemainder -= CGFloat(rows) * 12
            scroll(by: -rows)
            mouseMoved(with: event)   // re-evaluate the row under the pointer
        }
    }

    override func mouseDown(with event: NSEvent) { release(at: convert(event.locationInWindow, from: nil)) }

    /// A click, or a held button let go, at `p`: the row there is chosen.
    func release(at p: NSPoint) {
        if scrolls, !rowBand.contains(p) { return }
        if let i = items.indices.first(where: { rowRect($0).contains(p) }) { choose(i) }
    }

    private func choose(_ i: Int) {
        switch items[i].kind {
        case .action(let run): if !items[i].dimmed { controller?.dismissAll(); run() }
        case .submenu, .lazySubmenu:
            if let sub = items[i].submenuRows() { openChild(sub, rowIndex: i) }
        case .separator: break
        }
    }

    /// VoiceOver gets each row on show as a menu item (dimmed ones disabled) and, on a menu
    /// that scrolls, the two arrow rows as buttons. Pressing a row chooses it as a click does,
    /// opening its submenu if it has one.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        var parts: [AccessibleHotspot] = []
        for i in items.indices where !isSeparator(items[i]) {
            let r = rowRect(i)
            if scrolls, r.maxY <= rowBand.minY || r.minY >= rowBand.maxY { continue }
            let item = AccessibleHotspot.make(in: self, label: items[i].title, rect: r, role: .menuItem) { [weak self] in
                guard let self else { return }
                self.setHovered(i)
                self.choose(i)
            }
            item.setAccessibilityEnabled(!items[i].dimmed)
            parts.append(item)
        }
        if scrolls {
            parts.insert(AccessibleHotspot.make(in: self, label: "Scroll up", rect: upArrowRect) { [weak self] in self?.scrollAndSay(-1) }, at: 0)
            parts.append(AccessibleHotspot.make(in: self, label: "Scroll down", rect: downArrowRect) { [weak self] in self?.scrollAndSay(1) })
        }
        axParts = parts
        return parts
    }

    private func openChild(_ sub: [PlatinumMenuItem], rowIndex: Int) {
        guard let panel = ownerPanel else { return }
        let inScreen = panel.convertToScreen(convert(rowRect(rowIndex), to: nil))
        controller?.openSubmenu(sub, title: items[rowIndex].title, from: panel, rowRectInScreen: inScreen, level: level + 1)
    }
}

extension PlatinumMenuView: KeyMenuLevel {
    var keyRows: [KeyMenuRow] {
        items.map { KeyMenuRow(label: $0.title, selectable: !isSeparator($0) && !$0.dimmed, submenu: $0.isSubmenu) }
    }
    var keyHighlight: Int? { hovered >= 0 ? hovered : nil }
    func setKeyHighlight(_ i: Int) {
        // A long menu rolls the row into view first (rolling clears the highlight).
        while scrolls, rowRect(i).maxY > rowBand.maxY + 0.5, canScrollDown { scroll(by: 1) }
        while scrolls, rowRect(i).minY < rowBand.minY - 0.5, canScrollUp { scroll(by: -1) }
        controller?.closeDeeperThan(level)
        setHovered(i)
    }
    func activateKeyRow(_ i: Int) { choose(i) }
}
