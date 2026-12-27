import AppKit
import CoreImage
import ScreenCaptureKit

/// Windows XP's "Turn off computer" and "Log Off Windows": the question XP's Start menu asks before
/// it leaves the session. Size, places and the fade behind it are Bevel95's measurements of XP SP3
/// (docs/theme-spec.md there); everything is drawn here. Only a click on one of the three pictures,
/// or a key pressed on it, does anything: Cancel has the focus, and Escape or another program
/// coming to the front cancels too.
final class XPSessionDialog {
    enum Kind {
        case turnOff, logOff
        var title: String { self == .turnOff ? "Turn off computer" : "Log Off Windows" }
        /// Left to right, with XP's own words.
        var choices: [(command: SessionCommand, label: String)] {
            self == .turnOff ? [(.sleep, "Stand By"), (.shutDown, "Turn Off"), (.restart, "Restart")]
                             : [(.switchUser, "Switch User"), (.logOff, "Log Off")]
        }
        /// The left edges of the 33-point pictures.
        var places: [CGFloat] { self == .turnOff ? [55, 141, 226] : [84, 199] }
    }

    static let shared = XPSessionDialog()
    static let size = NSSize(width: 314, height: 200)
    /// Over the taskbar and the menus, under a shader (28), which then shades the window as well.
    private static let level = NSWindow.Level(rawValue: 27)
    private var panel: NSPanel?
    private var dims: [(panel: NSPanel, gray: CALayer)] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var generation = 0
    var isVisible: Bool { panel != nil }
    private(set) var view: XPSessionView?

    func show(_ kind: Kind) {
        close()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let v = XPAqua.isOn ? AquaSessionView(kind: kind) : XPSessionView(kind: kind)
        let size = v.frame.size
        v.onChoose = { [weak self] c in
            guard c.unavailable == nil else { return }
            self?.close()
            SessionCommand.perform(c)
        }
        v.onCancel = { [weak self] in self?.close() }
        let p = KeyableWidgetPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = Self.level
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.hasShadow = XPAqua.isOn && !XPBeOS.isOn
        if XPAqua.isOn { p.isOpaque = false; p.backgroundColor = .clear }
        p.title = kind.title
        p.contentView = v
        // In the middle across and a third of the way down.
        let f = screen.frame
        p.setFrameOrigin(NSPoint(x: (f.midX - size.width / 2).rounded(), y: (f.maxY - (f.height - size.height) / 3 - size.height).rounded()))
        panel = p; view = v
        watch()
        #if DEBUG
        if NSClassFromString("XCTestCase") != nil { return }   // tests leave the user's screen alone
        #endif
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(v)
        if !XPAqua.isOn { fade() }   // the screen turning gray is Luna's
    }

    func close() {
        generation += 1
        timer?.invalidate(); timer = nil
        observers.forEach { $0.0.removeObserver($0.1) }; observers = []
        dims.forEach { $0.panel.orderOut(nil) }; dims = []
        panel?.orderOut(nil); panel = nil; view = nil
    }

    /// Nobody is left with a picture of the screen in front of the real one.
    private func watch() {
        func on(_ c: NotificationCenter, _ n: Notification.Name, _ body: @escaping (Notification) -> Void) {
            observers.append((c, c.addObserver(forName: n, object: nil, queue: .main, using: body)))
        }
        let ws = NSWorkspace.shared.notificationCenter
        on(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != getpid() { self?.close() }
        }
        on(ws, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.close() }
        on(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in self?.close() }
    }

    // MARK: - The screen goes gray

    /// XP kept the colours for 1.65 s, then took 16 steps of 250 ms toward gray.
    static let fadeDelay = 1.65, fadeStep = 0.25, fadeSteps = 16
    /// How much of the gray picture lies over the coloured one after `step` steps: each step keeps 213/256.
    static func gray(after step: Int) -> Double { 1 - pow(213.0 / 256, Double(min(max(step, 0), fadeSteps))) }

    /// A still of each display in front of it, turning gray. Without the Screen Recording permission
    /// the screen stays as it is.
    private func fade() {
        guard CGPreflightScreenCaptureAccess() else { return }
        let gen = generation
        Task { @MainActor in
            var stills: [(NSScreen, CGImage, CGImage)] = []
            for s in NSScreen.screens {
                guard let still = await Self.still(of: s), let gray = Self.gray(still) else { return }
                stills.append((s, still, gray))
            }
            guard gen == self.generation, let dialog = self.panel else { return }
            for (s, still, gray) in stills { self.cover(s, still, gray, under: dialog) }
            let began = Date()
            let t = Timer(timeInterval: Self.fadeStep, repeats: true) { [weak self] t in
                let step = Int((Date().timeIntervalSince(began) - Self.fadeDelay) / Self.fadeStep) + 1
                CATransaction.begin(); CATransaction.setDisableActions(true)
                self?.dims.forEach { $0.gray.opacity = Float(Self.gray(after: step)) }
                CATransaction.commit()
                if step >= Self.fadeSteps { t.invalidate() }
            }
            RunLoop.main.add(t, forMode: .common)
            self.timer = t
        }
    }

    private func cover(_ s: NSScreen, _ still: CGImage, _ gray: CGImage, under dialog: NSPanel) {
        let p = NSPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = Self.level
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.setAccessibilityElement(false)
        let v = NSView(frame: NSRect(origin: .zero, size: s.frame.size))
        v.wantsLayer = true
        let layers = [still, gray].map { img -> CALayer in
            let l = CALayer()
            l.frame = v.bounds; l.contents = img; l.contentsScale = s.backingScaleFactor
            v.layer?.addSublayer(l)
            return l
        }
        layers[1].opacity = 0
        p.contentView = v
        p.setFrame(s.frame, display: false)
        p.order(.below, relativeTo: dialog.windowNumber)
        dims.append((p, layers[1]))
    }

    /// The display as it is under this window: a shader above takes its own picture of the result.
    @MainActor private static func still(of screen: NSScreen) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { return nil }
        let c = SCStreamConfiguration()
        c.width = Int(screen.frame.width * screen.backingScaleFactor); c.height = Int(screen.frame.height * screen.backingScaleFactor)
        c.showsCursor = false
        let above = content.windows.filter { $0.windowLayer >= level.rawValue }
        return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: above), configuration: c)
    }

    /// XP's gray weighs red and blue the other way round, and ends a little darker than white.
    static func gray(_ img: CGImage) -> CGImage? {
        let w = CIVector(x: 0.066, y: 0.669, z: 0.199)
        let out = CIImage(cgImage: img).applyingFilter("CIColorMatrix", parameters: ["inputRVector": w, "inputGVector": w, "inputBVector": w])
        // On the values as they are stored, as XP did.
        let raw = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
        return raw.createCGImage(out, from: out.extent, format: .BGRA8, colorSpace: img.colorSpace)
    }
}

/// The window itself: the dark blue bands, the lit middle, the pictures with their words and Cancel.
class XPSessionView: NSView {
    let kind: XPSessionDialog.Kind
    var onChoose: ((SessionCommand) -> Void)?
    var onCancel: (() -> Void)?
    fileprivate(set) var buttons: [XPSessionButton] = []
    /// Cancel first, so that Return alone leaves everything as it is.
    private(set) var focus = 0
    /// XP showed the focus once a key was used.
    private(set) var showsFocus = false

    init(kind: XPSessionDialog.Kind) {
        self.kind = kind
        super.init(frame: NSRect(origin: .zero, size: XPSessionDialog.size))
        addButtons()
        focus = buttons.count - 1
        buttons.forEach(addSubview)
        setAccessibilityRole(.group)
        setAccessibilityLabel(kind.title)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The choices left to right, Cancel last.
    fileprivate func addButtons() {
        for (c, x) in zip(kind.choices, kind.places) {
            let b = XPSessionButton(frame: NSRect(x: x - 22, y: 79, width: 77, height: 58), command: c.command, label: c.label)
            b.onPress = { [weak self] in self?.onChoose?(c.command) }
            buttons.append(b)
        }
        let cancel = XPSessionButton(frame: NSRect(x: 243, y: 168, width: 60, height: 20), command: nil, label: "Cancel")
        cancel.onPress = { [weak self] in self?.onCancel?() }
        buttons.append(cancel)
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func move(_ by: Int) {
        // What cannot be done is passed over.
        repeat { focus = (focus + by + buttons.count) % buttons.count } while !buttons[focus].isEnabled
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .control]).isEmpty else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: return onCancel?() ?? ()
        case 36, 76, 49: return event.isARepeat ? () : buttons[focus].press()
        case 48: move(event.modifierFlags.contains(.shift) ? -1 : 1)
        case 123, 126: move(-1)
        case 124, 125: move(1)
        default: return super.keyDown(with: event)
        }
        showsFocus = true
        for (i, b) in buttons.enumerated() { b.focused = i == focus }
        NSAccessibility.post(element: buttons[focus], notification: .focusedUIElementChanged)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        NSColor(srgbRed: 17 / 255, green: 50 / 255, blue: 147 / 255, alpha: 1).setFill(); b.fill()
        // The middle: lit from its upper edge, a little right of the centre.
        let mid = NSRect(x: 0, y: 42, width: b.width, height: 115)
        NSGraphicsContext.saveGraphicsState()
        mid.clip()
        NSColor(srgbRed: 101 / 255, green: 128 / 255, blue: 218 / 255, alpha: 1).setFill(); mid.fill()
        NSGradient(colors: [NSColor(srgbRed: 162 / 255, green: 184 / 255, blue: 243 / 255, alpha: 1),
                            NSColor(srgbRed: 144 / 255, green: 167 / 255, blue: 234 / 255, alpha: 1),
                            NSColor(srgbRed: 101 / 255, green: 128 / 255, blue: 218 / 255, alpha: 1)])?
            .draw(fromCenter: NSPoint(x: 182, y: 62), radius: 0, toCenter: NSPoint(x: 182, y: 62), radius: 190, options: [])
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors: [NSColor(srgbRed: 109 / 255, green: 135 / 255, blue: 220 / 255, alpha: 1),
                            NSColor(srgbRed: 193 / 255, green: 217 / 255, blue: 1, alpha: 1),
                            NSColor(srgbRed: 89 / 255, green: 117 / 255, blue: 200 / 255, alpha: 1)])?
            .draw(in: NSRect(x: 0, y: 42, width: b.width, height: 2), angle: 0)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.45); shadow.shadowOffset = NSSize(width: 1, height: -1); shadow.shadowBlurRadius = 1
        (kind.title as NSString).draw(at: NSPoint(x: 13, y: 10), withAttributes: [
            .font: NSFont(name: "Tahoma", size: 18) ?? NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.white, .shadow: shadow])
        Self.flag(in: NSRect(x: 270, y: 7, width: 32, height: 30))
        NSColor.black.setFill(); b.frame(withWidth: 1)
    }

    /// The waving four-colour flag.
    private static func flag(in r: NSRect) {
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint {   // x, y from 0 to 1 over the cloth, waved and leaning
            NSPoint(x: r.minX + r.width * (0.16 * (1 - y) + 0.84 * x), y: r.minY + r.height * (0.1 + 0.8 * y - 0.09 * sin(x * 2 * .pi)))
        }
        func pane(_ x0: CGFloat, _ y0: CGFloat, _ light: NSColor, _ dark: NSColor) {
            let p = NSBezierPath(), x1 = x0 + 0.47, y1 = y0 + 0.47, n = 12
            for i in 0...n { let q = at(x0 + (x1 - x0) * CGFloat(i) / CGFloat(n), y0); i == 0 ? p.move(to: q) : p.line(to: q) }
            for i in 0...n { p.line(to: at(x1 - (x1 - x0) * CGFloat(i) / CGFloat(n), y1)) }
            p.close()
            NSGradient(starting: light, ending: dark)?.draw(in: p, angle: 60)
        }
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        pane(0, 0, c(250, 150, 95), c(224, 70, 20))
        pane(0.53, 0, c(180, 235, 90), c(95, 170, 30))
        pane(0, 0.53, c(160, 190, 255), c(60, 105, 215))
        pane(0.53, 0.53, c(255, 225, 110), c(235, 165, 20))
    }
}

/// The same question on a window of 10.0 (Windows XP · Aqua, A01): one title bar, fine lines, push
/// buttons. Cancel is the lit one and has the focus, as in XP's.
final class AquaSessionView: XPSessionView {
    static let size = NSSize(width: 460, height: 172)
    override init(kind: XPSessionDialog.Kind) {
        super.init(kind: kind)
        setFrameSize(Self.size)
        setAccessibilityLabel(title)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var title: String { XPBeOS.isOn ? kind.title : kind == .turnOff ? "Shut Down" : "Log Out" }

    override fileprivate func addButtons() {
        // XP · BeOS keeps XP's words and their order.
        let places: [(SessionCommand?, String, CGFloat, CGFloat)] = XPBeOS.isOn
            ? (kind == .turnOff ? [(.sleep, "Stand By", 20, 92), (.shutDown, "Turn Off", 120, 92), (.restart, "Restart", 220, 92), (nil, "Cancel", 350, 92)]
                                : [(.switchUser, "Switch User", 20, 112), (.logOff, "Log Off", 140, 92), (nil, "Cancel", 350, 92)])
            : kind == .turnOff
            ? [(.sleep, "Sleep", 110, 82), (.restart, "Restart", 20, 86), (.shutDown, "Shut Down", 344, 98), (nil, "Cancel", 250, 90)]
            : [(.switchUser, "Switch User", 20, 112), (.logOff, "Log Out", 350, 92), (nil, "Cancel", 256, 90)]
        for (command, label, x, w) in places.sorted(by: { ($0.0 == nil ? 1 : 0, $0.2) < ($1.0 == nil ? 1 : 0, $1.2) }) {
            let b = XPSessionButton(frame: NSRect(x: x, y: 132, width: w, height: 26), command: command, label: label)
            b.aqua = true
            b.onPress = { [weak self] in if let command { self?.onChoose?(command) } else { self?.onCancel?() } }
            buttons.append(b)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if XPBeOS.isOn {
            BeLook.drawFrame(NSRect(x: 0, y: BeLook.tabHeight, width: bounds.width, height: bounds.height - BeLook.tabHeight), flipped: true)
            BeLook.drawHead(BeLook.head(width: bounds.width, title: title, icon: false, left: [], right: []), title: title, icon: nil, active: true, flipped: true, host: .xp)
            ThemeManager.shared.activeTheme?.iconResource(kind == .turnOff ? "shutdown.png" : "logoff.png").flatMap { XPAqua.icon(contentsOf: $0) }?
                .draw(in: NSRect(x: 22, y: 44, width: 48, height: 48), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                      hints: [.interpolation: NSImageInterpolation.high.rawValue])
            let ask = kind == .turnOff ? "What do you want the computer to do?" : "Are you sure you want to log off?"
            (ask as NSString).draw(in: NSRect(x: 88, y: 44, width: bounds.width - 108, height: 20), withAttributes: [.font: BeLook.font(14, bold: true), .foregroundColor: BeLook.ink])
            ((kind == .turnOff ? SessionCommand.shutDown : .logOff).question!.text as NSString)
                .draw(in: NSRect(x: 88, y: 68, width: bounds.width - 108, height: 56), withAttributes: [.font: BeLook.font(12), .foregroundColor: BeLook.ink])
            return
        }
        let bar = NSRect(x: 0, y: 0, width: bounds.width, height: AquaChrome.barHeight)
        NSGraphicsContext.saveGraphicsState()
        AquaChrome.outline(bounds, flipped: true).addClip()
        XPAqua.porcelain(in: bounds, flipped: true)
        NSGraphicsContext.restoreGraphicsState()
        AquaChrome.titleBar(bar, active: true, flipped: true)
        AquaChrome.title(title, bar: bar, active: true, flipped: true, minX: 0, maxX: bar.maxX)
        AquaChrome.edge.setStroke()
        let edge = AquaChrome.outline(bounds.insetBy(dx: 0.5, dy: 0.5), flipped: true); edge.lineWidth = 1; edge.stroke()
        if let icon = ThemeManager.shared.activeTheme?.iconResource(kind == .turnOff ? "systempreferences.png" : "finder.png").flatMap({ NSImage(contentsOf: $0) }) {
            icon.draw(in: NSRect(x: 22, y: 42, width: 48, height: 48), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                      hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        let text = NSRect(x: 88, y: 40, width: bounds.width - 108, height: 34)
        let question = kind == .turnOff ? "Are you sure you want to shut down your computer now?" : "Are you sure you want to quit all applications and log out now?"
        (question as NSString).draw(in: text, withAttributes: [.font: XPAqua.font(13, bold: true), .foregroundColor: XPAqua.ink])
        ((kind == .turnOff ? SessionCommand.shutDown : .logOff).question!.text as NSString)
            .draw(in: NSRect(x: 88, y: 76, width: text.width, height: 46), withAttributes: [.font: XPAqua.font(11), .foregroundColor: XPAqua.ink])
    }
}

/// One picture with its word under it, or Cancel (without a command).
final class XPSessionButton: NSView {
    let command: SessionCommand?
    let label: String
    var onPress: (() -> Void)?
    var focused = false { didSet { needsDisplay = true } }
    /// A push button of 10.0 instead of XP's picture.
    var aqua = false
    private var hot = false { didSet { if hot != oldValue { needsDisplay = true } } }
    private var pressed = false { didSet { if pressed != oldValue { needsDisplay = true } } }
    var isEnabled: Bool { command?.unavailable == nil }

    init(frame: NSRect, command: SessionCommand?, label: String) {
        self.command = command; self.label = label
        super.init(frame: frame)
        // What it does to the real Mac, or why it cannot.
        let says = command.flatMap { $0.unavailable ?? $0.question?.text }
        toolTip = says
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        setAccessibilityHelp(says)
        setAccessibilityEnabled(isEnabled)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func press() { if isEnabled { onPress?() } else { NSSound.beep() } }
    override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; onPress?(); return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }
    private func inside(_ e: NSEvent) -> Bool { bounds.contains(convert(e.locationInWindow, from: nil)) }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseDragged(with event: NSEvent) { pressed = inside(event) }
    override func mouseUp(with event: NSEvent) {
        let go = pressed && inside(event)
        pressed = false
        if go { press() }
    }

    override func draw(_ dirtyRect: NSRect) {
        if aqua { return drawAqua() }
        guard let command else { return drawCancel() }
        let tile = NSRect(x: 22, y: 2, width: 33, height: 33)
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1 : 0.45)
        NSGraphicsContext.current?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        drawTile(command, in: pressed && isEnabled ? tile.offsetBy(dx: 1, dy: 1) : tile)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Tahoma-Bold", size: 11) ?? NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.white]
        let w = (label as NSString).size(withAttributes: attrs)
        let at = NSRect(x: (bounds.midX - w.width / 2).rounded(), y: 41, width: w.width, height: w.height)
        (label as NSString).draw(at: at.origin, withAttributes: attrs)
        NSGraphicsContext.current?.cgContext.endTransparencyLayer()
        if focused { Self.dots(at.insetBy(dx: -2, dy: -1), .white) }
    }

    private func drawAqua() {
        let r = NSRect(x: 3, y: 3, width: bounds.width - 6, height: 20)
        if focused || (command == nil && !hot) {   // where Return goes: the soft blue ring
            let ring = NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: -1), xRadius: 11, yRadius: 11)
            NSColor.fromHex("#3F86DA").withAlphaComponent(focused ? 0.75 : 0).setStroke(); ring.lineWidth = 3; ring.stroke()
        }
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1 : 0.5)
        XPAqua.drawButton(in: r, pressed && isEnabled ? .pressed : command == nil ? .active : .rest, radius: 10, flipped: true)
        let attrs: [NSAttributedString.Key: Any] = [.font: XPAqua.font(), .foregroundColor: XPAqua.ink]
        let w = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: (r.midX - w.width / 2).rounded(), y: (r.midY - w.height / 2).rounded()), withAttributes: attrs)
    }

    private static func dots(_ r: NSRect, _ c: NSColor) {
        let p = NSBezierPath(rect: r.integral.insetBy(dx: 0.5, dy: 0.5))
        p.setLineDash([1, 1], count: 2, phase: 0)
        c.setStroke(); p.stroke()
    }

    private func drawCancel() {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        (pressed ? NSGradient(starting: c(209, 204, 193), ending: c(229, 228, 221)) : NSGradient(starting: c(255, 255, 255), ending: c(236, 235, 229)))?.draw(in: p, angle: 90)
        if hot && !pressed {   // Luna's orange light
            let l = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 2, yRadius: 2)
            l.lineWidth = 2; c(248, 179, 48).setStroke(); l.stroke()
        }
        c(0, 60, 116).setStroke(); p.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Tahoma", size: 11) ?? NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.black]
        let w = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: (bounds.midX - w.width / 2).rounded(), y: ((bounds.height - w.height) / 2).rounded()), withAttributes: attrs)
        if focused { Self.dots(bounds.insetBy(dx: 4, dy: 4), .black) }
    }

    /// The rounded plate in its colour with a white edge, and the white sign on it.
    private func drawTile(_ command: SessionCommand, in r: NSRect) {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        let (light, dark): (NSColor, NSColor)
        switch command {
        case .sleep: (light, dark) = (c(248, 205, 110), c(222, 146, 20))
        case .restart, .switchUser: (light, dark) = (c(120, 200, 100), c(28, 120, 28))
        case .logOff: (light, dark) = (c(240, 190, 90), c(196, 120, 16))
        default: (light, dark) = (c(244, 130, 95), c(200, 45, 15))
        }
        let edge = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
        NSColor.white.withAlphaComponent(0.9).setFill(); edge.fill()
        let face = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 3, yRadius: 3)
        NSGradient(starting: light, ending: dark)?.draw(in: face, angle: 60)
        if hot && isEnabled { NSColor.white.withAlphaComponent(0.22).setFill(); face.fill() }
        NSColor.white.set()
        let m = NSPoint(x: r.midX, y: r.midY)
        func line(_ pts: [NSPoint], _ width: CGFloat) {
            let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
            p.move(to: pts[0]); pts.dropFirst().forEach { p.line(to: $0) }; p.stroke()
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: m.x + x, y: m.y + y) }
        switch command {
        case .sleep:
            let p = NSBezierPath(); p.lineWidth = 2.5; p.lineCapStyle = .round
            p.appendArc(withCenter: pt(0, 1), radius: 8, startAngle: -55, endAngle: 235)
            p.stroke()
            line([pt(0, -9), pt(0, 0)], 2.5)
        case .restart:
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                line([pt(5 * cos(a), 5 * sin(a)), pt(10 * cos(a), 10 * sin(a))], 2.5)
            }
        case .switchUser:
            for s in [CGFloat(-1), 1] {
                line([pt(-8 * s, 4.5 * s), pt(8 * s, 4.5 * s)], 2.5)
                line([pt(4 * s, 0.5 * s), pt(8 * s, 4.5 * s), pt(4 * s, 8.5 * s)], 2.5)
            }
        case .logOff:
            let ring = NSBezierPath(ovalIn: NSRect(x: m.x - 1, y: m.y - 10, width: 11, height: 11)); ring.lineWidth = 2.5; ring.stroke()
            line([pt(0.5, -0.5), pt(-9, 9)], 2.5)
            line([pt(-8, 8), pt(-5, 10.5)], 2.5)
            line([pt(-5, 5), pt(-2.5, 7.5)], 2.5)
        default:
            let ring = NSBezierPath(ovalIn: NSRect(x: m.x - 9.5, y: m.y - 9.5, width: 19, height: 19)); ring.lineWidth = 2.5; ring.stroke()
            line([pt(0, -4), pt(0, 4)], 2.5)
        }
    }
}
