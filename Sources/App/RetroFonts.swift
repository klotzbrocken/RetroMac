import AppKit

/// The bitmap faces RetroMac ships for its own chrome, registered for this process on first
/// use. Chicago's stand-in for Platinum menus, Pixel Operator for desktop labels.
enum RetroFonts {
    private static var registered = false

    private static func registerIfNeeded() {
        guard !registered else { return }
        registered = true
        for name in ["Fonts/ChiKareGo2.ttf", "Fonts/PixelOperator.ttf", "Fonts/DejaVuSans.ttf", "Fonts/DejaVuSans-Bold.ttf", "Fonts/DejaVuSans-Oblique.ttf",
                     "Widgets/AppFolder/FindersKeepers.woff2"] {
            guard let u = Bundle.main.resourceURL?.appendingPathComponent(name),
                  FileManager.default.fileExists(atPath: u.path) else { continue }
            CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil)   // already registered → harmless error
        }
    }

    /// ChiKareGo2 (Giles Booth, CC BY): Chicago 12 as a 16 px bitmap. The size is a multiple of
    /// 16 for clean pixels; anything else blurs.
    static func chicago(_ size: CGFloat = 16) -> NSFont {
        registerIfNeeded()
        return NSFont(name: "ChiKareGo2", size: size) ?? NSFont(name: "Charcoal", size: size) ?? .systemFont(ofSize: size)
    }

    /// FindersKeepers (Giles Booth): Geneva 9 as a 16 px bitmap, the Finder's names. It has ASCII
    /// only: a name with more is set in macOS's own Geneva 9, the outline of the same letters.
    static var geneva9: NSFont {
        registerIfNeeded()
        return NSFont(name: "FindersKeepers", size: 16) ?? NSFont(name: "Geneva", size: 9) ?? .systemFont(ofSize: 9)
    }

    /// `font`, or `other` for a text with letters it lacks: one face for the whole name rather
    /// than single letters from another.
    static func covering(_ text: String, _ font: NSFont, else other: NSFont?) -> NSFont {
        let has = CTFontCopyCharacterSet(font) as CharacterSet
        return text.unicodeScalars.allSatisfy(has.contains) ? font : other ?? font
    }

    /// DejaVu Sans (Bitstream Vera licence), AmigaOS 4.1's system face.
    static func dejaVu(_ size: CGFloat, bold: Bool = false) -> NSFont {
        registerIfNeeded()
        return NSFont(name: bold ? "DejaVuSans-Bold" : "DejaVuSans", size: size)
            ?? NSFont(name: "Verdana", size: size) ?? .systemFont(ofSize: size)
    }

    /// A font by name, registered the same way, for themes that name one of the shipped faces.
    static func named(_ name: String, size: CGFloat) -> NSFont? {
        registerIfNeeded()
        return NSFont(name: name, size: size)
    }
}
