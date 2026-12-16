import AppKit

/// Windows Media Player 7 (7.00.00.1440) on Windows Me in its default skin, Now Playing, measured
/// off a running copy (docs/reference/stream-player/originale/laufzeit/me-film.png, the window at
/// 678 × 528; me-inaktiv.png for the grey caption and menu, me-play-bereit / -gehalten.png for the
/// round button under the mouse and held). Full mode sits in an ordinary Windows Me window: the
/// 4-pixel frame, the 18-pixel caption and WMP's own 20-pixel menu bar, then the 670 × 482 skin
/// with the feature taskbar on the left, the black screen (video, playlist, status line) and the
/// transport below it. The skin's bitmap art (metal grain, the photos behind the taskbar entries,
/// the Windows Media logo) is not shipped: the metal is drawn as shapes with the colour ramps read off
/// the capture, and only the small glyphs (caption icon, spheres, speaker, wedge, thumbs, wind buttons,
/// full-screen button) travel as colour-reduced pixel strings, as WMP64Skin's do. Growing the window
/// grows the picture; the taskbar, the round buttons and the corners keep their size, the playlist and
/// the right-hand controls follow the right edge, the seek bar and the status line stretch.
final class WMP7Skin: StreamPlayerSkinView {
    private enum Part: Hashable {
        case minimize, maximize, close, menu(Int), play, stop, prev, rewind, forward, next, mute, volume, thumb, fullScreen, playlist, playlistOrb, shuffle
    }
    private var pressed: Part?
    private var hover: Part?
    private var hot: Part?        // under the mouse, nothing pressed: the round button turns blue
    private var dragging = false

    private static let menuTitles = ["File", "View", "Play", "Tools", "Help"]
    private static let menuX: [CGFloat] = [11, 38, 75, 106, 145]
    private static let taskbar = [("Now", "Playing"), ("Media", "Guide"), ("", "CD Audio"), ("Media", "Library"),
                                  ("Radio", "Tuner"), ("Portable", "Device"), ("Skin", "Chooser")]
    private let font = NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11)
    private let bold = NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11)
    private let big = NSFont(name: "Tahoma", size: 14) ?? .systemFont(ofSize: 14)

    // MARK: Geometry (window-relative, flipped, in the capture's pixels)

    /// How far the window has grown past the capture; the picture takes it all.
    private var dx: CGFloat { bounds.width - 678 }
    private var dy: CGFloat { bounds.height - 528 }

    override var mediaRect: NSRect { NSRect(x: 104, y: 84, width: max(0, 354 + dx), height: max(0, 353 + dy)) }
    /// The transport row (Play to Next) and the full-screen button side by side, the taskbar clear of the logo.
    override var minimumSize: NSSize { NSSize(width: 558, height: 498) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 324, height: size.height + 175) }

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var trackRect: NSRect { NSRect(x: 247, y: 470 + dy, width: 348 + dx, height: 4) }
    private var thumbRect: NSRect {
        let r = state.range ?? 0...1, f = r.upperBound > r.lowerBound ? (state.time - r.lowerBound) / (r.upperBound - r.lowerBound) : 0
        return NSRect(x: 247 + (CGFloat(max(0, min(1, f))) * (333 + dx)).rounded(), y: 466 + dy, width: 15, height: 13)
    }
    private var volumeThumb: NSRect {
        NSRect(x: 283 + (CGFloat(max(0, min(1, state.volume))) * 52).rounded(), y: 485 + dy, width: 10, height: 20)
    }
    private var playCenter: NSPoint { NSPoint(x: 149, y: 476 + dy) }

    private func rect(_ p: Part) -> NSRect {
        let W = bounds.width, b = dy
        switch p {
        case .minimize: return NSRect(x: W - 56, y: 6, width: 16, height: 14)
        case .maximize: return NSRect(x: W - 40, y: 6, width: 16, height: 14)
        case .close: return NSRect(x: W - 22, y: 6, width: 16, height: 14)
        case .menu(let i):
            let w = Self.menuTitles[i].size(withAttributes: [.font: font]).width
            return NSRect(x: Self.menuX[i] - 6, y: 23, width: w + 12, height: 18)
        case .play: return NSRect(x: playCenter.x - 28, y: playCenter.y - 28, width: 56, height: 56)
        case .stop: return NSRect(x: 188, y: 469 + b, width: 31, height: 40)
        case .prev: return NSRect(x: 368, y: 488 + b, width: 18, height: 17)
        case .rewind: return NSRect(x: 394, y: 489 + b, width: 16, height: 16)
        case .forward: return NSRect(x: 425, y: 489 + b, width: 15, height: 15)
        case .next: return NSRect(x: 449, y: 489 + b, width: 17, height: 15)
        case .mute: return NSRect(x: 249, y: 487 + b, width: 21, height: 20)
        case .volume: return NSRect(x: 281, y: 484 + b, width: 66, height: 22)
        case .thumb: return thumbRect
        case .fullScreen: return NSRect(x: 624 + dx, y: 473 + b, width: 32, height: 28)
        case .playlist: return NSRect(x: 459 + dx, y: 48, width: 175, height: 22)
        case .playlistOrb: return NSRect(x: 400 + dx, y: 48, width: 25, height: 24)
        case .shuffle: return NSRect(x: 429 + dx, y: 48, width: 25, height: 24)
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .prev, .rewind, .forward, .next, .thumb: return seekable
        case .play, .stop, .mute, .volume: return !state.isWeb
        default: return true
        }
    }

    // MARK: Colours (the capture ran at 16 bits; these are the values it rounds)

    static func rgb(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    private static let meFace = rgb(0xD4D0C8), meShadow = rgb(0x808080), meDark = rgb(0x404040)
    private static let metal = rgb(0x9C99A4), metalTop = rgb(0xB4B6BD), chassis = rgb(0x292C39)
    private static let green = rgb(0x00FF00)

    /// One colour per row (from `y` down) or per column (from `x` right) of a strip.
    private func ramp(_ c: [UInt32], x: CGFloat, y: CGFloat, length: CGFloat, vertical: Bool) {
        for (i, v) in c.enumerated() {
            let r = vertical ? NSRect(x: x, y: y + CGFloat(i), width: length, height: 1) : NSRect(x: x + CGFloat(i), y: y, width: 1, height: length)
            fill(r, Self.rgb(v))
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        drawWindowFrame()
        drawSkin()
    }

    /// Windows Me's own window round full mode: frame, gradient caption, the player's menu bar.
    private func drawWindowFrame() {
        let W = bounds.width, face = Self.meFace
        fill(bounds, face)
        bevel(bounds, tl: face, br: Self.meDark, innerTL: .white, innerBR: Self.meShadow)
        let ends = isFront ? [Self.rgb(0x0A246A), Self.rgb(0xA6CAF0)] : [Self.meShadow, Self.rgb(0xC0C0C0)]
        NSGradient(starting: ends[0], ending: ends[1])?.draw(in: NSRect(x: 4, y: 4, width: W - 8, height: 18), angle: 0)
        draw(Self.captionIcon, x: 6, y: 5)
        text("Windows Media Player", x: 25, baseline: 17, font: bold, color: isFront ? .white : face, width: W - 85)
        for p in [Part.minimize, .maximize, .close] { captionButton(p) }
        // WMP draws its own menu bar: greyed while the window is in the background (me-inaktiv.png).
        for (i, t) in Self.menuTitles.enumerated() {
            if pressed == .menu(i) { bevel(rect(.menu(i)), tl: Self.meShadow, br: .white) }
            let s = NSMutableAttributedString(string: t, attributes: [.font: font, .foregroundColor: isFront ? NSColor.black : Self.meShadow])
            s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: 1))
            s.draw(at: NSPoint(x: Self.menuX[i], y: 36 - font.ascender))
        }
    }

    private func drawSkin() {
        let W = bounds.width, H = bounds.height, b = dy, R = dx
        let skin = NSRect(x: 4, y: 42, width: W - 8, height: H - 46)
        drawCached("wmp7") { self.drawBody(skin) }
        drawScreen()
        drawTaskbar()
        drawTopControls()
        drawTransport()
        // The resize grip in the dark bottom-right corner: three white diagonals, grey at their sides.
        for k in [29, 23, 17] as [CGFloat] {
            var y = H - 6
            while W + H - k - y + 1 <= W - 5 {
                let x = W + H - k - y
                fill(NSRect(x: x - 1, y: y, width: 4, height: 1), Self.rgb(0xDEDEDE))
                fill(NSRect(x: x, y: y, width: 2, height: 1), .white)
                y -= 1
            }
        }
    }

    /// The chassis, the metal, the logo corner and the rims: everything of the skin that does not
    /// change while the window keeps its size.
    private func drawBody(_ skin: NSRect) {
        let W = bounds.width, H = bounds.height, b = dy, R = dx
        NSGraphicsContext.saveGraphicsState()
        skin.clip()
        fill(skin, Self.chassis)
        // The metal, one piece: round at the top left under the navy band, which it climbs out of
        // to the right, round again at the top right and bottom right, cut away for the logo corner.
        let metal = CGMutablePath()
        metal.move(to: CGPoint(x: 4, y: 88))
        metal.addCurve(to: CGPoint(x: 49, y: 55), control1: CGPoint(x: 4, y: 70), control2: CGPoint(x: 24, y: 55))   // a quarter ellipse
        metal.addLine(to: CGPoint(x: 318 + R, y: 55))   // the band ends where the right-hand part begins
        metal.addCurve(to: CGPoint(x: 356 + R, y: 42), control1: CGPoint(x: 336 + R, y: 55), control2: CGPoint(x: 338 + R, y: 42))
        metal.addArc(tangent1End: CGPoint(x: W - 4, y: 42), tangent2End: CGPoint(x: W - 4, y: 82), radius: 40)
        metal.addArc(tangent1End: CGPoint(x: W - 4, y: H - 4), tangent2End: CGPoint(x: W - 44, y: H - 4), radius: 42)
        metal.addLine(to: CGPoint(x: 4, y: H - 4))
        metal.closeSubpath()
        let logo = logoCorner()
        let shape = metal.subtracting(logo)
        // Along the top the navy band is a tube, light along its middle, bending round the metal's corner.
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 4, y: 42, width: 352 + R, height: 60).clip()
        halo(shape, [0x292831, 0x41485A, 0x52596A, 0x62657B, 0x6A6D83, 0x6A7183, 0x6A7183, 0x62697B, 0x52596A, 0x41445A, 0x293441, 0x101829, 0x000410])
        NSGraphicsContext.restoreGraphicsState()
        // Elsewhere the chassis blackens toward the skin's edge.
        for (i, v) in [0x000000, 0x0C1014, 0x181C20].enumerated() as EnumeratedSequence<[UInt32]> {
            Self.rgb(v).setStroke(); NSBezierPath(rect: skin.insetBy(dx: CGFloat(i) + 0.5, dy: CGFloat(i) + 0.5)).stroke()
        }
        // The metal: lighter above the screen, darkening into the chassis all round (5 pixels along
        // the top and the right, 6 at the left, 7 at the bottom).
        inset(shape, Self.metal, edge: [])
        NSGraphicsContext.saveGraphicsState()
        clip(shape)
        fill(NSRect(x: 4, y: 42, width: W - 8, height: 35), Self.metalTop)
        fill(NSRect(x: 4, y: 42, width: 100, height: 70), Self.metalTop)
        ramp([0xACAEB4, 0xA4A5AC], x: 104, y: 77, length: W - 108, vertical: true)
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 0, y: 112, width: W, height: H).clip()
        inset(shape, nil, edge: [0x202429, 0x313439, 0x4A4852, 0x626973, 0x83818B, 0x94959C])
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 30, y: 0, width: W, height: 112).clip()
        inset(shape, nil, edge: [0x393C41, 0x52555A, 0x7B7D83, 0x9C9DA4, 0xACAAB4])
        NSGraphicsContext.restoreGraphicsState()
        NSRect(x: 0, y: 0, width: 30, height: 112).clip()
        inset(shape, nil, edge: [0x182020, 0x393C41, 0x62656A, 0x83858B, 0xA4AAB4])
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        clip(shape)
        ramp([0x94959C, 0x7B8183, 0x5A6162, 0x414852, 0x292C39], x: W - 9, y: 112, length: H - 160, vertical: false)
        ramp([0x94959C, 0x83858B, 0x6A6973, 0x52505A, 0x393841, 0x202431, 0x181820], x: 4, y: H - 11, length: W - 8, vertical: true)
        NSGraphicsContext.restoreGraphicsState()
        // The logo corner: navy, darkest along the metal's edge.
        drawLogo(logo, b)
        // The black screen and the taskbar, each sunk, their shadow falling on the metal round them:
        // on the light metal above the ramp runs a pixel longer.
        let screen = screenPath(), strip = statusPath()
        let bar = CGPath(rect: CGRect(x: 4, y: 113, width: 95, height: 280), transform: nil)
        NSGraphicsContext.saveGraphicsState()
        clip(shape)
        let lit = NSBezierPath(rect: bounds)   // under the picture, left of the status line, the metal stays lit
        lit.append(NSBezierPath(rect: NSRect(x: 100, y: 438 + b, width: 68, height: 12))); lit.windingRule = .evenOdd; lit.addClip()
        for p in [screen, strip] { halo(p, [0x101018, 0x292831, 0x414041, 0x5A595A, 0x73717B, 0x8B8994]) }
        NSRect(x: 0, y: 0, width: W, height: 113).clip()
        halo(screen, [0x293039, 0x292C39, 0x313439, 0x41444A, 0x525962, 0x737983, 0x94999C, 0xACAAB4])
        halo(bar, [0x293039, 0x292C31, 0x313439, 0x41444A, 0x525962, 0x737983, 0x94959C, 0xA4AAB4, 0xACAEB4])
        NSGraphicsContext.restoreGraphicsState()
        ramp([0x39404A, 0x41444A, 0x4A4C52, 0x62656A, 0x7B7D83, 0x8B8D94, 0x94919C], x: 656 + R, y: 84, length: 356 + b, vertical: false)
        for p in [screen, strip] { NSGraphicsContext.current?.cgContext.addPath(p); NSColor.black.setFill(); NSGraphicsContext.current?.cgContext.fillPath() }
        fill(NSRect(x: 4, y: 113, width: 95, height: 280), Self.rgb(0x101410))
        fill(NSRect(x: 4, y: 113, width: 3, height: 280), .black)
        ramp([0x313439, 0x313839, 0x313839, 0x313039, 0x292C39], x: 99, y: 113, length: 324 + b, vertical: false)
        // The rims: between picture and playlist, under both, and under the taskbar.
        ramp([0x313839, 0x5A5D62, 0x313839], x: 458 + R, y: 84, length: 353 + b, vertical: false)
        ramp([0x313839, 0x5A5D62, 0x73717B], x: 102, y: 437 + b, length: 78, vertical: true)
        ramp([0x313839, 0x5A5D62, 0x313839], x: 180, y: 437 + b, length: 476 + R, vertical: true)
        ramp([0x5A5D62, 0x73757B, 0x8B898B], x: 4, y: 393, length: 95, vertical: true)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func clip(_ p: CGPath) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.addPath(p); ctx.clip()
    }

    /// Paints round `path` by distance: `ramp[0]` on the first pixel out, `ramp[1]` on the next.
    private func halo(_ path: CGPath, _ ramp: [UInt32]) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setLineJoin(.round)
        for (i, v) in ramp.enumerated().reversed() {
            ctx.addPath(path); ctx.setStrokeColor(Self.rgb(v).cgColor); ctx.setLineWidth(CGFloat(2 * (i + 1))); ctx.strokePath()
        }
    }

    /// Fills `path` with `colour` (nil keeps what is there), its outermost pixels taking `edge` from the outside in.
    private func inset(_ path: CGPath, _ colour: NSColor?, edge: [UInt32]) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        if let colour { ctx.addPath(path); ctx.setFillColor(colour.cgColor); ctx.fillPath() }
        ctx.setLineJoin(.round)
        for (i, v) in edge.enumerated().reversed() {
            ctx.addPath(path); ctx.setStrokeColor(Self.rgb(v).cgColor); ctx.setLineWidth(CGFloat(2 * (i + 1))); ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// The navy corner at the bottom left that carries the Windows Media logo; its edge follows the capture row by row.
    private func logoCorner() -> CGPath {
        let H = bounds.height, b = dy, p = CGMutablePath()
        p.move(to: CGPoint(x: 4, y: 428 + b))
        for (x, y) in Self.logoEdge { p.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(y) + b)) }
        p.addLine(to: CGPoint(x: 150, y: H - 4))
        p.addLine(to: CGPoint(x: 4, y: H - 4))
        p.closeSubpath()
        return p
    }

    /// Picture and playlist in one black field.
    private func screenPath() -> CGPath {
        CGPath(rect: CGRect(x: 104, y: 84, width: 552 + dx, height: 353 + dy), transform: nil)
    }

    /// The status line under the screen's rim, its ends curving away row by row.
    private func statusPath() -> CGPath {
        let b = dy, R = dx, p = CGMutablePath()
        p.move(to: CGPoint(x: CGFloat(Self.statusLeft[0]), y: 440 + b))
        for (i, l) in Self.statusLeft.enumerated() { p.addLine(to: CGPoint(x: CGFloat(l), y: 441 + b + CGFloat(i))) }
        for (i, r) in Self.statusRight.enumerated().reversed() { p.addLine(to: CGPoint(x: CGFloat(r + 1) + R, y: 441 + b + CGFloat(i))) }
        p.addLine(to: CGPoint(x: CGFloat(Self.statusRight[0] + 1) + R, y: 440 + b))
        p.closeSubpath()
        return p
    }

    /// The logo corner: navy, lit at the left, darkening toward the metal and the bottom, the
    /// Windows Media logo embossed in it (two windows behind a third with the flag, the name boxed under them).
    private func drawLogo(_ corner: CGPath, _ b: CGFloat) {
        let H = bounds.height
        NSGraphicsContext.saveGraphicsState()
        clip(corner)
        NSGradient(starting: Self.rgb(0x6E7080), ending: Self.rgb(0x2A2D38))?.draw(from: NSPoint(x: 24, y: 0), to: NSPoint(x: 100, y: 0), options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
        NSGradient(starting: Self.rgb(0x1C212E).withAlphaComponent(0), ending: Self.rgb(0x1C212E))?
            .draw(from: NSPoint(x: 0, y: H - 26), to: NSPoint(x: 0, y: H - 6), options: [.drawsAfterEndingLocation])
        NSGraphicsContext.restoreGraphicsState()
        inset(corner, nil, edge: [0x0A0F15, 0x13161E, 0x1A1F25, 0x22252F])
        let light = Self.rgb(0x8B8D9C), dark = Self.rgb(0x2A2C3C)
        func box(_ r: NSRect) { bevel(r, tl: light, br: light); bevel(r.insetBy(dx: 1, dy: 1), tl: dark, br: dark) }
        box(NSRect(x: 23, y: 475 + b, width: 13, height: 19))
        box(NSRect(x: 35, y: 470 + b, width: 11, height: 15))
        fill(NSRect(x: 44, y: 463 + b, width: 32, height: 27), light)
        fill(NSRect(x: 46, y: 465 + b, width: 28, height: 23), dark)
        for (x, y) in [(50, 468), (58, 467), (50, 476), (58, 475)] as [(CGFloat, CGFloat)] {   // the flag, dotted
            for j in stride(from: 0, to: 6, by: 2) { for i in stride(from: CGFloat(j / 2).truncatingRemainder(dividingBy: 2), to: 7, by: 2) {
                fill(NSRect(x: x + i, y: y + b + CGFloat(j), width: 1, height: 1), light)
            } }
        }
        box(NSRect(x: 27, y: 485 + b, width: 22, height: 17))
        text("Windows", x: 31, baseline: 499 + b, font: NSFont(name: "Tahoma-Bold", size: 12), color: dark)
        text("Windows", x: 30, baseline: 498 + b, font: NSFont(name: "Tahoma-Bold", size: 12), color: light)
        text("Media", x: 51, baseline: 504 + b, font: NSFont(name: "Tahoma-Bold", size: 9), color: light)
    }

    /// The black screen's contents: status line, and the playlist with the stream as its one entry.
    private func drawScreen() {
        let b = dy, R = dx
        draw(Self.globeBits, x: 200, y: 443 + b)
        text(statusText, x: 224, baseline: 453 + b, color: Self.green, width: 340 + R)
        text(timeText, x: 608 + R, baseline: 453 + b, color: Self.green, alignRight: true)
        let row = NSRect(x: 463 + R, y: 86, width: 192, height: 14)
        fill(row, Self.rgb(0x181818))
        for x in stride(from: Int(row.minX), to: Int(row.maxX), by: 2) {   // the dotted focus frame
            fill(NSRect(x: CGFloat(x) + 1, y: row.minY, width: 1, height: 1), Self.rgb(0xE6E2E6))
            fill(NSRect(x: CGFloat(x), y: row.maxY - 1, width: 1, height: 1), Self.rgb(0xE6E2E6))
        }
        for y in stride(from: Int(row.minY), to: Int(row.maxY), by: 2) {
            fill(NSRect(x: row.minX, y: CGFloat(y) + 1, width: 1, height: 1), Self.rgb(0xE6E2E6))
            fill(NSRect(x: row.maxX - 1, y: CGFloat(y), width: 1, height: 1), Self.rgb(0xE6E2E6))
        }
        text(state.title, x: 466 + R, baseline: 97, color: Self.green, width: 140)
        text(durationText, x: 650 + R, baseline: 97, color: Self.green, alignRight: true)
    }

    /// The feature taskbar: Now Playing chosen, the guide, CD, library, radio, device and skin pages
    /// out of reach. The photographs behind each entry are not reproduced, only their light: bright at
    /// the left, falling into shadow at the right and toward the foot.
    private func drawTaskbar() {
        func stops(_ v: [(CGFloat, UInt32)]) -> NSGradient? {
            NSGradient(colors: v.map { Self.rgb($0.1) }, atLocations: v.map { ($0.0 - 9) / 89 }, colorSpace: .sRGB)
        }
        let blue = stops([(9, 0x5A5BC7), (30, 0x6B6ECD), (45, 0x4A4CB0), (60, 0x2A3090), (75, 0x1C2060), (90, 0x101444), (98, 0x0D1033)])
        let grey = stops([(9, 0xDDDDDD), (30, 0xC0C0C0), (50, 0xA8A8A8), (70, 0x8A8A8A), (85, 0x606260), (90, 0x4A4D4A), (98, 0x383B38)])
        let foot = NSGradient(starting: NSColor.black.withAlphaComponent(0), ending: NSColor.black.withAlphaComponent(0.35))
        for (i, (l1, l2)) in Self.taskbar.enumerated() {
            let y = 113 + CGFloat(i) * 40
            let r = NSRect(x: 9, y: y, width: 89, height: 39)
            (i == 0 ? blue : grey)?.draw(in: r, angle: 0)
            foot?.draw(in: NSRect(x: 9, y: y + 30, width: 89, height: 9), angle: 90)
            if i > 0 { fill(NSRect(x: 9, y: y, width: 89, height: 1), Self.rgb(0xBDBEBD).withAlphaComponent(0.6)) }
            fill(NSRect(x: 9, y: y + 39, width: 89, height: 1), .black)
            // Only Now Playing leads anywhere; the others keep their place, their names dimmed.
            let ink = i == 0 ? NSColor.white : NSColor.white.withAlphaComponent(0.55)
            text(l1, x: 89, baseline: y + 23, font: big, color: ink, alignRight: true, heavy: true)
            text(l2, x: 89, baseline: y + 35, font: big, color: ink, alignRight: true, heavy: true)
        }
    }

    /// Above the playlist: the equaliser, playlist and shuffle spheres and the playlist chooser, which
    /// here lists the channels. The playlist sphere opens that list too and shuffle tunes to a channel
    /// at random; the equaliser has nothing to show, as RetroMac has none.
    private func drawTopControls() {
        draw(Self.sphereBits, x: 372 + dx, y: 46)
        let combo = rect(.playlist)
        fill(combo, .white)
        bevel(combo, tl: Self.meShadow, br: .white, innerTL: Self.meDark, innerBR: Self.meFace)
        let arrow = NSRect(x: combo.maxX - 18, y: combo.minY + 2, width: 16, height: 18)
        let down = sunk(.playlist)
        fill(arrow, Self.meFace)
        if down { bevel(arrow, tl: Self.meShadow, br: Self.meShadow) }
        else { bevel(arrow, tl: Self.meFace, br: Self.meDark, innerTL: .white, innerBR: Self.meShadow) }
        let o: CGFloat = down ? 1 : 0
        for j in 0..<4 { fill(NSRect(x: arrow.minX + 4 + CGFloat(j) + o, y: arrow.minY + 7 + CGFloat(j) + o, width: CGFloat(7 - 2 * j), height: 1), .black) }
        draw(Self.playlistBits, x: combo.minX + 3, y: combo.minY + 3)
        text(state.title, x: combo.minX + 22, baseline: combo.minY + 16, width: combo.width - 42)
    }

    private func drawTransport() {
        let b = dy
        let o: CGFloat = sunk(.fullScreen) ? 1 : 0
        draw(Self.fullScreenBits, x: 629 + dx + o, y: 475 + b + o)
        guard !state.isWeb else { return }   // a web page brings its own controls: only the metal stays
        playButton()
        stopButton()
        // The seek bar, only when there is somewhere to go; the metal stays where it was.
        if seekable {
            let t = trackRect
            fill(NSRect(x: t.minX + 1, y: t.minY, width: t.width - 1, height: 1), Self.rgb(0x7B7983))
            fill(NSRect(x: t.minX + 1, y: t.minY + 1, width: t.width - 1, height: 3), Self.rgb(0xF6F2F6))
            ramp([0x6A696A, 0x4A4852, 0x4A4852, 0x4A4852], x: t.minX, y: t.minY, length: 1, vertical: true)
            fill(NSRect(x: t.minX + 1, y: t.maxY, width: t.width - 1, height: 1), Self.rgb(0xB4B2B4))
            draw(Self.seekThumbBits, x: thumbRect.minX, y: thumbRect.minY)
        }
        // Volume: the speaker, the sunken wedge rising to the right, the upright thumb.
        let m: CGFloat = sunk(.mute) ? 1 : 0
        draw(Self.speakerBits, x: 251 + m, y: 488 + b + m)
        if state.muted {   // the waves give way to a cross
            fill(NSRect(x: 262 + m, y: 489 + b + m, width: 7, height: 15), Self.metal)
            for i in 0..<5 {
                fill(NSRect(x: 263 + m + CGFloat(i), y: 494 + b + m + CGFloat(i), width: 1, height: 1), Self.rgb(0x4A484A))
                fill(NSRect(x: 267 + m - CGFloat(i), y: 494 + b + m + CGFloat(i), width: 1, height: 1), Self.rgb(0x4A484A))
            }
        }
        draw(Self.wedgeBits, x: 281, y: 485 + b)
        if enabled(.volume) { draw(Self.volumeThumbBits, x: volumeThumb.minX, y: volumeThumb.minY) }
        // Previous, rewind, forward, next; faded when there is nothing to wind.
        for (p, bits) in [(Part.prev, Self.navPrev), (.rewind, Self.navRewind), (.forward, Self.navForward), (.next, Self.navNext)] {
            let r = rect(p), o: CGFloat = sunk(p) ? 1 : 0
            draw(bits, x: r.minX + o, y: r.minY + o, alpha: enabled(p) ? 1 : 0.35)
        }
    }

    private func sunk(_ p: Part) -> Bool { pressed == p && hover == p }

    /// The big round button, Pause while playing and Play otherwise, sunk in its ring: grey at rest,
    /// blue under the mouse, deep blue held (me-play-bereit / -gehalten.png).
    private func playButton() {
        let c = playCenter, b = dy
        NSGradient(starting: Self.rgb(0x9C99A4), ending: Self.rgb(0xCDCACD))?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: c.x - 34, y: c.y - 34, width: 68, height: 68)), angle: 45)
        NSGradient(starting: Self.rgb(0x7B7983), ending: Self.rgb(0xBDBABD))?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: c.x - 30, y: c.y - 30, width: 59, height: 59)), angle: 45)
        let down = sunk(.play), lit = hot == .play && pressed == nil && enabled(.play)
        let face: [UInt32] = down ? [0xA4A1B4, 0x202050] : lit ? [0xB6B4D5, 0x5A5998] : [0xD5D2D5, 0x737173]
        NSGradient(starting: Self.rgb(face[0]), ending: Self.rgb(face[1]))?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: c.x - 27, y: c.y - 27, width: 54, height: 54)), angle: 45)
        if state.playing && !state.isWeb {
            // Two bars, light at the top, each with a dark right edge and foot; held, the light swaps.
            for (x, w, top, bottom) in [(139.0, 7.0, 0xEEEAEE, 0x838183), (148, 8, 0xCDCACD, 0x5A595A)] as [(CGFloat, CGFloat, UInt32, UInt32)] {
                let bar = NSRect(x: x, y: 462 + b, width: w, height: 25)
                NSGradient(starting: Self.rgb(down ? bottom : top), ending: Self.rgb(down ? top : bottom))?.draw(in: bar, angle: 60)
                fill(NSRect(x: bar.maxX, y: bar.minY + 1, width: 1, height: bar.height + 1), Self.rgb(0x393839))
                fill(NSRect(x: bar.minX + 1, y: bar.maxY, width: bar.width, height: 1), Self.rgb(0x393839))
            }
        } else {
            // The triangle: a pale upper face over a dark lower edge, swapped while held.
            let t = NSBezierPath()
            t.move(to: NSPoint(x: 137, y: 460 + b)); t.line(to: NSPoint(x: 170, y: 476 + b)); t.line(to: NSPoint(x: 137, y: 492 + b)); t.close()
            let tint: [UInt32] = down ? [0x414062, 0x7675AC] : lit ? [0xEEEAF6, 0x5858A4] : [0xE6E2E6, 0x5E5C5E]
            NSGradient(starting: Self.rgb(tint[0]), ending: Self.rgb(tint[1]))?.draw(in: t, angle: 90)
        }
    }

    /// Stop: a small oval leaning left in its own ring, the square glyph with its shadow.
    private func stopButton() {
        let b = dy, down = sunk(.stop)
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: 203, yBy: 489 + b); t.rotate(byDegrees: -14); t.concat()
        NSGradient(starting: Self.rgb(0xA4A1AC), ending: Self.rgb(0xCDCACD))?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: -17, y: -23, width: 34, height: 46)), angle: 45)
        NSGradient(starting: Self.rgb(0x6A6973), ending: Self.rgb(0xC5C2C5))?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: -15, y: -20.5, width: 29, height: 40)), angle: 45)
        NSGradient(starting: Self.rgb(down ? 0x8B8994 : 0xD5D2D5), ending: Self.rgb(down ? 0xD5D2D5 : 0x8B8994))?
            .draw(in: NSBezierPath(ovalIn: NSRect(x: -13.5, y: -18.5, width: 27, height: 37)), angle: 45)
        NSGraphicsContext.restoreGraphicsState()
        let o: CGFloat = down ? 1 : 0
        let sq = NSRect(x: 196 + o, y: 479 + b + o, width: 13, height: 14)
        NSGradient(starting: Self.rgb(0xF6F2F6), ending: Self.rgb(0xA4A1AC))?.draw(in: sq, angle: 45)
        fill(NSRect(x: sq.maxX, y: sq.minY + 2, width: 1, height: sq.height), Self.rgb(0x4A4852))
        fill(NSRect(x: sq.minX + 1, y: sq.maxY, width: sq.width, height: 1), Self.rgb(0x4A4852))
    }

    // MARK: Pieces

    /// A small picture from the capture: one character a pixel, its colour from `palette`
    /// (the character, then RRGGBB); a space lets the metal through.
    private struct Bitmap { let palette: String; let rows: [String] }
    /// The speaker by itself, for the Superbar's player card.
    static let speaker = NSImage(size: NSSize(width: speakerBits.rows[0].count, height: speakerBits.rows.count), flipped: true) { _ in
        draw(speakerBits, x: 0, y: 0); return true
    }
    private func draw(_ b: Bitmap, x: CGFloat, y: CGFloat, alpha: CGFloat = 1) { Self.draw(b, x: x, y: y, alpha: alpha) }
    private static func draw(_ b: Bitmap, x: CGFloat, y: CGFloat, alpha: CGFloat = 1) {
        var colours: [Character: NSColor] = [:]
        for entry in b.palette.split(separator: " ") {
            colours[entry.first!] = Self.rgb(UInt32(entry.dropFirst(), radix: 16) ?? 0).withAlphaComponent(alpha)
        }
        for (j, row) in b.rows.enumerated() {
            for (i, ch) in row.enumerated() where ch != " " {
                colours[ch]?.setFill()
                NSRect(x: x + CGFloat(i), y: y + CGFloat(j), width: 1, height: 1).fill(using: .sourceOver)
            }
        }
    }

    private func captionButton(_ p: Part) {
        let r = rect(p), down = pressed == p && hover == p, o: CGFloat = down ? 1 : 0
        fill(r, Self.meFace)
        if down { bevel(r, tl: Self.meDark, br: .white, innerTL: Self.meShadow, innerBR: Self.meFace) }
        else { bevel(r, tl: .white, br: Self.meDark, innerTL: Self.meFace, innerBR: Self.meShadow) }
        switch p {
        case .minimize: fill(NSRect(x: r.minX + 4 + o, y: r.minY + 9 + o, width: 6, height: 2), .black)
        case .maximize:
            let f = NSRect(x: r.minX + 3 + o, y: r.minY + 2 + o, width: 9, height: 9)
            fill(NSRect(x: f.minX, y: f.minY, width: f.width, height: 2), .black)
            NSColor.black.setStroke(); NSBezierPath(rect: f.insetBy(dx: 0.5, dy: 0.5)).stroke()
        default:
            for i in 0..<7 {
                fill(NSRect(x: r.minX + 4 + CGFloat(i) + o, y: r.minY + 3 + CGFloat(i) + o, width: 2, height: 1), .black)
                fill(NSRect(x: r.minX + 10 - CGFloat(i) + o, y: r.minY + 3 + CGFloat(i) + o, width: 2, height: 1), .black)
            }
        }
    }

    /// WMP 7's status line: the stream's state, or what went wrong.
    private var statusText: String {
        if !state.status.isEmpty { return state.status }
        if state.isWeb { return state.title }
        if !state.playing { return "Paused" }
        return "Playing"
    }

    private func mmss(_ s: Double) -> String { let t = max(0, Int(s)); return String(format: "%02d:%02d", t / 60, t % 60) }
    private var timeText: String {
        if state.isWeb { return "" }
        guard seekable, let r = state.range else { return mmss(state.time) }
        return mmss(state.time - r.lowerBound)
    }
    /// The playlist shows a clip's length as m:ss; a live stream has none.
    private var durationText: String {
        guard seekable, let r = state.range else { return "" }
        let t = Int(r.upperBound - r.lowerBound)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    /// One line on a baseline.
    private func text(_ s: String, x: CGFloat, baseline: CGFloat, font f: NSFont? = nil, color: NSColor = .black,
                      width: CGFloat = 1000, alignRight: Bool = false, heavy: Bool = false) {
        guard !s.isEmpty else { return }
        let f = f ?? font, para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .paragraphStyle: para]
        if heavy { attrs[.strokeWidth] = -5; attrs[.strokeColor] = color }   // the skin's two-pixel strokes
        let w = min(width, (s as NSString).size(withAttributes: attrs).width + 1)
        let r = NSRect(x: alignRight ? x - w : x, y: baseline - f.ascender, width: max(0, w), height: f.ascender - f.descender)
        (s as NSString).draw(in: r, withAttributes: attrs)
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let h = part(at: convert(event.locationInWindow, from: nil))
        if h != hot { hot = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { if hot != nil { hot = nil; needsDisplay = true } }

    private func part(at p: NSPoint) -> Part? {
        var parts: [Part] = [.minimize, .maximize, .close, .stop, .prev, .rewind, .forward, .next, .mute, .volume, .fullScreen, .playlist, .playlistOrb, .shuffle]
        parts += Self.menuTitles.indices.map { Part.menu($0) }
        if seekable { parts.insert(.thumb, at: 0) }
        // The round buttons answer only inside their circles.
        let c = playCenter
        if hypot(p.x - c.x, p.y - c.y) <= 28, enabled(.play) { return .play }
        return parts.first { rect($0).contains(p) && enabled($0) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let hit = part(at: p) else {
            if p.y < 22 { titleBarMouseDown(event) }
            else if seekable, trackRect.insetBy(dx: 0, dy: -5).contains(p) { seek(toX: p.x); dragging = true; pressed = .thumb }
            else if mediaRect.contains(p), event.clickCount == 2 { controls?.toggleFullscreen() }
            return
        }
        if case .menu(let i) = hit { openMenu(i); return }
        if hit == .playlist || hit == .playlistOrb { openChannels(); return }
        if hit == .shuffle { shuffle(); return }
        pressed = hit; hover = hit
        if hit == .rewind || hit == .forward { pressScan(hit == .rewind ? -1 : 1) }
        if hit == .thumb { dragging = true }
        if hit == .volume { dragging = true; setVolume(atX: p.x) }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if dragging { if pressed == .volume { setVolume(atX: p.x) } else { seek(toX: p.x) }; return }
        guard let pr = pressed else { return }
        let inside = pr == .play ? hypot(p.x - playCenter.x, p.y - playCenter.y) <= 28 : rect(pr).contains(p)
        let h: Part? = inside ? pr : nil
        if h != hover { hover = h; needsDisplay = true; if h == nil { endScan() } }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; hover = nil; dragging = false; needsDisplay = true }
        guard !endScan(), let pr = pressed, hover == pr, !dragging else { return }
        perform(pr)
    }

    private func perform(_ pr: Part) {
        let c = controls, r = state.range
        switch pr {
        case .close: c?.closePlayer()
        case .minimize: c?.minimizePlayer()
        case .maximize, .fullScreen: c?.toggleFullscreen()
        case .play: c?.togglePlay()
        case .stop: c?.stop()
        case .prev: if let r { c?.seek(to: r.lowerBound) }
        case .next: if let r { c?.seek(to: r.upperBound) }
        case .rewind: c?.step(-10)
        case .forward: c?.step(10)
        case .mute: c?.toggleMute()
        case .playlist, .playlistOrb: openChannels()
        case .shuffle: shuffle()
        default: break
        }
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - 254) / (333 + dx))))   // the thumb's centre over the track
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    private func setVolume(atX x: CGFloat) {
        controls?.setVolume(Float(max(0, min(1, (x - 288) / 52))))
    }

    /// The playlist chooser lists the channels: the stream's playlist, as far as RetroMac has one.
    private func openChannels() {
        guard let c = controls else { return }
        let r = rect(.playlist)
        c.channelMenu().popUp(positioning: nil, at: NSPoint(x: r.minX, y: r.maxY), in: self)
        needsDisplay = true
    }

    /// Shuffle over the channels, the stream's playlist: a channel other than this one, at random.
    private func shuffle() {
        guard let menu = controls?.channelMenu() else { return }
        let others = menu.items.indices.filter { menu.items[$0].state != .on }
        if let i = others.randomElement() { menu.performActionForItem(at: i) }
    }

    /// WMP 7's menus, cut down to what a stream can do; Tools and About stay greyed.
    private func openMenu(_ i: Int) {
        guard let c = controls else { return }
        let menu = NSMenu()
        func item(_ t: String, _ key: String = "", enabled: Bool = true, _ run: @escaping () -> Void = {}) {
            let a = MenuAction(run)
            let it = NSMenuItem(title: t, action: #selector(MenuAction.run(_:)), keyEquivalent: key)
            it.target = a; it.representedObject = a; it.isEnabled = enabled
            menu.addItem(it)
        }
        menu.autoenablesItems = false
        switch Self.menuTitles[i] {
        case "File":
            let ch = NSMenuItem(title: "Channel", action: nil, keyEquivalent: ""); ch.submenu = c.channelMenu(); menu.addItem(ch)
            menu.addItem(.separator())
            item("Exit", "w") { c.closePlayer() }
        case "View": item("Full Screen", "f") { c.toggleFullscreen() }
        case "Play":
            item(state.playing ? "Pause" : "Play", " ", enabled: !state.isWeb) { c.togglePlay() }
            item("Stop", enabled: !state.isWeb) { c.stop() }
            menu.addItem(.separator())
            item("Volume Up", enabled: !state.isWeb) { c.setVolume(min(1, self.state.volume + 0.1)) }
            item("Volume Down", enabled: !state.isWeb) { c.setVolume(max(0, self.state.volume - 0.1)) }
            item(state.muted ? "Unmute" : "Mute", enabled: !state.isWeb) { c.toggleMute() }
        case "Tools": item("Options…", enabled: false); item("Skin Chooser", enabled: false)
        default: item("About Windows Media Player", enabled: false)
        }
        if state.failed { menu.addItem(.separator()); item("Try Again") { c.retry() } }
        pressed = .menu(i); display()
        menu.popUp(positioning: nil, at: NSPoint(x: rect(.menu(i)).minX, y: rect(.menu(i)).maxY), in: self)
        pressed = nil; needsDisplay = true
    }

    // MARK: Accessibility

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Windows Media Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? {
        let on = { (b: Bool) in b ? "on" : "off" }
        let names: [(Part, String)] = [(.play, state.playing ? "Pause" : "Play"), (.stop, "Stop"),
                                       (.prev, "Previous"), (.rewind, "Rewind"), (.forward, "Fast Forward"), (.next, "Next"),
                                       (.mute, "Mute, \(on(state.muted))"), (.fullScreen, "Full Screen"), (.playlist, "Channels"),
                                       (.playlistOrb, "Playlist"), (.shuffle, "Shuffle"),
                                       (.minimize, "Minimize"), (.maximize, "Maximize"), (.close, "Close")]
        axParts = names.filter { enabled($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        if enabled(.volume) {
            axParts.append(AccessibleHotspot.make(in: self, label: "Volume, \(Int((state.volume * 100).rounded())) percent", rect: rect(.volume), role: .slider) {})
        }
        if seekable {
            axParts.append(AccessibleHotspot.make(in: self, label: "Position, \(timeText) of \(durationText)", rect: trackRect, role: .slider) {})
        }
        return axParts + (media.accessibilityChildren() ?? [])
    }

    // MARK: Curves from the capture

    /// The logo corner's edge against the metal, (x, y) down from the left edge, read off the capture.
    private static let logoEdge: [(Int, Int)] = [(4, 428), (9, 436), (13, 440), (20, 443), (30, 445), (45, 446), (60, 446), (69, 446), (72, 448), (75, 450), (77, 452), (79, 454), (81, 456), (83, 458), (84, 460), (85, 462), (86, 464), (87, 466), (87, 468), (88, 470), (89, 472), (90, 474), (91, 476), (91, 478), (92, 480), (93, 482), (93, 484), (94, 486), (94, 488), (95, 490), (95, 492), (96, 494), (96, 496), (97, 498), (98, 500), (98, 502), (100, 504), (101, 506), (103, 508), (106, 510), (109, 512), (112, 514), (117, 516), (123, 518)]
    /// Left and right ends of the status line's 19 rows, where its corners curve away.
    private static let statusLeft = [180, 181, 182, 184, 185, 186, 187, 188, 190, 191, 192, 194, 195, 197, 200, 202, 204, 208, 213]
    private static let statusRight = [649, 648, 647, 646, 645, 644, 642, 641, 640, 638, 636, 634, 632, 630, 628, 625, 622, 619, 615]

    // MARK: Bitmaps from the capture (laufzeit/me-film.png; colour-reduced, the metal left out)

    private static let navPrev = Bitmap(palette: "#CDCACD AD5D2D5 B6A696A CE6E2E6 D8B898B EDEDADE FB4B2B4 GC5C2C5 H838183 IBDBABD J5A595A K83818B LACAAAC M737173 N4A484A O7B797B P626162 QB4B2BD R8B818B SBDBAC5 T6A6973 UC5BABD VC5C2CD W525052 X73717B", rows: [
        "GQ                ", "CFK           I#I ", "CDB         SAA#LJ", "CDB      LVEEEAADN", "CDB    L#ECCCEA#OW", "CDB   GAECCCEAA#BP", 
        "CDB I#AEEEEEEAAIJT", "CDMGG#AAAAEAAAAFJO", "CDMFG###AAAAA##FJH", "CDBDDF#########FJK", "CDB HBRF####GGGFPH", "CDB   HBDFGGGUIFBO", 
        "CDB     KBHLIIIFMB", "CDB       HBH FLHJ", " NB         KBM HN", "              KBJN", "                HX"])
    private static let navRewind = Bitmap(palette: "#D5D2D5 ACDCACD BDEDADE CB4B2B4 D838183 EC5C2C5 F6A696A G5A595A HBDBABD IE6E2E6 J8B898B KACAAAC L7B797B M4A484A N83818B OACAAB4 P737173 QBDBAC5 RC5C2CD S626162 T525052 U6A6973 V8B818B WC5BABD", rows: [
        "            QAH ", "          Q##AKG", "        RBBB##JM", "     KRBIIIB#ALT", "    E#BIIIB##AFS", "  HA#BBBBBB##HGU", 
        "OEEA####B####CGL", "OCEAAA#####AACGD", " JJCAAAAAAAAACGD", "  DFVCAAAAEEECSD", "    NFJCEEEWHCFL", "      DFDKHHHCPF", 
        "        NFD CKDG", "          NFP DM", "            JFGM", "              DL"])
    private static let navForward = Bitmap(palette: "#C5C2C5 ACDCACD BDEDADE CE6E2E6 DD5D2D5 EBDBABD F7B797B GACAAAC HB4B2B4 I6A696A J737173 K5A595A L8B898B M525052 N8B8994 OB4B2BD P83817B QC5C2CD R626162 SDEE2DE TCDCAC5 UD5D2DE V6A616A WDEDAE6 XACAAB4 Y62616A Z73717B", rows: [
        "#E             ", "BCDO           ", "BCCBDH         ", "DCCCWDAH       ", "ACCCSBDA#X     ", "#CCBBDDA#EH    ", 
        "EBCBBDA##HG    ", "EBBUDAA#EG LPFN", "GBDDAA#EHG FKMF", "GBDAA#EOGLIMIN ", "#AAT##H JKI    ", "#AQ#E FRJ      ", 
        "##E PYZ        ", "# FVF          ", " IF            "])
    private static let navNext = Bitmap(palette: "#E6E2E6 AC5C2C5 B6A696A CCDCACD DDEDADE E8B898B FD5D2D5 GBDBABD H7B797B IACAAAC JB4B2B4 KB4B2BD L737173 M83817B N525052 O5A595A PC5C2CD Q83818B R949194 SDEE2DE TCDCAC5 U626162 VD5D2DE W62616A XDEDAE6 Y6A6973 Z6A6162 aACAAB4 b4A484A", rows: [
        "AG            AK ", "D#FK          #JQ", "D##DFK        #EB", "F###XFCJ      #EB", "C###SDFCAa    #EB", "A##DDFFCAGJ   #EB", 
        "GD#DDFCAAJI   DEB", "GDDVFCCAGI EMHFEB", "IDFFCCAGJI HONCEB", "IDFCCAGKIEBNBR#EB", "ACCTAAJ LOY   #EB", "ACPAG HUL     #EB", 
        "AAG MWH       #EB", "A HZH         #EB", " BH            bB"])
    private static let speakerBits = Bitmap(palette: "#DEDADE A7B7983 B83818B C838183 DACAAAC EE6E2E6 F7B797B G949194 HACAAB4 ID5D2D5 J737173 K8B898B L73717B M626162 NBDBABD OB4B2B4 P6A696A Q6A6973 R8B8994 SCDCACD TC5C2C5 UA4A1B4 VCDCAD5 WEEEAEE X62616A YD5D2CD ZE6E2EE aF6F2F6 bDEDAE6 c8B899C d5A595A eC5C2CD fBDBAB4 gBDBAC5 hE6E2DE i5A5962 jF6F2EE", rows: [
        "         G  D    ", "       HBCG      ", "      HKJ GB  #T ", "      APC  BD#h  ", "     AMFGO RE#AA ", " BPMLPFG T KTAF  ", 
        " FCCPF DT#DQJA   ", " F  PKNSIEDA     ", " BOOJ #IIED EE##g", "cGYSCf#I#EHJKACBR", " KVeANW##EOLBBBK ", " LQJXBIEEWD #H   ", 
        " LdQBMLSZjDFE#   ", "DRGH  MJSaNXCIbD ", "     H MF#NAACVN ", "      U iCOR AQA ", "       U QC      ", "          R      "])
    private static let fullScreenBits = Bitmap(palette: "#DEDEDE A7B8183 BFFFFFF C8B9194 D83858B E838183 FB4B6B4 G626162 HBDBEBD IACAEB4 J94919C KB4B6BD L525052 MB4B2B4 NC5C2C5 OD5D6D5 P5A6162 Q62656A R626562 S6A6D73 T41484A U52595A V5A595A W8B8D8B X414441 Y525552 ZE6E6E6 a83898B bACAEAC c73757B dD5D2D5 e4A4C52 fCDCACD g737573 h4A484A iCDCECD jCDD2D5 k949594 l394041 m7B797B nD5DADE o6A696A p8B8994 qDEDADE r4A5052 sC5C6CD tBDC2C5 u292C29 vBDBEC5 wA4AAAC", rows: [
        "    KFFFKMFFMMKKI        ", "   O############b        ", "  O#############         ", " D#EEEEEEEEEE ## J       ", 
        " EOeH QQRQRQGg## J       ", " DfUtBHJJCCCCa## J       ", " DfUUNBN     C## C       ", " EOSRLNBNwKMII##HIMKFKI  ", 
        " A#mDGLNBZ############b  ", " A#D DGejBZ########### C ", " E#E  DLgHBIAAAAAAAk## C ", " D#E   SWubBWXXlWXTS## C ", 
        " A#E   AHTTHBISNnAAE##   ", " D#E   DOSPLNBOB#  C## C ", " A#######AaPhZBB#  C## J ", " DGVPGGL#D cIBBB# JW##   ", 
        "  DAAAAo#AD BBBB#  C## C ", "       D#AAVTThQC  C## C ", "       AODHFMMFKvs C## C ", "       AHDBBBBBBBBIC## J ", 
        "       AFrYYULLYRAJC#dA  ", "       AiHFFFFFFHiq#dQA  ", "       aGVGGPPGGRRPUVc   ", "        DAEAADAEAADDp    "])
    private static let globeBits = Bitmap(palette: "#9491FF A6261CD BCDCAFF C000029 D6261FF E2928CD F9491CD G292894 H2928FF I101018 J000062 K181818 L313039 M101010 N292862 O202020 P181820 Q292831 R393841 S080810 T202029", rows: [
        "      CJEDDAGC  ", "     CED#BBB#AC ", "    CE##BBBBBBAC", "    N#BBB####B#G", "    EBBB#AAAAA#D", "    D##FAF###FAD", 
        "    HAAA##AAA##D", "    E#F##AAFAA#D", "    G##AA#BBBB#G", "    CEDF#B#AF#DC", "     CA##AAADEJ ", "I     CGEHHEGC  ", 
        "QOKM            ", "RLLTPKIS        "])
    private static let playlistBits = Bitmap(palette: "#316562 A0000CD B00659C CD5CEC5 D0065FF EFFCE9C FFFFF9C", rows: [
        " DBDBDBD#BD      ", " B       B D     ", " D FE    B  D    ", " B ED AAAB   D   ", " D       BBBB#   ", " B FE        #   ", 
        " D EA AAAAAA #   ", " B           #   ", " D FE        #   ", " B ED AAAAAA #   ", " D           #   ", " B FE        #   ", 
        " D EA AAAAAA #   ", " B           #   ", " #############   ", "                 ", "                 ", "CCCCCCCCCCCCCCCCC"])
    private static let seekThumbBits = Bitmap(palette: "#FFFAFF A949194 BBDBABD CC5C2C5 DEEEAEE EF6F2F6 FF6EAF6 GB4B2B4 H7B7983 I9C99A4", rows: [
        "BDDDDDDDDDDDDBA", "BD###########BA", "BD#CCCCCCCCD#BA", "BD#CAAAAAAAF#BA", "BD#CAHHHHABF#BA", "BD#CAEEEEACF#BA", 
        "BD#CAEEEEACF#BA", "BD#CAEEEEACF#BA", "BD#CAGGGGACF#BA", "BD#CAIIIIACF#BA", "BD#CAAAAAACF#BA", "BD#CABCCCCBF#BA", 
        "BD###########BA"])
    private static let volumeThumbBits = Bitmap(palette: "#838183 AFFFAFF BC5C2C5 CEEEAEE D949194 EF6EAF6 F9C99A4 GBDBABD H94919C I9C999C J8B8994 KB4AAAC LBDBAC5 MB4B2B4 NB4B2BD O83818B PACAAAC QCDC2CD", rows: [
        "AAAAAAAAI#", "ACBBBBBAI#", "ACB#FFCAI#", "ACB#FFEAD#", "ACB#FFEAD#", "ACB#FFEAD#", "ACB#FFEAD#", "ACB#FFEAD#", "ACB#HHEAD#", 
        "ACB#JOEAD#", "ACB###EAD#", "ACB#JHEAD#", "ACB#PKEAD#", "ACB#GLEAD#", "ACB#QBEAD#", "ACB#BBEAD#", "ACB#NMEAD#", "ACCCCCCAD#", 
        "GGGGGGGGD#", "##########"])
    private static let captionIcon = Bitmap(palette: "#FF9500 AFFCA00 B626594 CFFFF94 D293062 EFFFFFF F293094 G623094 H626562 ICD9500 JCDCAFF KFFFAEE LA4CAEE MBDDABD N9C9DA4 O946562 P4A484A QCDEAFF RFFCA29 SCD9562 T949562 UCDCA00 VCDCA62 W525052 XFFCA62 Y838583 Z629594 a946500", rows: [
        "CCCCCCCCCCCCCCC#", "CAAXTVAAAAAAAAA#", "CA#IWDHaI#####A#", "CA#EZGDDBMKEE#A#", "CA#ENBBGFDYMK#A#", "CA#ELBBBBGDDBOU#", 
        "CA#EJBBBBBBGFDPO", "CA#EJBBBBBBBGFDD", "CA#EJBBBBBBFFDDH", "CA#ELBBBGFFDDHII", "CA#ELBGFFDDBJ#R#", "CA#ENGFDPBQEE#R#", 
        "CA#KBDDBQEEEE#A#", "CA#SHHS#######A#", "CAAAAAAAAAAAAAA#", "################"])
    private static let sphereBits = Bitmap(palette: "#ACAEB4 A9C9DA4 B7B797B CA4A5AC D83858B ECDD2CD F6A6D73 G626962 H94959C IFFFFFF J8B8D94 KBDBAC5 LCDE2FF M525052 N202841 O5A595A P293452 Q5A618B R393C39 S39405A T414862 U182031 V52596A W7B819C X7B89BD Y626D9C Z8395CD a414441 b101420 c7381AC d8B99BD e838DAC f41507B gDEEAFF hA4B2DE i62657B jBDCAE6 k6A79BD lACBED5 m6271B4 nEEEAEE oDEDEDE p9495B4 q7389CD r202420 s292C29 tC5D6F6 u6A798B v080808 w94A1D5", rows: [
        "C#######C#C######## ###############C############### #################C######C#C#####", 
        "             #                 ##                                      #            ", 
        " #         CCCCCC#                    #AAAAAC#                    ##CCCCC##         ", 
        "         #AHJDDJJHC#                #ADBFiiFBJA#                 CAHJDDDJHA#        ", 
        "      ##AAHJDDDBBBDHC#            CBGMPRNNNPTVFDA#      #      CAAHJDDDBBBDHA#      ", 
        "      #AHHHAAHHJDBBBDA#           BRgLLLLLggNPTVBH#   K       CAHHHAAHHJDBBBDH#     ", 
        "   K #AAAC###IIHJDBBBDA#  K     #AObLUUUUbvLjPPSVBH#         #AAAC###CAHHDBBBDA#    ", 
        "   ##CAC KKK IEDJJDBBBDA#     KKABPbtNUNNbbLULPSSVBA        #AAC KKK ##AHHDBBBDA  #K", 
        "   #CACIIEEE IABDJJDBFBJ#     K#DVNbLNULUgggUbgSSTiJ#       CAC EIIIIIGAAHJDBFBJC   ", 
        "   #AA#IE EE IAFBJJDBBFBA#   K AFSUbLNNNNbvLljLhfTVBA      #AA#EEIEEEEGDHHJDBBFDA#  ", 
        "   CHC#IAA E IKGBJHDBBFFJ#   ##DVPUbLPNLNLLdMPNeVVViJ#     CAC EEIEEEEGIIIIGBFFBJ#  ", 
        "  #AHC#IADCE IEGIIDDBBFFBA    ABTNUbLPPSPNNSQVPlQQVQWC   K#AHCKEEIEEEEGEEEEGFFFFDC  ", 
        "  #AHC#IABAK IEOIEBBBBFFBA    AFSNUbLSSLSLLj#QPLcYQQWA    #AHCKEKIEEEEGEEEGMOFFFBAK ", 
        "  CHHC#IKBH #IEOIKFFBBFFBA    AiSPNbLTSTSPPVcYSLXcYQWA   K#HHCKEKIEEEEGEEEGGMGFFBA  ", 
        "  #HJACIEFIIAIEMIEOIIFFFBH    AFSPNULTTLTLLj#WTLdXcYWA    #HHA K IEEEEGEEGEEGOFFBA  ", 
        "  #HJAAIEFIIDIEMIEMIEGGFBA    AFTPNULffVTSTQdWMLhdccWC    #HJA# #GGGGGGEEGEEEGOGBA  ", 
        "  #ADHHInOInFInMInaIAMOFBC    CBTSNULfftfjheWeVLhZXceC    CHDHA#ADGaGGGGGEEEGRMGBC  ", 
        "   ADJDIoMIoOIoMIoRIBaMFJ#    #DVSPULQQYYYWXheVLhZXXp#    #ADDHAADFOaGEEEEEGrRMGD#  ", 
        "   #HDB#GGFOGFOGFOGGRRMFA#     AuVPUgTfQQYWcWiTthZXdC      CHDDHHJBFGMGGEEGrsRMFH  #", 
        "   #ADBFOMMaaaaaRRRRRROD#     K#JQSUl#lLLLLLLLluwZXp K     #ADDDJJDDBGMRGGrsRMGDC   ", 
        "    CHBFOMMMMMMMaaaRRMFH# K     CWVTTTfQQQYWcWcZZZd#K       #HDDDDDDDFGMRsRRMGBA    ", 
        "     CJBFGGGGGGOOOMMOFJC     K  #AWQQQYmkqZZZZZZZd#K    K    CJDBBBBBBFGMaaMGBH#    ", 
        "    ##CJBFFFFFGGGGGGBH#           AWYQYYmkkqqXXXd#K           AJDBBBFFFFGOOFBHC     ", 
        "      #CHJDBFFFFFFDHA#     K       CeWcYmmkkXXdA#              CADBBFFFFFFBJA#      ", 
        "        #CHJDDBDDHAC      K        K#AeeXXXedp#K               K#CHJDDBDDJA#        ", 
        "         ###CACCCC#        KK       K #C#CC###           #       ##CCACCCC#       #K"])
    private static let wedgeBits = Bitmap(palette: "#A4A1AC AACAAB4 BACAAAC C94919C DA4A1A4 E949194 FBDBABD GB4B2B4 H9C999C I8B8994 JC5C2C5 K83818B LB4B2BD M8B898B N7B7983 O918E96 P838183 QB8B6B8 R73717B SBDBAC5 T7B797B UA8A5A8 VA499A4 WC2BFC2 XBFBCBF Y98969A Z737173 aACA1AC bAFADAF cA9A7B0 d898791 e878589 f87858F gB0ADB5 h858386 iB4AAAC j9C919C kB3B0B7 l85838D m908E90", rows: [
        "   #    #                               #    C #               # ", 
        "   #              ##                              #C        CH   ", 
        "    #      #                                          CCIMMMR    ", 
        "#    ##      #                                  HCHCIKKNRRTPE#   ", 
        "#    ##       ##    #                          CIIKPRZZRZRNKI D# ", 
        "#       #  #   #     #                    HCIIKNTTRRRRTNPMEII#   ", 
        "        # #         #              HH  CIIKPNTTTTNPKMIEEC HEE##  ", 
        "         ##       ##   #           CCIMPNNNNNPKMEEHH D  DDHEE##  ", 
        "          ##     # #        COOOMdehPPNNPKMECC D#BBaB#DDDVHCE##  ", 
        "     #  #  ##   ##           OOOIdflKKMEH D#BBAAAGiBBa##DVHEE##  ", 
        "   #        ##          CIIOOOOOCYYYHVDBAGGGGLLGGGAABB#DDVHEE### ", 
        "              #   HCCCIIKPeMmEY  UBbGGLLFFFLFLGGGGGBBB#DD HEE## #", 
        "           #   HCEIIKKKKMIOC   #cbGQFSSFSFFFFGGGGGBBBaBDDHCEE##  ", 
        "    #       CCIIMKKKIIEHD##cAgkQQFXWJSSSFFFFLLGGGABBB#DDDHCEEB#  ", 
        "     CH CCIEIIMIECHDBGFFJJJJJJJJJJJJJSSFFFFFLGGGGBBBB#DDV HEE##  ", 
        "    C HECECCH #ALFJJJJJJJJJWWWWXXXXFFFFFFLLGGGGBBBBBDDDV HHEEA#  ", 
        " # CCCCC D#BAGLLLFFLFFFFFFFQQQQQQQGGGAAAABBBB###DDD  HHHHCEEEAB  ", 
        "  CCCCC   D##BBBBBB##BBBBBBBUUUUUUDDDDDDDDD  HHHHHjCCEEEEIIICA#  ", 
        "   ####BBA#AAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA##  ", 
        "           #                                          #          "])
}
