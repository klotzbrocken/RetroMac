import AppKit

/// Windows Media Player 6.4 (6.4.07.1112) on Windows 98 SE, measured off a running copy
/// (docs/reference/stream-player/originale/laufzeit/win98-film.png, the window at 294 × 370).
/// Every figure is a pixel of that capture: the 4-pixel frame, the 18-pixel caption, the menu bar,
/// the etched toolbar, the sunken video well, the 7-pixel seek track with its 13 × 15 thumb, the
/// flat 21 × 21 transport buttons, the volume wedge and the black Show / Clip / status panels.
/// The capture ran in a 16-colour VGA palette (face #C0C7C8, shadow #87888F, navy #0000A8, and so
/// no caption gradient); the skin uses Windows 98's own colours instead, as RetroMac's Windows 98
/// windows do. Growing the window grows the video; the panels and the track stretch, the buttons
/// keep their size, the volume stays at the right edge (as maximised WMP 6.4 shows it).
final class WMP64Skin: StreamPlayerSkinView {
    private enum Part: Hashable {
        case minimize, maximize, close, menu(Int), play, pause, stop, prev, rewind, forward, next, mute, volume, thumb
    }
    private var pressed: Part?
    private var hover: Part?      // the pressed part while the mouse is still over it
    private var hot: Part?        // under the mouse, nothing pressed: flat buttons rise
    private var dragging = false

    private static let menuTitles = ["File", "View", "Play", "Favorites", "Go", "Help"]
    private static let menuX: [CGFloat] = [11, 38, 74, 106, 161, 187]
    private static let mnemonic = [0, 0, 0, 1, 0, 0]   // F&avorites
    private let font = NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11)
    private let bold = NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11)

    // MARK: Geometry (window-relative, flipped, in the capture's pixels)

    /// How far the window has grown past the capture; the lower block and the right end follow.
    private var dx: CGFloat { bounds.width - 294 }
    private var dy: CGFloat { bounds.height - 370 }

    override var mediaRect: NSRect { NSRect(x: 5, y: 67, width: bounds.width - 10, height: max(0, 126 + dy)) }
    override var minimumSize: NSSize { NSSize(width: 294, height: 370 - 126 + 60) }
    override func frameSize(forMedia size: NSSize) -> NSSize { NSSize(width: size.width + 10, height: size.height + 244) }

    private var seekable: Bool { state.range.map { $0.upperBound - $0.lowerBound > 1 } ?? false && !state.isWeb }
    private var trackRect: NSRect { NSRect(x: 11, y: 202 + dy, width: 271 + dx, height: 7) }
    private var thumbRect: NSRect {
        let r = state.range ?? 0...1, f = r.upperBound > r.lowerBound ? (state.time - r.lowerBound) / (r.upperBound - r.lowerBound) : 0
        return NSRect(x: 11 + (CGFloat(max(0, min(1, f))) * (258 + dx)).rounded(), y: 198 + dy, width: 13, height: 15)
    }
    private var wedgeX: CGFloat { 238 + dx }
    private var volumeThumb: NSRect {
        NSRect(x: wedgeX + (CGFloat(max(0, min(1, state.volume))) * 39).rounded(), y: 217 + dy, width: 10, height: 22)
    }

    private func rect(_ p: Part) -> NSRect {
        let W = bounds.width, y = 217 + dy
        func button(_ x: CGFloat) -> NSRect { NSRect(x: x, y: y, width: 21, height: 21) }
        switch p {
        case .minimize: return NSRect(x: W - 56, y: 6, width: 16, height: 14)
        case .maximize: return NSRect(x: W - 40, y: 6, width: 16, height: 14)
        case .close: return NSRect(x: W - 22, y: 6, width: 16, height: 14)
        case .menu(let i):
            let w = Self.menuTitles[i].size(withAttributes: [.font: font]).width
            return NSRect(x: Self.menuX[i] - 7, y: 22, width: w + 13, height: 19)
        case .play: return button(6)
        case .pause: return button(28)
        case .stop: return button(50)
        case .prev: return button(80)
        case .rewind: return button(102)
        case .forward: return button(124)
        case .next: return button(146)
        case .mute: return button(216 + dx)
        case .volume: return NSRect(x: wedgeX - 2, y: y - 1, width: 54, height: 23)
        case .thumb: return thumbRect
        }
    }

    private func enabled(_ p: Part) -> Bool {
        switch p {
        case .prev, .rewind, .forward, .next, .thumb: return seekable
        case .play, .pause, .stop, .mute, .volume: return !state.isWeb
        default: return true
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let W = bounds.width, face = Self.face, shade = Self.shadow, b = dy
        fill(bounds, face)
        bevel(bounds, tl: face, br: .black, innerTL: .white, innerBR: shade)
        // Caption: Windows 98's gradient in front (#000080 → #1084D0), grey behind (#808080 → #C0C0C0).
        let ends = isFront ? [Self.navy, NSColor(srgbRed: 0x10 / 255.0, green: 0x84 / 255.0, blue: 0xD0 / 255.0, alpha: 1)] : [shade, face]
        NSGradient(starting: ends[0], ending: ends[1])?.draw(in: NSRect(x: 4, y: 4, width: W - 8, height: 18), angle: 0)
        if let icon = ThemeManager.shared.activeTheme?.iconResource("menu-multimedia.png").flatMap({ NSImage(contentsOf: $0) }) {
            icon.draw(in: NSRect(x: 6, y: 5, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        text("\(state.title) - Windows Media Player", x: 25, baseline: 17, font: bold, color: isFront ? .white : face, width: W - 85)
        for p in [Part.minimize, .maximize, .close] { captionButton(p) }
        // Menu bar; an open menu's title sinks.
        for (i, t) in Self.menuTitles.enumerated() {
            if pressed == .menu(i) { bevel(rect(.menu(i)), tl: shade, br: .white) }
            let s = NSMutableAttributedString(string: t, attributes: [.font: font, .foregroundColor: NSColor.black])
            s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: Self.mnemonic[i], length: 1))
            s.draw(at: NSPoint(x: Self.menuX[i], y: 36 - font.ascender))
        }
        // The etched rule and the toolbar: back, forward and the online services, out of scope and greyed.
        fill(NSRect(x: 4, y: 42, width: W - 8, height: 1), shade)
        fill(NSRect(x: 4, y: 43, width: W - 8, height: 1), .white)
        bits(Self.back, 8, 48); bits(Self.forward, 33, 48)
        bits(Self.radio, 91, 46, greyed: true); bits(Self.music, 148, 49, greyed: true); bits(Self.guide, 204, 47, greyed: true)
        for (t, x) in [("Radio", 114.0), ("Music", 171), ("Media Guide", 228)] { text(t, x: CGFloat(x), baseline: 59, greyed: true) }
        // The video well: one pixel sunk, black round the picture.
        bevel(NSRect(x: 4, y: 66, width: W - 8, height: 128 + b), tl: shade, br: .white)
        fill(NSRect(x: 5, y: 67, width: W - 10, height: 126 + b), .black)
        if seekable { drawSeekBar() }
        drawTransport()
        // The "Go to" list, disabled: a white outline with its arrow.
        let list = NSRect(x: 8, y: 246 + b, width: 279 + dx, height: 15)
        fill(list, .white); fill(list.insetBy(dx: 1, dy: 1), face)
        for i in 0..<3 { fill(NSRect(x: 279 + dx + CGFloat(i), y: 252 + b + CGFloat(i), width: CGFloat(5 - 2 * i), height: 1), .black) }
        drawPanels()
    }

    private func drawSeekBar() {
        let t = trackRect, shade = Self.shadow
        fill(NSRect(x: t.minX, y: t.minY + 1, width: t.width, height: t.height - 1), .white)
        fill(NSRect(x: t.minX, y: t.minY, width: t.width - 1, height: 1), shade)
        fill(NSRect(x: t.minX, y: t.minY, width: 1, height: t.height - 1), shade)
        let r = thumbRect
        thumb(r)
        // The slot in the thumb, with its two grip dots.
        fill(NSRect(x: r.minX + 2, y: r.minY + 3, width: 8, height: 1), shade)
        fill(NSRect(x: r.minX + 2, y: r.minY + 3, width: 1, height: 8), shade)
        fill(NSRect(x: r.minX + 3, y: r.minY + 4, width: 7, height: 7), .white)
        fill(NSRect(x: r.minX + 6, y: r.minY + 4, width: 1, height: 1), .black)
        fill(NSRect(x: r.minX + 6, y: r.minY + 10, width: 1, height: 1), .black)
    }

    /// The flat transport row: Play or Pause stays checked (sunk, dithered) with the state.
    private func drawTransport() {
        let b = dy, shade = Self.shadow
        for p in [Part.play, .pause, .stop, .prev, .rewind, .forward, .next, .mute] {
            flatButton(p, checked: !state.isWeb && (p == .play && state.playing || p == .pause && !state.playing))
        }
        for x in [76, 174, 206] as [CGFloat] {   // etched separators
            fill(NSRect(x: x, y: 217 + b, width: 1, height: 20), shade)
            fill(NSRect(x: x + 1, y: 218 + b, width: 1, height: 20), .white)
            fill(NSRect(x: x, y: 237 + b, width: 1, height: 1), .white)
        }
        func g(_ p: Part, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            let o: CGFloat = sunk(p) ? 1 : 0
            fill(NSRect(x: x + o, y: y + b + o, width: w, height: h), enabled(p) ? .black : shade)
        }
        for i in 0..<11 { g(.play, 11, 221 + CGFloat(i), CGFloat(min(2 * (i + 1), 2 * (11 - i), 11)), 1) }
        g(.pause, 34, 222, 3, 9); g(.pause, 39, 222, 3, 9)
        g(.stop, 56, 222, 8, 9)
        // The seven-pixel wind triangles; `left` points them left.
        func tri(_ p: Part, _ x: CGFloat, left: Bool) {
            for j in 0..<7 { let w = CGFloat(4 - abs(j - 3)); g(p, left ? x + 4 - w : x, 223 + CGFloat(j), w, 1) }
        }
        g(.prev, 86, 223, 1, 7); tri(.prev, 88, left: true); tri(.prev, 93, left: true)
        tri(.rewind, 109, left: true); tri(.rewind, 114, left: true)
        tri(.forward, 132, left: false); tri(.forward, 137, left: false)
        tri(.next, 153, left: false); tri(.next, 158, left: false); g(.next, 163, 223, 1, 7)
        bits(Self.list, 185, 221 + b)   // the preview button, out of scope
        // Volume: the speaker (greyed with its stop sign when muted), the wedge and its thumb.
        let o: CGFloat = sunk(.mute) ? 1 : 0
        bits(state.muted || state.isWeb ? Self.mutedSpeaker : Self.speaker, 218 + dx + o, 219 + b + o)
        let x = wedgeX
        fill(NSRect(x: x, y: 234 + b, width: 49, height: 1), .white)
        fill(NSRect(x: x + 48, y: 221 + b, width: 1, height: 14), .white)
        for (i, l) in Self.wedge.enumerated() {
            let end = i == 0 ? 48 : Self.wedge[i - 1] - 1
            fill(NSRect(x: x + CGFloat(l), y: 220 + b + CGFloat(i), width: CGFloat(end - l + 1), height: 1), shade)
        }
        if enabled(.volume) { thumb(volumeThumb) }
    }

    private func drawPanels() {
        let W = bounds.width, b = dy, shade = Self.shadow
        bevel(NSRect(x: 4, y: 268 + b, width: W - 8, height: 98), tl: shade, br: .white)
        fill(NSRect(x: 5, y: 269 + b, width: W - 10, height: 96), .black)
        fill(NSRect(x: 5, y: 289 + b, width: W - 10, height: 1), shade)
        fill(NSRect(x: 5, y: 342 + b, width: W - 10, height: 1), shade)
        for (label, value, base) in [("Show:", state.title, 283), ("Clip:", state.title, 304), ("Author:", "", 320), ("Copyright:", "", 336)] as [(String, String, CGFloat)] {
            text(label, x: 84, baseline: base + b, color: .white, alignRight: true)
            text(value, x: 88, baseline: base + b, color: .white, width: W - 96)
        }
        bits(Self.clip, 11, 307 + b)
        text(statusText, x: 33, baseline: 359 + b, color: .white, width: W - 130)
        text(timeText, x: 261 + dx, baseline: 359 + b, color: .white, alignRight: true)
        bits(Self.statusSpeaker, 270 + dx, 348 + b)
        if state.muted { bits(Self.statusMute, 278 + dx, 354 + b) }
    }

    /// Below the picture, so loading and errors never cover it (Lastenheft section 2).
    private var statusText: String {
        if !state.status.isEmpty { return state.status }
        if state.isWeb { return state.title }
        if !state.playing { return "Paused" }
        return seekable ? "Playing" : "Live"
    }

    private var timeText: String {
        if state.isWeb { return "" }
        func mmss(_ s: Double) -> String { let t = max(0, Int(s)); return String(format: "%02d:%02d", t / 60, t % 60) }
        guard seekable, let r = state.range else { return mmss(state.time) }
        return mmss(state.time - r.lowerBound) + " / " + mmss(r.upperBound - r.lowerBound)
    }

    private func sunk(_ p: Part) -> Bool {
        pressed == p && hover == p || !state.isWeb && (p == .play && state.playing || p == .pause && !state.playing)
    }

    /// WMP 6.4's buttons have no edge until the mouse is over them (raised: white over grey),
    /// held or checked they sink (grey over white), a checked one filled with the white dither
    /// (win98-play-bereit / -gehalten.png). The edges stop one short at the far corners.
    private func flatButton(_ p: Part, checked: Bool) {
        let r = rect(p), down = pressed == p && hover == p
        guard down || checked || hot == p && pressed == nil && enabled(p) else { return }
        let (tl, br) = down || checked ? (Self.shadow, NSColor.white) : (NSColor.white, Self.shadow)
        if checked && !down {
            for y in Int(r.minY) + 1..<Int(r.maxY) - 1 {
                for x in Int(r.minX) + 1..<Int(r.maxX) - 1 where (x + y) % 2 == 1 { fill(NSRect(x: x, y: y, width: 1, height: 1), .white) }
            }
        }
        fill(NSRect(x: r.minX, y: r.minY, width: r.width - 1, height: 1), tl)
        fill(NSRect(x: r.minX, y: r.minY, width: 1, height: r.height - 1), tl)
        fill(NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), br)
        fill(NSRect(x: r.maxX - 1, y: r.minY + 1, width: 1, height: r.height - 1), br)
    }

    /// The trackbar thumb (seek and volume): white top-left, black and grey bottom-right.
    private func thumb(_ r: NSRect) {
        fill(r, Self.face)
        fill(NSRect(x: r.minX, y: r.minY, width: r.width - 2, height: 1), .white)
        fill(NSRect(x: r.minX, y: r.minY, width: 1, height: r.height - 2), .white)
        fill(NSRect(x: r.maxX - 2, y: r.minY + 1, width: 1, height: r.height - 2), Self.shadow)
        fill(NSRect(x: r.minX, y: r.maxY - 2, width: r.width - 1, height: 1), Self.shadow)
        fill(NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height), .black)
        fill(NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), .black)
    }

    private func captionButton(_ p: Part) {
        let r = rect(p), down = pressed == p && hover == p, o: CGFloat = down ? 1 : 0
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

    /// One line on a baseline; greyed is Windows' disabled text, grey over a white copy one pixel down-right.
    private func text(_ s: String, x: CGFloat, baseline: CGFloat, font f: NSFont? = nil, color: NSColor = .black,
                      width: CGFloat = 1000, alignRight: Bool = false, greyed: Bool = false) {
        guard !s.isEmpty else { return }
        let f = f ?? font, para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color, .paragraphStyle: para]
        let w = min(width, (s as NSString).size(withAttributes: attrs).width + 1)
        let r = NSRect(x: alignRight ? x - w : x, y: baseline - f.ascender, width: max(0, w), height: f.ascender - f.descender)
        if greyed {
            attrs[.foregroundColor] = NSColor.white; (s as NSString).draw(in: r.offsetBy(dx: 1, dy: 1), withAttributes: attrs)
            attrs[.foregroundColor] = Self.shadow
        }
        (s as NSString).draw(in: r, withAttributes: attrs)
    }

    /// A small bitmap from the capture, one character a pixel; a space lets the ground through.
    /// Greyed draws it as Windows disabled it: every dark pixel grey over a white copy one pixel down-right.
    private func bits(_ rows: [String], _ x: CGFloat, _ y: CGFloat, greyed: Bool = false) {
        let colours: [Character: NSColor] = ["#": .black, "g": Self.shadow, "W": .white, ".": Self.face, "r": .red,
                                             "y": NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1), "o": NSColor(srgbRed: 0.5, green: 0.5, blue: 0, alpha: 1)]
        for pass in greyed ? [1, 0] : [0] {
            for (j, row) in rows.enumerated() {
                for (i, c) in row.enumerated() where c != " " {
                    if greyed && !"#g".contains(c) { continue }
                    let colour = greyed ? (pass == 1 ? .white : Self.shadow) : colours[c] ?? .clear
                    fill(NSRect(x: x + CGFloat(i + pass), y: y + CGFloat(j + pass), width: 1, height: 1), colour)
                }
            }
        }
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
        var parts: [Part] = [.minimize, .maximize, .close, .play, .pause, .stop, .prev, .rewind, .forward, .next, .mute, .volume]
        parts += Self.menuTitles.indices.map { Part.menu($0) }
        if seekable { parts.insert(.thumb, at: 0) }
        return parts.first { rect($0).contains(p) && enabled($0) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let hit = part(at: p) else {
            if p.y < 22 { titleBarMouseDown(event) }
            else if seekable, trackRect.insetBy(dx: 0, dy: -4).contains(p) { seek(toX: p.x); dragging = true; pressed = .thumb }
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
        case .maximize: c?.toggleFullscreen()
        case .play: if !state.playing { c?.togglePlay() }
        case .pause: if state.playing { c?.togglePlay() }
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
        let f = Double(max(0, min(1, (x - 17) / (258 + dx))))   // the thumb's centre over the track
        controls?.seek(to: r.lowerBound + f * (r.upperBound - r.lowerBound))
    }

    private func setVolume(atX x: CGFloat) {
        controls?.setVolume(Float(max(0, min(1, (x - wedgeX - 5) / 39))))
    }

    /// WMP 6.4's menus, cut down to what a stream can do; the online parts stay greyed.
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
        case "Favorites": item("Add to Favorites", enabled: false); item("Organize Favorites…", enabled: false)
        case "Go": item("Media Guide", enabled: false); item("Radio", enabled: false); item("Music", enabled: false)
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
        let names: [(Part, String)] = [(.play, "Play, \(on(state.playing))"), (.pause, "Pause, \(on(!state.playing))"), (.stop, "Stop"),
                                       (.prev, "Previous"), (.rewind, "Rewind"), (.forward, "Fast Forward"), (.next, "Next"),
                                       (.mute, "Mute, \(on(state.muted))"), (.maximize, "Full Screen"), (.minimize, "Minimize"), (.close, "Close")]
        axParts = names.filter { enabled($0.0) }.map { p, label in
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

    // MARK: Bitmaps from the capture (# black, g grey, W white, . face, r red, y yellow, o olive)

    /// Left edge of each row of the volume wedge's slope, from its tip at the top right.
    private static let wedge = [47, 43, 40, 36, 33, 30, 26, 23, 19, 16, 12, 9, 6, 2, 1]
    private static let back = [
        "      g         ", "     ggW        ", "    g gW        ", "   g ggW        ", "  g ggggggggggg ",
        " g ggggggggggggW", "g gggggggggggggW", " ggggggggggggggW", "  gggggggggggggW", "   ggggWWWWWWWWW",
        "    gggW        ", "     ggW        ", "      g         "]
    private static let forward = [
        "        g      ", "        gg     ", "        ggg    ", "        gggg   ", "ggggggggggggg  ",
        "gggggggggggggg ", "ggggggggggggggg", "ggggggggggggggW", "gggggggggggggW ", " WWWWWWWggggW  ",
        "        gggW   ", "        ggW    ", "        gW     ", "        W      "]
    private static let radio = [
        "          # #    ", "         #   #   ", "           #     ", "    ###  #   #   ", "  ##g# ##  #     ",
        " #g W#   # #     ", " # W #  g# #     ", "# # #   ##g#g    ", "#  #  g#Wg##g    ", "#W#   #W g#W#    ",
        " #g#g #  g###g   ", " #gg#gg#g#W#W#   ", "  ##g# #######g  ", "    ### g#W#W#g  ", "       g#######g ",
        "       #   #   # "]
    private static let music = [
        "        ###       ", "     ######       ", "     ###  #gg     ", "     # ggg#gg     ", "################  ",
        "# g  # g  # g  #  ", "################gg", "# g  # g### g  # g", "################gg", "# g### g  ggg  # g",
        "################gg", "  g  ggg         g", "  gggggggggggggggg"]
    private static let guide = [
        "           ggg ", "        gggWW# ", " gg  gggWW###  ", "g  ggWW###     ", "g  W###        ",
        " ####g#g#g#g## ", " gW#W#W#W#W#W#g", " g# # # # # ##g", " g           #g", " g           #g",
        " g           #g", " g           #g", " g           #g", " g           #g", " g############g",
        "  ggggggggggggg"]
    private static let list = [
        " g     g ", "ggg ggggg", " g     g ", "         ", " g     g ", "ggg ggggg", " g     g ", "         ",
        " g     g ", "ggg ggggg", " g     g "]
    /// The enabled speaker is maximised WMP 6.4's (ausschnitte/win98/lautstaerke.png).
    private static let speaker = [
        "       ##  ", "      og#g ", "     oy#   ", "    oygg Wg", "   oyW# WWg", " ooyWy# WWg",
        "oW WyW##WWg", "oy yWy# #Wg", "oy WyW#ggWg", "#ogyWy##WWg", " ##oyW# WWg", "   #oy# WWg",
        "    #oggWWg", "     #o#Wg ", "      #o#g ", "       ##  "]
    private static let mutedSpeaker = [
        "       gg       ", "      gggg      ", "     g g g      ", "    g g   g     ", "   g  g   g     ",
        " gg   g   g     ", "g     gg  g     ", "g     g g g     ", "g     g g gggg  ", "ggg   gg g    g ",
        " ggg  g g W  W g", "   gg g g  WW  g", "    ggg g  WW  g", "     gg g W  W g", "      gggg    g ",
        "       gg gggg  "]
    private static let clip = [
        "     ggggggggg  ", "     gWWWWWWW.g ", "     gWWWWWWW.Wg", "     gWWWWWWW   ", "     gWWWWWWWWW.",
        " g   gWWWWWWWWW.", " gg.gggggggWWgg.", " g  ... ..g gg .", "       ...g W. .", "   g......g  g .",
        "   gr.. . g W  .", "            WWW.", "     gWWWWWWWWW.", "     gWWWWWWWWW.", "     g.........."]
    private static let statusSpeaker = [
        "    W", "   WW", "  W W", "WW  W", "W   W", "W   W", "W   W", "WW  W", "  W W", "   WW", "    W"]
    private static let statusMute = ["W   W", " W W ", "  W  ", " W W ", "W   W"]
}
