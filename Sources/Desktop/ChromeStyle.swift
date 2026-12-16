import AppKit

// MARK: - Shared retro window-chrome model
//
// A single value type (`ChromeStyle`) describes a theme's title-bar metrics + look, and a
// small `ChromeButtonTracker` value gives every native chrome view uniform hover/pressed
// state handling. This replaces the per-view hardcoding in `WebAppChromeView` and the
// `BeOSTVChrome` views, and it is where the fidelity work (XP.css glyphs, classic.css
// bevel values) lands.
//
// The model is deliberately Codable-ready but NOT yet driven by `theme.json` — the factory
// below returns hardcoded styles keyed off `RetroFrameTheme.key()`. See the documented hook
// on `ChromeStyle` for the future theme-bundle path (mirrors `DockThemeConfig`).

/// Which window control a hit region / glyph represents.
enum ChromeButtonKind {
    case close, minimize, maximize, restore, collapse, zoom, back, forward
    /// AmigaOS: the front window goes to the back, any other comes to the front.
    case depth
}

/// Interaction state a button renders in.
enum ChromeButtonState {
    case normal, hovered, pressed, disabled
}

/// Side the control cluster sits on. Classic Mac = close LEFT; Windows = RIGHT.
enum ChromeButtonSide {
    case left, right
}

/// How a button's glyph is produced.
enum ChromeButtonRender: Equatable {
    /// Hand-drawn via Core Graphics (Win98 bevel, Platinum box).
    case native
    /// Pre-rendered PNGs in `Resources/Chrome/<dir>/`, e.g. `close.png`, `close-hover.png`,
    /// `close-active.png` (+ optional `-disabled`, `@2x`). Resolved by `ChromeAssets`.
    case asset(dir: String, base: String)
}

/// One caption button's identity + look. Metrics (rects) are resolved by the view; this is
/// the *default composition* for a style. A view may override interactivity when it registers
/// hit regions (e.g. the TV XP chrome wires up functional min/max, while the WebApp XP chrome
/// keeps them decorative).
struct ChromeButton {
    var kind: ChromeButtonKind
    /// `false` → purely decorative (Win98/XP min/max on a fixed-size window): no hit region,
    /// rendered muted so it does not read as clickable.
    var interactive: Bool
    var render: ChromeButtonRender

    init(_ kind: ChromeButtonKind, interactive: Bool = true, render: ChromeButtonRender = .native) {
        self.kind = kind
        self.interactive = interactive
        self.render = render
    }
}

/// A gradient as ordered (color, location) stops, drawn at `angle` degrees.
struct ChromeGradient {
    var stops: [(color: NSColor, location: CGFloat)]
    var angle: CGFloat = -90

    func nsGradient() -> NSGradient? {
        let colors = stops.map { $0.color }
        let locations = stops.map { $0.location }
        return NSGradient(colors: colors, atLocations: locations, colorSpace: .deviceRGB)
    }

    func draw(in rect: NSRect) {
        nsGradient()?.draw(in: NSBezierPath(rect: rect), angle: angle)
    }

    func draw(in path: NSBezierPath) {
        nsGradient()?.draw(in: path, angle: angle)
    }
}

/// Per-theme title-bar metrics + look. One value describes an entire chrome family so the
/// WebApp window and the TV window finally share identical numbers.
struct ChromeStyle {
    // Metrics
    var titleHeight: CGFloat
    var windowBorder: CGFloat          // XP 4, Win98 pad 4, Mac classic 0
    var buttonSize: NSSize             // XP 21×19, Win98 20×18, Mac classic 11×11
    var buttonSpacing: CGFloat         // gap between buttons in the cluster
    var buttonInset: CGFloat           // gap from window edge to the first (outermost) button
    var cornerRadius: CGFloat          // XP 8, others 0
    var buttonSide: ChromeButtonSide

    // Title text
    var titleFont: NSFont
    var titleColor: NSColor
    var titleShadow: Bool
    var titleAlignment: NSTextAlignment    // Mac classic = .center

    // Surfaces
    var windowFill: NSColor
    var captionGradient: ChromeGradient?   // nil → flat `captionFill`
    var captionFill: NSColor?

    /// Buttons in cluster order, outermost (window edge) → inward. Back/forward nav is handled
    /// separately by the view.
    var buttons: [ChromeButton]

    // Windows 3D bevel colours (Win98). nil → the draw path's built-in literals. Fed by a
    // theme's `chromeColors` scheme so Win98 Plus! themes recolour the button/window bevels.
    var bevelHilight: NSColor? = nil    // lightest edge (ButtonHilight)
    var bevelLight: NSColor? = nil      // ButtonLight
    var bevelShadow: NSColor? = nil     // ButtonShadow
    var bevelDkShadow: NSColor? = nil   // darkest edge (ButtonDkShadow)

    // Hook for the future theme-bundle path — build a style from a decoded theme.json blob.
    // Intentionally unused today; the factory below is the source of truth.
    // init?(config: ChromeStyleConfig, themeBundle: URL) { ... }
}

// MARK: - Factory (RetroFrameTheme.key() → ChromeStyle)

/// Central map from the active theme key to a concrete `ChromeStyle`. Hardcoded for now.
/// Returns `nil` for keys without a modelled style so callers fall back to their legacy
/// draw path.
enum ChromeStyleFactory {

    static func style(forThemeKey key: String) -> ChromeStyle? {
        switch key {
        case "winxp":  return xp()
        case "win7":   return win7()         // Windows 7 Aero glass (7.css recipe)
        case "macos9": return macClassic()   // Mac OS 9 Platinum
        case "macos6": return system6()      // authentic 1-bit System 6 (System6Chrome)
        case "system7": return system7()     // System 7.1 (System7Chrome)
        case "win98":  return win98()
        case "nextstep": return nextstep()
        case "snowleopard": return snowLeopard()
        default:       return nil
        }
    }

    // NeXTSTEP: black key-window title bar, white CENTERED Helvetica-Bold title, square corners.
    // Buttons sit on BOTH sides (miniaturize left, close right), which the generic `buttonSide`
    // layout can't express — `WebAppChromeView.drawNextstep` places them explicitly. Metrics only.
    static func nextstep() -> ChromeStyle {
        return ChromeStyle(
            titleHeight: 22, windowBorder: 2,
            buttonSize: NSSize(width: 16, height: 16), buttonSpacing: 0, buttonInset: 3,
            cornerRadius: 0, buttonSide: .right,
            titleFont: NeXTChrome.titleFont(13), titleColor: .white, titleShadow: false,
            titleAlignment: .center,
            windowFill: NeXTChrome.face, captionGradient: nil, captionFill: NeXTChrome.black,
            buttons: [ ChromeButton(.close, interactive: true, render: .native) ])
    }

    // Mac OS X 10.6 Snow Leopard (and 10.8, whose title bar is the same flat grey). This is
    // deliberately NOT the `macosx` Cheetah style: 10.6 dropped the pinstripes, the gel domes and
    // the candy scrollbars for a flat unified caption. Traffic lights sit LEFT, small and matte,
    // and their glyphs only appear while the pointer is over the cluster — `drawSnowLeopard`
    // handles that, since the tracker is per-button and 10.6 lights up all three together.
    static func snowLeopard() -> ChromeStyle {
        let font = SnowLeopardChrome.titleFont
        // Measured 10.6 caption: DARK at the top (#A8A8A8) falling to light (#CFCFCF); 10.9's is
        // lighter. Drawing happens in SnowLeopardChrome; this is only for callers that read the model.
        let lion = SnowLeopardChrome.lionBarActive
        let caption = SnowLeopardChrome.lion
            ? ChromeGradient(stops: [(lion[1].1, 0.0), (lion[0].1, 1.0)], angle: -90)
            : ChromeGradient(stops: [
                (NSColor(srgbRed: 0.659, green: 0.659, blue: 0.659, alpha: 1), 0.0),
                (NSColor(srgbRed: 0.812, green: 0.812, blue: 0.812, alpha: 1), 1.0),
            ], angle: -90)
        return ChromeStyle(
            titleHeight: SnowLeopardChrome.barH, windowBorder: 1,
            buttonSize: NSSize(width: SnowLeopardChrome.lightD, height: SnowLeopardChrome.lightD),
            buttonSpacing: SnowLeopardChrome.lightGap, buttonInset: SnowLeopardChrome.lightInset,
            cornerRadius: MavericksLook.isActive ? 4 : 5, buttonSide: .left,
            titleFont: font,
            titleColor: NSColor(srgbRed: 0.247, green: 0.247, blue: 0.247, alpha: 1),
            titleShadow: true, titleAlignment: .center,
            windowFill: NSColor(srgbRed: 0.929, green: 0.929, blue: 0.929, alpha: 1),
            captionGradient: caption, captionFill: nil,
            buttons: [
                ChromeButton(.close, interactive: true, render: .native),
                ChromeButton(.collapse, interactive: true, render: .native),
                ChromeButton(.zoom, interactive: true, render: .native),
            ])
    }

    // Windows 7 Aero glass. Values derived from 7.css (MIT, © Khang Nguyen Duy): the title bar
    // is the #4580c4 glass with a top highlight band; the caption pill sits top-right with a red
    // Close and cyan-glow hover. Title text is BLACK with a white glow for legibility on glass.
    // Drawn natively in `WebAppChromeView.drawWin7` — like XP, min/max are decorative on a
    // fixed-size web-app window, so only Close carries a hit region.
    static func win7() -> ChromeStyle {
        // Left→right sheen over the Aero base (`--w7-w-grad`): white / dark / white.
        let caption = ChromeGradient(stops: [
            (NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.40), 0.0),
            (NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.10), 0.5),
            (NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.20), 1.0),
        ], angle: 0)
        let font = NSFont(name: "Segoe UI", size: 13)
            ?? NSFont(name: "Tahoma", size: 13) ?? .systemFont(ofSize: 13)
        return ChromeStyle(
            titleHeight: 30, windowBorder: 4,
            buttonSize: NSSize(width: 29, height: 19), buttonSpacing: 0, buttonInset: 6,
            cornerRadius: 6, buttonSide: .right,
            titleFont: font, titleColor: .black, titleShadow: true, titleAlignment: .left,
            windowFill: NSColor(srgbRed: 0.271, green: 0.502, blue: 0.769, alpha: 1),  // #4580C4 Aero base
            captionGradient: caption, captionFill: nil,
            buttons: [
                // Cluster order right→inward is [close][max][min]; store outermost first.
                ChromeButton(.close, interactive: true, render: .native),
                ChromeButton(.maximize, interactive: false, render: .native),
                ChromeButton(.minimize, interactive: false, render: .native),
            ])
    }

    // Authentic Mac System 6 — 1-bit black & white; close box alone on the LEFT, no zoom/collapse,
    // Chicago title. Drawing is done by `System6Chrome`; this supplies metrics.
    static func system6() -> ChromeStyle {
        return ChromeStyle(
            titleHeight: 20, windowBorder: 0,
            buttonSize: NSSize(width: System6Chrome.boxSize, height: System6Chrome.boxSize),
            buttonSpacing: 6, buttonInset: 8,
            cornerRadius: 0, buttonSide: .left,
            titleFont: System6Chrome.titleFont, titleColor: .black, titleShadow: false,
            titleAlignment: .center,
            windowFill: .white, captionGradient: nil, captionFill: .white,
            buttons: [ ChromeButton(.close, interactive: true, render: .native) ])
    }

    // System 7.1 at 256 colours — the striped lavender-grey bar, close box left, zoom box right.
    // Drawing is done by `System7Chrome`; this supplies metrics.
    static func system7() -> ChromeStyle {
        return ChromeStyle(
            titleHeight: System7Chrome.barHeight, windowBorder: 0,
            buttonSize: NSSize(width: System7Chrome.boxSize, height: System7Chrome.boxSize),
            buttonSpacing: 6, buttonInset: System7Chrome.boxInset,
            cornerRadius: 0, buttonSide: .left,
            titleFont: System7Chrome.titleFont, titleColor: .black, titleShadow: false,
            titleAlignment: .center,
            windowFill: .white, captionGradient: nil, captionFill: .white,
            buttons: [ ChromeButton(.close, interactive: true, render: .native),
                       ChromeButton(.maximize, interactive: true, render: .native) ])
    }

    // Values lifted verbatim from `WebAppChromeView.drawXP` + `WinXPTVChromeView`.
    static func xp() -> ChromeStyle {
        if RetroFrameTheme.isLonghorn { return slate() }
        let dir = LunaPalette.buttons
        let caption = ChromeGradient(stops: [
            (NSColor(srgbRed: 0.27, green: 0.60, blue: 0.99, alpha: 1), 0.0),   // #459AFD bright top
            (NSColor(srgbRed: 0.11, green: 0.47, blue: 0.96, alpha: 1), 0.08),  // gloss
            (NSColor(srgbRed: 0.04, green: 0.38, blue: 0.93, alpha: 1), 0.42),
            (NSColor(srgbRed: 0.02, green: 0.31, blue: 0.86, alpha: 1), 0.50),  // dip
            (NSColor(srgbRed: 0.06, green: 0.27, blue: 0.83, alpha: 1), 0.55),
            (NSColor(srgbRed: 0.10, green: 0.33, blue: 0.88, alpha: 1), 1.0),   // bottom lift
        ])
        let font = NSFont(name: "Trebuchet MS Bold", size: 13) ?? .boldSystemFont(ofSize: 13)
        return ChromeStyle(
            titleHeight: 30, windowBorder: 4,
            buttonSize: NSSize(width: 21, height: 21), buttonSpacing: 2, buttonInset: 6,
            cornerRadius: 8, buttonSide: .right,
            titleFont: font, titleColor: .white, titleShadow: true, titleAlignment: .left,
            windowFill: NSColor(srgbRed: 0.012, green: 0.31, blue: 0.78, alpha: 1),  // #0250C7
            captionGradient: caption, captionFill: nil,
            buttons: [
                // Cluster order right→inward is [close][max][min]; store outermost first.
                ChromeButton(.close, interactive: true,
                             render: .asset(dir: dir, base: "close")),
                ChromeButton(.maximize, interactive: false,
                             render: .asset(dir: dir, base: "max")),
                ChromeButton(.minimize, interactive: false,
                             render: .asset(dir: dir, base: "min")),
            ])
    }

    /// Longhorn 4051's Slate (Bild 4): XP's caption and buttons in graphite, the small white title
    /// on a bar that is lighter in its upper half; the window frame grey.
    static func slate() -> ChromeStyle {
        let caption = ChromeGradient(stops: [
            (NSColor.fromHex("#A6AAA9"), 0.0), (NSColor.fromHex("#8A8D8C"), 0.45),
            (NSColor.fromHex("#6A6D6C"), 0.55), (NSColor.fromHex("#4C4F4D"), 1.0),
        ])
        let font = NSFont(name: "Tahoma-Bold", size: 12) ?? .boldSystemFont(ofSize: 12)
        return ChromeStyle(
            titleHeight: 26, windowBorder: 3,
            buttonSize: NSSize(width: 21, height: 21), buttonSpacing: 2, buttonInset: 5,
            cornerRadius: 6, buttonSide: .right,
            titleFont: font, titleColor: .white, titleShadow: true, titleAlignment: .left,
            windowFill: NSColor.fromHex("#4C4F4D"),
            captionGradient: caption, captionFill: nil,
            buttons: [
                ChromeButton(.close, interactive: true, render: .asset(dir: "slate", base: "close")),
                ChromeButton(.maximize, interactive: false, render: .asset(dir: "slate", base: "max")),
                ChromeButton(.minimize, interactive: false, render: .asset(dir: "slate", base: "min")),
            ])
    }

    // Values lifted from `Mac9TVChromeView` (Platinum). classic.css / ChicagoFLF inform the
    // reference look; no Apple-copyrighted pattern bitmaps are used — the pinstripe is drawn.
    static func macClassic() -> ChromeStyle {
        let font = NSFont(name: "Charcoal", size: 12)
            ?? NSFont(name: "ChicagoFLF", size: 12) ?? .boldSystemFont(ofSize: 12)
        return ChromeStyle(
            titleHeight: 22, windowBorder: 0,
            buttonSize: NSSize(width: 11, height: 11), buttonSpacing: 5, buttonInset: 8,
            cornerRadius: 0, buttonSide: .left,
            titleFont: font, titleColor: .black, titleShadow: false, titleAlignment: .center,
            windowFill: NSColor(calibratedWhite: 0.953, alpha: 1),   // #F3F3F3 platinum plate
            captionGradient: nil, captionFill: NSColor(calibratedWhite: 0.953, alpha: 1),
            buttons: [
                // Close sits alone on the LEFT; collapse + zoom cluster on the right (handled
                // by the view's own layout). Listed here for identity/render.
                ChromeButton(.close, interactive: true, render: .native),
                ChromeButton(.collapse, interactive: true, render: .native),
                ChromeButton(.zoom, interactive: true, render: .native),
            ])
    }

    // Values lifted from `WebAppChromeView.drawWin98`. Colours come from the active theme's
    // `chromeColors` scheme when present (Win98 Plus! themes), else the built-in navy defaults.
    static func win98() -> ChromeStyle {
        let cc = ThemeManager.shared.activeTheme?.config.chromeColors
        func col(_ hex: String?, _ fb: NSColor) -> NSColor {
            guard let hex, !hex.isEmpty else { return fb }
            return NSColor.fromHex(hex)
        }
        let defFace = NSColor(srgbRed: 0.769, green: 0.769, blue: 0.769, alpha: 1)    // #C4C4C4
        let navyStart = NSColor(srgbRed: 0, green: 0, blue: 0.482, alpha: 1)          // #00007B
        let navyEnd = NSColor(srgbRed: 0.063, green: 0.522, blue: 0.824, alpha: 1)    // #1085D2
        let titleA = col(cc?.activeTitle, navyStart)
        // A scheme with an explicit gradient end uses it; a scheme with only activeTitle is a
        // solid bar (Plus! themes); with no scheme at all, the built-in navy gradient.
        let titleB: NSColor = {
            if let e = cc?.activeTitleEnd, !e.isEmpty { return NSColor.fromHex(e) }
            if let a = cc?.activeTitle, !a.isEmpty { return titleA }
            return navyEnd
        }()
        let caption = ChromeGradient(stops: [(titleA, 0.0), (titleB, 1.0)], angle: 0)
        let font = NSFont(name: "Tahoma-Bold", size: 12) ?? .boldSystemFont(ofSize: 12)
        return ChromeStyle(
            titleHeight: 22, windowBorder: 4,
            buttonSize: NSSize(width: 20, height: 18), buttonSpacing: 0, buttonInset: 2,
            cornerRadius: 0, buttonSide: .right,
            titleFont: font, titleColor: col(cc?.titleText, .white), titleShadow: false, titleAlignment: .left,
            windowFill: col(cc?.face, defFace),
            captionGradient: caption, captionFill: nil,
            buttons: [
                ChromeButton(.close, interactive: true, render: .native),
                ChromeButton(.maximize, interactive: false, render: .native),
                ChromeButton(.minimize, interactive: false, render: .native),
            ],
            bevelHilight: col(cc?.hilight, .white),
            bevelLight: col(cc?.light, NSColor(srgbRed: 0.859, green: 0.859, blue: 0.859, alpha: 1)),   // #DBDBDB
            bevelShadow: col(cc?.shadow, NSColor(srgbRed: 0.502, green: 0.502, blue: 0.502, alpha: 1)), // #808080
            bevelDkShadow: col(cc?.dkShadow, .black))
    }
}

// MARK: - Interaction tracker

/// Tracks hover/press across a set of identified hit regions. A chrome view owns one, feeds it
/// mouse events, and asks it which `ChromeButtonState` to draw each button in. Kept as a value
/// helper (not a base class) because the views differ in coordinate flipping.
struct ChromeButtonTracker {
    private struct Region { let kind: ChromeButtonKind; let rect: CGRect; let interactive: Bool }
    private var regions: [Region] = []

    private(set) var hovered: ChromeButtonKind?
    private(set) var pressed: ChromeButtonKind?
    /// The pointer is over the group of traffic lights, the gaps between them included: they show
    /// their signs together, and nothing flickers on the way from one to the next.
    private(set) var overLights = false
    private func isOverLights(_ p: CGPoint) -> Bool {
        let lights = regions.filter { [.close, .minimize, .zoom, .maximize].contains($0.kind) }
        return lights.dropFirst().reduce(lights.first?.rect ?? .null) { $0.union($1.rect) }.contains(p)
    }

    /// Clear regions before a fresh layout pass (call at the top of `draw`/layout).
    mutating func reset() { regions.removeAll(keepingCapacity: true) }

    mutating func add(_ kind: ChromeButtonKind, _ rect: CGRect, interactive: Bool = true) {
        regions.append(Region(kind: kind, rect: rect, interactive: interactive))
    }

    func state(for kind: ChromeButtonKind) -> ChromeButtonState {
        if let r = regions.first(where: { $0.kind == kind }), !r.interactive { return .disabled }
        if pressed == kind, hovered == kind { return .pressed }
        if pressed == nil, hovered == kind { return .hovered }
        return .normal
    }

    /// Kind under `p` among interactive regions, else nil.
    func hitTest(_ p: CGPoint) -> ChromeButtonKind? {
        for r in regions where r.interactive && r.rect.contains(p) { return r.kind }
        return nil
    }

    // The mutating event helpers return `true` when a redraw is needed.

    mutating func mouseMoved(to p: CGPoint) -> Bool {
        guard pressed == nil else { return false }
        let h = hitTest(p), over = isOverLights(p)
        defer { hovered = h; overLights = over }
        return h != hovered || over != overLights
    }

    mutating func mouseDown(at p: CGPoint) -> Bool {
        if let k = hitTest(p) { pressed = k; hovered = k; overLights = isOverLights(p); return true }
        return false
    }

    mutating func mouseDragged(to p: CGPoint) -> Bool {
        guard pressed != nil else { return false }
        let inside = hitTest(p) == pressed
        let newHover: ChromeButtonKind? = inside ? pressed : nil, over = isOverLights(p)
        defer { hovered = newHover; overLights = over }
        return newHover != hovered || over != overLights
    }

    /// Returns the kind to FIRE (released inside the same pressed button) and whether to redraw.
    mutating func mouseUp(at p: CGPoint) -> (fire: ChromeButtonKind?, needsRedraw: Bool) {
        let fired: ChromeButtonKind? = (pressed != nil && hitTest(p) == pressed) ? pressed : nil
        let hadState = pressed != nil || hovered != nil
        pressed = nil
        hovered = hitTest(p); overLights = isOverLights(p)
        return (fired, hadState || hovered != nil)
    }

    mutating func mouseExited() -> Bool {
        if hovered != nil || overLights { hovered = nil; overLights = false; return true }
        return false
    }

    /// The window lost the front while a button was held: releasing it does nothing any more.
    mutating func cancelPress() {
        if pressed != nil { pressed = nil; hovered = nil }
    }
}

// MARK: - Asset loader

/// Resolves + caches pre-rendered chrome glyph PNGs from `Contents/Resources/Chrome/<dir>/`.
/// Falls back to the `.normal` variant, then to `nil` (caller then hand-draws the glyph), so
/// the app degrades gracefully if assets are absent.
enum ChromeAssets {
    private static var cache: [String: NSImage] = [:]

    static func image(dir: String, base: String, state: ChromeButtonState) -> NSImage? {
        let suffix: String
        switch state {
        case .normal:   suffix = ""
        case .hovered:  suffix = "-hover"
        case .pressed:  suffix = "-active"
        case .disabled: suffix = "-disabled"
        }
        let name = base + suffix
        let key = "\(dir)/\(name)"
        if let cached = cache[key] { return cached }
        if dir.hasPrefix("luna-"), let p = WindowsAppearance.Luna(rawValue: String(dir.dropFirst(5))).flatMap(LunaPalette.palette) {
            let img = p.button(base, state)   // XP's olive and silver: drawn, not shipped
            cache[key] = img
            return img
        }
        guard let res = Bundle.main.resourceURL else { return nil }
        let dirURL = res.appendingPathComponent("Chrome/\(dir)")

        // Loose PNGs don't auto-associate their @2x sibling (unlike NSImage(named:) in a catalog),
        // so build the image from the 1x rep at point-size, then attach @2x for Retina crispness.
        guard let rep1 = NSImageRep(contentsOf: dirURL.appendingPathComponent("\(name).png")) else {
            if state != .normal { return image(dir: dir, base: base, state: .normal) }  // fall back
            return nil
        }
        let pointSize = NSSize(width: rep1.pixelsWide, height: rep1.pixelsHigh)
        let img = NSImage(size: pointSize)
        rep1.size = pointSize
        img.addRepresentation(rep1)
        if let rep2 = NSImageRep(contentsOf: dirURL.appendingPathComponent("\(name)@2x.png")) {
            rep2.size = pointSize
            img.addRepresentation(rep2)
        }
        cache[key] = img
        return img
    }
}

// MARK: - Windows 7 Aero glass helper

/// Insert a rounded Aero-glass panel (`NSVisualEffectView`, `.behindWindow`) at the BACK of
/// `container` so the live desktop blurs through the window's translucent chrome. No-op unless
/// the active theme is Windows 7. Used by the HTML widget windows (Notepad/Clock/CPU/AppFolder),
/// whose WKWebView is already transparent (`drawsBackground = false`); their win7 CSS paints the
/// title bar + frame semi-transparently so this blur shows through.
func addWin7Glass(to container: NSView, cornerRadius: CGFloat = 6) {
    guard RetroFrameTheme.key() == "win7" else { return }
    let glass = AeroGlassView(frame: container.bounds)
    glass.wantsLayer = true
    glass.layer?.cornerRadius = cornerRadius
    glass.layer?.masksToBounds = true
    container.addSubview(glass, positioned: .below, relativeTo: nil)
}
