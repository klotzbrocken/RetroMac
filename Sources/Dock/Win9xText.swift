import AppKit

/// The taskbar text of Windows 95 to 2000: an 8-point font at 96 dpi, 11 pixels per em in a cell
/// of 13 with the baseline on row 11, never smoothed (Bevel95's theme spec, "Text"). 95, 98, NT 4.0
/// and Me used the bitmap MS Sans Serif, 2000 Tahoma. macOS's Microsoft Sans Serif, drawn at 11
/// pixels without smoothing, matches the bitmap font nearly pixel for pixel. The words are drawn
/// at that size into a bitmap and enlarged by whole device pixels, so they stay as hard as on the
/// screen of the time instead of becoming a smooth 16-point Tahoma.
enum Win9xText {
    static let cell = 13, baseline = 11

    /// The Windows 95 to 2000 look: the classic Start menu without OS/2's sunken button.
    static var isActive: Bool {
        guard let d = ThemeManager.shared.activeTheme?.config.dock else { return false }
        return d.startMenuStyle == "classic" && d.startButtonStyle != "sunken"
    }

    private static var tahoma: Bool {
        ThemeManager.shared.activeTheme?.config.id?.contains("windows2000") ?? false
    }

    static func font(bold: Bool = false) -> NSFont {
        if tahoma { return NSFont(name: bold ? "Tahoma-Bold" : "Tahoma", size: 11) ?? .systemFont(ofSize: 11) }
        return NSFont(name: "MicrosoftSansSerif", size: 11) ?? .systemFont(ofSize: 11)
    }

    /// GDI made the bitmap font bold by drawing it twice, one pixel apart; Tahoma has a real bold.
    private static func overstrikes(_ bold: Bool) -> Bool { bold && !tahoma }

    /// One of the bar's pixels in points, rounded to whole device pixels.
    static func pixel(_ unit: CGFloat, scale: CGFloat) -> CGFloat {
        max(1, (unit * scale).rounded()) / scale
    }

    /// Each letter's advance in whole pixels, as GDI set a bitmap font (no kerning, no fractions:
    /// macOS's fractional advances put gaps into words, "G utsche").
    private static func advances(_ text: String, bold: Bool) -> [(String, Int)] {
        let f = font(bold: bold)
        return text.map { ch in
            let s = String(ch)
            return (s, Int((s as NSString).size(withAttributes: [.font: f]).width.rounded()))
        }
    }

    /// The width of `text` in the bar's pixels.
    static func width(_ text: String, bold: Bool = false) -> Int {
        advances(text, bold: bold).reduce(0) { $0 + $1.1 } + (overstrikes(bold) ? 1 : 0)
    }

    /// `text` cut to `maxWidth` pixels the way Windows cut it: as much as fits, then "...".
    static func fitted(_ text: String, bold: Bool, maxWidth: Int) -> String {
        guard width(text, bold: bold) > maxWidth else { return text }
        var chars = Array(text)
        while !chars.isEmpty {
            chars.removeLast()
            let s = String(chars).trimmingCharacters(in: .whitespaces) + "..."
            if width(s, bold: bold) <= maxWidth { return s }
        }
        return ""
    }

    private static var cache: [String: NSImage] = [:]

    /// `text` as Windows drew it, one image pixel per screen pixel of the time.
    static func image(_ text: String, bold: Bool, color: NSColor) -> NSImage? {
        let key = "\(tahoma)|\(bold)|\(color.description)|\(text)"
        if let img = cache[key] { return img }
        let w = max(1, width(text, bold: bold))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: cell,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.shouldAntialias = false
        ctx.cgContext.setAllowsFontSmoothing(false)
        ctx.cgContext.setShouldSmoothFonts(false)
        let attrs: [NSAttributedString.Key: Any] = [.font: font(bold: bold), .foregroundColor: color]
        // draw(at:) places the bottom of the line box, not the baseline: lift it by the font's
        // descent only, or the baseline lands 2 rows high and Ä, Ö, Ü and É lose their tops.
        let y = CGFloat(cell - baseline) - (-font(bold: bold).descender).rounded()
        var x = 0
        for (ch, adv) in advances(text, bold: bold) {
            (ch as NSString).draw(at: NSPoint(x: CGFloat(x), y: y), withAttributes: attrs)
            if overstrikes(bold) { (ch as NSString).draw(at: NSPoint(x: CGFloat(x + 1), y: y), withAttributes: attrs) }
            x += adv
        }
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: w, height: cell))
        img.addRepresentation(rep)
        if cache.count > 400 { cache.removeAll() }
        cache[key] = img
        return img
    }

    /// A Start menu label, one of Windows' pixels per point like the menu around it: its 13-row
    /// cell centred in `row`, the odd spare row below (Bevel95, "Start menu").
    static func drawMenuLabel(_ text: String, color: NSColor, x: CGFloat, in row: NSRect, scale: CGFloat) {
        let top = row.maxY - ((row.height - CGFloat(cell)) / 2).rounded(.down)
        draw(text, color: color, x: x, baselineY: top - CGFloat(baseline), pixel: pixel(1, scale: scale), scale: scale)
    }

    /// Draws `text` with its left edge at `x` and its baseline at `baselineY` (points), each of its
    /// pixels `pixel` points wide.
    static func draw(_ text: String, bold: Bool = false, color: NSColor = .black,
                     x: CGFloat, baselineY: CGFloat, pixel p: CGFloat, scale: CGFloat) {
        guard !text.isEmpty, let img = image(text, bold: bold, color: color) else { return }
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        let rect = NSRect(x: snap(x), y: snap(baselineY - CGFloat(cell - baseline) * p),
                          width: img.size.width * p, height: CGFloat(cell) * p)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = .none
        img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }
}
