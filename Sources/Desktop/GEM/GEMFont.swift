import AppKit

/// The Atari ST's two system fonts, 8 × 8 and 8 × 16, in the ST's own code page, as EmuTOS has
/// them (bios/fnt_st_8x8.c and fnt_st_8x16.c, Copyright © 2001-2021 The EmuTOS development team,
/// GPL version 2 or any later version, so they ship under RetroMac's GPL-3.0). The Falcon ROM's
/// own bitmaps are not proven identical (Lastenheft "Überarbeitung Atari TOS 4.04", Maße und Schrift).
/// One glyph pixel is one unit of the GEM views, which RetroMac draws at two points.
enum GEMFont {
    struct Face {
        let height: Int
        /// 256 glyphs one after the other, `height` bytes each, the left pixel in the top bit.
        let glyphs: [UInt8]
    }
    static let system = Face(height: 16, glyphs: Array(Data(base64Encoded: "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")!))
    static let label = Face(height: 8, glyphs: Array(Data(base64Encoded: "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")!))

    /// The code page above ASCII: the letters and signs a Mac app's name is likely to carry.
    static let upper: [Character: UInt8] = ["Ç": 0x80, "ü": 0x81, "é": 0x82, "â": 0x83, "ä": 0x84, "à": 0x85, "å": 0x86, "ç": 0x87, "ê": 0x88, "ë": 0x89, "è": 0x8A, "ï": 0x8B, "î": 0x8C, "ì": 0x8D, "Ä": 0x8E, "Å": 0x8F, "É": 0x90, "æ": 0x91, "Æ": 0x92, "ô": 0x93, "ö": 0x94, "ò": 0x95, "û": 0x96, "ù": 0x97, "ÿ": 0x98, "Ö": 0x99, "Ü": 0x9A, "¢": 0x9B, "£": 0x9C, "¥": 0x9D, "ß": 0x9E, "ƒ": 0x9F, "á": 0xA0, "í": 0xA1, "ó": 0xA2, "ú": 0xA3, "ñ": 0xA4, "Ñ": 0xA5, "ª": 0xA6, "º": 0xA7, "¿": 0xA8, "¬": 0xAA, "½": 0xAB, "¼": 0xAC, "¡": 0xAD, "«": 0xAE, "»": 0xAF, "ã": 0xB0, "õ": 0xB1, "Ø": 0xB2, "ø": 0xB3, "œ": 0xB4, "Œ": 0xB5, "À": 0xB6, "Ã": 0xB7, "Õ": 0xB8, "¨": 0xB9, "´": 0xBA, "†": 0xBB, "¶": 0xBC, "©": 0xBD, "®": 0xBE, "™": 0xBF, "§": 0xDD, "µ": 0xE6, "±": 0xF1, "°": 0xF8, "·": 0xFA, "²": 0xFD, "³": 0xFE]

    /// The character's place in the ST code page, nil when the ST had no such character.
    static func code(_ c: Character) -> UInt8? {
        if let a = c.asciiValue, a >= 0x20, a < 0x7F { return a }
        if let u = upper[c] { return u }
        switch c {
        case "…": return nil   // drawn as three dots by `draw`
        case "’", "‘": return 0x27
        case "“", "”": return 0x22
        case "–", "—": return 0x2D
        default: return nil
        }
    }

    static func width(_ s: String) -> CGFloat { CGFloat(s.count * 8) }

    /// `s` with the top left of its first cell at `p`. A character the ST could not show comes from
    /// the Mac's own fonts, fitted into its cell, so a Japanese name stays readable.
    static func draw(_ s: String, face: Face, at p: NSPoint, color: NSColor) {
        color.setFill()
        for (i, ch) in s.enumerated() {
            let x0 = p.x + CGFloat(i * 8)
            if ch == "…" {
                for d in 0..<3 { NSRect(x: x0 + CGFloat(1 + d * 2 + d / 2), y: p.y + CGFloat(face.height - face.height / 8 - 1), width: 1, height: 1).fill() }
                continue
            }
            guard let code = code(ch) else { fallback(ch, in: NSRect(x: x0, y: p.y, width: 8, height: CGFloat(face.height)), color: color); color.setFill(); continue }
            let base = Int(code) * face.height
            for y in 0..<face.height {
                let bits = face.glyphs[base + y]
                guard bits != 0 else { continue }
                var x = 0
                while x < 8 {
                    guard bits & (0x80 >> x) != 0 else { x += 1; continue }
                    var run = 1
                    while x + run < 8, bits & (0x80 >> (x + run)) != 0 { run += 1 }
                    NSRect(x: x0 + CGFloat(x), y: p.y + CGFloat(y), width: CGFloat(run), height: 1).fill()
                    x += run
                }
            }
        }
    }

    private static func fallback(_ ch: Character, in cell: NSRect, color: NSColor) {
        let size = min(cell.height, 9) * 0.95
        let font = NSFont.systemFont(ofSize: size, weight: .bold)
        let s = NSAttributedString(string: String(ch), attributes: [.font: font, .foregroundColor: color])
        let w = s.size().width
        NSGraphicsContext.saveGraphicsState()
        // A wide glyph is squeezed into its eight units rather than pushing the next one away.
        if let ctx = NSGraphicsContext.current?.cgContext, w > cell.width {
            ctx.translateBy(x: cell.minX, y: 0); ctx.scaleBy(x: cell.width / w, y: 1); ctx.translateBy(x: -cell.minX, y: 0)
        }
        s.draw(at: NSPoint(x: w > cell.width ? cell.minX : cell.minX + (cell.width - w) / 2, y: cell.midY - s.size().height / 2))
        NSGraphicsContext.restoreGraphicsState()
    }
}
