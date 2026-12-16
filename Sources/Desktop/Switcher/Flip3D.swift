import AppKit
import ScreenCaptureKit

/// Flip 3D, Vista's and 7's Win+Tab (Lastenheft 64a, W02): the windows as a perspective stack over
/// the desktop, the front one at the lower right and each further one up and to the left, all
/// hanging from their left edges, every
/// window at its own size and shape. Each press turns the stack by one, letting go takes the front
/// one. Real pictures only: without glass or Screen Recording the switcher shows Flip instead,
/// never a made-up 3D of icons.
struct Flip3DLayout {
    let screen: NSSize
    let count: Int
    /// One common scale, so the largest window fills about half the screen and sizes stay relative.
    static func scale(for sizes: [NSSize], screen: NSSize) -> CGFloat {
        let w = sizes.map(\.width).max() ?? 1, h = sizes.map(\.height).max() ?? 1
        return min(1, screen.width * 0.5 / max(w, 1), screen.height * 0.6 / max(h, 1))
    }
    /// Where the window `depth` places behind the front one is seen, off Vista-17-589: every card
    /// hangs from the middle of its left edge, the front one's at 48 % across and 40 % up, each
    /// further one 9.4 % left and 7.8 % up, so a small window behind a large one still shows its
    /// left part. `z` is its depth.
    func seen(depth d: Int) -> (x: CGFloat, y: CGFloat, z: CGFloat) {
        let step = min(1, 5 / CGFloat(max(count - 1, 1)))   // many windows close up so the last stays on screen
        let k = CGFloat(d) * step
        return (screen.width * (0.48 - 0.094 * k), screen.height * (0.40 + 0.078 * k), -screen.width * 0.12 * k)
    }
    /// The same point before the stage's perspective (m34 = -1 / (0.85 width)) pulls it to the middle.
    func place(depth d: Int) -> (x: CGFloat, y: CGFloat, z: CGFloat) {
        let a = seen(depth: d), f = 1 - a.z / (screen.width * Self.eye)
        return (screen.width / 2 + (a.x - screen.width / 2) * f, screen.height / 2 + (a.y - screen.height / 2) * f, a.z)
    }
    static let eye: CGFloat = 0.85
    /// The corners of a card `size` (already scaled) at `depth` as seen, turned and in perspective as
    /// the stage draws it: what a click hits.
    func outline(depth d: Int, size: NSSize) -> [CGPoint] {
        let at = place(depth: d), c = cos(Self.angle), s = sin(Self.angle)
        return [CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)].map { q in
            let x = at.x + q.x * c, y = at.y + q.y - size.height / 2, z = at.z - q.x * s
            let f = 1 - z / (screen.width * Self.eye)
            return CGPoint(x: screen.width / 2 + (x - screen.width / 2) / f, y: screen.height / 2 + (y - screen.height / 2) / f)
        }
    }
    /// Whether `p` lies inside the convex `quad`.
    static func contains(_ quad: [CGPoint], _ p: CGPoint) -> Bool {
        let sides = quad.indices.map { i -> CGFloat in
            let a = quad[i], b = quad[(i + 1) % quad.count]
            return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
        }
        return sides.allSatisfy { $0 >= 0 } || sides.allSatisfy { $0 <= 0 }
    }
    static let angle: CGFloat = 0.62   // radians about the vertical axis, the right edge further away
}

enum Flip3D {
    /// Flip 3D needs Aero's glass and pictures it may take.
    static var available: Bool { (AeroLook.current?.glass ?? false) && CGPreflightScreenCaptureAccess() }

    /// Vista's Quick Launch button Switch between windows: the stack that stays open, as Ctrl+Win+Tab.
    static func openSticky() { CoolSwitch.shared.press(backward: false, style: .flip3D, sticky: true) }

    /// Its icon, drawn: three glass-framed windows turned away, stepping up to the left as Flip 3D
    /// stacks them, the front one largest. No Microsoft artwork is shipped for it.
    static func quickLaunchIcon(size s: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            // (left, centre height, left height, width) in icon units, back to front.
            for (x0, cy, h, w) in [(0.05, 0.63, 0.46, 0.46), (0.20, 0.53, 0.56, 0.52), (0.36, 0.42, 0.66, 0.58)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                func pt(_ u: CGFloat, _ v: CGFloat) -> NSPoint {   // u across, v up, the right edge 25 % shorter
                    let half = h / 2 * (1 - 0.25 * u)
                    return NSPoint(x: (x0 + u * w) * s, y: (cy + (v - 0.5) * 2 * half) * s)
                }
                func quad(_ u0: CGFloat, _ v0: CGFloat, _ u1: CGFloat, _ v1: CGFloat) -> NSBezierPath {
                    let p = NSBezierPath(); p.move(to: pt(u0, v0)); p.line(to: pt(u1, v0)); p.line(to: pt(u1, v1)); p.line(to: pt(u0, v1)); p.close()
                    return p
                }
                let frame = quad(0, 0, 1, 1)
                NSGradient(starting: .fromHex("#2D6FB5"), ending: .fromHex("#A9DBF5"))?.draw(in: frame, angle: 90)
                let content = quad(0.09, 0.1, 0.91, 0.76)
                NSColor.white.setFill(); content.fill()
                NSColor.fromHex("#1B3E66").setStroke(); frame.lineWidth = max(0.5, s / 40); frame.stroke()
                NSColor.fromHex("#5F8DB8").setStroke(); content.lineWidth = max(0.5, s / 64); content.stroke()
            }
            return true
        }
    }

    /// What lies under every window on `screen`: the desktop picture, the desktop icons and the gadgets.
    static func ground(_ screen: NSScreen) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) })
        else { return nil }
        let gadgets = AeroPeek.gadgets
        let cfg = SCStreamConfiguration()
        cfg.width = Int(screen.frame.width * screen.backingScaleFactor); cfg.height = Int(screen.frame.height * screen.backingScaleFactor)
        cfg.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, including: content.windows.filter { $0.windowLayer < 0 || gadgets.contains($0.windowID) }),
                                                           configuration: cfg)
    }
}

/// The full-screen scene: the desktop behind, a layer per target in perspective.
final class Flip3DView: NSView {
    private let targets: [MinimizedWindowTracker.Entry]
    private var cards: [CALayer] = []
    private var sizes: [NSSize]
    private let stage = CALayer()
    private var front = 0
    /// A turn of the stack (true: back), and a click on a card (nil: on none).
    var onTurn: ((Bool) -> Void)?
    var onPick: ((Int?) -> Void)?
    private var wheel: CGFloat = 0

    init(targets: [MinimizedWindowTracker.Entry], screen: NSScreen) {
        self.targets = targets
        sizes = targets.map { t in
            CoolSwitch.isDesktop(t) ? screen.frame.size : (WorkAreaKeeper.frame(of: t.window)?.size ?? NSSize(width: 800, height: 600))
        }
        super.init(frame: NSRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        stage.frame = bounds
        var p = CATransform3DIdentity; p.m34 = -1 / (bounds.width * Flip3DLayout.eye)
        stage.sublayerTransform = p
        layer?.addSublayer(stage)
        cards = targets.map { _ in
            let c = CALayer()
            c.contentsGravity = .resize
            c.borderColor = NSColor.black.withAlphaComponent(0.35).cgColor
            c.borderWidth = 1
            c.isDoubleSided = false
            c.anchorPoint = CGPoint(x: 0, y: 0.5)   // hangs from its left edge as in Vista
            stage.addSublayer(c)
            return c
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        arrange(animated: false)
        load(screen)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func select(_ i: Int) {
        front = i
        arrange(animated: true)
        if targets.indices.contains(i) { NSAccessibility.post(element: self, notification: .announcementRequested,
                                                              userInfo: [.announcement: CoolSwitch.title(targets[i]), .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onPick?(target(at: convert(event.locationInWindow, from: nil))) }
    /// A wheel turns the stack a window a notch (down brings the next one forward, as Tab), a
    /// trackpad one every 20 points; its coasting after the fingers lift does not turn it.
    override func scrollWheel(with event: NSEvent) {
        guard event.momentumPhase.isEmpty else { return }
        guard event.hasPreciseScrollingDeltas else {
            if event.scrollingDeltaY != 0 { onTurn?(event.scrollingDeltaY > 0) }
            return
        }
        wheel += event.scrollingDeltaY / 20
        while abs(wheel) >= 1 { onTurn?(wheel > 0); wheel -= wheel > 0 ? 1 : -1 }
    }
    /// The frontmost card under `p`.
    func target(at p: NSPoint) -> Int? {
        let n = targets.count, layout = Flip3DLayout(screen: bounds.size, count: n), s = Flip3DLayout.scale(for: sizes, screen: bounds.size)
        return (0..<n).map { (front + $0) % n }.first { i in
            Flip3DLayout.contains(layout.outline(depth: (i - front + n) % n, size: NSSize(width: sizes[i].width * s, height: sizes[i].height * s)), p)
        }
    }

    private func arrange(animated: Bool) {
        let n = targets.count
        let layout = Flip3DLayout(screen: bounds.size, count: n)
        let s = Flip3DLayout.scale(for: sizes, screen: bounds.size)
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.25 : 0)
        CATransaction.setDisableActions(!animated)
        for (i, c) in cards.enumerated() {
            let d = (i - front + n) % n
            let at = layout.place(depth: d)
            c.bounds = CGRect(x: 0, y: 0, width: sizes[i].width * s, height: sizes[i].height * s)
            c.position = CGPoint(x: at.x, y: at.y)
            c.zPosition = at.z
            c.transform = CATransform3DMakeRotation(Flip3DLayout.angle, 0, 1, 0)
        }
        CATransaction.commit()
    }

    /// The desktop behind and in its own card, each window's still as it comes in.
    private func load(_ screen: NSScreen) {
        let wanted = Dictionary(targets.enumerated().compactMap { i, t in t.wid == 0 ? nil : (t.wid, i) }, uniquingKeysWith: { a, _ in a })
        let desk = targets.firstIndex(where: CoolSwitch.isDesktop)
        let scale = screen.backingScaleFactor
        let maxSide = max(screen.frame.width, screen.frame.height) * 0.6
        Task { [weak self] in
            if let g = await Flip3D.ground(screen) {
                await MainActor.run {
                    self?.layer?.contents = g
                    if let desk { self?.cards[desk].contents = g }
                }
            }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
            for w in content.windows {
                guard let i = wanted[w.windowID] else { continue }
                let f = min(1, maxSide / max(w.frame.width, w.frame.height))
                guard let img = await ScreenCaptureManager.captureThumbnail(w, points: NSSize(width: w.frame.width * f, height: w.frame.height * f), scale: scale)
                else { continue }
                await MainActor.run { self?.cards[i].contents = img.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            }
        }
    }
}
