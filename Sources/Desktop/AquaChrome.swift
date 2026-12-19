import AppKit

/// **Mac OS X 10.0** window chrome, measured pixel for pixel from 10.0.4 screenshots
/// (guidebookgallery.org, the Finder and TextEdit windows).
///
/// The title bar is 23 px: a #CBCBCB top edge, 21 rows of white pinstripes darkening a little
/// toward the bottom, and a #919191 line under them. Its top corners are rounded by 6 px and a
/// #CBCBCB edge runs down either side. The traffic lights are 13 px gems, 22 px apart, the
/// first centred 16 px in from the left edge and 10 px below the top: black at the top of the
/// rim, a white gloss across the top third, the colour deepening under it and glowing back up
/// toward the bottom, and a soft grey drop shadow under each. On the right, 8 px in, the pill:
/// a 22 × 10 px capsule, white with a grey waist and a dark outline. The title is Lucida Grande
/// 13, centred. An inactive window's pinstripes pale and its gems go grey.
///
/// Every part is placed by its row counted from the top edge, so it draws the same in flipped
/// and unflipped views (`flipped` says which).
enum AquaChrome {

    /// Top edge, 21 pinstripe rows, the line under them.
    /// The second number is Mac OS X · Luna's: XP's 31-point caption with square buttons, in the Mac's order.
    private static func of(_ aqua: CGFloat, _ luna: CGFloat) -> CGFloat { MacLuna.isOn ? luna : aqua }
    static var barHeight: CGFloat { of(23, 31) }
    static var cornerRadius: CGFloat { of(6, 9) }
    static var lightDiameter: CGFloat { of(13, 22) }
    static var lightSpacing: CGFloat { of(22, 25) }
    /// From the bar's left edge to the first light's left edge (its centre is 16.5 px in).
    static var lightInset: CGFloat { of(10, 6) }
    static var lightTop: CGFloat { of(4, 5) }
    static var pillSize: NSSize { MacLuna.isOn ? NSSize(width: 28, height: 16) : NSSize(width: 22, height: 10) }
    /// From the bar's right edge to the pill's right end.
    static var pillInset: CGFloat { of(8, 6) }
    static var pillTop: CGFloat { of(6, 8) }

    static var edge: NSColor { AquaDark.current?.color(\.edge) ?? grey(0xCB) }
    static let underline = grey(0x91)
    /// The rows under the top edge, as 10.0.4 drew them.
    static let stripes: [UInt8] = [0xFF, 0xFF, 0xF4, 0xEE, 0xF4, 0xFE, 0xF3, 0xED, 0xF2, 0xFD, 0xF1,
                                   0xEB, 0xF0, 0xF9, 0xED, 0xE6, 0xE9, 0xF2, 0xE7, 0xE0, 0xE4]

    static var titleFont: NSFont { MacLuna.isOn ? MacLuna.captionFont : XPAqua.font(13, bold: XPAqua.isOn) }

    private static func grey(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v) / 255, green: CGFloat(v) / 255, blue: CGFloat(v) / 255, alpha: 1) }

    // MARK: Geometry

    /// `n` rows of `bar` from row `i` (0 = the top edge), `x` to `x + w`.
    private static func rows(_ bar: NSRect, _ i: CGFloat, _ n: CGFloat = 1, x: CGFloat, w: CGFloat, flipped: Bool) -> NSRect {
        let y = flipped ? bar.minY + i : bar.maxY - i - n
        return NSRect(x: x, y: y, width: w, height: n)
    }

    /// The three lights, left to right: close, minimise, zoom.
    static func lightRects(in bar: NSRect, flipped: Bool) -> [NSRect] {
        (0..<3).map { k in
            rows(bar, lightTop, lightDiameter, x: bar.minX + lightInset + CGFloat(k) * lightSpacing, w: lightDiameter, flipped: flipped)
        }
    }

    static func pillRect(in bar: NSRect, flipped: Bool) -> NSRect {
        rows(bar, pillTop, pillSize.height, x: bar.maxX - pillInset - pillSize.width, w: pillSize.width, flipped: flipped)
    }

    /// The bar's outline: the top corners rounded, the bottom square where it meets the window.
    static func outline(_ b: NSRect, flipped: Bool) -> NSBezierPath {
        let r = cornerRadius
        let top = flipped ? b.minY : b.maxY, bottom = flipped ? b.maxY : b.minY
        let p = NSBezierPath()
        p.move(to: NSPoint(x: b.minX, y: bottom))
        p.line(to: NSPoint(x: b.minX, y: flipped ? top + r : top - r))
        p.appendArc(from: NSPoint(x: b.minX, y: top), to: NSPoint(x: b.minX + r, y: top), radius: r)
        p.line(to: NSPoint(x: b.maxX - r, y: top))
        p.appendArc(from: NSPoint(x: b.maxX, y: top), to: NSPoint(x: b.maxX, y: flipped ? top + r : top - r), radius: r)
        p.line(to: NSPoint(x: b.maxX, y: bottom))
        p.close()
        return p
    }

    // MARK: Drawing

    /// The bar in `bar` (`barHeight` tall): pinstripes, the grey edge round its top and sides,
    /// the line under it. Pale pinstripes for an inactive window.
    static func titleBar(_ bar: NSRect, active: Bool, flipped: Bool) {
        if brushed { brushedBar(bar, active: active, flipped: flipped); return }
        if MacLuna.isOn { MacLuna.titleBar(bar, shape: outline(bar, flipped: flipped), active: active, flipped: flipped); return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let shape = outline(bar, flipped: flipped)
        shape.addClip()
        if let dark = AquaDark.current {
            dark.drawTitleBar(bar, active: active, flipped: flipped)
            dark.color(active ? \.edge : \.edgeInactive).setStroke()
            shape.lineWidth = 2
            shape.stroke()
            return
        }
        edge.setFill(); bar.fill()
        let n = Int(bar.height)
        for i in 1..<(n - 1) {
            let v = CGFloat(stripes[min(i - 1, stripes.count - 1)]) / 255
            let g = active ? v : 1 - (1 - v) * 0.45
            NSColor(srgbRed: g, green: g, blue: g, alpha: 1).setFill()
            rows(bar, CGFloat(i), x: bar.minX + 1, w: bar.width - 2, flipped: flipped).fill()
        }
        // The rounded corners' edge: the outline stroked inside the clip.
        edge.setStroke()
        shape.lineWidth = 2
        shape.stroke()
        (active ? underline : grey(0xB4)).setFill()
        rows(bar, CGFloat(n - 1), x: bar.minX, w: bar.width, flipped: flipped).fill()
    }

    // MARK: Brushed metal (10.4 Tiger)

    /// The active theme asks for 10.4's metal instead of 10.0's pinstripes (`chrome.titleBar`).
    static var brushed: Bool { ThemeManager.shared.activeTheme?.config.chrome?.titleBar == "brushed" }

    /// Tiger's metal across the bar, measured off 10.4's Finder (Home window): brightest a little
    /// left of the middle (#DA) and falling to #B6 at either end, every row a few levels lighter
    /// or darker than its neighbours, which is what reads as brushed. A light first row, a dark
    /// line under it all. An inactive window's metal pales.
    static let metalProfile: [(UInt8, CGFloat)] = [(0xB6, 0), (0xC4, 0.2), (0xCF, 0.35), (0xDA, 0.5),
                                                  (0xD0, 0.65), (0xC4, 0.8), (0xB6, 1)]
    /// Each row's offset from the profile, read down one column of the same screenshot.
    static let metalStreaks: [Int] = [-2, 4, -3, 1, -1, -3, -1, -5, 2, 2, 0, 3, -2, 7, -2, 4, -4, 3, 4, 2, 1]

    static func brushedBar(_ bar: NSRect, active: Bool, flipped: Bool) {
        NSGraphicsContext.saveGraphicsState()
        let shape = outline(bar, flipped: flipped)
        shape.addClip()
        let n = Int(bar.height)
        func shade(_ v: Int) -> NSColor {
            let c = CGFloat(min(255, max(0, v))) / 255
            let g = active ? c : 1 - (1 - c) * 0.55
            return NSColor(srgbRed: g, green: g, blue: g, alpha: 1)
        }
        for i in 0..<n {
            let streak = i == 0 ? 0 : metalStreaks[(i - 1) % metalStreaks.count]
            let colours = metalProfile.map { shade(Int($0.0) + streak) }
            let r = rows(bar, CGFloat(i), x: bar.minX, w: bar.width, flipped: flipped)
            NSGradient(colors: colours, atLocations: metalProfile.map(\.1), colorSpace: .sRGB)?.draw(in: r, angle: 0)
        }
        grey(0x8E).setStroke()
        shape.lineWidth = 2
        shape.stroke()
        // The light top edge between the corners, and the dark line where the bar meets the window.
        shade(0xF5).setFill()
        rows(bar, 0, x: bar.minX + cornerRadius, w: bar.width - 2 * cornerRadius, flipped: flipped).fill()
        (active ? grey(0x7E) : grey(0xA8)).setFill()
        rows(bar, CGFloat(n - 1), x: bar.minX, w: bar.width, flipped: flipped).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The pill that shows and hides the toolbar. White, a grey waist, a dark outline and a shadow under.
    static func pill(_ r: NSRect, active: Bool, pressed: Bool, flipped: Bool, enabled: Bool = true) {
        if MacLuna.isOn { MacLuna.drawControl("toolbar", in: r, enabled: enabled, pressed: pressed, active: active); return }
        let radius = r.height / 2
        let shape = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(active ? 0.35 : 0.15)
        shadow.shadowOffset = NSSize(width: 0, height: -1)   // base coordinates: down on screen
        shadow.shadowBlurRadius = 1
        shadow.set()
        NSColor.white.setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        // The waist, top to bottom: white, grey through the middle, white again.
        if AquaDark.current != nil {   // polished blue steel, dull while the window is behind
            let run = !active ? ColorRun((0, 0x56616C), (1, 0x4A545E))
                : pressed ? ColorRun((0, 0x5A738C), (0.5, 0x46617A), (1, 0x6A8299)) : ColorRun((0, 0xC6D6E6), (0.45, 0x8FA8C0), (0.6, 0xA3B9CE), (1, 0xD6E3F0))
            NSGraphicsContext.saveGraphicsState()
            shape.addClip(); run.draw(in: r, flipped: flipped)
            NSGraphicsContext.restoreGraphicsState()
            grey(active ? 0x16 : 0x24).setStroke(); shape.lineWidth = 1.2; shape.stroke()
            return
        }
        let fill: [(NSColor, CGFloat)] = pressed
            ? [(grey(0xC8), 0), (grey(0x9A), 0.45), (grey(0xB8), 0.6), (grey(0xD8), 1)]
            : [(grey(0xF9), 0), (grey(0xF6), 0.2), (grey(0xDD), 0.4), (grey(0xD5), 0.5), (grey(0xE8), 0.62), (.white, 0.8), (.white, 1)]
        NSGradient(colors: fill.map(\.0), atLocations: fill.map(\.1), colorSpace: .sRGB)?
            .draw(in: shape, angle: flipped ? 90 : -90)
        (active ? grey(0x5A) : grey(0x9A)).setStroke()
        shape.lineWidth = 1.2
        shape.stroke()
    }

    /// The title, centred on the bar and kept between `minX` and `maxX`.
    static func title(_ title: String, bar: NSRect, active: Bool, flipped: Bool, minX: CGFloat, maxX: CGFloat, icon: NSImage? = nil) {
        guard !title.isEmpty else { return }
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .paragraphStyle: para,
                                                   .foregroundColor: AquaDark.current?.color(active ? \.text : \.titleInactive) ?? (active ? NSColor.black : grey(0x80))]
        if brushed {   // metal's title sits embossed: a white line under each letter
            let s = NSShadow()
            s.shadowColor = NSColor.white.withAlphaComponent(0.7)
            s.shadowOffset = NSSize(width: 0, height: -1)
            s.shadowBlurRadius = 0
            attrs[.shadow] = s
        }
        if MacLuna.isOn {
            attrs[.foregroundColor] = active ? NSColor.white : MacLuna.rgb(0xEAF1FF)
            if active { attrs[.shadow] = MacLuna.textShadow }
        }
        let lo = minX + 8, hi = maxX - 8
        guard hi > lo else { return }
        let size = title.size(withAttributes: attrs)
        // Windows XP · Aqua names the object by its picture as well, the two centred together.
        let sign: CGFloat = icon == nil ? 0 : 16 + 5
        let w = min(size.width.rounded(.up), hi - lo - sign)
        let x = max(lo, min(hi - w - sign, (bar.midX - (w + sign) / 2).rounded())) + sign
        guard w > 0 else { return }
        icon?.draw(in: NSRect(x: x - sign, y: (bar.minY + (bar.height - 1 - 16) / 2).rounded(), width: 16, height: 16), from: .zero, operation: .sourceOver,
                   fraction: active ? 1 : 0.5, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        let y = (bar.minY + (bar.height - 1 - size.height) / 2).rounded()
        (title as NSString).draw(in: NSRect(x: x, y: y, width: w, height: size.height), withAttributes: attrs)
    }
}

/// The Aqua traffic light of Mac OS X 10.0 to 10.2, from 10.0.4's pixels: black at the top of
/// the rim and the hue's own dark down its sides; a white gloss across the top third; the
/// colour deep under the gloss and glowing toward the bottom, where the rim goes light; a
/// soft grey shadow under the gem. Works in flipped and unflipped views alike.
enum AquaGem {
    private struct Palette { let rim: NSColor; let deep: NSColor; let mid: NSColor; let glow: NSColor }

    private static func c(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    private static func palette(_ kind: SnowLeopardChrome.Light, active: Bool, dark: Bool) -> Palette {
        if !active, dark { return Palette(rim: c(0x23282D), deep: c(0x4C555E), mid: c(0x606A74), glow: c(0x78828C)) }
        guard active else { return Palette(rim: c(0x6A6A6A), deep: c(0xA8A8A8), mid: c(0xCFCFCF), glow: c(0xF4F4F4)) }
        switch kind {
        case .close:    return Palette(rim: c(0x7D1105), deep: c(0xC5493B), mid: c(0xEB8877), glow: c(0xFFC9BD))
        case .minimize: return Palette(rim: c(0xB03D03), deep: c(0xE8A12E), mid: c(0xFAC95F), glow: c(0xFFFDA3))
        case .zoom:     return Palette(rim: c(0x2F6A0C), deep: c(0x6FB03C), mid: c(0x9DD364), glow: c(0xDFFBAB))
        }
    }

    /// `dark`: on a dark bar. QuickTime's silver players say no. `enabled` and `zoomed` are for Mac
    /// OS X · Luna's square buttons, which show both.
    static func draw(_ r: NSRect, _ kind: SnowLeopardChrome.Light, active: Bool, pressed: Bool, flipped: Bool = true, dark: Bool = AquaDark.current != nil,
                     enabled: Bool = true, zoomed: Bool = false) {
        if MacLuna.isOn, r.width > 20 {
            MacLuna.drawControl(MacLuna.name(of: kind, zoomed: zoomed), in: r, enabled: enabled, pressed: pressed, active: active); return
        }
        let p = palette(kind, active: active, dark: dark)
        let down: CGFloat = flipped ? 1 : -1           // +1 row toward the bottom of the screen
        let top = flipped ? r.minY : r.maxY, bottom = flipped ? r.maxY : r.minY
        let disc = NSBezierPath(ovalIn: r)

        // The shadow under the gem: a blurred disc three rows down.
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(active ? 0.9 : 0.45)
        shadow.shadowOffset = .zero
        shadow.shadowBlurRadius = 2.5
        shadow.set()
        NSColor.black.withAlphaComponent(active ? 0.55 : 0.3).setFill()
        NSBezierPath(ovalIn: r.insetBy(dx: 1.5, dy: 1).offsetBy(dx: 0, dy: 3 * down)).fill()
        NSGraphicsContext.restoreGraphicsState()

        // The rim: black on top, the hue's dark down the sides, light at the bottom.
        let rimTop = active ? c(0x080808) : c(0x4A4A4A)
        NSGradient(colors: [rimTop, p.rim, p.rim, p.mid], atLocations: [0, 0.3, 0.7, 1], colorSpace: .sRGB)?
            .draw(in: disc, angle: flipped ? 90 : -90)

        // The body: deep near the rim and under the gloss, glowing from low in the middle.
        let inner = NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1))
        NSGraphicsContext.saveGraphicsState()
        inner.addClip()
        let deep = pressed ? (p.deep.blended(withFraction: 0.3, of: .black) ?? p.deep) : p.deep
        let glow = pressed ? (p.glow.blended(withFraction: 0.25, of: .black) ?? p.glow) : p.glow
        deep.setFill(); inner.fill()
        // Measured down the middle of 10.0.4's close light: deep four rows from the top, the
        // hue's middle three rows lower, the glow two rows above the bottom.
        let centre = NSPoint(x: r.midX, y: bottom - 2.5 * down)
        NSGradient(colors: [glow, p.mid, deep, deep], atLocations: [0, 0.42, 0.72, 1], colorSpace: .sRGB)?
            .draw(fromCenter: centre, radius: 0, toCenter: centre, radius: r.height * 0.62, options: [])
        NSGraphicsContext.restoreGraphicsState()

        // The gloss: white across the top third, fading downward.
        let gw = r.width * 0.68, gh = r.height * 0.27
        let gloss = NSBezierPath(ovalIn: NSRect(x: r.midX - gw / 2, y: flipped ? top + 1 : top - 1 - gh, width: gw, height: gh))
        let shine: CGFloat = !active && dark ? 0.2 : 0.97   // a dark window behind keeps its gems, not their gloss
        NSGradient(colors: [NSColor.white.withAlphaComponent(shine), NSColor.white.withAlphaComponent(shine * 0.4 / 0.97)])?
            .draw(in: gloss, angle: flipped ? 90 : -90)
    }
}
