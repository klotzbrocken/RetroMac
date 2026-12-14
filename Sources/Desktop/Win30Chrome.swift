import AppKit

/// Windows 3.0's look (Lastenheft 65): the Program Manager machinery of Windows 3.1 drawn after
/// the 3.0 templates, measured in their reference pixels (640 × 480 as the ruler) and scaled by
/// `u` points per reference pixel, every edge snapped to the display's pixels.
enum Win30 {
    static let themeID = "com.retromac.microsoft.windows30"
    static var isActive: Bool { ThemeManager.shared.activeTheme?.config.id == themeID }

    /// Points per reference pixel for a usable area of `size` (section 3): 2 from 1800 × 1000,
    /// 1.5 from 1152 × 720, else 1.25.
    static func unit(for size: NSSize) -> CGFloat {
        size.width >= 1800 && size.height >= 1000 ? 2 : size.width >= 1152 && size.height >= 720 ? 1.5 : 1.25
    }
    /// The unit the Program Manager was laid out with, the icon slider applied once.
    static var u: CGFloat = 1.5
    /// A 3.0 dialog (Task List, Run) holds the focus: the Program Manager's titles go white and
    /// its chosen label plain, as the templates show.
    static var dialogOpen = false { didSet { if dialogOpen != oldValue { onDialogChange?() } } }
    static var onDialogChange: (() -> Void)?

    static let navy = NSColor(red: 0, green: 0, blue: 128 / 255, alpha: 1)
    static let teal = NSColor(red: 0, green: 128 / 255, blue: 128 / 255, alpha: 1)
    static let gray = NSColor(white: 128 / 255, alpha: 1)
    static let face = NSColor(white: 192 / 255, alpha: 1)
    static let yellow = NSColor(red: 1, green: 1, blue: 0, alpha: 1)

    // MARK: - Fonts (VGASYS and Helv are bitmap faces; Arial stands in, sized to their widths)

    static func systemFont(_ u: CGFloat = u) -> NSFont { NSFont(name: "Arial-BoldMT", size: 13.5 * u) ?? .boldSystemFont(ofSize: 13.5 * u) }
    static func labelFont(_ u: CGFloat = u) -> NSFont { NSFont(name: "ArialMT", size: 10.75 * u) ?? .systemFont(ofSize: 10.75 * u) }

    // MARK: - Patterns

    /// A tile of `n` × `n` reference pixels, each a whole number of device pixels.
    struct Tile { let image: CGImage; let size: CGFloat }
    private static func tile(_ n: Int, scale s: CGFloat, u: CGFloat, _ paint: (Int, Int) -> (UInt8, UInt8, UInt8)) -> Tile {
        let cell = max(1, Int((u * s).rounded()))
        let px = n * cell
        var bytes = [UInt8](repeating: 255, count: px * px * 4)
        for y in 0..<px { for x in 0..<px {
            let (r, g, b) = paint(x / cell, y / cell), i = (y * px + x) * 4
            bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b
        } }
        let ctx = CGContext(data: &bytes, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return Tile(image: ctx.makeImage()!, size: CGFloat(px) / s)
    }
    private static var cache: [String: Tile] = [:]
    /// The active title's 1 × 1 checkerboard of navy and teal.
    static func titlePattern(scale s: CGFloat, u: CGFloat = u) -> Tile {
        let k = "t\(s)\(u)"
        if let c = cache[k] { return c }
        let c = tile(2, scale: s, u: u) { x, y in (x + y) % 2 == 0 ? (0, 0, 128) : (0, 128, 128) }
        cache[k] = c; return c
    }
    /// The Program and File Manager's work area: white with yellow dots in an 8 × 8 tile.
    static func workspacePattern(scale s: CGFloat, u: CGFloat = u) -> Tile {
        let k = "w\(s)\(u)"
        if let c = cache[k] { return c }
        let dots: [Int: [Int]] = [0: [0, 4], 2: [2], 4: [0, 4], 6: [6]]
        let c = tile(8, scale: s, u: u) { x, y in dots[y]?.contains(x) == true ? (255, 255, 0) : (255, 255, 255) }
        cache[k] = c; return c
    }

    /// Fills `r` with a tile laid from `origin` (view coordinates), so the pattern stays put.
    static func fill(_ r: NSRect, with t: Tile, phase origin: NSPoint, in view: NSView) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.interpolationQuality = .none
        ctx.draw(t.image, in: CGRect(x: origin.x, y: origin.y, width: t.size, height: t.size), byTiling: true)
        ctx.restoreGState()
    }

    // MARK: - Reference grid

    /// Reference rectangles, measured from a frame's top-left, in a non-flipped view's points.
    struct Grid {
        let b: NSRect, u: CGFloat, s: CGFloat
        init(_ b: NSRect, u: CGFloat = Win30.u, scale: CGFloat) { self.b = b; self.u = u; self.s = scale }
        var w: CGFloat { b.width / u }
        var h: CGFloat { b.height / u }
        private func snap(_ v: CGFloat) -> CGFloat { (v * s).rounded() / s }
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            let x0 = snap(b.minX + x * u), x1 = snap(b.minX + (x + w) * u)
            let y0 = snap(b.maxY - (y + h) * u), y1 = snap(b.maxY - y * u)
            return NSRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        func fill(_ c: NSColor, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { c.setFill(); r(x, y, w, h).fill() }
    }

    /// Where the parts of a drawn window are, for clicks.
    struct Parts { var systemBox, minimize, maximize, title: NSRect; var menu: [(String, NSRect)]; var client: NSRect }

    /// A 3.0 window as the templates show it: a black line, two of grey and a black line round
    /// it with marks at the corners, the title (navy and teal checkered when active, white when
    /// not) between the system box and the two arrow buttons, an optional white menu bar, all
    /// parted by black lines. Returns the parts; `client` is left to the caller.
    @discardableResult
    static func drawWindow(in b: NSRect, view: NSView, title: String, active: Bool, menu: [String]? = nil,
                           largeSystemBox: Bool, maximized: Bool) -> Parts {
        let s = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let g = Grid(b, scale: s), W = g.w, H = g.h
        g.fill(.black, 0, 0, W, H)
        g.fill(gray, 1, 1, W - 2, H - 2)
        g.fill(.black, 3, 3, W - 6, H - 6)
        for x in [22, W - 23] { g.fill(.black, x, 1, 1, 2); g.fill(.black, x, H - 3, 1, 2) }   // corner marks
        for y in [22, H - 23] { g.fill(.black, 1, y, 2, 1); g.fill(.black, W - 3, y, 2, 1) }

        // System box: grey, its bar a white bar in black with a grey shadow, shorter in a group.
        g.fill(face, 4, 4, 18, 18)
        let (bx, bw): (CGFloat, CGFloat) = largeSystemBox ? (6, 13) : (10, 7)
        g.fill(.black, bx, 11, bw, 3); g.fill(.white, bx + 1, 12, bw - 2, 1)
        g.fill(gray, bx + bw, 12, 1, 2); g.fill(gray, bx + 1, 14, bw, 1)

        let titleRect = g.r(23, 4, W - 65, 18)
        if active { fill(titleRect, with: titlePattern(scale: s), phase: b.origin, in: view) }
        else { NSColor.white.setFill(); titleRect.fill() }
        let font = systemFont(g.u)
        let t = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: active ? NSColor.white : .black])
        // The system font's baseline sits under row 17 of the title, row 35 of the menu.
        NSGraphicsContext.saveGraphicsState(); titleRect.clip()
        t.draw(at: NSPoint(x: max(titleRect.minX, (titleRect.midX - t.size().width / 2).rounded()), y: g.r(0, 18, 1, 0).minY + font.descender))
        NSGraphicsContext.restoreGraphicsState()

        let minX = W - 41, maxX = W - 22
        for (x, up) in [(minX, false), (maxX, true)] {
            g.fill(gray, x, 4, 18, 18)
            g.fill(.white, x, 4, 17, 1); g.fill(.white, x, 4, 1, 17)
            g.fill(face, x + 1, 5, 15, 15)
            if up && maximized {   // Restore: up over down
                for i in 0..<4 { let k = CGFloat(i); g.fill(.black, x + 8 - k, 5 + k, 1 + 2 * k, 1) }
                for i in 0..<4 { let k = CGFloat(i); g.fill(.black, x + 5 + k, 12 + k, 7 - 2 * k, 1) }
            } else {
                for i in 0..<4 { let k = CGFloat(i)
                    if up { g.fill(.black, x + 8 - k, 10 + k, 1 + 2 * k, 1) } else { g.fill(.black, x + 5 + k, 11 + k, 7 - 2 * k, 1) } }
            }
        }
        g.fill(.black, 22, 4, 1, 18); g.fill(.black, W - 42, 4, 1, 18); g.fill(.black, W - 23, 4, 1, 18)
        g.fill(.black, 4, 22, W - 8, 1)

        var items: [(String, NSRect)] = []
        var top: CGFloat = 23
        if let menu {
            g.fill(.white, 4, 23, W - 8, 18)
            g.fill(.black, 4, 41, W - 8, 1)
            var x: CGFloat = 13
            for label in menu {
                let a = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: NSColor.black])
                let tw = a.size().width / g.u
                let r = g.r(x - 9, 23, tw + 18, 18)
                a.draw(at: NSPoint(x: g.r(x, 0, 1, 1).minX, y: g.r(0, 36, 1, 0).minY + font.descender))
                g.fill(.black, x, 37, (NSAttributedString(string: String(label.prefix(1)), attributes: [.font: font]).size().width / g.u).rounded(), 1)
                items.append((label, r))
                x += tw + 18
            }
            top = 42
        }
        return Parts(systemBox: g.r(4, 4, 18, 18), minimize: g.r(minX, 4, 18, 18), maximize: g.r(maxX, 4, 18, 18),
                     title: g.r(4, 4, W - 8, 18), menu: items, client: g.r(4, top, W - 8, H - top - 4))
    }

    /// A program or group label: Helv in black, or white on the title's checkerboard when chosen.
    static func drawLabel(_ text: String, in r: NSRect, selected: Bool, dimmed: Bool = false, view: NSView) {
        let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byWordWrapping
        let a = NSAttributedString(string: text, attributes: [.font: labelFont(), .paragraphStyle: para,
                                                              .foregroundColor: selected ? NSColor.white : dimmed ? gray : .black])
        let tb = a.boundingRect(with: NSSize(width: r.width, height: r.height), options: [.usesLineFragmentOrigin])
        let flipped = view.isFlipped
        if selected {
            let w = min(r.width, tb.width + 4 * u), h = min(r.height, tb.height + 2 * u)
            let box = NSRect(x: r.midX - w / 2, y: flipped ? r.minY : r.maxY - h, width: w, height: h).integral
            fill(box, with: titlePattern(scale: view.window?.backingScaleFactor ?? 2), phase: box.origin, in: view)
        }
        let textRect = NSRect(x: r.minX, y: flipped ? r.minY + u : r.maxY - u - tb.height, width: r.width, height: tb.height)
        a.draw(with: textRect, options: [.usesLineFragmentOrigin])
    }
}
