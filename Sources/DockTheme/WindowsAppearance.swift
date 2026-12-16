import AppKit
import WebKit

/// The colour choice Windows XP, Vista and 7 offered: XP's three Luna schemes, Vista's and 7's
/// Basic or Aero style with their glass colours and the mixer. One value per theme id.
///
/// A theme without a stored value keeps the look RetroMac drew before there was a choice.
struct WindowsAppearance: Equatable {
    enum Era: String { case xp = "com.retromac.microsoft.windowsxp", vista = "com.retromac.microsoft.windowsvista", seven = "com.retromac.microsoft.windows7" }
    enum Luna: String, CaseIterable {
        case blue, olive, silver
        var name: String { ["blue": "Default (blue)", "olive": "Olive Green", "silver": "Silver"][rawValue]! }
    }
    /// A palette colour: the ARGB value Windows itself stores, its alpha being the intensity.
    struct Glass { let id, name: String; let argb: UInt32 }
    struct Mix: Equatable { var hue, saturation, brightness: Double }

    static let vistaColors: [Glass] = [
        Glass(id: "default", name: "Default", argb: 0x45409EFE), Glass(id: "graphite", name: "Graphite", argb: 0xA3000000),
        Glass(id: "blue", name: "Blue", argb: 0xA8004ADE), Glass(id: "teal", name: "Teal", argb: 0x82008CA5),
        Glass(id: "red", name: "Red", argb: 0x9CCE0C0F), Glass(id: "orange", name: "Orange", argb: 0xA6FF7700),
        Glass(id: "pink", name: "Pink", argb: 0x49F93EE7), Glass(id: "frost", name: "Frost", argb: 0xCCEFF7F7)]
    static let sevenColors: [Glass] = [
        Glass(id: "sky", name: "Sky", argb: 0x6B74B8FC), Glass(id: "twilight", name: "Twilight", argb: 0xA80046AD),
        Glass(id: "sea", name: "Sea", argb: 0x8032CDCD), Glass(id: "leaf", name: "Leaf", argb: 0x6614A600),
        Glass(id: "lime", name: "Lime", argb: 0x6697D937), Glass(id: "sun", name: "Sun", argb: 0x54FADC0E),
        Glass(id: "pumpkin", name: "Pumpkin", argb: 0x80FF9C00), Glass(id: "ruby", name: "Ruby", argb: 0xA8CE0F0F),
        Glass(id: "fuchsia", name: "Fuchsia", argb: 0x66FF0099), Glass(id: "blush", name: "Blush", argb: 0x70FCC7F8),
        Glass(id: "violet", name: "Violet", argb: 0x856E3BA1), Glass(id: "lavender", name: "Lavender", argb: 0x528D5A94),
        Glass(id: "taupe", name: "Taupe", argb: 0x6698844C), Glass(id: "chocolate", name: "Chocolate", argb: 0xA84F1B1B),
        Glass(id: "slate", name: "Slate", argb: 0x80555555), Glass(id: "frost", name: "Frost", argb: 0x54FCFCFC)]
    static func colors(_ era: Era) -> [Glass] { era == .vista ? vistaColors : era == .seven ? sevenColors : [] }

    let era: Era
    var luna = Luna.blue
    var basic = false
    /// A palette id, or "custom" for a mixed colour. Kept while Basic is on, so Aero returns with it.
    private(set) var colorID = ""
    private(set) var mix = Mix(hue: 0, saturation: 0, brightness: 0)
    var intensity = 0.0
    var transparency = true

    /// What a new installation starts with: Luna blue, Vista's Default, 7's Sky.
    init(_ era: Era) {
        self.era = era
        if let first = Self.colors(era).first { pick(first) }
    }

    mutating func pick(_ c: Glass) {
        colorID = c.id
        mix = Self.mix(of: c)
        intensity = Double(c.argb >> 24) / 255
    }

    mutating func remix(_ m: Mix) { mix = m; colorID = "custom" }

    static func mix(of c: Glass) -> Mix {
        let n = NSColor.fromRGB(c.argb)
        return Mix(hue: n.hueComponent, saturation: n.saturationComponent, brightness: n.brightnessComponent)
    }

    var colorName: String { Self.colors(era).first { $0.id == colorID }?.name ?? "Custom" }
    /// A palette colour is the stored value itself, not its trip through hue and saturation.
    var color: NSColor {
        Self.colors(era).first { $0.id == colorID }.map { NSColor.fromRGB($0.argb) }
            ?? NSColor(colorSpace: .sRGB, hue: mix.hue, saturation: mix.saturation, brightness: mix.brightness, alpha: 1)
    }

    // MARK: Storage

    /// Anything unknown or out of range falls back to the era's default, field by field.
    init(_ era: Era, stored d: [String: Any]) {
        self.init(era)
        func unit(_ v: Any?) -> Double? { (v as? Double).flatMap { $0.isFinite ? min(1, max(0, $0)) : nil } }
        luna = (d["scheme"] as? String).flatMap(Luna.init(rawValue:)) ?? .blue
        basic = d["basic"] as? Bool ?? false
        transparency = d["transparency"] as? Bool ?? true
        if let id = d["color"] as? String {
            if let c = Self.colors(era).first(where: { $0.id == id }) { pick(c) }
            else if id == "custom", let m = d["mix"] as? [Any], m.count == 3,
                    let h = unit(m[0]), let s = unit(m[1]), let b = unit(m[2]) { remix(Mix(hue: h, saturation: s, brightness: b)) }
            else { return }   // a colour this version does not know: its intensity means nothing either
        }
        intensity = unit(d["intensity"]) ?? intensity
    }

    var stored: [String: Any] {
        if era == .xp { return ["scheme": luna.rawValue] }
        var d: [String: Any] = ["basic": basic, "color": colorID, "intensity": intensity, "transparency": transparency]
        if colorID == "custom" { d["mix"] = [mix.hue, mix.saturation, mix.brightness] }
        return d
    }

    static let storageKey = "windowsAppearance"
    static var defaults = UserDefaults.standard { didSet { cache = nil } }
    private static var cache: [String: WindowsAppearance]?
    private static var all: [String: WindowsAppearance] {
        if let cache { return cache }
        var out: [String: WindowsAppearance] = [:]
        for (id, d) in defaults.dictionary(forKey: storageKey) ?? [:] {
            if let era = Era(rawValue: id), let d = d as? [String: Any] { out[id] = WindowsAppearance(era, stored: d) }
        }
        cache = out
        return out
    }

    /// The choice made for this system, nil while none was.
    static func chosen(_ era: Era) -> WindowsAppearance? { all[era.rawValue] }

    static func save(_ a: WindowsAppearance) {
        var d = defaults.dictionary(forKey: storageKey) ?? [:]
        d[a.era.rawValue] = a.stored
        defaults.set(d, forKey: storageKey)
        cache = nil
    }

    /// A fresh installation starts in each system's own default; an existing one is left alone.
    static func seedNewInstall() {
        guard defaults.dictionary(forKey: storageKey) == nil else { return }
        for era in [Era.xp, .vista, .seven] { save(WindowsAppearance(era)) }
    }

    static var forced: WindowsAppearance?   // tests draw a choice without switching a theme on

    /// The choice for the theme that is on.
    static var active: WindowsAppearance? {
        if let forced { return forced }
        guard AppSettings.shared.dockEnabled, let era = ThemeManager.shared.activeTheme.flatMap({ Era(rawValue: $0.stableID) }) else { return nil }
        return chosen(era) ?? (era == .vista ? WindowsAppearance(.vista) : nil)   // a fresh Vista is its own Default glass
    }

    // MARK: Taking effect

    static let changed = Notification.Name("RetroMacWindowsAppearanceChanged")

    /// Dresses everything that is open again, in one go. Not a theme change: that would set the
    /// wallpaper, play the boot and close the windows.
    static func refresh() {
        let windows = ["winxp", "win7"].contains(RetroFrameTheme.key())
        guard windows || AquaDark.activeTheme != nil else { return }
        if windows { NotificationCenter.default.post(name: changed, object: nil) }
        let js = widgetJS(RetroFrameTheme.key())
        func walk(_ v: NSView) {
            v.needsDisplay = true
            if let web = v as? WKWebView {
                // Only RetroMac's own pages: a browser window shows somebody else's.
                if let u = web.url, u.isFileURL, u.path.contains("/Widgets/") { web.evaluateJavaScript(js) }
                return
            }
            v.subviews.forEach(walk)
        }
        for w in NSApp.windows { w.contentView.map(walk) }
        WindowBorderController.shared.update()
    }

    private static var accessibilityToken: NSObjectProtocol?
    /// macOS's Reduce transparency wins while it is on; the stored choice is not touched.
    static func followReduceTransparency() {
        guard accessibilityToken == nil else { return }
        accessibilityToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in refresh() }
        AquaDark.followSystem()
    }
}

extension NSColor {
    /// The low 24 bits as sRGB.
    static func fromRGB(_ v: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }
    fileprivate func over(_ ground: NSColor, _ a: CGFloat) -> NSColor { ground.blended(withFraction: a, of: self) ?? self }
    fileprivate var css: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "rgba(%d,%d,%d,%.3f)", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()), c.alphaComponent)
    }
}

/// A vertical run of colours, top to bottom, drawn the same in a flipped view and an unflipped one.
struct ColorRun {
    let stops: [(CGFloat, UInt32)]
    init(_ s: (CGFloat, UInt32)...) { let last = s.last?.0 ?? 1; stops = s.map { ($0.0 / last, $0.1) } }

    func draw(in r: NSRect, flipped: Bool, alpha: CGFloat = 1) {
        NSGraphicsContext.saveGraphicsState()
        r.clip()
        let top = NSPoint(x: r.minX, y: flipped ? r.minY : r.maxY), foot = NSPoint(x: r.minX, y: flipped ? r.maxY : r.minY)
        NSGradient(colors: stops.map { NSColor.fromRGB($0.1, alpha) }, atLocations: stops.map(\.0), colorSpace: .sRGB)?
            .draw(from: top, to: foot, options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
    /// `black` above 0 darkens, below 0 lightens.
    func shaded(_ black: CGFloat) -> ColorRun {
        var c = self
        c = ColorRun(list: stops.map { p in
            let n = (black > 0 ? NSColor.fromRGB(0) : NSColor.fromRGB(0xFFFFFF)).over(NSColor.fromRGB(p.1), abs(black))
            return (p.0, UInt32((n.redComponent * 255).rounded()) << 16 | UInt32((n.greenComponent * 255).rounded()) << 8 | UInt32((n.blueComponent * 255).rounded()))
        })
        return c
    }
    private init(list: [(CGFloat, UInt32)]) { stops = list }
    var css: String {
        "linear-gradient(180deg," + stops.map { String(format: "#%06X %.1f%%", $0.1, $0.0 * 100) }.joined(separator: ",") + ")"
    }
}

// MARK: - Windows XP's Luna

/// What a Luna scheme colours, measured off the original theme files (HomeStead, Metallic). The
/// start button, the red Close and the programs' icons keep their colours in all three.
struct LunaPalette {
    typealias Look = (top: UInt32, foot: UInt32, border: UInt32, text: UInt32)
    let caption, captionInactive: ColorRun
    let title, titleInactive: UInt32
    let frame: UInt32
    // Caption buttons: outline, glyph, and the face at rest, under the pointer, pressed.
    let outline, closeOutline, glyph: UInt32
    let face, faceHot, facePressed, close: ColorRun
    let taskbar, tray: ColorRun
    let trayEdge, trayLight, trayText: UInt32
    let task, taskHot, taskActive: Look
    let header, footer: ColorRun
    let headerShadow, footerText: UInt32
    let menuBorder, places, placesText, separator: UInt32
    let selection, selectionText: UInt32
    let amber: Bool
    // Explorer's task pane and the controls.
    let pane: ColorRun
    let boxHead, box, link, linkHot: UInt32
    let client, field, button: UInt32
    let thumb, track: UInt32

    /// The palette that is on; nil for blue, which the drawing code has always held itself.
    static var current: LunaPalette? { WindowsAppearance.active.flatMap { $0.era == .xp ? palette($0.luna) : nil } }
    static func palette(_ s: WindowsAppearance.Luna) -> LunaPalette? { s == .olive ? olive : s == .silver ? silver : nil }
    /// All three, for the preview beside the choice.
    static func preview(_ s: WindowsAppearance.Luna) -> LunaPalette { palette(s) ?? blue }
    /// The directory the caption buttons come from (`ChromeAssets`); the two schemes' are drawn.
    static var buttons: String { WindowsAppearance.active.flatMap { $0.era == .xp && $0.luna != .blue ? "luna-" + $0.luna.rawValue : nil } ?? "winxp" }

    private static let blue = LunaPalette(
        caption: ColorRun((0, 0x0058EB), (1, 0x3F97FF), (2, 0x278DFF), (3, 0x0073FD), (4, 0x0365F1), (6, 0x0054E3), (15, 0x0051EB), (19, 0x005CF9), (23, 0x026AFE), (26, 0x005CF9), (27, 0x0046E0), (28, 0x0043CF)),
        captionInactive: ColorRun((0, 0x688DE0), (1, 0x98B2E8), (2, 0x9BB7EA), (4, 0x7EA2E4), (8, 0x7993DE), (16, 0x7B99E1), (23, 0x82A9E9), (26, 0x7D9BE3), (27, 0x7A93DF)),
        title: 0xFFFFFF, titleInactive: 0xD8E4F8, frame: 0x1254E7,
        outline: 0xFFFFFF, closeOutline: 0xFFFFFF, glyph: 0xFFFFFF,
        face: ColorRun((0, 0x3472E8), (1, 0x1254E7)), faceHot: ColorRun((0, 0x5A98F2), (1, 0x3A82F4)), facePressed: ColorRun((0, 0x123C92), (1, 0x2057B9)),
        close: ColorRun((0, 0xDC896E), (1, 0xC1552E)),
        taskbar: ColorRun((0, 0x3168D5), (1, 0x3888E9), (2, 0x4993E6), (3, 0x307BE5), (5, 0x245DD7), (9, 0x2257D6), (15, 0x245DDB), (22, 0x2663E0), (25, 0x235BD9), (26, 0x1E50C4), (27, 0x1941A5)),
        tray: ColorRun((0, 0x095BC9), (1, 0x16ADF0), (2, 0x19B9F3), (3, 0x149EED), (5, 0x1290E8), (13, 0x0D8DEA), (21, 0x0D9EF1), (25, 0x1491E5), (27, 0x095BC9)),
        trayEdge: 0x095BC9, trayLight: 0x19B9F3, trayText: 0xFFFFFF,
        task: (0x488BF2, 0x3980F4, 0x2653B8, 0xFFFFFF), taskHot: (0x69ABFF, 0x55A0FF, 0x1D4196, 0xFFFFFF), taskActive: (0x184AA6, 0x2057B9, 0x123C92, 0xFFFFFF),
        header: ColorRun((0, 0x225CC5), (1, 0x67A2E7), (2, 0x75ABE8), (4, 0x1A69D2), (11, 0x0C5FCB), (31, 0x1B6DD4), (48, 0x3080E3), (62, 0x4792EC)),
        footer: ColorRun((0, 0x438BE3), (10, 0x3683E4), (20, 0x2274DE), (31, 0x1367D5), (38, 0x0C56C0)),
        headerShadow: 0x09428B, footerText: 0xFFFFFF, menuBorder: 0x1A65CD, places: 0xD3E5FA, placesText: 0x0A246A, separator: 0xA6C4E8,
        selection: 0x316AC5, selectionText: 0xFFFFFF, amber: true,
        pane: ColorRun((0, 0x7BA2E7), (1, 0x6375D6)), boxHead: 0xC6D3F7, box: 0xD6DFF7, link: 0x215DC6, linkHot: 0x428EFF,
        client: 0xECE9D8, field: 0x7F9DB9, button: 0x003C74, thumb: 0xC8D6FB, track: 0xF1F1EC)

    static let olive = LunaPalette(
        caption: ColorRun((0, 0x8BA169), (1, 0xEAF5C9), (2, 0xE0E7B8), (3, 0xBEC98F), (5, 0xABBA83), (8, 0xA7B580), (15, 0xADBD85), (21, 0xBBC98F), (25, 0xBAC88E), (27, 0xA3B27F), (28, 0x96A867)),
        captionInactive: ColorRun((0, 0xD7DBBD), (1, 0xF1F2DB), (3, 0xDFDEC1), (5, 0xD4D7BB), (15, 0xD4D7BB), (21, 0xDDDFC1), (26, 0xDADDBF), (27, 0xD0D5B9), (28, 0xCBCEB6)),
        title: 0xFFFFFF, titleInactive: 0xFFFFFF, frame: 0xA4B27F,
        outline: 0xFFFFFF, closeOutline: 0xFFFFFF, glyph: 0xFFFFFF,
        face: ColorRun((0, 0x98A77B), (1, 0xAFBB94), (4, 0x9CAD80), (9, 0x9AA878), (14, 0x9BA877), (16, 0x8F9E6C), (18, 0x768753)),
        faceHot: ColorRun((0, 0xBBD092), (2, 0xD3E5B0), (5, 0xBFD394), (11, 0xC1D392), (15, 0xBED08E), (17, 0xA9BE77), (18, 0x9AAE69)),
        facePressed: ColorRun((0, 0x505340), (2, 0x656B4F), (9, 0x6B7152), (14, 0x6E7354), (18, 0x6B7152)),
        close: ColorRun((0, 0xD56F4D), (2, 0xDC896E), (3, 0xDA7D61), (5, 0xD46E4E), (8, 0xD46E49), (11, 0xD7744C), (14, 0xD67048), (16, 0xD0653A), (17, 0xC1552E), (18, 0x9F3F1E)),
        taskbar: ColorRun((0, 0x8BA169), (1, 0xEAF5C9), (2, 0xE0E7B8), (3, 0xC2CD95), (5, 0xAFBC84), (8, 0xA8B680), (15, 0xADBD85), (18, 0xB4C48B), (21, 0xBBC88F), (22, 0xC2CD95), (26, 0xBBC98F), (28, 0xA7B680), (29, 0x96A867)),
        tray: ColorRun((0, 0xB3A868), (1, 0xFFFDE9), (2, 0xFCF7D9), (3, 0xF2E5B1), (4, 0xEAE2B2), (23, 0xEAE2B2), (25, 0xDDCEA4), (27, 0xD0BC89)),
        trayEdge: 0x968B4B, trayLight: 0xF9F0B8, trayText: 0x41400A,
        task: (0xE0E7C2, 0xC6D29D, 0x94A26B, 0x41400A), taskHot: (0xF2F7D5, 0xD4DEB7, 0x79845B, 0x41400A), taskActive: (0x8D9A71, 0xA6B38B, 0x7B8760, 0xFFFFFF),
        header: ColorRun((0, 0xB6C99E), (1, 0xE6F1CB), (2, 0xEDF4D3), (4, 0xBDCE9A), (8, 0xADBF8B), (20, 0xB0C28E), (31, 0xBACB96), (45, 0xCBDAA8), (62, 0xDDEDC0)),
        footer: ColorRun((0, 0xC6D39E), (13, 0xBDCC93), (25, 0xAFBE85), (34, 0xA4B27A), (38, 0x99A876)),
        headerShadow: 0x183802, footerText: 0x41400A, menuBorder: 0x7F865F, places: 0xF3F1E4, placesText: 0x545F38, separator: 0xCFCDB8,
        selection: 0x93A070, selectionText: 0xFFFFFF, amber: true,
        pane: ColorRun((0, 0xCCD9AD), (1, 0xA5BD84)), boxHead: 0xCCDEB5, box: 0xF6F6EC, link: 0x56662D, linkHot: 0x72921D,
        client: 0xECE9D8, field: 0xA4B97F, button: 0x056206, thumb: 0xA0B086, track: 0xF1F1EC)

    static let silver = LunaPalette(
        caption: ColorRun((0, 0x66667E), (1, 0xA8A7BF), (2, 0xFFFFFF), (3, 0xD7D8E2), (5, 0xA8A7BF), (6, 0xA4A3BE), (10, 0xB4B6C7), (14, 0xC1C4D2), (17, 0xD0D2DC), (20, 0xE3E4EB), (25, 0xFFFFFF), (26, 0xE4E3E3), (27, 0xBCBDCD), (28, 0x777792)),
        captionInactive: ColorRun((0, 0xBABAC5), (1, 0xECEEF5), (2, 0xFFFFFF), (5, 0xD7D7E3), (10, 0xDEE0E6), (16, 0xEEEEEE), (24, 0xFEFDFE), (26, 0xFDFFFC), (27, 0xEAEDF5), (28, 0xCCCBD9)),
        title: 0x0E1010, titleInactive: 0xA2A1A1, frame: 0xA8A9BB,
        outline: 0x6B758F, closeOutline: 0xA63944, glyph: 0x252536,
        face: ColorRun((0, 0xFFFFFF), (1, 0xF2F1F7), (4, 0xDCDBE7), (7, 0xD3D3E0), (10, 0xC8CAD9), (13, 0xB8B9CE), (16, 0xA7A8C2), (17, 0x9C9EBE), (18, 0x8589B0)),
        faceHot: ColorRun((0, 0xFFFFFF), (3, 0xFAF9FE), (7, 0xEAEAF8), (10, 0xDBDDED), (13, 0xC6C8DD), (16, 0xB0B1CD), (17, 0xA2A4C6), (18, 0x8488B1)),
        facePressed: ColorRun((0, 0xECE9F8), (1, 0x8D90AE), (4, 0xA6A9BE), (7, 0xBABBCE), (11, 0xC7C7D9), (15, 0xD8D7E9), (18, 0xFFFFFF)),
        close: ColorRun((0, 0xF9E9B6), (1, 0xF2B89E), (3, 0xEB988B), (5, 0xE4746F), (9, 0xE06A68), (11, 0xDC6565), (14, 0xD45C5F), (16, 0xCD595E), (17, 0xC6555C), (18, 0xAA3C55)),
        taskbar: ColorRun((0, 0x7D7E99), (1, 0xDADCE8), (2, 0xFFFFFF), (3, 0xDADCE8), (4, 0xB3B6C5), (5, 0x9A99B1), (8, 0xA2A5B8), (12, 0xB1B7BB), (16, 0xC6C6C7), (19, 0xD7D7D7), (23, 0xE3E2E4), (26, 0xECEBEC), (27, 0xE4E8E8), (28, 0xBFC4D4), (29, 0x83829D)),
        tray: ColorRun((0, 0xFFFFFF), (3, 0xFEFEFE), (7, 0xE8E8EE), (11, 0xCFD0DF), (13, 0xCBCCDA), (20, 0xC8CAD8), (24, 0xB4B6CB), (25, 0xA8ABC0), (26, 0x888BA3), (27, 0x61637C)),
        trayEdge: 0x58596D, trayLight: 0xD7D8DA, trayText: 0x000000,
        task: (0xFEFEFF, 0xCBCCDA, 0x9495A2, 0x000000), taskHot: (0xD9DAE8, 0xFFFFFF, 0x616D78, 0x000000), taskActive: (0x7E8895, 0xA6AEB6, 0x616F79, 0xFFFFFF),
        header: ColorRun((0, 0x66667E), (1, 0xA8A7BF), (2, 0xFFFFFF), (3, 0xD7D8E2), (5, 0xA8A7BF), (9, 0xB1B3C8), (20, 0xB9BBCD), (31, 0xCECFDC), (45, 0xE9EAEF), (59, 0xFFFFFF)),
        footer: ColorRun((0, 0xE6E7EC), (9, 0xD3D4E0), (17, 0xC4C5D5), (26, 0xB5B7CB), (37, 0xA8A7BF)),
        headerShadow: 0x1F2226, footerText: 0x000000, menuBorder: 0x6B6E73, places: 0xE2E7EB, placesText: 0x0A246A, separator: 0xB1B7BB,
        selection: 0xB2B4BF, selectionText: 0x000000, amber: false,
        pane: ColorRun((0, 0xC4C8D4), (1, 0xB1B3C8)), boxHead: 0xD7D5EB, box: 0xF0F1F5, link: 0x3F3D3D, linkHot: 0x7E7C7C,
        client: 0xE0DFE3, field: 0xA5ACB2, button: 0x003C74, thumb: 0xDBDBE6, track: 0xF1F1EC)

    /// Olive writes white with a shadow, Silver dark without one.
    func titleAttributes(_ font: NSFont, active: Bool) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.fromRGB(active ? title : titleInactive)]
        if title == 0xFFFFFF {
            let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(active ? 0.6 : 0.35); s.shadowOffset = NSSize(width: 1, height: -1)
            a[.shadow] = s
        }
        return a
    }

    /// A 21 x 21 caption button, drawn: a rounded outline, the face, the sign.
    func button(_ base: String, _ state: ChromeButtonState) -> NSImage {
        NSImage(size: NSSize(width: 21, height: 21), flipped: true) { b in
            let isClose = base == "close"
            let run = isClose ? (state == .hovered ? close.shaded(-0.25) : state == .pressed ? close.shaded(0.3) : close)
                              : (state == .hovered ? faceHot : state == .pressed ? facePressed : face)
            let body = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            NSGraphicsContext.saveGraphicsState(); body.addClip()
            run.draw(in: b.insetBy(dx: 1, dy: 1), flipped: true)
            NSGraphicsContext.restoreGraphicsState()
            NSColor.fromRGB(isClose ? closeOutline : outline).setStroke(); body.lineWidth = 1; body.stroke()
            func sign(_ c: NSColor, _ d: CGFloat) {
                c.setFill(); c.setStroke()
                func box(_ r: NSRect) {
                    let r = r.offsetBy(dx: d, dy: d)
                    NSRect(x: r.minX, y: r.minY, width: r.width, height: 2).fill(); NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
                    NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
                }
                switch base {
                case "min": NSRect(x: 5 + d, y: 13 + d, width: 7, height: 3).fill()
                case "max": box(NSRect(x: 5, y: 5, width: 11, height: 10))
                case "restore": box(NSRect(x: 8, y: 5, width: 8, height: 7)); box(NSRect(x: 5, y: 9, width: 8, height: 7))
                default:
                    let x = NSBezierPath(); x.lineWidth = 2
                    x.move(to: NSPoint(x: 6.5, y: 6.5)); x.line(to: NSPoint(x: 14.5, y: 14.5))
                    x.move(to: NSPoint(x: 14.5, y: 6.5)); x.line(to: NSPoint(x: 6.5, y: 14.5)); x.stroke()
                }
            }
            if !isClose, glyph != 0xFFFFFF { sign(.white, -1) }   // Silver's dark sign has a light edge
            sign(isClose ? .white : .fromRGB(glyph), 0)
            return true
        }
    }

    /// The tray's round "show hidden icons" button.
    func drawChevron(in r: NSRect) {
        let o = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5))
        NSGraphicsContext.saveGraphicsState(); o.addClip(); face.draw(in: r, flipped: false); NSGraphicsContext.restoreGraphicsState()
        NSColor.fromRGB(trayEdge).setStroke(); o.stroke()
        NSColor.fromRGB(glyph).setStroke()
        let u = r.width / 14
        for x in [r.midX - 0.5 * u, r.midX + 3 * u] {
            let p = NSBezierPath(); p.lineWidth = 1.4 * u
            p.move(to: NSPoint(x: x, y: r.midY + 2.6 * u)); p.line(to: NSPoint(x: x - 2.4 * u, y: r.midY)); p.line(to: NSPoint(x: x, y: r.midY - 2.6 * u)); p.stroke()
        }
    }
}

// MARK: - Aero and Basic

/// How Vista's and 7's surfaces are painted: a tint over the blurred desktop, the same tint
/// opaque when there is no blur, or Basic's own frame.
struct AeroLook {
    let vista, basic, glass: Bool
    let color: NSColor
    let intensity: CGFloat

    init(_ a: WindowsAppearance, reduceTransparency: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) {
        vista = a.era == .vista
        basic = a.basic
        glass = !a.basic && a.transparency && !reduceTransparency
        color = a.color
        intensity = a.intensity
    }

    /// Nil under every other theme, and under 7 until a choice was made there.
    static var current: AeroLook? { WindowsAppearance.active.flatMap { $0.era == .xp ? nil : AeroLook($0) } }

    static let basicCaption = ColorRun((0, 0x98B4D0), (6, 0x9DB8D4), (14, 0xAAC4DE), (20, 0xB2CBE5), (26, 0xB9D1EA))
    static let basicCaptionInactive = ColorRun((0, 0xBFCDDB), (6, 0xC4D2E0), (14, 0xCDDBE8), (20, 0xD3E1EE), (26, 0xD7E4F2))
    private static let ground = NSColor.fromRGB(0xE6EAEE)

    /// The window frame.
    func frame(active: Bool) -> NSColor {
        if basic { return .fromRGB(active ? 0xB9D1EA : 0xD7E4F2) }
        let a = active ? intensity : intensity * 0.4
        return glass ? color.withAlphaComponent(a) : color.over(Self.ground, a)
    }
    /// The frame where a window has no glass behind it.
    fileprivate func solid(active: Bool) -> NSColor { basic ? frame(active: active) : color.over(Self.ground, active ? intensity : intensity * 0.4) }
    /// The line around the frame.
    var edge: NSColor { basic ? .fromRGB(0x343434) : NSColor.black.withAlphaComponent(0.55) }

    /// Vista darkens a maximised window's bar, 7 does not.
    private func dark(_ zoomed: Bool) -> Bool { vista && zoomed && !basic }

    func drawCaption(in r: NSRect, active: Bool, zoomed: Bool = false, flipped: Bool = true) {
        if basic { (active ? Self.basicCaption : Self.basicCaptionInactive).draw(in: r, flipped: flipped); return }
        frame(active: active).setFill(); r.fill(using: .sourceOver)
        if dark(zoomed) { NSColor(white: 0.04, alpha: glass ? 0.78 : 0.86).setFill(); r.fill(using: .sourceOver) }
        if vista {   // a plain sheen from the top; the band across is 7's
            NSGradient(starting: NSColor.white.withAlphaComponent(dark(zoomed) ? 0.06 : 0.28), ending: NSColor.white.withAlphaComponent(0))?.draw(in: r, angle: flipped ? 90 : -90)
            return
        }
        ChromeStyleFactory.win7().captionGradient?.draw(in: r)
        let light: CGFloat = dark(zoomed) ? 0.12 : 0.55
        NSGradient(colorsAndLocations: (NSColor.white.withAlphaComponent(0), 0), (NSColor.white.withAlphaComponent(light), 0.5), (NSColor.white.withAlphaComponent(0), 1))?
            .draw(in: NSRect(x: r.minX, y: flipped ? r.minY + r.height * 0.18 : r.maxY - r.height * 0.42, width: r.width, height: r.height * 0.24), angle: -90)
    }

    func titleAttributes(_ font: NSFont, active: Bool, zoomed: Bool = false) -> [NSAttributedString.Key: Any] {
        let white = dark(zoomed)
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: white ? NSColor(white: active ? 1 : 0.75, alpha: 1)
                                                                                      : vista && !active && !basic ? .fromRGB(0x434E54) : NSColor(white: active ? 0 : 0.35, alpha: 1)]
        if !white, !basic {
            let g = NSShadow(); g.shadowColor = NSColor.white.withAlphaComponent(0.95); g.shadowOffset = .zero; g.shadowBlurRadius = vista ? 12 : 4
            a[.shadow] = g
        }
        return a
    }

    /// The white haze Aero lays under a title, so black text stays legible on any colour.
    func drawHaze(behind r: NSRect, zoomed: Bool = false) {
        guard !basic, !dark(zoomed), r.width > 0 else { return }
        NSColor.white.withAlphaComponent(0.11).setFill()
        for i in 0..<6 {
            let q = r.insetBy(dx: CGFloat(i) * 2.5 - 9, dy: CGFloat(i) * 1.2 - 2)
            if q.width > 0, q.height > 0 { NSBezierPath(roundedRect: q, xRadius: q.height / 2, yRadius: q.height / 2).fill() }
        }
    }

    /// 7's three buttons are alike; Vista's Close is the wide one.
    static func buttonSize(_ k: ChromeButtonKind) -> NSSize {
        guard RetroFrameTheme.isVista else { return NSSize(width: 29, height: 19) }
        return NSSize(width: k == .close ? 47 : 27, height: 18)
    }

    /// Vista's Minimize and Maximize: blue-grey glass, the same on a light and on a maximised window's dark bar.
    static let vistaButton = NSGradient(starting: .fromRGB(0xC0D2E2, 0.85), ending: .fromRGB(0x6F879F, 0.85))

    /// Basic's caption buttons stand apart below the top edge; Aero's hang from it as one group.
    static let basicButtonTop: CGFloat = 5
    static func drawBasicButton(_ kind: ChromeButtonKind, in r: NSRect, state: ChromeButtonState, active: Bool, flipped: Bool = true) {
        let run: ColorRun
        var border: UInt32 = 0x838EA8
        if kind == .close, active || state != .normal {
            border = 0x431422
            switch state {
            case .hovered: run = ColorRun((0, 0xFCC8BF), (4, 0xFAA495), (4.01, 0xD22302), (7, 0xDA5121), (9, 0xE8A056), (10, 0xFAEE6B))
            case .pressed: run = ColorRun((0, 0xCFA38B), (4, 0xC3876E), (4.01, 0x891900), (7, 0x974613), (9, 0xC4954C), (10, 0xF5EC6A))
            default: run = ColorRun((0, 0xE9A99C), (4, 0xDE9284), (4.01, 0xB8432C), (7, 0xC5624F), (10, 0xD58576))
            }
        } else if state == .hovered {
            border = 0x3C7FB1; run = ColorRun((0, 0xDCF0FB), (4, 0xC3E7FA), (4.01, 0x98D4F4), (10, 0xB9E4F9))
        } else if state == .pressed {
            border = 0x2C628B; run = ColorRun((0, 0x9DBBD6), (4, 0x8FB0CE), (4.01, 0x6E95B9), (10, 0x8FB4D3))
        } else {
            run = active ? ColorRun((0, 0xC9DDF2), (4, 0xC5DBF1), (4.01, 0xB1C9E2), (10, 0xBDD5EE))
                         : ColorRun((0, 0xC4D2E0), (4, 0xC8D5E3), (4.01, 0xCBD8E7), (10, 0xD5E3F2))
        }
        let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        NSGraphicsContext.saveGraphicsState(); p.addClip(); run.draw(in: r, flipped: flipped); NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.6).setStroke()
        NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 2, yRadius: 2).stroke()
        NSColor.fromRGB(border).setStroke(); p.stroke()
    }

    /// The taskbar, in an unflipped view. Vista's stays black whatever the glass colour is.
    func drawTaskbar(in r: NSRect, alpha: CGFloat) {
        func line(_ i: CGFloat, _ c: NSColor) { c.setFill(); NSRect(x: r.minX, y: r.maxY - i, width: r.width, height: 1).fill(using: .sourceOver) }
        if vista {
            if !glass { NSColor.fromRGB(0x101214).setFill(); r.fill() }
            let run = ColorRun((0, 0x8B8C8C), (14, 0x48494A), (14.01, 0x1B1D1F), (29, 0x131415))
            run.draw(in: r, flipped: false, alpha: glass ? 0.72 * alpha : 1)
            line(1, .fromRGB(0x545454, glass ? 0.84 : 1)); line(2, .fromRGB(0xB4B5B5, glass ? 0.85 : 1))
        } else if basic {
            NSColor.fromRGB(0x8194AA).setFill(); r.fill()
            line(1, .fromRGB(0x434D58)); line(2, .fromRGB(0xCAD9EA))
        } else {
            let c = frame(active: true)
            c.withAlphaComponent(c.alphaComponent * alpha).setFill(); r.fill(using: .sourceOver)
            NSColor.black.withAlphaComponent(0.23 * alpha).setFill(); r.fill(using: .sourceOver)
            NSGradient(starting: NSColor.white.withAlphaComponent(0.04), ending: NSColor.white.withAlphaComponent(0.22 * alpha))?
                .draw(in: NSRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2), angle: 90)
            line(1, NSColor.black.withAlphaComponent(0.6)); line(2, NSColor.white.withAlphaComponent(0.4))
        }
    }

    /// The Start menu's frame and right column; the program list and the search box stay white.
    func drawMenu(in r: NSRect) {
        if basic, !vista { ColorRun((0, 0xA9B9CA), (40, 0x9BA9B8), (100, 0x8DA2B9)).draw(in: r, flipped: false); return }
        if vista {
            NSColor(white: 0.07, alpha: glass ? 0.80 : 1).setFill(); r.fill(using: .sourceOver)
            if !basic { color.withAlphaComponent(intensity * 0.15).setFill(); r.fill(using: .sourceOver) }
            return
        }
        frame(active: true).setFill(); r.fill(using: .sourceOver)
        NSColor.black.withAlphaComponent(0.45).setFill(); r.fill(using: .sourceOver)
    }

    /// White on the menu's dark glass, black where a light colour or Basic would swallow it.
    var menuInk: NSColor {
        if vista { return .white }
        if basic { return .black }
        let c = NSColor.black.over(color.over(glass ? NSColor(white: 0.6, alpha: 1).usingColorSpace(.sRGB)! : Self.ground, intensity), 0.45)
        let l = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return l > 0.5 ? .black : .white
    }

    /// White taskbar text gets a dark halo: a light glass colour is light here too.
    static let trayShadow: NSShadow = {
        let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(0.75); s.shadowOffset = .zero; s.shadowBlurRadius = 3
        return s
    }()
}

/// The blurred desktop behind an Aero surface. It watches the choice itself: Basic, transparency
/// off and macOS's Reduce transparency take the blur away, and it costs nothing while hidden.
final class AeroGlassView: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        blendingMode = .behindWindow
        material = .fullScreenUI
        state = .active
        appearance = NSAppearance(named: .aqua)   // light glass even in Dark Mode
        follow()
        NotificationCenter.default.addObserver(self, selector: #selector(follow), name: WindowsAppearance.changed, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func follow() { isHidden = !(AeroLook.current?.glass ?? true) }
}

// MARK: - The widget pages

extension WindowsAppearance {
    /// A style layer over a page's own Luna or Aero rules; an empty one where there is no choice.
    static func widgetJS(_ key: String) -> String {
        let css = key == "winxp" ? lunaCSS() : key == "win7" ? aeroCSS() : AquaDark.current?.widgetCSS ?? ""
        return """
        (function(){if(window.dashPrefs)return;   // the Dashboard's widgets are objects on a sheet, not windows
        var s=document.getElementById('rm-appearance');
        if(!s){s=document.createElement('style');s.id='rm-appearance';document.head.appendChild(s);}
        s.textContent=`\(css)`;
        if(\(["winxp", "win7"].contains(key))&&!/theme-/.test(document.body.className))document.body.classList.add('theme-winxp','rm-plain');})();
        """
    }

    private static var signCache: [String: String] = [:]
    /// The drawn caption buttons as data URLs: a page cannot read what is not a file.
    private static func sign(_ dir: String, _ base: String, _ state: ChromeButtonState) -> String {
        let k = "\(dir)\(base)\(state)"
        if let s = signCache[k] { return s }
        guard let img = ChromeAssets.image(dir: dir, base: base, state: state),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 42, pixelsHigh: 42, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB) else { return "" }
        rep.size = NSSize(width: 21, height: 21)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: 21, height: 21))
        NSGraphicsContext.restoreGraphicsState()
        let s = "url(data:image/png;base64,\(rep.representation(using: .png, properties: [:])?.base64EncodedString() ?? ""))"
        signCache[k] = s
        return s
    }

    private static func lunaCSS() -> String {
        guard let p = LunaPalette.current else { return "" }
        let dir = LunaPalette.buttons
        func h(_ v: UInt32) -> String { String(format: "#%06X", v) }
        let x = "body.theme-winxp"
        var css = """
        \(x) #win,\(x) .window,\(x) .be-win{background:\(h(p.frame))!important;}
        \(x) .xp-title{background:\(p.caption.css)!important;box-shadow:none!important;}
        \(x).inactive .xp-title{background:\(p.captionInactive.css)!important;}
        \(x) .xp-cap,\(x) .xp-caption{color:\(h(p.title))!important;text-shadow:\(p.title == 0xFFFFFF ? "1px 1px 1px rgba(0,0,0,.6)" : "none")!important;}
        \(x).inactive .xp-cap,\(x).inactive .xp-caption{color:\(h(p.titleInactive))!important;}
        \(x) #win .body,\(x) .frame,\(x) .menubar,\(x) .status,\(x) .w98-menubar,\(x) .w98-drop,\(x) #npedit,
        \(x) .np-toolbar,\(x) .np-status,\(x) .be-menubar,\(x) .be-status{background-color:\(h(p.client))!important;}
        \(x) .side{background:\(p.pane.css)!important;}
        \(x) .xpbox h3{color:\(h(p.link))!important;background:linear-gradient(90deg,#fff,\(h(p.boxHead)))!important;}
        \(x) .xpbox div{background:\(h(p.box))!important;}
        \(x) .xpbox a{color:\(h(p.link))!important;} \(x) .xpbox a:hover{color:\(h(p.linkHot))!important;}
        \(x) input,\(x) select,\(x) textarea,\(x) .main,\(x) .disp{border-color:\(h(p.field))!important;}
        \(x) button{border-color:\(h(p.button))!important;} \(x) button:hover{border-color:#ff9a00!important;}
        \(x) .it.selected .nm,\(x) .mi:hover:not(.dis),\(x) .menubar .m.open,\(x) .be-grid.list .be-item.sel,
        \(x) .be-item.sel .lbl{background:\(h(p.selection))!important;color:\(h(p.selectionText))!important;}
        \(x) ::-webkit-scrollbar-track,\(x) ::-webkit-scrollbar-corner,\(x) .vsb,\(x) .hsb,\(x) .sb-trough{background:\(h(p.track))!important;border-color:\(h(p.field))!important;}
        \(x) ::-webkit-scrollbar-thumb,\(x) ::-webkit-scrollbar-button,\(x) .sb-thumb,\(x) .sb-btn{background:\(h(p.thumb))!important;border-color:\(h(p.field))!important;}
        """
        for (sel, base) in [("close", "close"), ("min", "min"), ("max", "max"), ("help", "max")] {
            for (pseudo, state) in [("", ChromeButtonState.normal), (":hover", .hovered), (":active", .pressed)] where sel != "help" {
                css += "\(x) .xp-\(sel)\(pseudo),\(x) #xp\(sel)\(pseudo){background:\(sign(dir, base, state)) center/contain no-repeat!important;border:none!important;box-shadow:none!important;}"
            }
            if sel == "help" { css += "\(x) .xp-help{background:\(p.face.css)!important;border-color:\(h(p.outline))!important;color:\(h(p.glyph))!important;}" }
            else { css += "\(x) .xp-\(sel)::before,\(x) .xp-\(sel)::after,\(x) #xp\(sel)::before,\(x) #xp\(sel)::after{content:none!important;}" }
        }
        // Task Manager's page has one look and paints its frame as a shadow inside the client.
        css += "\(x).rm-plain #win{background:\(h(p.client))!important;box-shadow:inset 0 0 0 4px \(h(p.frame))!important;}"
        css += "\(x).rm-plain #win.inactive .xp-title{background:\(p.captionInactive.css)!important;}"
        return css
    }

    /// The pages of 7 also wear `theme-winxp`; the Run dialog wears only that.
    private static func aeroCSS() -> String {
        guard let l = AeroLook.current else { return "" }
        let front = l.frame(active: true).css, back = l.frame(active: false).css
        let sheen = "linear-gradient(180deg,transparent 5px,rgba(255,255,255,.55) 9px,transparent 13px) no-repeat 0 0/100% 30px,linear-gradient(90deg,rgba(255,255,255,.4),rgba(0,0,0,.1) 50%,rgba(255,255,255,.2)),"
        let halo = l.basic ? "none" : "0 0 4px #fff,0 0 4px #fff,0 0 3px #fff"
        let win = l.basic ? front : l.vista ? "linear-gradient(180deg,rgba(255,255,255,.28),transparent 70px),\(front)" : sheen + front
        let winBack = l.basic ? back : l.vista ? "linear-gradient(180deg,rgba(255,255,255,.28),transparent 70px),\(back)" : "linear-gradient(90deg,rgba(255,255,255,.4),rgba(0,0,0,.1) 50%,rgba(255,255,255,.2)),\(back)"
        var css = """
        body.theme-winxp #win,body.theme-winxp .window{background:\(win)!important;}
        body.theme-winxp.inactive #win{background:\(winBack)!important;}
        body.theme-winxp .xp-title{background:\(l.basic ? AeroLook.basicCaption.css : "none")!important;box-shadow:none!important;}
        body.theme-winxp .xp-cap,body.theme-winxp .xp-caption{color:#0b1a2e!important;text-shadow:\(halo)!important;}
        """
        if l.vista, !l.basic {   // maximised, Vista's frame is dark to the screen's edge
            css += """
            body.theme-winxp.max #win{background:linear-gradient(180deg,rgba(255,255,255,.06),transparent 64px),rgba(10,14,15,\(l.glass ? ".86" : "1"))!important;}
            body.theme-winxp.max .w7hist{color:#dfe8ec!important;}
            body.theme-winxp.max .xp-cap,body.theme-winxp.max .xp-caption{color:#fff!important;text-shadow:none!important;}
            body.theme-winxp.inactive:not(.max) .xp-cap,body.theme-winxp.inactive:not(.max) .xp-caption{color:#434E54!important;}
            """
        }
        // Task Manager's page has one look, paints its frame as a shadow and has no glass behind it.
        let plain = l.solid(active: true).css, plainBack = l.solid(active: false).css
        css += """
        body.rm-plain #win{background:#f0f0f0!important;box-shadow:inset 0 0 0 1px #343434,inset 0 0 0 4px \(plain)!important;}
        body.rm-plain .xp-title{background:\(l.basic ? AeroLook.basicCaption.css : "linear-gradient(rgba(255,255,255,.45),rgba(255,255,255,.1)),\(plain)")!important;}
        body.rm-plain #win.inactive .xp-title{background:\(plainBack)!important;}
        """
        func run(_ r: ColorRun) -> String { r.css }
        // Basic's separate buttons; under Aero only the two pages without glass buttons of their own.
        let x = l.basic ? "body.theme-winxp" : "body.theme-winxp:not(.theme-win7):not(.w7)"
        css += """
        \(x) .xp-min,\(x) .xp-max,\(x) #xpmin,\(x) #xpmax,\(x) .xp-help{
          background:\(run(ColorRun((0, 0xC9DDF2), (49, 0xC5DBF1), (50, 0xB1C9E2), (100, 0xBDD5EE))))!important;border:1px solid #838EA8!important;border-radius:3px!important;color:#1a1a1a!important;}
        \(x) .xp-min:hover,\(x) .xp-max:hover,\(x) #xpmin:hover,\(x) #xpmax:hover{
          background:\(run(ColorRun((0, 0xDCF0FB), (49, 0xC3E7FA), (50, 0x98D4F4), (100, 0xB9E4F9))))!important;border-color:#3C7FB1!important;}
        \(x) .xp-close,\(x) #xpclose{
          background:\(run(ColorRun((0, 0xE9A99C), (49, 0xDE9284), (50, 0xB8432C), (100, 0xD58576))))!important;border:1px solid #431422!important;border-radius:3px!important;}
        \(x) .xp-close:hover,\(x) #xpclose:hover{
          background:\(run(ColorRun((0, 0xFCC8BF), (49, 0xFAA495), (50, 0xD22302), (85, 0xE8A056), (100, 0xFAEE6B))))!important;}
        """
        guard l.basic else { return css }
        css += """
        body.theme-winxp #win{box-shadow:inset 0 0 0 1px #343434,inset 0 0 0 2px rgba(255,255,255,.85)!important;border-color:#343434!important;}
        body.theme-winxp.inactive .xp-title{background:\(AeroLook.basicCaptionInactive.css)!important;}
        body.theme-winxp .xp-b,body.theme-win7 .xp-min,body.theme-win7 .xp-max,body.theme-win7 .xp-close{margin-top:5px!important;}
        """
        return css
    }
}
