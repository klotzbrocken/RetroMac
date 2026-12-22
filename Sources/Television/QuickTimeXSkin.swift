import AppKit

/// QuickTime Player X (10.0) on Mac OS X 10.6 Snow Leopard. No capture of it is in
/// docs/reference/stream-player, so this follows the shipping player's layout rather than
/// measured pixels. The window is the film with its corners rounded; a dark title bar lies over
/// its top and the floating controller over its bottom: volume, rewind, play, fast forward, the
/// share button (here the channels) and full screen, and below them the elapsed time, the
/// timeline and the time left, or "Live Broadcast". Both fade away when the pointer leaves the
/// window, or rests while the film plays, and come back when it moves.
final class QuickTimeXSkin: StreamPlayerSkinView {
    private let overlay = QTXOverlay()
    private var hideTimer: Timer?
    private var shown = true

    required init(media: NSView) {
        super.init(media: media)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        overlay.skin = self
        addSubview(overlay)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var state: StreamPlayerState { didSet { if state.shown != oldValue.shown { overlay.needsDisplay = true; if keepShown { show(true) } } } }
    override var isFront: Bool { didSet { overlay.needsDisplay = true } }

    /// A web page keeps its top clear of the bar; a film runs under it.
    override var mediaRect: NSRect { state.isWeb ? NSRect(x: 0, y: QTXOverlay.barH, width: bounds.width, height: max(0, bounds.height - QTXOverlay.barH)) : bounds }
    override var minimumSize: NSSize { NSSize(width: 380, height: 220) }
    override func frameSize(forMedia size: NSSize) -> NSSize { size }

    override func layout() { super.layout(); overlay.frame = bounds }
    /// The film comes back from full screen as the top subview; the bar and controller go back over it.
    override func didAddSubview(_ v: NSView) {
        super.didAddSubview(v)
        if v !== overlay { addSubview(overlay, positioned: .above, relativeTo: nil) }
    }

    // MARK: Fading

    private var keepShown: Bool { state.isWeb || state.failed || !state.status.isEmpty || overlay.busy }

    private func show(_ on: Bool) {
        guard on != shown else { return }
        shown = on
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = on ? 0.15 : 0.5
            overlay.animator().alphaValue = on ? 1 : 0
        }
    }

    private func poke() {
        show(true)
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            guard let self, self.state.playing, !self.keepShown, !self.overlay.pointerOnControls else { return }
            self.show(false)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { poke() }
    override func mouseMoved(with event: NSEvent) {
        overlay.pointer = overlay.convert(event.locationInWindow, from: nil)
        poke()
    }
    override func mouseExited(with event: NSEvent) {
        overlay.pointer = nil
        hideTimer?.invalidate()
        if !keepShown { show(false) }
    }
    var controlsVisible: Bool { shown }

    /// The dragged controller, `r`, moved as little as it takes to lie inside `area` (to its top left when larger).
    static func clamp(_ r: NSRect, in area: NSRect) -> NSRect {
        NSRect(x: max(area.minX, min(r.minX, area.maxX - r.width)), y: max(area.minY, min(r.minY, area.maxY - r.height)),
               width: r.width, height: r.height)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "QuickTime Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? { overlay.axChildren() + (media.accessibilityChildren() ?? []) }
}

/// The title bar and the controller, over the film.
private final class QTXOverlay: NSView {
    static let barH: CGFloat = 22
    enum Part: Hashable { case close, minimize, zoom, volume, rewind, play, forward, share, fullscreen, track, grip }

    weak var skin: QuickTimeXSkin?
    private var pressed: Part?
    private var hover: Part?
    private var gripStart: (mouse: NSPoint, frame: NSRect)?
    var pointer: NSPoint? { didSet { if lightsHot(pointer) != lightsHot(oldValue) { needsDisplay = true } } }
    var busy: Bool { pressed != nil || hudDrag != nil }
    var pointerOnControls: Bool { pointer.map { hud.contains($0) || $0.y < Self.barH } ?? false }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var state: StreamPlayerState { skin?.state ?? StreamPlayerState() }
    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }

    // MARK: Geometry (flipped, points)

    /// The controller's home: 360 wide (less in a narrow window), 52 high, 18 above the bottom edge.
    private var homeHUD: NSRect {
        let w = min(360, bounds.width - 24)
        return NSRect(x: ((bounds.width - w) / 2).rounded(), y: bounds.height - 18 - 52, width: w, height: 52)
    }
    /// QuickTime X let the controller be dragged round the film by its background: how far it has
    /// been moved from home, kept while the window stays open.
    private var hudOffset = CGSize.zero
    private var hudDrag: (start: NSPoint, offset: CGSize)?
    /// The film under the title bar, where the controller may go.
    private var hudArea: NSRect { NSRect(x: 0, y: Self.barH, width: bounds.width, height: max(0, bounds.height - Self.barH)) }
    var hud: NSRect { homeHUD.offsetBy(dx: hudOffset.width, dy: hudOffset.height) }

    /// A resize that would leave the moved controller off the film puts it back home.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if !hudArea.contains(hud) { hudOffset = .zero }
    }
    private var row1: CGFloat { hud.minY + 19 }
    private var row2: CGFloat { hud.minY + 39 }
    private var volTrack: NSRect { NSRect(x: hud.minX + 28, y: row1 - 2, width: 44, height: 4) }
    private var timeTrack: NSRect { NSRect(x: hud.minX + 64, y: row2 - 3.5, width: max(20, hud.width - 128), height: 7) }

    private func rect(_ p: Part) -> NSRect {
        func box(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> NSRect { NSRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r) }
        let o = SnowLeopardChrome.lightOrigins()
        switch p {
        case .close: return NSRect(x: o[0], y: 4, width: 14, height: 14)
        case .minimize: return NSRect(x: o[1], y: 4, width: 14, height: 14)
        case .zoom: return NSRect(x: o[2], y: 4, width: 14, height: 14)
        case .volume: return volTrack.insetBy(dx: -5, dy: -6)
        case .rewind: return box(hud.midX - 36, row1, 12)
        case .play: return box(hud.midX, row1, 13)
        case .forward: return box(hud.midX + 36, row1, 12)
        case .share: return box(hud.maxX - 46, row1, 11)
        case .fullscreen: return box(hud.maxX - 20, row1, 11)
        case .track: return timeTrack.insetBy(dx: -5, dy: -4)
        case .grip: return NSRect(x: bounds.width - 16, y: bounds.height - 16, width: 16, height: 16)
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .volume, .play: return !state.isWeb
        case .rewind, .forward, .track: return seekable
        case .share, .fullscreen: return !state.isWeb || p == .fullscreen
        default: return true
        }
    }

    /// The lights are reachable whenever the bar is; the controller only on a film.
    private var parts: [Part] {
        state.isWeb ? [.close, .minimize, .zoom] : [.close, .minimize, .zoom, .volume, .rewind, .play, .forward, .share, .fullscreen, .track]
    }

    private func lightsHot(_ p: NSPoint?) -> Bool {
        guard let p else { return false }
        return NSRect(x: 4, y: 0, width: 66, height: Self.barH).contains(p)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        drawBar()
        if !state.isWeb { drawController() }
    }

    /// The bar: charcoal, lighter at the top with a faint highlight, a dark line against the film.
    private func drawBar() {
        let bar = NSRect(x: 0, y: 0, width: bounds.width, height: Self.barH)
        let front = skin?.isFront ?? true
        NSGradient(starting: NSColor(white: front ? 0.30 : 0.36, alpha: 0.92), ending: NSColor(white: front ? 0.15 : 0.22, alpha: 0.92))?
            .draw(from: NSPoint(x: 0, y: bar.minY), to: NSPoint(x: 0, y: bar.maxY), options: [])
        NSColor(white: 1, alpha: 0.14).setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSColor(white: 0, alpha: 0.6).setFill(); NSRect(x: 0, y: bar.maxY - 1, width: bounds.width, height: 1).fill()

        let hot = lightsHot(pointer)
        for (p, kind) in [(Part.close, SnowLeopardChrome.Light.close), (.minimize, .minimize), (.zoom, .zoom)] {
            let r = rect(p)
            if let set = MavericksLook.lights {
                MavericksLook.draw(kind, MavericksLook.lightState(enabled: true, active: front, overGroup: hot, pressed: pressed == p && hover == p), in: r, from: set)
                continue
            }
            SnowLeopardChrome.drawLight(r, kind, active: front || hot, flipped: true)
            if hot { SnowLeopardChrome.drawGlyph(kind, in: r) }
            if pressed == p && hover == p { NSColor(white: 0, alpha: 0.25).setFill(); NSBezierPath(ovalIn: r).fill() }
        }

        guard !state.title.isEmpty else { return }
        let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byTruncatingTail
        let shadow = NSShadow(); shadow.shadowColor = NSColor(white: 0, alpha: 0.7); shadow.shadowOffset = NSSize(width: 0, height: -1); shadow.shadowBlurRadius = 0
        let font = NSFont(name: "LucidaGrande", size: 13) ?? .systemFont(ofSize: 13)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: front ? 0.92 : 0.62, alpha: 1), .paragraphStyle: para, .shadow: shadow]
        (state.title as NSString).draw(in: NSRect(x: 76, y: 3, width: max(0, bounds.width - 152), height: 17), withAttributes: attrs)
    }

    private func drawController() {
        let h = hud
        // A dark, see-through slab with a hairline round it and a faint light along its top.
        let slab = NSBezierPath(roundedRect: h.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSGradient(starting: NSColor(white: 0.20, alpha: 0.82), ending: NSColor(white: 0.06, alpha: 0.82))?.draw(in: slab, angle: 90)
        NSColor(white: 1, alpha: 0.22).setStroke(); slab.lineWidth = 1; slab.stroke()
        NSColor(white: 1, alpha: 0.10).setFill(); NSRect(x: h.minX + 6, y: h.minY + 1.5, width: h.width - 12, height: 1).fill()

        // Volume: the quiet speaker, the slider, the loud speaker.
        let v = CGFloat(state.muted ? 0 : max(0, min(1, state.volume)))
        speaker(x: h.minX + 12, waves: 0, alpha: enabledAlpha(.volume))
        let vt = volTrack
        groove(vt, filled: vt.width * v)
        knob(NSPoint(x: vt.minX + vt.width * v, y: vt.midY), alpha: enabledAlpha(.volume))
        speaker(x: h.minX + 82, waves: 2, alpha: enabledAlpha(.volume))

        // Transport.
        glyph(.rewind) { r in Self.arrows(in: r, left: true) }
        glyph(.play) { r in
            let c = NSPoint(x: r.midX, y: r.midY), p = NSBezierPath()
            if self.state.playing {
                p.appendRect(NSRect(x: c.x - 6, y: c.y - 7, width: 4, height: 14)); p.appendRect(NSRect(x: c.x + 2, y: c.y - 7, width: 4, height: 14))
            } else {
                p.move(to: NSPoint(x: c.x - 5, y: c.y - 8)); p.line(to: NSPoint(x: c.x + 9, y: c.y)); p.line(to: NSPoint(x: c.x - 5, y: c.y + 8)); p.close()
            }
            p.fill()
        }
        glyph(.forward) { r in Self.arrows(in: r, left: false) }
        glyph(.share) { r in
            // A tray with an arrow rising out of it.
            let c = NSPoint(x: r.midX, y: r.midY + 1), tray = NSBezierPath()
            tray.move(to: NSPoint(x: c.x - 6, y: c.y - 1)); tray.line(to: NSPoint(x: c.x - 6, y: c.y + 5))
            tray.line(to: NSPoint(x: c.x + 6, y: c.y + 5)); tray.line(to: NSPoint(x: c.x + 6, y: c.y - 1))
            tray.lineWidth = 1.5; tray.stroke()
            let a = NSBezierPath()
            a.move(to: NSPoint(x: c.x, y: c.y + 2)); a.line(to: NSPoint(x: c.x, y: c.y - 7))
            a.move(to: NSPoint(x: c.x - 3.5, y: c.y - 3.5)); a.line(to: NSPoint(x: c.x, y: c.y - 7)); a.line(to: NSPoint(x: c.x + 3.5, y: c.y - 3.5))
            a.lineWidth = 1.5; a.lineCapStyle = .round; a.lineJoinStyle = .round; a.stroke()
        }
        glyph(.fullscreen) { r in
            // Two arrows pointing out of the corners.
            let c = NSPoint(x: r.midX, y: r.midY), p = NSBezierPath()
            for s: CGFloat in [-1, 1] {
                let tip = NSPoint(x: c.x - 6 * s, y: c.y + 6 * s), base = NSPoint(x: c.x - 1.5 * s, y: c.y + 1.5 * s)
                p.move(to: base); p.line(to: tip)
                p.move(to: NSPoint(x: tip.x, y: tip.y - 4 * s)); p.line(to: tip); p.line(to: NSPoint(x: tip.x + 4 * s, y: tip.y))
            }
            p.lineWidth = 1.5; p.lineCapStyle = .round; p.lineJoinStyle = .round; p.stroke()
        }

        // The second row: elapsed time, the timeline (or what the stream is doing), the time left.
        let font = NSFont(name: "LucidaGrande", size: 10) ?? .systemFont(ofSize: 10)
        let white: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: 0.9, alpha: 1)]
        let ty = row2 - 7
        let start = state.range?.lowerBound ?? 0
        Self.time(state.time - start).draw(at: NSPoint(x: h.minX + 10, y: ty), withAttributes: white)
        let tt = timeTrack
        let words = !state.status.isEmpty ? state.status : (seekable ? "" : "Live Broadcast")
        if words.isEmpty, let r = state.range {
            let f = CGFloat(max(0, min(1, (state.time - r.lowerBound) / (r.upperBound - r.lowerBound))))
            groove(tt, filled: tt.width * f)
            knob(NSPoint(x: tt.minX + tt.width * f, y: tt.midY), alpha: 1)
            let left = "-" + Self.time(r.upperBound - state.time) as NSString
            left.draw(at: NSPoint(x: h.maxX - 10 - left.size(withAttributes: white).width, y: ty), withAttributes: white)
        } else {
            let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byTruncatingTail
            var a = white; a[.paragraphStyle] = para
            (words as NSString).draw(in: NSRect(x: tt.minX, y: ty, width: tt.width, height: 14), withAttributes: a)
        }
    }

    private func enabledAlpha(_ p: Part) -> CGFloat { enabled(p) ? 1 : 0.35 }

    /// A white glyph with a dark shadow under it; grey while held, faint while it cannot be used.
    private func glyph(_ p: Part, _ draw: (NSRect) -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = NSColor(white: 0, alpha: 0.6); sh.shadowOffset = NSSize(width: 0, height: -1); sh.shadowBlurRadius = 1
        sh.set()
        let held = pressed == p && hover == p
        let c = NSColor(white: held ? 0.55 : 0.95, alpha: enabledAlpha(p))
        c.setFill(); c.setStroke()
        draw(rect(p))
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func arrows(in r: NSRect, left: Bool) {
        let c = NSPoint(x: r.midX, y: r.midY), s: CGFloat = left ? -1 : 1, p = NSBezierPath()
        for off: CGFloat in [-9, 0] {
            let base = c.x + s * off
            p.move(to: NSPoint(x: base, y: c.y - 5)); p.line(to: NSPoint(x: base + s * 9, y: c.y)); p.line(to: NSPoint(x: base, y: c.y + 5)); p.close()
        }
        p.fill()
    }

    /// A sunken track, the part up to the knob lit.
    private func groove(_ r: NSRect, filled: CGFloat) {
        let rad = r.height / 2
        let path = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)
        NSColor(white: 0, alpha: 0.6).setFill(); path.fill()
        if filled > 0 {
            let lit = NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: max(r.height, filled), height: r.height), xRadius: rad, yRadius: rad)
            NSGradient(starting: NSColor(white: 0.85, alpha: 1), ending: NSColor(white: 0.55, alpha: 1))?.draw(in: lit, angle: 90)
        }
        NSColor(white: 1, alpha: 0.25).setStroke(); path.lineWidth = 0.75; path.stroke()
    }

    private func knob(_ c: NSPoint, alpha: CGFloat) {
        let r = NSRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)
        let o = NSBezierPath(ovalIn: r)
        NSGradient(starting: NSColor(white: 1, alpha: alpha), ending: NSColor(white: 0.72, alpha: alpha))?.draw(in: o, angle: 90)
        NSColor(white: 0, alpha: 0.5 * alpha).setStroke(); o.lineWidth = 0.75; o.stroke()
    }

    /// The speaker: a box and its cone, and `waves` arcs of sound.
    private func speaker(x: CGFloat, waves: Int, alpha: CGFloat) {
        let cy = row1
        NSColor(white: 0.9, alpha: alpha).set()
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x - 4, y: cy - 2)); p.line(to: NSPoint(x: x - 1.5, y: cy - 2)); p.line(to: NSPoint(x: x + 2, y: cy - 5))
        p.line(to: NSPoint(x: x + 2, y: cy + 5)); p.line(to: NSPoint(x: x - 1.5, y: cy + 2)); p.line(to: NSPoint(x: x - 4, y: cy + 2)); p.close()
        p.fill()
        for k in 0..<waves {
            let a = NSBezierPath()
            a.appendArc(withCenter: NSPoint(x: x + 2, y: cy), radius: CGFloat(3 + 3 * k), startAngle: -45, endAngle: 45)
            a.lineWidth = 1.2; a.stroke()
        }
    }

    static func time(_ s: Double) -> String {
        let t = max(0, Int(s.rounded()))
        return String(format: "%02d:%02d:%02d", min(99, t / 3600), t / 60 % 60, t % 60)
    }

    // MARK: Mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        guard bounds.contains(p) else { return nil }
        // Over a web page only the bar and the corner are the player's; the page takes the rest.
        if state.isWeb && p.y >= Self.barH && !rect(.grip).contains(p) { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if rect(.grip).contains(p), let w = window {
            pressed = .grip; gripStart = (NSEvent.mouseLocation, w.frame); return
        }
        // Hidden controls are not there to press: the first click only brings them back.
        if skin?.controlsVisible == true, let hit = parts.first(where: { rect($0).contains(p) && enabled($0) }) {
            pressed = hit; hover = hit
            if hit == .rewind || hit == .forward { skin?.pressScan(hit == .rewind ? -1 : 1) }
            if hit == .volume { setVolume(atX: p.x) }
            if hit == .track { seek(toX: p.x) }
            needsDisplay = true
            return
        }
        if event.clickCount == 2 && !state.isWeb { skin?.controls?.toggleFullscreen(); return }
        if skin?.controlsVisible == true, !state.isWeb, hud.contains(p) { hudDrag = (p, hudOffset); return }
        window?.performDrag(with: event)   // the film moves the window, as QuickTime X's did
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch pressed {
        case .grip?:
            guard let s = gripStart, let w = window, let skin else { return }
            let m = NSEvent.mouseLocation
            var size = NSSize(width: max(skin.minimumSize.width, s.frame.width + m.x - s.mouse.x),
                              height: max(skin.minimumSize.height, s.frame.height - (m.y - s.mouse.y)))
            size = w.delegate?.windowWillResize?(w, to: size) ?? size
            w.setFrame(NSRect(x: s.frame.minX, y: s.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        case .volume?: setVolume(atX: p.x)
        case .track?: seek(toX: p.x)
        case let pr?:
            let h: Part? = rect(pr).contains(p) ? pr : nil
            if h != hover { hover = h; needsDisplay = true; if h == nil { skin?.endScan() } }
        case nil:
            guard let d = hudDrag else { return }
            let home = homeHUD
            let to = QuickTimeXSkin.clamp(home.offsetBy(dx: (d.offset.width + p.x - d.start.x).rounded(), dy: (d.offset.height + p.y - d.start.y).rounded()), in: hudArea)
            hudOffset = CGSize(width: to.minX - home.minX, height: to.minY - home.minY)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; hover = nil; gripStart = nil; hudDrag = nil; needsDisplay = true }
        guard !(skin?.endScan() ?? false), let pr = pressed, hover == pr, ![.volume, .track, .grip].contains(pr) else { return }
        perform(pr)
    }

    private func perform(_ p: Part) {
        guard let c = skin?.controls else { return }
        switch p {
        case .close: c.closePlayer()
        case .minimize: c.minimizePlayer()
        case .zoom: c.zoomPlayer()
        case .fullscreen: c.toggleFullscreen()
        case .play: c.togglePlay()
        // A click steps ten seconds; held, the arrows scan (pressScan). QuickTime X's own sped up with each click.
        case .rewind: c.step(-10)
        case .forward: c.step(10)
        case .share:
            // QuickTime X's Share sent the film to YouTube or MobileMe; here it offers the channels.
            let r = rect(.share)
            c.channelMenu().popUp(positioning: nil, at: NSPoint(x: r.minX, y: r.maxY + 4), in: self)
        default: break
        }
    }

    private func setVolume(atX x: CGFloat) {
        let v = Float(max(0, min(1, (x - volTrack.minX) / volTrack.width)))
        skin?.state.volume = v      // the knob answers at once; the session confirms it a moment later
        skin?.controls?.setVolume(v)
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - timeTrack.minX) / timeTrack.width)))
        skin?.controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    // MARK: Accessibility

    private var axParts: [Any] = []
    func axChildren() -> [Any] {
        let names: [(Part, String)] = [(.close, "Close"), (.minimize, "Minimize"), (.zoom, "Zoom"),
                                       (.rewind, "Back 10 seconds"), (.play, state.playing ? "Pause" : "Play"),
                                       (.forward, "Forward 10 seconds"), (.share, "Channels"), (.fullscreen, "Full Screen")]
        axParts = names.filter { parts.contains($0.0) && enabled($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        if parts.contains(.volume) {
            axParts.append(AccessibleHotspot.make(in: self, label: "Volume, \(Int((state.volume * 100).rounded())) percent", rect: rect(.volume), role: .slider) {})
        }
        if seekable, let r = state.range {
            axParts.append(AccessibleHotspot.make(in: self, label: "Position, \(Self.time(state.time - r.lowerBound)) of \(Self.time(r.upperBound - r.lowerBound))", rect: rect(.track), role: .slider) {})
        }
        return axParts
    }
}
