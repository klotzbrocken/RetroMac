import AppKit

/// Windows Media Player 11 on Windows Vista and Windows Media Player 12 on Windows 7 (Lastenheft 43).
/// No retail capture of either is in the repository; the geometry follows the Lastenheft's drafts
/// (43-Streamplayer/Vista-WMP11.svg, Windows7-WMP12.svg, both 656 wide round a 640 × 360 picture)
/// and the frame the Win7 chrome already draws on Aero glass. WMP 11 is the full player with
/// "Now Playing" chosen: the dark tab band over the picture and a fixed transport band under it.
/// WMP 12 is the compact Now Playing window: the picture fills it and the transport floats over its
/// foot, showing on pointer movement, keyboard focus or pause and fading while the film plays.
class WMPAeroSkin: StreamPlayerSkinView {
    /// WMP 12's compact window rather than WMP 11's full player.
    class var compact: Bool { false }
    static let side: CGFloat = 8, titleH: CGFloat = 30, foot: CGFloat = 6
    static let navH: CGFloat = 33, gap: CGFloat = 8, bandH: CGFloat = 62, barW: CGFloat = 314

    let frameView = WMPFrameView()
    let transport = WMPTransportView()
    private let well = NSView()
    private var hideTimer: Timer?
    private(set) var controlsVisible = true

    required init(media: NSView) {
        super.init(media: media)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true
        frameView.skin = self; transport.skin = self
        addSubview(frameView)
        addSubview(transport)
        addWin7Glass(to: self, cornerRadius: 7)   // the desktop blurred behind the frame, as in the Aero windows
        // Black under the picture, so no glass shows through the shader's seams or a letterbox.
        well.wantsLayer = true
        well.layer?.backgroundColor = NSColor.black.cgColor
        addSubview(well, positioned: .below, relativeTo: media)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var state: StreamPlayerState {
        didSet {
            if state.shown != oldValue.shown { frameView.needsDisplay = true; transport.needsDisplay = true }
            // Once nothing holds them (playing again, loaded, no error) the controls start their fade.
            if keepShown { show(true) } else if wasKept { poke() }
            wasKept = keepShown
        }
    }
    private var wasKept = true
    override var isFront: Bool { didSet { frameView.needsDisplay = true } }

    private var top: CGFloat { Self.titleH + (Self.compact ? 0 : Self.navH) }
    private var below: CGFloat { Self.foot + (Self.compact || state.isWeb ? 0 : Self.gap + Self.bandH) }

    override var mediaRect: NSRect {
        NSRect(x: Self.side, y: top, width: max(0, bounds.width - 2 * Self.side), height: max(0, bounds.height - top - below))
    }
    override var minimumSize: NSSize { Self.compact ? NSSize(width: Self.barW + 2 * Self.side + 30, height: 200) : NSSize(width: 480, height: 280) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 2 * Self.side, height: size.height + top + below) }

    /// WMP 11: the band across the foot. WMP 12: the bar floating 5 points above the picture's foot.
    var transportRect: NSRect {
        if Self.compact {
            let m = mediaRect
            return NSRect(x: (bounds.midX - Self.barW / 2).rounded(), y: m.maxY - 5 - Self.bandH, width: Self.barW, height: Self.bandH)
        }
        return NSRect(x: Self.side - 1, y: bounds.height - Self.foot - Self.bandH, width: bounds.width - 2 * Self.side + 2, height: Self.bandH)
    }

    override func layout() {
        super.layout()
        frameView.frame = bounds
        well.frame = mediaRect
        transport.frame = transportRect
        transport.isHidden = state.isWeb   // a web page brings its own controls
    }

    /// The picture comes back from full screen as the top subview; frame and transport go back over it.
    override func didAddSubview(_ v: NSView) {
        super.didAddSubview(v)
        guard v !== frameView, v !== transport, v !== well else { return }
        addSubview(frameView, positioned: .above, relativeTo: nil)
        addSubview(transport, positioned: .above, relativeTo: nil)
    }

    // MARK: Showing and hiding WMP 12's controls

    var keepShown: Bool {
        !Self.compact || state.isWeb || state.failed || !state.status.isEmpty || !state.playing || transport.busy || transport.focus != nil
    }

    func show(_ on: Bool) {
        guard Self.compact, on != controlsVisible else { return }
        controlsVisible = on
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = on ? 0.15 : 0.5
            transport.animator().alphaValue = on ? 1 : 0
        }
    }

    func poke() {
        guard Self.compact else { return }
        show(true)
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            guard let self, !self.keepShown, !self.transport.pointerInside else { return }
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
        frameView.pointer = frameView.convert(event.locationInWindow, from: nil)
        transport.pointer = transport.convert(event.locationInWindow, from: nil)
        poke()
    }
    override func mouseExited(with event: NSEvent) {
        frameView.pointer = nil; transport.pointer = nil
        hideTimer?.invalidate()
        if !keepShown { show(false) }
    }

    // MARK: Keyboard

    /// Tab walks the controls (and keeps WMP 12's bar up); the keys Microsoft listed for both
    /// players work while it is hidden: F7 mute, F8/F9 volume, Ctrl+P play, Alt+Enter full screen.
    override func handleKey(_ e: NSEvent) -> Bool {
        guard !state.isWeb, let c = controls else { return false }
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        switch e.keyCode {
        case 48 where mods.isSubset(of: .shift): transport.moveFocus(mods.contains(.shift) ? -1 : 1); poke(); return true
        case 98: c.toggleMute(); return true
        case 100: c.setVolume(max(0, state.volume - 0.1)); return true
        case 101: c.setVolume(min(1, state.volume + 0.1)); return true
        case 35 where mods == .control: c.togglePlay(); return true
        case 36 where mods == .option: c.toggleFullscreen(); return true
        default: return transport.handleFocusedKey(e)
        }
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Windows Media Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? {
        frameView.axChildren() + (state.isWeb ? [] : transport.axChildren()) + (media.accessibilityChildren() ?? [])
    }

    // MARK: Drawing helpers

    static func c(_ rgb: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: a)
    }
    /// A gradient from the top of `path` to its foot (the views are flipped).
    static func fillDown(_ path: NSBezierPath, _ stops: [(UInt32, CGFloat)], alpha: CGFloat = 1) {
        guard let g = NSGradient(colors: stops.map { c($0.0, alpha) }, atLocations: stops.map(\.1), colorSpace: .sRGB) else { return }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let b = path.bounds
        g.draw(from: NSPoint(x: b.minX, y: b.minY), to: NSPoint(x: b.minX, y: b.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
    /// The drafts' dark band (#757d82 → #242b32 → #0e1419).
    static let dark: [(UInt32, CGFloat)] = [(0x757D82, 0), (0x242B32, 0.5), (0x0E1419, 1)]
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "SegoeUI-Bold" : "Segoe UI", size: size) ?? NSFont(name: bold ? "Tahoma-Bold" : "Tahoma", size: size)
            ?? (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
    }
    static func time(_ s: Double) -> String {
        let t = max(0, Int(s.rounded()))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%02d:%02d", t / 60, t % 60)
    }
}

/// Windows Vista: Windows Media Player 11, full mode, "Now Playing".
final class WMP11Skin: WMPAeroSkin {}

/// Windows 7: Windows Media Player 12's compact Now Playing window.
final class WMP12Skin: WMPAeroSkin {
    override class var compact: Bool { true }
}

// MARK: - The frame: Aero glass, title, caption buttons, WMP 11's tabs, the error panel

final class WMPFrameView: NSView {
    enum Part { case minimize, maximize, close, library, retry }
    weak var skin: WMPAeroSkin?
    private var pressed: Part?, hover: Part?
    var pointer: NSPoint? { didSet { let h = pointer.flatMap(part(at:)); if h != hover && pressed == nil { hover = h; needsDisplay = true } } }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var state: StreamPlayerState { skin?.state ?? StreamPlayerState() }
    private var compact: Bool { skin.map { type(of: $0).compact } ?? false }

    // MARK: Geometry

    func rect(_ p: Part) -> NSRect {
        // The caption buttons of the program windows beside it (TitleBarOverlayController's Aero bar,
        // Maik's measure): three 29 × 19 hanging from the top edge, 6 points in from the right.
        let close = NSRect(x: bounds.width - 6 - 29, y: 0, width: 29, height: 19)
        switch p {
        case .close: return close
        case .maximize: return close.offsetBy(dx: -29, dy: 0)
        case .minimize: return close.offsetBy(dx: -58, dy: 0)
        case .library: return NSRect(x: 124, y: WMPAeroSkin.titleH + 2, width: 78, height: 28)
        case .retry:
            let m = skin?.mediaRect ?? bounds
            return NSRect(x: (m.midX - 38).rounded(), y: (m.midY + 20).rounded(), width: 76, height: 24)
        }
    }
    private var parts: [Part] {
        var p: [Part] = [.minimize, .maximize, .close]
        if !compact { p.append(.library) }
        if state.failed { p.append(.retry) }
        return p
    }
    private func part(at p: NSPoint) -> Part? { parts.first { rect($0).contains(p) } }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let skin else { return }
        let b = bounds, m = skin.mediaRect, front = skin.isFront

        // Everything but the picture: the Win7 tint over the glass, the caption sheen, a light band.
        let frame = NSBezierPath(roundedRect: b, xRadius: 7, yRadius: 7)
        frame.append(NSBezierPath(rect: m)); frame.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        frame.addClip()
        (AeroLook.current?.frame(active: front) ?? WMPAeroSkin.c(0x4580C4, front ? 0.28 : 0.14)).setFill(); b.fill()
        NSGradient(colorsAndLocations: (NSColor(white: 1, alpha: 0.40), 0), (NSColor(white: 0, alpha: 0.10), 0.5), (NSColor(white: 1, alpha: 0.20), 1))?
            .draw(in: b, angle: 0)
        NSGradient(colorsAndLocations: (NSColor(white: 1, alpha: 0), 0), (NSColor(white: 1, alpha: 0.55), 0.5), (NSColor(white: 1, alpha: 0), 1))?
            .draw(in: NSRect(x: 0, y: 5, width: b.width, height: 7), angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 0, alpha: 0.45).setStroke()
        NSBezierPath(rect: m.insetBy(dx: -0.5, dy: -0.5)).stroke()
        NSColor(white: 1, alpha: 0.66).setStroke()
        NSBezierPath(roundedRect: b.insetBy(dx: 1.5, dy: 1.5), xRadius: 6, yRadius: 6).stroke()
        NSColor(white: 0, alpha: 0.55).setStroke()
        NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7).stroke()

        drawCaption(front: front)
        if !compact { drawTabs() }
        if state.failed { drawFailure(in: m) }
        else if compact, !state.status.isEmpty, !state.isWeb { drawStatus(in: m) }
    }

    private func drawCaption(front: Bool) {
        let name = compact && !state.title.isEmpty ? "\(state.title) - Windows Media Player" : "Windows Media Player"
        let minR = rect(.minimize), maxR = rect(.maximize), close = rect(.close)
        let glow = NSShadow(); glow.shadowColor = NSColor(white: 1, alpha: 0.95); glow.shadowOffset = .zero; glow.shadowBlurRadius = 4
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: WMPAeroSkin.font(13), .foregroundColor: front ? NSColor.black : NSColor(white: 0.35, alpha: 1),
                                                    .shadow: glow, .paragraphStyle: para]
        let h = (name as NSString).size(withAttributes: attrs).height
        (name as NSString).draw(in: NSRect(x: 8, y: ((WMPAeroSkin.titleH - h) / 2).rounded(), width: max(0, minR.minX - 20), height: h), withAttributes: attrs)

        // The joined min/max/close group: glass with a dip in the middle, Close red over its whole width.
        let cluster = NSRect(x: minR.minX, y: close.minY, width: close.maxX - minR.minX, height: close.height)
        let path = NSBezierPath(roundedRect: cluster, xRadius: 4, yRadius: 4)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let W = { (a: CGFloat) in NSColor(white: 1, alpha: a) }, K = { (a: CGFloat) in NSColor(white: 0, alpha: a) }
        NSGradient(colorsAndLocations: (W(0.5), 0), (W(0.3), 0.45), (K(0.1), 0.5), (K(0.1), 0.75), (W(0.5), 1))?
            .draw(in: NSRect(x: minR.minX, y: close.minY, width: maxR.maxX - minR.minX, height: close.height), angle: -90)
        for p in [Part.minimize, .maximize] where hover == p {
            (pressed == p ? K(0.2) : NSColor(srgbRed: 0.6, green: 0.85, blue: 1, alpha: 0.35)).setFill(); rect(p).fill()
        }
        var top = WMPAeroSkin.c(0xE0A197), mid = WMPAeroSkin.c(0xCF796A), bot = WMPAeroSkin.c(0xD54F36)
        if hover == .close && pressed == .close { top = WMPAeroSkin.c(0xB85747); mid = WMPAeroSkin.c(0xA33324); bot = WMPAeroSkin.c(0x941F14) }
        else if hover == .close { top = WMPAeroSkin.c(0xFAB8A8); mid = WMPAeroSkin.c(0xE66B57); bot = WMPAeroSkin.c(0xEB4729) }
        if !front { top = top.blended(withFraction: 0.5, of: .gray) ?? top; mid = mid.blended(withFraction: 0.5, of: .gray) ?? mid; bot = bot.blended(withFraction: 0.5, of: .gray) ?? bot }
        NSGradient(colorsAndLocations: (top, 0), (mid, 0.25), (mid, 0.5), (bot, 0.5), (bot, 1))?.draw(in: close, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        K(0.28).setFill()
        NSRect(x: maxR.minX, y: close.minY + 1, width: 1, height: close.height - 2).fill()
        NSRect(x: close.minX, y: close.minY + 1, width: 1, height: close.height - 2).fill()
        K(0.30).setStroke(); path.lineWidth = 1; path.stroke()

        let ink = K(front ? 0.72 : 0.45)
        ink.setFill(); NSRect(x: minR.midX - 4, y: minR.midY + 2, width: 8, height: 2).fill()
        let box = NSRect(x: maxR.midX - 5, y: maxR.midY - 4, width: 10, height: 8)
        ink.setStroke(); NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5)).stroke()
        NSRect(x: box.minX, y: box.minY, width: box.width, height: 2).fill()
        NSColor.white.setStroke()
        let x = NSBezierPath(); x.lineWidth = 2
        x.move(to: NSPoint(x: close.midX - 4, y: close.midY - 4)); x.line(to: NSPoint(x: close.midX + 4, y: close.midY + 4))
        x.move(to: NSPoint(x: close.midX + 4, y: close.midY - 4)); x.line(to: NSPoint(x: close.midX - 4, y: close.midY + 4))
        x.stroke()
    }

    /// WMP 11's tab band. "Now Playing" is chosen; "Library" opens the channels, the only library
    /// there is here; Rip, Burn and Sync are drawn for the layout and do nothing.
    private func drawTabs() {
        let band = NSRect(x: WMPAeroSkin.side - 1, y: WMPAeroSkin.titleH, width: bounds.width - 2 * WMPAeroSkin.side + 2, height: WMPAeroSkin.navH)
        WMPAeroSkin.fillDown(NSBezierPath(rect: band), [(0x737E84, 0), (0x222B31, 0.5), (0x11191C, 1)])
        let chosen = NSBezierPath(roundedRect: NSRect(x: 10, y: band.minY + 2, width: 104, height: 28), xRadius: 3, yRadius: 3)
        WMPAeroSkin.fillDown(chosen, [(0x4D6C86, 0), (0x36526B, 0.5), (0x2B4459, 1)])
        NSColor(white: 1, alpha: 0.18).setStroke(); chosen.lineWidth = 1; chosen.stroke()
        if hover == .library {
            let h = NSBezierPath(roundedRect: rect(.library), xRadius: 3, yRadius: 3)
            WMPAeroSkin.c(0x36526B, pressed == .library ? 0.9 : 0.55).setFill(); h.fill()
        }
        let f = WMPAeroSkin.font(13)
        for (label, x, on) in [("Now Playing", 20.0, true), ("Library", 134, false), ("Rip", 220, false), ("Burn", 287, false), ("Sync", 366, false)]
        where CGFloat(x) + 30 < bounds.width - WMPAeroSkin.side {
            (label as NSString).draw(at: NSPoint(x: CGFloat(x), y: band.minY + 8),
                                     withAttributes: [.font: f, .foregroundColor: on ? NSColor.white : WMPAeroSkin.c(0xB4BEC5)])
        }
    }

    /// A stream that would not play: its name, what went wrong and Retry, over the picture.
    private func drawFailure(in m: NSRect) {
        let w = min(340, m.width - 24)
        let box = NSRect(x: (m.midX - w / 2).rounded(), y: (m.midY - 52).rounded(), width: w, height: 104)
        let p = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
        WMPAeroSkin.fillDown(p, WMPAeroSkin.dark, alpha: 0.9)
        WMPAeroSkin.c(0x627683).setStroke(); p.lineWidth = 1; p.stroke()
        let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byTruncatingTail
        (state.title as NSString).draw(in: NSRect(x: box.minX + 10, y: box.minY + 10, width: box.width - 20, height: 18),
                                       withAttributes: [.font: WMPAeroSkin.font(13, bold: true), .foregroundColor: NSColor.white, .paragraphStyle: para])
        (state.status as NSString).draw(in: NSRect(x: box.minX + 10, y: box.minY + 30, width: box.width - 20, height: 30),
                                        withAttributes: [.font: WMPAeroSkin.font(11), .foregroundColor: WMPAeroSkin.c(0xC9D6DE), .paragraphStyle: para])
        let r = rect(.retry)
        let button = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        let down = pressed == .retry && hover == .retry
        WMPAeroSkin.fillDown(button, down ? [(0xC4E5F6, 0), (0x98D1EF, 1)] : hover == .retry ? [(0xEAF6FD, 0), (0xBEE6FD, 1)] : [(0xF2F2F2, 0), (0xEBEBEB, 0.5), (0xCFCFCF, 1)])
        WMPAeroSkin.c(hover == .retry ? 0x3C7FB1 : 0x707070).setStroke(); button.lineWidth = 1; button.stroke()
        ("Retry" as NSString).draw(in: NSRect(x: r.minX, y: r.minY + 4, width: r.width, height: 16),
                                   withAttributes: [.font: WMPAeroSkin.font(12), .foregroundColor: NSColor.black, .paragraphStyle: para])
    }

    /// WMP 12: what the stream is doing, at the picture's top edge while it loads.
    private func drawStatus(in m: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [.font: WMPAeroSkin.font(11), .foregroundColor: NSColor.white]
        let s = state.status as NSString, size = s.size(withAttributes: attrs)
        let r = NSRect(x: m.minX + 8, y: m.minY + 8, width: min(m.width - 16, size.width + 16), height: 20)
        NSColor(white: 0, alpha: 0.6).setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
        s.draw(in: r.insetBy(dx: 8, dy: 3), withAttributes: attrs)
    }

    // MARK: Mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        guard bounds.contains(p), let skin else { return nil }
        if skin.mediaRect.contains(p) && !(state.failed && rect(.retry).contains(p)) {
            return state.isWeb ? nil : self   // a web page takes its own clicks and keys
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        skin?.poke()
        if let hit = part(at: p) {
            pressed = hit; hover = hit; needsDisplay = true
            if hit == .library, let c = skin?.controls {
                let r = rect(.library)
                c.channelMenu().popUp(positioning: nil, at: NSPoint(x: r.minX, y: r.maxY + 2), in: self)
                pressed = nil; hover = nil; needsDisplay = true
            }
            return
        }
        if let skin, skin.mediaRect.contains(p) {
            if event.clickCount == 2 { skin.controls?.toggleFullscreen() } else { window?.performDrag(with: event) }
            return
        }
        skin?.titleBarMouseDown(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pr = pressed else { return }
        let h: Part? = rect(pr).contains(convert(event.locationInWindow, from: nil)) ? pr : nil
        if h != hover { hover = h; needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; needsDisplay = true }
        guard let pr = pressed, hover == pr else { return }
        perform(pr)
    }

    private func perform(_ p: Part) {
        guard let c = skin?.controls else { return }
        switch p {
        case .close: c.closePlayer()
        case .minimize: c.minimizePlayer()
        case .maximize: c.toggleFullscreen()
        case .retry: c.retry()
        case .library: break
        }
    }

    // MARK: Accessibility

    private var axParts: [Any] = []
    func axChildren() -> [Any] {
        let names: [(Part, String)] = [(.minimize, "Minimize"), (.maximize, "Maximize"), (.close, "Close"), (.library, "Library, channels"), (.retry, "Retry")]
        axParts = names.filter { parts.contains($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in
                guard let self else { return }
                if p == .library, let c = self.skin?.controls {
                    c.channelMenu().popUp(positioning: nil, at: NSPoint(x: self.rect(p).minX, y: self.rect(p).maxY + 2), in: self)
                } else { self.perform(p) }
            }
        }
        return axParts
    }
}

// MARK: - The transport: WMP 11's band, WMP 12's floating bar

final class WMPTransportView: NSView {
    enum Part: CaseIterable { case track, channels, previous, play, next, mute, volume, fullscreen }
    weak var skin: WMPAeroSkin?
    private var pressed: Part?, hover: Part?
    private(set) var focus: Part? { didSet { if focus != oldValue { needsDisplay = true; if focus == nil { skin?.poke() } } } }
    var busy: Bool { pressed != nil }
    var pointer: NSPoint? { didSet { let h = pointer.flatMap(part(at:)); if h != hover && pressed == nil { hover = h; needsDisplay = true } } }
    var pointerInside: Bool { pointer.map { bounds.contains($0) } ?? false }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var state: StreamPlayerState { skin?.state ?? StreamPlayerState() }
    private var compact: Bool { skin.map { type(of: $0).compact } ?? false }
    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false }

    // MARK: Geometry: the drafts' group, centred on the band or bar, its middle 30 points down

    private var gx: CGFloat { bounds.midX.rounded() }
    private let cy: CGFloat = 30
    private var pill: NSRect { NSRect(x: gx - 87, y: cy - 13, width: 112, height: 26) }
    private var volTrack: NSRect { NSRect(x: gx + 72, y: cy - 2, width: 49, height: 4) }
    private var seekTrack: NSRect { compact ? NSRect(x: 14, y: 6, width: bounds.width - 28, height: 4) : NSRect(x: 12, y: 5, width: bounds.width - 24, height: 4) }

    func rect(_ p: Part) -> NSRect {
        func box(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x - w / 2, y: cy - h / 2, width: w, height: h) }
        switch p {
        case .previous: return box(gx - 70, 24, 24)
        case .play: return box(gx - 30, 44, 44)
        case .next: return box(gx + 9, 24, 24)
        case .mute: return box(gx + 57, 18, 22)
        case .volume: return volTrack.insetBy(dx: -4, dy: -8)
        case .fullscreen: return box(compact ? gx + 138 : bounds.width - 24, 22, 22)
        case .channels: return box(gx - 133, 24, 22)
        case .track: return seekTrack.insetBy(dx: -4, dy: -4)
        }
    }

    /// Left to right, the order Tab walks them.
    var parts: [Part] {
        Part.allCases.filter { p in
            switch p {
            case .track: return seekable
            case .channels: return compact
            default: return true
            }
        }
    }

    /// Previous and next are channels, never ten-second steps, and only where the channel list
    /// has one on that side (a stream opened from a desktop shortcut has none).
    func enabled(_ p: Part) -> Bool {
        switch p {
        case .previous: return skin?.controls?.neighbourChannel(-1) != nil
        case .next: return skin?.controls?.neighbourChannel(1) != nil
        default: return true
        }
    }

    private func part(at p: NSPoint) -> Part? {
        // The orb is round; the seek line sits over its top edge.
        if hypot(p.x - (gx - 30), p.y - cy) <= 22 { return .play }
        return parts.first { $0 != .play && rect($0).contains(p) && enabled($0) }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        if compact {
            let slab = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 11, yRadius: 11)
            WMPAeroSkin.fillDown(slab, WMPAeroSkin.dark, alpha: 0.92)
            WMPAeroSkin.c(0x627683).setStroke(); slab.lineWidth = 1; slab.stroke()
        } else {
            let band = NSBezierPath(rect: b.insetBy(dx: 0.5, dy: 0.5))
            WMPAeroSkin.fillDown(band, WMPAeroSkin.dark)
            WMPAeroSkin.c(0x627683).setStroke(); band.lineWidth = 1; band.stroke()
            drawNowPlaying()
        }
        if seekable { drawSeek() }

        // Previous and next in a pill behind the orb.
        let pp = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13)
        WMPAeroSkin.fillDown(pp, WMPAeroSkin.dark)
        WMPAeroSkin.c(0x93A9B5).setStroke(); pp.lineWidth = 1; pp.stroke()
        skip(.previous); skip(.next)

        // The blue orb.
        let orbR = NSRect(x: gx - 52, y: cy - 22, width: 44, height: 44)
        let orb = NSBezierPath(ovalIn: orbR.insetBy(dx: 1, dy: 1))
        WMPAeroSkin.fillDown(orb, [(0xDCFAFF, 0), (0x53A9EC, 0.5), (0x065499, 1)])
        if hover == .play { NSColor(white: 1, alpha: pressed == .play ? 0 : 0.18).setFill(); orb.fill() }
        if pressed == .play && hover == .play { NSColor(white: 0, alpha: 0.22).setFill(); orb.fill() }
        WMPAeroSkin.c(0xD4E6ED).setStroke(); orb.lineWidth = 2; orb.stroke()
        NSColor.white.setFill()
        if state.playing {
            NSRect(x: gx - 37, y: cy - 8, width: 5, height: 16).fill(); NSRect(x: gx - 28, y: cy - 8, width: 5, height: 16).fill()
        } else {
            let t = NSBezierPath()
            t.move(to: NSPoint(x: gx - 36, y: cy - 10)); t.line(to: NSPoint(x: gx - 19, y: cy)); t.line(to: NSPoint(x: gx - 36, y: cy + 10)); t.close()
            t.fill()
        }

        // Speaker, red-barred while muted, and the volume slider.
        let sx = gx + 52
        let sp = NSBezierPath()
        sp.move(to: NSPoint(x: sx, y: cy - 3)); sp.line(to: NSPoint(x: sx + 4, y: cy - 3)); sp.line(to: NSPoint(x: sx + 11, y: cy - 9))
        sp.line(to: NSPoint(x: sx + 11, y: cy + 9)); sp.line(to: NSPoint(x: sx + 4, y: cy + 3)); sp.line(to: NSPoint(x: sx, y: cy + 3)); sp.close()
        WMPAeroSkin.c(0xE4EEF4, hover == .mute ? 1 : 0.9).setFill(); sp.fill()
        if state.muted {
            let o = NSRect(x: sx + 8, y: cy + 1, width: 9, height: 9), ring = NSBezierPath(ovalIn: o)
            WMPAeroSkin.c(0xE0301E).setFill(); ring.fill()
            NSColor.white.setStroke(); let bar = NSBezierPath(); bar.lineWidth = 1.5
            bar.move(to: NSPoint(x: o.minX + 2.5, y: o.maxY - 2.5)); bar.line(to: NSPoint(x: o.maxX - 2.5, y: o.minY + 2.5)); bar.stroke()
        }
        let v = CGFloat(state.muted ? 0 : max(0, min(1, state.volume)))
        slider(volTrack, fraction: v, knob: NSSize(width: 5, height: 10))

        fullscreenGlyph(rect(.fullscreen))
        if compact { channelsGlyph(rect(.channels)) }

        if let f = focus {
            let r = f == .play ? rect(.play).insetBy(dx: -2, dy: -2) : rect(f).insetBy(dx: -1, dy: -1)
            let ring = f == .play ? NSBezierPath(ovalIn: r) : NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
            WMPAeroSkin.c(0x7FD3FF, 0.95).setStroke(); ring.lineWidth = 1.5; ring.stroke()
        }
    }

    /// WMP 11 names what plays at the band's left, and under it "Live", the place in a seekable
    /// stream, or what the stream is doing.
    private func drawNowPlaying() {
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let w = max(0, pill.minX - 12 - 18)
        (state.title as NSString).draw(in: NSRect(x: 18, y: 21, width: w, height: 18),
                                       withAttributes: [.font: WMPAeroSkin.font(13), .foregroundColor: NSColor.white, .paragraphStyle: para])
        let second: String
        if !state.status.isEmpty { second = state.status }
        else if seekable, let r = state.range { second = WMPAeroSkin.time(state.time - r.lowerBound) + " / " + WMPAeroSkin.time(r.upperBound - r.lowerBound) }
        else { second = "Live" }
        (second as NSString).draw(in: NSRect(x: 18, y: 40, width: w, height: 14),
                                  withAttributes: [.font: WMPAeroSkin.font(10), .foregroundColor: WMPAeroSkin.c(state.failed ? 0xFF9C8C : 0xB4C7CF), .paragraphStyle: para])
    }

    private func drawSeek() {
        guard let r = state.range else { return }
        let f = CGFloat(max(0, min(1, (state.time - r.lowerBound) / (r.upperBound - r.lowerBound))))
        slider(seekTrack, fraction: f, knob: NSSize(width: 9, height: 9), round: true)
    }

    private func slider(_ t: NSRect, fraction f: CGFloat, knob: NSSize, round: Bool = false) {
        WMPAeroSkin.c(0x667783).setFill(); NSBezierPath(roundedRect: t, xRadius: 2, yRadius: 2).fill()
        let x = t.minX + t.width * f
        WMPAeroSkin.c(0x9CCDE9).setFill(); NSBezierPath(roundedRect: NSRect(x: t.minX, y: t.minY, width: x - t.minX, height: t.height), xRadius: 2, yRadius: 2).fill()
        let k = NSRect(x: (x - knob.width / 2).rounded(), y: (t.midY - knob.height / 2).rounded(), width: knob.width, height: knob.height)
        WMPAeroSkin.c(0xD7E4EB).setFill()
        (round ? NSBezierPath(ovalIn: k) : NSBezierPath(roundedRect: k, xRadius: 2, yRadius: 2)).fill()
    }

    /// |◀◀ and ▶▶|: grey when there is no channel on that side.
    private func skip(_ p: Part) {
        let r = rect(p), s: CGFloat = p == .previous ? -1 : 1
        let on = enabled(p)
        WMPAeroSkin.c(on ? (hover == p ? 0xFFFFFF : 0xE4EEF4) : 0xA4AEB5, on ? 1 : 0.45).setFill()
        let path = NSBezierPath()
        for off: CGFloat in [-5, 1] {
            let base = r.midX + s * off
            path.move(to: NSPoint(x: base, y: r.midY - 4)); path.line(to: NSPoint(x: base + s * 6, y: r.midY)); path.line(to: NSPoint(x: base, y: r.midY + 4)); path.close()
        }
        path.appendRect(NSRect(x: s > 0 ? r.midX + 7 : r.midX - 9, y: r.midY - 4, width: 2, height: 8))
        path.fill()
    }

    private func fullscreenGlyph(_ r: NSRect) {
        let g = NSRect(x: r.midX - 7, y: r.midY - 6, width: 14, height: 12), p = NSBezierPath()
        for (cx, cy, dx, dy) in [(g.minX, g.minY, 1.0, 1.0), (g.maxX, g.minY, -1, 1), (g.minX, g.maxY, 1, -1), (g.maxX, g.maxY, -1, -1)] {
            p.move(to: NSPoint(x: cx + 4 * CGFloat(dx), y: cy)); p.line(to: NSPoint(x: cx, y: cy)); p.line(to: NSPoint(x: cx, y: cy + 4 * CGFloat(dy)))
        }
        NSColor(white: 1, alpha: hover == .fullscreen ? 1 : 0.9).setStroke(); p.lineWidth = 1.5; p.stroke()
    }

    /// WMP 12's Switch to Library, which here lists the channels: a grid of three tiles and a line.
    private func channelsGlyph(_ r: NSRect) {
        NSColor(white: 1, alpha: hover == .channels ? 1 : 0.85).setFill()
        for (dx, dy) in [(0.0, 0.0), (6, 0), (0, 6)] { NSRect(x: r.midX - 7 + CGFloat(dx), y: r.midY - 6 + CGFloat(dy), width: 5, height: 5).fill() }
        NSRect(x: r.midX + 0.5, y: r.midY + 1.5, width: 6.5, height: 1.5).fill()
        NSRect(x: r.midX + 0.5, y: r.midY + 4, width: 6.5, height: 1.5).fill()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let skin else { return }
        // Hidden controls are not there to press: the first click only brings them back.
        guard skin.controlsVisible else { skin.poke(); return }
        focus = nil
        let p = convert(event.locationInWindow, from: nil)
        if let hit = part(at: p) {
            pressed = hit; hover = hit
            if hit == .volume { setVolume(atX: p.x) }
            if hit == .track { seek(toX: p.x) }
            needsDisplay = true
            return
        }
        if event.clickCount == 2 { skin.controls?.toggleFullscreen() } else { window?.performDrag(with: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch pressed {
        case .volume?: setVolume(atX: p.x)
        case .track?: seek(toX: p.x)
        case let pr?:
            let h: Part? = rect(pr).contains(p) ? pr : nil
            if h != hover { hover = h; needsDisplay = true }
        case nil: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; needsDisplay = true; skin?.poke() }
        guard let pr = pressed, hover == pr, pr != .volume, pr != .track else { return }
        perform(pr)
    }

    func perform(_ p: Part) {
        guard let c = skin?.controls else { return }
        switch p {
        case .play: c.togglePlay()
        case .previous: c.switchChannel(-1)
        case .next: c.switchChannel(1)
        case .mute: c.toggleMute()
        case .fullscreen: c.toggleFullscreen()
        case .channels:
            let r = rect(.channels)
            c.channelMenu().popUp(positioning: nil, at: NSPoint(x: r.minX, y: r.minY - 4), in: self)
        case .volume, .track: break
        }
    }

    private func setVolume(atX x: CGFloat) { setVolume(Float(max(0, min(1, (x - volTrack.minX) / volTrack.width)))) }
    private func setVolume(_ v: Float) {
        skin?.state.volume = v     // the knob answers at once; the session confirms it a moment later
        skin?.controls?.setVolume(v)
    }

    /// Bounded to the span that can be sought, which a live window moves along.
    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - seekTrack.minX) / seekTrack.width)))
        skin?.controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    // MARK: Keyboard

    func moveFocus(_ by: Int) {
        let order = parts.filter(enabled)
        guard !order.isEmpty else { return }
        guard let f = focus, let i = order.firstIndex(of: f) else { focus = by > 0 ? order.first : order.last; return }
        let j = i + by
        focus = order.indices.contains(j) ? order[j] : nil   // past either end the focus leaves the controls
    }

    /// Return or Space presses the focused control; the arrows move a focused slider; Escape lets go.
    func handleFocusedKey(_ e: NSEvent) -> Bool {
        guard let f = focus else { return false }
        switch e.keyCode {
        case 53: focus = nil; return true
        case 36, 76, 49:
            if f == .volume || f == .track { return false }
            perform(f); return true
        case 123, 124, 125, 126:
            let up = e.keyCode == 124 || e.keyCode == 126
            if f == .volume { setVolume(max(0, min(1, state.volume + (up ? 0.05 : -0.05)))); return true }
            if f == .track, let r = state.range {
                skin?.controls?.seek(to: max(r.lowerBound, min(r.upperBound, state.time + (up ? 10 : -10)))); return true
            }
            return false
        default: return false
        }
    }

    // MARK: Accessibility

    private var axParts: [Any] = []
    func axChildren() -> [Any] {
        let names: [(Part, String)] = [(.channels, "Channels"), (.previous, "Previous channel"), (.play, state.playing ? "Pause" : "Play"),
                                       (.next, "Next channel"), (.mute, state.muted ? "Sound on" : "Mute"), (.fullscreen, "Full Screen")]
        axParts = names.filter { parts.contains($0.0) && enabled($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        axParts.append(AccessibleHotspot.make(in: self, label: "Volume, \(Int((state.volume * 100).rounded())) percent", rect: rect(.volume), role: .slider) {})
        if seekable, let r = state.range {
            axParts.append(AccessibleHotspot.make(in: self, label: "Seek, \(WMPAeroSkin.time(state.time - r.lowerBound)) of \(WMPAeroSkin.time(r.upperBound - r.lowerBound))",
                                                  rect: rect(.track), role: .slider) {})
        }
        return axParts
    }
}

private extension NSRect {
    func with(width w: CGFloat) -> NSRect { NSRect(x: minX, y: minY, width: w, height: height) }
}
