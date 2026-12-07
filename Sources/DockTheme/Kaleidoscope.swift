import AppKit
import WebKit

/// Kaleidoscope for the two Mac OS 9.2 themes (Lastenheft Kaleidoscope): a fixed choice of schemes
/// that dress what RetroMac draws itself, the Control Strip and its own windows, while the theme
/// keeps its programs, menus and desktop. The choice is kept per theme; none, one no longer known
/// or any other theme is the theme's own Platinum. The parts are RetroMac's drawing in each
/// scheme's manner (`Scripts/kaleidoscope_*.py`), not pixels from the originals.
enum Kaleidoscope {
    struct Scheme: Equatable {
        let id: String, name: String, author: String, year: Int
    }
    static let denim = Scheme(id: "denim", name: "DT \u{2022} Denim", author: "Dragon Tongue", year: 2002)
    static let all = [denim]
    static let themes: Set<String> = ["com.retromac.apple.macos9-authentic", "com.retromac.apple.macos9"]
    static let changed = Notification.Name("RetroMacKaleidoscopeChanged")

    private static func key(_ themeID: String) -> String { "kaleidoscope." + themeID }

    static func scheme(for themeID: String?) -> Scheme? {
        guard let themeID, themes.contains(themeID),
              let id = UserDefaults.standard.string(forKey: key(themeID)) else { return nil }
        return all.first { $0.id == id }
    }
    static var active: Scheme? { scheme(for: ThemeManager.shared.activeTheme?.config.id) }
    static var denimActive: Bool { active == denim }

    /// nil turns Kaleidoscope off for that theme.
    static func choose(_ scheme: Scheme?, for themeID: String) {
        if let scheme { UserDefaults.standard.set(scheme.id, forKey: key(themeID)) }
        else { UserDefaults.standard.removeObject(forKey: key(themeID)) }
        refresh()
    }

    /// What is on screen takes the choice at once: RetroMac's windows draw again and the open
    /// widgets' pages get the scheme's style (or lose it).
    static func refresh() {
        let js = Win98Scheme.widgetOverrideJS()
        for w in NSApp.windows {
            redraw(w.contentView)
            webViews(in: w.contentView).forEach { $0.evaluateJavaScript(js) }
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }
    private static func redraw(_ v: NSView?) {
        guard let v else { return }
        v.needsDisplay = true
        v.subviews.forEach(redraw)
    }
    private static func webViews(in v: NSView?) -> [WKWebView] {
        guard let v else { return [] }
        return (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(webViews)
    }

    /// The widgets' style for the active scheme, injected as their `#w98scheme` like a Windows 98
    /// scheme; nil leaves them Platinum.
    static var widgetJS: String? {
        guard denimActive else { return nil }
        let literal = Denim.css.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "`", with: "\\`")
        return "(function(){var e=document.getElementById('w98scheme'); if(e) e.remove(); var s=document.createElement('style'); s.id='w98scheme'; s.textContent=`\(literal)`; document.head.appendChild(s);})();"
    }
}

/// DT • Denim (Dragon Tongue, 2002): blue twill, gold stitching, copper rivets, a pale label.
enum Denim {
    static let stitch = NSColor(srgbRed: 0.89, green: 0.72, blue: 0.41, alpha: 1)    // #E3B868, the gold thread
    static let seam = NSColor(srgbRed: 0.08, green: 0.13, blue: 0.23, alpha: 1)      // #15213B, the dark fold
    static let label = NSColor(srgbRed: 0.93, green: 0.86, blue: 0.72, alpha: 1)     // #EDDBB8
    static let ink = NSColor(srgbRed: 0.45, green: 0.20, blue: 0.10, alpha: 1)       // #73331A, the label's print
    static let thread = NSColor(srgbRed: 0.94, green: 0.90, blue: 0.80, alpha: 1)    // arrows and marks on the cloth

    static let twill: NSImage? = part("twill", points: 64)
    static let rivet: NSImage? = part("rivet", points: 20)

    private static func part(_ name: String, points: CGFloat) -> NSImage? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Chrome/kaleidoscope/denim/\(name).png"),
              let img = NSImage(contentsOf: url) else { return nil }
        img.size = NSSize(width: points, height: points)   // the PNGs are 2x
        return img
    }

    /// The cloth over `rect`, in the current context.
    static func cloth(_ rect: NSRect) {
        if let twill { NSColor(patternImage: twill).setFill() } else { NSColor(srgbRed: 0.24, green: 0.38, blue: 0.62, alpha: 1).setFill() }
        rect.fill()
    }

    /// A row of stitches along y, from x0 to x1: 3 on, 2 off, as a jeans seam.
    static func stitches(y: CGFloat, from x0: CGFloat, to x1: CGFloat) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x0, y: y)); p.line(to: NSPoint(x: x1, y: y))
        p.lineWidth = 1
        p.setLineDash([3, 2], count: 2, phase: 0)
        stitch.setStroke(); p.stroke()
    }

    /// A rivet centred in `rect`, `size` points across.
    static func rivet(in rect: NSRect, size: CGFloat) {
        rivet?.draw(in: NSRect(x: rect.midX - size / 2, y: rect.midY - size / 2, width: size, height: size),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }

    /// A cap of a Control Strip in denim: `drawCap` draws the theme's picture, the cloth then takes
    /// its place inside the picture's outline (in a layer of its own, so nothing under it is
    /// touched), a trace of the bevel stays, and a rivet holds it in the middle.
    static func cap(_ rect: NSRect, in ctx: CGContext, rivetSize: CGFloat, drawCap: () -> Void) {
        ctx.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        drawCap()
        ctx.setAlpha(0.85)
        if let twill { NSColor(patternImage: twill).setFill() } else { seam.setFill() }
        rect.fill(using: .sourceAtop)
        ctx.endTransparencyLayer()
        rivet(in: rect, size: rivetSize)
    }

    /// A seam across a strip: the dark fold and a stitch line beside it.
    static func seamLine(at x: CGFloat, top: CGFloat, bottom: CGFloat) {
        seam.setFill(); NSRect(x: x, y: min(top, bottom), width: 1, height: abs(bottom - top)).fill()
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x + 2.5, y: min(top, bottom))); p.line(to: NSPoint(x: x + 2.5, y: max(top, bottom)))
        p.setLineDash([3, 2], count: 2, phase: 0); p.lineWidth = 1
        stitch.withAlphaComponent(0.8).setStroke(); p.stroke()
    }

    /// The widgets' Platinum (Applications, Clock, CPU, Calculator, Notepad) in denim: the cloth
    /// round the window, the title bar stitched top and foot, the name on a pale label, rivets for
    /// the boxes and a copper scroll thumb. The content stays as it was.
    static var css: String {
        let cloth = url("twill") + " 0 0/64px 64px"
        let stitchRow = "repeating-linear-gradient(90deg,#E3B868 0 3px,transparent 3px 5px)"
        return """
        body.theme-macos9 #win{background:\(cloth)!important;border:1px solid #15213B!important;box-shadow:1px 1px #0b1220,inset 1px 1px rgba(255,255,255,.25),inset -1px -1px rgba(0,0,0,.35)!important;}
        body.theme-macos9 .m9-title{background:\(stitchRow) 0 3px/100% 1px no-repeat,\(stitchRow) 0 calc(100% - 3px)/100% 1px no-repeat,\(cloth)!important;}
        body.theme-macos9 .m9-stripes{visibility:hidden!important;}
        body.theme-macos9 .m9-plaque{background-color:#EDDBB8!important;color:#73331A!important;border:1px dashed #B0874E!important;
          border-radius:2px;box-shadow:1px 1px 0 rgba(0,0,0,.35)!important;background-position:5px center!important;}
        body.theme-macos9 .m9-close,body.theme-macos9 .m9-zoom,body.theme-macos9 .m9-collapse{border:none!important;box-shadow:none!important;
          width:13px!important;height:13px!important;background:\(url("rivet")) center/13px 13px no-repeat!important;margin-top:3px!important;}
        body.theme-macos9 .m9-close:active,body.theme-macos9 .m9-zoom:active,body.theme-macos9 .m9-collapse:active{filter:brightness(.75);}
        body.theme-macos9 .m9-zoom::before,body.theme-macos9 .m9-zoom::after,
        body.theme-macos9 .m9-collapse::before,body.theme-macos9 .m9-collapse::after{content:none!important;}
        body.theme-macos9 .body{border:1px solid #15213B!important;box-shadow:-1px -1px rgba(0,0,0,.35),1px 1px rgba(255,255,255,.3)!important;}
        body.theme-macos9 .m9-info{background:transparent!important;color:#F0E6CC!important;border-color:#15213B!important;box-shadow:none!important;}
        body.theme-macos9 .vsb,body.theme-macos9 .hsb,body.theme-macos9 .be-status,body.theme-macos9 .be-count,body.theme-macos9 .be-resize{
          background:#2A426A!important;color:#F0E6CC!important;border-color:#15213B!important;box-shadow:none!important;}
        body.theme-macos9 .sb-btn{background:linear-gradient(#F3E6C8,#D9C49A)!important;border:1px solid #5C2E10!important;color:#73331A!important;}
        body.theme-macos9 .sb-btn:active{background:linear-gradient(#D9C49A,#C2A878)!important;}
        body.theme-macos9 .sb-trough{background:#2A426A!important;}
        body.theme-macos9 .sb-thumb{background:linear-gradient(90deg,#E9A565,#B8692E 55%,#8A4A1E)!important;border:1px solid #5C2E10!important;box-shadow:none!important;}
        body.theme-macos9 .sb-thumb[data-thumb="h"]{background:linear-gradient(180deg,#E9A565,#B8692E 55%,#8A4A1E)!important;}
        body.theme-macos9 .sb-thumb::before,body.theme-macos9 .sb-thumb::after{content:none!important;}
        body.theme-macos9.rm-blur .m9-title{background:\(cloth)!important;}
        body.theme-macos9.rm-blur .m9-plaque{opacity:.6;}
        """
    }

    /// A part as a data URL: the widget pages may only read their own folder.
    private static func url(_ name: String) -> String {
        if let cached = urls[name] { return cached }
        let file = Bundle.main.resourceURL?.appendingPathComponent("Chrome/kaleidoscope/denim/\(name).png")
        let value = file.flatMap { try? Data(contentsOf: $0) }.map { "url(data:image/png;base64,\($0.base64EncodedString()))" } ?? "none"
        urls[name] = value
        return value
    }
    private static var urls: [String: String] = [:]
}
