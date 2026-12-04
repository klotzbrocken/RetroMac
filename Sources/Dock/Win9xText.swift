import AppKit

/// The taskbar text of Windows 95 to 2000: an 8-point font at 96 dpi, 11 pixels per em in a cell
/// of 13 with the baseline on row 11 (Bevel95's theme spec, "Text"). 95, 98, NT 4.0 and Me used
/// the bitmap MS Sans Serif, 2000 Tahoma. macOS's Microsoft Sans Serif at 11 of the bar's pixels
/// with GDI's whole-pixel letter advances gives the same words at the same widths, drawn smooth.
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

    /// Whether the theme has the taskbar sizes (Original, Standard, Large): 95, 98, Me and NT 4.0.
    /// Only these grow their Start menu and desktop with the bar; 2000 keeps them at 1× (Audit 30, E-01).
    static var hasSizeSteps: Bool {
        ThemeManager.shared.activeTheme?.config.dock.taskbarProfile == "classic"
    }

    /// How many points one Windows pixel is in the Start menu: the taskbar size applies to the
    /// menu as well, so the two keep one size of text.
    static var menuScale: CGFloat { hasSizeSteps ? CGFloat(AppSettings.shared.dockIconScale) : 1 }

    static func font(bold: Bool = false, size: CGFloat = 11) -> NSFont {
        if tahoma { return NSFont(name: bold ? "Tahoma-Bold" : "Tahoma", size: size) ?? .systemFont(ofSize: size) }
        return NSFont(name: "MicrosoftSansSerif", size: size) ?? .systemFont(ofSize: size)
    }

    /// GDI made the bitmap font bold by drawing it twice, one pixel apart; Tahoma has a real bold.
    private static func overstrikes(_ bold: Bool) -> Bool { bold && !tahoma }

    /// One of the bar's pixels in points. Not rounded: at Standard (1.25) the text is set in its
    /// own size rather than jumping to 1 or 1.5 (Audit 30, S-03).
    static func pixel(_ unit: CGFloat, scale: CGFloat) -> CGFloat { unit }

    /// One Windows pixel in whole device pixels, for patterns that must stay a clean checkerboard.
    static func devicePixel(_ unit: CGFloat, scale: CGFloat) -> CGFloat {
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
        guard !text.isEmpty else { return }
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        // Smooth at its own size with GDI's whole-pixel advances, at every taskbar size: the bitmap
        // enlarged by 2 or 3 device pixels looked blocky beside the Mac's own text (Maik, 4 December 2026).
        let f = font(bold: bold, size: 11 * p)
        let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
        let y = snap(baselineY) - (-f.descender)
        var cx = snap(x)
        for (ch, adv) in advances(text, bold: bold) {
            (ch as NSString).draw(at: NSPoint(x: cx, y: y), withAttributes: attrs)
            if overstrikes(bold) { (ch as NSString).draw(at: NSPoint(x: cx + p, y: y), withAttributes: attrs) }
            cx += CGFloat(adv) * p
        }
    }
}
