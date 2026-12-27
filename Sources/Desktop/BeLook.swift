import AppKit

/// BeOS R5's materials for the two desktops of *What if* that wear them (Lastenheft 83, §5):
/// Windows XP · BeOS and Mac OS X · BeOS. Only how things look is here; what they do is the
/// host's, asked through `XPBeOS`, `MacBeOS` and the code the hosts already have.
enum BeLook {
    /// XP's or OS X's buttons on the tab?
    enum Host { case xp, mac }
    /// The host while one of the two themes is on.
    static var host: Host? { XPBeOS.isOn ? .xp : MacBeOS.isOn ? .mac : nil }

    static let yellow = NSColor.fromHex("#FFCB00"), yellowLight = NSColor.fromHex("#FFEC9C"), yellowShade = NSColor.fromHex("#C89A00")
    static let pale = NSColor.fromHex("#E8E8E8"), paleShade = NSColor.fromHex("#B8B8B8")
    static let line = NSColor.fromHex("#505050"), face = NSColor.fromHex("#DADADA"), shade = NSColor.fromHex("#989898")
    static let selection = NSColor.fromHex("#656565"), sunken = NSColor.fromHex("#C4C4C4"), ink = NSColor.black

    /// Swiss 721, BeOS' own face, is a Helvetica; the Mac's stands in for it.
    static func font(_ size: CGFloat = 13, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Helvetica-Bold" : "Helvetica", size: size) ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    // MARK: Edges

    /// The four sides of `r`, one point each. `flipped` says where the top is.
    static func edge(_ r: NSRect, topLeft: NSColor, bottomRight: NSColor, flipped: Bool) {
        let top = flipped ? r.minY : r.maxY - 1, foot = flipped ? r.maxY - 1 : r.minY
        bottomRight.setFill()
        NSRect(x: r.minX, y: foot, width: r.width, height: 1).fill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
        topLeft.setFill()
        NSRect(x: r.minX, y: top, width: r.width, height: 1).fill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
    }

    enum Face { case raised, pressed, plain }
    /// A dark outline and one point of light and shade in it; the two change sides when pressed.
    static func box(_ r: NSRect, _ face: Face = .raised, fill: NSColor = face, flipped: Bool) {
        fill.setFill(); r.fill()
        edge(r, topLeft: line, bottomRight: line, flipped: flipped)
        let i = r.insetBy(dx: 1, dy: 1)
        switch face {
        case .raised: edge(i, topLeft: .white, bottomRight: shade, flipped: flipped)
        case .pressed: edge(i, topLeft: shade, bottomRight: .white, flipped: flipped)
        case .plain: break
        }
    }

    /// A white field let into the grey.
    static func well(_ r: NSRect, fill: NSColor = .white, flipped: Bool) {
        fill.setFill(); r.fill()
        edge(r, topLeft: line, bottomRight: line, flipped: flipped)
    }

    /// Two lines, dark and light, across or down.
    static func rule(_ r: NSRect, vertical: Bool = false, flipped: Bool = false) {
        shade.setFill()
        if vertical {
            NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
            NSColor.white.setFill(); NSRect(x: r.minX + 1, y: r.minY, width: 1, height: r.height).fill()
        } else {
            NSRect(x: r.minX, y: r.minY + (flipped ? 0 : 1), width: r.width, height: 1).fill()
            NSColor.white.setFill(); NSRect(x: r.minX, y: r.minY + (flipped ? 1 : 0), width: r.width, height: 1).fill()
        }
    }

    /// The two-coloured word mark, `h` points from foot to head, its left edge at `x`. Letters
    /// set in the Mac's Helvetica: the mark itself is not shipped. Returns its width.
    @discardableResult static func mark(x: CGFloat, midY: CGFloat, height h: CGFloat, flipped: Bool) -> CGFloat {
        let f = font(h / 0.72, bold: true)
        let b = NSAttributedString(string: "B", attributes: [.font: f, .foregroundColor: NSColor.fromHex("#1D3F9C")])
        let e = NSAttributedString(string: "e", attributes: [.font: f, .foregroundColor: NSColor.fromHex("#D3222A")])
        // `draw(at:)` starts at the line's foot, or its head when flipped; the capital stands on the baseline.
        let y = flipped ? midY + h / 2 - f.ascender : midY - h / 2 + f.descender
        b.draw(at: NSPoint(x: x, y: y)); e.draw(at: NSPoint(x: x + b.size().width - h * 0.06, y: y))
        return b.size().width + e.size().width - h * 0.06
    }

    static func text(_ s: String, in r: NSRect, font f: NSFont, color: NSColor = ink, align: NSTextAlignment = .left, cut: NSLineBreakMode = .byTruncatingTail) {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = cut; p.alignment = align
        // Capitals stand in the middle. The line AppKit sets Helvetica in is taller than the letters
        // say, and a lower box cut the feet of g, p and y.
        let h = NSLayoutManager().defaultLineHeight(for: f), up = NSGraphicsContext.current?.isFlipped == true
        let base = (r.midY + (up ? 1 : -1) * f.capHeight / 2).rounded()
        (s as NSString).draw(in: NSRect(x: r.minX, y: up ? base - f.descender - h : base + f.descender, width: max(0, r.width), height: h),
                             withAttributes: [.font: f, .foregroundColor: color, .paragraphStyle: p])
    }

    // MARK: The window's head

    static let tabHeight: CGFloat = 24, minTab: CGFloat = 120
    /// A button's square and the zone that takes its click; the zones touch and never overlap.
    static let square: CGFloat = 15, pitch: CGFloat = 20
    static let titleFont = font(12.5, bold: true)

    struct Head: Equatable {
        var tab = NSRect.zero, group = NSRect.zero, icon = NSRect.zero, title = NSRect.zero
        var buttons: [ChromeButtonKind: NSRect] = [:]
        /// Too narrow for a tab with air beside it: both parts and the gap are one bar.
        var joined = false
        func zone(_ k: ChromeButtonKind) -> NSRect {
            guard let b = buttons[k] else { return .zero }
            return k == .collapse ? group : NSRect(x: b.midX - BeLook.pitch / 2, y: tab.minY, width: BeLook.pitch, height: tab.height)
        }
        func button(at p: NSPoint) -> ChromeButtonKind? { buttons.keys.first { zone($0).contains(p) } }
        /// What of the head is a window at all; the rest shows, and lets through, what lies behind.
        func holds(_ p: NSPoint) -> Bool { joined || tab.contains(p) || group.contains(p) }
    }

    /// The parts of a head `width` wide. `left` and `right` are the buttons this window has, in
    /// their order; the tab is as wide as they and the title need, 120 at least, and ends 8
    /// before the right group.
    static func head(width: CGFloat, y: CGFloat = 0, title: String, icon: Bool, left: [ChromeButtonKind], right: [ChromeButtonKind]) -> Head {
        var h = Head()
        let pill = right == [.collapse], top = y + ((tabHeight - square) / 2).rounded(.down)
        let groupW: CGFloat = right.isEmpty ? 0 : pill ? 39 : CGFloat(right.count) * pitch + 11
        h.group = NSRect(x: width - groupW, y: y, width: groupW, height: tabHeight)
        for (i, k) in right.enumerated() {
            h.buttons[k] = pill ? NSRect(x: h.group.midX - 10.5, y: y + 8, width: 21, height: 8)
                : NSRect(x: h.group.minX + 5.5 + CGFloat(i) * pitch + (pitch - square) / 2, y: top, width: square, height: square).integralOrigin
        }
        var x: CGFloat = 4
        for k in left { h.buttons[k] = NSRect(x: x, y: top, width: square, height: square); x += pitch }
        if !left.isEmpty { x += 3 }
        if icon { h.icon = NSRect(x: 6 + (left.isEmpty ? 0 : x - 4), y: y + 4, width: 16, height: 16); x = h.icon.maxX }
        x += 6
        let words = ceil((title as NSString).size(withAttributes: [.font: titleFont]).width)
        let most = width - groupW - (right.isEmpty ? 0 : 8)
        let want = max(minTab, x + words + (left.isEmpty ? 34 : 24))
        h.joined = most < max(minTab, x + 30)
        let w = h.joined ? width - groupW : min(want, most)
        h.tab = NSRect(x: 0, y: y, width: max(0, w), height: tabHeight)
        h.title = NSRect(x: x, y: y, width: max(0, w - x - 8), height: tabHeight)
        return h
    }

    /// `filled`: a maximised window, whose gap is part of its frame.
    static func drawHead(_ h: Head, title: String, icon: NSImage?, active: Bool, flipped: Bool, filled: Bool = false,
                         pressed: ChromeButtonKind? = nil, hover: Bool = false, zoomed: Bool = false, host: Host) {
        if filled || h.joined {
            face.setFill()
            let gap = NSRect(x: h.tab.maxX, y: h.tab.minY, width: max(0, h.group.minX - h.tab.maxX), height: h.tab.height)
            gap.fill()
            line.setFill(); NSRect(x: gap.minX, y: flipped ? gap.minY : gap.maxY - 1, width: gap.width, height: 1).fill()
        }
        drawTab(h.tab, active: active, flipped: flipped)
        if h.group.width > 0 { drawTab(h.group, active: false, flipped: flipped, fill: face) }
        if h.icon.width > 0, let icon {
            icon.draw(in: h.icon, from: .zero, operation: .sourceOver, fraction: active ? 1 : 0.6, respectFlipped: true,
                      hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        text(title, in: h.title, font: titleFont, color: active ? ink : .fromHex("#4A4A4A"), cut: .byTruncatingMiddle)
        for (k, r) in h.buttons {
            let gray = host == .xp || k == .collapse
            drawButton(k, in: r, active: active, gray: gray, pressed: pressed == k, sign: host == .xp || hover || pressed == k, zoomed: zoomed, flipped: flipped)
        }
    }

    /// Outline on three sides, light inside at the top left: the window goes on below.
    static func drawTab(_ r: NSRect, active: Bool, flipped: Bool, fill: NSColor? = nil) {
        guard r.width > 1 else { return }
        (fill ?? (active ? yellow : pale)).setFill(); r.fill()
        let top = flipped ? r.minY : r.maxY - 1, second = flipped ? top + 1 : top - 1
        (active && fill == nil ? yellowLight : .white).setFill()
        NSRect(x: r.minX + 1, y: second, width: r.width - 2, height: 1).fill(); NSRect(x: r.minX + 1, y: r.minY, width: 1, height: r.height - 1).fill()
        (active && fill == nil ? yellowShade : paleShade).setFill()
        NSRect(x: r.maxX - 2, y: flipped ? r.minY + 1 : r.minY, width: 1, height: r.height - 1).fill()
        line.setFill()
        NSRect(x: r.minX, y: top, width: r.width, height: 1).fill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
    }

    static func drawButton(_ k: ChromeButtonKind, in r: NSRect, active: Bool, gray: Bool, pressed: Bool, sign: Bool, zoomed: Bool, flipped: Bool) {
        if k == .collapse {
            (pressed ? sunken : .white).setFill(); r.fill(); edge(r, topLeft: line, bottomRight: line, flipped: flipped)
            return
        }
        let fill = gray ? face : active ? yellow : pale
        fill.setFill(); r.fill()
        edge(r, topLeft: line, bottomRight: line, flipped: flipped)
        let light = gray || !active ? NSColor.white : yellowLight, dark = gray ? shade : active ? yellowShade : paleShade
        edge(r.insetBy(dx: 1, dy: 1), topLeft: pressed ? dark : light, bottomRight: pressed ? light : dark, flipped: flipped)
        guard sign else { return }
        let c = r.insetBy(dx: 4, dy: 4)
        NSColor.fromHex(active ? "#1E1E1E" : "#707070").set()
        func up(_ q: NSRect) -> NSRect { flipped ? q : NSRect(x: q.minX, y: r.minY + r.maxY - q.maxY, width: q.width, height: q.height) }
        switch k {
        case .close:
            let p = NSBezierPath(); p.lineWidth = 1.4
            p.move(to: NSPoint(x: c.minX, y: c.minY)); p.line(to: NSPoint(x: c.maxX, y: c.maxY))
            p.move(to: NSPoint(x: c.minX, y: c.maxY)); p.line(to: NSPoint(x: c.maxX, y: c.minY)); p.stroke()
        case .minimize: up(NSRect(x: c.minX, y: c.maxY - 1, width: c.width, height: 1.5)).fill()
        default:
            if zoomed {   // two sheets: back to the size before
                up(NSRect(x: c.minX + 2, y: c.minY - 1, width: 6, height: 6)).frame()
                fill.setFill(); up(NSRect(x: c.minX - 1, y: c.minY + 2, width: 6, height: 6)).fill()
                NSColor.fromHex(active ? "#1E1E1E" : "#707070").set(); up(NSRect(x: c.minX - 1, y: c.minY + 2, width: 6, height: 6)).frame()
            } else { up(NSRect(x: c.minX, y: c.minY, width: c.width, height: c.height)).frame() }
        }
    }

    /// The frame round a window's content: a dark outer line, light and shade inside it.
    static func drawFrame(_ r: NSRect, flipped: Bool) {
        face.setFill(); r.fill()
        edge(r, topLeft: line, bottomRight: line, flipped: flipped)
        edge(r.insetBy(dx: 1, dy: 1), topLeft: .white, bottomRight: shade, flipped: flipped)
    }
}

private extension NSRect {
    var integralOrigin: NSRect { NSRect(x: minX.rounded(.down), y: minY.rounded(.down), width: width, height: height) }
}

/// **Windows XP · BeOS**: XP starts, switches and reports, BeOS R5 draws. It runs on the same
/// machinery as Windows XP · Aqua (`XPAqua`, which asks here for the look), with a chrome key of
/// its own, so that it is never taken for BeOS' Deskbar either.
enum XPBeOS {
    static var isOn: Bool { RetroFrameTheme.key() == "xpbeos" }

    /// XP's names for the pictures the theme has under other names; the rest are `XPAqua.aliases`.
    static let aliases: [String: String] = [
        "xp_mycomputer": "mycomputer", "computer": "mycomputer", "xp_controlpanel": "controlpanel", "settings": "settings",
        "xp_search": "search", "xp_run": "run", "menu-run": "run", "xp_recent": "recent", "xp_printers": "printers",
        "ie": "internet-explorer", "menu-internet": "internet-explorer", "network": "network", "notepadclassic": "notepad",
        "xp_logoff": "logoff", "xp_shutdown": "shutdown", "xp_programs": "applicationsfolder", "sandra": "computer",
    ]

    /// The theme's 16 and 32 pictures for the tray, by the names the XP side asks for.
    static func tray(_ role: String) -> String {
        switch role {
        case "volume-mute", "volume-unknown": return "sound-mute"
        case _ where role.hasPrefix("volume"): return "sound-on"
        case "wifi-0", "wifi-off": return "wifi-down"
        case _ where role.hasPrefix("wifi"): return "wifi-idle"
        case "lan": return "lan-idle"
        case "lan-offline": return "lan-down"
        case "tray-overflow": return "more-blue-closed-normal"
        case "tray-overflow-open": return "more-blue-open-normal"
        default: return role
        }
    }
    /// Eject's and the USB plug's signs aside, the charge has four pictures: from half on, from
    /// 15 percent on, below, and charging.
    static func power(fraction: Double, charging: Bool) -> String {
        charging ? "power-08" : fraction >= 0.5 ? "power-00" : fraction >= 0.15 ? "power-01" : "power-02"
    }

    /// XP's window menu: what the window can do now, Close last.
    static func windowMenu(zoomed: Bool, _ act: @escaping (ChromeButtonKind) -> Void) -> [PlatinumMenuItem] {
        [.action("Restore", dimmed: !zoomed) { act(.restore) }, .action("Minimize") { act(.minimize) },
         .action("Maximize", dimmed: zoomed) { act(.maximize) }, .separator(), .action("Close") { act(.close) }]
    }

    /// The Start field: sunken while its menu is open, lit under the pointer.
    static func drawStart(in r: NSRect, open: Bool, hover: Bool, unit u: CGFloat) {
        let b = NSRect(x: r.minX + 3 * u, y: r.minY + 3 * u, width: r.width - 7 * u, height: r.height - 6 * u)
        BeLook.box(b, open ? .pressed : .raised, fill: open ? BeLook.sunken : hover ? BeLook.pale : BeLook.face, flipped: false)
        let d: CGFloat = open ? u : 0
        let w = BeLook.mark(x: b.minX + 8 * u + d, midY: b.midY - d, height: 13 * u, flipped: false)
        BeLook.text("Start", in: NSRect(x: b.minX + 8 * u + d + w + 7 * u, y: b.minY - d, width: b.width, height: b.height), font: BeLook.font(14 * u, bold: true))
    }

    /// A taskbar button: the window in front pressed in under a yellow edge, the others raised.
    static func drawButton(in r: NSRect, _ face: XPAqua.Face, flipped: Bool) {
        switch face {
        case .active:
            BeLook.box(r, .pressed, fill: .fromHex("#D0D0D0"), flipped: flipped)
            BeLook.yellow.setFill()
            NSRect(x: r.minX + 1, y: flipped ? r.minY + 1 : r.maxY - 4, width: r.width - 2, height: 3).fill()
        case .pressed: BeLook.box(r, .pressed, fill: BeLook.sunken, flipped: flipped)
        case .hover: BeLook.box(r, fill: BeLook.pale, flipped: flipped)
        case .rest, .away: BeLook.box(r, flipped: flipped)
        }
    }
}

/// **Mac OS X · BeOS**: Mac OS X 10.0 decides how it works, BeOS R5 draws. Its chrome is
/// Cheetah's ("macosx"), as Luna's is; what looks different asks `isOn`.
enum MacBeOS {
    static let id = "com.retromac.concept.cheetah-beos"
    static var isOn: Bool { ThemeManager.shared.activeTheme?.config.isMacBeOS == true }

    private static var icons: [String: NSImage] = [:]
    /// One of the theme's pictures with all its sizes, read once.
    static func icon(_ file: String) -> NSImage? {
        guard let t = ThemeManager.shared.activeTheme, t.config.isMacBeOS else { return nil }
        let key = t.stableID + "/" + file
        if let i = icons[key] { return i }
        guard let i = t.iconResource(file).flatMap({ XPAqua.icon(contentsOf: $0) }) else { return nil }
        icons[key] = i
        return i
    }
}

extension FinderItem {
    /// The Be themes' picture of a file: a place's own, a folder's, a document's by its ending. An
    /// app without a picture of its own keeps the Mac's. A package that is a document stays one,
    /// and a folder named like a document stays a folder.
    static func beIcon(_ url: URL) -> NSImage? {
        if let f = MacLuna.iconFile(for: url), let i = MacBeOS.icon(f) { return i }
        if FileOperations.isPlainFolder(url) { return MacBeOS.icon("folder.png") }
        let ext = url.pathExtension.lowercased()
        if ext == "app" { return nil }
        return MacBeOS.icon("doc-\(ext).png") ?? MacBeOS.icon("doc-generic.png")
    }
}
