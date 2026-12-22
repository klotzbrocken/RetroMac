import AppKit

/// QuickTime Player 7.0 on Mac OS X 10.4 Tiger (2005). No capture of it is in
/// docs/reference/stream-player, so nothing here is measured: the layout and the shades follow
/// what the shipping player looked like, drawn with Core Graphics vectors (QuickTime 7's look is
/// smooth gradients, not pixel art). One window of Tiger's smooth light-grey metal — not the
/// brushed texture of QuickTime 4 and 5 — with rounded corners: the title bar with the three Aqua
/// lights and the centred title on the metal, the film filling the width with no well round it,
/// and under it the controller on the same metal. Its first row is the current time and the long
/// timeline (a recessed rounded groove, the part played shaded, a small dark triangle for the
/// playhead); its second the speaker and volume slider at the left, back, a larger Play/Pause and
/// forward in the middle (grey glossy buttons with black glyphs) and the size grip at the right.
/// A live stream has no playhead: "Live" or the stream's status stands where the timeline was.
final class QuickTime7Skin: StreamPlayerSkinView {
    private enum Part: Hashable { case close, minimize, zoom, rewind, play, forward, volume, track, grip }
    private var pressed: Part?
    private var hover: Part?          // the pressed part while the mouse is still over it
    private var gripStart: (mouse: NSPoint, frame: NSRect)?

    private static let barH: CGFloat = 22
    private static let controllerH: CGFloat = 60
    private static let webFootH: CGFloat = 16       // a web page keeps a strip of metal for the grip
    private let timeFont = NSFont(name: "LucidaGrande", size: 11) ?? .systemFont(ofSize: 11)

    // MARK: Geometry (flipped, points)

    override var mediaRect: NSRect {
        let foot = state.isWeb ? Self.webFootH : Self.controllerH
        return NSRect(x: 0, y: Self.barH, width: bounds.width, height: max(0, bounds.height - Self.barH - foot))
    }
    override var minimumSize: NSSize { NSSize(width: 320, height: Self.barH + Self.controllerH + 90) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width, height: size.height + Self.barH + Self.controllerH) }

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var bar: NSRect { NSRect(x: 0, y: 0, width: bounds.width, height: Self.barH) }
    private var row1: CGFloat { mediaRect.maxY + 15 }
    private var row2: CGFloat { mediaRect.maxY + 39 }
    private var track: NSRect { NSRect(x: 72, y: row1 - 4.5, width: max(20, bounds.width - 72 - 14), height: 9) }
    private var volTrack: NSRect { NSRect(x: 34, y: row2 - 2.5, width: 52, height: 5) }
    private var fraction: CGFloat {
        guard let r = state.range, r.upperBound > r.lowerBound else { return 0 }
        return CGFloat(max(0, min(1, (state.time - r.lowerBound) / (r.upperBound - r.lowerBound))))
    }

    private func rect(_ p: Part) -> NSRect {
        func box(_ cx: CGFloat, _ r: CGFloat) -> NSRect { NSRect(x: cx - r, y: row2 - r, width: 2 * r, height: 2 * r) }
        let lights = AquaChrome.lightRects(in: bar, flipped: true)
        let mid = bounds.midX.rounded()
        switch p {
        case .close: return lights[0]
        case .minimize: return lights[1]
        case .zoom: return lights[2]
        case .rewind: return box(mid - 33, 11)
        case .play: return box(mid, 14)
        case .forward: return box(mid + 33, 11)
        case .volume: return volTrack.insetBy(dx: -6, dy: -6)
        case .track: return track.insetBy(dx: -5, dy: -5)
        case .grip: return NSRect(x: bounds.width - 16, y: bounds.height - 16, width: 16, height: 16)
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .play, .volume: return !state.isWeb
        case .rewind, .forward, .track: return seekable
        default: return true
        }
    }

    private func contains(_ p: Part, _ pt: NSPoint) -> Bool {
        let r = rect(p)
        switch p {
        case .close, .minimize, .zoom, .rewind, .play, .forward: return hypot(pt.x - r.midX, pt.y - r.midY) <= r.width / 2 + 1
        default: return r.contains(pt)
        }
    }

    // MARK: Drawing

    private static func grey(_ v: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: v / 255, green: v / 255, blue: v / 255, alpha: a) }

    /// A vertical ramp of greys from the top of `r` (screen top: the view is flipped) to its bottom.
    private static func down(_ greys: [CGFloat], _ a: CGFloat, _ r: NSRect, at locs: [CGFloat]? = nil) {
        let locs = locs ?? greys.indices.map { CGFloat($0) / CGFloat(max(1, greys.count - 1)) }
        NSGradient(colors: greys.map { grey($0, a) }, atLocations: locs, colorSpace: .sRGB)?
            .draw(from: NSPoint(x: 0, y: r.minY), to: NSPoint(x: 0, y: r.maxY), options: [])
    }

    /// Tiger's smooth metal: light at the top, darkening downward; paler and flatter behind.
    private func metal(_ r: NSRect, top: CGFloat, bottom: CGFloat) {
        let (t, b) = isFront ? (top, bottom) : (top + (255 - top) * 0.35, bottom + (255 - bottom) * 0.45)
        NSGradient(starting: Self.grey(t), ending: Self.grey(b))?.draw(from: NSPoint(x: 0, y: r.minY), to: NSPoint(x: 0, y: r.maxY), options: [])
    }

    override func draw(_ dirtyRect: NSRect) {
        let outline = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        let m = mediaRect
        metal(bar, top: 0xE8, bottom: 0xC4)
        let foot = NSRect(x: 0, y: m.maxY, width: bounds.width, height: bounds.height - m.maxY)
        metal(foot, top: 0xD6, bottom: 0xA6)
        Self.grey(0xFF, 0.75).setFill()                                 // the light top edges
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: m.maxY + 1, width: bounds.width, height: 1).fill()
        Self.grey(isFront ? 0x5C : 0x8C).setFill()                      // dark lines against the film
        NSRect(x: 0, y: m.minY - 1, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: m.maxY, width: bounds.width, height: 1).fill()
        NSColor.black.setFill(); m.fill()                               // the film letterboxes on black
        NSGraphicsContext.restoreGraphicsState()
        Self.grey(isFront ? 0x5A : 0x96).setStroke()
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
        edge.lineWidth = 1; edge.stroke()

        for (p, kind) in [(Part.close, SnowLeopardChrome.Light.close), (.minimize, .minimize), (.zoom, .zoom)] {
            AquaGem.draw(rect(p), kind, active: isFront, pressed: pressed == p && hover == p, flipped: true)
        }
        AquaChrome.title(state.title, bar: bar, active: isFront, flipped: true, minX: rect(.zoom).maxX, maxX: bounds.width - rect(.zoom).maxX)
        if !state.isWeb { drawController() }
        drawGrip()
    }

    /// Faded behind and where a control has nothing to do, as Tiger greyed them.
    private func alpha(_ p: Part) -> CGFloat { !enabled(p) ? 0.35 : (isFront ? 1 : 0.55) }

    private func drawController() {
        // The first row: the time, then the timeline — or what a live stream is doing.
        let start = state.range?.lowerBound ?? 0
        let ink: [NSAttributedString.Key: Any] = [.font: timeFont, .foregroundColor: Self.grey(0x10, isFront ? 1 : 0.55)]
        let time = Self.time(state.time - start) as NSString
        time.draw(at: NSPoint(x: 10, y: row1 - timeFont.ascender + 4), withAttributes: ink)
        let words = !state.status.isEmpty ? state.status : (seekable ? "" : "Live")
        let tr = track
        if words.isEmpty {
            groove(tr, filled: tr.width * fraction, alpha: alpha(.track))
            playhead(x: tr.minX + tr.width * fraction, alpha: alpha(.track))
        } else {
            let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
            var a = ink; a[.paragraphStyle] = para
            (words as NSString).draw(in: NSRect(x: tr.minX, y: row1 - timeFont.ascender + 4, width: tr.width, height: 16), withAttributes: a)
        }

        // The second row: speaker and volume, the transport.
        let va = alpha(.volume)
        speaker(x: 14, alpha: va)
        let v = CGFloat(state.muted ? 0 : max(0, min(1, state.volume)))
        let vt = volTrack
        groove(vt, filled: vt.width * v, alpha: va)
        knob(NSPoint(x: vt.minX + vt.width * v, y: vt.midY), alpha: va)

        button(.rewind) { c in Self.arrows(c, left: true) }
        button(.play) { c in
            let p = NSBezierPath()
            if self.state.playing {
                p.appendRect(NSRect(x: c.x - 5.5, y: c.y - 6.5, width: 4, height: 13)); p.appendRect(NSRect(x: c.x + 1.5, y: c.y - 6.5, width: 4, height: 13))
            } else {
                p.move(to: NSPoint(x: c.x - 4, y: c.y - 7.5)); p.line(to: NSPoint(x: c.x + 8, y: c.y)); p.line(to: NSPoint(x: c.x - 4, y: c.y + 7.5)); p.close()
            }
            p.fill()
        }
        button(.forward) { c in Self.arrows(c, left: false) }
    }

    /// A recessed rounded groove: dark along its top, light along its bottom lip; the part up to
    /// the playhead (or the knob) shaded.
    private func groove(_ r: NSRect, filled: CGFloat, alpha: CGFloat) {
        let rad = r.height / 2
        let path = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        Self.down([0xB4, 0xF4], alpha, r)
        if filled > 0 {
            let lit = NSRect(x: r.minX, y: r.minY, width: filled, height: r.height)
            NSGraphicsContext.saveGraphicsState(); lit.clip()
            Self.down([0x6E, 0xA6], alpha, r)
            NSGraphicsContext.restoreGraphicsState()
        }
        Self.grey(0, 0.25 * alpha).setFill()                              // the inner shadow under the top edge
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1.5).fill()
        NSGraphicsContext.restoreGraphicsState()
        Self.grey(0x4C, alpha).setStroke(); path.lineWidth = 0.75; path.stroke()
        Self.grey(0xFF, 0.6 * alpha).setFill()                            // the lit lip below
        NSRect(x: r.minX + rad, y: r.maxY + 0.5, width: r.width - 2 * rad, height: 1).fill()
    }

    /// QuickTime 7's playhead: a small dark triangle pointing down into the groove.
    private func playhead(x: CGFloat, alpha: CGFloat) {
        let x = x.rounded() + 0.5, top = track.minY - 3
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x - 5, y: top)); p.line(to: NSPoint(x: x + 5, y: top)); p.line(to: NSPoint(x: x, y: top + 9)); p.close()
        Self.grey(0x1A, alpha).setFill(); p.fill()
        Self.grey(0xFF, 0.5 * alpha).setStroke(); p.lineWidth = 0.75; p.stroke()
    }

    /// The volume knob: a small glossy grey bead.
    private func knob(_ c: NSPoint, alpha: CGFloat) {
        let o = NSBezierPath(ovalIn: NSRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10))
        NSGraphicsContext.saveGraphicsState(); o.addClip(); Self.down([0xFC, 0xA8], alpha, o.bounds); NSGraphicsContext.restoreGraphicsState()
        Self.grey(0x50, alpha).setStroke(); o.lineWidth = 0.75; o.stroke()
    }

    /// A round grey glossy button: a soft shadow under it, a dark rim, the body light at the top
    /// and the bottom and greyer through the middle, a gloss across the top, the black glyph.
    private func button(_ p: Part, glyph: (NSPoint) -> Void) {
        let r = rect(p), a = alpha(p), held = pressed == p && hover == p
        let disc = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5))
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = Self.grey(0, 0.35 * a); sh.shadowOffset = NSSize(width: 0, height: -1); sh.shadowBlurRadius = 1.5
        sh.set(); Self.grey(0x80, a).setFill(); disc.fill()
        NSGraphicsContext.restoreGraphicsState()
        let body: [CGFloat] = held ? [0xA4, 0x8C, 0x9A, 0xC0] : [0xF6, 0xD8, 0xCC, 0xF0]
        NSGraphicsContext.saveGraphicsState(); disc.addClip(); Self.down(body, a, r, at: [0, 0.48, 0.52, 1]); NSGraphicsContext.restoreGraphicsState()
        Self.grey(held ? 0x3C : 0x5E, a).setStroke(); disc.lineWidth = 1; disc.stroke()
        let g = r.insetBy(dx: r.width * 0.2, dy: 0)
        let gloss = NSBezierPath(ovalIn: NSRect(x: g.minX, y: r.minY + 1.5, width: g.width, height: r.height * 0.42))
        NSGraphicsContext.saveGraphicsState(); gloss.addClip()
        NSGradient(starting: Self.grey(0xFF, 0.85 * a), ending: Self.grey(0xFF, 0.1 * a))?.draw(from: NSPoint(x: 0, y: gloss.bounds.minY), to: NSPoint(x: 0, y: gloss.bounds.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
        Self.grey(held ? 0 : 0x08, a).setFill()
        glyph(NSPoint(x: r.midX, y: r.midY))
    }

    private static func arrows(_ c: NSPoint, left: Bool) {
        let s: CGFloat = left ? -1 : 1, p = NSBezierPath()
        for base in [c.x - s * 6.5, c.x] {
            p.move(to: NSPoint(x: base, y: c.y - 4.5)); p.line(to: NSPoint(x: base + s * 6.5, y: c.y)); p.line(to: NSPoint(x: base, y: c.y + 4.5)); p.close()
        }
        p.fill()
    }

    /// The speaker: a box and cone, and two arcs of sound.
    private func speaker(x: CGFloat, alpha: CGFloat) {
        let cy = row2
        Self.grey(0x10, alpha).set()
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x - 4, y: cy - 2)); p.line(to: NSPoint(x: x - 1, y: cy - 2)); p.line(to: NSPoint(x: x + 3, y: cy - 5.5))
        p.line(to: NSPoint(x: x + 3, y: cy + 5.5)); p.line(to: NSPoint(x: x - 1, y: cy + 2)); p.line(to: NSPoint(x: x - 4, y: cy + 2)); p.close()
        p.fill()
        for k in 0..<2 {
            let a = NSBezierPath()
            a.appendArc(withCenter: NSPoint(x: x + 3, y: cy), radius: CGFloat(4 + 3 * k), startAngle: -45, endAngle: 45)
            a.lineWidth = 1.1; a.stroke()
        }
    }

    /// The size grip: three diagonal rules, each dark with a light line beside it.
    private func drawGrip() {
        let w = bounds.width, h = bounds.height
        for k in 0..<3 {
            let d = CGFloat(4 + 4 * k)
            for (off, c) in [(CGFloat(0), Self.grey(0x6A, isFront ? 1 : 0.5)), (1, Self.grey(0xFF, 0.7))] {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: w - 3 - d + off, y: h - 3)); p.line(to: NSPoint(x: w - 3, y: h - 3 - d + off))
                c.setStroke(); p.lineWidth = 1; p.stroke()
            }
        }
    }

    static func time(_ s: Double) -> String {
        let t = max(0, Int(s.rounded()))
        return String(format: "%02d:%02d:%02d", min(99, t / 3600), t / 60 % 60, t % 60)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if contains(.grip, p), let w = window {
            pressed = .grip; gripStart = (NSEvent.mouseLocation, w.frame); return
        }
        let parts: [Part] = state.isWeb ? [.close, .minimize, .zoom] : [.close, .minimize, .zoom, .rewind, .play, .forward, .volume, .track]
        guard let hit = parts.first(where: { contains($0, p) && enabled($0) }) else {
            if p.y < Self.barH { titleBarMouseDown(event) }
            else if mediaRect.contains(p), event.clickCount == 2, !state.isWeb { controls?.toggleFullscreen() }
            else if !mediaRect.contains(p) { window?.performDrag(with: event) }   // metal windows move by their metal
            return
        }
        pressed = hit; hover = hit
        if hit == .rewind || hit == .forward { pressScan(hit == .rewind ? -1 : 1) }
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
            if h != hover { hover = h; needsDisplay = true; if h == nil { endScan() } }
        case nil: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; hover = nil; gripStart = nil; needsDisplay = true }
        guard !endScan(), let pr = pressed, hover == pr, ![.volume, .track, .grip].contains(pr) else { return }
        perform(pr)
    }

    private func perform(_ pr: Part) {
        switch pr {
        case .close: controls?.closePlayer()
        case .minimize: controls?.minimizePlayer()
        case .zoom: controls?.zoomPlayer()   // full screen stays with a double click on the picture
        case .play: controls?.togglePlay()
        // A click steps ten seconds; held, the arrows scan (pressScan).
        case .rewind: controls?.step(-10)
        case .forward: controls?.step(10)
        default: break
        }
    }

    private func setVolume(atX x: CGFloat) {
        let v = Float(max(0, min(1, (x - volTrack.minX) / volTrack.width)))
        state.volume = v            // the knob answers at once; the session confirms it a moment later
        controls?.setVolume(v)
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - track.minX) / track.width)))
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    // MARK: Accessibility

    private var axParts: [Any] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "QuickTime Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? {
        let names: [(Part, String)] = [(.close, "Close"), (.minimize, "Minimize"), (.zoom, "Full screen"),
                                       (.rewind, "Back 10 seconds"), (.play, state.playing ? "Pause, playing" : "Play, paused"),
                                       (.forward, "Forward 10 seconds")]
        axParts = names.filter { enabled($0.0) && (!state.isWeb || [.close, .minimize, .zoom].contains($0.0)) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        if enabled(.volume) {
            axParts.append(AccessibleHotspot.make(in: self, label: "Volume, \(state.muted ? 0 : Int((state.volume * 100).rounded())) percent", rect: rect(.volume), role: .slider) {})
        }
        if seekable, let r = state.range {
            axParts.append(AccessibleHotspot.make(in: self, label: "Position, \(Self.time(state.time - r.lowerBound)) of \(Self.time(r.upperBound - r.lowerBound))", rect: rect(.track), role: .slider) {})
        }
        return axParts + (media.accessibilityChildren() ?? [])
    }
}
