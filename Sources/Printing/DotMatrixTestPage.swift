import AppKit
import PDFKit

/// The LQ-850's SelecType keys and the test page they set (Lastenheft 61): a font, a pitch and
/// condensed type, for the printer's own sample page only, never for a PDF. Kept for the next one.
struct SelecType: Equatable {
    enum Face: String, CaseIterable { case draft = "DRAFT", roman = "ROMAN", sans = "SANS SERIF" }
    enum Pitch: String, CaseIterable { case cpi10 = "10 CPI", cpi12 = "12 CPI", cpi15 = "15 CPI", ps = "PS" }

    var face = Face.roman
    var pitch = Pitch.cpi10
    var condensed = false

    /// Condensed only goes with 10 and 12 CPI (17 and 20 then), as in the first draft.
    var condensable: Bool { pitch == .cpi10 || pitch == .cpi12 }

    /// Characters per inch, nil for proportional spacing.
    var cpi: CGFloat? {
        switch pitch {
        case .cpi10: return condensed ? 17.14 : 10
        case .cpi12: return condensed ? 20 : 12
        case .cpi15: return 15
        case .ps: return nil
        }
    }

    /// FONT steps DRAFT, ROMAN, SANS SERIF and round; the empty SLOT A and B are skipped.
    mutating func nextFace() { face = Face.allCases[(Face.allCases.firstIndex(of: face)! + 1) % Face.allCases.count] }
    mutating func nextPitch() {
        pitch = Pitch.allCases[(Pitch.allCases.firstIndex(of: pitch)! + 1) % Pitch.allCases.count]
        if !condensable { condensed = false }
    }

    private var font: NSFont {
        let size: CGFloat = pitch == .cpi15 ? 9.5 : 12
        let name: String
        switch face {
        case .draft: name = "Monaco"
        case .roman: name = pitch == .ps ? "Times-Roman" : "Courier"
        case .sans: name = "Helvetica"
        }
        return NSFont(name: name, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    // MARK: - Stored

    static var saved: SelecType {
        get {
            let d = UserDefaults.standard
            var s = SelecType()
            if let f = d.string(forKey: "dotMatrixFont").flatMap(Face.init) { s.face = f }
            if let p = d.string(forKey: "dotMatrixPitch").flatMap(Pitch.init) { s.pitch = p }
            s.condensed = d.bool(forKey: "dotMatrixCondensed") && s.condensable
            return s
        }
        set {
            let d = UserDefaults.standard
            d.set(newValue.face.rawValue, forKey: "dotMatrixFont")
            d.set(newValue.pitch.rawValue, forKey: "dotMatrixPitch")
            d.set(newValue.condensed, forKey: "dotMatrixCondensed")
        }
    }

    // MARK: - Setting type

    /// One line at `origin` (top left, in a flipped context): fixed pitch puts each character in
    /// its own cell, narrowed where it is wider; PS sets the face's own widths. Returns its width.
    @discardableResult
    func draw(_ text: String, at origin: CGPoint) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        guard let cpi else {
            let s = NSAttributedString(string: text, attributes: attrs)
            s.draw(at: origin)
            return s.size().width
        }
        let cell = 72 / cpi
        guard let ctx = NSGraphicsContext.current?.cgContext else { return 0 }
        for (i, c) in text.enumerated() {
            let s = NSAttributedString(string: String(c), attributes: attrs)
            let w = s.size().width
            let k = min(1, cell / max(w, 0.1))
            ctx.saveGState()
            ctx.translateBy(x: origin.x + CGFloat(i) * cell + (cell - w * k) / 2, y: origin.y)
            ctx.scaleBy(x: k, y: 1)
            s.draw(at: .zero)
            ctx.restoreGState()
        }
        return CGFloat(text.count) * cell
    }

    /// What the keys are set to, as the page heads it.
    var caption: String { [face.rawValue, pitch.rawValue, condensed ? "CONDENSED" : nil].compactMap { $0 }.joined(separator: "  ") }
    static let sample = "The quick brown fox jumps over the lazy dog. 0123456789"

    /// The test page: what the keys are set to, the character set, a measure line with an inch
    /// ruler under it (60 characters take six inches at 10 CPI) and a sample sentence. Letter size.
    func page() -> PDFDocument {
        let size = CGSize(width: 612, height: 792), left: CGFloat = 72, line: CGFloat = 12   // six lines an inch
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let cg = CGContext(consumer: consumer, mediaBox: &box, nil) else { return PDFDocument() }
        cg.beginPDFPage(nil)
        cg.translateBy(x: 0, y: size.height); cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        var y: CGFloat = 72
        func put(_ s: String) { draw(s, at: CGPoint(x: left, y: y)); y += line }
        put("RETROMAC DOT MATRIX  TEST PAGE")
        put(caption)
        y += line
        let chars = String((32...126).map { Character(UnicodeScalar($0)) })
        let perLine = cpi.map { Int((6.5 * $0).rounded(.down)) } ?? 64
        var rest = Substring(chars)
        while !rest.isEmpty { put(String(rest.prefix(perLine))); rest = rest.dropFirst(perLine) }
        y += line
        if let cpi {
            let measure = String(repeating: "1234567890", count: 6)
            put(measure)
            // The ruler: a line as long as the 60 characters, a tick at every inch.
            let inches = 60 / cpi
            cg.setStrokeColor(gray: 0, alpha: 1); cg.setLineWidth(1)
            cg.move(to: CGPoint(x: left, y: y)); cg.addLine(to: CGPoint(x: left + inches * 72, y: y))
            for i in 0...Int(inches.rounded(.down)) {
                cg.move(to: CGPoint(x: left + CGFloat(i) * 72, y: y)); cg.addLine(to: CGPoint(x: left + CGFloat(i) * 72, y: y + 6))
            }
            cg.strokePath()
            y += line
            put(String(format: "60 characters = %.2f inches", inches))
        } else {
            put("PS: proportional spacing, no fixed measure")
        }
        y += line
        put(Self.sample)
        NSGraphicsContext.restoreGraphicsState()
        cg.endPDFPage(); cg.closePDF()
        return PDFDocument(data: data as Data) ?? PDFDocument()
    }

    /// The sample line as the keys set it, shown at once when one is pressed.
    func probe() -> NSImage {
        let size = CGSize(width: 260, height: 18)
        return NSImage(size: size, flipped: true) { _ in
            NSColor.clear.set()
            draw(String(Self.sample.prefix(cpi.map { Int(260 / (72 / $0)) } ?? 40)), at: CGPoint(x: 0, y: 2))
            return true
        }
    }
}
