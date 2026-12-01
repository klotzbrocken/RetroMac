import AppKit

/// Windows Media Player for Windows XP (8.00.00.4487) on XP Professional SP1 in Luna Blue, Now
/// Playing in the blue default skin, measured off a running copy (docs/reference/stream-player/
/// originale/laufzeit/xp-film.png, the window at 678 × 536; xp-inaktiv.png for the pale caption and
/// frame, xp-play-bereit / -gehalten.png for the round button under the mouse and held). The Luna
/// caption joins the player's own surface directly: the menu bar, the silver deck, the blue task
/// list that runs on into the transport panel, the black video, status line and playlist. The
/// skin's bitmap art is not shipped; its outlines are the capture's edges row by row and its
/// colours the capture's ramps. Growing the window grows the picture and the playlist's height;
/// the task list, the round buttons, the corners and the deck keep their size, the seek bar and
/// the bars stretch, the playlist and the right-hand deck follow the right edge.
final class WMP8Skin: StreamPlayerSkinView {
    private enum Part: Hashable {
        case minimize, maximize, close, menu(Int), play, stop, prev, next, rewind, forward, mute, volume, thumb, fullScreen
    }
    private var pressed: Part?
    private var hover: Part?      // the pressed part while the mouse is still over it
    private var hot: Part?        // under the mouse, nothing pressed: the button lights up
    private var dragging = false

    private static let menuTitles = ["File", "View", "Play", "Tools", "Help"]
    private static let menuX: [CGFloat] = [10, 38, 72, 104, 141]
    private static let tasks = [("Now", "Playing"), ("Media", "Guide"), ("Copy", "from CD"), ("Media", "Library"),
                                ("Radio", "Tuner"), ("Copy to CD", "or Device"), ("Skin", "Chooser")]
    private let font = NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11)
    private let bold = NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11)
    private let taskFont = NSFont(name: "Tahoma-Bold", size: 12) ?? .boldSystemFont(ofSize: 12)
    private let captionFont = NSFont(name: "TrebuchetMS-Bold", size: 13) ?? NSFont(name: "Trebuchet MS", size: 13) ?? .boldSystemFont(ofSize: 13)

    // MARK: Geometry (window-relative, flipped, in the capture's pixels)

    /// How far the window has grown past the capture.
    private var dx: CGFloat { bounds.width - 678 }
    private var dy: CGFloat { bounds.height - 536 }

    override var mediaRect: NSRect { NSRect(x: 92, y: 87, width: max(0, 376 + dx), height: max(0, 344 + dy)) }
    /// The seek bar keeps 30 points, the task list clears the logo.
    override var minimumSize: NSSize { NSSize(width: 578, height: 496) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 302, height: size.height + 192) }

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var trackRect: NSRect { NSRect(x: 224, y: 486 + dy, width: 130 + dx, height: 5) }
    private var thumbRect: NSRect {
        let r = state.range ?? 0...1, f = r.upperBound > r.lowerBound ? (state.time - r.lowerBound) / (r.upperBound - r.lowerBound) : 0
        return NSRect(x: 222 + (CGFloat(max(0, min(1, f))) * (122 + dx)).rounded(), y: 482 + dy, width: 8, height: 15)
    }
    private var volumeThumb: NSRect {
        NSRect(x: 295 + (CGFloat(max(0, min(1, state.volume))) * 42).rounded(), y: 508 + dy, width: 8, height: 14)
    }

    private func rect(_ p: Part) -> NSRect {
        let W = bounds.width, b = dy
        switch p {
        case .minimize: return NSRect(x: W - 73, y: 6, width: 21, height: 21)
        case .maximize: return NSRect(x: W - 50, y: 6, width: 21, height: 21)
        case .close: return NSRect(x: W - 27, y: 6, width: 21, height: 21)
        case .menu(let i):
            let w = Self.menuTitles[i].size(withAttributes: [.font: font]).width
            return NSRect(x: Self.menuX[i] - 6, y: 31, width: w + 12, height: 17)
        case .play: return NSRect(x: 137, y: 483 + b, width: 37, height: 37)
        case .stop: return NSRect(x: 177, y: 490 + b, width: 21, height: 30)
        case .prev: return NSRect(x: 201, y: 505 + b, width: 26, height: 15)
        case .next: return NSRect(x: 230, y: 505 + b, width: 26, height: 15)
        case .mute: return NSRect(x: 265, y: 505 + b, width: 26, height: 15)
        case .rewind: return NSRect(x: 204, y: 482 + b, width: 16, height: 12)
        case .forward: return NSRect(x: 355 + dx, y: 482 + b, width: 18, height: 12)
        case .volume: return NSRect(x: 293, y: 506 + b, width: 54, height: 19)
        case .thumb: return thumbRect
        case .fullScreen: return NSRect(x: 445 + dx, y: 431 + b, width: 19, height: 19)
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .prev, .next, .rewind, .forward, .thumb: return seekable
        case .play, .stop, .mute, .volume: return !state.isWeb
        default: return true
        }
    }

    // MARK: Colours

    private static func rgb(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    private func fill(_ r: NSRect, _ v: UInt32) { fill(r, Self.rgb(v)) }
    /// One colour a row (vertical) or a column from `c`, starting at the given edge.
    private func ramp(_ c: [UInt32], x: CGFloat, y: CGFloat, length: CGFloat, vertical: Bool = true) {
        for (i, v) in c.enumerated() {
            fill(vertical ? NSRect(x: x, y: y + CGFloat(i), width: length, height: 1)
                          : NSRect(x: x + CGFloat(i), y: y, width: 1, height: length), v)
        }
    }

    static let green: UInt32 = 0x00FF00
    static let menuFace: UInt32 = 0xECE9D8

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        drawFrame()
        // Deck and blue body in one image, as the blue's light falls onto the deck's silver.
        drawCached("wmp8") { self.drawDeck(); self.drawBlue() }
        drawScreen()
        drawPlaylist()
        drawTaskList()
        drawLogo()
        drawTransport()
    }

    /// Luna: the 30-pixel caption with its rounded top corners, the 4-pixel frame, the menu bar.
    private func drawFrame() {
        let W = bounds.width, H = bounds.height, front = isFront
        ramp(front ? Self.caption : Self.captionInactive, x: 0, y: 0, length: W)
        // The frame's shading lines, left, right and bottom.
        let left = front ? Self.frameLeft : Self.frameLeftInactive, right = front ? Self.frameRight : Self.frameRightInactive
        for i in 0..<4 {
            fill(NSRect(x: CGFloat(i), y: 30, width: 1, height: H - 30), left[i])
            fill(NSRect(x: W - 4 + CGFloat(i), y: 30, width: 1, height: H - 30), right[i])
            fill(NSRect(x: 4, y: H - 4 + CGFloat(i), width: W - 8, height: 1), right[i])
        }
        // The caption's left and right edges darken; the top corners are cut round (the desktop shows through).
        for (i, v) in (front ? Self.captionEdge : Self.captionEdgeInactive).enumerated() { fill(NSRect(x: CGFloat(i), y: 5, width: 1, height: 25), v) }
        for (i, v) in (front ? Self.captionEdgeRight : Self.frameRightInactive.reversed()).enumerated() { fill(NSRect(x: W - 1 - CGFloat(i), y: 5, width: 1, height: 25), v) }
        NSGraphicsContext.current?.compositingOperation = .clear
        for (row, w) in Self.corner.enumerated() {
            NSRect(x: 0, y: CGFloat(row), width: CGFloat(w), height: 1).fill()
            NSRect(x: W - CGFloat(w), y: CGFloat(row), width: CGFloat(w), height: 1).fill()
        }
        NSGraphicsContext.current?.compositingOperation = .sourceOver
        drawCaptionIcon(x: 6, y: 6)
        let shadow = NSShadow(); shadow.shadowColor = Self.rgb(0x0A1883); shadow.shadowOffset = NSSize(width: 1, height: -1); shadow.shadowBlurRadius = 0
        var attrs: [NSAttributedString.Key: Any] = [.font: captionFont, .foregroundColor: front ? NSColor.white : Self.rgb(0xD8E4F8)]
        if front { attrs[.shadow] = shadow }
        ("Windows Media Player" as NSString).draw(at: NSPoint(x: 26, y: 22 - captionFont.ascender), withAttributes: attrs)
        for p in [Part.minimize, .maximize, .close] { captionButton(p) }
        // The menu bar, XP's own face, and the white line under it.
        fill(NSRect(x: 4, y: 30, width: W - 8, height: 19), Self.menuFace)
        fill(NSRect(x: 4, y: 49, width: W - 8, height: 1), NSColor.white)
        for (i, t) in Self.menuTitles.enumerated() {
            let r = rect(.menu(i))
            if pressed == .menu(i) { fill(r, 0x316AC5) } else if hot == .menu(i) { fill(r, 0x316AC5) }
            let lit = pressed == .menu(i) || hot == .menu(i)
            text(t, x: Self.menuX[i], baseline: 43, color: lit ? .white : front ? .black : Self.rgb(0xACA899))
        }
    }

    /// The silver deck: brushed grey above the video, behind the logo and on the right-hand panel.
    private func drawDeck() {
        let W = bounds.width, H = bounds.height, b = dy
        fill(NSRect(x: 4, y: 50, width: W - 8, height: H - 54), 0xB4B4BD)
        // Above the screen: darker over the task list, lighter toward the middle.
        for (i, v) in Self.deckTop.enumerated() {
            let y = 50 + CGFloat(i)
            fill(NSRect(x: 4, y: y, width: 60, height: 1), Self.deckTopLeft[i])
            NSGradient(starting: Self.rgb(Self.deckTopLeft[i]), ending: Self.rgb(v))?.draw(in: NSRect(x: 64, y: y, width: 40, height: 1), angle: 0)
            fill(NSRect(x: 104, y: y, width: W - 108, height: 1), v)
        }
        // Left of the task list's curve the silver keeps lightening down to the blue.
        ramp(Self.deckLeft, x: 4, y: 65, length: 92)
        // The screen's title strip, a white bar with grey shading below.
        ramp(Self.strip, x: 96, y: 65, length: 344 + dx)
        // Below: the logo's corner and the right-hand panel.
        ramp(Self.deckBottomLeft, x: 6, y: 443 + b, length: 160)
        for (i, c) in Self.deckBottomEdge.enumerated() { ramp(c, x: 4 + CGFloat(i), y: 443 + b, length: 1) }
        ramp(Self.deckRight, x: 300 + dx, y: 473 + b, length: W - 4 - (300 + dx))   // also under the panel's rounded end
        // The right-hand panel's bar, its shadowed end against the blue.
        ramp(Self.panelEnd, x: 381 + dx, y: 474 + b, length: 27, vertical: false)
        // The status line's rounded corner and the playlist's silver rim.
        for (i, v) in Self.rim.enumerated() { fill(NSRect(x: W - 13 + CGFloat(i), y: 100, width: 1, height: (i < 5 ? 373 : 400) + b), v) }
        drawGrip(x: W - 18, y: H - 18)
        smallButton(NSPoint(x: 397 + dx, y: 488 + b), .skinMode, size: 22)   // Switch to Skin Mode, out of scope
    }

    /// The blue body: the task list's pane with its curved top, run on into the transport panel,
    /// cut by the logo's silver corner; filled from the capture's ramps and lit along its edges.
    private func drawBlue() {
        let b = dy, d = dx, e = edges()
        // The silver's shadow over the curve and the ridge beside the logo's edge, outside the blue.
        NSGraphicsContext.saveGraphicsState()
        let outside = NSBezierPath(rect: bounds); outside.append(e.body); outside.windingRule = .evenOdd; outside.addClip()
        lit(e.top, light: [0xADADB7], profile: [1, 1, 0.5])
        lit(e.logo, light: [0x6E6E7A], profile: [0.45, 0.45, 0.42, 0.4, 0.37, 0.34, 0.31, 0.28, 0.25, 0.22, 0.19, 0.16, 0.13, 0.11, 0.09,
                                                 0.07, 0.05, 0.04, 0.03, 0.02, 0.01])
        lit(e.logo, light: [0xC0C0C8], profile: [0.9, 0.8, 0.5])
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        e.body.addClip()
        ramp(Self.pane, x: 4, y: 50, length: 473 + b - 50, vertical: false)
        fill(NSRect(x: 92, y: 50, width: 4, height: 37), 0x5E7BB7)
        ramp(Self.panel, x: 4, y: 473 + b, length: 380 + d)
        lit(e.top, light: [0x768AF0, 0x86AAFD, 0x89B3FF], profile: [1, 1, 1, 0.95, 0.8, 0.55, 0.3, 0.15, 0.05])
        // Where the pane's foot runs nearly level it falls into shadow; down the slope it is lit.
        let foot = NSBezierPath(); foot.move(to: NSPoint(x: 4, y: 443 + b))
        for (i, x) in Self.logoEdge.prefix(9).enumerated() { foot.line(to: NSPoint(x: CGFloat(x), y: 443.5 + b + CGFloat(i))) }
        NSGraphicsContext.saveGraphicsState(); NSRect(x: 4, y: 430 + b, width: 50, height: 25).clip()
        lit(foot, light: [0x343977], profile: [1, 0.9, 0.6, 0.3, 0.1])
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState(); NSRect(x: 40, y: 448 + b, width: 400 + d, height: 90).clip()
        lit(e.logo, light: [0x83AAFD], profile: [1, 1, 0.75, 0.4, 0.1])
        NSGraphicsContext.restoreGraphicsState()
        lit(e.right, light: [0x768AEF], profile: [1, 1, 0.7, 0.35, 0.1])
        let corner = NSBezierPath(); corner.move(to: NSPoint(x: 92, y: 458 + b))
        for (i, x) in Self.statusCorner.enumerated() { corner.line(to: NSPoint(x: CGFloat(x), y: 460.5 + b + CGFloat(i))) }
        corner.line(to: NSPoint(x: 112, y: 473 + b))
        lit(corner, light: [0x89B2FF], profile: [1, 0.9, 0.6, 0.3, 0.1])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The blue body's outline from the capture's edge tables (a pixel's left edge at its row's
    /// middle), and the three edges the skin lights: the curved top, the logo's edge, the panel's end.
    private func edges() -> (body: NSBezierPath, top: NSBezierPath, logo: NSBezierPath, right: NSBezierPath) {
        let b = dy, d = dx
        let top = NSBezierPath(), logo = NSBezierPath(), right = NSBezierPath(), body = NSBezierPath()
        top.move(to: NSPoint(x: 4, y: 91))
        for (i, x) in Self.taskTop.enumerated().reversed() { top.line(to: NSPoint(x: CGFloat(x), y: 65.5 + CGFloat(i))) }
        top.line(to: NSPoint(x: 96, y: 65))
        logo.move(to: NSPoint(x: 4, y: 443 + b))
        for (i, x) in Self.logoEdge.enumerated() { logo.line(to: NSPoint(x: CGFloat(x), y: 443.5 + b + CGFloat(i))) }
        logo.line(to: NSPoint(x: 154, y: 532 + b))
        right.move(to: NSPoint(x: 383 + d, y: 502 + b))
        for j in 30..<Self.panelRight.count { right.line(to: NSPoint(x: CGFloat(Self.panelRight[j]) + 1 + d, y: 473.5 + b + CGFloat(j))) }
        right.line(to: NSPoint(x: 333 + d, y: 532 + b))
        body.append(top)
        body.line(to: NSPoint(x: 96, y: 87)); body.line(to: NSPoint(x: 92, y: 87)); body.line(to: NSPoint(x: 92, y: 460 + b))
        for (i, x) in Self.statusCorner.enumerated() { body.line(to: NSPoint(x: CGFloat(x), y: 460.5 + b + CGFloat(i))) }
        body.line(to: NSPoint(x: 383 + d, y: 473 + b))
        for j in 0..<Self.panelRight.count { body.line(to: NSPoint(x: CGFloat(Self.panelRight[j]) + 1 + d, y: 473.5 + b + CGFloat(j))) }
        body.line(to: NSPoint(x: 333 + d, y: 532 + b)); body.line(to: NSPoint(x: 154, y: 532 + b))
        for (i, x) in Self.logoEdge.enumerated().reversed() { body.line(to: NSPoint(x: CGFloat(x), y: 443.5 + b + CGFloat(i))) }
        body.line(to: NSPoint(x: 4, y: 443 + b)); body.close()
        return (body, top, logo, right)
    }

    /// Light along an edge, as the skin's bitmaps have it: `light` running left to right, `profile`
    /// its share at each pixel's distance from `edge` (never rising), drawn inside the current clip.
    /// Bands are laid outermost first, each as opaque as it must be for the share to come out right.
    private func lit(_ edge: NSBezierPath, light: [UInt32], profile: [CGFloat]) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        var outer: CGFloat = 1
        for k in profile.indices.reversed() {
            let q = 1 - profile[k], a = outer > 0 ? 1 - q / outer : 0
            outer = q
            guard a > 0 else { continue }
            let band = edge.cgPath.copy(strokingWithWidth: CGFloat(2 * (k + 1)), lineCap: .butt, lineJoin: .round, miterLimit: 1)
            ctx.saveGState(); ctx.addPath(band); ctx.clip()
            let colours = light.map { Self.rgb($0).withAlphaComponent(a) }
            if colours.count == 1 { colours[0].setFill(); band.boundingBox.fill(using: .sourceOver) }
            else { NSGradient(colors: colours)?.draw(in: band.boundingBox, angle: 0) }
            ctx.restoreGState()
        }
    }

    private func drawScreen() {
        let b = dy, d = dx
        fill(NSRect(x: 92, y: 87, width: 376 + d, height: 366 + b), .black)
        fill(NSRect(x: 92, y: 453 + b, width: 573 + d, height: 1), 0xC1C1C8)
        fill(NSRect(x: 92, y: 454 + b, width: 573 + d, height: 1), 0x9E9EA7)
        // The status line, its left end rounded into the blue (the blue body is drawn round it).
        fill(NSRect(x: 92, y: 455 + b, width: 573 + d, height: 5), .black)
        for (i, x) in Self.statusCorner.enumerated() { fill(NSRect(x: CGFloat(x), y: 460 + b + CGFloat(i), width: 665 + d - CGFloat(x), height: 1), .black) }
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 640 + d, y: 455 + b, width: 25, height: 18).clip()
        ramp(Self.deckRight, x: 640 + d, y: 455 + b, length: 25)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 600 + d, y: 440 + b, width: 65, height: 33), xRadius: 17, yRadius: 17).fill()
        NSGraphicsContext.restoreGraphicsState()
        // The splitter between picture and playlist.
        ramp([0x3B3B40, 0x5F5F69, 0x3B3B40], x: 468 + d, y: 87, length: 365 + b, vertical: false)
        fill(NSRect(x: 468 + d, y: 452 + b, width: 3, height: 1), NSColor.white)
        // Header buttons: the options switch left, visualisation, equaliser and playlist right.
        // The strip's ends: a dark rim round each, black corner pixels.
        for (x, rimX) in [(95.0, 94.0), (441, 442)] as [(CGFloat, CGFloat)] {
            let ex = x > 100 ? x + d : x, rx = rimX > 100 ? rimX + d : rimX
            fill(NSRect(x: rx, y: 67, width: 1, height: 19), 0x3F4048)
            fill(NSRect(x: ex, y: 67, width: 1, height: 19), NSColor(white: 0, alpha: 0.25))
            fill(NSRect(x: ex + (x > 100 ? 0 : 1), y: 65, width: 1, height: 1), NSColor.black)
            fill(NSRect(x: ex + (x > 100 ? 0 : 1), y: 86, width: 1, height: 1), NSColor.black)
        }
        smallButton(NSPoint(x: 110, y: 75.5), .options)
        smallButton(NSPoint(x: 386.5 + d, y: 75.5), .visualisation)
        smallButton(NSPoint(x: 407.5 + d, y: 75.5), .equaliser)
        smallButton(NSPoint(x: 428 + d, y: 75.5), .playlist)
        if !state.isWeb { smallButton(NSPoint(x: 455 + d, y: 440.5 + b), .fullScreen) }
        // Status: the play arrow, the clip or the message, the time.
        let tri = NSBezierPath(); tri.move(to: NSPoint(x: 118, y: 459 + b)); tri.line(to: NSPoint(x: 128, y: 464 + b)); tri.line(to: NSPoint(x: 118, y: 469 + b)); tri.close()
        Self.rgb(0x8F8FCF).setFill(); tri.fill()
        text(statusText, x: 148, baseline: 468 + b, font: bold, color: Self.rgb(Self.green), width: 440 + d)
        if !state.isWeb { text(timeText, x: 654 + d, baseline: 468 + b, font: bold, color: Self.rgb(Self.green), alignRight: true) }
    }

    private func drawPlaylist() {
        let W = bounds.width, b = dy, d = dx
        // The header: blue, its left edge slanting down to the title strip and lit, the drop-down in it.
        let slant = NSBezierPath(), head = NSBezierPath()
        slant.move(to: NSPoint(x: 469 + d, y: 50))
        for (i, x) in Self.headSlant.enumerated() { slant.line(to: NSPoint(x: CGFloat(x) + d, y: 50.5 + CGFloat(i))) }
        slant.line(to: NSPoint(x: 442.5 + d, y: 65)); slant.line(to: NSPoint(x: 442.5 + d, y: 87))
        head.append(slant)
        head.line(to: NSPoint(x: W - 4, y: 87)); head.line(to: NSPoint(x: W - 4, y: 50)); head.close()
        NSGraphicsContext.saveGraphicsState(); head.addClip()
        ramp(Self.playlistHead, x: 440 + d, y: 50, length: W - 4 - (440 + d))
        lit(slant, light: [0x89B3FF], profile: [1, 1, 1, 0.9, 0.7, 0.45, 0.25, 0.1])
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        let rest = NSBezierPath(rect: NSRect(x: 4, y: 50, width: W - 8, height: 15)); rest.append(head); rest.windingRule = .evenOdd; rest.addClip()
        lit(slant, light: [0x7B7B88], profile: [1, 0.6, 0.25])
        NSGraphicsContext.restoreGraphicsState()
        // The header runs down the playlist's right side; a bevel starts the silver rim below it.
        fill(NSRect(x: W - 13, y: 87, width: 4, height: 12), 0x5E7BB8)
        for (i, v) in [0x6382C4, 0x7396E3, 0x7AA0EB, 0x5C77AC, 0x374867].enumerated() as EnumeratedSequence<[UInt32]> {
            fill(NSRect(x: W - 9 + CGFloat(i), y: 56, width: 1, height: 43), v)
        }
        ramp([0x000000, 0xBDBDBD, 0xBCBCC5, 0xC2C2CD, 0xC7C7D2, 0xE6E6EC, 0xDCDCE2, 0x8C8C8F, 0x000000], x: W - 13, y: 99, length: 1, vertical: false)
        fill(NSRect(x: 465 + d, y: 57, width: 200, height: 22), 0x7F9DB9)
        fill(NSRect(x: 466 + d, y: 58, width: 198, height: 20), NSColor.white)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: NSRect(x: 649 + d, y: 59, width: 15, height: 18), xRadius: 1.5, yRadius: 1.5).addClip()
        ramp(Self.dropButton, x: 649 + d, y: 58, length: 15)
        NSGraphicsContext.restoreGraphicsState()
        chevron(x: 653 + d, y: 65)
        playlistIcon(x: 469 + d, y: 60)
        text(state.title, x: 488 + d, baseline: 72, color: .black, width: 156)
        // The list: one entry, selected, and the total at the foot.
        fill(NSRect(x: 471 + d, y: 87, width: 194, height: 366 + b), .black)
        fill(NSRect(x: 475 + d, y: 87, width: 190, height: 14), 0x222222)
        text(state.title, x: 477 + d, baseline: 98, color: Self.rgb(Self.green), width: 150)
        if seekable, let r = state.range {
            let total = clock(r.upperBound - r.lowerBound)
            text(total, x: 658 + d, baseline: 98, color: Self.rgb(Self.green), alignRight: true)
            text("Total Time: " + total, x: 662 + d, baseline: 449 + b, color: .white, alignRight: true)
        }
    }

    /// Now Playing lit, the rest out of reach and drawn greyed; the rule under each entry.
    private func drawTaskList() {
        // The lit entry: a navy band fading into the pane, an orange rule under it.
        for (i, v) in Self.nowPlaying.enumerated() {
            NSGradient(starting: Self.rgb(v), ending: Self.rgb(0x5E7BB7))?.draw(in: NSRect(x: 10, y: 108 + CGFloat(i), width: 73, height: 1), angle: 0)
        }
        NSGradient(starting: Self.rgb(0xF89636), ending: Self.rgb(0x5E7BB7))?.draw(in: NSRect(x: 11, y: 145, width: 72, height: 3), angle: 0)
        for (i, t) in Self.tasks.enumerated() {
            let y = CGFloat(40 * i), c = i == 0 ? NSColor.white : Self.rgb(0xA9B6DE)
            text(t.0, x: 12, baseline: 123 + y, font: taskFont, color: c)
            text(t.1, x: 12, baseline: 138 + y, font: taskFont, color: c)
            if i > 0 {
                fill(NSRect(x: 10, y: 146 + y, width: 1, height: 2), 0x9097CA)
                NSGradient(starting: Self.rgb(0xD5DEF4), ending: Self.rgb(0x5E7BB7))?.draw(in: NSRect(x: 11, y: 146 + y, width: 75, height: 2), angle: 0)
            }
        }
        drawTab(y: ((50 + 453 + dy) / 2 - 36.5).rounded())
    }

    /// The grip that hides the task list (out of scope, drawn as captured): a rounded strip on the
    /// pane's edge, ridged above and below its arrow.
    private func drawTab(y: CGFloat) {
        let strip = NSBezierPath(roundedRect: NSRect(x: 84.5, y: y + 0.5, width: 12, height: 73), xRadius: 5, yRadius: 5)
        NSGraphicsContext.saveGraphicsState(); NSRect(x: 84, y: y, width: 8, height: 74).clip()
        Self.rgb(0x5D78B5).setFill(); strip.fill()
        Self.rgb(0x4C61A7).setStroke(); strip.lineWidth = 1; strip.stroke()
        NSGraphicsContext.restoreGraphicsState()
        for k in [9, 14, 19, 24, 49, 54, 59, 64] as [CGFloat] {
            fill(NSRect(x: 85, y: y + k, width: 1, height: 1), 0x8395C5); fill(NSRect(x: 89, y: y + k, width: 1, height: 1), 0x90A7DA)
            fill(NSRect(x: 86, y: y + k, width: 2, height: 2), 0x455985)
            fill(NSRect(x: 90, y: y + k, width: 1, height: 2), 0x5D79AD); fill(NSRect(x: 91, y: y + k, width: 1, height: 2), 0x465C82)
        }
        fill(NSRect(x: 85, y: y + 32, width: 1, height: 12), 0x788DD3)
        fill(NSRect(x: 86, y: y + 32, width: 6, height: 12), 0x647ED4)
        for (j, xs) in [[87], [87, 88], [88, 89], [89, 90], [88, 89], [87, 88], [87]].enumerated() {
            for x in xs { fill(NSRect(x: CGFloat(x), y: y + 33 + CGFloat(j), width: 1, height: 1), NSColor.white) }
        }
    }

    /// Windows' flag over "Windows Media Player", drawn from its four panes and two lines of type.
    private func drawLogo() {
        let b = dy
        let panes: [(UInt32, NSRect)] = [(0xF25022, NSRect(x: 44, y: 483, width: 10, height: 9)), (0x7FBA00, NSRect(x: 55, y: 483, width: 10, height: 9)),
                                         (0x00A4EF, NSRect(x: 43, y: 493, width: 10, height: 9)), (0xFFB900, NSRect(x: 54, y: 493, width: 10, height: 9))]
        for (c, r) in panes { fill(r.offsetBy(dx: 0, dy: b), c) }
        let big = NSFont(name: "Tahoma-Bold", size: 13) ?? bold
        text("Windows", x: 24, baseline: 511 + b, font: big, color: .black)
        text("Media Player", x: 28, baseline: 521 + b, font: bold, color: .black)
    }

    private func drawTransport() {
        if state.isWeb { return }
        let b = dy, d = dx
        // Seek bar, only when there is somewhere to seek.
        arrows(x: 205, y: 485 + b, left: true, on: enabled(.rewind) && hot == .rewind)
        arrows(x: 356 + d, y: 485 + b, left: false, on: enabled(.forward) && hot == .forward)
        if seekable {
            fill(NSRect(x: 221, y: 485 + b, width: 134 + d, height: 1), 0x2E3D93)
            ramp([0x9EE4A3, 0x5FDE61, 0x2ED331, 0x55DB58, 0x8AE290], x: 222, y: 486 + b, length: 132 + d)
            fill(NSRect(x: 221, y: 491 + b, width: 134 + d, height: 1), 0x85AED5)
            sliderThumb(thumbRect)
        }
        // Play/Pause, the big round button; Stop the leaning oval; then the pills.
        roundButton(shape(.play), .play)
        let g = glyph(.play)
        if state.playing {
            for x in [151.0, 157] as [CGFloat] { fill(NSRect(x: x, y: 496 + b, width: 3, height: 11), g) }
        } else {
            let t = NSBezierPath(); t.move(to: NSPoint(x: 151, y: 494 + b)); t.line(to: NSPoint(x: 163, y: 501.5 + b)); t.line(to: NSPoint(x: 151, y: 509 + b)); t.close()
            g.setFill(); t.fill()
        }
        roundButton(shape(.stop), .stop)
        NSGradient(starting: glyph(.stop), ending: glyph(.stop).blended(withFraction: 0.6, of: .white) ?? .white)?
            .draw(in: NSRect(x: 185, y: 502 + b, width: 6, height: 6), angle: 90)
        for p in [Part.prev, .next, .mute] { roundButton(shape(p), p) }
        navGlyph(.prev); navGlyph(.next)
        speaker(x: 272, y: 507 + b)
        // Volume (ausschnitte/winxp/lautstaerke.png): a groove that rises to the right, its top edge
        // from row 8 to row 5 of the crop, dark navy at the top shading to light blue at its foot, and
        // the four-row green bar in it up to the thumb.
        let v = volumeThumb
        let groove = NSBezierPath()
        groove.move(to: NSPoint(x: 292, y: 511 + b)); groove.line(to: NSPoint(x: 346, y: 508 + b))
        groove.line(to: NSPoint(x: 346, y: 518 + b)); groove.line(to: NSPoint(x: 292, y: 517 + b)); groove.close()
        NSGraphicsContext.saveGraphicsState(); groove.addClip()
        // The light lower rows end sooner the lower they lie, so the dark opens into a wedge to the right.
        let rows: [(UInt32, CGFloat)] = [(0x1D246F, 54), (0x1D246F, 54), (0x2C367D, 54), (0x3E4C91, 54), (0x4B5B9E, 46),
                                         (0x5365AA, 45), (0x5F71B8, 45), (0x6B7FC9, 42), (0x7C90DF, 40), (0x7C90DF, 36)]
        fill(NSRect(x: 292, y: 508 + b, width: 54, height: 10), 0x4B5AA0)
        for (i, (c, w)) in rows.enumerated() { fill(NSRect(x: 292, y: 508 + b + CGFloat(i), width: w, height: 1), c) }
        NSGraphicsContext.restoreGraphicsState()
        ramp([0x67DF6A, 0x31D434, 0x3CD63F, 0x58A787], x: 295, y: 512 + b, length: max(0, v.minX - 295))
        volumeKnob(v)
    }

    // MARK: Parts

    /// The outline of a round button: the play disc, Stop's oval leaning right, the pills.
    private func shape(_ p: Part) -> NSBezierPath {
        let r = rect(p)
        switch p {
        case .play: return NSBezierPath(ovalIn: r)
        case .stop:
            let o = NSBezierPath(ovalIn: NSRect(x: -10, y: -15, width: 20, height: 30))
            var t = AffineTransform(translationByX: r.midX, byY: r.midY); t.rotate(byDegrees: 17)
            o.transform(using: t); return o
        default: return NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        }
    }

    /// A round button as the skin has it: a soft shadow round it, a dark ring, a white face that
    /// shades to blue-grey at the foot. Under the mouse the ring glows blue and the face cools
    /// (xp-play-bereit); held, the face greys and the light moves to its middle (xp-play-gehalten).
    private func roundButton(_ path: NSBezierPath, _ p: Part) {
        let held = pressed == p && hover == p, lit = hot == p && pressed == nil && enabled(p)
        Self.rgb(0x40519C).withAlphaComponent(0.55).setStroke(); path.lineWidth = 5; path.stroke()
        if lit { Self.rgb(0x5491D3).setStroke(); path.lineWidth = 3; path.stroke() }
        Self.rgb(held ? 0x112658 : lit ? 0x2078D1 : 0x101C60).setFill(); path.fill()
        let face = path.copy() as! NSBezierPath, box = path.bounds
        var t = AffineTransform(translationByX: box.midX, byY: box.midY)
        t.scale(x: (box.width - 2) / box.width, y: (box.height - 2) / box.height); t.translate(x: -box.midX, y: -box.midY)
        face.transform(using: t)
        let stops = held ? Self.faceHeld : lit ? Self.faceHot : Self.faceNormal
        NSGradient(colors: stops.map { Self.rgb($0) })?.draw(in: face, angle: 90)
    }

    /// Navy on the button, orange under the mouse, near black held; greyed when out of reach.
    private func glyph(_ p: Part) -> NSColor {
        if !enabled(p) { return Self.rgb(0x748EC3) }
        if pressed == p && hover == p { return Self.rgb(0x041033) }
        return Self.rgb(hot == p && pressed == nil ? 0xB06A23 : 0x003399)
    }

    private enum Small { case options, visualisation, equaliser, playlist, fullScreen, skinMode }

    /// The small round buttons on the title strip and the picture's corner: grey domes lit from
    /// below, the playlist's blue as it is switched on, each with its white glyph from the capture.
    private func smallButton(_ c: NSPoint, _ kind: Small, size: CGFloat = 17) {
        let r = NSRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size), blue = kind == .playlist
        let lit = kind == .fullScreen && hot == .fullScreen
        Self.rgb(blue ? 0x03082E : 0x646A7E).setFill(); NSBezierPath(ovalIn: r).fill()
        let stops: [UInt32] = blue ? [0x000067, 0x0000A7, 0x001F99, 0x0042B6, 0x0056D9, 0x3785E7, 0x68A7F1]
                                   : lit ? [0xB8C8E8, 0xC8D8F4, 0xE0ECFF, 0xF4F8FF] : [0xA8A9AA, 0xB4B4B4, 0xB8B8B8, 0xB4B4B6, 0xA8AAB0, 0x8E919C, 0x7B808F]
        NSGradient(colors: stops.map { Self.rgb($0) })?.draw(in: NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)), angle: 90)
        let x = c.x.rounded(.down), y = c.y.rounded(.down)
        func px(_ dx: CGFloat, _ dy: CGFloat, _ wd: CGFloat = 1, _ h: CGFloat = 1, _ col: NSColor = .white) {
            fill(NSRect(x: x + dx, y: y + dy, width: wd, height: h), col)
        }
        switch kind {
        case .options:   // up and down chevrons
            for (dy, xs) in [(-4.0, [0.0]), (-3, [-1, 0, 1]), (-2, [-2, -1, 1, 2]), (-1, [-3, -2, 2, 3])] as [(CGFloat, [CGFloat])] {
                for dx in xs { px(dx, dy); px(dx, -dy + 5) }
            }
        case .visualisation:   // three slanted strokes
            for dx in [-2.0, 1, 4] as [CGFloat] { px(dx, -2, 1, 4); px(dx - 1, 2, 1, 3) }
        case .equaliser:   // three faders, their knobs at three heights
            for (i, k) in [(-3.0, 1.0), (0, -1), (3, -3)] as [(CGFloat, CGFloat)] { px(i, -4, 1, 9); px(i - 1, k, 3, 2) }
        case .playlist:   // a page of lines
            px(-4, -5, 8, 10, Self.rgb(0xD0DCF5))
            for dy in [-3.0, -1, 1, 3] as [CGFloat] { px(-3, dy, 6, 1, Self.rgb(0x0040B0)) }
        case .fullScreen:   // the frame with its four arrows
            px(-3, -3, 7, 1); px(-3, 3, 7, 1); px(-3, -2, 1, 5); px(3, -2, 1, 5)
            px(0, -6, 1, 2); px(0, 5, 1, 2); px(-6, 0, 2, 1); px(5, 0, 2, 1)
        case .skinMode:   // two windows overlapping
            let grey = Self.rgb(0x7B7B88)
            px(-6, -5, 7, 7, grey); px(-5, -4, 5, 5); px(-3, -1, 9, 8, grey); px(-2, 0, 7, 6)
        }
    }

    /// The volume knob (lautstaerke.png): 8 wide, a pale face lit from the left over ten rows that
    /// darken downwards, then a dark point four rows long.
    private func volumeKnob(_ r: NSRect) {
        let face: [UInt32] = [0xC5D1EE, 0xF9FDFF, 0xFFFFFF, 0xFFFFFF, 0xE3EBFF, 0xD3DCF2, 0xC1CBE3, 0x8C9AB8]
        for row in 0..<10 {
            let k = CGFloat(row) / 9 * 0.32   // the face greys by about a third towards its foot
            for (i, c) in face.enumerated() where !(row == 0 && (i == 0 || i == 7)) {   // the top corners round off
                fill(NSRect(x: r.minX + CGFloat(i), y: r.minY + CGFloat(row), width: 1, height: 1),
                     Self.rgb(c).blended(withFraction: k, of: Self.rgb(0x5D6A8B)) ?? Self.rgb(c))
            }
        }
        let tip: [(CGFloat, CGFloat, UInt32)] = [(0, 8, 0x384057), (0, 8, 0x262C52), (1, 6, 0x252B50), (2, 4, 0x2A3046)]
        for (row, t) in tip.enumerated() { fill(NSRect(x: r.minX + t.0, y: r.minY + 10 + CGFloat(row), width: t.1, height: 1), t.2) }
        fill(NSRect(x: r.minX + 2, y: r.minY + 10, width: 4, height: 1), 0x9EA8C1)   // the lit middle of the foot
    }

    private func sliderThumb(_ r: NSRect) {
        Self.rgb(0x2B3A80).setFill(); NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
        NSGradient(starting: Self.rgb(0xFFFFFF), ending: Self.rgb(0xB8C0D8))?
            .draw(in: NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 2.5, yRadius: 2.5), angle: 0)
    }

    /// The seek bar's double arrows, pale grey on the blue.
    private func arrows(x: CGFloat, y: CGFloat, left: Bool, on: Bool) {
        let c = Self.rgb(on ? 0xFFFFFF : 0xC8D0E8)
        for k in 0..<2 {
            let ox = x + CGFloat(k) * 7, t = NSBezierPath()
            if left { t.move(to: NSPoint(x: ox + 7, y: y)); t.line(to: NSPoint(x: ox, y: y + 3.5)); t.line(to: NSPoint(x: ox + 7, y: y + 7)) }
            else { t.move(to: NSPoint(x: ox, y: y)); t.line(to: NSPoint(x: ox + 7, y: y + 3.5)); t.line(to: NSPoint(x: ox, y: y + 7)) }
            t.close(); c.setFill(); t.fill()
        }
    }

    private func navGlyph(_ p: Part) {
        let r = rect(p), o: CGFloat = 0
        let c = glyph(p), y = r.minY + 4, t = NSBezierPath()
        c.setFill()
        if p == .prev {
            NSRect(x: r.minX + 9 + o, y: y, width: 2, height: 8).fill()
            t.move(to: NSPoint(x: r.minX + 19 + o, y: y)); t.line(to: NSPoint(x: r.minX + 12 + o, y: y + 4)); t.line(to: NSPoint(x: r.minX + 19 + o, y: y + 8))
        } else {
            NSRect(x: r.minX + 18 + o, y: y, width: 2, height: 8).fill()
            t.move(to: NSPoint(x: r.minX + 10 + o, y: y)); t.line(to: NSPoint(x: r.minX + 17 + o, y: y + 4)); t.line(to: NSPoint(x: r.minX + 10 + o, y: y + 8))
        }
        t.close(); t.fill()
    }

    private func speaker(x: CGFloat, y: CGFloat) {
        let o: CGFloat = 0, c = glyph(.mute)
        c.setFill()
        NSRect(x: x + o, y: y + 3 + o, width: 3, height: 4).fill()
        let cone = NSBezierPath(); cone.move(to: NSPoint(x: x + 3 + o, y: y + 3 + o)); cone.line(to: NSPoint(x: x + 7 + o, y: y + o))
        cone.line(to: NSPoint(x: x + 7 + o, y: y + 10 + o)); cone.line(to: NSPoint(x: x + 3 + o, y: y + 7 + o)); cone.close(); cone.fill()
        if state.muted {
            Self.rgb(0xC00000).setFill()
            for i in 0..<6 { NSRect(x: x + 9 + CGFloat(i) + o, y: y + 2 + CGFloat(i) + o, width: 1, height: 1).fill(); NSRect(x: x + 14 - CGFloat(i) + o, y: y + 2 + CGFloat(i) + o, width: 1, height: 1).fill() }
        } else {
            for (dx, dy, h) in [(9.0, 2.0, 1.0), (9, 5, 1), (9, 8, 1), (11, 1, 1), (11, 9, 1)] as [(CGFloat, CGFloat, CGFloat)] {
                NSRect(x: x + dx + o, y: y + dy + o, width: 2, height: h).fill()
            }
        }
    }

    /// The drop-down's arrow: two-pixel strokes meeting in a point (x is the left arm's top).
    private func chevron(x: CGFloat, y: CGFloat) {
        fill(NSRect(x: x, y: y, width: 1, height: 1), 0x4D6185); fill(NSRect(x: x + 6, y: y, width: 1, height: 1), 0x4D6185)
        for i in 1..<5 {
            fill(NSRect(x: x - 2 + CGFloat(i), y: y + CGFloat(i), width: 3, height: 1), 0x4D6185)
            fill(NSRect(x: x + 6 - CGFloat(i), y: y + CGFloat(i), width: 3, height: 1), 0x4D6185)
        }
        fill(NSRect(x: x + 3, y: y + 5, width: 1, height: 1), 0x4D6185)
    }

    private func playlistIcon(x: CGFloat, y: CGFloat) {
        fill(NSRect(x: x, y: y, width: 11, height: 15), 0x336666)
        fill(NSRect(x: x + 1, y: y + 1, width: 9, height: 13), NSColor.white)
        for i in 0..<5 { fill(NSRect(x: x + 3, y: y + 3 + CGFloat(i) * 2, width: 6, height: 1), 0x0066FF) }
    }

    /// The WMP icon: a blue disc with its white play arrow, an orange ring.
    private func drawCaptionIcon(x: CGFloat, y: CGFloat) {
        Self.rgb(0xF07252).setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 16, height: 16)).fill()
        Self.rgb(0x1C4CC2).setFill(); NSBezierPath(ovalIn: NSRect(x: x + 3, y: y + 3, width: 10, height: 10)).fill()
        let t = NSBezierPath(); t.move(to: NSPoint(x: x + 6, y: y + 5)); t.line(to: NSPoint(x: x + 11, y: y + 8)); t.line(to: NSPoint(x: x + 6, y: y + 11)); t.close()
        NSColor.white.setFill(); t.fill()
    }

    private func drawGrip(x: CGFloat, y: CGFloat) {
        for (i, j) in [(2, 0), (1, 1), (2, 1), (0, 2), (1, 2), (2, 2)] {
            fill(NSRect(x: x + CGFloat(i) * 4, y: y + CGFloat(j) * 4, width: 2, height: 2), 0x8A8A94)
            fill(NSRect(x: x + CGFloat(i) * 4 + 1, y: y + CGFloat(j) * 4 + 1, width: 1, height: 1), NSColor.white)
        }
    }

    /// Luna's caption buttons: white-edged rounded squares, blue (close red) shading down the face,
    /// lighter under the mouse, darker held; paler in an inactive window.
    private func captionButton(_ p: Part) {
        let r = rect(p), held = pressed == p && hover == p, lit = hot == p && pressed == nil
        let ramps = p == .close ? (isFront ? Self.closeFace : Self.closeFaceInactive) : (isFront ? Self.captionFace : Self.captionFaceInactive)
        let tint: (NSColor, CGFloat)? = held ? (.black, 0.25) : lit ? (.white, 0.2) : nil
        Self.rgb(isFront ? 0xFFFFFF : 0xBDCBEF).setFill(); NSBezierPath(roundedRect: r, xRadius: 2.5, yRadius: 2.5).fill()
        // Each row shades from a light left to a dark right; the upper rows are the lighter ramp,
        // the foot darkens (xp-film.png, rows 10 and 15 of the buttons).
        for row in 0..<19 {
            let t = max(0, min(1, CGFloat(row - 3) / 6)), foot: CGFloat = row > 15 ? CGFloat(row - 15) * 0.12 : 0
            for col in 0..<19 {
                let top = Self.rgb(ramps[0][col]), mid = Self.rgb(ramps[1][col])
                var c = top.blended(withFraction: t, of: mid) ?? mid
                if foot > 0 { c = c.blended(withFraction: foot, of: .black) ?? c }
                if let (tc, f) = tint { c = c.blended(withFraction: f, of: tc) ?? c }
                let corner = (row == 0 || row == 18) && (col == 0 || col == 18)
                fill(NSRect(x: r.minX + 1 + CGFloat(col), y: r.minY + 1 + CGFloat(row), width: 1, height: 1), corner ? c.blended(withFraction: 0.5, of: .white) ?? c : c)
            }
        }
        let w = NSColor.white, x = r.minX, y = r.minY
        switch p {
        case .minimize: fill(NSRect(x: x + 5, y: y + 13, width: 7, height: 3), w)
        case .maximize:
            fill(NSRect(x: x + 4, y: y + 5, width: 11, height: 3), w); fill(NSRect(x: x + 4, y: y + 15, width: 11, height: 1), w)
            fill(NSRect(x: x + 4, y: y + 8, width: 1, height: 7), w); fill(NSRect(x: x + 14, y: y + 8, width: 1, height: 7), w)
        default:
            for (k, cols) in [[5, 13], [4, 5, 6, 12, 13, 14], [5, 6, 7, 11, 12, 13], [6, 7, 8, 10, 11, 12], [7, 8, 9, 10, 11], [8, 9, 10]].enumerated() {
                for c in cols {
                    fill(NSRect(x: x + CGFloat(c), y: y + 5 + CGFloat(k), width: 1, height: 1), w)
                    fill(NSRect(x: x + CGFloat(c), y: y + 15 - CGFloat(k), width: 1, height: 1), w)
                }
            }
        }
    }

    // MARK: Text

    private func clock(_ s: Double) -> String { let t = max(0, Int(s)); return String(format: "%d:%02d", t / 60, t % 60) }

    /// The status line carries loading and errors, so the picture stays free (Lastenheft, Verhalten nach Quelle).
    private var statusText: String {
        if !state.status.isEmpty { return state.status }
        if state.isWeb { return state.title }
        return "Clip: " + state.title
    }

    private var timeText: String {
        let t = max(0, Int(state.time - (state.range?.lowerBound ?? 0)))
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    private func text(_ s: String, x: CGFloat, baseline: CGFloat, font f: NSFont? = nil, color: NSColor = .black,
                      width: CGFloat = 1000, alignRight: Bool = false) {
        guard !s.isEmpty else { return }
        let f = f ?? font, para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .paragraphStyle: para]
        let w = min(width, (s as NSString).size(withAttributes: attrs).width + 1)
        (s as NSString).draw(in: NSRect(x: alignRight ? x - w : x, y: baseline - f.ascender, width: max(0, w), height: f.ascender - f.descender),
                             withAttributes: attrs)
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
        var parts: [Part] = [.minimize, .maximize, .close, .play, .stop, .prev, .next, .rewind, .forward, .mute, .volume]
        if !state.isWeb { parts.append(.fullScreen) }
        parts += Self.menuTitles.indices.map { Part.menu($0) }
        if seekable { parts.insert(.thumb, at: 0) }
        return parts.first { rect($0).contains(p) && enabled($0) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let hit = part(at: p) else {
            if p.y < 30 { titleBarMouseDown(event) }
            else if seekable, trackRect.insetBy(dx: 0, dy: -5).contains(p) { seek(toX: p.x); dragging = true; pressed = .thumb }
            else if mediaRect.contains(p), event.clickCount == 2 { controls?.toggleFullscreen() }
            return
        }
        if case .menu(let i) = hit { openMenu(i); return }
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
        let h: Part? = rect(pr).contains(p) ? pr : nil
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
        default: break
        }
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - 226) / (122 + dx))))   // the thumb's centre over the track
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    private func setVolume(atX x: CGFloat) {
        controls?.setVolume(Float(max(0, min(1, (x - 298) / 42))))
    }

    /// WMP 8's menus, cut down to what a stream can do; Tools and About stay greyed.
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
        case "Tools": item("Options…", enabled: false)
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
        let names: [(Part, String)] = [(.play, state.playing ? "Pause" : "Play"), (.stop, "Stop"), (.prev, "Previous"), (.next, "Next"),
                                       (.rewind, "Rewind"), (.forward, "Fast Forward"), (.mute, "Mute, \(on(state.muted))"),
                                       (.fullScreen, "Full Screen"), (.maximize, "Maximize"), (.minimize, "Minimize"), (.close, "Close")]
        axParts = names.filter { enabled($0.0) && ($0.0 != .fullScreen || !state.isWeb) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        if enabled(.volume) {
            axParts.append(AccessibleHotspot.make(in: self, label: "Volume, \(Int((state.volume * 100).rounded())) percent", rect: rect(.volume), role: .slider) {})
        }
        if seekable {
            axParts.append(AccessibleHotspot.make(in: self, label: "Position, \(timeText)", rect: trackRect, role: .slider) {})
        }
        return axParts + (media.accessibilityChildren() ?? [])
    }

    // MARK: Measurements from xp-film.png / xp-inaktiv.png

    /// Caption rows 0–29 at the middle, active and inactive.
    private static let caption: [UInt32] = [
        0x0058EE, 0x3F97FF, 0x2B90FF, 0x0372FF, 0x0365F1, 0x005CE9, 0x0058E6, 0x0054E3, 0x0054E3, 0x0054E3, 0x0055E5, 0x0055E5, 0x0055E5, 0x0055E5, 0x0055E5,
        0x0055EA, 0x0055EA, 0x0058EE, 0x005BF2, 0x005AF5, 0x0060F9, 0x0164F9, 0x026AFE, 0x026AFE, 0x026AFE, 0x026AFE, 0x0065FD, 0x0060FC, 0x004DE3, 0x0043CF]
    private static let captionInactive: [UInt32] = [
        0x688DE0, 0x98B2E8, 0x9DB9EB, 0x8AACE7, 0x7EA2E4, 0x7B9DE1, 0x7A99E0, 0x7996DE, 0x7996DE, 0x7996DE, 0x7A96DF, 0x7A96DF, 0x7A96DF, 0x7A96E0, 0x7B97E0,
        0x7B99E1, 0x7B99E1, 0x7D9BE3, 0x7D9BE3, 0x7F9FE6, 0x7FA2E6, 0x80A5E7, 0x81A7E8, 0x82A9E9, 0x82A9E9, 0x81A7E8, 0x80A5E7, 0x7E9DE5, 0x7A93DF, 0x7A93DF]
    /// The caption buttons' face, rows 10 and 15 left to right (glyph pixels filled from their neighbours).
    private static let captionFace: [[UInt32]] = [
        [0x5886F6, 0x89AAF9, 0x8DADF9, 0x7FA3F8, 0x7199F8, 0x6A93F8, 0x648EF7, 0x5E8AF7, 0x5986F7, 0x5482F6, 0x5180F6, 0x4B7CF5, 0x4A7CF5, 0x4478F5, 0x3F75F5,
         0x3A72F4, 0x346CF2, 0x2A61E3, 0x1848BB],
        [0x3C72F4, 0x5987F6, 0x5D8AF7, 0x5D89F7, 0x5986F7, 0x5381F6, 0x4E7EF6, 0x477AF5, 0x4178F5, 0x3A74F5, 0x3472F5, 0x2C6FF5, 0x276CF5, 0x236AF6, 0x2069F6,
         0x2268F5, 0x2569F2, 0x2562E6, 0x194BBE]]
    private static let closeFace: [[UInt32]] = [
        [0xE87458, 0xEE9D89, 0xEFA18D, 0xED957F, 0xEB8A71, 0xEA836A, 0xE97D64, 0xE8785E, 0xE77359, 0xE76F54, 0xE66D51, 0xE5684B, 0xE5684A, 0xE46344, 0xE4603F,
         0xE35C3A, 0xE05634, 0xD24C2A, 0xAC3618],
        [0xE35D3C, 0xE87459, 0xE8775D, 0xE8765D, 0xE77259, 0xE66F53, 0xE56B4E, 0xE5674A, 0xE56244, 0xE55C3A, 0xE45730, 0xE4542C, 0xE45127, 0xE44F23, 0xE34C20, 0xE34D22,
         0xE14F25, 0xD54A25, 0xAF3719]]
    private static let captionFaceInactive: [[UInt32]] = [
        [0x6789E9, 0x809BEA, 0x829CEA, 0x7B97E9, 0x7492E9, 0x708FE9, 0x6D8CE9, 0x6A8AE9, 0x6887E9, 0x6584E8, 0x6382E8, 0x6080E7, 0x6080E7, 0x5D7DE7, 0x5A7BE7,
         0x577AE6, 0x5476E5, 0x4F70DD, 0x4663C8],
        [0x5A7FE9, 0x6889EA, 0x6A8BEA, 0x6A8AEA, 0x6888EA, 0x6585E9, 0x6283E9, 0x5F80E9, 0x5C7FE9, 0x587DE9, 0x557CE9, 0x517AE9, 0x4F78E9, 0x4D77E9, 0x4B76E9,
         0x4C76E8, 0x4E76E6, 0x4E72E0, 0x4866CC]]
    private static let closeFaceInactive: [[UInt32]] = [
        [0xB0809A, 0xB395B2, 0xB396B3, 0xB290AC, 0xB18AA5, 0xB187A1, 0xB0839F, 0xB0809C, 0xAF7D99, 0xAF7B97, 0xAE7995, 0xAE7692, 0xAE7691, 0xAD738E, 0xAD718B,
         0xAC6F89, 0xAB6B85, 0xA46580, 0x905A77],
        [0xAE758C, 0xB0809B, 0xB0819D, 0xB0809D, 0xB07E9B, 0xAF7C97, 0xAE7A95, 0xAE7792, 0xAE748E, 0xAE718A, 0xAE6F86, 0xAE6D83, 0xAE6B81, 0xAE697F, 0xAD687E,
         0xAD687E, 0xAC697F, 0xA6667F, 0x935C79]]
    private static let captionEdge: [UInt32] = [0x001ACF, 0x003BE0, 0x004BEB]
    private static let captionEdgeRight: [UInt32] = [0x000E7D, 0x0024A6, 0x0022B9, 0x0032C1]
    private static let captionEdgeInactive: [UInt32] = [0x5B68CD, 0x7480DC, 0x758CDD]
    /// Transparent pixels at each end of caption rows 0–4.
    private static let corner = [5, 3, 2, 1, 1]
    private static let frameLeft: [UInt32] = [0x0019CF, 0x0831D9, 0x166AEE, 0x0855DD]
    private static let frameRight: [UInt32] = [0x0048F1, 0x003DDC, 0x001DA0, 0x00138C]
    private static let frameLeftInactive: [UInt32] = [0x5B68CD, 0x7480DC, 0x758CDD, 0x758CDC]
    private static let frameRightInactive: [UInt32] = [0x7586DC, 0x7587DD, 0x6D74CD, 0x4F53BC]
    /// The deck above the screen, rows 50–64: in the middle and over the task list.
    private static let deckTop: [UInt32] = [0xC3C3CB, 0xB9B9C1, 0x9595A0, 0x9797A2, 0x9B9BA4, 0x9E9EA8, 0xA1A1AB, 0xA6A6B0, 0xABABB5, 0xB2B2B9, 0xB7B7BF, 0xBBBBC2, 0xBFBFC7, 0x9797A2, 0x8B8B97]
    private static let deckTopLeft: [UInt32] = [0xB7B7C0, 0xABABB4, 0x80808D, 0x82828E, 0x868692, 0x888894, 0x8B8B97, 0x90909B, 0x9494A0, 0x9999A3, 0x9D9DA7, 0xA1A1AB, 0xA4A4AE, 0xA7A7B1, 0xA8A8B2]
    /// Rows 65–88 left of the curve.
    private static let deckLeft: [UInt32] = [0xAAAAB3, 0xACACB5, 0xADADB7, 0xAEAEB7, 0xB1B1B9, 0xB4B4BC, 0xB5B5BE, 0xB7B7C0, 0xBBBBC2, 0xBCBCC3, 0xBEBEC6, 0xC1C1C8,
                                            0xC2C2CA, 0xC4C4CC, 0xC7C7CD, 0xC9C9D0, 0xCACAD1, 0xCDCDD4, 0xCECED5, 0xD1D1D6, 0xD2D2D8, 0xD4D4D9, 0xB3B3BC, 0xADADB7]
    /// The screen's title strip, rows 65–86.
    private static let strip: [UInt32] = [0xACACAC, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xECECF9, 0xDBDBE6, 0xCDCDD8, 0xC2C2CD, 0xB9B9C2, 0xAEAEB7,
                                          0xA3A3AC, 0x9B9BA3, 0x929298, 0x87878D, 0x808087, 0x87878D, 0x919197, 0x96969F, 0x9D9DA6, 0x868690, 0x585864]
    /// The logo's corner, rows 473–531, and the right-hand panel below the status line.
    private static let deckBottomLeft: [UInt32] = [
        0x3B4381, 0x343977, 0x38407D, 0x343977, 0x93939E, 0x9D9DA8, 0x9999A4, 0x848492, 0x868692, 0x878793, 0x888895, 0x888895, 0x8A8A96, 0x8B8B97, 0x8B8B99,
        0x8C8C98, 0x90909B, 0x91919C, 0x91919C, 0x91919C, 0x93939E, 0x94949F, 0x9595A0, 0x9696A1, 0x9797A2, 0x9797A2, 0x9999A4, 0x9B9BA4, 0x9B9BA6, 0x9C9CA7,
        0x9D9DA7, 0x9D9DA8, 0x9D9DA8, 0x9E9EA9, 0xA0A0AA, 0xA0A0AA, 0xA0A0AB, 0xA1A1AB, 0xA2A2AC, 0xA3A3AD, 0xA4A4AE, 0xA7A7B0, 0xA7A7B1, 0xA9A9B3, 0xAAAAB4,
        0xACACB5, 0xADADB6, 0xAEAEB7, 0xB1B1B9, 0xB2B2BB, 0xB4B4BC, 0xB6B6BE, 0xB7B7C0, 0xB9B9C1, 0xBBBBC3, 0xBCBCC3, 0xBEBEC6, 0xBEBEC6, 0xBFBFC7, 0xC0C0C8,
        0xC1C1C9, 0xC2C2CA, 0xC3C3CA, 0xC4C4CB, 0xC4C4CC, 0xC7C7CD, 0xC7C7CE, 0xC8C8CE, 0xC9C9D0, 0xCACAD1, 0xCACAD1, 0xCCCCD3, 0xCDCDD4, 0xCDCDD4, 0xCECED5,
        0xD0D0D6, 0xD1D1D6, 0xD2D2D8, 0xD3D3D8, 0xD4D4D9, 0xD4D4DB, 0xD5D5DB, 0xD6D6DC, 0xD7D7DD, 0xD7D7DD, 0xD9D9DF, 0xCBCBD1, 0xBCBCC3, 0xBDBDC6]
    /// Its two darker left columns.
    private static let deckBottomEdge: [[UInt32]] = [
        [0x4E5692, 0x7C7E93, 0x9494A0, 0x848491, 0x767684, 0x6D6D7C, 0x6D6D7C, 0x6D6D7C, 0x71717E, 0x71717E, 0x737380, 0x737380, 0x737380, 0x747482, 0x747482,
         0x747482, 0x767684, 0x787886, 0x787886, 0x787886, 0x787886, 0x797987, 0x7C7C89, 0x7C7C89, 0x7C7C89, 0x7C7C89, 0x7D7D8A, 0x7F7F8B, 0x7F7F8B, 0x80808C,
         0x80808C, 0x818190, 0x818190, 0x828290, 0x838391, 0x838391, 0x868692, 0x868692, 0x868692, 0x878793, 0x888895, 0x898996, 0x898996, 0x8C8C98, 0x8C8C98,
         0x8E8E9B, 0x91919C, 0x92929D, 0x92929E, 0x93939E, 0x9696A1, 0x9696A1, 0x9898A3, 0x9B9BA6, 0x9C9CA7, 0x9D9DA7, 0x9E9EA8, 0x9E9EA9, 0xA0A0A9, 0xA1A1AB,
         0xA2A2AC, 0xA2A2AD, 0xA3A3AD, 0xA6A6AE, 0xA7A7B1, 0xA7A7B1, 0xA7A7B1, 0xA8A8B2, 0xA9A9B3, 0xABABB3, 0xABABB4, 0xACACB6, 0xADADB6, 0xAEAEB7, 0xAEAEB8,
         0xB1B1B8, 0xB2B2B9, 0xB2B2BC, 0xB3B3BC, 0xB4B4BD, 0xB6B6BE, 0xB6B6BE, 0xB7B7BF, 0xB8B8C1, 0xB9B9C2, 0xB9B9C2, 0xB5B5BE, 0xAAAAB4, 0xAAAAB3],
        [0x4B51AA, 0x404788, 0x656E9A, 0xABABB3, 0x9C9CA6, 0x898995, 0x81818E, 0x80808C, 0x80808C, 0x81818E, 0x828291, 0x838391, 0x868692, 0x868693, 0x868693,
         0x878794, 0x878794, 0x898995, 0x8A8A96, 0x8A8A96, 0x8A8A96, 0x8A8A96, 0x8C8C98, 0x8C8C98, 0x8E8E99, 0x8E8E9B, 0x8E8E9B, 0x90909B, 0x91919C, 0x92929E,
         0x92929E, 0x92929E, 0x92929E, 0x94949F, 0x9595A0, 0x9595A0, 0x9595A0, 0x9696A1, 0x9696A1, 0x9797A2, 0x9898A3, 0x9999A3, 0x9999A4, 0x9C9CA7, 0x9D9DA7,
         0x9E9EA9, 0xA0A0AA, 0xA1A1AB, 0xA2A2AC, 0xA2A2AC, 0xA4A4AE, 0xA6A6B0, 0xA9A9B1, 0xA9A9B2, 0xABABB4, 0xACACB5, 0xACACB6, 0xADADB6, 0xAEAEB7, 0xB0B0B8,
         0xB0B0B9, 0xB1B1B9, 0xB2B2BB, 0xB4B4BC, 0xB4B4BC, 0xB5B5BD, 0xB6B6BF, 0xB7B7BF, 0xB7B7C0, 0xB8B8C1, 0xB9B9C1, 0xBBBBC2, 0xBBBBC3, 0xBCBCC3, 0xBDBDC4,
         0xBDBDC6, 0xBFBFC6, 0xC0C0C7, 0xC1C1C8, 0xC1C1C8, 0xC2C2CA, 0xC3C3CB, 0xC4C4CC, 0xC4C4CC, 0xC6C6CD, 0xC7C7CE, 0xBDBDC3, 0xACACB6, 0xAEAEB8]]
    private static let deckRight: [UInt32] = [
        0xC3C3C3, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xECECF7, 0xDBDBE3, 0xCDCDD8, 0xC2C2CD, 0xC0C0C9, 0xC0C0C9, 0xC0C0C9, 0xBEBEC7, 0xBEBEC7, 0xBCBCC4,
        0xB9B9C2, 0xB5B5BC, 0xAEAEB7, 0xA6A6AC, 0x9D9DA3, 0x94949B, 0x8B8B92, 0x89898D, 0x89898D, 0x8C8C93, 0x929298, 0x9B9BA2, 0x8E8E96, 0x78788A, 0x787889,
        0x8E8E9D, 0x797987, 0x848491, 0x898995, 0x8C8C98, 0x91919C, 0x94949F, 0x9797A2, 0x9B9BA6, 0xA0A0AA, 0xA3A3AD, 0xA7A7B1, 0xAAAAB4, 0xAEAEB7, 0xB3B3BC,
        0xB7B7C0, 0xBCBCC3, 0xC1C1C8, 0xC4C4CC, 0xCACAD1, 0xCDCDD4, 0xD2D2D8, 0xD6D6DC, 0xDBDBDF, 0xDEDEE2, 0xE1E1E6, 0xE5E5E9, 0xD0D0D6, 0xD4D4D9]
    private static let panelEnd: [UInt32] = [0x3D3D44, 0x8A8A92]
    /// The playlist's silver rim, the nine columns at the right.
    private static let rim: [UInt32] = [0xA3A3A3, 0xF8F8F8, 0xD3D3DE, 0xC4C4D0, 0xBCBCC7, 0xECECF1, 0xFEFEFF, 0xB5B5BD, 0x68686C]
    /// The task list's blue, columns 4–91.
    private static let pane: [UInt32] = [
        0x6D74E8, 0x6E74E9, 0x5459BC, 0x5056B3, 0x4D54AC, 0x4A52A3, 0x4A51A0, 0x49519F, 0x49519F, 0x49519F, 0x49539F, 0x4B53A0, 0x4B54A1, 0x4B55A1, 0x4B55A1,
        0x4C56A1, 0x4C57A2, 0x4C58A3, 0x4D5BA3, 0x4E5CA6, 0x4E5DA4, 0x4F5EA6, 0x4F60A9, 0x5261A9, 0x5261A9, 0x5363AA, 0x5364AB, 0x5364AC, 0x5464AC, 0x5567AD,
        0x5568AE, 0x5568AE, 0x5669B0, 0x566AAE, 0x566AB0, 0x566BB0, 0x576CB2, 0x586EB2, 0x586EB3, 0x596EB3, 0x5971B3, 0x5971B3, 0x5971B4, 0x5972B4, 0x5B73B4,
        0x5B73B4, 0x5B74B4, 0x5C74B4, 0x5C75B4, 0x5C75B5, 0x5C76B5, 0x5C77B6, 0x5D77B6, 0x5C77B6, 0x5D77B6, 0x5D78B7, 0x5E79B7, 0x5E79B7, 0x5E7BB7, 0x5E7BB7,
        0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7,
        0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5F7CBB, 0x6280C2, 0x6787CC, 0x7EA3EC, 0x5F7CB1]
    /// The transport panel, rows 473–531.
    private static let panel: [UInt32] = [
        0x5F7CB2, 0x7EA3EB, 0x88B1FD, 0x89B2FF, 0x7EA4F7, 0x7396E3, 0x6A8BD1, 0x6382C4, 0x5F7CBB, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7,
        0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E7BB7, 0x5E79B7, 0x5E79B7, 0x5D78B6, 0x5C77B6, 0x5C77B5, 0x5C77B6, 0x5C75B4, 0x5C75B4, 0x5C74B4, 0x5B73B4,
        0x5B72B4, 0x586FB2, 0x586FB1, 0x566CAF, 0x566BAE, 0x5367A9, 0x5164A9, 0x5062A6, 0x4F60A6, 0x4F60A6, 0x4F60A6, 0x5062A6, 0x5062A6, 0x4D5FA3, 0x4D5BA0,
        0x4A589D, 0x49569C, 0x475399, 0x475298, 0x465198, 0x464F98, 0x464E97, 0x474F9B, 0x484F9F, 0x464B99, 0x3D4289, 0x383D83, 0x3B3E86, 0x474A9C]
    private static let playlistHead: [UInt32] = [
        0x89B3FF, 0x89B2FF, 0x89B2FF, 0x89B2FF, 0x7EA4F7, 0x7396E3, 0x6A8BD1, 0x6E8FD6, 0x6A8BD1, 0x6583C8, 0x6483C2, 0x607DBD, 0x5E7BB8, 0x5D79B6, 0x5D78B6,
        0x5D77B5, 0x5C76B5, 0x5C75B4, 0x5C75B5, 0x5B73B4, 0x5973B4, 0x586FB0, 0x566DAD, 0x5469AA, 0x5367A8, 0x4F62A4, 0x4E60A1, 0x4B5D9E, 0x4A5A9C, 0x49589C,
        0x4B5C9F, 0x4C59A3, 0x48539C, 0x3F498A, 0x3B4184, 0x373C7D, 0x282B5C]
    /// First black pixel of rows 460–472: the status line's rounded left end.
    private static let statusCorner = [93, 93, 94, 94, 95, 95, 96, 97, 98, 99, 101, 103, 106]
    /// First blue pixel of rows 50–64: the header's slanted left edge.
    private static let headSlant = [468, 465, 463, 462, 461, 460, 458, 457, 456, 455, 454, 453, 452, 451, 450]
    private static let dropButton: [UInt32] = [
        0xE1EAFE, 0xD4E1FC, 0xCEDBFD, 0xC8D6FB, 0xC5D6FC, 0xC2D3FC, 0xBFD1FC, 0xBDCFFC, 0xBACDFC, 0xB9CDFB, 0xB8CCFB, 0xB7CCFB, 0xB6CDFB, 0xB2CDFB, 0xB1CBFA,
        0xB0CAF9, 0xAEC8F7, 0xACC6F5, 0xA9C2F2, 0xA5BEEE]
    /// The lit entry's band, rows 108–144 at its dark left end.
    private static let nowPlaying: [UInt32] = [
        0x0A176C, 0x071976, 0x071976, 0x0A1F7F, 0x0A1F7F, 0x0A1F7F, 0x0A1F7F, 0x052083, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182,
        0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x0A2182, 0x031C7E, 0x0A1F7F, 0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E,
        0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E, 0x031C7E]
    /// The play disc's face top to foot, normal, under the mouse and held.
    private static let faceNormal: [UInt32] = [
        0xEEF4FF, 0xFDFFFF, 0xFFFFFF, 0xFCFFFF, 0xF8FDFF, 0xEFF6FF, 0xE4EDFF, 0xD6DEF2, 0xC5CDE0, 0xBCC5DA, 0xB3BCD3, 0xAEB8CF, 0xA8B2CB, 0x9FAAC5, 0x909EBC,
        0x7384AB, 0x586CAD]
    private static let faceHot: [UInt32] = [
        0xF9FDFF, 0xF7FCFF, 0xF4F9FF, 0xECF2FC, 0xD5E3FB, 0xCCDAF6, 0xBDCDF1, 0xB0C3EC, 0xA3BBE8, 0x99B4E6, 0x8EC0ED, 0x89C7EF, 0x69BDEB]
    private static let faceHeld: [UInt32] = [
        0xA0ABBA, 0xCDD5EA, 0xD8E0F3, 0xD3DCEF, 0xCAD2E6, 0xBEC6DA, 0xB1BACD, 0xA4AFC5, 0x98A4BE, 0x8C9DBA, 0x8CA5C2, 0x7488BB, 0x546DAF]
    /// First blue pixel of rows 65–90: the task list's curved top.
    private static let taskTop = [88, 86, 85, 84, 82, 81, 80, 79, 77, 76, 74, 72, 70, 68, 66, 64, 61, 59, 56, 52, 49, 44, 39, 29, 7, 5]
    /// First blue pixel of rows 443–531: the logo's corner.
    private static let logoEdge = [
        4, 5, 5, 7, 26, 36, 41, 45, 49, 52, 55, 58, 60, 63, 65, 67, 69, 71, 72, 74, 76, 77, 79, 80, 81, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96,
        97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127,
        128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 142, 143, 145, 147, 151, 154]
    /// Last blue pixel of rows 473–531: the transport panel's right end.
    private static let panelRight = [
        381, 380, 380, 380, 380, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 379, 380, 380, 380, 380, 381, 382,
        377, 373, 370, 368, 366, 365, 363, 362, 361, 360, 359, 358, 357, 356, 355, 354, 353, 352, 351, 350, 349, 348, 347, 345, 344, 342, 340, 337, 333]
}
