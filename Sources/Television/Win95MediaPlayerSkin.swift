import AppKit

/// Windows 95's Media Player (MPLAYER.EXE), measured off a running copy on Windows 95 4.00.1111
/// (docs/reference/stream-player/originale/laufzeit/win95-film.png, the control window at 400 × 119).
/// The film sits between the menu bar and the controls — Windows 95 gave it a window of its own;
/// one window is the RetroMac adaptation the Lastenheft asks for. Every figure below is a pixel of
/// that capture: the 4-pixel frame, the 18-pixel caption, the 20-pixel menu bar, and the 73-pixel
/// control panel with its 332 × 15 track, the 11 × 22 thumb and three groups of 23 × 22 buttons.
final class Win95MediaPlayerSkin: StreamPlayerSkinView {
    private enum Part: Hashable {
        case minimize, maximize, close, menu(Int), play, stop, eject, start, rewind, forward, end, markIn, markOut, back, ahead, thumb
    }
    private var pressed: Part?
    private var hover: Part?
    private var dragging = false
    /// The selection Start Selection and End Selection mark, in the stream's seconds.
    private var markFrom: Double?, markTo: Double?

    private static let menuTitles = ["File", "Edit", "Device", "Scale", "Help"]
    private static let menuX: [CGFloat] = [10, 38, 68, 114, 153]
    private let font = NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11)
    private let bold = NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11)

    private var panelTop: CGFloat { bounds.height - 77 }
    override var mediaRect: NSRect { NSRect(x: 6, y: 44, width: bounds.width - 12, height: max(0, panelTop - 46)) }
    override var minimumSize: NSSize { NSSize(width: 400, height: 119 + 120) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 12, height: size.height + 46 + 77) }

    // MARK: Geometry (window-relative, flipped, in the capture's pixels)

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var trackRect: NSRect { NSRect(x: 16, y: panelTop + 7, width: bounds.width - 68, height: 15) }
    private var tickSpan: (from: CGFloat, to: CGFloat) { (21, bounds.width - 58) }
    private var thumbRect: NSRect {
        let r = state.range ?? 0...1, f = r.upperBound > r.lowerBound ? (state.time - r.lowerBound) / (r.upperBound - r.lowerBound) : 0
        let x = tickSpan.from + CGFloat(max(0, min(1, f))) * (tickSpan.to - tickSpan.from)
        return NSRect(x: x.rounded() - 5, y: panelTop + 4, width: 11, height: 22)
    }
    private func buttonRect(_ i: Int, group: Int) -> NSRect {
        let x: [CGFloat] = [6, 83, 184], w: CGFloat = group == 2 ? 24 : 23
        return NSRect(x: x[group] + CGFloat(i) * w, y: panelTop + 50, width: w, height: 22)
    }
    private var statusRect: NSRect { NSRect(x: 244, y: panelTop + 52, width: bounds.width - 252, height: 18) }

    private func rect(_ p: Part) -> NSRect {
        switch p {
        case .minimize: return NSRect(x: bounds.width - 56, y: 6, width: 16, height: 14)
        case .maximize: return NSRect(x: bounds.width - 40, y: 6, width: 16, height: 14)
        case .close: return NSRect(x: bounds.width - 22, y: 6, width: 16, height: 14)
        case .menu(let i):
            let w = Self.menuTitles[i].size(withAttributes: [.font: font]).width
            return NSRect(x: Self.menuX[i] - 6, y: 22, width: w + 12, height: 19)
        case .play: return buttonRect(0, group: 0)
        case .stop: return buttonRect(1, group: 0)
        case .eject: return buttonRect(2, group: 0)
        case .start: return buttonRect(0, group: 1)
        case .rewind: return buttonRect(1, group: 1)
        case .forward: return buttonRect(2, group: 1)
        case .end: return buttonRect(3, group: 1)
        case .markIn: return buttonRect(0, group: 2)
        case .markOut: return buttonRect(1, group: 2)
        case .back: return NSRect(x: bounds.width - 44, y: panelTop + 6, width: 11, height: 13)
        case .ahead: return NSRect(x: bounds.width - 33, y: panelTop + 6, width: 11, height: 13)
        case .thumb: return thumbRect
        }
    }

    /// Greyed: no Eject for a stream; nothing to wind or mark without a seekable span.
    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .eject: return false
        case .start, .rewind, .forward, .end, .markIn, .markOut, .back, .ahead, .thumb: return seekable
        case .play, .stop: return !state.isWeb
        default: return true
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let W = bounds.width, face = Self.face, shade = Self.shadow
        fill(bounds, face)
        bevel(bounds, tl: face, br: .black, innerTL: .white, innerBR: shade)
        // Caption: navy when in front, the 95 grey behind.
        fill(NSRect(x: 4, y: 4, width: W - 8, height: 18), isFront ? Self.navy : shade)
        var tx: CGFloat = 7
        if let icon = ThemeManager.shared.activeTheme?.iconResource("menu-multimedia.png").flatMap({ NSImage(contentsOf: $0) }) {
            icon.draw(in: NSRect(x: 6, y: 5, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            tx = 24
        }
        let caption = "\(state.title) - Media Player" + (state.isWeb ? "" : state.playing ? " (playing)" : " (paused)")
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        (caption as NSString).draw(in: NSRect(x: tx, y: 6, width: W - 60 - tx, height: 14),
                                   withAttributes: [.font: bold, .foregroundColor: isFront ? NSColor.white : face, .paragraphStyle: para])
        for p in [Part.minimize, .maximize, .close] { captionButton(p) }
        // Menu bar.
        for (i, t) in Self.menuTitles.enumerated() {
            let r = rect(.menu(i))
            if pressed == .menu(i) { bevel(r, tl: shade, br: .white) }
            let s = NSMutableAttributedString(string: t, attributes: [.font: font, .foregroundColor: NSColor.black])
            s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: 1))
            s.draw(at: NSPoint(x: Self.menuX[i], y: 25))
        }
        // The film, in a sunken well.
        let m = mediaRect.insetBy(dx: -2, dy: -2)
        bevel(m, tl: shade, br: .white, innerTL: .black, innerBR: face)
        // Control panel: the white rule over it, and the etched rule over the buttons.
        let P = panelTop
        fill(NSRect(x: 4, y: P, width: W - 8, height: 1), .white)
        fill(NSRect(x: 4, y: P + 46, width: W - 8, height: 1), .black)
        fill(NSRect(x: 4, y: P + 47, width: W - 8, height: 1), .white)
        if seekable { drawTrack() }
        let glyphs: [(Part, Glyph)] = [(.play, state.playing ? .pause : .play), (.stop, .stop), (.eject, .eject),
                                       (.start, .start), (.rewind, .rewind), (.forward, .forward), (.end, .end),
                                       (.markIn, .markIn), (.markOut, .markOut)]
        for (p, g) in glyphs { button(p, g) }
        // The groove before the status field, and the field itself.
        fill(NSRect(x: 238, y: P + 49, width: 1, height: 24), .black)
        fill(NSRect(x: 239, y: P + 49, width: 1, height: 24), .white)
        bevel(statusRect, tl: shade, br: .white)
        let status = state.status.isEmpty ? timeText : state.status
        (status as NSString).draw(in: statusRect.insetBy(dx: 4, dy: 2), withAttributes: [.font: font, .foregroundColor: NSColor.black, .paragraphStyle: para])
    }

    /// The device's time, as MPLAYER showed it: "03.19 (sec)"; a live stream says so.
    private var timeText: String {
        if state.isWeb { return state.title }
        if !seekable { return state.playing ? "Live" : "Live (paused)" }
        return String(format: "%05.2f (sec)", state.time)
    }

    private func drawTrack() {
        let t = trackRect, face = Self.face, shade = Self.shadow
        fill(t, .white)
        bevel(t, tl: shade, br: .white, innerTL: .black, innerBR: face)
        // The marked selection lies in the channel in the highlight colour, as the 95 trackbar drew it.
        if markFrom != nil || markTo != nil, let r = state.range, r.upperBound > r.lowerBound {
            func x(_ v: Double) -> CGFloat {
                (tickSpan.from + CGFloat(max(0, min(1, (v - r.lowerBound) / (r.upperBound - r.lowerBound)))) * (tickSpan.to - tickSpan.from)).rounded()
            }
            let a = x(markFrom ?? r.lowerBound), b = x(markTo ?? r.upperBound)
            fill(NSRect(x: a, y: t.minY + 3, width: max(1, b - a), height: t.height - 6), Self.navy)
        }
        // Seven ticks over the span, a label under each.
        let (a, b) = tickSpan, span = state.range ?? 0...1
        for k in 0...6 {
            let x = (a + CGFloat(k) / 6 * (b - a)).rounded()
            fill(NSRect(x: x, y: panelTop + 28, width: 1, height: 4), .black)
            let v = span.lowerBound + Double(k) / 6 * (span.upperBound - span.lowerBound)
            let s = String(format: v >= 100 ? "%.0f" : "%.2f", v) as NSString
            let w = s.size(withAttributes: [.font: font]).width
            s.draw(at: NSPoint(x: (x - w / 2).rounded(), y: panelTop + 32), withAttributes: [.font: font, .foregroundColor: NSColor.black])
        }
        // The two step arrows at the track's end.
        for (p, left) in [(Part.back, true), (Part.ahead, false)] {
            let r = rect(p), down = pressed == p
            fill(r, face)
            if down { bevel(r, tl: shade, br: shade) } else { bevel(r, tl: .white, br: .black, innerTL: face, innerBR: shade) }
            let o: CGFloat = down ? 1 : 0, cx = r.midX.rounded(.down) + o, cy = r.minY + 5 + o
            for i in 0..<3 { fill(NSRect(x: left ? cx - 1 + CGFloat(i) : cx - 1 + CGFloat(2 - i), y: cy - CGFloat(i), width: 1, height: CGFloat(1 + 2 * i)), .black) }
        }
        // The thumb: a raised block with a point at its foot, as the 95 trackbar drew it.
        let r = thumbRect
        fill(NSRect(x: r.minX, y: r.minY, width: 11, height: 17), face)
        fill(NSRect(x: r.minX, y: r.minY, width: 10, height: 1), .white)
        fill(NSRect(x: r.minX, y: r.minY, width: 1, height: 17), .white)
        fill(NSRect(x: r.minX + 9, y: r.minY + 1, width: 1, height: 16), Self.shadow)
        fill(NSRect(x: r.minX + 10, y: r.minY, width: 1, height: 17), .black)
        for i in 0..<5 {
            let y = r.minY + 17 + CGFloat(i), l = r.minX + 1 + CGFloat(i), rr = r.minX + 9 - CGFloat(i)
            fill(NSRect(x: l, y: y, width: max(0, rr - l), height: 1), face)
            fill(NSRect(x: l, y: y, width: 1, height: 1), .white)
            fill(NSRect(x: rr - 1, y: y, width: 1, height: 1), Self.shadow)
            fill(NSRect(x: rr, y: y, width: 1, height: 1), .black)
        }
    }

    private func captionButton(_ p: Part) {
        let r = rect(p), down = pressed == p, o: CGFloat = down ? 1 : 0
        fill(r, Self.face)
        if down { bevel(r, tl: .black, br: .white, innerTL: Self.shadow, innerBR: Self.face) }
        else { bevel(r, tl: .white, br: .black, innerTL: Self.face, innerBR: Self.shadow) }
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

    private enum Glyph { case play, pause, stop, eject, start, rewind, forward, end, markIn, markOut }

    /// A transport button: white and black outside, face and grey inside; held, the edges swap and
    /// the glyph moves one pixel down and right (play-bereit / play-gehalten.png).
    private func button(_ p: Part, _ g: Glyph) {
        let r = rect(p), down = pressed == p && hover == p, on = enabled(p), o: CGFloat = down ? 1 : 0
        fill(r, Self.face)
        if down { bevel(r, tl: .black, br: .white, innerTL: Self.shadow, innerBR: Self.face) }
        else { bevel(r, tl: .white, br: .black, innerTL: Self.face, innerBR: Self.shadow) }
        let x = r.minX + o, y = r.minY + 6 + o
        func px(_ dx: CGFloat, _ dy: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            // Greyed glyphs: grey with a white copy one pixel down and right, as Windows embossed them.
            if !on { fill(NSRect(x: x + dx + 1, y: y + dy + 1, width: w, height: h), .white) }
            fill(NSRect(x: x + dx, y: y + dy, width: w, height: h), on ? .black : Self.shadow)
        }
        func right(_ dx: CGFloat) { for i in 0..<5 { px(dx + CGFloat(i), CGFloat(i), 1, CGFloat(9 - 2 * i)) } }
        func left(_ dx: CGFloat) { for i in 0..<5 { px(dx + CGFloat(4 - i), CGFloat(i), 1, CGFloat(9 - 2 * i)) } }
        switch g {
        case .play: right(9)
        case .pause: px(7, 0, 2, 8); px(11, 0, 2, 8)
        case .stop: px(7, 0, 8, 8)
        case .eject: for i in 0..<5 { px(10 - CGFloat(i), CGFloat(i), CGFloat(1 + 2 * i), 1) }; px(6, 7, 9, 1)
        case .start: px(4, 0, 2, 9); left(7); left(12)
        case .rewind: left(6); left(11)
        case .forward: right(6); right(11)
        case .end: right(5); right(10); px(16, 0, 2, 9)
        case .markIn: for i in 0..<4 { px(8 + CGFloat(i), 2 + CGFloat(i), CGFloat(7 - 2 * i), 1) }; px(5, 8, 13, 1); px(5, 6, 1, 3); px(17, 6, 1, 3)
        case .markOut: for i in 0..<4 { px(11 - CGFloat(i), 2 + CGFloat(i), CGFloat(1 + 2 * i), 1) }; px(5, 8, 13, 1); px(5, 6, 1, 3); px(17, 6, 1, 3)
        }
    }

    // MARK: Mouse

    private func part(at p: NSPoint) -> Part? {
        var parts: [Part] = [.minimize, .maximize, .close, .play, .stop, .eject, .start, .rewind, .forward, .end, .markIn, .markOut]
        parts += Self.menuTitles.indices.map { Part.menu($0) }
        if seekable { parts = [.thumb, .back, .ahead] + parts }
        return parts.first { rect($0).contains(p) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let hit = part(at: p) else {
            if p.y < 22 { titleBarMouseDown(event) }
            else if seekable, trackRect.insetBy(dx: 0, dy: -4).contains(p) { seek(toX: p.x); dragging = true; pressed = .thumb }
            else if mediaRect.contains(p), event.clickCount == 2 { controls?.toggleFullscreen() }
            return
        }
        guard enabled(hit) else { return }
        if case .menu(let i) = hit { openMenu(i); return }
        pressed = hit; hover = hit
        if hit == .rewind || hit == .forward { pressScan(hit == .rewind ? -1 : 1) }
        if hit == .thumb { dragging = true }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if dragging { seek(toX: p.x); return }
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
        let c = controls
        let r = state.range
        switch pr {
        case .close: c?.closePlayer()
        case .minimize: c?.minimizePlayer()
        case .maximize: c?.toggleFullscreen()
        case .play: c?.togglePlay()
        case .stop: c?.stop()
        // MPLAYER's Previous Mark and Next Mark: the selection's edges, else the start and the end.
        case .start, .end:
            if let r { c?.seek(to: Self.markJump(from: state.time, marks: [markFrom, markTo].compactMap { $0 }, range: r, forward: pr == .end)) }
        case .markIn:
            markFrom = state.time
            if let t = markTo, t < state.time { markTo = nil }
            needsDisplay = true
        case .markOut:
            markTo = state.time
            if let f = markFrom, f > state.time { markFrom = nil }
            needsDisplay = true
        case .rewind, .back: c?.step(-10)
        case .forward, .ahead: c?.step(10)
        default: break
        }
    }

    /// The nearest mark more than a second before (`forward`: after) `t` within the span, else its start (end).
    static func markJump(from t: Double, marks: [Double], range: ClosedRange<Double>, forward: Bool) -> Double {
        let m = marks.filter(range.contains)
        return forward ? m.filter { $0 > t + 1 }.min() ?? range.upperBound : m.filter { $0 < t - 1 }.max() ?? range.lowerBound
    }

    private func seek(toX x: CGFloat) {
        guard let r = state.range else { return }
        let f = Double(max(0, min(1, (x - tickSpan.from) / (tickSpan.to - tickSpan.from))))
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    /// MPLAYER's menus, cut down to what a stream can do: Volume and Full Screen sit under
    /// Device, since the 95 player had no button for them (Lastenheft section 1).
    private func openMenu(_ i: Int) {
        guard let c = controls else { return }
        let menu = NSMenu()
        // The shortcuts show beside their entries as in MPLAYER: its own (Copy Object, Ctrl+C) and the
        // keys the player window answers to (Space, the arrows), in the Mac menu's notation.
        func item(_ t: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, enabled: Bool = true, _ run: @escaping () -> Void) {
            let a = MenuAction(run)
            let it = NSMenuItem(title: t, action: #selector(MenuAction.run(_:)), keyEquivalent: key)
            it.keyEquivalentModifierMask = mods
            it.target = a; it.representedObject = a; it.isEnabled = enabled
            menu.addItem(it)
        }
        menu.autoenablesItems = false
        switch Self.menuTitles[i] {
        case "File":
            let ch = NSMenuItem(title: "Channel", action: nil, keyEquivalent: ""); ch.submenu = c.channelMenu(); menu.addItem(ch)
            menu.addItem(.separator())
            item("Exit", "w") { c.closePlayer() }
        case "Edit": item("Copy Object", "c", .control, enabled: false) {}
        case "Device":
            item(state.playing ? "Pause" : "Play", " ", []) { c.togglePlay() }
            item("Stop") { c.stop() }
            menu.addItem(.separator())
            item("Volume Up", String(UnicodeScalar(NSUpArrowFunctionKey)!), []) { c.setVolume(min(1, self.state.volume + 0.1)) }
            item("Volume Down", String(UnicodeScalar(NSDownArrowFunctionKey)!), []) { c.setVolume(max(0, self.state.volume - 0.1)) }
            item(state.muted ? "Unmute" : "Mute") { c.toggleMute() }
            menu.addItem(.separator())
            item("Full Screen", "f") { c.toggleFullscreen() }
        case "Scale": item("Time") {}; menu.items.first?.state = .on
        default: item("About Media Player", enabled: false) {}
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
    override func accessibilityLabel() -> String? { "Media Player, \(state.title)" }
    override func accessibilityChildren() -> [Any]? {
        let names: [(Part, String)] = [(.play, state.playing ? "Pause" : "Play"), (.stop, "Stop"), (.rewind, "Rewind"), (.forward, "Fast Forward"),
                                       (.start, "Previous Mark"), (.end, "Next Mark"), (.markIn, "Start Selection"), (.markOut, "End Selection"), (.maximize, "Full Screen"), (.close, "Close")]
        axParts = names.filter { enabled($0.0) }.map { p, label in
            AccessibleHotspot.make(in: self, label: label, rect: rect(p), role: .button) { [weak self] in self?.perform(p) }
        }
        return axParts + (media.accessibilityChildren() ?? [])
    }
}
