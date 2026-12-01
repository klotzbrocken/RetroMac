import AppKit

/// GEM's mouse forms on GEM's own surfaces (every `GEMView`: the desktop, the menu bar, APPS and the
/// dialogs): the arrow, and the busy form while RetroMac really makes the user wait. Elsewhere the
/// Mac's pointer stays. The forms are EmuTOS's, from the AES's mouse form resource `aes/mform.rsc`
/// (forms 0 ARROW and 2 HRGLASS, Copyright © The EmuTOS development team, GPL version 2 or any later
/// version, so they ship under RetroMac's GPL-3.0). EmuTOS draws an hourglass where Atari's AES had
/// its busy bee; the bee itself is not taken from a ROM.
enum GEMCursors {
    struct Form {
        /// 16 rows of 16 pixels, the left pixel in the top bit: the mask is drawn white, the data black.
        let mask: [UInt16], data: [UInt16]
        let hot: NSPoint
    }

    static let arrow = Form(
        mask: [0xC000, 0xE000, 0xF000, 0xF800, 0xFC00, 0xFE00, 0xFF00, 0xFF80, 0xFFC0, 0xFFE0, 0xFE00, 0xEF00, 0xCF00, 0x8780, 0x0780, 0x0380],
        data: [0x0000, 0x4000, 0x6000, 0x7000, 0x7800, 0x7C00, 0x7E00, 0x7F00, 0x7F80, 0x7C00, 0x6C00, 0x4600, 0x0600, 0x0300, 0x0300, 0x0000],
        hot: NSPoint(x: 0, y: 0))

    static let busy = Form(
        mask: [0xFFFF, 0xFFFF, 0xFFFF, 0x7FFE, 0x7FFE, 0x3FFC, 0x1FF8, 0x0FF0, 0x0FF0, 0x1FF8, 0x3FFC, 0x7FFE, 0x7FFE, 0xFFFF, 0xFFFF, 0xFFFF],
        data: [0x0000, 0x7FFE, 0x2004, 0x1008, 0x1448, 0x0AB0, 0x0560, 0x02C0, 0x0340, 0x04A0, 0x0910, 0x1088, 0x12A8, 0x3554, 0x7FFE, 0x0000],
        hot: NSPoint(x: 8, y: 8))

    /// The form as an image of 16 units at `scale` points a unit, with 1× and 2× pixels, each
    /// pixel a hard square (no smoothing).
    static func image(_ f: Form, scale: CGFloat) -> NSImage {
        let pts = 16 * scale
        let img = NSImage(size: NSSize(width: pts, height: pts))
        for factor in [1, 2] {
            let px = Int(pts) * factor, cell = px / 16
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: px * 4, bitsPerPixel: 32),
                  let buf = rep.bitmapData else { continue }
            memset(buf, 0, px * px * 4)
            for y in 0..<16 {
                for x in 0..<16 {
                    let bit = UInt16(0x8000) >> x
                    let v: UInt8
                    if f.data[y] & bit != 0 { v = 0 } else if f.mask[y] & bit != 0 { v = 255 } else { continue }
                    for yy in y * cell..<(y + 1) * cell {
                        for xx in x * cell..<(x + 1) * cell {
                            let o = (yy * px + xx) * 4
                            buf[o] = v; buf[o + 1] = v; buf[o + 2] = v; buf[o + 3] = 255
                        }
                    }
                }
            }
            rep.size = img.size
            img.addRepresentation(rep)
        }
        return img
    }

    private static var cache: [String: NSCursor] = [:]
    /// The cursor at the desktop's scale, its hot spot the form's in points.
    static func cursor(_ f: Form) -> NSCursor {
        let s = GEMChrome.scale
        let key = "\(f.data)@\(s)"
        if let c = cache[key] { return c }
        let c = NSCursor(image: image(f, scale: s), hotSpot: NSPoint(x: f.hot.x * s, y: f.hot.y * s))
        cache[key] = c
        return c
    }
}
