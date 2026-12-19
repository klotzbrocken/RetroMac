import AppKit

/// **Mac OS X · Luna**, a desktop that never existed: Mac OS X 10.0 decides how it works, Windows
/// XP how it looks. The counterpart of `XPAqua`. The theme declares Cheetah's chrome ("macosx") and
/// keeps its geometry from the Mac's side, its actions and its menus; what is drawn differently
/// asks `isOn` and takes its materials from here. Colours are read row by row off the design
/// (1440 × 900), the controls and icons are the theme's own pictures (Resources/Chrome/macluna).
enum MacLuna {
    static let id = "com.retromac.apple.luna-cheetah"
    static var isOn: Bool { ThemeManager.shared.activeTheme?.config.id == id }

    static func rgb(_ v: Int, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
    }

    // MARK: Type

    /// XP's faces as the Mac has them; nothing is shipped with the theme.
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Tahoma-Bold" : "Tahoma", size: size) ?? (bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size))
    }
    static let captionFont = NSFont(name: "TrebuchetMS-Bold", size: 15) ?? .boldSystemFont(ofSize: 15)
    /// The dark blue shadow under white type on the blue.
    static let textShadow: NSShadow = {
        let s = NSShadow(); s.shadowColor = rgb(0x06225F, 0.85); s.shadowOffset = NSSize(width: 1, height: -1); s.shadowBlurRadius = 1
        return s
    }()

    // MARK: Surfaces

    static let menuBar = [0x3075E3, 0x4898FF, 0x3C8CF8, 0x3180F3, 0x2675ED, 0x2372EA, 0x206EE7, 0x1D6BE4, 0x1A67E1, 0x1763DE, 0x1460DB, 0x145FDA,
                          0x135DD9, 0x135DD8, 0x135BD7, 0x135AD7, 0x1259D5, 0x1358D5, 0x1256D4, 0x1256D3, 0x1254D2, 0x1456D4, 0x1659D8, 0x195DDD,
                          0x1A60E0, 0x195DDA, 0x1453CC, 0x104ABF, 0x0B40B0]
    static let flagField = [0x5F8E52, 0x78AC66, 0x85C16F, 0x80C76B, 0x71C15E, 0x62B851, 0x56B048, 0x4EAA42, 0x47A43C, 0x44A33B, 0x43A139, 0x42A038,
                            0x419D35, 0x409C34, 0x3F9A32, 0x3E9931, 0x3D972F, 0x3C952D, 0x3B932B, 0x3A922A, 0x399028, 0x388F27, 0x378D25, 0x348824,
                            0x318122, 0x2E7A21, 0x2A7421, 0x286C20, 0x276621]
    static let clockField = [0x1496D1, 0x1AA0DD, 0x20A9E8, 0x26B3F3, 0x22AFF1, 0x1EADF1, 0x1AA9EF, 0x17A7EE, 0x12A3ED, 0x0FA0EC, 0x0C9EEB, 0x0D9EEB,
                             0x0D9DEA, 0x0D9EEA, 0x0D9EEA, 0x0E9EEA, 0x0E9EEA, 0x0E9DEA, 0x0E9DEA, 0x0F9EEA, 0x0E9DE9, 0x0F9DE9, 0x0F9DE9, 0x109DE9,
                             0x109DE9, 0x0F96E1, 0x0C8DD7, 0x0B85CE, 0x097CC4]
    static let caption = [0x0033A9, 0x2F74E2, 0x4897FE, 0x3E8EF9, 0x3483F4, 0x2877EE, 0x2573EC, 0x216FE8, 0x1F6CE6, 0x1B69E2, 0x1966E0, 0x1562DC,
                          0x1460DB, 0x135EDA, 0x145ED9, 0x135CD8, 0x135BD8, 0x135AD6, 0x1359D6, 0x1258D5, 0x1357D4, 0x1256D3, 0x1255D3, 0x1254D2,
                          0x1558D6, 0x175BDA, 0x195EDE, 0x1B61E1, 0x185BD7, 0x1452CA, 0x1049BE, 0x0B40B0]
    static let dock = [0x0044AD, 0x88BFF9, 0x74B0F6, 0x61A4F8, 0x55A0FE, 0x4896FC, 0x3F8FF9, 0x3A89F7, 0x3483F4, 0x307FF2, 0x2A79EF, 0x2776EE,
                       0x2574EC, 0x2473EB, 0x2271E9, 0x2170E8, 0x206DE7, 0x1F6CE6, 0x1D6AE4, 0x1C69E3, 0x1A67E1, 0x1966E0, 0x1864DF, 0x1763DE,
                       0x1561DC, 0x1460DB, 0x145FDA, 0x135ED9, 0x135DD9, 0x135CD8, 0x135BD7, 0x135AD7, 0x1359D6, 0x1258D5, 0x1357D5, 0x1256D4,
                       0x1255D3, 0x1254D2, 0x1254D2, 0x1255D3, 0x1456D5, 0x1457D6, 0x1659D8, 0x165AD9, 0x185CDC, 0x185DDD, 0x1A5FDF, 0x1B60E0,
                       0x1C62E2, 0x1A5DDC, 0x185AD6, 0x1656D0, 0x1452CB, 0x124EC4, 0x104ABF, 0x0E46B8, 0x0D43B4, 0x1044B1, 0x0044AD]
    /// The warm grey of XP's toolbars and status lines, the blue of its chosen rows.
    static let face = rgb(0xECE9D8), selection = rgb(0x316AC5), menuLine = rgb(0x5274B7)

    /// The row of a run of `count` that stands at row `i` of `n`: the ten at either end stay as they
    /// are, the middle stretches. The Mac's menu bar and a scaled dock are not the design's height.
    static func index(_ i: Int, of n: Int, count: Int) -> Int {
        guard n != count else { return i }
        let keep = min(10, n / 2, count / 2)
        if i < keep { return i }
        if n - i <= keep { return count - (n - i) }
        return min(count - 1, keep + (i - keep) * (count - 2 * keep) / max(1, n - 2 * keep))
    }

    /// `rows` down `r` from its top edge, one point each.
    static func draw(_ rows: [Int], in r: NSRect, flipped: Bool, pale: Bool = false) {
        let n = Int(r.height.rounded(.up))
        for i in 0..<n {
            (pale ? self.pale(rgb(rows[index(i, of: n, count: rows.count)])) : rgb(rows[index(i, of: n, count: rows.count)])).setFill()
            NSRect(x: r.minX, y: flipped ? r.minY + CGFloat(i) : r.maxY - CGFloat(i) - 1, width: r.width, height: 1).fill()
        }
    }
    /// A window behind wears the same blue, washed out.
    static func pale(_ c: NSColor) -> NSColor { c.blended(withFraction: 0.45, of: rgb(0xE4ECFB)) ?? c }

    // MARK: The menu bar

    static let flagWidth: CGFloat = 62

    /// The green field in the corner, rounded at its right, with the waving flag; darker while its menu is open.
    static func drawFlag(height h: CGFloat, open: Bool) {
        let w = flagWidth, r: CGFloat = 9
        let shape = NSBezierPath()
        shape.move(to: .zero); shape.line(to: NSPoint(x: w - r, y: 0))
        shape.curve(to: NSPoint(x: w, y: r + 2), controlPoint1: NSPoint(x: w - 3, y: 0), controlPoint2: NSPoint(x: w, y: 4))
        shape.line(to: NSPoint(x: w, y: h - r))
        shape.curve(to: NSPoint(x: w - r + 2, y: h), controlPoint1: NSPoint(x: w, y: h - 4), controlPoint2: NSPoint(x: w - 3, y: h))
        shape.line(to: NSPoint(x: 0, y: h)); shape.close()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        draw(flagField, in: NSRect(x: 0, y: 0, width: w, height: h), flipped: true)
        NSGradient(starting: rgb(0x0E3D08, 0), ending: rgb(0x0E3D08, 0.45))?.draw(in: NSRect(x: w - 7, y: 0, width: 7, height: h), angle: 0)
        if open { NSColor(white: 0, alpha: 0.18).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill(using: .sourceOver) }
        NSGraphicsContext.restoreGraphicsState()
        rgb(0x093EA5, 0.9).setStroke(); shape.lineWidth = 1
        NSGraphicsContext.saveGraphicsState(); NSRect(x: w - r - 4, y: 0, width: r + 5, height: h).clip(); shape.stroke(); NSGraphicsContext.restoreGraphicsState()
        draw(icon("menu-flag.png"), in: NSRect(x: 19, y: ((h - 24) / 2).rounded(), width: 24, height: 24))
    }

    /// The light blue field the clock stands on, from `x` to the bar's right end.
    static func drawClockField(from x: CGFloat, to end: CGFloat, height h: CGFloat) {
        draw(clockField, in: NSRect(x: x, y: 0, width: end - x, height: h), flipped: true)
        rgb(0x003F9B).setFill(); NSRect(x: x, y: 0, width: 1, height: h).fill()
        rgb(0x74D6FF).setFill(); NSRect(x: x + 1, y: 1, width: 1, height: h - 2).fill()
    }

    // MARK: Windows

    /// The three points of frame a window has at its sides and foot, from the outside in.
    static func frame(active: Bool) -> NSColor { active ? rgb(0x0951D8) : pale(rgb(0x0951D8)) }

    static func titleBar(_ bar: NSRect, shape: NSBezierPath, active: Bool, flipped: Bool) {
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        draw(caption, in: bar, flipped: flipped, pale: !active)
        let line = active ? rgb(0x0033A9) : pale(rgb(0x0033A9))
        line.setStroke(); shape.lineWidth = 2; shape.stroke()
        NSGraphicsContext.restoreGraphicsState()
        // The outline is the bar's alone: where the window goes on under it there is no line.
        draw(Array(caption.suffix(1)), in: NSRect(x: bar.minX + 1, y: flipped ? bar.maxY - 1 : bar.minY, width: bar.width - 2, height: 1),
             flipped: flipped, pale: !active)
    }

    /// A window of RetroMac's own: the blue body its content lies in, the bar over it.
    static func drawWindow(_ b: NSRect, active: Bool) {
        let shape = AquaChrome.outline(b, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        frame(active: active).setFill(); b.fill()
        NSGraphicsContext.restoreGraphicsState()
        let line = active ? rgb(0x002E9A) : pale(rgb(0x002E9A))
        NSGraphicsContext.saveGraphicsState(); shape.addClip()
        line.setStroke(); shape.lineWidth = 2; shape.stroke()
        (active ? rgb(0x236BE3) : pale(rgb(0x236BE3))).setFill()
        NSRect(x: 1, y: AquaChrome.barHeight, width: 1, height: b.height - AquaChrome.barHeight - 1).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Controls

    /// One of the drawn controls in its state: disabled before all, pressed while the button is held
    /// over it, inactive in a window behind.
    static func control(_ name: String, enabled: Bool = true, pressed: Bool = false, active: Bool = true) -> NSImage? {
        let state: ChromeButtonState = !enabled ? .disabled : pressed ? .pressed : .normal
        return ChromeAssets.image(dir: "macluna", base: name + (enabled && !pressed && !active ? "-inactive" : ""), state: state)
    }
    static func drawControl(_ name: String, in r: NSRect, enabled: Bool = true, pressed: Bool = false, active: Bool = true) {
        control(name, enabled: enabled, pressed: pressed, active: active)?
            .draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    static func name(of light: SnowLeopardChrome.Light, zoomed: Bool = false) -> String {
        switch light { case .close: return "close"; case .minimize: return "minimize"; case .zoom: return zoomed ? "restore" : "zoom" }
    }

    // MARK: Icons

    private static var icons: [String: NSImage] = [:]
    /// One of the theme's pictures with all its sizes, read once.
    static func icon(_ file: String) -> NSImage? {
        if let i = icons[file] { return i }
        guard let t = ThemeManager.shared.activeTheme, t.config.id == id, let i = t.iconResource(file).flatMap({ XPAqua.icon(contentsOf: $0) }) else { return nil }
        icons[file] = i
        return i
    }
    static func draw(_ image: NSImage?, in r: NSRect, fraction: CGFloat = 1) {
        image?.draw(in: r, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true,
                    hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    /// The picture of a folder that has one of its own: the disk, the home, the system's folders.
    static func iconFile(for url: URL) -> String? {
        let path = url.standardizedFileURL.path, home = FileManager.default.homeDirectoryForCurrentUser.path
        switch path {
        case "/": return "harddisk.png"
        case "/Volumes": return "computer.png"
        case "/Applications", "/System/Applications", home + "/Applications": return "applicationsfolder.png"
        case "/Users": return "users.png"
        case "/System": return "system.png"
        case "/Library", "/System/Library", home + "/Library": return "library.png"
        case home + "/Documents": return "documents.png"
        case home: return "home-folder.png"
        case _ where (path as NSString).deletingLastPathComponent == "/Volumes": return "harddisk.png"
        default: return (path as NSString).deletingLastPathComponent == "/Users" && path != "/Users/Shared" ? "home-folder.png" : nil
        }
    }

    // MARK: The dock

    /// The bar's body: the design's column of blues inside a dark line, its side edges lit.
    static func drawDock(_ shape: NSBezierPath, in r: NSRect, side: Bool) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        shape.addClip()
        if side {   // a dock at the side: the same blues across it
            NSGradient(colors: [rgb(0x4896FC), rgb(0x1460DB), rgb(0x1254D2), rgb(0x1350C0)])?.draw(in: r, angle: 0)
        } else {
            draw(dock, in: r, flipped: false)
            for (i, a) in [(1, 0.35), (2, 0.14), (3, 0.04)] {
                rgb(0x9CC6FF, a).setFill()
                NSRect(x: r.minX + CGFloat(i), y: r.minY + 2, width: 1, height: r.height - 8).fill(using: .sourceOver)
                NSRect(x: r.maxX - CGFloat(i) - 1, y: r.minY + 2, width: 1, height: r.height - 8).fill(using: .sourceOver)
            }
        }
        rgb(0x0044AD).setStroke(); shape.lineWidth = 2; shape.stroke()
    }

    /// Programs on one side, files, windows and the trash on the other: two dark points and a light one.
    static func drawDockRule(x: CGFloat, in r: NSRect) {
        rgb(0x003BB5).setFill(); NSRect(x: x - 1, y: r.minY + 9, width: 2, height: r.height - 18).fill()
        rgb(0x68A2F8).setFill(); NSRect(x: x + 1, y: r.minY + 9, width: 1, height: r.height - 18).fill()
    }
}
