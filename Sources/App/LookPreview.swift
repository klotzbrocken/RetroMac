import SwiftUI
import ImageIO

/// Everything the small desktop of "Complete the look" shows. Equal scenes are one picture,
/// so it is drawn again only when something in it changed.
struct LookScene: Equatable {
    let theme: ThemeBundle
    let look: LookTheme
    let pins: [String]
    let clock: Bool
    var variants = ThemeManager.DockVariants()
    var menu = false
    var macDock = false   // the theme without its own dock
    var screen: NSSize = NSScreen.main?.frame.size ?? NSSize(width: 1470, height: 956)

    var dockScale: CGFloat { CGFloat(look.scales.dock) }

    static func == (a: LookScene, b: LookScene) -> Bool {
        a.theme.stableID == b.theme.stableID && a.look == b.look && a.pins == b.pins && a.clock == b.clock
            && a.variants == b.variants && a.menu == b.menu && a.macDock == b.macDock && a.screen == b.screen
    }
}

/// The whole screen under a theme, still and small: drawn in the screen's own coordinates (y up)
/// from the theme's files and the settings of a draft. No second desktop, no recording.
enum LookMiniature {
    /// At a sixth of its size a taskbar is a line: bars, windows and icons stand out of scale.
    private static let barBoost: CGFloat = 1.8, windowBoost: CGFloat = 1.9, iconBoost: CGFloat = 1.55

    static func image(_ scene: LookScene, size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { r in
            guard let ctx = NSGraphicsContext.current else { return false }
            ctx.imageInterpolation = .high
            ctx.cgContext.scaleBy(x: r.width / scene.screen.width, y: r.height / scene.screen.height)
            draw(scene)
            return true
        }
    }

    static func draw(_ s: LookScene) {
        // Light or dark as in the draft, whatever the theme that is on has.
        let was = (AquaDark.forced, AquaDark.forcedLight)
        defer { (AquaDark.forced, AquaDark.forcedLight) = was }
        if let aqua = AquaDark.Theme(rawValue: s.theme.stableID), s.look.mode.map({ AquaDark.isDark($0) }) == true { AquaDark.forced = AquaDark(aqua) }
        else { (AquaDark.forced, AquaDark.forcedLight) = (nil, true) }
        let screen = NSRect(origin: .zero, size: s.screen), cfg = s.theme.config
        wallpaper(s, in: screen)
        let top = menuBar(s, screen), bar = barHeight(s)
        let area = NSRect(x: 0, y: bar, width: screen.width, height: screen.height - top - bar)
        if s.look.source == .finder { finderFiles(in: area) } else { icons(s, in: area) }
        window(s, NSRect(x: screen.width * 0.42, y: screen.height * 0.36, width: screen.width * 0.36, height: screen.height * 0.36))
        if s.look.source != .finder {
            if s.look.sidebar { sidebar(s, area) }
            if s.clock { clock(NSPoint(x: screen.width * 0.3, y: screen.height * 0.5)) }
        }
        bars(s, screen, top: top)
        if s.menu, let a = s.look.style {
            scaled(1.9, at: NSPoint(x: 0, y: 30 * barBoost * s.dockScale)) {
                let p = WindowsAppearancePreview(a)
                p.behindGlass = { _ in unscaled { wallpaper(s, in: screen) } }
                p.drawMenu(NSRect(x: 0, y: 0, width: 176, height: 172))
            }
        }
    }

    // MARK: Pieces

    private static func scaled(_ k: CGFloat, at p: NSPoint, _ paint: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform(); t.translateX(by: p.x, yBy: p.y); t.scale(by: k); t.concat()
        inner.append(t)
        paint()
        inner.removeLast()
        NSGraphicsContext.restoreGraphicsState()
    }
    private static var inner: [NSAffineTransform] = []
    /// Back in the screen's coordinates, the clip kept: what stands behind a piece of glass.
    private static func unscaled(_ paint: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        if let t = inner.last?.copy() as? NSAffineTransform { t.invert(); t.concat() }
        paint()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func text(_ s: String, at p: NSPoint, _ font: NSFont, _ c: NSColor, shadow: Bool = false) {
        var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: c]
        if shadow { let s = NSShadow(); s.shadowColor = .black.withAlphaComponent(0.8); s.shadowBlurRadius = 3; s.shadowOffset = NSSize(width: 0, height: -1); a[.shadow] = s }
        (s as NSString).draw(at: p, withAttributes: a)
    }

    // MARK: Wallpaper

    /// The picture file, and whether it is laid out as a pattern. Nil: no file to read.
    static func wallpaperFile(_ look: LookWallpaper, theme: ThemeBundle) -> (url: URL, tiled: Bool)? {
        let cfg = theme.config
        func bundled(_ file: String?) -> (URL, Bool)? {
            theme.rootResource(file).map { ($0, cfg.wallpaperTiled == true || cfg.wallpapers?.first { $0.file == file }?.tiled == true) }
        }
        switch look {
        case .standard: return bundled(cfg.wallpaper)
        case .bundled(let f): return bundled(f)
        case .keep: return ThemeManager.shared.usersWallpaper().map { ($0, false) }
        case .own(let path): return FileManager.default.isReadableFile(atPath: path) ? (URL(fileURLWithPath: path), false) : nil
        }
    }

    private static let pictures = NSCache<NSString, NSImage>()
    /// A picture no bigger than the preview needs; a pattern at its own size.
    static func picture(_ url: URL, max side: Int = 1200) -> NSImage? {
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(stamp)|\(side)" as NSString
        if let hit = pictures.object(forKey: key) { return hit }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        pictures.setObject(img, forKey: key)
        return img
    }

    private static func wallpaper(_ s: LookScene, in r: NSRect) {
        (s.theme.config.hasWindowsDesktop ? NSColor.fromRGB(0x008080) : NSColor(white: 0.45, alpha: 1)).setFill(); r.fill()
        guard let (url, tiled) = wallpaperFile(s.look.wallpaper, theme: s.theme), let img = picture(url) else { return }
        if tiled {
            // Laid from the top left corner, as the real one is.
            guard img.size.width > 0 else { return }
            var y = r.maxY - img.size.height
            while y > r.minY - img.size.height {
                var x = r.minX
                while x < r.maxX { img.draw(at: NSPoint(x: x, y: y), from: .zero, operation: .copy, fraction: 1); x += img.size.width }
                y -= img.size.height
            }
            return
        }
        var at = NSRect(origin: .zero, size: img.size)
        let p = s.look.position ?? "fit"
        if s.theme.config.hasWindowsDesktop, p != "fill" {
            // "Centre" goes by the file's own size, not the reduced picture's.
            let full = NSImage(contentsOf: url)?.representations.first.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? img.size
            at = ThemeManager.wallpaperRect(image: full, screen: r.size, position: p)
        } else {
            let k = max(r.width / img.size.width, r.height / img.size.height)
            at.size = NSSize(width: img.size.width * k, height: img.size.height * k)
            at.origin = NSPoint(x: (r.width - at.width) / 2, y: (r.height - at.height) / 2)
        }
        NSGraphicsContext.saveGraphicsState(); r.clip()
        if s.theme.config.hasWindowsDesktop, p == "fit" { ThemeManager.fillStrips(around: at, in: r, of: img) }
        img.draw(in: at, from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Desktop

    private static func icons(_ s: LookScene, in area: NSRect) {
        let cfg = s.theme.config
        if cfg.chrome?.style == "gem" {   // its desktop has no icons of the theme's list
            for (i, file) in ["drive.png", "drive.png", "trash-empty.png"].enumerated() {
                let y = i == 2 ? area.minY + 20 : area.maxY - 120 - CGFloat(i) * 130
                s.theme.iconResource(file).flatMap { NSImage(contentsOf: $0) }?.draw(in: NSRect(x: 30, y: y, width: 100, height: 100))
            }
            if s.look.printer {   // GEM's own printer, beside its drives, as the desktop places it
                s.theme.iconResource("printer.png").flatMap { NSImage(contentsOf: $0) }?.draw(in: NSRect(x: 160, y: area.maxY - 120, width: 100, height: 100))
            }
            return
        }
        var saved = DesktopStore.load(theme: cfg.settingsKey)
        saved.removed = Array(s.look.removed)
        saved.printer = s.look.printer
        let grid = DesktopIconsController.Grid(cfg, scale: CGFloat(s.look.scales.linked ? s.look.scales.dock : s.look.scales.desktop))
        let side = grid.iconSize * iconBoost
        for (entry, f) in DesktopIconsController.layout(DesktopIconsController.entries(for: s.theme), custom: saved, config: cfg, grid: grid, area: area) {
            let img = DesktopIconsController.loadIconImage(for: entry, theme: s.theme, size: side)
            img.draw(in: fitted(img.size, NSRect(x: f.midX - side / 2, y: f.maxY - side - 2, width: side, height: side)))
        }
    }

    private static func fitted(_ s: NSSize, _ r: NSRect) -> NSRect {
        guard s.width > 0, s.height > 0 else { return r }
        let k = min(r.width / s.width, r.height / s.height)
        return NSRect(x: r.midX - s.width * k / 2, y: r.midY - s.height * k / 2, width: s.width * k, height: s.height * k)
    }

    /// Three that stand for the user's own: their desktop is neither read nor recorded.
    private static func finderFiles(in area: NSRect) {
        let alias = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/AliasBadgeIcon.icns")
        let folder = NSWorkspace.shared.icon(for: .folder), file = NSWorkspace.shared.icon(for: .plainText)
        for (i, (img, name)) in [(folder, "Folder"), (file, "Document"), (folder, "Alias")].enumerated() {
            let r = NSRect(x: area.maxX - 150, y: area.maxY - 140 - CGFloat(i) * 165, width: 110, height: 110)
            img.draw(in: r)
            if i == 2 { alias?.draw(in: r) }
            let font = NSFont.systemFont(ofSize: 24, weight: .medium), w = (name as NSString).size(withAttributes: [.font: font]).width
            text(name, at: NSPoint(x: r.midX - w / 2, y: r.minY - 28), font, .white, shadow: true)
        }
    }

    private static func sidebar(_ s: LookScene, _ area: NSRect) {
        let r = NSRect(x: area.maxX - 180, y: area.minY, width: 180, height: area.height)
        NSColor.black.withAlphaComponent(s.theme.config.sidebar?.skin == "longhorn" ? 0.75 : 0.35).setFill(); r.fill(using: .sourceOver)
        clock(NSPoint(x: r.midX, y: r.maxY - 100))
        for i in 0..<2 {
            NSColor.white.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: NSRect(x: r.minX + 22, y: r.maxY - 330 - CGFloat(i) * 150, width: 136, height: 120), xRadius: 8, yRadius: 8).fill()
        }
    }

    private static func clock(_ c: NSPoint) {
        let face = NSBezierPath(ovalIn: NSRect(x: c.x - 66, y: c.y - 66, width: 132, height: 132))
        NSColor.white.setFill(); face.fill(); NSColor(white: 0.25, alpha: 1).setStroke(); face.lineWidth = 9; face.stroke()
        let h = NSBezierPath(); h.lineWidth = 8; h.lineCapStyle = .round
        h.move(to: NSPoint(x: c.x - 26, y: c.y + 18)); h.line(to: c); h.line(to: NSPoint(x: c.x + 34, y: c.y + 30))
        h.stroke()
    }

    // MARK: Sample window

    private static func window(_ s: LookScene, _ r: NSRect) {
        let k = windowBoost, size = NSSize(width: r.width / k, height: r.height / k), title = "Sample Window"
        scaled(k, at: r.origin) {
            let box = NSRect(origin: .zero, size: size)
            if let a = s.look.style {
                let p = WindowsAppearancePreview(a)
                p.behindGlass = { _ in unscaled { wallpaper(s, in: NSRect(origin: .zero, size: s.screen)) } }
                p.drawWindow(box, title)
                return
            }
            if s.theme.config.concept?.look == "beos" {
                let xp = s.theme.config.isXPBeOS
                BeLook.drawFrame(NSRect(x: 0, y: 0, width: size.width, height: size.height - BeLook.tabHeight), flipped: false)
                BeLook.well(NSRect(x: 4, y: 4, width: size.width - 8, height: size.height - BeLook.tabHeight - 8), flipped: false)
                BeLook.drawHead(BeLook.head(width: size.width, y: size.height - BeLook.tabHeight, title: title, icon: false,
                                            left: xp ? [] : [.close, .minimize, .zoom], right: xp ? [.minimize, .zoom, .close] : [.collapse]),
                                title: title, icon: nil, active: true, flipped: false, host: xp ? .xp : .mac)
                return
            }
            let chrome = s.theme.config.chrome?.style ?? "", cc = s.theme.config.chromeColors
            if chrome == "win98" {
                let face = cc?.face.map { NSColor.fromHex($0) } ?? NSColor.fromHex(s.theme.config.dock.backgroundColor)
                raised(box, face)
                let cap = NSRect(x: 3, y: size.height - 23, width: size.width - 6, height: 20)
                let a = cc?.activeTitle.map { NSColor.fromHex($0) } ?? .fromRGB(0x00007B)
                NSGradient(starting: a, ending: cc?.activeTitleEnd.map { NSColor.fromHex($0) } ?? (cc?.activeTitle == nil ? .fromRGB(0x1085D2) : a))?.draw(in: cap, angle: 0)
                text(title, at: NSPoint(x: 8, y: cap.minY + 3), NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11), cc?.titleText.map { NSColor.fromHex($0) } ?? .white)
                for (i, g) in ["✕", "▢", "‗"].enumerated() {
                    let b = NSRect(x: cap.maxX - 18 - CGFloat(i) * 17, y: cap.minY + 3, width: 16, height: 14)
                    raised(b, face); text(g, at: NSPoint(x: b.minX + 4, y: b.minY + 1), .boldSystemFont(ofSize: 9), .black)
                }
                NSColor.white.setFill(); NSRect(x: 3, y: 3, width: size.width - 6, height: size.height - 27).fill()
                return
            }
            let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.4); shadow.shadowBlurRadius = 10
            NSGraphicsContext.saveGraphicsState(); shadow.set(); NSColor.white.setFill(); box.fill(); NSGraphicsContext.restoreGraphicsState()
            if let style = TitleBarOverlayController.style(for: chrome), style.isBar, let bar = titleBar(style, width: size.width, title) {
                bar.draw(in: NSRect(x: 0, y: size.height - bar.size.height, width: size.width, height: bar.size.height))
            } else {
                // Themes that only dress the lights, or keep the Mac's own bar.
                let dark = s.theme.config.appearance == "dark" || chrome == "halloween" || chrome == "maiksfav"
                let cap = NSRect(x: 0, y: size.height - 24, width: size.width, height: 24)
                NSGradient(starting: NSColor(white: dark ? 0.2 : 0.7, alpha: 1), ending: NSColor(white: dark ? 0.3 : 0.9, alpha: 1))?.draw(in: cap, angle: 90)
                for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
                    NSColor.fromRGB(UInt32(c)).setFill(); NSBezierPath(ovalIn: NSRect(x: 9 + CGFloat(i) * 19, y: cap.minY + 6, width: 12, height: 12)).fill()
                }
                let font = NSFont.systemFont(ofSize: 12, weight: .medium), w = (title as NSString).size(withAttributes: [.font: font]).width
                text(title, at: NSPoint(x: (size.width - w) / 2, y: cap.minY + 4), font, dark ? .white : NSColor(white: 0.2, alpha: 1))
            }
            NSColor.black.withAlphaComponent(0.5).setStroke(); NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
    }

    /// The real title bar's own drawing, once per style.
    private static var titleBars: [String: NSImage] = [:]
    private static func titleBar(_ style: TitleBarOverlayController.Style, width: CGFloat, _ title: String) -> NSImage? {
        let key = "\(style)|\(Int(width))"
        if let hit = titleBars[key] { return hit }
        let v = TitleBarOverlayView(frame: NSRect(x: 0, y: 0, width: width.rounded(), height: TitleBarOverlayController.stripHeight(style)))
        v.configure(style: style, title: title, icon: nil, isFront: true, lights: [:], deadZoneWidth: 0, zoomed: false)
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        let img = NSImage(size: v.bounds.size); img.addRepresentation(rep)
        titleBars[key] = img
        return img
    }

    private static func raised(_ r: NSRect, _ face: NSColor, sunken: Bool = false) {
        face.setFill(); r.fill()
        let lit = NSColor.white.withAlphaComponent(0.9), dim = NSColor.black.withAlphaComponent(0.55)
        (sunken ? dim : lit).setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill(using: .sourceOver); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill(using: .sourceOver)
        (sunken ? lit : dim).setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill(using: .sourceOver); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill(using: .sourceOver)
    }

    // MARK: Bars

    /// A bar that is no taskbar and no Dock, cut from the theme's own picture (1280 × 832 pixels,
    /// y down): what stands at the left, what at the right, and the column that fills the rest.
    private struct Strip {
        enum Place { case top, bottom, topRight, bottomRight, middle, topLeft }
        let place: Place, y: CGFloat, height: CGFloat
        var left: [(x: CGFloat, w: CGFloat)] = [], right: (x: CGFloat, w: CGFloat)? = nil, fill: CGFloat? = nil, boost = LookMiniature.barBoost
    }

    private static func strips(_ cfg: DockThemeConfig, atTop: Bool = false) -> [Strip] {
        let mac = Strip(place: .top, y: 0, height: 28, left: [(0, 460)], right: (1080, 200), fill: 700, boost: 1.4)
        switch cfg.id?.split(separator: ".").last.map(String.init) ?? "" {
        case "workbench41": return [Strip(place: .top, y: 0, height: 27, left: [(0, 230)], fill: 700, boost: 1.4), Strip(place: .bottomRight, y: 776, height: 56, left: [(674, 606)], boost: 1.3)]
        case "tos404": return [Strip(place: .top, y: 0, height: 33, left: [(0, 420)], fill: 700, boost: 1.2)]
        case "beos5": return [Strip(place: .bottom, y: 472, height: 280, left: [(0, 141)], boost: 1.4)]
        case "kde1": return [Strip(place: .bottom, y: 793, height: 39, left: [(0, 150), (387, 355)], right: (1235, 45), fill: 1000, boost: 1.6)]
        case "os2warp4": return [Strip(place: atTop ? .topLeft : .bottom, y: 803, height: 29, left: [(0, 600)], right: (1203, 77), fill: 900)]
        case "neutrino621-photon": return [Strip(place: .topRight, y: 28, height: 782, left: [(1163, 117)], boost: 1.1), Strip(place: .bottom, y: 810, height: 22, left: [(0, 71)], right: (1188, 92), fill: 700)]
        case "solaris8-cde": return [Strip(place: .middle, y: 757, height: 75, left: [(224, 679)], boost: 1.5)]
        case "nextstep": return [Strip(place: .topRight, y: 32, height: 428, left: [(1222, 58)], boost: 1.4), Strip(place: .bottomRight, y: 694, height: 58, left: [(1222, 58)], boost: 1.4)]
        case "irix": return [Strip(place: .topLeft, y: 0, height: 140, left: [(0, 122)], boost: 1.6)]
        case "system6": return [Strip(place: .bottom, y: 685.3, height: 34.7, left: [(0, 387)], boost: 1.9)]   // taken on a 1920 × 1080 display
        case "macos9": return [Strip(place: .bottom, y: 788, height: 44, left: [(0, 507)], boost: 1.5)]
        case "system7-authentic": return [mac, Strip(place: .bottom, y: 801, height: 31, left: [(0, 281)])]
        case "macos9-authentic": return [mac, Strip(place: .bottom, y: 800, height: 32, left: [(0, 615)], boost: 1.5)]
        case "copland", "rhapsody-dr2": return [mac]
        case "cheetah-beos": return [Strip(place: .top, y: 0, height: 26, left: [(0, 400)], right: (1160, 120), fill: 700, boost: 1.4)]
        case "luna-cheetah": return [Strip(place: .top, y: 0, height: 26, left: [(0, 460)], right: (1080, 200), fill: 700, boost: 1.4)]   // a 1440 × 900 picture
        default: return cfg.menuBar != nil ? [mac] : []
        }
    }

    /// What the top of the screen loses, and the Mac's own menu bar where the theme leaves it.
    private static func menuBar(_ s: LookScene, _ screen: NSRect) -> CGFloat {
        if let strip = strips(s.theme.config).first(where: { $0.place == .top }) { return strip.height * strip.boost }
        guard s.theme.config.hideMenuBarDefault != true else { return 0 }
        let h: CGFloat = 40, r = NSRect(x: 0, y: screen.maxY - h, width: screen.width, height: h), ink = NSColor.white
        NSColor.black.withAlphaComponent(0.25).setFill(); r.fill(using: .sourceOver)
        text("\u{F8FF}", at: NSPoint(x: 26, y: r.minY + 6), .systemFont(ofSize: 24), ink)
        text("Finder", at: NSPoint(x: 70, y: r.minY + 7), .boldSystemFont(ofSize: 21), ink)
        text("File    Edit    View", at: NSPoint(x: 160, y: r.minY + 7), .systemFont(ofSize: 21), ink)
        return h
    }

    /// A dock or taskbar of RetroMac's: drawn, so that its size and what is pinned show.
    private static func drawsDock(_ s: LookScene) -> Bool { let cfg = s.theme.config; return !s.macDock && !cfg.hidesDock && !cfg.isAmiga && cfg.dock.dockStyle != "controlStrip" }
    static func hasBarSize(_ cfg: DockThemeConfig) -> Bool { !cfg.hidesDock }

    /// "left" or "right" where the dock stands there.
    private static func side(_ s: LookScene) -> String? {
        let cfg = s.theme.config, p = s.look.dockPosition ?? cfg.dock.position
        return drawsDock(s) && !cfg.isFullWidth && (p == "left" || p == "right") ? p : nil
    }

    /// The WarpCenter along the top, under the Mac's menu bar.
    private static func atTop(_ s: LookScene) -> Bool { (s.look.dockPosition ?? s.theme.config.dock.position) == "top" }

    private static func barHeight(_ s: LookScene) -> CGFloat {
        let cfg = s.theme.config
        if side(s) != nil { return 0 }
        if drawsDock(s) { return CGFloat(cfg.dock.height) * barBoost * s.dockScale * (cfg.dock.fullWidth == true ? 1 : 0.85) }
        return strips(cfg, atTop: atTop(s)).filter { $0.place == .bottom && $0.fill != nil || $0.place == .middle }.map { $0.height * $0.boost }.max() ?? 0
    }

    private static func bars(_ s: LookScene, _ screen: NSRect, top: CGFloat) {
        let cfg = s.theme.config
        if let url = s.theme.previewImageURL, let pic = picture(url, max: 1280) {
            for strip in strips(cfg, atTop: atTop(s)) {
                let k = strip.boost * (strip.place == .bottom || strip.place == .bottomRight ? (hasBarSize(cfg) ? s.dockScale : 1) : 1)
                let w = strip.left.reduce(0) { $0 + $1.w }, h = strip.height * k, u = pic.size.width / 1280
                func cut(_ x: CGFloat, _ w: CGFloat, to r: NSRect) {
                    pic.draw(in: r, from: NSRect(x: x * u, y: pic.size.height - (strip.y + strip.height) * u, width: w * u, height: strip.height * u), operation: .copy, fraction: 1)
                }
                var x: CGFloat = 0, y: CGFloat = 0
                switch strip.place {
                case .top: y = screen.maxY - h
                case .topLeft: y = screen.maxY - h - top
                case .topRight: y = screen.maxY - h - top; x = screen.maxX - w * k
                case .bottomRight: x = screen.maxX - w * k
                case .middle: x = screen.midX - w * k / 2
                case .bottom: break
                }
                if let f = strip.fill { cut(f, 2, to: NSRect(x: 0, y: y, width: screen.width, height: h)) }
                for p in strip.left { cut(p.x, p.w, to: NSRect(x: x, y: y, width: p.w * k, height: h)); x += p.w * k }
                if let r = strip.right { cut(r.x, r.w, to: NSRect(x: screen.maxX - r.w * k, y: y, width: r.w * k, height: h)) }
            }
        }
        guard drawsDock(s) else { return }
        // A taskbar shows six here; what is being pinned is always one of them.
        let there = Set(AppManager.shared.apps.map(\.bundleID)), all = s.pins.filter { !$0.hasPrefix(DockApp.folderPrefix) }
        let new = all.filter { !there.contains($0) }
        var pinned = all
        if cfg.dock.fullWidth == true { pinned = all.filter(there.contains).prefix(max(0, 6 - new.count)) + new }
        let icons = pinned.map { id in
            s.look.icons[id].flatMap { NSImage(contentsOfFile: $0) } ?? s.theme.classicAppIcon(for: id) ?? ThemeManager.shared.icon(for: id, size: 64)
        }
        cfg.dock.fullWidth == true ? taskbar(s, icons, screen) : dock(s, icons, screen)
    }

    private static func taskbar(_ s: LookScene, _ icons: [NSImage], _ screen: NSRect) {
        let cfg = s.theme.config, k = barBoost * s.dockScale
        if let a = s.look.style {
            let f = CGFloat(cfg.dock.height) / 30
            scaled(k * f, at: .zero) {
                let p = WindowsAppearancePreview(a)
                p.quickLaunch = Array(icons.prefix(6))
                p.behindGlass = { _ in unscaled { wallpaper(s, in: screen) } }
                p.drawTaskbar(width: screen.width / (k * f))
            }
            return
        }
        scaled(k, at: .zero) {
            let h = CGFloat(cfg.dock.height), r = NSRect(x: 0, y: 0, width: screen.width / k, height: h)
            let face = NSColor.fromHex(cfg.dock.backgroundColor), classic = cfg.chrome?.style == "win98"
            let ink: NSColor = classic || cfg.isXPBeOS ? .black : .white, font = NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11)
            if classic { raised(r, face) }
            else { NSGradient(starting: cfg.parsedGradientTop ?? face, ending: cfg.parsedGradientBottom ?? face)?.draw(in: r, angle: -90) }
            var x: CGFloat = 4
            if let img = s.theme.startButtonImageURL().flatMap({ NSImage(contentsOf: $0) }), img.size.height > 0 {
                let b = NSRect(x: 0, y: 0, width: img.size.width * h / img.size.height, height: h)
                img.draw(in: b); x = b.maxX + 6
            } else {
                let b = NSRect(x: 3, y: 3, width: 54, height: h - 6); raised(b, face)
                if let i = s.theme.startButtonIconURL().flatMap({ NSImage(contentsOf: $0) }) { i.draw(in: fitted(i.size, NSRect(x: 6, y: 6, width: 16, height: h - 12))) }
                text("Start", at: NSPoint(x: 25, y: h / 2 - 7), NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11), .black); x = 64
            }
            for i in icons.prefix(6) { i.draw(in: fitted(i.size, NSRect(x: x, y: h / 2 - 9, width: 18, height: 18))); x += 23 }
            let task = NSRect(x: x + 6, y: 3, width: 120, height: h - 6)
            if classic { raised(task, face, sunken: true) } else { ink.withAlphaComponent(0.2).setFill(); task.fill(using: .sourceOver) }
            text("Sample Window", at: NSPoint(x: task.minX + 8, y: h / 2 - 7), font, ink)
            let tray = NSRect(x: r.maxX - 58, y: 3, width: 55, height: h - 6)
            if classic { raised(tray, face, sunken: true) }
            text("12:00", at: NSPoint(x: tray.minX + 13, y: h / 2 - 7), font, ink)
        }
    }

    private static func dock(_ s: LookScene, _ icons: [NSImage], _ screen: NSRect) {
        let d = s.theme.config.dock, k = barBoost * 0.85 * s.dockScale, side = CGFloat(d.iconSize), gap: CGFloat = 8
        let face = AquaDark.current?.color(\.content).withAlphaComponent(0.85) ?? NSColor.fromHex(d.backgroundColor)
        if let edge = self.side(s) {
            let icons = icons.prefix(max(1, Int((screen.height / k - 80) / (side + gap))))
            scaled(k, at: .zero) {
                let w = CGFloat(d.height), h = CGFloat(icons.count) * (side + gap) + 24
                let bar = NSRect(x: edge == "left" ? 0 : screen.width / k - w, y: (screen.height / k - h) / 2, width: w, height: h)
                let p = NSBezierPath(roundedRect: bar, xRadius: CGFloat(d.cornerRadius), yRadius: CGFloat(d.cornerRadius))
                face.setFill(); p.fill()
                NSColor.white.withAlphaComponent(0.35).setStroke(); p.stroke()
                for (i, img) in icons.enumerated() {
                    img.draw(in: fitted(img.size, NSRect(x: bar.midX - side / 2, y: bar.maxY - 12 - gap / 2 - side - CGFloat(i) * (side + gap), width: side, height: side)))
                }
            }
            return
        }
        let icons = icons.prefix(max(1, Int((screen.width / k - 60) / (side + gap))))
        scaled(k, at: .zero) {
            let h = CGFloat(d.height), w = CGFloat(icons.count) * (side + gap) + 24
            let x = d.alignment == "left" ? 0 : (screen.width / k - w) / 2
            let shelf = NSRect(x: x, y: CGFloat(d.edgeOffset ?? 0), width: w, height: d.shelfStyle == "3d" ? h * 0.5 : h)
            let p: NSBezierPath
            if d.shelfStyle == "3d" {   // Leopard's glass shelf, seen from the front
                p = NSBezierPath(); p.move(to: shelf.origin); p.line(to: NSPoint(x: shelf.maxX, y: 0))
                p.line(to: NSPoint(x: shelf.maxX - 22, y: shelf.maxY)); p.line(to: NSPoint(x: shelf.minX + 22, y: shelf.maxY)); p.close()
            } else { p = NSBezierPath(roundedRect: shelf, xRadius: CGFloat(d.cornerRadius), yRadius: CGFloat(d.cornerRadius)) }
            face.setFill(); p.fill()
            NSColor.white.withAlphaComponent(0.35).setStroke(); p.stroke()
            for (i, img) in icons.enumerated() {
                img.draw(in: fitted(img.size, NSRect(x: x + 12 + gap / 2 + CGFloat(i) * (side + gap), y: shelf.minY + (d.shelfStyle == "3d" ? 10 : (h - side) / 2), width: side, height: side)))
            }
        }
    }
}

/// The miniature in the page's box, drawn again only for another scene or width.
struct LookPreview: View, Equatable {
    let scene: LookScene
    let size: CGSize

    var body: some View {
        Image(nsImage: LookMiniature.image(scene, size: size))
            .accessibilityElement()
            .accessibilityLabel(Text(String(format: L("Preview of %@"), scene.theme.name)))
    }
}
