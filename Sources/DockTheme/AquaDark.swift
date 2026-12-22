import AppKit

/// Dark Aqua for Mac OS X 10.0, 10.6 and 10.9: RetroMac's own design, as none of them had one.
/// Each keeps its material, so the three are told apart by title bar, menu and dock alone:
/// indigo pinstripes, satin graphite, petrol slate.
///
/// `current` is nil in Light, and then every surface draws the historical look.
struct AquaDark: Equatable {
    enum Theme: String, CaseIterable {
        case cheetah = "com.retromac.apple.aqua-cheetah", snowLeopard = "com.retromac.apple.snow-leopard", mavericks = "com.retromac.apple.mavericks"
    }
    enum Mode: String, CaseIterable {
        case light, dark, system
        var name: String { ["light": "Light", "dark": "Dark", "system": "Follow System"][rawValue]! }
    }

    let theme: Theme
    /// macOS's Reduce transparency: the same materials, opaque.
    let solid: Bool

    init(_ theme: Theme, solid: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) {
        self.theme = theme; self.solid = solid
    }

    // MARK: The choice

    static let storageKey = "aquaAppearance"
    static var defaults = UserDefaults.standard { didSet { cache = nil } }
    private static var cache: [String: String]?
    static var forced: AquaDark?   // tests and Settings' preview draw a theme's dark look without switching it on
    static var forcedLight = false   // the preview again, of a light theme while a dark one is on

    /// Light, as the systems shipped, until something else is chosen.
    static func mode(_ theme: Theme) -> Mode {
        if cache == nil { cache = defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:] }
        return cache?[theme.rawValue].flatMap(Mode.init) ?? .light
    }

    static func store(_ mode: Mode, for theme: Theme) {
        var d = defaults.dictionary(forKey: storageKey) ?? [:]
        d[theme.rawValue] = mode.rawValue
        defaults.set(d, forKey: storageKey)
        cache = nil
    }

    static func isDark(_ theme: Theme, systemDark: Bool = systemDark) -> Bool { isDark(mode(theme), systemDark: systemDark) }
    static func isDark(_ mode: Mode, systemDark: Bool = systemDark) -> Bool {
        switch mode { case .light: return false; case .dark: return true; case .system: return systemDark }
    }

    /// The theme that is on, where it is one of the three.
    static var activeTheme: Theme? {
        AppSettings.shared.dockEnabled ? ThemeManager.shared.activeTheme.flatMap { Theme(rawValue: $0.stableID) } : nil
    }

    static var systemDark: Bool { NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    static var current: AquaDark? {
        if let forced { return forced }
        if forcedLight { return nil }
        guard let t = activeTheme, isDark(t, systemDark: systemDark) else { return nil }
        return AquaDark(t)
    }

    // MARK: Taking effect

    static let changed = Notification.Name("RetroMacAquaDarkChanged")

    static func choose(_ mode: Mode, for theme: Theme) {
        store(mode, for: theme)
        guard theme == activeTheme else { return }
        if let config = ThemeManager.shared.activeTheme?.config { AppearanceAdapter.apply(for: config) }
        refresh()
    }

    /// Dresses what is open again. Not a theme change: that would set the wallpaper, play the
    /// start sequence and close the windows.
    static func refresh() {
        NotificationCenter.default.post(name: changed, object: nil)
        WindowsAppearance.refresh()
        MountainLionAboutWindow.shared.closeForNewLook()   // its labels are coloured once, when it opens
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)   // the dock's tiles, lights and reflections
    }

    private static var systemToken: NSKeyValueObservation?
    static func followSystem() {
        guard systemToken == nil else { return }
        systemToken = NSApplication.shared.observe(\.effectiveAppearance) { _, _ in
            DispatchQueue.main.async { if let t = activeTheme, mode(t) == .system { refresh() } }
        }
    }

    /// For RetroMac's own windows and menus built from the Mac's controls; nil leaves them alone.
    static var appearance: NSAppearance? { current == nil ? nil : NSAppearance(named: .darkAqua) }

    /// The Mac's own menu over a dark theme, with its submenus.
    static func dress(_ menu: NSMenu) {
        guard let a = appearance else { return }
        menu.appearance = a
        menu.items.compactMap(\.submenu).forEach(dress)
    }

    // MARK: Colours, by what they are for

    private func pick(_ cheetah: UInt32, _ snow: UInt32, _ mavericks: UInt32) -> UInt32 {
        switch theme { case .cheetah: return cheetah; case .snowLeopard: return snow; case .mavericks: return mavericks }
    }

    /// The window's back.
    var content: UInt32 { pick(0x192633, 0x292B30, 0x26363B) }
    var bar: UInt32 { pick(0x33485C, 0x45484F, 0x39494D) }
    /// Lists and text entry, a calm surface without any texture.
    var field: UInt32 { pick(0x14202B, 0x222428, 0x1F2D32) }
    var text: UInt32 { pick(0xEEF6FF, 0xF1F2F4, 0xF0F6F5) }
    /// Captions and units, still at least 4.5:1 on every surface here.
    var textSecondary: UInt32 { pick(0xB4C6D8, 0xBDC0C6, 0xB5C6C7) }
    var textDisabled: UInt32 { pick(0x7D90A3, 0x858990, 0x80949A) }
    /// The title of a window behind.
    var titleInactive: UInt32 { pick(0x9FADBA, 0xA3A5A9, 0xA2AFB2) }
    var selection: UInt32 { pick(0x24588D, 0x345A82, 0x315E71) }
    /// The chosen row of a window behind.
    var selectionInactive: UInt32 { pick(0x3A4856, 0x4A4C51, 0x44545A) }
    /// The keyboard's focus: a contour, never colour alone.
    var focus: UInt32 { pick(0x8FC4FA, 0x9CC4EE, 0x9AD3E6) }
    var menu: UInt32 { pick(0x203245, 0x25272C, 0x2B3C42) }
    var rule: UInt32 { pick(0x47607A, 0x4C4F56, 0x526469) }
    /// The line round a window.
    var edge: UInt32 { pick(0x5C7C9B, 0x74777F, 0x6E8288) }
    var edgeInactive: UInt32 { pick(0x3D4A57, 0x4A4C51, 0x47555A) }
    /// The contour of the dock.
    var dockEdge: UInt32 { pick(0x7FB2E4, 0xD5DAE2, 0xC9DADB) }
    /// The line round the bar: 10.6's anthracite, a light grey one read as a white rim (Maik, 22.12.2026).
    var dockRim: UInt32 { pick(0x7FB2E4, 0x3A3D43, 0xC9DADB) }

    /// The title bar from top to bottom: the concept's bar colour in the middle of the run.
    /// A window behind is flat and nearly grey.
    func bar(active: Bool) -> ColorRun {
        switch (theme, active) {
        case (.cheetah, true):      return ColorRun((0, 0x3B536A), (0.5, 0x33485C), (1, 0x2C3F52))
        case (.cheetah, false):     return ColorRun((0, 0x2C3640), (1, 0x2A333C))
        case (.snowLeopard, true):  return ColorRun((0, 0x55585F), (0.5, 0x45484F), (1, 0x36393F))
        case (.snowLeopard, false): return ColorRun((0, 0x36383B), (1, 0x333538))
        case (.mavericks, true):    return ColorRun((0, 0x425359), (0.5, 0x39494D), (1, 0x324145))
        case (.mavericks, false):   return ColorRun((0, 0x2F393C), (1, 0x2D3639))
        }
    }
    /// The light along the bar's upper edge; a window behind has none.
    private var barLight: UInt32 { pick(0x6E8FB0, 0x8B8F98, 0x6C8086) }
    var barFoot: UInt32 { pick(0x0E1720, 0x17181B, 0x182326) }

    func color(_ path: KeyPath<AquaDark, UInt32>, _ alpha: CGFloat = 1) -> NSColor { .fromRGB(self[keyPath: path], alpha) }

    // MARK: Windows

    /// Cheetah's rows, four to the period, as lighter and darker than the ground.
    private static let pinstripe: [CGFloat] = [0.07, 0.02, -0.10, 0.02]

    private static func stripes(_ r: NSRect, flipped: Bool, strength: CGFloat = 1) {
        for i in 0..<Int(r.height) {
            let v = pinstripe[i % 4] * strength
            NSColor(white: v > 0 ? 1 : 0, alpha: abs(v)).setFill()
            NSRect(x: r.minX, y: flipped ? r.minY + CGFloat(i) : r.maxY - CGFloat(i) - 1, width: r.width, height: 1).fill(using: .sourceOver)
        }
    }

    /// Snow Leopard's satin: one fine line in three, barely there, so it reads as brushed.
    private static func satin(_ r: NSRect) {
        for i in 0..<Int(r.height) where i % 3 != 1 {
            NSColor(white: i % 3 == 0 ? 1 : 0, alpha: 0.022).setFill()
            NSRect(x: r.minX, y: r.minY + CGFloat(i), width: r.width, height: 1).fill(using: .sourceOver)
        }
    }

    /// The bar with its light above and the dark line under it. `joined`: a toolbar follows on
    /// the same surface, so there is no line between them.
    func drawTitleBar(_ r: NSRect, active: Bool, flipped: Bool, joined: Bool = false) {
        bar(active: active).draw(in: r, flipped: flipped)
        if theme == .cheetah { Self.stripes(r, flipped: flipped, strength: active ? 1 : 0.35) }
        if theme == .snowLeopard, active { Self.satin(r) }
        func row(_ i: CGFloat) -> NSRect { NSRect(x: r.minX, y: flipped ? r.minY + i : r.maxY - i - 1, width: r.width, height: 1) }
        if active { color(\.barLight).setFill(); row(0).fill() }
        if !joined { color(\.barFoot).setFill(); row(r.height - 1).fill() }
    }

    /// The free surface of a window: pinstripes under 10.0, plain under the others.
    func drawBody(_ r: NSRect, flipped: Bool) {
        color(\.content).setFill(); r.fill()
        if theme == .cheetah { Self.stripes(r, flipped: flipped, strength: 0.4) }
    }

    // MARK: Menus and selection

    /// How much of the desktop a menu lets through.
    var menuAlpha: CGFloat { solid ? 1 : 0.96 }

    func drawMenu(_ b: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        if theme != .cheetah { NSBezierPath(roundedRect: b, xRadius: 5, yRadius: 5).addClip() }
        color(\.menu, menuAlpha).setFill(); b.fill()
        if theme == .cheetah { Self.stripes(b, flipped: true, strength: 0.5) }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The chosen row. 10.0's is a little vaulted and glossy; 10.6's a clear blue, running a touch
    /// darker; 10.9's a compact flat field under a narrow light.
    var selectionRun: ColorRun {
        switch theme {
        case .cheetah:     return ColorRun((0, 0x3A72AB), (0.46, 0x2A6199), (0.54, 0x24588D), (1, 0x2F6CA6))
        case .snowLeopard: return ColorRun((0, 0x3D6793), (1, 0x2F547B))
        case .mavericks:   return ColorRun((0, 0x346377), (1, 0x2F5A6C))
        }
    }

    func drawSelection(_ r: NSRect, active: Bool = true, flipped: Bool) {
        guard active else { color(\.selectionInactive).setFill(); r.fill(); return }
        selectionRun.draw(in: r, flipped: flipped)
        if theme == .mavericks {
            NSColor.fromRGB(0x6C9CB0).setFill()
            NSRect(x: r.minX, y: flipped ? r.minY : r.maxY - 1, width: r.width, height: 1).fill()
        }
    }

    /// A push button or toolbar segment: raised, pushed in, chosen or out of use.
    var buttonRun: ColorRun { ColorRun((0, pick(0x4D6C8B, 0x62666E, 0x54686E)), (1, pick(0x36506A, 0x4A4D54, 0x43565B))) }
    var buttonPressedRun: ColorRun { buttonRun.shaded(0.35) }
    func drawButton(_ shape: NSBezierPath, pressed: Bool, flipped: Bool) {
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        (pressed ? buttonPressedRun : buttonRun).draw(in: shape.bounds, flipped: flipped)
        NSGraphicsContext.restoreGraphicsState()
        color(\.barFoot).setStroke(); shape.lineWidth = 1; shape.stroke()
    }

    /// The menu bar, opaque as the light ones are: it covers the Mac's.
    func drawMenuBar(_ b: NSRect) {
        let run: ColorRun
        switch theme {
        case .cheetah:     run = ColorRun((0, 0x24384C), (1, 0x1D2F41))
        case .snowLeopard: run = ColorRun((0, 0x4A4D54), (0.5, 0x3A3D43), (1, 0x2E3035))
        case .mavericks:   run = ColorRun((0, 0x36474C), (1, 0x2A393E))
        }
        run.draw(in: b, flipped: true)
        if theme == .cheetah { Self.stripes(b, flipped: true, strength: 0.6) }
        if theme == .snowLeopard { color(\.barLight, 0.7).setFill(); NSRect(x: 0, y: 0, width: b.width, height: 1).fill(using: .sourceOver) }
        if theme == .mavericks { color(\.rule).setFill(); NSRect(x: 0, y: b.height - 2, width: b.width, height: 1).fill() }
        color(\.barFoot).setFill(); NSRect(x: 0, y: b.height - 1, width: b.width, height: 1).fill()
    }

    // MARK: The dock

    /// What the desktop still shows through the dock; nothing with Reduce transparency.
    func glass(_ alpha: CGFloat) -> CGFloat { solid ? 1 : alpha }

    /// The bar itself, in the shape the theme gives it. A dock at a side has no shelf to stand on:
    /// 10.6 and 10.9 keep their glass, flat.
    func drawDock(rect r: NSRect, path: NSBezierPath, edge: String, alpha: CGFloat) {
        if theme == .cheetah { drawFlatDock(r, path: path, edge: edge, alpha: alpha); return }
        if edge == "left" || edge == "right" {
            NSColor.fromRGB(pick(0, 0x26282D, 0x2C3C42), glass(0.74 * alpha)).setFill(); path.fill()
        } else if theme == .snowLeopard {
            drawSmokedShelf(r, path: path, alpha: alpha)
        } else {
            drawSatinShelf(r, path: path, front: DockView.frostedFrontHeight, alpha: alpha)
        }
    }

    /// 10.0's flat bar: blue glass with pinstripes, and along the screen's edge a lighter strip the
    /// dark triangles stand on. `edge` is the side of the screen the dock sits at.
    private func drawFlatDock(_ r: NSRect, path: NSBezierPath, edge: String, alpha: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSColor.fromRGB(0x1D3247, glass(0.78 * alpha)).setFill(); r.fill()
        Self.stripes(r, flipped: false, strength: 0.9)
        let d = Self.indicatorStrip
        let strip: NSRect, angle: CGFloat
        switch edge {
        case "left":  strip = NSRect(x: r.minX, y: r.minY, width: d, height: r.height); angle = 0
        case "right": strip = NSRect(x: r.maxX - d, y: r.minY, width: d, height: r.height); angle = 180
        case "top":   strip = NSRect(x: r.minX, y: r.minY, width: r.width, height: d); angle = 90   // the triangles point up at the icons there too
        default:      strip = NSRect(x: r.minX, y: r.minY, width: r.width, height: d); angle = 90
        }
        let a = glass(max(0.85, alpha))
        NSGradient(starting: .fromRGB(0x8DB4DA, a), ending: .fromRGB(0x6F9AC4, a))?.draw(in: strip, angle: angle)
        NSGraphicsContext.restoreGraphicsState()
    }
    static let indicatorStrip: CGFloat = 8

    /// 10.6's smoked glass: dark at the back, a little lighter towards the anthracite front edge.
    private func drawSmokedShelf(_ r: NSRect, path: NSBezierPath, alpha: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSGradient(starting: .fromRGB(0x3C3F46, glass(0.80 * alpha)), ending: .fromRGB(0x1E2024, glass(0.70 * alpha)))?.draw(in: r, angle: 90)
        // The front face anthracite, its top edge a shade lighter: a light grey one read as a white rim (Maik, 22.12.2026).
        NSColor.fromRGB(0x383B41, glass(0.95 * alpha)).setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 3).fill(using: .sourceOver)   // the front face
        NSColor.fromRGB(0x5A5E66, glass(alpha)).setFill()
        NSRect(x: r.minX, y: r.minY + 2, width: r.width, height: 1).fill(using: .sourceOver)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// 10.9's satin glass. The wallpaper's wave stays in sight through it; the front face looks
    /// flat under its light bevel.
    private func drawSatinShelf(_ r: NSRect, path: NSBezierPath, front: CGFloat, alpha: CGFloat) {
        let top = r.minY + front
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSGradient(starting: .fromRGB(0x3A4D53, glass(0.66 * alpha)), ending: .fromRGB(0x2A3B41, glass(0.60 * alpha)))?
            .draw(in: NSRect(x: r.minX, y: top, width: r.width, height: r.maxY - top), angle: 90)
        NSColor.fromRGB(0x44565C, glass(0.92 * alpha)).setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: front).fill(using: .sourceOver)
        NSColor.fromRGB(dockEdge, glass(0.9 * alpha)).setFill()
        NSRect(x: r.minX, y: top - 0.5, width: r.width, height: 1).fill(using: .sourceOver)
        NSColor.fromRGB(dockEdge, glass(0.45 * alpha)).setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill(using: .sourceOver)
        NSGraphicsContext.restoreGraphicsState()
        NSColor.fromRGB(barFoot, 0.6).setStroke(); path.lineWidth = 0.5; path.stroke()
    }
}

// MARK: - The widget pages

extension AquaDark {
    /// The dark layer over a page's own Aqua rules. `--u` is the page's pixel: the CPU monitor is
    /// drawn larger and scaled down.
    var widgetCSS: String {
        func hex(_ v: UInt32) -> String { String(format: "#%06X", v) }
        // The class three times, to win over the brushed, lion and per-widget rules.
        let b = "body.theme-macosx.theme-macosx.theme-macosx"
        let light = "inset 0 var(--u) 0 \(hex(barLight)),inset 0 calc(-1*var(--u)) 0 \(hex(barFoot))"
        let lines: String
        switch theme {
        case .cheetah:     lines = "repeating-linear-gradient(to bottom,rgba(255,255,255,.07) 0 var(--u),rgba(255,255,255,.02) 0 calc(2*var(--u)),rgba(0,0,0,.1) 0 calc(3*var(--u)),rgba(255,255,255,.02) 0 calc(4*var(--u))),"
        case .snowLeopard: lines = "repeating-linear-gradient(to bottom,rgba(255,255,255,.022) 0 var(--u),transparent 0 calc(2*var(--u)),rgba(0,0,0,.022) 0 calc(3*var(--u))),"
        case .mavericks:   lines = ""
        }
        let ground = theme == .cheetah
            ? "repeating-linear-gradient(to bottom,rgba(255,255,255,.028) 0 1px,rgba(255,255,255,.008) 0 2px,rgba(0,0,0,.04) 0 3px,rgba(255,255,255,.008) 0 4px),\(hex(content))" : hex(content)
        let button = "background:\(buttonRun.css);border:1px solid \(hex(barFoot));box-shadow:inset 0 1px 0 rgba(255,255,255,.14);color:\(hex(text))"
        let rules: [(String, String)] = [
            ("", "--u:1px;color-scheme:dark"),
            (":has(.mx-btn)", "--u:1.667px"),
            (" :is(#win,.window,.be-win)", "background:\(ground);border-color:\(hex(edge))"),
            (" .mx-title", "background:\(lines)\(bar(active: true).css);border-bottom:none;box-shadow:\(light)"),
            (" :is(.mx-cap,.mx-caption)", "color:\(hex(text));text-shadow:\(theme == .cheetah ? "none" : "0 -1px 0 rgba(0,0,0,.5)")"),
            (" :is(#win,.be-win) .body", "background:transparent;color:\(hex(text))"),
            // The CPU monitor's panel, the chip and the lights as they are.
            (" .window .body", "background:transparent"),
            (" :is(.chip,.num)", "background:\(buttonRun.css);box-shadow:inset 1px 1px 0 rgba(255,255,255,.16),inset -1px -1px 0 rgba(0,0,0,.35);color:\(hex(text));text-shadow:none"),
            (" .led-well", "background:\(hex(field));box-shadow:inset 1px 1px 3px rgba(0,0,0,.6)"),
            (" .legend", "color:\(hex(text));text-shadow:none"),
            // Calculator: the key's kind stays readable by a tint of its own.
            (" :is(.disp,.memind)", "background:\(hex(field));border:1px solid \(hex(rule));box-shadow:inset 0 1px 2px rgba(0,0,0,.4);color:\(hex(text))"),
            (" .k", button),
            (" .k:is(.dig,.fn)", "color:#CFE6FF"),
            (" .k:is(.op,.mem,.clr)", "color:#FFD0C4"),
            (" .k:active", "background:\(buttonPressedRun.css)"),
            // Notepad. An editor theme of one's own choice stays; Light, its default, goes dark.
            (" :is(.np-toolbar,.np-status,#npfind)", "background:\(hex(content));border-color:\(hex(rule));color:\(hex(text))"),
            (" :is(.np-toolbar,#npfind) button", button),
            (" :is(.np-toolbar,#npfind) button:active", "background:\(buttonPressedRun.css)"),
            (" .np-toolbar button.on", "background:\(selectionRun.css)"),
            (" :is(.np-toolbar select,#npfind input)", "background:\(hex(field));border-color:\(hex(rule));color:\(hex(text))"),
            (" #npfc", "color:\(hex(textSecondary))"),
            (" #npedit:is(:not([style*=\"--bg\"]),[style*=\"#ffffff\"])",
             "--bg:\(hex(field));--fg:\(hex(text));--gutterbg:\(hex(content));--gutterfg:\(hex(textSecondary));--caret:\(hex(text));--sel:\(hex(selection))"),
            (" #ctxmenu,\(b) #ctxmenu .csub", "background:\(hex(menu));border-color:\(hex(edge));color:\(hex(text))"),
            (" #ctxmenu .ci", "color:\(hex(text))"),
            (" #ctxmenu .ci:not(.sep):hover", "background:\(selectionRun.css)"),
            (" #ctxmenu .ci.sep", "border-top-color:\(hex(rule))"),
            // The program folder.
            (" .mx-toolbar", "background:\(ground);border-bottom-color:\(hex(rule));color:\(hex(text))"),
            (" .mx-tbsep", "background:repeating-linear-gradient(to bottom,\(hex(textSecondary)) 0 1px,transparent 1px 3px)"),
            (" :is(.mx-seg,.mx-backbtn,.mx-pill)", "background:linear-gradient(to bottom,#C6D6E6,#8FA8C0 45%,#A3B9CE 60%,#D6E3F0);border-color:\(hex(barFoot))"),
            (" .mx-seg i", "border-left-color:\(hex(barFoot))"),
            (" .mx-seg i.on", "background:linear-gradient(to bottom,#9CC8F4,#5C9BDC 50%,#8CC0F2)"),
            (" :is(.be-menubar,.be-status,.be-count)", "background:\(hex(content));border-color:\(hex(rule));box-shadow:none;color:\(hex(text))"),
            (" .be-menubar span", "color:\(hex(text))"),
            (" :is(.be-mid,.be-content)", "background:\(hex(field));box-shadow:none;border-color:\(hex(rule))"),
            (" .be-item .lbl", "color:\(hex(text));background:transparent"),
            (" :is(.be-grid .be-item.sel .lbl,.be-grid.list .be-item.sel)", "background:\(hex(selection));color:#fff"),
            (" .menu", "background:\(hex(menu));border-color:\(hex(edge));color:\(hex(text))"),
            (" .menu .mi", "color:\(hex(text))"),
            (" .menu .mi:hover", "background:\(selectionRun.css);color:#fff"),
            (" .menu .sep", "border-color:\(hex(rule));background:\(hex(rule))"),
            (" :is(.vsb,.hsb,.sb-trough)", "background:\(hex(content));border-color:\(hex(rule))"),
            (".theme-snowleopard .sb-trough::before,\(b).theme-snowleopard .sb-thumb", "filter:brightness(.5)"),   // 10.6's are drawn for a white page
            (" .sb-btn", "background:\(buttonRun.css);border-color:\(hex(barFoot));color:\(hex(text))"),
            // The keyboard's focus: a contour besides the colour.
            (" :is(button,input,select,.k):focus-visible", "outline:2px solid \(hex(focus));outline-offset:1px"),
        ]
        return rules.map { sel, decl in
            b + sel + "{" + decl.split(separator: ";").map { $0 + "!important" }.joined(separator: ";") + "}"
        }.joined(separator: "\n")
    }

    /// The same for a theme's Read Me, whose three pages share their markup.
    var readmeCSS: String {
        func hex(_ v: UInt32) -> String { String(format: "#%06X", v) }
        let stripes = theme == .cheetah ? "repeating-linear-gradient(to bottom,rgba(255,255,255,.07) 0 1px,rgba(255,255,255,.02) 0 2px,rgba(0,0,0,.1) 0 3px,rgba(255,255,255,.02) 0 4px)," : ""
        return """
        .win{background:\(hex(content))!important;border-color:\(hex(edge))!important;color:\(hex(text));color-scheme:dark}
        .titlebar{background:\(stripes)\(bar(active: true).css)!important;color:\(hex(text))!important;border-bottom:none!important;text-shadow:none!important;
          box-shadow:inset 0 1px 0 \(hex(barLight)),inset 0 -1px 0 \(hex(barFoot))!important}
        .hero h1,.tb-title{color:\(hex(text))!important}
        .hero .sub,h2,.dyk h3,.quote,footer{color:\(hex(textSecondary))!important}
        h2,footer,.dyk,.quote{border-color:\(hex(rule))!important}
        .dyk{background:\(hex(field))!important}
        .facts li::before,footer a{color:\(hex(focus))!important}
        """
    }
}
