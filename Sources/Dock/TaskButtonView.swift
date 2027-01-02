import AppKit

/// An elongated Windows-style taskbar button: icon + (truncated) title, themed for Win98
/// (raised/sunken bevel) or XP Luna (glossy blue). The "active" window's button is drawn
/// pressed/sunken. Used only by the Win98/XP taskbar; click is handled by DockView.
final class TaskButtonView: NSView {

    enum Style { case win98, winxp, win7, aqua }

    private let title: String
    private let icon: NSImage?
    private let style: Style
    private var isActive: Bool
    /// Upper bound for the tab icon — the Quick Launch icon size, so a tab icon is never LARGER
    /// than the pinned Quick Launch icons.
    private let maxIconSize: CGFloat
    /// Windows 95 to 2000: one of the bar's own pixels in points (the button is 22 of them tall).
    /// Set, the icon is 16, 2 bevel + 2 padding in, 2 before the label, the label 11 (Bevel95).
    var unit: CGFloat?
    /// True when `icon` is a real macOS app icon (theme has no art for this app). Such icons carry
    /// built-in transparent padding, so they are drawn slightly enlarged to visually match the
    /// edge-to-edge themed tabs.
    private let enlargeIcon: Bool
    var onClick: (() -> Void)?
    /// The app this button belongs to, and the Windows 7 overlay count on its icon (DockBadges).
    var bundleID = ""
    var badge: String? { didSet { if badge != oldValue { needsDisplay = true } } }
    /// Lit while its program asks for attention (DockAttention), nil at rest.
    var flash: DockAttention.Style? { didSet { if flash != oldValue { needsDisplay = true } } }
    private var flashesOrange: Bool { if case .orange = flash { return true }; return false }
    private var flashesSelected: Bool { if case .highlight = flash { return true }; return false }
    /// The window this button stands for (nil for a program without Accessibility).
    var axWindow: AXUIElement?
    /// One of RetroMac's own windows, which Accessibility does not reach: what its menu can do.
    struct Own { let window: NSWindow, restore: () -> Void, minimize: (() -> Void)?, maximize: (() -> Void)?, close: (() -> Void)? }
    var own: Own?
    /// Set, this is the » button for the windows that had no room (Audit 30): two chevrons instead
    /// of icon and title, which is read out as its name.
    var isOverflow = false
    /// Vista: this one stands for a program's windows together and opens their list.
    var isGroup = false
    /// Windows 7's Superbar (Lastenheft 38): set, the button is a program's icon alone, standing for
    /// this many windows. 0 is a pin at rest, without glass until the pointer is on it.
    var windowCount: Int?
    /// The Superbar button's windows, for closing them all and for a minimise to fly in.
    var axWindows: [AXUIElement] = []
    /// Windows XP · Aqua: its window is minimized, and the button says so.
    var isAway = false
    /// The overflow list is open: the » button stays pressed.
    var isOpen = false { didSet { if isOpen != oldValue { needsDisplay = true } } }

    // VoiceOver: the window's button, pressed state for the active one.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { title }
    override func accessibilityValue() -> Any? {
        if let n = windowCount { return n == 0 ? nil : n == 1 ? (isActive ? "active" : "1 window") : "\(n) windows" }
        return isActive ? "active" : isAway ? "minimized" : nil
    }
    override func isAccessibilityExpanded() -> Bool { isOpen }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let onJumpList else { return false }
        onJumpList(true); return true
    }
    /// Windows 7: the right-click and the context-menu key open the jump list (true: from the keyboard).
    var onJumpList: ((Bool) -> Void)?
    private var pressed = false
    private var hovered = false
    /// Where the pointer is on a Superbar button, for its light (Lastenheft 41.3).
    private var pointer: NSPoint?
    private var trackingArea: NSTrackingArea?
    private let vista = RetroFrameTheme.isVista

    init(frame: NSRect, title: String, icon: NSImage?, style: Style, isActive: Bool, maxIconSize: CGFloat, enlargeIcon: Bool = false) {
        self.title = title
        self.icon = icon
        self.style = style
        self.isActive = isActive
        self.maxIconSize = maxIconSize
        self.enlargeIcon = enlargeIcon
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Optimistic active-state update on click (the tracker poll reconciles it later).
    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active; needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        // The Superbar's coloured light follows the pointer, so only its buttons ask for moves.
        let ta = NSTrackingArea(rect: bounds, options: windowCount == nil ? [.mouseEnteredAndExited, .activeAlways]
                                    : [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(ta); trackingArea = ta
    }
    override func mouseEntered(with event: NSEvent) {
        hovered = true; pointer = convert(event.locationInWindow, from: nil); needsDisplay = true; onHover?(true)
    }
    override func mouseMoved(with event: NSEvent) {
        guard windowCount != nil, hovered else { return }
        pointer = convert(event.locationInWindow, from: nil); needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true; onHover?(false) }
    /// The pointer came onto (true) or left the button: the Superbar's previews follow it.
    var onHover: ((Bool) -> Void)?

    override func mouseDown(with event: NSEvent) {
        pressed = true; needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        pressed = false; needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    /// The right-click menu (`TaskButtonMenu`), as each Windows had it.
    override func rightMouseDown(with event: NSEvent) {
        guard !isOverflow, !isGroup else { return }
        if let onJumpList { onJumpList(false); return }
        TaskButtonMenu.make(style: style, window: axWindow, bundleID: bundleID, windows: axWindows, own: own).popUp(
            positioning: nil, at: convert(event.locationInWindow, from: nil), in: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let sunken = isActive || pressed || isOpen || flash == .press
        if let n = windowCount { drawSuperbar(ctx, windows: n, sunken: sunken); return }
        switch style {
        case .win98:
            drawWin98(ctx, sunken: sunken)
            if flashesSelected { Self.selection.setFill(); ctx.fill(bounds.insetBy(dx: 2, dy: 2)) }
            if isActive, let u = unit { drawActiveDither(ctx, unit: u) }
        case .winxp: drawXP(ctx, sunken: sunken, hovered: hovered && !sunken)
        case .win7:  drawWin7(ctx, sunken: sunken, hovered: hovered && !sunken)
        case .aqua:  drawAqua(); return
        }
        if flashesOrange { drawOrange(bounds, radius: style == .winxp ? 5 : 3) }
        drawContent(sunken: sunken)
    }

    /// The scheme's selection colour: its active title bar, navy in Windows Standard.
    private static var selection: NSColor {
        Win98Scheme.activeTitleColors()?.0 ?? NSColor(srgbRed: 0, green: 0, blue: 0.5, alpha: 1)
    }

    /// XP to 7: the orange of a program that asks for attention, over the button's own face.
    private func drawOrange(_ r: NSRect, radius: CGFloat) {
        let path = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
        // White lettering (XP, Vista, a chosen Aero colour; see drawContent) needs a deeper orange than black.
        let deep = style == .winxp || (style == .win7 && (vista || (windowCount == nil && !isActive && AeroLook.current != nil)))
        NSGradient(starting: NSColor(srgbRed: deep ? 0.76 : 0.88, green: deep ? 0.32 : 0.42, blue: deep ? 0.02 : 0.06, alpha: 0.95),
                   ending: NSColor(srgbRed: deep ? 0.90 : 1, green: deep ? 0.47 : 0.68, blue: deep ? 0.10 : 0.30, alpha: 0.95))?.draw(in: path, angle: 90)
    }

    // MARK: - Win98 raised/sunken bevel

    private func drawWin98(_ ctx: CGContext, sunken: Bool) {
        let b = bounds
        (Win98Scheme.activeFaceColor() ?? NSColor(srgbRed: 0.769, green: 0.769, blue: 0.769, alpha: 1)).setFill()   // scheme face / #C4C4C4
        ctx.fill(b)
        Win98Bevel.button(b, pressed: sunken)
    }

    /// The window in front: inside the pressed bevel a 2x2 checkerboard of white and face, one
    /// Windows pixel per square (Bevel95, "Task buttons").
    private func drawActiveDither(_ ctx: CGContext, unit u: CGFloat) {
        let p = Win9xText.devicePixel(u, scale: window?.backingScaleFactor ?? 2)
        let inner = bounds.insetBy(dx: 2, dy: 2)
        NSColor.white.setFill()
        let cols = Int(inner.width / p), rows = Int(inner.height / p)
        for r in 0..<rows {
            for c in 0..<cols where (r + c) % 2 == 1 {
                ctx.fill(NSRect(x: inner.minX + CGFloat(c) * p, y: inner.maxY - CGFloat(r + 1) * p, width: p, height: p))
            }
        }
    }

    // MARK: - XP Luna glossy blue

    private func drawXP(_ ctx: CGContext, sunken: Bool, hovered: Bool) {
        let b = bounds
        // XP program tab (UI-kit "Program tab"): gentle vertical gradient with a subtle 3D edge
        // (light top highlight + darker bottom shadow) and a 1px light border. Three states:
        // resting / hover (brighter) / active (dark navy, recessed).
        func c(_ r: CGFloat, _ g: CGFloat, _ bl: CGFloat) -> NSColor {
            NSColor(srgbRed: r, green: g, blue: bl, alpha: 1)
        }
        let top: NSColor, bot: NSColor, border: NSColor
        if RetroFrameTheme.isLonghorn {               // Slate (Taskleiste.png): graphite, the active one darker and inset
            if sunken { top = c(0.26, 0.26, 0.26); bot = c(0.18, 0.18, 0.18); border = c(0.11, 0.11, 0.11) }
            else if hovered { top = c(0.66, 0.66, 0.66); bot = c(0.42, 0.42, 0.42); border = c(0.30, 0.30, 0.30) }
            else { top = c(0.57, 0.57, 0.57); bot = c(0.33, 0.33, 0.33); border = c(0.29, 0.30, 0.30) }
        } else if let p = LunaPalette.current {       // Olive Green or Silver
            let look = sunken ? p.taskActive : hovered ? p.taskHot : p.task
            top = .fromRGB(look.top); bot = .fromRGB(look.foot); border = .fromRGB(look.border)
        } else if sunken {                                   // active window — dark navy, inset
            top = c(0.16, 0.33, 0.69); bot = c(0.09, 0.22, 0.52); border = c(0.07, 0.16, 0.40)
        } else if hovered {                           // hover — brighter blue
            top = c(0.49, 0.69, 0.97); bot = c(0.24, 0.47, 0.89); border = c(0.62, 0.79, 0.99)
        } else {                                      // resting
            top = c(0.36, 0.57, 0.92); bot = c(0.16, 0.37, 0.80); border = c(0.55, 0.73, 0.97)
        }
        let path = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        NSGradient(starting: bot, ending: top)?.draw(in: path, angle: 90)
        // 3D edge: 1px light highlight along the top, 1px shadow along the bottom (clipped).
        NSGraphicsContext.current?.saveGraphicsState(); path.addClip()
        let hi = sunken ? NSColor.white.withAlphaComponent(0.18) : NSColor.white.withAlphaComponent(0.45)
        hi.setFill(); ctx.fill(NSRect(x: b.minX, y: b.maxY - 2, width: b.width, height: 1.5))
        NSColor.black.withAlphaComponent(0.22).setFill()
        ctx.fill(NSRect(x: b.minX, y: b.minY, width: b.width, height: 1.5))
        NSGraphicsContext.current?.restoreGraphicsState()
        border.setStroke(); path.lineWidth = 1; path.stroke()
    }

    // MARK: - Windows XP · Aqua

    /// 26 of the 28 points that take the click; the gel of the window in front, porcelain for the rest.
    private func drawAqua() {
        let u = unit ?? 1
        if XPBeOS.isOn { drawBe(u); return }
        let r = NSRect(x: 0, y: u, width: bounds.width, height: bounds.height - 2 * u)
        if !isOverflow || pressed || isOpen || hovered {
            XPAqua.drawButton(in: r, pressed ? .pressed : isActive || isOpen ? .active : hovered ? .hover : isAway ? .away : .rest, radius: 6 * u)
        }
        if flashesOrange { drawOrange(r, radius: 6 * u) }
        if isOverflow {
            let s = XPAqua.glyph * u
            XPAqua.glyph("task-overflow")?.draw(in: NSRect(x: (r.midX - s / 2).rounded(), y: (r.midY - s / 2).rounded(), width: s, height: s))
            return
        }
        let side = 17 * u
        var x = 10 * u
        if let icon {
            let at = NSRect(x: x, y: (r.midY - side / 2).rounded(), width: side, height: side)
            icon.draw(in: at, from: .zero, operation: .sourceOver, fraction: isAway ? 0.55 : 1)
            if let badge { DockBadgeArt.drawWin7Overlay(badge, over: at) }
            x += side + 7 * u
        }
        let font = XPAqua.font(13 * u)
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        let h = ceil(font.ascender - font.descender)
        (title as NSString).draw(in: NSRect(x: x, y: (r.midY - h / 2).rounded(), width: max(0, r.maxX - x - 9 * u), height: h),
                                 withAttributes: [.font: font, .foregroundColor: isAway ? XPAqua.ink.withAlphaComponent(0.72) : XPAqua.ink, .paragraphStyle: p])
    }

    /// Be's: the button of the window in front pressed in under a yellow edge, its name bold.
    private func drawBe(_ u: CGFloat) {
        let on = isActive || isOpen
        XPAqua.drawButton(in: bounds, pressed ? .pressed : on ? .active : hovered ? .hover : isAway ? .away : .rest)
        if flashesOrange { drawOrange(bounds, radius: 0) }
        let d: CGFloat = pressed ? u : 0
        if isOverflow {
            BeLook.text("»", in: bounds.offsetBy(dx: d, dy: 2 * u - d), font: BeLook.font(17 * u, bold: true), align: .center)
            return
        }
        let side = 18 * u
        var x = 8 * u + d
        if let icon, bounds.width >= side + 12 * u {
            let at = NSRect(x: x, y: (bounds.midY - side / 2).rounded() - d, width: side, height: side)
            icon.draw(in: at, from: .zero, operation: .sourceOver, fraction: isAway ? 0.6 : 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            if let badge { DockBadgeArt.drawWin7Overlay(badge, over: at) }
            x += side + 7 * u
        }
        guard bounds.maxX - x - 7 * u > 16 * u else { return }   // room for the picture only
        BeLook.text(title, in: NSRect(x: x, y: -d, width: bounds.maxX - x - 7 * u, height: bounds.height), font: BeLook.font(14 * u, bold: on),
                    color: isAway ? .fromHex("#5A5A5A") : BeLook.ink)
    }

    // MARK: - Win7 Aero glass tab

    private func drawWin7(_ ctx: CGContext, sunken: Bool, hovered: Bool) {
        let b = bounds
        func c(_ r: CGFloat, _ g: CGFloat, _ bl: CGFloat, _ a: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: r, green: g, blue: bl, alpha: a)
        }
        // Translucent glass panel; brighter when the window is open (sunken) or hovered.
        if vista && isOverflow && !sunken && !hovered { return }   // the double arrow at rest stands on the bar alone
        let top: NSColor, bot: NSColor, border: NSColor
        if vista {                        // Vista: smoky glass on the black bar, the active one lit grey
            top = c(1, 1, 1, sunken ? 0.34 : hovered ? 0.24 : 0.12)
            bot = c(1, 1, 1, sunken ? 0.14 : hovered ? 0.10 : 0.03)
            border = c(0, 0, 0, 0.75)
        } else if sunken {                // open/active window — lit aqua glass
            top = c(0.92, 0.97, 1.0, 0.78); bot = c(0.66, 0.85, 0.96, 0.66); border = c(0.24, 0.50, 0.69, 0.9)
        } else if hovered {               // hover — soft aqua glow
            top = c(0.92, 0.96, 0.99, 0.55); bot = c(0.75, 0.90, 0.98, 0.42); border = c(0.24, 0.50, 0.69, 0.75)
        } else {                          // resting — faint glass
            top = c(1, 1, 1, 0.22); bot = c(1, 1, 1, 0.06); border = c(1, 1, 1, 0.42)
        }
        let path = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        NSGradient(starting: bot, ending: top)?.draw(in: path, angle: 90)
        NSGraphicsContext.current?.saveGraphicsState(); path.addClip()
        NSColor.white.withAlphaComponent(sunken ? 0.6 : 0.4).setFill()   // top inner highlight
        ctx.fill(NSRect(x: b.minX, y: b.maxY - 2, width: b.width, height: 1.5))
        NSGraphicsContext.current?.restoreGraphicsState()
        border.setStroke(); path.lineWidth = 1; path.stroke()
    }

    // MARK: - Win7 Superbar program button

    /// 7-Start.png: an idle pin is the icon alone; a running program sits on light glass, the
    /// one in front lit brighter; more than one window shows a second edge 3 to the right.
    private func drawSuperbar(_ ctx: CGContext, windows n: Int, sunken: Bool) {
        let k = bounds.height / 36
        let face = NSRect(x: 0, y: 0, width: bounds.width - 3 * k, height: bounds.height)
        func glass(_ r: NSRect, lit: Bool, hover: Bool) {
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3 * k, yRadius: 3 * k)
            let top = NSColor(white: 1, alpha: lit ? 0.42 : hover ? 0.32 : 0.2)
            let bot = NSColor(white: 1, alpha: lit ? 0.2 : hover ? 0.14 : 0.04)
            NSGradient(starting: bot, ending: top)?.draw(in: path, angle: 90)
            NSGraphicsContext.current?.saveGraphicsState(); path.addClip()
            NSColor.white.withAlphaComponent(lit ? 0.55 : 0.35).setFill()   // the glass's top inner light
            ctx.fill(NSRect(x: r.minX, y: r.maxY - 2 * k, width: r.width, height: k))
            NSGraphicsContext.current?.restoreGraphicsState()
            NSColor(white: 0.12, alpha: 0.75).setStroke(); path.lineWidth = 1; path.stroke()
            NSColor.white.withAlphaComponent(lit ? 0.85 : 0.25).setStroke()
            let inner = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 2 * k, yRadius: 2 * k)
            inner.lineWidth = 1; inner.stroke()
        }
        if n > 1 { glass(face.offsetBy(dx: 3 * k, dy: 0), lit: false, hover: false) }
        if n > 0 || hovered || pressed { glass(face, lit: sunken, hover: hovered) }
        if flashesOrange { drawOrange(face, radius: 3 * k) }
        // Lastenheft 41.3, 41-Superbar-Explorer-Zustaende.png: under the pointer the glass takes the
        // icon's colour (warm yellow for the Explorer), lit where the pointer is, over any state.
        if hovered, let p = pointer, let icon {
            let clip = NSBezierPath(roundedRect: face.insetBy(dx: 1, dy: 1), xRadius: 3 * k, yRadius: 3 * k)
            NSGraphicsContext.current?.saveGraphicsState(); clip.addClip()
            let c = Self.lightColor(of: icon)
            NSGradient(colors: [c.withAlphaComponent(0.85), c.withAlphaComponent(0.35), c.withAlphaComponent(0)],
                       atLocations: [0, 0.45, 1], colorSpace: .sRGB)?
                .draw(fromCenter: p, radius: 0, toCenter: p, radius: face.height * 0.75, options: [])
            NSGraphicsContext.current?.restoreGraphicsState()
        }
        guard let icon else { return }
        let side = min(maxIconSize, face.height - 4 * k)
        let off: CGFloat = pressed ? 1 : 0
        let r = NSRect(x: face.midX - side / 2, y: face.midY - side / 2 - off, width: side, height: side)
        icon.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
        if let badge { DockBadgeArt.drawWin7Overlay(badge, over: r) }
    }

    private static let lightColors = NSCache<NSImage, NSColor>()
    /// The icon's main colour, made bright: the hue its saturated pixels hold most of, averaged.
    /// Kept per icon, so a pointer move only draws.
    static func lightColor(of icon: NSImage) -> NSColor {
        if let c = lightColors.object(forKey: icon) { return c }
        let side = 16
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let c: NSColor = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            var weight = [CGFloat](repeating: 0, count: 12), sums = [[CGFloat]](repeating: [0, 0, 0], count: 12)
            for i in stride(from: 0, to: buf.count, by: 4) {
                let a = CGFloat(buf[i + 3]) / 255; guard a > 0.5 else { continue }
                let col = NSColor(srgbRed: CGFloat(buf[i]) / 255 / a, green: CGFloat(buf[i + 1]) / 255 / a, blue: CGFloat(buf[i + 2]) / 255 / a, alpha: 1)
                let s = col.saturationComponent * col.brightnessComponent; guard s > 0.2 else { continue }
                let bin = min(11, Int(col.hueComponent * 12))
                weight[bin] += s
                sums[bin][0] += col.redComponent * s; sums[bin][1] += col.greenComponent * s; sums[bin][2] += col.blueComponent * s
            }
            guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > 0 else { return .white }
            let avg = NSColor(srgbRed: sums[best][0] / weight[best], green: sums[best][1] / weight[best], blue: sums[best][2] / weight[best], alpha: 1)
            return NSColor(hue: avg.hueComponent, saturation: min(1, avg.saturationComponent), brightness: 1, alpha: 1)
        }
        lightColors.setObject(c, forKey: icon)
        return c
    }

    // MARK: - Icon + title

    private func drawContent(sunken: Bool) {
        let b = bounds
        let off: CGFloat = (sunken ? 1 : 0)
        if isOverflow { drawChevrons(off: off); return }
        // Win98 icon sits inside the button with a little margin (not edge-to-edge); XP = larger
        // icon per the UI-kit tab. Capped at the Quick Launch icon size so a tab icon is never
        // larger than those. Real macOS app icons (enlargeIcon) get a ~15% bump to offset their
        // built-in transparent padding so they read the same size as the themed tabs.
        let base: CGFloat = (style == .win98) ? (b.height - 6) : min(26, b.height - 2)
        var iconSz = min(base, maxIconSize)
        if enlargeIcon { iconSz = min(b.height - 2, iconSz * 1.15) }
        let u = style == .win98 ? unit : nil
        if let u {
            iconSz = 16 * u
            if enlargeIcon { iconSz = min(b.height - 2, iconSz * 1.15) }
        }
        let v = vista ? unit : nil   // Vista's bar: 16 and 12 at its own factor
        if let v { iconSz = 16 * v }
        let iconX = v.map { 6 * $0 + off } ?? u.map { 4 * $0 + off } ?? (style == .win98 ? 6 : 6) + off
        let iconY = (b.height - iconSz) / 2 - off
        var textX = iconX
        if let icon = icon {
            let iconRect = NSRect(x: iconX, y: iconY, width: iconSz, height: iconSz)
            icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            if style == .win7, let badge { DockBadgeArt.drawWin7Overlay(badge, over: iconRect) }
            textX = iconX + iconSz + (u.map { 2 * $0 } ?? 5)
        }
        let isWin98 = (style == .win98)
        // On a chosen glass colour only the lit button of the front window is light for certain.
        let onColour = style == .win7 && !vista && !isActive && AeroLook.current != nil
        let darkText = style == .win98 || (style == .win7 && !vista && !onColour)   // Win7 Superbar is light glass → dark text
        let luna = style == .winxp ? LunaPalette.current.map { sunken ? $0.taskActive.text : $0.task.text } : nil
        let color: NSColor = flashesSelected ? Win98Scheme.activeTitleTextColor() ?? .white : darkText ? .black : luna.map { .fromRGB($0) } ?? .white
        let fsize: CGFloat = v.map { 12 * $0 } ?? u.map { 11 * $0 } ?? (isWin98 ? 13 : 12)
        let fontName = (style == .win7) ? "Segoe UI" : "Tahoma"   // Win7 uses Segoe UI
        let font = v != nil ? VistaTaskbar.font(fsize) : NSFont(name: fontName, size: fsize)
            ?? NSFont.systemFont(ofSize: fsize, weight: isWin98 ? .regular : .semibold)
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
        if style == .winxp, luna == nil || luna == 0xFFFFFF {   // white XP text needs a dark shadow; dark glass/98 text does not
            let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.5)
            sh.shadowOffset = NSSize(width: 0, height: -1); attrs[.shadow] = sh
        }
        if vista { attrs[.shadow] = AeroLook.trayShadow }
        if onColour { attrs[.shadow] = AeroLook.trayShadow }
        if let u {
            // 98: the label's baseline 15 below the button's top, cut with "..." before the bevel; bold when active.
            let scale = window?.backingScaleFactor ?? 2
            let px = Win9xText.pixel(u, scale: scale)
            let fit = Win9xText.fitted(title, bold: isActive, maxWidth: Int((b.width - textX - 3 * u - off) / px))
            Win9xText.draw(fit, bold: isActive, color: color, x: textX, baselineY: b.maxY - 15 * u - off, pixel: px, scale: scale)
            return
        }
        let th = font.ascender - font.descender
        let textRect = NSRect(x: textX, y: v != nil ? b.midY - font.capHeight / 2 + font.ascender - th - 2 - off : (b.height - th) / 2 - off,
                              width: max(0, b.width - textX - 5 - off - (isGroup ? 12 : 0)), height: th + 2)
        (title as NSString).draw(in: textRect, withAttributes: attrs)
        if isGroup {   // the small arrow of a program's windows together
            let a = NSBezierPath(), x = b.maxX - 10 - off, y = b.midY - off
            a.move(to: NSPoint(x: x - 3.5, y: y + 2)); a.line(to: NSPoint(x: x + 3.5, y: y + 2)); a.line(to: NSPoint(x: x, y: y - 2)); a.close()
            color.setFill(); a.fill()
        }
    }

    /// », two dark chevrons 2 Windows pixels thick and 7 tall, centred, one pixel down-right when pressed.
    private func drawChevrons(off: CGFloat) {
        let u = unit ?? 1
        let scale = window?.backingScaleFactor ?? 2
        let p = Win9xText.devicePixel(u, scale: scale)
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        let x0 = snap((bounds.width - 9 * p) / 2 + off), top = snap((bounds.height + 7 * p) / 2 - off)
        (vista ? NSColor.white : .black).setFill()
        for chevron in 0..<2 {
            for r in 0..<7 {
                let d = CGFloat(3 - abs(r - 3)) + CGFloat(chevron * 4)
                NSRect(x: x0 + d * p, y: top - CGFloat(r + 1) * p, width: 2 * p, height: p).fill()
            }
        }
    }
}

/// The right-click menu of a taskbar button, as each Windows had it. 95 to XP: the window's own
/// system menu (Restore, Minimize, Maximize, Close). Windows 7: the jump list's foot, the program
/// to open, pin or unpin and the window to close. Every window command goes through
/// Accessibility, off the main thread.
enum TaskButtonMenu {
    static func make(style: TaskButtonView.Style, window: AXUIElement?, bundleID: String, windows: [AXUIElement] = [], own: TaskButtonView.Own? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let name = app?.localizedName ?? bundleID
        func item(_ title: String, enabled: Bool = true, bold: Bool = false, _ run: @escaping () -> Void) {
            let i = ClosureMenuItem(title: title, run: run)
            i.isEnabled = enabled
            if bold { i.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)]) }
            menu.addItem(i)
        }
        if style == .win7 {
            // The jump list's foot: the program, pin or unpin, and its windows to close. A pin at
            // rest has no window; a program without Accessibility closes by quitting.
            let display = ExplorerController.name(for: bundleID) ?? app?.localizedName
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
                    FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
            item(display) { AppLauncher.launchOrActivate(bundleID: bundleID) }
            if bundleID == ExplorerController.finderBundleID || NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil {
                let pinned = AppManager.shared.apps.contains { $0.bundleID == bundleID }
                item(pinned ? "Unpin this program from taskbar" : "Pin this program to taskbar") {
                    if pinned { AppManager.shared.removeApp(bundleID: bundleID) } else { AppManager.shared.addApp(bundleID: bundleID) }
                }
            }
            let all = windows.isEmpty ? window.map { [$0] } ?? [] : windows
            if !all.isEmpty {
                menu.addItem(.separator())
                item(all.count > 1 ? "Close all windows" : "Close window") { all.forEach { press($0, kAXCloseButtonAttribute) } }
            } else if let app, MinimizedWindowTracker.shared.isLimited {
                menu.addItem(.separator())
                item("Close window") { app.terminate() }
            }
            return menu
        }
        if let own {
            let away = !own.window.isVisible
            item("Restore", enabled: away, own.restore)
            item("Minimize", enabled: !away && own.minimize != nil) { own.minimize?() }
            if let maximize = own.maximize { item("Maximize", maximize) }
            menu.addItem(.separator())
            item("Close", enabled: own.close != nil, bold: true) { own.close?() }
            return menu
        }
        guard let window else {
            // A program without Accessibility: only what can be done to the program, which is
            // hidden where its window would be minimised (as a click on the button does).
            let hidden = app?.isHidden == true
            item("Restore", enabled: hidden) { app?.unhide(); app?.activate() }
            item("Minimize", enabled: app != nil && !hidden) { app?.hide() }
            menu.addItem(.separator())
            item("Quit \(name)", enabled: app != nil) { app?.terminate() }
            return menu
        }
        let minimized = bool(window, kAXMinimizedAttribute)
        let buttons = available(window)
        switch style {
        case .win7: break
        case .win98, .winxp, .aqua:
            item("Restore", enabled: minimized) {
                TitleBarOverlayController.axQueue(for: window).async {
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                }
            }
            item("Minimize", enabled: !minimized && buttons.minimize) {
                guard !TitleBarOverlayController.shared.minimizeThroughBar(window) else { return }
                TitleBarOverlayController.axQueue(for: window).async {
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                }
            }
            item("Maximize", enabled: !minimized && buttons.zoom) {
                if !TitleBarOverlayController.shared.zoomThroughBar(window) { press(window, kAXZoomButtonAttribute) }
            }
            menu.addItem(.separator())
            item("Close", enabled: buttons.close, bold: true) { press(window, kAXCloseButtonAttribute) }
        }
        return menu
    }

    static func press(_ window: AXUIElement, _ button: String) {
        TitleBarOverlayController.axQueue(for: window).async {
            var ref: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, button as CFString, &ref) == .success, let ref else { return }
            AXUIElementPerformAction(ref as! AXUIElement, kAXPressAction as CFString)
        }
    }

    /// Which of its three buttons the window has and lets be pressed: a dialog often has no
    /// minimise or zoom. All of them where the program does not answer in time.
    private static func available(_ window: AXUIElement) -> (minimize: Bool, zoom: Bool, close: Bool) {
        AXUIElementSetMessagingTimeout(window, 0.3)
        var hung = false
        func has(_ button: String) -> Bool {
            guard !hung else { return true }
            var ref: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(window, button as CFString, &ref)
            if result == .cannotComplete { hung = true; return true }
            guard result == .success, let ref else { return false }
            return bool(ref as! AXUIElement, kAXEnabledAttribute)
        }
        return (has(kAXMinimizeButtonAttribute), has(kAXZoomButtonAttribute), has(kAXCloseButtonAttribute))
    }

    /// Read on the click, so with a short timeout: a hung app must not hold the taskbar.
    private static func bool(_ e: AXUIElement, _ attr: String) -> Bool {
        AXUIElementSetMessagingTimeout(e, 0.3)
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success && (v as? Bool) == true
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
