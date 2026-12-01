import AppKit

/// QuickTime Player 5.0 on Mac OS X 10.0.4 (early Aqua), measured off a running copy
/// (docs/reference/stream-player/originale/laufzeit/cheetah-aktiv-paar.png, the window at 352 × 233
/// round a 160 × 120 film) and Apple's QuickTime 5 figure for a film that fills the width.
/// One brushed-metal case is the window: the three Aqua lights and the title on the metal, the film
/// in a shallow well, the pale LCD with the time and the track, and below it the version-5
/// controller — the speaker and its volume slider (no thumbwheel any more), five round glass
/// buttons, the TV button, the dark sweep of the lower lip with the Apple and the size grip.
/// The case is drawn pixel by pixel (the capture may not ship): the brushing repeats every 128
/// rows as Apple's tile does, the controller is lit from its middle, the glass buttons are white
/// with a gloss at the top and a glow at the bottom. Growing the window grows the picture; the LCD's
/// track and the lip's sweep stretch, everything else keeps its pixels.
final class QuickTime5Skin: StreamPlayerSkinView {
    private enum Part: Hashable { case close, minimize, zoom, start, rewind, play, forward, end, tv, volume, track, grip }
    private var pressed: Part?
    private var hover: Part?          // the pressed part while the mouse is still over it
    private var gripStart: (mouse: NSPoint, frame: NSRect)?

    private let titleFont = NSFont(name: "LucidaGrande", size: 13) ?? .systemFont(ofSize: 13)
    private let lcdFont = NSFont(name: "Monaco", size: 9) ?? .monospacedSystemFont(ofSize: 9, weight: .regular)
    private let statusFont = NSFont(name: "Geneva", size: 9) ?? .systemFont(ofSize: 9)

    // MARK: Geometry (window-relative, flipped, in the capture's pixels)

    private var W: Int { Int(bounds.width.rounded()) }
    private var H: Int { Int(bounds.height.rounded()) }
    /// How far the window has grown past the capture's 233 rows; the controller hangs from the bottom.
    private var b: Int { H - 233 }
    /// The buttons' axis: half a pixel right of the window's middle, as captured.
    private var mid: Double { Double(W / 2) + 0.5 }

    /// The well between the 24 rows of title strip and the 89 of controller, 9 pixels in from each
    /// side. QuickTime centres a film narrower than that (the capture's 160 × 120 in the 352-wide
    /// case), so with the film's shape known the picture keeps it.
    private var wellRect: NSRect {
        state.isWeb ? NSRect(x: 9, y: 24, width: max(0, bounds.width - 18), height: max(0, bounds.height - 46))
                    : NSRect(x: 9, y: 24, width: max(0, bounds.width - 18), height: max(0, bounds.height - 113))
    }
    override var mediaRect: NSRect {
        let well = wellRect
        guard !state.isWeb, let a = window?.contentAspectRatio, a.width > 0, a.height > 0, well.width > 0, well.height > 0 else { return well }
        let k = min(well.width / a.width, well.height / a.height)
        let w = (a.width * k).rounded(), h = (a.height * k).rounded()
        return NSRect(x: well.minX + ((well.width - w) / 2).rounded(), y: well.minY + ((well.height - h) / 2).rounded(), width: w, height: h)
    }
    /// The controller is never narrower than the capture's case.
    override var minimumSize: NSSize { NSSize(width: 352, height: 113 + 60) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 18, height: size.height + 113) }

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var trackLeft: Int { 60 }
    private var trackRight: Int { W - 15 }
    private var thumbX: Int {
        let r = state.range ?? 0...1, f = r.upperBound > r.lowerBound ? (state.time - r.lowerBound) / (r.upperBound - r.lowerBound) : 0
        return trackLeft + Int((max(0, min(1, f)) * Double(trackRight - trackLeft)).rounded())
    }
    /// The knob's centre: 33 pixels of travel, full volume at the slider's right end.
    private var knobX: Double { 31.5 + 33 * Double(state.muted ? 0 : max(0, min(1, state.volume))) }

    /// Centre and radius of each round part, in edge coordinates (pixel x covers x…x+1).
    private func circle(_ p: Part) -> (x: Double, y: Double, r: Double)? {
        let b = Double(self.b)
        switch p {
        case .play: return (mid, 200.5 + b, 18.5)
        case .rewind: return (mid - 42, 199.5 + b, 16.5)
        case .forward: return (mid + 42, 199.5 + b, 16.5)
        case .start: return (mid - 78, 196.5 + b, 12.5)
        case .end: return (mid + 78, 196.5 + b, 12.5)
        case .tv: return (Double(W) - 41.5, 191.5 + b, 11.5)
        case .close: return (15.5, 10.5, 6.5)
        case .minimize: return (37.5, 10.5, 6.5)
        case .zoom: return (59.5, 10.5, 6.5)
        default: return nil
        }
    }

    private func rect(_ p: Part) -> NSRect {
        if let c = circle(p) { return NSRect(x: c.x - c.r, y: c.y - c.r, width: 2 * c.r, height: 2 * c.r) }
        let y = CGFloat(b)
        switch p {
        case .volume: return NSRect(x: 24, y: 183 + y, width: 48, height: 17)
        case .track: return NSRect(x: CGFloat(trackLeft - 3), y: 153 + y, width: CGFloat(trackRight - trackLeft + 7), height: 16)
        default: return NSRect(x: bounds.width - 20, y: bounds.height - 20, width: 20, height: 20)   // the grip
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .play, .volume, .tv: return !state.isWeb
        case .start, .rewind, .forward, .end, .track: return seekable
        default: return true
        }
    }

    private func contains(_ p: Part, _ pt: NSPoint) -> Bool {
        if let c = circle(p) { return hypot(Double(pt.x) - c.x, Double(pt.y) - c.y) <= c.r + 1 }
        return rect(p).contains(pt)
    }

    // MARK: Drawing

    private var cache: (key: String, pixels: [UInt8])?
    /// The case with the glass on it: the buttons take tens of milliseconds to light, so they
    /// are drawn again only when one of them changes, not when the time moves on.
    private var glassCache: (key: String, pixels: [UInt8])?

    override func draw(_ dirtyRect: NSRect) {
        let w = W, h = H
        guard w > 60, h > 60, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let m = mediaRect
        let key = "\(w)x\(h) \(m) \(state.isWeb) \(isFront)"
        if cache?.key != key { cache = (key, Self.renderCase(w: w, h: h, picture: m, web: state.isWeb, front: isFront)) }
        var c = Canvas(w: w, h: h, px: cache!.pixels)
        if !state.isWeb {
            let parts: [Part] = [.start, .end, .rewind, .forward, .play, .tv]
            let glassKey = key + parts.map { "\(look($0))" }.joined(separator: ",") + " \(state.playing) \(knobX)"
            if glassCache?.key != glassKey { drawGlass(&c); glassCache = (glassKey, c.px) }
            c = Canvas(w: w, h: h, px: glassCache!.pixels)
            drawTrack(&c)
        }
        if let img = c.image {
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)   // canvas row 0 at the top
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.restoreGState()
        }
        // The lights are RetroMac's own 10.0 gems, at the capture's 22-pixel pitch.
        for (p, kind) in [(Part.close, SnowLeopardChrome.Light.close), (.minimize, .minimize), (.zoom, .zoom)] {
            AquaGem.draw(rect(p), kind, active: isFront, pressed: pressed == p && hover == p, flipped: true)
        }
        drawTitle()
        if !state.isWeb { drawLCDText(ctx); drawTVLetters() }
    }

    /// The title, Lucida Grande 13 centred on the window, caps from row 7 to 15; black in front and
    /// behind (cheetah-inaktiv.png: only the lights and the controls fade).
    private func drawTitle() {
        guard !state.title.isEmpty else { return }
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail; para.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: NSColor.black, .paragraphStyle: para]
        let s = state.title as NSString
        let width = min(bounds.width - 150, s.size(withAttributes: attrs).width.rounded(.up) + 2)
        let ctx = NSGraphicsContext.current?.cgContext
        ctx?.saveGState(); ctx?.setShouldSmoothFonts(false)   // 10.0's title has no stem darkening
        s.draw(in: NSRect(x: ((bounds.width - width) / 2).rounded() - 2, y: 17 - titleFont.ascender.rounded(), width: width,
                          height: titleFont.ascender - titleFont.descender + 1), withAttributes: attrs)
        ctx?.restoreGState()
    }

    /// The LCD's words: the time at the left; where the track would be, QuickTime's own status
    /// ("Buffering…", an error) or "Live" for a stream with nothing to seek — QuickTime showed a
    /// stream's state in the controller's window, so it never covers the picture.
    private var lcdWords: String {
        if !state.status.isEmpty { return state.status }
        return seekable ? "" : "Live"
    }

    private func drawLCDText(_ ctx: CGContext) {
        let t = max(0, Int((state.range.map { state.time - $0.lowerBound } ?? state.time).rounded()))
        let time = String(format: "%02d:%02d:%02d", min(99, t / 3600), t / 60 % 60, t % 60)
        let base = CGFloat(167 + b)   // the figures stand on row 166
        ctx.saveGState(); ctx.setShouldAntialias(false); ctx.setShouldSmoothFonts(false)
        // QuickTime's LCD pitch: six pixels a figure, four a colon.
        var x: CGFloat = 12
        for ch in time {
            let s = String(ch) as NSString
            let adv: CGFloat = ch == ":" ? 4 : 6
            let dx: CGFloat = ch == ":" ? -1 : 0
            for (off, ink) in [(CGFloat(1), Self.lcdShade.ns), (0, Self.lcdInk.ns)] {
                s.draw(at: NSPoint(x: x + dx + off, y: base + off - lcdFont.ascender), withAttributes: [.font: lcdFont, .foregroundColor: ink])
            }
            x += adv
        }
        let words = lcdWords
        if !words.isEmpty {
            let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
            let r = NSRect(x: CGFloat(trackLeft), y: base - statusFont.ascender, width: CGFloat(trackRight - trackLeft), height: statusFont.ascender - statusFont.descender)
            (words as NSString).draw(in: r.offsetBy(dx: 1, dy: 1), withAttributes: [.font: statusFont, .foregroundColor: Self.lcdShade.ns, .paragraphStyle: para])
            (words as NSString).draw(in: r, withAttributes: [.font: statusFont, .foregroundColor: Self.lcdInk.ns, .paragraphStyle: para])
        }
        ctx.restoreGState()
    }

    /// "TV" in pale grey on the button's black face.
    private func drawTVLetters() {
        guard let c = circle(.tv) else { return }
        let font = NSFont(name: "Helvetica-Bold", size: 8) ?? .boldSystemFont(ofSize: 8)
        let fade = !isFront || pressed == .tv && hover == .tv
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: !isFront ? 0.8 : (fade ? 0.5 : 0.7), alpha: 1), .kern: 1]
        let s = "TV" as NSString, size = s.size(withAttributes: attrs)
        // Caps from row 189 to 194, as captured.
        s.draw(at: NSPoint(x: (CGFloat(c.x) - (size.width - 1) / 2).rounded(), y: CGFloat(c.y) - 4.5 - (font.ascender - font.capHeight)), withAttributes: attrs)
    }

    // MARK: The controller's moving parts

    private func look(_ p: Part) -> Look {
        if !isFront || !enabled(p) { return .faded }
        return pressed == p && hover == p ? .held : .normal
    }

    private func drawTrack(_ c: inout Canvas) {
        let b = self.b
        if seekable {
            // The track: a 4A frame with the LCD's pale shade inside its top and left.
            let y0 = 158 + b, y1 = 166 + b, l = trackLeft, r = trackRight
            for x in l...r { lcdInk(&c, x, y0, Self.lcdInk); lcdInk(&c, x, y1, Self.lcdInk) }
            for y in y0...y1 { lcdInk(&c, l, y, Self.lcdInk); lcdInk(&c, r, y, Self.lcdInk) }
            // The thumb: a triangle eleven wide hanging from row 155 onto a needle down to the frame.
            // Its shade falls two pixels wide; where it crosses the frame a pixel of paper parts them.
            let tx = thumbX
            c.set(tx - 3, y0, Self.paper); c.set(tx + 3, y0, Self.paper)
            var thumb: [(Int, Int)] = []
            for j in 0..<5 { for i in -(5 - j)...(5 - j) { thumb.append((tx + i, 155 + b + j)) } }
            for y in (160 + b)...y1 { thumb.append((tx, y)) }
            for (x, y) in thumb { for s in 1...2 where x + s <= W - 10 && c.rgb(x + s, y + 1) == Self.paper.rgb { c.set(x + s, y + 1, Self.lcdShade) } }
            for (x, y) in thumb { c.set(x, y, Self.thumbInk) }
        }
    }

    private func drawGlass(_ c: inout Canvas) {
        let b = self.b
        Self.glass(&c, circle(.start)!, look(.start), glyph: Self.startGlyph, ring: 0x8C)
        Self.glass(&c, circle(.end)!, look(.end), glyph: Self.mirror(Self.startGlyph), ring: 0x8C)
        Self.glass(&c, circle(.rewind)!, look(.rewind), glyph: Self.rewindGlyph, ring: 0x8C)
        Self.glass(&c, circle(.forward)!, look(.forward), glyph: Self.mirror(Self.rewindGlyph), ring: 0x8C)
        Self.glass(&c, circle(.play)!, look(.play), glyph: state.playing ? Self.pauseGlyph : Self.playGlyph, ring: 0x8C)
        // The volume knob is the same glass, small, its rim darker; it never greys with the window.
        Self.glass(&c, (knobX, 191.2 + Double(b), 6.5), isFront ? .normal : .faded, glyph: [], ring: 0x60, knob: true)
        Self.tvButton(&c, circle(.tv)!, look(.tv))
    }

    /// LCD ink with the LCD's pale shade one pixel down and right, where that is still paper.
    private func lcdInk(_ c: inout Canvas, _ x: Int, _ y: Int, _ ink: Px) {
        if c.rgb(x + 1, y + 1) == Self.paper.rgb { c.set(x + 1, y + 1, Self.lcdShade) }
        c.set(x, y, ink)
    }

    // MARK: Glass

    fileprivate enum Look { case normal, held, faded }
    /// A glyph: polygons in pixels from the button's centre.
    fileprivate typealias Glyph = [[(Double, Double)]]

    private static let playGlyph: Glyph = [[(-6.5, -8), (10, 0), (-6.5, 8)]]
    private static let pauseGlyph: Glyph = [[(-6, -8), (-2, -8), (-2, 8), (-6, 8)], [(2, -8), (6, -8), (6, 8), (2, 8)]]
    private static let startGlyph: Glyph = [[(-5.5, -4), (-3.5, -4), (-3.5, 4), (-5.5, 4)], [(-3.5, 0), (4.5, -4.2), (4.5, 4.2)]]
    private static let rewindGlyph: Glyph = [[(-12.2, 0), (-1.6, -5.2), (-1.6, 5.2)], [(-2.2, 0), (8.5, -5.2), (8.5, 5.2)]]
    private static func mirror(_ g: Glyph) -> Glyph { g.map { $0.map { (-$0.0, $0.1) } } }

    /// A round Aqua glass button set into the metal: a soft shadow under it, a grey rim, a white
    /// body darkening toward its sides and in its upper half, a gloss across the top and a glow at
    /// the bottom, the black glyph with its shadow falling down the glass. Held, the glass turns
    /// blue-grey and its rim dark (cheetah-play-gehalten.png); greyed it shows the metal through.
    private static func glass(_ c: inout Canvas, _ k: (x: Double, y: Double, r: Double), _ look: Look, glyph: Glyph, ring: Double, knob: Bool = false) {
        let R = k.r
        let x0 = Int((k.x - R - 2).rounded(.down)), x1 = Int((k.x + R + 2).rounded(.up))
        let y0 = Int((k.y - R - 2).rounded(.down)), y1 = Int((k.y + R + 5).rounded(.up))
        let gw = x1 - x0 + 1, gh = y1 - y0 + 1
        // The glyph's coverage, and its halo: the coverage blurred over seven pixels, two rows down.
        var cov = [Double](repeating: 0, count: gw * gh)
        if !glyph.isEmpty {
            for y in y0...y1 { for x in x0...x1 { cov[(y - y0) * gw + x - x0] = coverage(glyph, Double(x) + 0.5 - k.x, Double(y) + 0.5 - k.y) } }
        }
        func at(_ x: Int, _ y: Int) -> Double { x < x0 || x > x1 || y < y0 || y > y1 ? 0 : cov[(y - y0) * gw + x - x0] }
        func halo(_ x: Int, _ y: Int) -> Double {
            var s = 0.0
            for j in -3...3 { for i in -3...3 {
                let w = 1 - (Double(i * i + j * j)).squareRoot() / 3.2
                if w > 0 { s = max(s, at(x + i, y - 1 + j) * w) }
            } }
            return s
        }
        let rimV = look == .held ? 0x3C : ring
        for y in y0...y1 {
            for x in x0...x1 {
                let dx = Double(x) + 0.5 - k.x, dy = Double(y) + 0.5 - k.y
                // The shadow: the disc three rows down, soft, darkening the metal under the lower rim.
                let ds = (dx * dx + (dy - 3) * (dy - 3)).squareRoot()
                let shade = max(0, min(1, (R + 1.5 - ds) / 2.5)) * (knob ? 0.2 : (look == .faded ? 0.25 : 0.42))
                let bg = c.grey(x, y) * (1 - shade)
                // Outside, rim and glass by 4 × 4 samples, the rim 1.1 pixels wide.
                var nOut = 0, nRim = 0
                for j in 0..<4 { for i in 0..<4 {
                    let sx = dx - 0.5 + (Double(i) + 0.5) / 4, sy = dy - 0.5 + (Double(j) + 0.5) / 4
                    let d = (sx * sx + sy * sy).squareRoot()
                    if d > R { nOut += 1 } else if d > R - 1.1 { nRim += 1 }
                } }
                if nOut == 16 { if shade > 0 { c.setGrey(x, y, bg) }; continue }
                let fOut = Double(nOut) / 16, fRim = Double(nRim) / 16, fIn = 1 - fOut - fRim
                let cv = at(x, y)
                var v = body(dx: dx, dy: dy, R: R, glossShift: knob ? 0.22 : 0) - 0x50 * halo(x, y) * (1 - cv)   // the small knob's gloss sits lower
                // The knob's glass is dimmer through its middle (cheetah-aktiv-paar.png, 64, 189).
                if knob { v -= 0x1C * max(0, 1 - max(0, dy / R) / 0.4) }
                let ink = 0x37 + 0x0C * max(0, min(1, (dx + R / 2) / R))
                // The rim is dark round the top and sides; toward the bottom the glass's glow fills
                // it and the shadow outside draws the edge.
                let down = dy / max(1, (dx * dx + dy * dy).squareRoot())
                let rimV = knob ? rimV : rimV + (min(255, v) - rimV) * max(0, min(1, (down - 0.25) / 0.3)) * (look == .held ? 0.5 : 1)
                switch look {
                case .normal:
                    let face = ink * cv + min(255, v) * (1 - cv)
                    c.setGrey(x, y, bg * fOut + rimV * fRim + face * fIn)
                case .faded:
                    let face = (0.45 * min(255, v) + 0.55 * 0xB0) * (1 - 0.27 * cv) + ink * 0.27 * cv
                    c.setGrey(x, y, bg * fOut + fade(rimV, bg: bg) * fRim + face * fIn)
                case .held:
                    // Blue-grey glass, the glyph darker: what the capture shows under a held button.
                    let p = max(0, min(255, 0x99 + (v - 0xC9) * 0.9))
                    let face = 0x22 * cv + p * (1 - cv), tint = (1 - cv) * fIn
                    let g = bg * fOut + rimV * fRim + face * fIn
                    c.set(x, y, Px(UInt8(clamp(g)), UInt8(clamp(g + 3 * tint)), UInt8(clamp(g + 0x10 * tint))))
                }
            }
        }
    }

    /// A greyed part: the glass lets the metal through.
    private static func fade(_ v: Double, bg: Double) -> Double { 0.45 * v + 0.55 * 0xB0 }

    /// The glass's light at (dx, dy) from the centre, before the 255 clamp: darkest a third of the
    /// way down from the gloss, brighter than white toward the glow at the bottom, falling off
    /// toward the sides of each row, earlier in the upper half.
    private static func body(dx: Double, dy: Double, R: Double, glossShift: Double = 0) -> Double {
        let v = dy / R
        let base = interp(v, [(-1, 0xC4), (-0.7, 0xCA), (-0.5, 0xD8), (-0.3, 0xDF), (0, 0xE6), (0.27, 0xF9), (0.5, 0x10A), (0.75, 0x112), (1, 0x108)])
        let half = max(1, (R * R - dy * dy).squareRoot())
        let s = abs(dx) / half, s0 = 0.45 + 0.35 * min(0, v)
        let side = s > s0 ? (0x3D + 0x18 * max(0, -v)) * pow((s - s0) / (0.95 - s0), 2) : 0
        var g = base - side
        // The gloss: white across the top of the glass, narrowing into the rim.
        let gl = interp(v - glossShift, [(-1, 0.3), (-0.93, 0.5), (-0.88, 1), (-0.82, 0.95), (-0.76, 0.4), (-0.70, 0), (1, 0)]) * max(0, min(1, (0.64 - s) / 0.18))
        g = g * (1 - gl) + 0xFF * gl
        return g
    }

    private static func interp(_ v: Double, _ pts: [(Double, Double)]) -> Double {
        if v <= pts[0].0 { return pts[0].1 }
        for i in 1..<pts.count where v <= pts[i].0 {
            let (a, b) = (pts[i - 1], pts[i]), f = (v - a.0) / (b.0 - a.0)
            return a.1 + (b.1 - a.1) * f
        }
        return pts[pts.count - 1].1
    }

    /// How much of the pixel centred at (dx, dy) from the button's centre the glyph covers, 4 × 4 samples.
    private static func coverage(_ g: Glyph, _ dx: Double, _ dy: Double) -> Double {
        guard !g.isEmpty else { return 0 }
        var n = 0
        for j in 0..<4 { for i in 0..<4 {
            let px = dx - 0.5 + (Double(i) + 0.5) / 4, py = dy - 0.5 + (Double(j) + 0.5) / 4
            if g.contains(where: { inside($0, px, py) }) { n += 1 }
        } }
        return Double(n) / 16
    }

    private static func inside(_ poly: [(Double, Double)], _ x: Double, _ y: Double) -> Bool {
        var inside = false, j = poly.count - 1
        for i in 0..<poly.count {
            let (xi, yi) = poly[i], (xj, yj) = poly[j]
            if (yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
            j = i
        }
        return inside
    }

    /// The TV button: a dark outline round the top and sides, a metal ring lit at the top centre and
    /// glowing at the bottom, the black face, and a soft shadow under it.
    private static func tvButton(_ c: inout Canvas, _ k: (x: Double, y: Double, r: Double), _ look: Look) {
        let R = k.r
        for y in Int(k.y - R - 1)...Int(k.y + R + 5) {
            for x in Int(k.x - R - 1)...Int(k.x + R + 1) {
                let dx = Double(x) + 0.5 - k.x, dy = Double(y) + 0.5 - k.y, d = (dx * dx + dy * dy).squareRoot()
                let ds = (dx * dx + (dy - 3) * (dy - 3)).squareRoot()
                let shade = max(0, min(1, (R + 1.2 - ds) / 2.2)) * (look == .faded ? 0.25 : 0.45)
                var v = c.grey(x, y) * (1 - shade)
                if d < R + 0.5 {
                    let a = max(0, min(1, R + 0.5 - d))
                    let down = dy / max(d, 0.1), up = max(0, -down)
                    let t = max(0, min(1, (d - 7.5) / 3))                       // 0 at the face, 1 at the outline
                    var g = 0xA6 + 0x14 * (1 - t) + 0x30 * max(0, down)
                    g += 0x50 * exp(-(dx / 2.6) * (dx / 2.6)) * pow(up, 4) * max(0, min(1, d - 8.5))   // the top highlight
                    if d > R - 1 && down < 0.55 { g = 0x72 }                     // the outline, lost in the bottom glow
                    if d < 8 { let f = max(0, d - 7); g = 0x36 * (1 - f) + g * f }   // the face
                    if look == .held { g *= 0.75 }
                    if look == .faded { g = 0.4 * g + 0.6 * 0xBC }
                    v = v * (1 - a) + g * a
                }
                c.setGrey(x, y, v)
            }
        }
    }

    // MARK: The case, drawn once per size

    private static func renderCase(w: Int, h: Int, picture: NSRect, web: Bool, front: Bool) -> [UInt8] {
        var c = Canvas(w: w, h: h, px: [UInt8](repeating: 0, count: w * h * 4))
        let b = h - 233
        let half = Double(w) / 2
        for y in 0..<h {
            for x in 0..<w {
                let cov = shape(x, y, w, h)
                guard cov > 0 else { continue }
                let d = Double(x) + 0.5 - half
                // The case is lit from its middle and a little from the top.
                var g = metal(x, y) + 25 * exp(-(d / 90) * (d / 90)) + 8 * max(0, 1 - Double(y) / 26)
                if y == 0 { g = 0xF9 } else if y == 1 { g = 0xF4 }
                else if y == 2 { g = g * 0.7 + 0xF0 * 0.3 }
                else if (x == 0 || x == w - 1) && y > 20 { g *= 0.92 }
                if !web && y >= 175 + b {
                    // The lip catches light at its ends, just under the sweep.
                    let below = Double(y - b) - grooveY(x, w)
                    let lip = metal(x, y) * 0.70 + 0x10 * max(0, min(1, (abs(d) - 130) / 45)) * max(0, min(1, 1 - below / 14))
                    g = groove(x, y, w, b: b, upper: g, lip: lip)
                }
                if y >= h - 8 && (x < 7 || x >= w - 7) {
                    // The bottom rim's dark rows follow the corner round.
                    let cx = x < 7 ? 7.0 : Double(w) - 7, e = 7 - hypot(Double(x) + 0.5 - cx, Double(y) + 0.5 - (Double(h) - 7))
                    if e < 3 && Double(y) + 0.5 > Double(h) - 7 { g *= [0.32, 0.55, 0.85][max(0, Int(e))] }
                } else if y >= h - 5 {
                    let k = h - 1 - y
                    g = k == 0 ? 0x27 : (k == 1 ? 0x47 : g * [1, 1, 0.86, 0.90, 0.95][k])
                }
                c.set(x, y, Px.grey(g), alpha: cov)
            }
        }
        // The well: two dark rows above the picture, the metal a shade darker down its left, light below and right.
        let mx = Int(picture.minX), my = Int(picture.minY), mw = Int(picture.width), mh = Int(picture.height)
        if mw > 0 && mh > 0 {
            for x in (mx - 2)...(mx + mw + 1) { c.setGrey(x, my - 2, 0x44) }
            for x in (mx - 1)...(mx + mw) { c.setGrey(x, my - 1, 0x31) }
            for y in my..<(my + mh) { c.scale(mx - 2, y, 0.96); c.scale(mx - 1, y, 0.96); c.scale(mx + mw, y, 1.05) }
            for x in (mx - 1)...(mx + mw) { c.setGrey(x, my + mh, 0xE1); c.setGrey(x, my + mh + 1, 0xDB) }
            for y in my..<(my + mh) { for x in mx..<(mx + mw) { c.set(x, y, Px(0, 0, 0)) } }
        }
        grip(&c)
        if web { return c.px }
        lcd(&c, b: b)
        speaker(&c, b: b)
        volumeGroove(&c, b: b, front: front)
        apple(&c, h: h)
        return c.px
    }

    /// The window's outline: Aqua's corners, rounded seven pixels, antialiased (4 × 4 samples).
    private static func shape(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Double {
        let r = 7.0
        let cx = x < 7 ? r : (x >= w - 7 ? Double(w) - r : -1), cy = y < 7 ? r : (y >= h - 7 ? Double(h) - r : -1)
        guard cx >= 0, cy >= 0 else { return 1 }
        var n = 0
        for j in 0..<4 { for i in 0..<4 {
            let px = Double(x) + (Double(i) + 0.5) / 4, py = Double(y) + (Double(j) + 0.5) / 4
            if (px - cx) * (px - cx) + (py - cy) * (py - cy) <= r * r { n += 1 }
        } }
        return Double(n) / 16
    }

    /// Brushed metal: every row its own level, wandering slowly along it, each pixel pair flickering;
    /// the pattern repeats every 128 rows like the tile QuickTime drew it from.
    private static func metal(_ x: Int, _ y: Int) -> Double {
        let row = y & 127
        let level = Double(hash(row, 1, 3) % 11 + hash(row, 2, 5) % 11) - 10
        let s = x / 24, f = Double(x % 24) / 24
        let a = Double(hash(s, row, 7) % 17) - 8, n = Double(hash(s + 1, row, 7) % 17) - 8
        let flick = Double(hash(row, 9, 11) % 4) * (x & 1 == 0 ? 1 : -1)
        return 189 + level + a + (n - a) * f + flick + Double(hash(x, y, 13) % 5) - 2
    }

    /// The lip's sweep: an ellipse 200 pixels wide (it widens with the window) dipping 62 rows,
    /// its top at row 228 in the middle; the rows of the two dark lines meet on this curve.
    private static func grooveY(_ x: Int, _ w: Int) -> Double {
        let a = 200 * Double(w) / 352, d = min(Double(w) / 2 - 3.5, abs(Double(x) + 0.5 - Double(w) / 2))   // level for the last pixels
        return 228.6 - 61.7 * (1 - (1 - (d / a) * (d / a)).squareRoot())
    }

    /// Across the sweep: the lit metal above, two dark rows, a shadowed row, then the darker lip.
    private static func groove(_ x: Int, _ y: Int, _ w: Int, b: Int, upper: Double, lip: Double) -> Double {
        let yc = Double(y - b) - grooveY(x, w)
        var sum = 0.0
        for s in 0..<4 {
            let t = yc + (Double(s) + 0.5) / 4
            sum += t < -1.45 ? upper : (t < 1 ? 0x54 : (t < 2 ? lip * 0.95 : lip))
        }
        return sum / 4
    }

    /// The LCD: a rounded pale-green window two dark rows deep at the top, shadowed down its sides,
    /// with a light lip below; the metal under its bottom edge catches a white streak in the middle.
    private static func lcd(_ c: inout Canvas, b: Int) {
        let l = 8.0, r = Double(c.w - 8), t = 150.0 + Double(b), bot = 175.0 + Double(b)
        let half = Double(c.w) / 2
        // The shadow round it: the row above and two columns either side.
        for x in 9...(c.w - 10) { c.scale(x, Int(t) - 1, 0.73) }
        for y in (Int(t) + 1)..<(Int(bot) - 1) {
            let f = Double(y - Int(t) - 3) / 17
            c.scale(7, y, min(0.9, 0.6 + 0.27 * f)); c.scale(6, y, min(0.95, 0.84 + 0.08 * f))
            c.scale(c.w - 8, y, min(0.92, 0.7 + 0.25 * f)); c.scale(c.w - 7, y, min(0.95, 0.84 + 0.1 * f))
        }
        // The frame: a rounded box (3.5 pixels) dark at the top and light at the bottom, and inside it
        // the paper, its top corners rounded 2 pixels so the dark border curls down into them.
        func inBox(_ px: Double, _ py: Double, _ top: Double, _ bottom: Double, _ rad: Double) -> Bool {
            guard px >= l && px <= r && py >= top && py <= bottom else { return false }
            let ccx = min(max(px, l + rad), r - rad), ccy = min(max(py, top + rad), bottom - rad)
            return (px - ccx) * (px - ccx) + (py - ccy) * (py - ccy) <= rad * rad
        }
        for y in Int(t)..<Int(bot) {
            let row = y - Int(t)
            let ink: Px = row == 0 ? .grey(0x3C) : (row < 23 ? Px(0x3A, 0x3B, 0x39) : (row == 23 ? Px(0xF6, 0xF6, 0xF4) : .grey(0xE9)))
            for x in 6...(c.w - 7) {
                var n = 0, p = 0
                for j in 0..<4 { for i in 0..<4 {
                    let px = Double(x) + (Double(i) + 0.5) / 4, py = Double(y) + (Double(j) + 0.5) / 4
                    if inBox(px, py, t, bot, 3.5) { n += 1 }
                    if py < t + 23 && inBox(px, py, t + 2, t + 25, 2) { p += 1 }
                } }
                if n > 0 { c.mix(x, y, ink, Double(n) / 16) }
                if p > 0 { c.mix(x, y, paper, Double(p) / 16) }
            }
        }
        // The light lip under the LCD and the white streak in the controller's middle.
        for x in 0..<c.w {
            let d = Double(x) + 0.5 - half
            for k in 0..<3 {
                let y = Int(bot) + k
                var g = c.grey(x, y)
                if k == 0 && x >= 8 && x < c.w - 8 { g = min(255, g * 1.05) }
                let reach = [78.0, 62, 38][k]
                let a = max(0, min(1, (reach - abs(d)) / 18))
                g = g * (1 - a) + 255 * a
                c.setGrey(x, y, g)
            }
        }
    }

    /// The speaker: a black box and cone with three sound waves fanning out to the right.
    private static func speaker(_ c: inout Canvas, b: Int) {
        let y0 = Double(b)
        let body: [(Double, Double)] = [(8, 188 + y0), (11.6, 188 + y0), (11.6, 186.6 + y0), (13, 185.4 + y0), (14, 184.4 + y0), (16, 184.2 + y0), (16, 196 + y0), (14, 196 + y0), (13, 195 + y0), (12, 193.2 + y0), (8, 193 + y0)]
        for y in (183 + b)...(198 + b) {
            for x in 7...24 {
                var n = 0
                for j in 0..<4 { for i in 0..<4 {
                    let px = Double(x) + (Double(i) + 0.5) / 4, py = Double(y) + (Double(j) + 0.5) / 4
                    var hit = inside(body, px, py)
                    if !hit {
                        let dx = px - 13.5, dy = py - 190.5 - y0, d = (dx * dx + dy * dy).squareRoot()
                        if dx > 0 && abs(dy) < dx * 1.05 { hit = [5.0, 7, 9].contains { abs(d - $0) < 0.45 } }
                    }
                    if hit { n += 1 }
                } }
                if n > 0 { c.mix(x, y, .grey(0x30), Double(n) / 16) }
            }
        }
        // The box's top edge is soft, two rows fading up into the metal.
        for x in 7...11 { c.mix(x, 187 + b, .grey(0x30), x == 7 ? 0.25 : 0.42); c.mix(x, 186 + b, .grey(0x30), x == 7 ? 0.1 : 0.22) }
    }

    /// The volume slider's groove: sunk seven rows deep, dark at the top and light at the bottom,
    /// its left end rounded; behind, it pales with the window.
    private static func volumeGroove(_ c: inout Canvas, b: Int, front: Bool) {
        let rows: [Double] = front ? [0x50, 0x71, 0x91, 0xA6, 0xB6, 0xC3, 0xCA] : [0x8D, 0xA2, 0xB7, 0xC5, 0xCF, 0xD8, 0xDD]
        for (j, v) in rows.enumerated() {
            let y = 187 + b + j
            for x in 25...66 {
                let dy = Double(j) - 3, cap = 28.5 - (12.25 - dy * dy).squareRoot()   // the rounded end
                let a = max(0, min(1, Double(x) + 1 - cap))
                let edge = max(0, 1 - (Double(x) - 25) / 3.5) * (front ? 0x22 : 0x10)
                c.setGrey(x, y, c.grey(x, y) * (1 - a) + (v - edge) * a)
            }
        }
    }

    /// The Apple at the lower left, black: a body twelve pixels wide and eleven high, squarish,
    /// a shallow bite out of its right side, a dip at its stem and between its bottom lobes, and the
    /// leaf apart above, leaning to the right.
    private static func apple(_ c: inout Canvas, h: Int) {
        let top = Double(h) - 17   // the body's top edge, row 216 in the capture
        func inApple(_ px: Double, _ py: Double) -> Bool {
            let dx = (px - 12.4) / 5.8, dy = (py - top - 5.6) / 5.6
            var hit = pow(abs(dx), 2.5) + pow(abs(dy), 3.5) <= 1
            if hit {
                let bite = (px - 19.3) * (px - 19.3) + (py - top - 4.6) * (py - top - 4.6) < 9
                let stem = (px - 12.6) * (px - 12.6) + (py - top + 0.8) * (py - top + 0.8) < 2.6
                let lobes = (px - 12.5) * (px - 12.5) + (py - top - 12.6) * (py - top - 12.6) < 4
                hit = !bite && !stem && !lobes
            }
            // The leaf: an ellipse 4.4 × 1.8 tilted up to the right.
            let lx = px - 13.6, ly = py - top + 0.9, u = lx * 0.64 - ly * 0.77, w = lx * 0.77 + ly * 0.64
            return hit || u * u / 4.8 + w * w / 0.8 <= 1
        }
        for y in (h - 21)...(h - 5) {
            for x in 4...19 {
                var n = 0
                for j in 0..<4 { for i in 0..<4 where inApple(Double(x) + (Double(i) + 0.5) / 4, Double(y) + (Double(j) + 0.5) / 4) { n += 1 } }
                if n > 0 { c.mix(x, y, .grey(0x23), Double(n) / 16) }
            }
        }
    }

    /// The size grip: three diagonal rules five pixels apart, each dark with a light line beside it.
    private static func grip(_ c: inout Canvas) {
        let w = c.w, h = c.h
        for k in 0..<3 {
            let s = w + h - 24 + 5 * k
            for y in (h - 19 + 5 * k)...(h - 6) {
                let x = s - y
                guard x <= w - 5 else { continue }
                c.scale(x - 1, y, 0.82)
                c.setGrey(x, y, 0x50)
                c.scale(x + 1, y, 1.14)
            }
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if contains(.grip, p), let w = window {
            pressed = .grip; gripStart = (NSEvent.mouseLocation, w.frame); return
        }
        let parts: [Part] = [.close, .minimize, .zoom, .start, .rewind, .play, .forward, .end, .tv, .volume, .track]
        guard let hit = parts.first(where: { contains($0, p) && enabled($0) }) else {
            if p.y < 22 { titleBarMouseDown(event) }
            else if mediaRect.contains(p), event.clickCount == 2, !state.isWeb { controls?.toggleFullscreen() }
            else if !mediaRect.contains(p) { window?.performDrag(with: event) }   // metal windows move by their metal
            return
        }
        pressed = hit; hover = hit
        switch hit {
        case .volume: setVolume(atX: p.x)
        case .track: seek(toX: p.x)
        default: break
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch pressed {
        case .grip?:
            guard let s = gripStart, let w = window else { return }
            let m = NSEvent.mouseLocation
            var size = NSSize(width: max(minimumSize.width, s.frame.width + m.x - s.mouse.x),
                              height: max(minimumSize.height, s.frame.height - (m.y - s.mouse.y)))
            size = w.delegate?.windowWillResize?(w, to: size) ?? size
            w.setFrame(NSRect(x: s.frame.minX, y: s.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        case .volume?: setVolume(atX: p.x)
        case .track?: seek(toX: p.x)
        case let pr?:
            let h: Part? = contains(pr, p) ? pr : nil
            if h != hover { hover = h; needsDisplay = true }
        case nil: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; hover = nil; gripStart = nil; needsDisplay = true }
        guard let pr = pressed, hover == pr, ![.volume, .track, .grip].contains(pr) else { return }
        perform(pr)
    }

    private func perform(_ pr: Part) {
        switch pr {
        case .close: controls?.closePlayer()
        case .minimize: controls?.minimizePlayer()
        case .zoom: controls?.toggleFullscreen()
        case .play: controls?.togglePlay()
        // shortcut: the arrows step ten seconds a click, QuickTime scanned while held; add hold-to-scan if asked.
        case .rewind: controls?.step(-10)
        case .forward: controls?.step(10)
        case .start: if let r = state.range { controls?.seek(to: r.lowerBound) }
        case .end: if let r = state.range { controls?.seek(to: r.upperBound) }
        case .tv:
            // QuickTime's TV button opened its channels; here the stream's channel menu.
            guard let menu = controls?.channelMenu() else { return }
            let r = rect(.tv)
            menu.popUp(positioning: nil, at: NSPoint(x: r.minX, y: r.maxY + 2), in: self)
        default: break
        }
    }

    private func setVolume(atX x: CGFloat) {
        setVolume(Float((Double(x) - 31.5) / 33))
    }

    private func setVolume(_ v: Float) {
        let v = max(0, min(1, v))
        state.volume = v            // the knob answers at once; the session confirms it a moment later
        controls?.setVolume(v)
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - CGFloat(trackLeft)) / CGFloat(trackRight - trackLeft))))
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    // MARK: Accessibility

    private var axParts: [Any] = []
    private lazy var volumeSlider = QT5Slider()
    private lazy var positionSlider = QT5Slider()
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "QuickTime Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? {
        let names: [(Part, String)] = [(.close, "Close"), (.minimize, "Minimize"), (.zoom, "Full screen"),
                                       (.start, "Go to start"), (.rewind, "Back 10 seconds"),
                                       (.play, state.playing ? "Pause, playing" : "Play, paused"),
                                       (.forward, "Forward 10 seconds"), (.end, "Go to end"),
                                       (.tv, "Channels")]
        axParts = names.filter { enabled($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        if enabled(.volume) {
            volumeSlider.configure(in: self, label: "Volume", rect: rect(.volume),
                                   value: "\(state.muted ? 0 : Int((state.volume * 100).rounded())) percent",
                                   increment: { [weak self] in guard let s = self else { return }; s.setVolume(s.state.volume + 0.1) },
                                   decrement: { [weak self] in guard let s = self else { return }; s.setVolume(s.state.volume - 0.1) })
            axParts.append(volumeSlider)
        }
        if seekable, let r = state.range {
            let t = Int(state.time - r.lowerBound), total = Int(r.upperBound - r.lowerBound)
            positionSlider.configure(in: self, label: "Position", rect: rect(.track), value: "\(t) of \(total) seconds",
                                     increment: { [weak self] in self?.controls?.step(10) },
                                     decrement: { [weak self] in self?.controls?.step(-10) })
            axParts.append(positionSlider)
        }
        return axParts + (media.accessibilityChildren() ?? [])
    }

    // MARK: Pixels

    private static let paper = Px(rgb: 0xEFF7DE), lcdShade = Px(rgb: 0xCED6C6)
    private static let lcdInk = Px.grey(0x4A), thumbInk = Px.grey(0x31)

    private static func clamp(_ v: Double) -> Double { max(0, min(255, v.rounded())) }

    private static func hash(_ a: Int, _ b: Int, _ c: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 374_761_393 &+ b &* 668_265_263 &+ c &* 1_274_126_177)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Int((h ^ (h >> 16)) & 0x7FFF_FFFF)
    }
}

/// A slider VoiceOver can turn: the volume and the position track.
private final class QT5Slider: NSAccessibilityElement {
    private var value = ""
    private var increment: () -> Void = {}
    private var decrement: () -> Void = {}

    func configure(in view: NSView, label: String, rect: NSRect, value: String,
                   increment: @escaping () -> Void, decrement: @escaping () -> Void) {
        self.value = value; self.increment = increment; self.decrement = decrement
        setAccessibilityParent(view)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(label)
        if let window = view.window { setAccessibilityFrame(window.convertToScreen(view.convert(rect, to: nil))) }
    }
    override func accessibilityValue() -> Any? { value }
    override func accessibilityPerformIncrement() -> Bool { increment(); return true }
    override func accessibilityPerformDecrement() -> Bool { decrement(); return true }
}

/// One sRGB pixel.
private struct Px: Equatable {
    var r, g, b: UInt8
    init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    init(rgb: UInt32) { self.init(UInt8(rgb >> 16 & 0xFF), UInt8(rgb >> 8 & 0xFF), UInt8(rgb & 0xFF)) }
    static func grey(_ v: Double) -> Px { let u = UInt8(max(0, min(255, v.rounded()))); return Px(u, u, u) }
    var rgb: UInt32 { UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b) }
    var ns: NSColor { NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
}

/// The case's pixels, premultiplied RGBA, row 0 at the top; untouched pixels stay transparent.
private struct Canvas {
    let w, h: Int
    var px: [UInt8]

    mutating func set(_ x: Int, _ y: Int, _ p: Px, alpha: Double = 1) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 4, a = max(0, min(1, alpha))
        px[i] = UInt8((Double(p.r) * a).rounded()); px[i + 1] = UInt8((Double(p.g) * a).rounded())
        px[i + 2] = UInt8((Double(p.b) * a).rounded()); px[i + 3] = UInt8((255 * a).rounded())
    }
    /// Sets a grey, keeping the pixel's coverage (the window's antialiased corners).
    mutating func setGrey(_ x: Int, _ y: Int, _ v: Double) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let a = Double(px[(y * w + x) * 4 + 3]) / 255
        guard a > 0 else { return }
        set(x, y, .grey(v), alpha: a)
    }
    /// Paints `p` over the pixel at `alpha`.
    mutating func mix(_ x: Int, _ y: Int, _ p: Px, _ alpha: Double) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 4, a = Double(px[i + 3]) / 255
        guard a > 0 else { return }
        let o = color(x, y)
        func m(_ s: UInt8, _ t: UInt8) -> UInt8 { UInt8((Double(s) * (1 - alpha) + Double(t) * alpha).rounded()) }
        set(x, y, Px(m(o.r, p.r), m(o.g, p.g), m(o.b, p.b)), alpha: a)
    }
    mutating func scale(_ x: Int, _ y: Int, _ f: Double) { setGrey(x, y, grey(x, y) * f) }

    /// The pixel's own colour (un-premultiplied).
    func color(_ x: Int, _ y: Int) -> Px {
        guard x >= 0, y >= 0, x < w, y < h else { return Px(0, 0, 0) }
        let i = (y * w + x) * 4, a = Double(px[i + 3])
        guard a > 0 else { return Px(0, 0, 0) }
        func u(_ v: UInt8) -> UInt8 { UInt8(min(255, (Double(v) * 255 / a).rounded())) }
        return Px(u(px[i]), u(px[i + 1]), u(px[i + 2]))
    }
    func rgb(_ x: Int, _ y: Int) -> UInt32 { color(x, y).rgb }
    func grey(_ x: Int, _ y: Int) -> Double { Double(color(x, y).g) }

    var image: CGImage? {
        guard let data = CGDataProvider(data: Data(px) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
