import AppKit

/// Visual style for a retro dropdown menu.
enum RetroMenuStyle {
    case win31   // white background, black 1px border, navy selection bar
    case sgi     // IRIX 6.5: 4Dwm bevel, Helvetica oblique, a sunken bar under the pointer
}

/// A single entry in a retro dropdown menu.
/// Use "&" in the title to mark the underlined mnemonic (e.g. "Mi&nimize").
struct Win31MenuItem {
    var title: String
    var accelerator: String?
    var enabled: Bool
    var isSeparator: Bool
    var submenu: [Win31MenuItem]?
    var action: (() -> Void)?
    /// A ticked option (Program Manager's Auto Arrange, Minimize on Use).
    var checked = false

    init(_ title: String, accelerator: String? = nil, enabled: Bool = true,
         submenu: [Win31MenuItem]? = nil, action: (() -> Void)? = nil) {
        self.title = title; self.accelerator = accelerator; self.enabled = enabled
        self.isSeparator = false; self.submenu = submenu; self.action = action
    }
    private init(sep: Bool) {
        self.title = ""; self.accelerator = nil; self.enabled = false
        self.isSeparator = true; self.submenu = nil; self.action = nil
    }
    static var separator: Win31MenuItem { Win31MenuItem(sep: true) }
}

/// Presents a pixel-accurate retro dropdown as a full-screen overlay inside the host panel.
enum Win31Menu {
    /// `topLeft` is the menu's top-left corner in `host` coordinates (non-flipped, y up).
    @discardableResult
    static func present(items: [Win31MenuItem], topLeft: NSPoint, in host: NSView,
                        style: RetroMenuStyle = .win31, header: String? = nil) -> Win31MenuOverlay {
        host.subviews.compactMap { $0 as? Win31MenuOverlay }.forEach { $0.dismiss() }
        let overlay = Win31MenuOverlay(items: items, topLeft: topLeft, hostBounds: host.bounds,
                                       style: style, header: header)
        overlay.autoresizingMask = [.width, .height]
        host.addSubview(overlay)
        overlay.window?.acceptsMouseMovedEvents = true
        overlay.activate()
        current = overlay
        MenuKeyboard.attach("win31", levels: { current.map { [$0] } ?? [] }, close: { _ in current?.dismiss() })
        return overlay
    }

    /// The menu open now, the one the keys go to.
    fileprivate(set) static weak var current: Win31MenuOverlay?
}

final class Win31MenuOverlay: NSView {
    private let items: [Win31MenuItem]
    private let style: RetroMenuStyle
    private let header: String?
    private let topLeft: NSPoint
    private var menuRect: NSRect = .zero
    private var hovered: Int? = nil

    /// IRIX's rows are 27 pt apart, measured off the Find flyout of Lastenheft 34's template.
    private var itemH: CGFloat { style == .sgi ? 27 : 24 }
    private let sepH: CGFloat = 7
    private let headerH: CGFloat = 22
    private var padL: CGFloat { style == .sgi ? 14 : 24 }
    private var padR: CGFloat { style == .sgi ? 40 : 18 }
    /// Above the first row and below the last: the bevel and its gap.
    private var padTop: CGFloat { style == .sgi ? 4 : 2 }

    /// However the menu goes (a choice, a click outside, a submenu taking its place).
    var onDismiss: (() -> Void)?
    private let accelGap: CGFloat = 28
    private let font: NSFont

    init(items: [Win31MenuItem], topLeft: NSPoint, hostBounds: NSRect,
         style: RetroMenuStyle, header: String?) {
        self.items = items; self.style = style; self.header = header; self.topLeft = topLeft
        if style == .sgi {
            self.font = SGIChrome.font(15)
        } else {
            self.font = Win31Chrome.font(size: 14, bold: false)   // the Program Manager's menu bar
        }
        super.init(frame: hostBounds)
        let size = measure()
        var origin = NSPoint(x: topLeft.x, y: topLeft.y - size.height)
        origin.x = max(2, min(origin.x, hostBounds.maxX - size.width - 2))
        origin.y = max(2, origin.y)
        menuRect = NSRect(origin: origin, size: size)
        // VoiceOver: the overlay is the menu itself (it has no window of its own).
        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
        setAccessibilityLabel(header ?? "Menu")
    }
    required init?(coder: NSCoder) { fatalError() }

    /// VoiceOver gets each row (separators and the header left out) as a menu item, from the
    /// same `rows()` the mouse hit-tests; pressing one chooses it, opening its submenu if it has one.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityChildren() -> [Any]? {
        axParts = rows().filter { $0.index >= 0 && !items[$0.index].isSeparator }.map { row in
            let item = AccessibleHotspot.make(in: self, label: displayTitle(items[row.index].title), rect: row.rect, role: .menuItem) { [weak self] in
                self?.choose(row.index)
            }
            item.setAccessibilityEnabled(items[row.index].enabled)
            return item
        }
        return axParts
    }

    private var trackingAreaRef: NSTrackingArea?
    func activate() {
        let ta = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(ta); trackingAreaRef = ta
    }
    func dismiss() { window?.acceptsMouseMovedEvents = false; removeFromSuperview() }

    /// However it goes (a choice, a click outside, its window closing), it lets go of the keys.
    override func viewWillMove(toSuperview newSuperview: NSView?) {
        super.viewWillMove(toSuperview: newSuperview)
        if newSuperview == nil, Win31Menu.current === self {
            Win31Menu.current = nil
            MenuKeyboard.detach("win31")
        }
        if newSuperview == nil { onDismiss?(); onDismiss = nil }
    }

    /// Left in a submenu: the menu it came from, with its row highlighted again (a submenu
    /// takes its parent's place here).
    fileprivate var back: (() -> Void)?

    // MARK: Layout

    private func measure() -> NSSize {
        var maxText: CGFloat = 0, maxAccel: CGFloat = 0
        var h: CGFloat = padTop * 2 - (style == .sgi ? 1 : 0)
        if header != nil { h += headerH }
        for it in items {
            if it.isSeparator { h += sepH; continue }
            h += itemH
            let tw = (displayTitle(it.title) as NSString).size(withAttributes: [.font: font]).width
            maxText = max(maxText, tw)
            if let a = it.accelerator { maxAccel = max(maxAccel, (a as NSString).size(withAttributes: [.font: font]).width) }
        }
        if let head = header { maxText = max(maxText, (head as NSString).size(withAttributes: [.font: font]).width) }
        let w = padL + maxText + (maxAccel > 0 ? accelGap + maxAccel : 0) + padR
        return NSSize(width: ceil(max(w, style == .sgi ? 196 : 130)), height: ceil(h))
    }

    /// Returns item row rects (index -1 = header).
    private func rows() -> [(rect: NSRect, index: Int)] {
        var result: [(NSRect, Int)] = []
        var y = menuRect.maxY - padTop
        if header != nil {
            y -= headerH
            result.append((NSRect(x: menuRect.minX + 2, y: y, width: menuRect.width - 4, height: headerH), -1))
        }
        for (i, it) in items.enumerated() {
            let hgt = it.isSeparator ? sepH : itemH
            y -= hgt
            result.append((NSRect(x: menuRect.minX + 2, y: y, width: menuRect.width - 4, height: hgt), i))
        }
        return result
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        // A breath of colour over the host, so a click beside the menu lands here (and closes it)
        // in a window whose clear parts let clicks through (the Program Manager's).
        NSColor(white: 0, alpha: 0.01).setFill(); dirtyRect.fill()
        if style == .sgi {
            SGIChrome.bevel(menuRect, fill: SGIChrome.face, flipped: false)
        } else {
            NSColor.white.setFill(); menuRect.fill()
            NSColor.black.setStroke()
            let b = NSBezierPath(rect: menuRect.insetBy(dx: 0.5, dy: 0.5)); b.lineWidth = 1; b.stroke()
        }

        for (rect, i) in rows() {
            if i == -1 {   // header
                SGIChrome.bevel(rect, fill: SGIChrome.headFace, flipped: false)   // the Toolchest's title box
                drawTitle(header ?? "", in: rect, color: SGIChrome.text, drawer: false)
                continue
            }
            let it = items[i]
            if it.isSeparator {
                let midY = rect.midY
                (style == .sgi ? SGIChrome.shadow : Win31Chrome.darkGray).setFill()
                NSRect(x: rect.minX + 2, y: midY, width: rect.width - 4, height: 1).fill()
                (style == .sgi ? SGIChrome.light : Win31Chrome.white).setFill()
                NSRect(x: rect.minX + 2, y: midY - 1, width: rect.width - 4, height: 1).fill()
                continue
            }
            let isHi = (hovered == i) && it.enabled
            if isHi, style == .sgi {
                SGIChrome.bevel(NSRect(x: rect.minX + 2, y: rect.minY, width: rect.width - 3, height: rect.height - 1),
                                fill: SGIChrome.menuHi, sunken: true, flipped: false)
            } else if isHi {
                Win31Chrome.activeTitle.setFill()
                rect.fill()
            }
            let color: NSColor = style == .sgi ? (it.enabled ? SGIChrome.text : SGIChrome.disabled)
                : !it.enabled ? Win31Chrome.darkGray : (isHi ? .white : .black)
            // IRIX marks a cascade with the small raised box the Toolchest rows wear.
            let hasDrawer = style == .sgi && it.submenu?.isEmpty == false
            drawTitle(it.title, in: rect, color: color, drawer: hasDrawer)
            if it.checked {
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let mark = "✓" as NSString, sz = mark.size(withAttributes: attrs)
                mark.draw(at: NSPoint(x: rect.minX + 6, y: rect.midY - sz.height / 2), withAttributes: attrs)
            }
            if let a = it.accelerator {
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let s = a as NSString; let sz = s.size(withAttributes: attrs)
                s.draw(at: NSPoint(x: rect.maxX - padR - sz.width + 6, y: rect.midY - sz.height / 2), withAttributes: attrs)
            }
        }
    }

    private func displayTitle(_ raw: String) -> String { raw.replacingOccurrences(of: "&", with: "") }

    private func drawTitle(_ raw: String, in rect: NSRect, color: NSColor, drawer: Bool) {
        let display = displayTitle(raw)
        let attr = NSMutableAttributedString(string: display, attributes: [.font: font, .foregroundColor: color])
        if let amp = raw.firstIndex(of: "&") {
            let off = raw.distance(from: raw.startIndex, to: amp)
            if off < display.count { attr.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: off, length: 1)) }
        }
        let sz = attr.size()
        attr.draw(at: NSPoint(x: rect.minX + padL - 2, y: rect.midY - sz.height / 2))
        if drawer { SGIChrome.cascadeBox(NSRect(x: rect.maxX - 22, y: (rect.midY - 5).rounded(), width: 11, height: 10), flipped: false) }
    }

    // MARK: Interaction

    private func indexAt(_ p: NSPoint) -> Int? {
        for (rect, i) in rows() where i >= 0 && rect.contains(p) { return items[i].isSeparator ? nil : i }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let idx = menuRect.contains(p) ? indexAt(p) : nil
        if idx != hovered { hovered = idx; needsDisplay = true }
    }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    private func choose(_ i: Int) {
        let it = items[i]
        guard it.enabled else { return }
        if let sub = it.submenu, !sub.isEmpty {
            // Open submenu to the right of this row
            let rowRect = rows().first(where: { $0.index == i })?.rect ?? menuRect
            let host = superview
            let tl = NSPoint(x: menuRect.maxX - 4, y: rowRect.maxY)
            let (parentItems, parentTopLeft, parentStyle, parentHeader, parentBack) = (items, topLeft, style, header, back)
            dismiss()
            if let host = host {
                Win31Menu.present(items: sub, topLeft: tl, in: host, style: style).back = { [weak host] in
                    guard let host else { return }
                    let parent = Win31Menu.present(items: parentItems, topLeft: parentTopLeft, in: host, style: parentStyle, header: parentHeader)
                    parent.back = parentBack
                    parent.setKeyHighlight(i)
                }
            }
            return
        }
        let action = it.action
        dismiss()
        action?()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if !menuRect.contains(p) { dismiss(); return }
        if let i = indexAt(p) { choose(i) }
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = indexAt(p), hovered == i { choose(i) }
    }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { dismiss() } }
    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { self }
}

extension Win31MenuOverlay: KeyMenuLevel {
    var keyRows: [KeyMenuRow] {
        items.map { KeyMenuRow(label: displayTitle($0.title), selectable: !$0.isSeparator && $0.enabled, submenu: $0.submenu?.isEmpty == false) }
    }
    var keyHighlight: Int? { hovered }
    func setKeyHighlight(_ i: Int) { hovered = i; needsDisplay = true }
    func activateKeyRow(_ i: Int) {
        let opensSubmenu = items[i].submenu?.isEmpty == false
        choose(i)
        // A submenu takes this menu's place; its first row is lit, and the navigator says it.
        if opensSubmenu, let sub = Win31Menu.current, sub !== self, let first = MenuKeyNavigator.step(sub.keyRows, from: nil, by: 1) {
            sub.setKeyHighlight(first)
        }
    }
    func keyBack() { back?() }
}
