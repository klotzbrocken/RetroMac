import AppKit

/// Windows XP · BeOS' Start menu (Lastenheft 83, §5.1): XP's two columns in a grey BeOS frame,
/// the user's name on a yellow tab at the top left, the two ways out as buttons at the foot. How
/// rows are chosen, dragged, opened and read out is `XPAquaStartMenuView`'s.
final class XPBeOSStartMenuView: XPAquaStartMenuView {
    static let head: CGFloat = 37, foot: CGFloat = 49, big: CGFloat = 42, small: CGFloat = 26, line: CGFloat = 9, all: CGFloat = 44

    private var leftWidth: CGFloat = 172, rightWidth: CGFloat = 189
    /// The two columns as one field; on a low screen it scrolls between the head and the foot.
    private(set) var field = NSRect.zero
    private var ruleRects: [NSRect] = []
    private var fullHeight: CGFloat = 0
    private(set) var offset: CGFloat = 0
    private var foldable: CGFloat { max(0, fullHeight - field.height) }

    override func layOut() {
        rects = []; ruleRects = []
        func wide(_ items: [StartMenuPanel.MenuItem], bold: Bool) -> CGFloat {
            items.map { ceil(($0.title as NSString).size(withAttributes: [.font: BeLook.font(14, bold: bold)]).width) }.max() ?? 0
        }
        leftWidth = min(260, max(172, 11 + 32 + 12 + wide(data.leftItems, bold: true) + 12))
        rightWidth = min(260, max(189, 34 + wide(data.rightItems, bold: true) + 24))
        func tall(_ items: [StartMenuPanel.MenuItem], _ row: CGFloat) -> CGFloat { items.reduce(6) { $0 + ($1.isSeparator ? Self.line : row) } }
        let left = tall(data.leftItems, Self.big) + Self.line + Self.all, right = tall(data.rightItems, Self.small) + 4
        fullHeight = max(left, right)
        let shown = min(fullHeight, max(80, maxHeight - Self.head - Self.foot))
        field = NSRect(x: 4, y: Self.head, width: leftWidth + rightWidth, height: shown)
        offset = min(max(0, offset), foldable)

        func run(_ items: [StartMenuPanel.MenuItem], x: CGFloat, width: CGFloat, tall: CGFloat, _ row: (Int) -> Row) {
            var y = field.minY + 3 - offset
            for (i, it) in items.enumerated() {
                let h = it.isSeparator ? Self.line : tall
                if it.isSeparator { ruleRects.append(NSRect(x: x + 5, y: y + 4, width: width - 10, height: 2)) }
                else { rects.append((row(i), NSRect(x: x, y: y, width: width, height: h))) }
                y += h
            }
        }
        run(data.leftItems, x: field.minX + 1, width: leftWidth - 1, tall: Self.big) { .left($0) }
        let end = field.minY + fullHeight - offset
        ruleRects.append(NSRect(x: field.minX + 1, y: end - Self.all - 4, width: leftWidth - 1, height: 2))
        rects.append((.allPrograms, NSRect(x: field.minX + 1, y: end - Self.all, width: leftWidth - 1, height: Self.all - 1)))
        run(data.rightItems, x: field.minX + leftWidth + 2, width: rightWidth - 4, tall: Self.small) { .right($0) }

        let w = field.maxX + 5, y = field.maxY + 9
        rects.append((.logOut, NSRect(x: w - 13 - 173 - 5 - 112, y: y, width: 112, height: 32)))
        rects.append((.shutDown, NSRect(x: w - 13 - 173, y: y, width: 173, height: 32)))
        setFrameSize(NSSize(width: w, height: field.maxY + Self.foot))
    }

    override func title(_ row: Row) -> String {
        switch row {
        case .logOut: return "Log Off"
        case .shutDown: return "Turn Off Computer"
        default: return super.title(row)
        }
    }
    private var userName: String { data.userName.isEmpty ? NSUserName() : data.userName }

    // MARK: Scrolling between head and foot

    private func isFoot(_ r: Row) -> Bool { r == .logOut || r == .shutDown }
    override func row(at p: NSPoint) -> Row? {
        rects.first { $0.rect.contains(p) && (isFoot($0.row) || field.contains(p)) }?.row
    }
    private func scroll(to y: CGFloat) {
        let y = min(max(0, y), foldable)
        guard y != offset else { return }
        offset = y; dismissSubmenu(); layOut(); needsDisplay = true
    }
    override func scrollWheel(with event: NSEvent) { scroll(to: offset - event.scrollingDeltaY) }
    override func reveal(_ row: Row) {
        guard !isFoot(row) else { return }
        let r = rect(of: row)
        if r.minY < field.minY + 3 { scroll(to: offset - (field.minY + 3 - r.minY)) } else if r.maxY > field.maxY - 2 { scroll(to: offset + r.maxY - field.maxY + 2) }
    }

    // MARK: Drawing

    override func font(_ row: Row) -> NSFont {
        switch row {
        case .left, .allPrograms: return BeLook.font(14, bold: true)
        case .right: return BeLook.font(14, bold: selected == row)
        case .logOut, .shutDown: return BeLook.font(14)
        }
    }
    override func textRect(_ row: Row, _ r: NSRect) -> NSRect {
        let x: CGFloat, end: CGFloat = submenu(row) == nil ? 6 : 22
        switch row {
        case .left: x = 55
        case .allPrograms: x = 21
        case .right: x = 34
        case .logOut, .shutDown: x = 34
        }
        return NSRect(x: r.minX + x, y: r.minY, width: r.width - x - end, height: r.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        BeLook.drawFrame(bounds, flipped: true)
        let tab = NSRect(x: 0, y: 0, width: leftWidth - 8, height: Self.head)
        BeLook.drawTab(tab, active: true, flipped: true)
        BeLook.line.setFill(); NSRect(x: tab.minX, y: tab.maxY - 1, width: tab.width, height: 1).fill()
        draw(ThemeManager.shared.activeTheme?.iconResource("users.png").flatMap { XPAqua.icon(contentsOf: $0) }, in: NSRect(x: 7, y: 4, width: 28, height: 28))
        BeLook.text(userName, in: NSRect(x: 41, y: 0, width: tab.width - 47, height: Self.head), font: BeLook.font(16, bold: true))

        NSGraphicsContext.saveGraphicsState()
        field.clip()
        NSColor.white.setFill(); NSRect(x: field.minX, y: field.minY, width: leftWidth, height: field.height).fill()
        for r in ruleRects { BeLook.rule(r, flipped: true) }
        for (row, r) in rects where !isFoot(row) { drawRow(row, r) }
        NSGraphicsContext.restoreGraphicsState()
        BeLook.edge(field, topLeft: BeLook.line, bottomRight: BeLook.line, flipped: true)
        BeLook.shade.setFill(); NSRect(x: field.minX + leftWidth, y: field.minY + 1, width: 1, height: field.height - 2).fill()

        for (row, r) in rects where isFoot(row) {
            BeLook.box(r, fill: selected == row ? .white : BeLook.face, flipped: true)
            draw(row == .logOut ? data.logOffIcon : data.shutDownIcon, in: NSRect(x: r.minX + 9, y: r.midY - 9, width: 18, height: 18))
            BeLook.text(title(row), in: textRect(row, r), font: font(row))
        }
    }

    private func drawRow(_ row: Row, _ r: NSRect) {
        let it = item(row), on = selected == row && (it?.isEnabled ?? true)
        if on { BeLook.selection.setFill(); r.insetBy(dx: 2, dy: row == .allPrograms ? 2 : 0).fill() }
        let color: NSColor = on ? .white : it?.isEnabled == false ? .fromHex("#888888") : BeLook.ink
        if case .right = row { draw(it?.icon, in: NSRect(x: r.minX + 8, y: r.midY - 9, width: 18, height: 18)) }
        else { draw(it?.icon, in: NSRect(x: r.minX + 10, y: r.midY - 16, width: 32, height: 32)) }
        BeLook.text(title(row), in: textRect(row, r), font: font(row), color: color)
        if submenu(row) != nil { XPAqua.drawArrow(at: NSPoint(x: r.maxX - 14, y: r.midY), color: color, size: 10) }
    }

    private func draw(_ image: NSImage?, in r: NSRect) {
        image?.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }
}
