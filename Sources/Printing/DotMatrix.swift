import AppKit
import PDFKit

/// A nine-pin dot-matrix printout of a finished PDF page (Konzept 23). The page keeps its layout,
/// type, graphics and breaks; it is sampled onto the printer's dot grid and every set dot is
/// struck through the ribbon: a soft round dot a little wider than the pitch, so neighbours
/// merge, the head's passes visible as eight-row bands with their own slight offset and ink.
/// Deterministic: the same page always prints the same dots. A simulation, matched to the
/// Epson LX-350's published figures (9 pins, up to 240 × 144 dpi, 1/6-inch line feed), not to a
/// printout.
enum DotMatrix {
    /// The dot grid, both ways: the LX-350's vertical 144 dpi, kept square so dots stay round.
    static let dpi: CGFloat = 144
    /// Output pixels per dot pitch: 288 dpi, the single dots still visible when printed again.
    static let scale = 2
    /// Rows the head lays down in one pass (eight of its nine pins print graphics).
    static let band = 8
    /// The widest paper a wide-carriage printer took, 15 × 22 inches in points: a bigger page is
    /// scaled down onto it, as a driver fits a page, so a poster can't take gigabytes.
    static let maxPage = CGSize(width: 1080, height: 1584)

    enum PrintoutError: LocalizedError {
        case page(Int), noOutput
        var errorDescription: String? {
            switch self {
            case .page(let n): return String(format: L("Page %d could not be printed."), n)
            case .noOutput: return L("The printout could not be made.")
            }
        }
    }

    struct Options: Equatable { var perforation = false }

    /// The page as the head sees it: true where a dot is struck. Grey is spread by a 4 × 4 ordered
    /// dither, as printer drivers of the day halftoned.
    static func dots(for page: PDFPage) -> (w: Int, h: Int, bits: [Bool]) {
        let box = page.bounds(for: .mediaBox)
        let k = fit(box)
        let w = max(1, Int((box.width * k / 72 * dpi).rounded())), h = max(1, Int((box.height * k / 72 * dpi).rounded()))
        var gray = [UInt8](repeating: 255, count: w * h)
        gray.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: dpi / 72 * k, y: dpi / 72 * k)
            page.draw(with: .mediaBox, to: ctx)
        }
        let bayer: [UInt8] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        var bits = [Bool](repeating: false, count: w * h)
        // A bitmap context's memory starts with the top row: top down, the way the head travels.
        for y in 0..<h {
            let src = y * w
            for x in 0..<w {
                let threshold = (Int(bayer[(y & 3) * 4 + (x & 3)]) * 16 + 8)
                bits[y * w + x] = Int(gray[src + x]) < threshold
            }
        }
        return (w, h, bits)
    }

    /// A small reproducible number in 0..<1 for a band (its ink and offset).
    static func jitter(_ n: Int, _ salt: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: n &* 0x9E37_79B9 ^ salt &* 0x85EB_CA6B)
        x ^= x >> 13; x = x &* 0xC2B2_AE3D_27D4_EB4F; x ^= x >> 29
        return Double(x % 10_000) / 10_000
    }

    /// The struck page as a grey picture at `dpi × scale`.
    static func strike(w: Int, h: Int, bits: [Bool], options: Options = Options()) -> CGImage? {
        let s = scale, W = w * s, H = h * s
        var paper = [Float](repeating: 1, count: W * H)
        // One dot's ink: a disc 2.6 output pixels across with a soft rim, on the 4 × 4 pixels
        // around its centre (a dot centre falls on a pixel corner: (x + ½) · 2 is whole).
        let r: Float = 1.3
        var kernel = [Float](repeating: 0, count: 16)
        for ky in 0..<4 { for kx in 0..<4 {
            let dx = Float(kx) - 1.5, dy = Float(ky) - 1.5
            kernel[ky * 4 + kx] = max(0, min(1, r + 0.5 - (dx * dx + dy * dy).squareRoot()))
        } }
        for y in 0..<h {
            let b = y / band
            let ink = Float(0.80 + 0.12 * jitter(b, 1))          // the ribbon wears and recovers pass by pass
            let shift = jitter(b, 2) < 0.3 ? 1 : 0               // the carriage lands a pixel off now and then
            for x in 0..<w where bits[y * w + x] {
                let bx = (x * s + s / 2) + shift - 2, by = (y * s + s / 2) - 2
                for ky in 0..<4 {
                    let py = by + ky
                    guard py >= 0, py < H else { continue }
                    for kx in 0..<4 {
                        let px = bx + kx
                        guard px >= 0, px < W else { continue }
                        paper[py * W + px] *= 1 - kernel[ky * 4 + kx] * ink
                    }
                }
            }
        }
        var bytes = [UInt8](repeating: 0, count: W * H)
        let paperTone: Float = 0.965, inkTone: Float = 0.09
        for i in 0..<(W * H) { bytes[i] = UInt8(max(0, min(255, (inkTone + (paperTone - inkTone) * paper[i]) * 255))) }
        guard let ctx = CGContext(data: &bytes, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        if options.perforation { perforate(ctx, W: W, H: H) }
        return ctx.makeImage()
    }

    /// Continuous paper's tractor strips: a hole every half inch a quarter inch in from each side,
    /// the tear line half an inch in. Drawn on the bitmap, whose rows run top down here.
    private static func perforate(_ ctx: CGContext, W: Int, H: Int) {
        let px = dpi * CGFloat(scale) / 72   // output pixels per point
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
        ctx.setStrokeColor(gray: 0.55, alpha: 1); ctx.setLineWidth(1.5)
        ctx.setFillColor(gray: 0.82, alpha: 1)
        let d = 11 * px   // a 4 mm hole
        for side in [18 * px, CGFloat(W) - 18 * px] {
            var y = 18 * px
            while y < CGFloat(H) - 9 * px {
                let r = CGRect(x: side - d / 2, y: y - d / 2, width: d, height: d)
                ctx.fillEllipse(in: r); ctx.strokeEllipse(in: r)
                y += 36 * px
            }
        }
        ctx.setLineDash(phase: 0, lengths: [4 * px, 3 * px])
        for x in [36 * px, CGFloat(W) - 36 * px] {
            ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: CGFloat(H)))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func render(_ page: PDFPage, options: Options = Options()) -> CGImage? {
        let d = dots(for: page)
        return strike(w: d.w, h: d.h, bits: d.bits, options: options)
    }

    /// Every page printed, as a PDF of the same page sizes; a page that can't be struck stops it.
    static func printout(of doc: PDFDocument, options: Options = Options(), progress: ((Int, Int) -> Void)? = nil) throws -> Data {
        let out = NSMutableData()
        guard doc.pageCount > 0, let consumer = CGDataConsumer(data: out as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw PrintoutError.noOutput }
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i), let img = render(page, options: options) else { ctx.closePDF(); throw PrintoutError.page(i + 1) }
            var box = page.bounds(for: .mediaBox)
            box.origin = .zero
            ctx.beginPage(mediaBox: &box)
            ctx.interpolationQuality = .none
            ctx.draw(img, in: box)
            ctx.endPage()
            progress?(i + 1, doc.pageCount)
        }
        ctx.closePDF()
        return out as Data
    }

    /// How much a page is scaled down to go on the widest paper; 1 for every ordinary size.
    static func fit(_ box: CGRect) -> CGFloat { min(1, maxPage.width / max(1, box.width), maxPage.height / max(1, box.height)) }

    static func png(_ img: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: img)
        rep.size = NSSize(width: CGFloat(img.width) * 72 / (dpi * CGFloat(scale)), height: CGFloat(img.height) * 72 / (dpi * CGFloat(scale)))
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: The Print dialog's PDF menu

    /// The entry in ~/Library/PDF Services: a link to RetroMac under the name the menu shows;
    /// the Print dialog hands it the PDF as a file to open.
    static var servicesFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PDF Services")
    static var serviceLink: URL {
        servicesFolder.appendingPathComponent("Print as Dot Matrix (RetroMac).app")   // one name in every language, so it is found again
    }
    /// Where the link RetroMac made points; a link left dangling counts as ours only by this,
    /// never by its name.
    private static let targetKey = "dotMatrixServiceTarget"

    /// Only a link to a RetroMac counts as ours: anything else under the name is somebody's own.
    static var isInPrintDialog: Bool {
        guard let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: serviceLink.path) else { return false }
        let target = URL(fileURLWithPath: dest, relativeTo: serviceLink.deletingLastPathComponent()).standardizedFileURL
        if let id = Bundle(url: target)?.bundleIdentifier { return ["com.retromac.app", "com.retromac.app.dev"].contains(id) }   // exact: a prefix took foreign neighbours
        return UserDefaults.standard.string(forKey: targetKey) == target.path   // since moved or deleted
    }
    static func setInPrintDialog(_ on: Bool, app: URL = Bundle.main.bundleURL) throws {
        let fm = FileManager.default
        let present = (try? fm.attributesOfItem(atPath: serviceLink.path)) != nil   // a dangling link too
        if present {
            guard isInPrintDialog else {
                throw NSError(domain: "RetroMac", code: 20, userInfo: [NSLocalizedDescriptionKey:
                    String(format: L("An item named \u{201C}%@\u{201D} is already in PDF Services. RetroMac leaves it as it is."), serviceLink.lastPathComponent)])
            }
            // Already pointing at this RetroMac: nothing to replace.
            let current = try? fm.destinationOfSymbolicLink(atPath: serviceLink.path)
            if on, current.map({ URL(fileURLWithPath: $0).standardizedFileURL }) == app.standardizedFileURL { return }
            try fm.removeItem(at: serviceLink)
        }
        guard on else { return }
        try fm.createDirectory(at: servicesFolder, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: serviceLink, withDestinationURL: app)
        UserDefaults.standard.set(app.standardizedFileURL.path, forKey: targetKey)
    }
}
