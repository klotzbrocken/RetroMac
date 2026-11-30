import AppKit

/// QuickTime Player 4.0.1 on Mac OS 9.0 (Platinum), measured off a running copy
/// (docs/reference/stream-player/originale/laufzeit/mac9-aktiv-paar.png, the window at 340 × 367)
/// and off macos90-1-3.png, the same case round the 200 × 240 sample movie, pixel-identical outside
/// the film. QuickTime's own brushed-metal case is the window: no Platinum frame, one title strip
/// with the close box, the film in a sunken well, and the controller below it — the volume
/// thumbwheel in its slot at the left edge, the speaker with its level wedge, the green LCD with
/// the time and the track, the separate round Play and Pause buttons, the info and favourites pill,
/// the groove that dips under the buttons, the Apple, the drawer handle and the size grip.
/// The case is drawn pixel by pixel (the capture may not ship): the metal is a light falling from
/// the top left over a brushed grain, the lip below the groove is thousands-of-colours flat.
/// Growing the window grows the picture; the controller stretches its LCD and track, everything
/// else keeps its pixels, the buttons stay centred and the pill at the right.
final class QuickTime4Skin: StreamPlayerSkinView {
    private enum Part: Hashable { case close, play, pause, wheel, track, grip }
    private var pressed: Part?
    private var hover: Part?          // the pressed part while the mouse is still over it
    private var drag: (y: CGFloat, volume: Float, moved: Bool)?
    private var gripStart: (mouse: NSPoint, frame: NSRect)?

    private let titleFont = RetroFonts.chicago(16)   // Chicago 12 in clean pixels, Charcoal's stand-in
    private let lcdFont = NSFont(name: "Geneva", size: 9) ?? .systemFont(ofSize: 9)

    // MARK: Geometry (window-relative, flipped, in the capture's pixels)

    private var W: Int { Int(bounds.width.rounded()) }
    private var H: Int { Int(bounds.height.rounded()) }
    /// How far the window has grown past the capture's 367 rows; the controller hangs from the bottom.
    private var b: Int { H - 367 }

    /// The well between the 22-pixel title strip and the 103-pixel controller, 10 pixels in from the
    /// sides. QuickTime centres a film smaller than that (the capture's 160 × 120 in the 340 × 367
    /// case), so with the film's shape known the picture keeps it.
    private var wellRect: NSRect {
        state.isWeb ? NSRect(x: 10, y: 24, width: max(0, bounds.width - 20), height: max(0, bounds.height - 52))
                    : NSRect(x: 10, y: 24, width: max(0, bounds.width - 20), height: max(0, bounds.height - 127))
    }
    override var mediaRect: NSRect {
        let well = wellRect
        guard !state.isWeb, let a = window?.contentAspectRatio, a.width > 0, a.height > 0, well.width > 0, well.height > 0 else { return well }
        let k = min(well.width / a.width, well.height / a.height)
        let w = (a.width * k).rounded(), h = (a.height * k).rounded()
        return NSRect(x: well.minX + ((well.width - w) / 2).rounded(), y: well.minY + ((well.height - h) / 2).rounded(), width: w, height: h)
    }
    /// QuickTime's controller is never narrower than the case in the captures.
    override var minimumSize: NSSize { NSSize(width: 340, height: 127 + 60) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 20, height: size.height + 127) }

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var trackRight: Int { W - 35 }
    private var thumbX: Int {
        let r = state.range ?? 0...1, f = r.upperBound > r.lowerBound ? (state.time - r.lowerBound) / (r.upperBound - r.lowerBound) : 0
        return 63 + Int((max(0, min(1, f)) * Double(trackRight - 63)).rounded())
    }
    private var playCentre: NSPoint { NSPoint(x: CGFloat(W / 2 - 1), y: CGFloat(321 + b)) }
    private var pauseCentre: NSPoint { NSPoint(x: CGFloat(W / 2) + 44.5, y: CGFloat(318 + b) + 0.5) }

    private func rect(_ p: Part) -> NSRect {
        let y = CGFloat(b)
        switch p {
        case .close: return NSRect(x: 7, y: 4, width: 14, height: 14)
        case .play: let c = playCentre; return NSRect(x: c.x - 21.5, y: c.y - 21.5, width: 43, height: 43)
        case .pause: let c = pauseCentre; return NSRect(x: c.x - 15, y: c.y - 15, width: 30, height: 30)
        case .wheel: return NSRect(x: 0, y: 292 + y, width: 16, height: 39)
        case .track: return NSRect(x: 60, y: 273 + y, width: CGFloat(trackRight - 57), height: 15)
        case .grip: return NSRect(x: bounds.width - 26, y: bounds.height - 26, width: 26, height: 26)
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .play, .pause, .wheel: return !state.isWeb
        case .track: return seekable
        default: return true
        }
    }

    private func contains(_ p: Part, _ pt: NSPoint) -> Bool {
        switch p {
        case .play, .pause:
            let c = p == .play ? playCentre : pauseCentre, r = rect(p).width / 2
            return hypot(pt.x - c.x, pt.y - c.y) <= r
        default: return rect(p).contains(pt)
        }
    }

    // MARK: Drawing

    private var cache: (key: String, pixels: [UInt8])?

    override func draw(_ dirtyRect: NSRect) {
        let w = W, h = H
        guard w > 40, h > 40, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let m = mediaRect
        let key = "\(w)x\(h) \(m) \(state.isWeb)"
        if cache?.key != key { cache = (key, Self.renderCase(w: w, h: h, well: m, web: state.isWeb)) }
        var c = Canvas(w: w, h: h, px: cache!.pixels)
        if !state.isWeb { drawController(&c) }
        if pressed == .close && hover == .close { closeBox(&c, down: true) }
        if let img = c.image {
            ctx.saveGState()
            ctx.interpolationQuality = .none
            ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)   // canvas row 0 at the top
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.restoreGState()
        }
        drawTitle(ctx)
        if !state.isWeb { drawLCDText(ctx) }
    }

    /// The title, centred, black in front and 0x77 grey behind (mac9-inaktiv.png: nothing else changes).
    private func drawTitle(_ ctx: CGContext) {
        guard !state.title.isEmpty else { return }
        ctx.saveGState(); ctx.setShouldAntialias(false); ctx.setShouldSmoothFonts(false)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail; para.alignment = .center
        let ink = isFront ? NSColor.black : NSColor(srgbRed: 0x77 / 255.0, green: 0x77 / 255.0, blue: 0x77 / 255.0, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: ink, .paragraphStyle: para]
        let s = state.title as NSString, width = min(bounds.width - 60, s.size(withAttributes: attrs).width + 2)
        // Caps from row 7 to 15 of the strip, as the capture's title sits.
        s.draw(in: NSRect(x: ((bounds.width - width) / 2).rounded(), y: 16 - titleFont.ascender, width: width,
                          height: titleFont.ascender - titleFont.descender), withAttributes: attrs)
        ctx.restoreGState()
    }

    /// The LCD's words where the track would be: QuickTime showed a stream's state in the controller's
    /// own window, so loading and errors never cover the picture. A live stream with nothing to seek
    /// says so in the same place.
    private var lcdWords: String {
        if !state.status.isEmpty { return state.status }
        return seekable ? "" : "Live"
    }

    private func drawLCDText(_ ctx: CGContext) {
        let s = lcdWords
        guard !s.isEmpty else { return }
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let r = NSRect(x: 64, y: CGFloat(285 + b) - lcdFont.ascender, width: CGFloat(W - 9 - 64 - 4), height: lcdFont.ascender - lcdFont.descender)
        // LCD ink: black with its pale shadow one pixel down and right, as the digits have it.
        (s as NSString).draw(in: r.offsetBy(dx: 1, dy: 1), withAttributes: [.font: lcdFont, .foregroundColor: Self.lcdShade.ns, .paragraphStyle: para])
        (s as NSString).draw(in: r, withAttributes: [.font: lcdFont, .foregroundColor: NSColor.black, .paragraphStyle: para])
    }

    // MARK: The controller's moving parts

    private func drawController(_ c: inout Canvas) {
        let b = self.b
        // Time: QuickTime's LCD figures, 5 × 8 with a slashed zero, every 6 pixels, colons 2 wide.
        let t = max(0, Int(state.range.map { state.time - $0.lowerBound } ?? state.time))
        let text = String(format: "%02d:%02d:%02d", min(99, t / 3600), t / 60 % 60, t % 60)
        var x = 15
        for ch in text {
            if ch == ":" {
                for dy in [2, 3, 5, 6] { c.set(x + 1, 277 + b + dy, Px(0, 0, 0)); c.set(x + 2, 277 + b + dy, Px(0, 0, 0)) }   // the colons cast no shade
                x += 4
            } else if let d = ch.wholeNumberValue {
                for (j, row) in Self.digits[d].enumerated() { for (i, p) in row.enumerated() where p == "#" { lcdInk(&c, x + i, 277 + b + j) } }
                x += 6
            }
        }
        if seekable {
            let y0 = 276 + b, r = trackRight
            let rule = Px.grey(0x52)
            for i in 63...r { lcdInk(&c, i, y0, rule); lcdInk(&c, i, y0 + 8, rule) }
            for j in y0...(y0 + 8) { lcdInk(&c, 63, j, rule); lcdInk(&c, r, j, rule) }
            // The thumb: a black diamond 7 wide over the track, centred on the position.
            let cx = thumbX
            for j in 0..<7 { let hw = 3 - abs(j - 3); for i in -hw...hw { lcdInk(&c, cx + i, y0 + 1 + j) } }
        }
        wheel(&c)
        meter(&c)
        let playOn = pressed == .play && hover == .play, pauseOn = pressed == .pause && hover == .pause
        roundButton(&c, centre: playCentre, radius: 21.5, down: playOn, glyph: .play)
        roundButton(&c, centre: pauseCentre, radius: 15, down: pauseOn, glyph: .pause)
    }

    /// LCD ink (black, the track's rules dark grey) with the LCD's pale shade one pixel down and
    /// right, where that is still paper.
    private func lcdInk(_ c: inout Canvas, _ x: Int, _ y: Int, _ ink: Px = Px(0, 0, 0)) {
        if c.rgb(x + 1, y + 1) == Self.lcd.rgb { c.set(x + 1, y + 1, Self.lcdShade) }
        c.set(x, y, ink)
    }

    /// The thumbwheel: its ridges, five rows to a turn, roll with the volume — 36 pixels of drag from
    /// silence to full, as the wheel's own height (mac9-rad-bereit → -gezogen: full to half moved them
    /// three rows down).
    private func wheel(_ c: inout Canvas) {
        let cy = 311 + b, phase = ((Int((Double(1 - state.volume) * 36).rounded()) % 5) + 5) % 5
        let cycle: [Double] = [0x84, 0x63, 0x63, 0x5A, 0x73]
        for y in (cy - 19)...(cy + 18) {
            let dy = Double(y - cy)
            for x in 3...14 {
                let e = (Double(x) / 14.5) * (Double(x) / 14.5) + (dy / 19) * (dy / 19)
                guard e < 1 else { continue }
                if Self.slotEdge(x: x, dy: dy) { continue }
                var v = cycle[(y - cy + 50 - phase) % 5]
                if x <= 4 { v = 0x94 + 0x28 * max(0, 1 - abs(dy + 4) / 9) }   // the wheel's lit flank
                else if e > 0.55 { v = min(v, 0x63) - (e - 0.55) * 20 }          // turning away under the rim
                if dy < -12 && x > 4 { v += (-12 - dy) * 6 }                          // the top catches the light
                c.set(x, y, Px.grey(Self.q5(v)))
            }
        }
    }

    /// The speaker's level wedge: up to five black bars, a fifth of the volume each.
    private func meter(_ c: inout Canvas) {
        let bars = state.muted ? 0 : Int((Double(state.volume) * 5).rounded(.up))
        for k in 0..<5 {
            let x = 32 + 3 * k
            let (top, bottom) = Self.wedgeSpan(x)
            for y in top...bottom {
                for i in 0..<2 {
                    c.set(x + i, y + b, k < bars ? Px(0, 0, 0) : (i == 0 ? Self.wedgeBar : Self.cream))
                }
            }
        }
    }

    private enum Glyph { case play, pause }

    /// A round button sunk into the metal: a dark rim, a face lit from the top left, a bright lip
    /// where the light catches the hole's lower right edge. Held, the face lightens and Play's
    /// triangle turns white (mac9-play-gehalten.png).
    private func roundButton(_ c: inout Canvas, centre: NSPoint, radius R: Double, down: Bool, glyph: Glyph) {
        let cx = Double(centre.x), cy = Double(centre.y)
        let x0 = Int((cx - R - 3).rounded(.down)), x1 = Int((cx + R + 3).rounded(.up))
        let y0 = Int((cy - R - 3).rounded(.down)), y1 = Int((cy + R + 3).rounded(.up))
        let big = R > 20
        for y in y0...y1 {
            for x in x0...x1 {
                let dx = Double(x) - cx, dy = Double(y) - cy, d = (dx * dx + dy * dy).squareRoot()
                let lower = (dx + dy) / max(d, 0.001) / 2.squareRoot()     // 1 at the lower right, -1 at the upper left
                var v: Double
                if d <= R - 1 && down {
                    // Held, the face glows from the glyph outwards into a dark ring.
                    let g = hypot(dx + 2, dy) / R
                    v = d > R - 3 ? 0x39 : 0x3A + 0x72 * pow(max(0, 1 - g), 0.8)
                } else if d <= R - 1 {
                    v = 0x68 - 0x1C * (dx * 0.6 + dy * 0.8) / R
                    if d > R - 3 && lower < -0.3 { v += 0x10 }               // the face's lit upper edge
                } else if d <= R + (big && lower > 0 ? 1 : 0) {
                    v = 0x4A - 0x10 * lower
                } else if d <= R + 1 + (big ? 1 : 0) && lower > 0.2 {
                    v = 0xC0 + 0x30 * lower                                  // the bright lip
                } else if d <= R + 2 + (big ? 1 : 0) && lower > 0.35 {
                    v = c.grey(x, y) + 0x14 * lower
                } else if d <= R + 1 && lower < 0 {
                    v = c.grey(x, y) * (0.86 - 0.06 * -lower)                // the hole's shadowed upper edge
                } else { continue }
                c.set(x, y, Px.grey(Self.q5(v)))
            }
        }
        switch glyph {
        case .play:
            // The triangle: 20 rows from cy-9, its point 20 pixels right of the left edge at cx-8.
            let left = Int(cx) - 8, top = Int(cy) - 9
            for j in 0..<20 {
                let reach = Int((20 * (1 - abs(Double(j) - 9.5) / 10)).rounded())
                guard reach > 0 else { continue }
                for i in 0..<reach {
                    let x = left + i, y = top + j
                    var v: Double
                    if down { v = 0xF7 - Double(i) * 0.8 - (i == 0 || i == reach - 1 ? 0x18 : 0) }
                    else if i == 0 { v = 0x5A }
                    else if i == reach - 1 { v = j < 10 ? 0x63 : 0x84 }
                    else { v = 0x94 - Double(i) * 1.2 - Double(j) * 0.5 }
                    c.set(x, y, Px.grey(Self.q5(v)))
                }
            }
        case .pause:
            // Two bars, each a dark left edge and four lit columns, ten rows tall.
            let top = Int(cy) - 4
            for bar in [Int(cx) - 5, Int(cx) + 1] {
                for j in 0..<10 {
                    for i in 0..<5 {
                        let v: Double = down ? (i == 0 ? 0xBD : 0xF7 - Double(j)) : (i == 0 ? 0x52 : 0x8C - Double(j) * 1.5)
                        c.set(bar + i, top + j, Px.grey(Self.q5(v)))
                    }
                }
            }
        }
    }

    private func closeBox(_ c: inout Canvas, down: Bool) {
        for j in 0..<10 {
            for i in 0..<10 {
                let v: Double
                if i == 9 || j == 9 { v = down ? 0x4A : 0xEF }
                else if i == 0 || j == 0 { v = down ? 0xEF : 0x4A }
                else { let g = min(0xE7, 0x9C + 8 * Double(i - 1) + 7 * Double(j - 1)); v = down ? 0x183 - g : g }
                c.set(9 + i, 6 + j, Px.grey(Self.q5(v)))
            }
        }
    }

    // MARK: The case, drawn once per size

    private static func renderCase(w: Int, h: Int, well: NSRect, web: Bool) -> [UInt8] {
        var c = Canvas(w: w, h: h, px: [UInt8](repeating: 0, count: w * h * 4))
        let b = h - 367, cx = w / 2
        // The groove's centre row: level at 333.5, dipping 17 rows under the buttons over 210 pixels.
        func groove(_ x: Double) -> Double {
            let t = min(1, abs(x - Double(cx - 1)) / 105)
            return 333.5 + Double(b) + 8.5 * (1 + cos(Double.pi * t))
        }
        let profile: [Double] = [0.92, 0.79, 0.62, 0.455, 0.455, 0.62, 0.75, 0.83, 0.92]
        // Across the groove, measured square to it so the slopes keep its width and soft edges.
        let centre = (0..<w).map { groove(Double($0)) }
        let squash = (0..<w).map { x -> Double in let s = groove(Double(x) + 0.5) - groove(Double(x) - 0.5); return 1 / (1 + s * s).squareRoot() }
        func across(_ x: Int, _ y: Int) -> Double { (Double(y) - centre[x]) * squash[x] }
        for y in 0..<h {
            let ri = rowInset(y, h)
            for x in ri..<(w - ri) {
                let u = Double(x) / Double(w), v = min(1, Double(y) / Double(h - 67))
                let top = 224.7 - 27.4 * u, bottom = 192.3 - 50.3 * u
                let tone = top + (bottom - top) * v
                var g = tone + grain(x, y)
                if !web {
                    let lip = min(198, 207.6 - 76 * u), d = across(x, y), flat = lip + Double(hash(x, y, 9) % 9) - 4
                    if d >= 5.5 { g = flat }
                    else if d > -4.5 {
                        let ends = [g] + profile.map { lip * $0 } + [flat], i = Int((d + 4.5).rounded(.down)), f = d + 4.5 - Double(i)
                        g = ends[i] + (ends[i + 1] - ends[i]) * f
                    }
                }
                // Edges: lit along the top and left, three shades darker along the right and bottom.
                let ci = colInset(x, w)
                let dr = w - 1 - ri - x, db = h - 1 - ci - y, dt = y - ci, dl = x - ri
                let m = min(dr, db)
                if m < 3 { g *= [0.49, 0.6, 0.77][m] }
                else if dt == 0 { g *= 1.07 }
                else if dt == 1 || dl == 1 { g = min(250, g * 1.15) }
                else if dl == 0 { g *= 1.03 }
                c.set(x, y, Px.grey(web || across(x, y) < -4.5 ? clampByte(g) : q5(g)))
            }
        }
        closeBoxStatic(&c)
        // The well: two dark rows above and left of the picture, light below and right.
        let mx = Int(well.minX), my = Int(well.minY), mw = Int(well.width), mh = Int(well.height)
        if mw > 0 && mh > 0 {
            for x in (mx - 2)..<(mx + mw + 2) { c.set(x, my - 2, Px.grey(0x63)); c.set(x, my - 1, Px.grey(0x4A)) }
            for y in (my - 2)..<(my + mh + 2) { c.set(mx - 2, y, Px.grey(0x63)); c.set(mx - 1, y, Px.grey(0x4A)) }
            for x in (mx - 1)...(mx + mw) { c.set(x, my + mh, Px.grey(0xD6)); c.set(x + 1, my + mh + 1, Px.grey(0xB5)) }
            for y in (my - 1)...(my + mh) { c.set(mx + mw, y, Px.grey(0xD6)); c.set(mx + mw + 1, y + 1, Px.grey(0xB5)) }
            for y in my..<(my + mh) { for x in mx..<(mx + mw) { c.set(x, y, Px(0, 0, 0)) } }
        }
        grip(&c)
        if web { return c.px }
        lcd(&c, b: b)
        wheelSlot(&c, b: b)
        speaker(&c, b: b)
        wedge(&c, b: b)
        pill(&c, b: b)
        bits(&c, apple, 6, 343 + b)
        // The drawer handle: four dark rules over four light ones, 20 pixels wide under the Play button.
        for k in 0..<4 {
            for i in 0..<20 {
                c.set(cx - 10 + i, 354 + b + 2 * k, Px.grey([0x31, 0x39, 0x4A, 0x4A][k]))
                c.set(cx - 10 + i, 355 + b + 2 * k, Px.grey([0xAD, 0xCE, 0xDE, 0xDE][k]))
            }
        }
        return c.px
    }

    /// Mac OS 9 does not antialias a window's outline: whole pixels cut from each corner row.
    private static let corner = [7, 5, 3, 2, 2, 1, 1]
    private static func rowInset(_ y: Int, _ h: Int) -> Int { y < 7 ? corner[y] : (h - 1 - y < 7 ? corner[h - 1 - y] : 0) }
    private static func colInset(_ x: Int, _ w: Int) -> Int {
        let e = min(x, w - 1 - x)
        return corner.filter { $0 > e }.count
    }

    /// Brushed metal: runs of about nine pixels at their own level, each pixel pair flickering.
    private static func grain(_ x: Int, _ y: Int) -> Double {
        let seg = (x + hash(y, 7, 0) % 9) / 9
        let level = Double(hash(seg, y, 1) % 13) - 6, amp = Double(hash(seg, y, 2) % 7) - 3
        return level + (x & 1 == 0 ? amp : -amp)
    }

    private static func closeBoxStatic(_ c: inout Canvas) {
        for j in 0..<10 {
            for i in 0..<10 {
                let v: Double = i == 9 || j == 9 ? 0xEF : (i == 0 || j == 0 ? 0x4A : min(0xE7, 0x9C + 8 * Double(i - 1) + 7 * Double(j - 1)))
                c.set(9 + i, 6 + j, Px.grey(q5(v)))
            }
        }
    }

    /// The size grip: diagonal rules four pixels apart, dark, light and mid, in the corner's triangle.
    private static func grip(_ c: inout Canvas) {
        let w = c.w, h = c.h, s = w + h - 31
        for y in (h - 24)...(h - 6) {
            for x in (w - 24)...(w - 7) where x + y >= s {
                let v: Double = [0x31, 0xD6, 0xAD, -1][(x + y - s) % 4]
                if v >= 0 { c.set(x, y, Px.grey(v)) }
            }
        }
    }

    /// The LCD: pale green, sunk two pixels at the top and left, lit at the bottom and right,
    /// its corners rounded as the capture's pixels have them.
    private static func lcd(_ c: inout Canvas, b: Int) {
        let l = 7, r = c.w - 9, t = 269 + b, btm = 292 + b
        for y in (t + 2)...(btm - 2) { for x in (l + 2)...(r - 2) { c.set(x, y, lcd) } }
        for x in (l + 5)...(r - 6) { c.set(x, t, Px.grey(0x73)); c.set(x, t + 1, Px.grey(0x4A)); c.set(x, btm - 1, Px.grey(0xDE)); c.set(x, btm, Px.grey(0xC6)) }
        for y in (t + 5)...(btm - 5) { c.set(l, y, Px.grey(0x73)); c.set(l + 1, y, Px.grey(0x4A)); c.set(r - 1, y, Px.grey(0xDE)); c.set(r, y, Px.grey(0xC6)) }
        let tl: [[UInt32]] = [[0, 0, 0, 0xADADAD, 0x848484], [0, 0, 0x737373, 0x5A5A5A, 0x4A4A4A], [0, 0x737373, 0x525252, 0x636B63, 0xEFF7DE],
                              [0xADADAD, 0x5A5A5A, 0x63635A, 0xD6DEC6, 0xEFF7DE], [0x848484, 0x4A4A4A, 0xA5AD9C, 0xEFF7DE, 0xEFF7DE]]
        let bl: [[UInt32]] = [[0x8C8C8C, 0x737373, 0xEFF7DE, 0xEFF7DE, 0xEFF7DE], [0x949494, 0x8C8C8C, 0xA5A5A5, 0xE7EFD6, 0xEFF7DE],
                              [0, 0x9C9C9C, 0xA5A5A5, 0xBDBDBD, 0xEFF7DE], [0, 0, 0xADADAD, 0xB5B5B5, 0xBDBDBD], [0, 0, 0, 0xADADAD, 0xB5B5B5]]
        let tr: [[UInt32]] = [[0x848484, 0x8C8C8C, 0, 0, 0], [0x636363, 0x737373, 0x8C8C8C, 0, 0], [0xEFF7DE, 0xBDC6B5, 0xA5A59C, 0, 0],
                              [0xEFF7DE, 0xEFF7DE, 0xDEE7D6, 0xBDBDB5, 0xADADAD], [0xEFF7DE, 0xEFF7DE, 0xEFF7DE, 0xDEDECE, 0xBDBDBD]]
        let br: [[UInt32]] = [[0xEFF7DE, 0xEFF7DE, 0xEFF7DE, 0xDEDEDE, 0xC6C6C6], [0xEFF7DE, 0xEFF7DE, 0xE7E7E7, 0xD6D6D6, 0xC6C6C6],
                              [0xE7E7E7, 0xDEDEDE, 0xDEDEDE, 0xCECECE, 0xADADAD], [0xD6D6D6, 0xD6D6D6, 0xCECECE, 0xBDBDBD, 0x949494], [0xC6C6C6, 0xBDBDBD, 0xADADAD, 0, 0]]
        func put(_ m: [[UInt32]], _ x0: Int, _ y0: Int) {
            for (j, row) in m.enumerated() { for (i, v) in row.enumerated() where v != 0 { c.set(x0 + i, y0 + j, Px(rgb: v)) } }
        }
        put(tl, l, t); put(bl, l, btm - 4); put(tr, r - 4, t); put(br, r - 4, btm - 4)
        for y in (t + 5)...(btm - 5) { c.set(r - 1, y, Px.grey(0xDE)); c.set(r, y, Px.grey(0xC6)) }
    }

    /// Whether (x, dy) is on the slot's rim: shadowed above the wheel's middle, lit below it.
    private static func slotEdge(x: Int, dy: Double) -> Bool {
        let inner = (Double(x) / 14.5) * (Double(x) / 14.5) + (dy / 19) * (dy / 19)
        let outer = (Double(x + 1) / 14.5) * (Double(x + 1) / 14.5) + (dy / 19) * (dy / 19)
        return inner < 1 && outer >= 1
    }

    /// The wheel's slot at the left edge: the case darkened round it, a shadowed upper rim, a lit lower one.
    private static func wheelSlot(_ c: inout Canvas, b: Int) {
        let cy = 311 + b
        for y in (cy - 19)...(cy + 18) {
            let dy = Double(y - cy)
            c.set(0, y, Px.grey(0x9C)); c.set(1, y, Px.grey(0xC6)); c.set(2, y, Px.grey(y & 1 == 0 ? 0xA5 : 0xAD))
            for x in 3...16 where slotEdge(x: x, dy: dy) {
                let lit = dy > -6
                c.set(x, y, Px.grey(lit ? min(0xFF, 0xD6 + (dy + 6) * 2.5) : 0x52 + (dy + 19) * 2))
                if lit && x + 1 < 17 { c.set(x + 1, y, Px.grey(q5(0xD6 - max(0, -dy) * 2))) }
            }
        }
        c.set(0, cy - 20, Px.grey(0x63)); c.set(1, cy - 20, Px.grey(0x9C)); c.set(0, cy - 19, Px.grey(0x5A)); c.set(1, cy - 19, Px.grey(0x52))
        c.set(2, cy - 19, Px.grey(0x4A))
    }

    /// The speaker: a pale body and cone, shaded at the right, outlined dark at the top and left.
    private static func speaker(_ c: inout Canvas, b: Int) {
        for y in 304...317 {
            let half = Double(y) - 310.5
            for x in 19...29 {
                let inBody = x >= 20 && x <= 23 && y >= 308 && y <= 312
                let coneHalf = 1.0 + Double(x - 23) * 1.15
                let inCone = x >= 24 && abs(half) <= coneHalf
                guard inBody || inCone else { continue }
                let v: Double = x >= 29 ? 0xCE : (x == 28 ? 0xE7 : (half > 2.5 && x < 24 ? 0xD6 : (x & 1 == 0 ? 0xEF : 0xF7)))
                c.set(x, y + b, Px.grey(v))
            }
        }
        for (x, y) in [(19, 308), (19, 309), (19, 310), (19, 311), (20, 307), (21, 307), (22, 307), (23, 307), (24, 306), (25, 305), (26, 304)] {
            c.set(x, y + b, Px.grey(0x9C))
        }
    }

    /// Rows of the level wedge at column x (capture rows): it widens to the right.
    private static func wedgeSpan(_ x: Int) -> (Int, Int) {
        let f = Double(x - 32) / 16
        return (310 - Int((f * 5).rounded()), 311 + Int((f * 3.5).rounded()))
    }

    /// The level wedge: cream with pale olive between the bar places, a dark slope above, light below.
    private static func wedge(_ c: inout Canvas, b: Int) {
        for x in 31...48 {
            let (top, bottom) = wedgeSpan(max(32, x))
            for y in top...bottom { c.set(x, y + b, x >= 47 ? cream : (x % 3 == 1 ? wedgeBar : cream)) }
            c.set(x, top - 1 + b, Px.grey(q5(0x29 + Double(x - 31) * 4)))
            c.set(x, bottom + 1 + b, Px.grey(0xD6 + Double(x - 31)))
        }
    }

    /// The info and favourites pill at the right: a sunken capsule with two small round keys,
    /// greyed, since a stream has neither (Lastenheft: drawn as in the closed view, inactive).
    private static func pill(_ c: inout Canvas, b: Int) {
        let l = c.w - 54, r = c.w - 11, t = 303 + b, btm = 324 + b
        let rad = 11.0, midY = Double(t + btm) / 2
        for y in t...btm {
            for x in l...r {
                let ex = Double(x) < Double(l) + rad ? Double(l) + rad : (Double(x) > Double(r) - rad ? Double(r) - rad : Double(x))
                let d = hypot(Double(x) - ex, Double(y) - midY)
                guard d <= rad + 0.5 else { continue }
                let edge = d > rad - 1.5
                let v: Double = edge ? (Double(y) < midY - 3 ? 0x42 : (Double(y) > midY + 3 || Double(x) > Double(r) - 4 ? 0xD6 : 0x6B)) : 0x5A + max(0, Double(y - t) - 4) * 4
                c.set(x, y, Px.grey(q5(v)))
            }
        }
        for k in 0..<2 {
            let kx = Double(l + 12 + 20 * k), ky = midY - 0.5
            for y in Int(ky - 8)...Int(ky + 8) {
                for x in Int(kx - 8)...Int(kx + 8) {
                    let d = hypot(Double(x) - kx, Double(y) - ky)
                    guard d <= 7.5 else { continue }
                    let v: Double = d > 6.5 ? (Double(y) < ky ? 0x4A : 0xAD) : 0x6B - (Double(y) - ky) * 2
                    c.set(x, y, Px.grey(q5(v)))
                }
            }
            // "i" and the four favourites dots, light on the key.
            let g = Px.grey(0xBD)
            if k == 0 {
                for (dx, dy) in [(0, -4), (0, -1), (0, 0), (0, 1), (0, 2), (0, 3), (-1, -1), (-1, 3), (1, 3)] { c.set(Int(kx) + dx, Int(ky) + dy, g) }
            } else {
                for (dx, dy) in [(-2, -2), (1, -2), (-2, 1), (1, 1), (-1, -2), (2, -2), (-1, 1), (2, 1)] { c.set(Int(kx) + dx, Int(ky) + dy, g) }
            }
        }
    }

    /// A small bitmap, one character a pixel: # dark grey, + mid, W light; space lets the metal through.
    private static func bits(_ c: inout Canvas, _ rows: [String], _ x: Int, _ y: Int) {
        for (j, row) in rows.enumerated() {
            for (i, ch) in row.enumerated() {
                let v: Double
                switch ch { case "#": v = 0x84; case "+": v = 0xAD; case "W": v = 0xEF; default: continue }
                c.set(x + i, y + j, Px.grey(v))
            }
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if contains(.grip, p), let w = window {
            pressed = .grip; gripStart = (NSEvent.mouseLocation, w.frame); return
        }
        guard let hit = [Part.close, .play, .pause, .wheel, .track].first(where: { contains($0, p) && enabled($0) }) else {
            if p.y < 22 { titleBarMouseDown(event) }
            else if mediaRect.contains(p), event.clickCount == 2, !state.isWeb { controls?.toggleFullscreen() }
            else if !mediaRect.contains(p) { window?.performDrag(with: event) }   // the case is the handle
            return
        }
        pressed = hit; hover = hit
        switch hit {
        case .wheel: drag = (p.y, state.volume, false)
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
        case .wheel?:
            guard var d = drag else { return }
            // Up raises the volume, a pixel a step of 1/36; the ridges roll with the pointer.
            if abs(p.y - d.y) >= 1 { d.moved = true }
            drag = d
            if d.moved { setVolume(d.volume + Float(d.y - p.y) / 36) }
        case .track?: seek(toX: p.x)
        case let pr?:
            let h: Part? = contains(pr, p) ? pr : nil
            if h != hover { hover = h; needsDisplay = true }
        case nil: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; hover = nil; drag = nil; gripStart = nil; needsDisplay = true }
        guard let pr = pressed else { return }
        if pr == .wheel, let d = drag, !d.moved {
            // A click without a turn steps: above the wheel's middle louder, below it softer.
            setVolume(state.volume + (d.y < CGFloat(311 + b) ? 0.1 : -0.1)); return
        }
        guard hover == pr else { return }
        perform(pr)
    }

    private func perform(_ pr: Part) {
        switch pr {
        case .close: controls?.closePlayer()
        case .play: if !state.playing { controls?.togglePlay() }
        case .pause: if state.playing { controls?.togglePlay() }
        default: break
        }
    }

    private func setVolume(_ v: Float) {
        let v = max(0, min(1, v))
        state.volume = v            // the wheel answers at once; the session confirms it a moment later
        controls?.setVolume(v)
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - 63) / CGFloat(trackRight - 63))))
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    // MARK: Accessibility

    private var axParts: [Any] = []
    private lazy var volumeSlider = QT4Slider()
    private lazy var positionSlider = QT4Slider()
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "QuickTime Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? {
        let names: [(Part, String)] = [(.play, "Play, \(state.playing ? "playing" : "paused")"), (.pause, "Pause, \(state.playing ? "playing" : "paused")"),
                                       (.close, "Close")]
        axParts = names.filter { enabled($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        if enabled(.wheel) {
            volumeSlider.configure(in: self, label: "Volume", rect: rect(.wheel),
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

    private static let lcd = Px(rgb: 0xEFF7DE), lcdShade = Px(rgb: 0xC6CEBD)
    private static let cream = Px(rgb: 0xE7E7D6), wedgeBar = Px(rgb: 0xCECEBD)

    /// Thousands of colours: QuickTime's case art is 5 bits a channel, the low bits repeating the high.
    private static func q5(_ v: Double) -> Double { let v5 = Int(clampByte(v)) >> 3; return Double(v5 << 3 | v5 >> 2) }
    private static func clampByte(_ v: Double) -> Double { max(0, min(255, v.rounded())) }

    private static func hash(_ a: Int, _ b: Int, _ c: Int) -> Int {
        var h = UInt32(truncatingIfNeeded: a &* 374_761_393 &+ b &* 668_265_263 &+ c &* 1_274_126_177)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Int((h ^ (h >> 16)) & 0x7FFF_FFFF)
    }

    /// QuickTime's LCD figures, from the capture's 0, 1 and 3 and drawn alike for the rest.
    private static let digits: [[String]] = [
        [".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", "#...#", ".###."],
        ["..#..", ".##..", "#.#..", "..#..", "..#..", "..#..", "..#..", "#####"],
        [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
        [".###.", "#...#", "....#", "..##.", "....#", "....#", "#...#", ".###."],
        ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#.", "...#."],
        ["#####", "#....", "####.", "....#", "....#", "....#", "#...#", ".###."],
        ["..##.", ".#...", "#....", "####.", "#...#", "#...#", "#...#", ".###."],
        ["#####", "....#", "...#.", "...#.", "..#..", "..#..", ".#...", ".#..."],
        [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", "#...#", ".###."],
        [".###.", "#...#", "#...#", "#...#", ".####", "....#", "...#.", ".##.."]]

    /// The Apple at the lower left, pale on the lip with a darker outline at its upper left.
    private static let apple = [
        "          #W    ", "         +W     ", "        #W      ", "    #+++ ++#+   ",
        "   #WWWWWWWWWW+ ", "  #WWWWWWWWWWWW+", "  #WWWWWWWWWWW# ", "  #WWWWWWWWWW#  ",
        "  #WWWWWWWWWW+  ", "  #WWWWWWWWWW#  ", "  #WWWWWWWWWWW+ ", "  +WWWWWWWWWWWW+",
        "   +WWWWWWWWWWW#", "    WWWWWWWWWWW ", "    +WWWWWWWWW# ", "     +WW+#WW#+  "]
}

/// A slider VoiceOver can turn: the volume wheel and the position track.
private final class QT4Slider: NSAccessibilityElement {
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

/// The case's pixels, RGBA, row 0 at the top; untouched pixels stay transparent (the cut corners).
private struct Canvas {
    let w, h: Int
    var px: [UInt8]

    mutating func set(_ x: Int, _ y: Int, _ p: Px) {
        guard x >= 0, y >= 0, x < w, y < h else { return }
        let i = (y * w + x) * 4
        px[i] = p.r; px[i + 1] = p.g; px[i + 2] = p.b; px[i + 3] = 255
    }
    func rgb(_ x: Int, _ y: Int) -> UInt32 {
        guard x >= 0, y >= 0, x < w, y < h else { return 0 }
        let i = (y * w + x) * 4
        return UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2])
    }
    func grey(_ x: Int, _ y: Int) -> Double { Double(rgb(x, y) >> 8 & 0xFF) }

    var image: CGImage? {
        guard let data = CGDataProvider(data: Data(px) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
