import AppKit

/// Windows 7's jump list over a Superbar button (Lastenheft 38, W03), after 7-Sprungliste.png:
/// Recent (the program's recent documents as macOS keeps them, newest first; Lastenheft 41.7: no
/// count of use stands behind them, so not Frequent), Tasks (the program's own
/// commands for a new tab or window, read from its menu bar) and the program, Pin or Unpin and
/// Close window. Only what the program can really do is listed.
enum JumpList {
    struct Row {
        enum Kind { case header, item, separator, gap }
        var kind: Kind
        var title = ""
        var icon: NSImage?
        /// The small grey chevron (tasks, Pin) or the cross (Close) Windows drew instead of an icon.
        var glyph: Character?
        var action: (() -> Void)?
    }

    struct Task {
        let title: String
        let item: AXUIElement
    }

    // MARK: - Sources

    /// The program's recent documents from macOS's per-app list, newest first, those still there.
    static func recentDocuments(bundleID: String, limit: Int = 10,
                                folder: String = NSHomeDirectory() + "/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments")
        -> [(title: String, path: String)] {
        AppleMenuController.sharedList(base: folder + "/" + bundleID.lowercased())
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .prefix(limit)
            .map { (FileManager.default.displayName(atPath: $0.path), $0.path) }
    }

    /// The shortcuts that open something new: ⌘T, ⌘N and ⇧⌘N, in Firefox's order (new tab,
    /// new window, new private window), under the names the program gives them.
    static let taskKeys: [(char: String, shift: Bool)] = [("T", false), ("N", false), ("N", true)]

    /// The program's enabled menu commands with those shortcuts. Read off the main thread: a
    /// hung program must not hold the taskbar, so each element gets a short timeout.
    static func tasks(pid: pid_t) -> [Task] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let bar: AXUIElement = attribute(app, kAXMenuBarAttribute) else { return [] }
        var found: [Int: Task] = [:]
        // The first menus after the Apple menu: the program's own and File, where these live.
        for top in (children(bar) ?? []).dropFirst().prefix(3) {
            guard let menu = children(top)?.first else { continue }
            for item in children(menu) ?? [] {
                guard let ch: String = attribute(item, kAXMenuItemCmdCharAttribute),
                      let mods: Int = attribute(item, kAXMenuItemCmdModifiersAttribute),
                      (attribute(item, kAXEnabledAttribute) as Bool?) == true,
                      let title: String = attribute(item, kAXTitleAttribute), !title.isEmpty else { continue }
                // 0 is ⌘ alone, 1 adds ⇧ (kAXMenuItemModifierShift); anything else is another command.
                guard mods == 0 || mods == 1,
                      let rank = taskKeys.firstIndex(where: { $0.char == ch.uppercased() && $0.shift == (mods == 1) }),
                      found[rank] == nil else { continue }
                found[rank] = Task(title: title, item: item)
            }
        }
        return found.keys.sorted().compactMap { found[$0] }
    }

    private static func attribute<T>(_ e: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success, let v else { return nil }
        if T.self == AXUIElement.self { return CFGetTypeID(v) == AXUIElementGetTypeID() ? (v as! T) : nil }
        return v as? T
    }
    private static func children(_ e: AXUIElement) -> [AXUIElement]? { attribute(e, kAXChildrenAttribute) }

    // MARK: - Rows

    /// The list as Windows 7 laid it out: each group under its heading, a line, then the foot.
    static func rows(frequent: [Row], tasks: [Row], app: Row, pin: Row?, close: Row?) -> [Row] {
        var out: [Row] = []
        for (title, group) in [("Recent", frequent), ("Tasks", tasks)] where !group.isEmpty {
            if !out.isEmpty { out.append(Row(kind: .gap)) }
            out.append(Row(kind: .header, title: title))
            out += group
        }
        if !out.isEmpty { out.append(Row(kind: .separator)) }
        out.append(app)
        if let pin { out.append(pin) }
        if let close { out.append(close) }
        return out
    }

    static func height(_ kind: Row.Kind) -> CGFloat {
        switch kind {
        case .header, .item: return 27
        case .gap: return 10
        case .separator: return 14
        }
    }
}

/// The jump list's window: a light Aero box above the button, its foot at the bar's top.
final class JumpListPanel {
    static let shared = JumpListPanel()
    private var panel: NSPanel?
    private var monitors: [Any] = []
    private(set) var owner: String?
    var isVisible: Bool { panel?.isVisible == true }
    var onHide: (() -> Void)?

    func show(_ rows: [JumpList.Row], owner: String, anchor: NSRect, barTop: CGFloat, fromKeyboard: Bool) {
        hide()
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) ?? NSScreen.main else { return }
        let view = JumpListView(rows: rows)
        view.onChoose = { [weak self] action in self?.hide(); action() }
        let size = view.frame.size
        var x = anchor.minX - 2
        x = min(max(x, screen.frame.minX), screen.frame.maxX - size.width)
        let p = NSPanel(contentRect: NSRect(x: x, y: barTop, width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: 26)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.contentView = view
        p.setAccessibilityRole(.menu)
        #if DEBUG
        if NSClassFromString("XCTestCase") != nil { p.alphaValue = 0 }   // tests leave the user's screen alone
        #endif
        p.orderFrontRegardless()
        panel = p
        self.owner = owner
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.hide() }) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            if e.window !== self?.panel { self?.hide() }
            return e
        }) {
            monitors.append(l)
        }
        MenuKeyboard.attach("jumpList", highlightFirst: fromKeyboard, levels: { [weak view] in view.map { [$0] } ?? [] },
                            close: { [weak self] _ in self?.hide() })
    }

    func hide() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        MenuKeyboard.detach("jumpList")
        let was = panel?.isVisible == true
        panel?.orderOut(nil); panel = nil
        owner = nil
        if was { onHide?() }
    }
}

/// The rows on Windows 7's light jump list, measured: a dark (53,76,92) edge, a light line, 4 of
/// glass, a (173,185,196) line and the (240,243,248) list; headings bold in (70,91,112) with a
/// line after them, rows 27 apart with the 16 icon 8 in and the text 33 in.
final class JumpListView: NSView, KeyMenuLevel {
    private let rows: [JumpList.Row]
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    var onChoose: ((@escaping () -> Void) -> Void)?
    static let frameInset: CGFloat = 7
    private let font = NSFont(name: "Segoe UI", size: 12) ?? .systemFont(ofSize: 12)
    private let bold = NSFont(name: "Segoe UI Bold", size: 12) ?? .boldSystemFont(ofSize: 12)

    init(rows: [JumpList.Row]) {
        self.rows = rows
        let f = font
        let text = rows.filter { $0.kind == .item }.map { ($0.title as NSString).size(withAttributes: [.font: f]).width }.max() ?? 0
        let width = 2 * Self.frameInset + max(290, 33 + text + 24)
        let height = 2 * Self.frameInset + rows.map { JumpList.height($0.kind) }.reduce(0, +)
        super.init(frame: NSRect(x: 0, y: 0, width: width.rounded(.up), height: height))
        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var list: NSRect { bounds.insetBy(dx: Self.frameInset, dy: Self.frameInset) }

    private func rect(_ i: Int) -> NSRect {
        let above = rows[..<i].map { JumpList.height($0.kind) }.reduce(0, +)
        let h = JumpList.height(rows[i].kind)
        return NSRect(x: list.minX, y: list.maxY - above - h, width: list.width, height: h)
    }

    private func row(at p: NSPoint) -> Int? {
        rows.indices.first { rows[$0].kind == .item && rows[$0].action != nil && rect($0).contains(p) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hovered = row(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if let i = row(at: convert(event.locationInWindow, from: nil)) { activateKeyRow(i) }
    }

    // KeyMenuLevel: the arrows, Return and Escape through MenuKeyboard.
    var keyRows: [KeyMenuRow] { rows.map { KeyMenuRow(label: $0.title, selectable: $0.kind == .item && $0.action != nil) } }
    var keyHighlight: Int? { hovered }
    func setKeyHighlight(_ i: Int) { hovered = i }
    func activateKeyRow(_ i: Int) { if let a = rows[i].action { onChoose?(a) } }

    override func accessibilityChildren() -> [Any]? {
        rows.indices.filter { rows[$0].kind == .item }.map { i in
            let e = NSAccessibilityElement()
            e.setAccessibilityRole(.menuItem)
            e.setAccessibilityLabel(rows[i].title)
            e.setAccessibilityFrameInParentSpace(rect(i))
            e.setAccessibilityParent(self)
            return e
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }
        let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        c(137, 200, 219, 0.88).setFill(); outer.fill()
        c(172, 186, 192).setStroke()
        let light = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 3, yRadius: 3)
        light.lineWidth = 1; light.stroke()
        c(53, 76, 92).setStroke(); outer.lineWidth = 1; outer.stroke()
        let listEdge = bounds.insetBy(dx: Self.frameInset - 1, dy: Self.frameInset - 1)
        c(173, 185, 196).setFill(); listEdge.fill()
        c(240, 243, 248).setFill(); list.fill()

        for (i, r) in rows.enumerated() {
            let box = rect(i)
            switch r.kind {
            case .gap: break
            case .separator:
                c(202, 211, 220).setFill()
                NSRect(x: box.minX + 2, y: box.maxY - 11, width: box.width - 4, height: 1).fill()
            case .header:
                let attrs: [NSAttributedString.Key: Any] = [.font: bold, .foregroundColor: c(70, 91, 112)]
                let w = (r.title as NSString).size(withAttributes: attrs).width
                (r.title as NSString).draw(at: NSPoint(x: box.minX + 7, y: box.midY - 8), withAttributes: attrs)
                c(197, 204, 211).setFill()
                NSRect(x: box.minX + 7 + w + 8, y: box.midY - 1, width: max(0, box.maxX - 8 - (box.minX + 15 + w)), height: 1).fill()
            case .item:
                if i == hovered {
                    let hl = NSBezierPath(roundedRect: box.insetBy(dx: 2.5, dy: 1.5), xRadius: 3, yRadius: 3)
                    NSGradient(starting: c(220, 235, 252), ending: c(242, 248, 255))?.draw(in: hl, angle: 90)
                    c(125, 162, 206).setStroke(); hl.lineWidth = 1; hl.stroke()
                }
                let iconRect = NSRect(x: box.minX + 8, y: box.midY - 8, width: 16, height: 16)
                if let icon = r.icon {
                    icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: r.action == nil ? 0.5 : 1)
                } else if let g = r.glyph {
                    drawGlyph(g, in: iconRect)
                }
                let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
                let color = r.action == nil ? c(140, 150, 160) : c(23, 35, 50)
                (r.title as NSString).draw(in: NSRect(x: box.minX + 33, y: box.midY - 8, width: box.width - 41, height: 17),
                                           withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: para])
            }
        }
    }

    /// The grey › of a task and the × of Close window, drawn small in the icon's place.
    private func drawGlyph(_ g: Character, in r: NSRect) {
        let p = NSBezierPath()
        let m = NSPoint(x: r.midX, y: r.midY - 2)
        if g == "×" {
            p.move(to: NSPoint(x: m.x - 3, y: m.y - 3)); p.line(to: NSPoint(x: m.x + 3, y: m.y + 3))
            p.move(to: NSPoint(x: m.x - 3, y: m.y + 3)); p.line(to: NSPoint(x: m.x + 3, y: m.y - 3))
        } else {
            p.move(to: NSPoint(x: m.x - 1, y: m.y + 3)); p.line(to: NSPoint(x: m.x + 2, y: m.y)); p.line(to: NSPoint(x: m.x - 1, y: m.y - 3))
        }
        p.lineWidth = 1.3
        NSColor(srgbRed: 0.42, green: 0.47, blue: 0.53, alpha: 1).setStroke(); p.stroke()
    }
}
