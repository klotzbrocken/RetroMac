import AppKit
import Carbon.HIToolbox

/// Windows' Alt+Tab panel from 95 to XP (Lastenheft 64a, W02): the switcher's keys held, each
/// press selects the next window in front-to-back order (Shift the one before), letting go brings
/// it forward, a minimized one restored, never minimized. A short tap switches at once without
/// the panel showing; held, the panel comes after 150 ms. Esc cancels. No mouse, no live picture.
/// Vista and 7 show Windows Flip (`FlipView`) with the desktop as the last target, and 7 peeks
/// at the selected window after 500 ms (`AeroPeek`); with ⌘ added to the keys (Win+Tab) they show
/// Flip 3D (`Flip3DView`), whose stack starts with the current window in front; with ⌃⌘ instead
/// (Ctrl+Win+Tab) it stays open after the keys are let go, until Return, a click or Esc.
final class CoolSwitch {
    static let shared = CoolSwitch()

    private var targets: [MinimizedWindowTracker.Entry] = []
    private var index = 0
    private var panel: NSPanel?
    private var select: ((Int) -> Void)?
    private var watch: Timer?
    private var showTimer: Timer?
    enum Style { case classic, flip, flip3D }
    private var style = Style.classic
    private var sticky = false
    var isRunning: Bool { watch != nil }

    /// The desktop as Flip's last target.
    static let desktopID = "rm.flip.desktop"
    static func isDesktop(_ e: MinimizedWindowTracker.Entry) -> Bool { e.bundleID == desktopID }
    private static var desktop: MinimizedWindowTracker.Entry {
        MinimizedWindowTracker.Entry(pid: 0, bundleID: desktopID, title: "Desktop", window: AXUIElementCreateSystemWide())
    }
    static func title(_ t: MinimizedWindowTracker.Entry) -> String {
        t.title.isEmpty ? (NSRunningApplication(processIdentifier: t.pid)?.localizedName ?? t.bundleID) : t.title
    }

    func press(backward: Bool, style: Style = .classic, sticky: Bool = false) {
        if !isRunning {
            self.sticky = sticky
            self.style = style == .flip3D && !Flip3D.available ? .flip : style
            targets = Self.ordered(MinimizedWindowTracker.shared.allWindows, zOrder: Self.zOrder())
            if self.style == .flip3D { targets.removeAll { $0.isMinimized || $0.wid == 0 } }   // only windows with a picture
            if self.style != .classic { targets.append(Self.desktop) }
            guard !targets.isEmpty else { return }
            index = 0
            WindowSwitcher.shared.setModeKeys(true, extra: style == .flip3D ? UInt32(cmdKey) : 0, sticky: sticky)
            let w = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
                guard let self, !self.sticky else { return }   // the sticky stack waits for Return, a click or Esc
                if NSEvent.modifierFlags.intersection([.control, .option, .command]).isEmpty { self.finish(commit: true) }
            }
            RunLoop.main.add(w, forMode: .common)
            watch = w
            let s = Timer(timeInterval: 0.15, repeats: false) { [weak self] _ in self?.show() }
            RunLoop.main.add(s, forMode: .common)
            showTimer = s
            if self.style == .flip3D { return }   // Win+Tab shows the stack as it is; each further press turns it
        }
        index = WindowSwitcher.nextIndex(index, count: targets.count, backward: backward)
        selected()
    }

    /// The panel follows; on 7 the peek waits 500 ms on the new target and the old one goes at once.
    private func selected() {
        select?(index)
        guard style == .flip, panel != nil, ThemeManager.shared.activeTheme?.config.id == WindowsAppearance.Era.seven.rawValue else { return }
        guard targets.indices.contains(index) else { return }
        // A window without a place on the screen has nothing to show there.
        let t = targets[index]
        if Self.isDesktop(t) { AeroPeek.shared.rest(on: .desktop, owner: .switcher) }
        else if t.wid != 0, !t.isMinimized { AeroPeek.shared.rest(on: .window(t.wid), owner: .switcher) }
        else { AeroPeek.shared.end() }
    }

    func cancel() { finish(commit: false) }
    func commit() { if isRunning { finish(commit: true) } }

    #if DEBUG
    /// QA: the panel with `count` made-up windows of the Mac's own programs, the second selected,
    /// gone after eight seconds; nothing is switched and no real title shows.
    /// Sticky: the stack stays, turns once and after 5 s clicks the middle of the second card in
    /// line, which takes that window; no key is taken meanwhile.
    func showForQA(count: Int, style: Style = .classic, sticky: Bool = false) {
        self.style = style
        if style == .flip3D {   // only real TextEdit windows (empty documents) and the desktop
            targets = MinimizedWindowTracker.shared.allWindows.filter { $0.bundleID == "com.apple.TextEdit" && !$0.isMinimized && $0.wid != 0 } + [Self.desktop]
            index = 0
            watch = Timer(timeInterval: 3600, repeats: false) { _ in }
            show()
            if sticky {
                self.sticky = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in   // one wheel notch down, handed to the view only
                    guard let f = self?.panel?.contentView as? Flip3DView,
                          let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0),
                          let n = NSEvent(cgEvent: e) else { return }
                    f.scrollWheel(with: n)
                    P120.qa("flip3d sticky wheel front \(self?.index ?? -1)")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    guard let self, let f = self.panel?.contentView as? Flip3DView, self.targets.count > 1 else { return }
                    let n = self.targets.count, i = (self.index + 1) % n
                    let q = Flip3DLayout(screen: f.bounds.size, count: n).outline(depth: 1, size: NSSize(width: 40, height: 40))
                    let p = CGPoint(x: (q[0].x + q[1].x) / 2, y: (q[0].y + q[3].y) / 2)   // inside its left part, which shows
                    P120.qa("flip3d sticky click \(f.target(at: p) == i)")
                    f.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: f.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                                                          windowNumber: self.panel?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in if self?.isRunning == true { self?.cancel() } }
                return
            }
            for k in 1...3 { DispatchQueue.main.asyncAfter(deadline: .now() + 2.5 * Double(k)) { [weak self] in
                guard let self, self.isRunning else { return }
                self.index = WindowSwitcher.nextIndex(self.index, count: self.targets.count, backward: false); self.selected()
            } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in self?.finish(commit: false) }
            return
        }
        let apps = ["com.apple.finder", "com.apple.TextEdit", "com.apple.Safari", "com.apple.calculator", "com.apple.Notes", "com.apple.Preview"]
        let names = ["Documents", "Untitled", "Welcome", "Calculator", "Notes", "Picture.png"]
        targets = (0..<count).map { i in
            MinimizedWindowTracker.Entry(pid: 0, bundleID: apps[i % apps.count], title: names[i % names.count], window: AXUIElementCreateApplication(0))
        }
        if style == .flip {   // a real TextEdit window, if one is open, second: its picture and Peek are real, nothing private shows
            if let te = MinimizedWindowTracker.shared.allWindows.first(where: { $0.bundleID == "com.apple.TextEdit" && !$0.isMinimized }) {
                targets.insert(te, at: min(1, targets.count))
            }
            targets.append(Self.desktop)
        }
        index = min(1, targets.count - 1)
        let w = Timer(timeInterval: 3600, repeats: false) { _ in }   // marks it running without a key watch
        watch = w
        show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.finish(commit: false) }
    }
    #endif

    private func finish(commit: Bool) {
        watch?.invalidate(); watch = nil
        showTimer?.invalidate(); showTimer = nil
        AeroPeek.shared.end(.switcher)
        WindowSwitcher.shared.setModeKeys(false)
        sticky = false
        panel?.orderOut(nil); panel = nil; select = nil
        if commit, targets.indices.contains(index) {
            if Self.isDesktop(targets[index]) { if !DockView.desktopShown { DockView.toggleShowDesktop() } }
            else { MinimizedWindowTracker.shared.activate(targets[index]) }
        }
        targets = []
    }

    private func show() {
        guard isRunning, panel == nil, let screen = NSScreen.main else { return }
        let v: NSView, size: NSSize
        var origin: NSPoint?
        if style == .flip3D {
            let f = Flip3DView(targets: targets, screen: screen)
            select = { [weak f] in f?.select($0) }
            f.onTurn = { [weak self] back in self?.press(backward: back) }
            f.onPick = { [weak self] i in   // a card takes its window, the bare desktop around closes
                guard let self, self.isRunning else { return }
                if let i { self.index = i; self.finish(commit: true) } else { self.cancel() }
            }
            v = f; size = screen.frame.size; origin = screen.frame.origin
        } else if style == .flip {
            let era: WindowsAppearance.Era = ThemeManager.shared.activeTheme?.config.id == WindowsAppearance.Era.seven.rawValue ? .seven : .vista
            let f = FlipView(targets: targets, look: AeroLook.current ?? AeroLook(WindowsAppearance(era)), screenWidth: screen.frame.width)
            select = { [weak f] in f?.select($0) }
            v = f; size = f.layout.size
        } else {
            let look: CoolSwitchLayout.Look = ThemeManager.shared.activeTheme?.config.isXPStartMenu == true ? (XPAqua.isOn ? .aqua : .luna) : .classic
            let c = CoolSwitchView(targets: targets, look: look)
            select = { [weak c] in c?.select($0) }
            v = c; size = c.layout.size
        }
        let o = origin ?? NSPoint(x: (screen.frame.midX - size.width / 2).rounded(), y: (screen.frame.midY - size.height / 2).rounded())
        let p = NSPanel(contentRect: NSRect(origin: o, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = style != .flip
        p.backgroundColor = style == .flip ? .clear : .windowBackgroundColor
        p.hasShadow = false
        p.ignoresMouseEvents = style != .flip3D   // no hover focus (W02); Flip 3D takes the wheel and clicks
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        if style == .flip, AeroLook.current?.glass ?? true {   // the blurred desktop behind Aero's glass, in the panel's round shape
            let host = NSView(frame: NSRect(origin: .zero, size: size))
            let glass = AeroGlassView(frame: host.bounds)
            glass.wantsLayer = true; glass.layer?.cornerRadius = 8; glass.layer?.masksToBounds = true
            host.addSubview(glass); host.addSubview(v)
            p.contentView = host
        } else {
            p.contentView = v
        }
        p.orderFrontRegardless()
        panel = p
        selected()
    }

    /// Front to back as the window server stacks them, then windows it does not show, then the
    /// minimized ones: those stay reachable (W02).
    static func ordered(_ entries: [MinimizedWindowTracker.Entry], zOrder: [CGWindowID]) -> [MinimizedWindowTracker.Entry] {
        let rank = Dictionary(zOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return entries.enumerated().sorted { a, b in
            func key(_ e: (offset: Int, element: MinimizedWindowTracker.Entry)) -> (Int, Int, Int) {
                if e.element.isMinimized { return (2, 0, e.offset) }
                if let r = rank[e.element.wid] { return (0, r, e.offset) }
                return (1, 0, e.offset)
            }
            return key(a) < key(b)
        }.map(\.element)
    }

    private static func zOrder() -> [CGWindowID] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { ($0[kCGWindowLayer as String] as? Int) == 0 ? $0[kCGWindowNumber as String] as? CGWindowID : nil }
    }
}

/// The panel's geometry in Windows pixels, measured off Lastenheft 64a's references: XP Classic
/// with 21 windows is 330 × 193 (7 × 3, 43-pixel cells, the title box from y 158), Luna with 12 is
/// 322 × 160 (6 × 2). Up to 7 columns and 3 rows; more windows scroll by rows.
struct CoolSwitchLayout {
    enum Look { case classic, luna, aqua }   // aqua: Luna's measures, XP · Aqua's materials
    static let cell: CGFloat = 43
    /// shortcut: the narrowest panel is 5 cells wide so a title has room; Windows' own minimum is not
    /// measured yet (64a, "Noch zu belegen"), change it once a reference with 2 to 4 windows is in.
    static let minColumns = 5
    let look: Look
    let count: Int

    var rows: Int { min(3, max(1, Int((Double(count) / 7).rounded(.up)))) }
    var columns: Int { count > 21 ? 7 : max(1, Int((Double(count) / Double(rows)).rounded(.up))) }
    var size: NSSize {
        let w = CGFloat(max(columns, Self.minColumns)) * Self.cell, h = CGFloat(rows) * Self.cell
        return look == .classic ? NSSize(width: w + 29, height: h + 64) : NSSize(width: w + 64, height: h + 74)
    }
    /// The first visible row, moved only as far as the selection needs.
    func firstRow(for index: Int, current: Int) -> Int {
        let row = index / columns
        return row < current ? row : row >= current + rows ? row - rows + 1 : current
    }
    /// Cell `i` from the top left, or nil when it is scrolled out.
    func cell(_ i: Int, firstRow: Int) -> NSRect? {
        let row = i / columns - firstRow
        guard (0..<rows).contains(row) else { return nil }
        let grid = CGFloat(columns) * Self.cell
        let left = ((size.width - grid) / 2).rounded(.up) + (look == .classic ? 0 : 3)
        return NSRect(x: left + CGFloat(i % columns) * Self.cell, y: (look == .classic ? 19 : 18) + CGFloat(row) * Self.cell,
                      width: Self.cell, height: Self.cell)
    }
    var titleBox: NSRect {
        look == .classic ? NSRect(x: 14, y: size.height - 35, width: size.width - 29, height: 25)
                         : NSRect(x: 16, y: size.height - 47, width: size.width - 32, height: 35)
    }
}

final class CoolSwitchView: NSView {
    let layout: CoolSwitchLayout
    private let targets: [MinimizedWindowTracker.Entry]
    private let icons: [NSImage]
    private var selected = 0
    private var firstRow = 0

    init(targets: [MinimizedWindowTracker.Entry], look: CoolSwitchLayout.Look) {
        self.targets = targets
        layout = CoolSwitchLayout(look: look, count: targets.count)
        icons = targets.map { ThemeManager.shared.icon(for: $0.bundleID, size: 32) }
        super.init(frame: NSRect(origin: .zero, size: layout.size))
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func select(_ i: Int) {
        selected = i
        firstRow = layout.firstRow(for: i, current: firstRow)
        needsDisplay = true
        if targets.indices.contains(i) { NSAccessibility.post(element: self, notification: .announcementRequested,
                                                              userInfo: [.announcement: title(i), .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    }

    private func title(_ i: Int) -> String {
        CoolSwitch.title(targets[i])
    }

    private struct Colors { let face, light, hilight, shadow, dark, selection: NSColor }
    private var colors: Colors {
        if layout.look == .luna {
            return Colors(face: .fromHex("#ECE9D8"), light: .fromHex("#F1EFE2"), hilight: .white, shadow: .fromHex("#ACA899"),
                          dark: .fromHex("#716F64"), selection: .fromHex("#316AC5"))
        }
        let cc = ThemeManager.shared.activeTheme?.config.chromeColors
        func c(_ hex: String?, _ fb: String) -> NSColor { .fromHex(hex?.isEmpty == false ? hex! : fb) }
        return Colors(face: c(cc?.face, "#C0C0C0"), light: c(cc?.light, "#C0C0C0"), hilight: c(cc?.hilight, "#FFFFFF"),
                      shadow: c(cc?.shadow, "#808080"), dark: c(cc?.dkShadow, "#000000"), selection: c(cc?.selection, "#000080"))
    }

    override func draw(_ dirtyRect: NSRect) {
        if layout.look == .aqua { drawAqua(); return }
        let k = colors
        k.face.setFill(); bounds.fill()
        // Raised edge: light and highlight top left, dark shadow and shadow bottom right.
        bevel(bounds, outerTL: k.light, innerTL: k.hilight, outerBR: k.dark, innerBR: k.shadow)
        for i in targets.indices {
            guard let r = layout.cell(i, firstRow: firstRow) else { continue }
            icons[i].draw(in: NSRect(x: r.minX + 5, y: r.minY + 5, width: 32, height: 32), from: .zero, operation: .sourceOver,
                          fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            if i == selected {
                k.selection.setStroke()
                let w: CGFloat = layout.look == .classic ? 2 : 1
                let f = layout.look == .classic ? r : r.insetBy(dx: 1, dy: 1)
                let p = NSBezierPath(rect: f.insetBy(dx: w / 2, dy: w / 2)); p.lineWidth = w; p.stroke()
            }
        }
        let box = layout.titleBox
        if layout.look == .classic {
            bevel(box, outerTL: k.shadow, innerTL: k.dark, outerBR: k.hilight, innerBR: k.light)
        } else {
            k.shadow.setFill(); NSRect(x: box.minX, y: box.minY, width: box.width, height: 1).fill(); NSRect(x: box.minX, y: box.minY, width: 1, height: box.height).fill()
            NSColor.white.setFill(); NSRect(x: box.minX, y: box.maxY - 1, width: box.width, height: 1).fill(); NSRect(x: box.maxX - 1, y: box.minY, width: 1, height: box.height).fill()
        }
        guard targets.indices.contains(selected) else { return }
        let font = layout.look == .classic && Win9xText.isActive ? Win9xText.font() : (NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11))
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let inset: CGFloat = layout.look == .classic ? 3 : 4
        let maxW = box.width - inset * 2
        var text = title(selected)
        if (text as NSString).size(withAttributes: attrs).width > maxW {
            while !text.isEmpty, ((text + "...") as NSString).size(withAttributes: attrs).width > maxW { text.removeLast() }
            text += "..."
        }
        let h = (text as NSString).size(withAttributes: attrs).height
        (text as NSString).draw(at: NSPoint(x: box.minX + inset, y: (box.midY - h / 2).rounded()), withAttributes: attrs)
    }

    private func drawAqua() {
        XPAqua.porcelain(in: bounds, flipped: true)
        (XPBeOS.isOn ? BeLook.line : NSColor.fromHex("#757E8E")).setStroke(); NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        for i in targets.indices {
            guard let r = layout.cell(i, firstRow: firstRow) else { continue }
            if i == selected { XPAqua.drawButton(in: r, .active, flipped: true) }
            icons[i].draw(in: NSRect(x: r.minX + 5.5, y: r.minY + 5.5, width: 32, height: 32), from: .zero, operation: .sourceOver,
                          fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        guard targets.indices.contains(selected) else { return }
        let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: XPAqua.font(13), .foregroundColor: XPAqua.ink, .paragraphStyle: style]
        let box = layout.titleBox, h = (title(selected) as NSString).size(withAttributes: attrs).height
        (title(selected) as NSString).draw(in: NSRect(x: box.minX, y: (box.midY - h / 2).rounded(), width: box.width, height: h), withAttributes: attrs)
    }

    private func bevel(_ r: NSRect, outerTL: NSColor, innerTL: NSColor, outerBR: NSColor, innerBR: NSColor) {
        func line(_ c: NSColor, _ rect: NSRect) { c.setFill(); rect.fill() }
        line(outerTL, NSRect(x: r.minX, y: r.minY, width: r.width, height: 1)); line(outerTL, NSRect(x: r.minX, y: r.minY, width: 1, height: r.height))
        line(innerTL, NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: 1)); line(innerTL, NSRect(x: r.minX + 1, y: r.minY + 1, width: 1, height: r.height - 2))
        line(outerBR, NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1)); line(outerBR, NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height))
        line(innerBR, NSRect(x: r.minX + 1, y: r.maxY - 2, width: r.width - 2, height: 1)); line(innerBR, NSRect(x: r.maxX - 2, y: r.minY + 1, width: 1, height: r.height - 2))
    }
}
