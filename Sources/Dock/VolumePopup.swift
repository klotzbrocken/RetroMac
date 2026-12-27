import AppKit

/// The little panel the Windows tray speaker opened on a single click: a label, a vertical
/// slider and a Mute box.
///
/// The behaviour is the original's, which is not what people remember: a single click opened
/// THIS, a double click opened the full mixer, and muting was the checkbox in here. Single click
/// to mute is a modern habit, not a Windows one.
final class VolumePopup {

    static let shared = VolumePopup()
    private init() {}

    private var panel: NSPanel?
    private var monitor: Any?

    /// Called whenever the popup changes the volume or the mute state.
    ///
    /// The taskbar's own speaker reads `SystemVolume.isMuted` when it draws, and nothing told it
    /// to draw again — so muting from here left the tray showing the old state until some
    /// unrelated redraw came along. That was easy to miss while muting only faded the icon; it
    /// stopped being easy to miss once muting draws a red prohibition sign.
    var onChange: (() -> Void)?

    var isOpen: Bool { panel?.isVisible == true }

    func toggle(anchor: NSRect) { isOpen ? close() : show(anchor: anchor) }

    func show(anchor: NSRect) {
        close()
        let size = NSSize(width: 68, height: 152)
        // Sits directly above the tray icon, clamped so it never hangs off the screen edge.
        var x = anchor.midX - size.width / 2
        var y = anchor.maxY + 2
        if let vf = NSScreen.screens.first(where: { $0.frame.intersects(anchor) })?.visibleFrame {
            x = min(max(x, vf.minX + 2), vf.maxX - size.width - 2)
            y = min(y, vf.maxY - size.height - 2)
        }
        let p = NSPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: 26)   // above the dock, which is 24
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = VolumePopupView(frame: NSRect(origin: .zero, size: size))
        view.onChange = { [weak self] in self?.onChange?() }
        p.contentView = view
        p.orderFrontRegardless()
        panel = p

        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.close()
        }
    }

    func close() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        panel?.orderOut(nil)
        panel = nil
    }
}

/// Drawn rather than assembled from AppKit controls: an NSSlider and an NSButton would bring
/// their own macOS look into a Windows 98 taskbar.
final class VolumePopupView: NSView {

    /// Fired after the device has actually been changed, not after the guess.
    var onChange: (() -> Void)?

    private var muted = SystemVolume.isMuted
    private var level = CGFloat(SystemVolume.level ?? 0.5)
    private var dragging = false

    /// #D4D0C8, the "3D Objects" grey of the default Windows scheme — but only as a fallback.
    /// The Plus! schemes and the themes that carry their own palette (Windows Me) repaint that
    /// grey, and the taskbar follows them, so a hardcoded face made this popup the one control
    /// on screen still wearing 1998's default colours.
    private var face: NSColor {
        Win98Scheme.activeFaceColor() ?? NSColor(srgbRed: 0.831, green: 0.816, blue: 0.784, alpha: 1)
    }
    private var trackRect: NSRect { NSRect(x: bounds.midX - 2, y: 40, width: 4, height: bounds.height - 66) }
    private var muteRect: NSRect { NSRect(x: 8, y: 12, width: 13, height: 13) }
    /// The box AND its label. Only the box itself used to count, so a click on the word "Mute"
    /// fell through to the slider and set the volume to zero instead — which looks exactly like
    /// muting that does not stick.
    private var muteHitRect: NSRect { NSRect(x: 0, y: 4, width: bounds.width, height: 28) }
    /// Where a click counts as grabbing the slider. Anything outside is ignored rather than
    /// being clamped to one end of the track.
    private var trackHitRect: NSRect { trackRect.insetBy(dx: -22, dy: -8) }

    override var isFlipped: Bool { false }

    /// Windows XP · Aqua's: the same three things in its own materials.
    private func drawAqua() {
        XPAqua.porcelain(in: bounds)
        let be = XPBeOS.isOn
        if !be { XPAqua.edge.setStroke(); NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke() }
        let attrs: [NSAttributedString.Key: Any] = [.font: XPAqua.font(11), .foregroundColor: XPAqua.ink]
        let w = ("Volume" as NSString).size(withAttributes: attrs)
        ("Volume" as NSString).draw(at: NSPoint(x: bounds.midX - w.width / 2, y: bounds.maxY - w.height - 6), withAttributes: attrs)
        let t = trackRect.insetBy(dx: -1, dy: 0), y = t.minY + t.height * level
        NSColor.fromHex("#C3C9D1").setFill(); NSBezierPath(roundedRect: t, xRadius: 3, yRadius: 3).fill()
        (be ? BeLook.yellow : NSColor.fromHex("#47A2EA")).setFill(); NSBezierPath(roundedRect: NSRect(x: t.minX, y: t.minY, width: t.width, height: max(6, y - t.minY)), xRadius: 3, yRadius: 3).fill()
        XPAqua.drawButton(in: NSRect(x: bounds.midX - 8, y: min(max(y - 8, t.minY - 4), t.maxY - 12), width: 16, height: 16), dragging ? .pressed : be ? .rest : .active, radius: 7.5)
        let m = muteRect
        if be { BeLook.well(m, flipped: false) } else { XPAqua.drawButton(in: m, muted ? .active : .rest, radius: 3) }
        if muted {
            let tick = NSBezierPath(); tick.lineWidth = 1.8
            tick.move(to: NSPoint(x: m.minX + 3, y: m.midY)); tick.line(to: NSPoint(x: m.midX - 0.5, y: m.minY + 3)); tick.line(to: NSPoint(x: m.maxX - 2.5, y: m.maxY - 2.5))
            XPAqua.ink.setStroke(); tick.stroke()
        }
        ("Mute" as NSString).draw(at: NSPoint(x: m.maxX + 5, y: m.minY - 1), withAttributes: attrs)
    }

    override func draw(_ dirtyRect: NSRect) {
        if XPAqua.isOn { drawAqua(); return }
        let bevel = Win98Scheme.activeBevelColors()
        face.setFill()
        bounds.fill()
        Win98Bevel.raised(bounds, bevel)

        let label = "Volume" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont(name: "Tahoma", size: 11) ?? NSFont.systemFont(ofSize: 11),
            .foregroundColor: Win98Scheme.activeWindowTextColor() ?? NSColor.black]
        let ls = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: bounds.midX - ls.width / 2, y: bounds.maxY - ls.height - 6),
                   withAttributes: attrs)

        // Slider track: a thin sunken channel.
        let t = trackRect
        Win98Bevel.sunken(t.insetBy(dx: -1, dy: -1), bevel)

        // Thumb: a raised block, low volume at the bottom.
        let thumbH: CGFloat = 11, thumbW: CGFloat = 20
        let ty = t.minY + (t.height - thumbH) * level
        let thumb = NSRect(x: bounds.midX - thumbW / 2, y: ty, width: thumbW, height: thumbH)
        face.setFill(); thumb.fill()
        Win98Bevel.raised(thumb, bevel)

        // Mute box + label.
        let m = muteRect
        NSColor.white.setFill(); m.fill()
        Win98Bevel.sunken(m, bevel)
        if muted {
            NSColor.black.setStroke()
            let tick = NSBezierPath()
            tick.lineWidth = 1.6
            tick.move(to: NSPoint(x: m.minX + 3, y: m.midY))
            tick.line(to: NSPoint(x: m.midX - 0.5, y: m.minY + 3))
            tick.line(to: NSPoint(x: m.maxX - 2.5, y: m.maxY - 3))
            tick.stroke()
        }
        ("Mute" as NSString).draw(at: NSPoint(x: m.maxX + 5, y: m.minY - 1), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if muteHitRect.contains(p) {
            muted.toggle()
            SystemVolume.isMuted = muted
            muted = SystemVolume.isMuted        // trust the device, not our guess
            level = CGFloat(SystemVolume.level ?? Float(level))
            needsDisplay = true
            onChange?()
            return
        }
        guard trackHitRect.contains(p) else { return }
        dragging = true
        setLevel(at: p)
    }
    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        setLevel(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) { dragging = false; needsDisplay = true }

    private func setLevel(at p: NSPoint) {
        let t = trackRect
        level = min(max((p.y - t.minY) / max(1, t.height), 0), 1)
        SystemVolume.level = Float(level)
        // Moving the slider off zero un-mutes, the way the original did.
        if muted && level > 0 { muted = false; SystemVolume.isMuted = false; onChange?() }
        needsDisplay = true
    }
}

/// The two 3D edges every Windows 9x control is built from.
enum Win98Bevel {
    /// `scheme` is the active colour scheme's edges, when there is one. Passing nil keeps the
    /// default white-on-grey of a stock Windows 98.
    typealias Edges = (hilight: NSColor, light: NSColor, shadow: NSColor, dkShadow: NSColor)

    static func raised(_ r: NSRect, _ scheme: Edges? = nil) {
        edges(r, tl: scheme?.hilight ?? .white, br: scheme?.shadow ?? NSColor(white: 0.25, alpha: 1))
    }
    static func sunken(_ r: NSRect, _ scheme: Edges? = nil) {
        edges(r, tl: scheme?.shadow ?? NSColor(white: 0.25, alpha: 1), br: scheme?.hilight ?? .white)
    }

    /// A push button's two edges, as the taskbars of 95 to 2000 draw them: raised white over light
    /// and black over grey, pressed black over grey and white over light.
    static func button(_ r: NSRect, pressed: Bool) {
        let c = Win98Scheme.activeBevelColors() ?? (.white, NSColor(white: 0.87, alpha: 1), NSColor(white: 0.5, alpha: 1), .black)
        edges(r.insetBy(dx: 1, dy: 1), tl: pressed ? c.shadow : c.light, br: pressed ? c.light : c.shadow)
        edges(r, tl: pressed ? c.dkShadow : c.hilight, br: pressed ? c.hilight : c.dkShadow)
    }

    private static func edges(_ r: NSRect, tl: NSColor, br: NSColor) {
        tl.setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
        br.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill()
        NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
    }
}
