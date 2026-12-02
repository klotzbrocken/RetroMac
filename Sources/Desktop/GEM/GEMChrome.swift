import AppKit

/// Atari TOS 4.04's GEM desktop, measured off the Falcon030 screenshots in `Downloads/Tos404`
/// (the 640 × 480 "tos404-multilingual" series) and the Lastenheft's 16:9 and 16:10 mock-ups.
/// Measures are GEM units, one Falcon pixel each, drawn at `scale` points (`GEMView`).
enum GEMChrome {
    /// Points per GEM unit. The Lastenheft "Überarbeitung Atari TOS 4.04" doubles the Falcon's
    /// 640 × 480 pixels ("TOS original", a 32 × 32 icon is 64 points); the "50%" desktop
    /// resolution in Settings draws a unit as one point, everything at half that size.
    static var scale: CGFloat = scale(for: UserDefaults.standard.string(forKey: "gemResolution"))
    static func scale(for resolution: String?) -> CGFloat { resolution == "half" ? 1 : 2 }

    /// The free desktop, RGB 158/190/255 in the blue series; the turquoise #00AAA9 of the second
    /// 4.04 picture was another user's setting, offered in Set Color & Style.
    static let blue = "#9EBEFF"
    static var desk: NSColor { NSColor.fromHex(UserDefaults.standard.string(forKey: "gemDeskColor") ?? blue) }
    /// The grey of dialogs and window gadgets, and their shade.
    static let face = NSColor.fromHex("#CFCFCF")
    static let shade = NSColor.fromHex("#B2B2B2")

    /// The menu bar: 18 rows of white and a black rule, the titles each a space either side.
    static let barHeight: CGFloat = 19
    static let charW: CGFloat = 8, rowH: CGFloat = 16
    /// An icon's cell on the desktop and in APPS: 92 across, 55 down, wide enough for "PowerPoint"
    /// on a line of its own; the 32 × 32 picture centred at the top, the label's lines under it.
    static let cellW: CGFloat = 92, cellH: CGFloat = 55
    static let iconSize: CGFloat = 32
    /// A label line: the 8 × 8 font with a row above and below, two units of white either side.
    static let lineH: CGFloat = 10, labelPad: CGFloat = 2
    /// Characters on a label line, and the room the running mark keeps on an app's first line.
    static let lineChars = 11
    static let markRoom: CGFloat = 7

    // MARK: The system font

    /// A line of the 8 × 16 system font with the top of its cell at `p` (flipped view).
    static func text(_ s: String, at p: NSPoint, color: NSColor = .black) {
        GEMFont.draw(s, face: GEMFont.system, at: p, color: color)
    }
    static func textWidth(_ s: String) -> CGFloat { GEMFont.width(s) }

    // MARK: Icon labels

    /// A name broken for a label: at spaces, case kept, two lines at most; what does not fit ends
    /// in an ellipsis. `first` is the first line's room, the running mark's taken off for an app.
    static func wrap(_ name: String, first: Int = lineChars, rest: Int = lineChars, maxLines: Int = 2) -> [String] {
        var words = name.split(separator: " ").map(String.init)
        var lines: [String] = [], line = ""
        func room() -> Int { lines.isEmpty ? first : rest }
        while !words.isEmpty, lines.count < maxLines {
            let w = words[0]
            let joined = line.isEmpty ? w : line + " " + w
            if joined.count <= room() { line = joined; words.removeFirst(); continue }
            if line.isEmpty { line = String(w.prefix(room())); words[0] = String(w.dropFirst(room())) }   // longer than a line
            lines.append(line); line = ""
        }
        if !line.isEmpty, lines.count < maxLines { lines.append(line); line = "" }
        if !words.isEmpty || !line.isEmpty, let last = lines.popLast() {
            let r = lines.isEmpty ? first : rest
            lines.append(String(last.prefix(r - 1)) + "…")
        }
        return lines
    }

    /// Where an icon's parts lie in its cell: the picture centred at the top, each label line in a
    /// box of its own width under it. Drawing, hits, the rubber band and VoiceOver all use this.
    struct IconLayout {
        let icon: NSRect
        let lines: [(text: String, box: NSRect)]
        let isApp: Bool
        /// Selected, the label is one black block over both lines, as wide as the widest.
        var block: NSRect {
            guard let f = lines.first?.box else { return .zero }
            let minX = lines.map(\.box.minX).min() ?? f.minX, maxX = lines.map(\.box.maxX).max() ?? f.maxX
            return NSRect(x: minX, y: f.minY, width: maxX - minX, height: CGFloat(lines.count) * lineH)
        }
        var frame: NSRect { lines.reduce(icon) { $0.union($1.box) } }
        func contains(_ p: NSPoint) -> Bool { icon.contains(p) || lines.contains { $0.box.contains(p) } }
        func intersects(_ r: NSRect) -> Bool { icon.intersects(r) || lines.contains { $0.box.intersects(r) } }
    }

    static func iconLayout(cell: NSRect, name: String, isApp: Bool) -> IconLayout {
        let icon = NSRect(x: (cell.midX - iconSize / 2).rounded(.down), y: cell.minY, width: iconSize, height: iconSize)
        let mark = isApp ? markRoom : 0
        let texts = wrap(name, first: lineChars - (isApp ? 1 : 0))
        let lines = texts.enumerated().map { i, t -> (text: String, box: NSRect) in
            let w = GEMFont.width(t) + 2 * labelPad + (i == 0 ? mark : 0)
            return (t, NSRect(x: (cell.midX - w / 2).rounded(.down), y: icon.maxY + CGFloat(i) * lineH, width: w, height: lineH))
        }
        return IconLayout(icon: icon, lines: lines, isApp: isApp)
    }

    /// An icon as GEM put it down: the picture, the drive letter in its window, the label in
    /// white boxes, white on one black block when selected; a running app's diamond before its name.
    static func drawIcon(_ picture: NSImage?, letter: Character?, letterAt: NSPoint = NSPoint(x: 13, y: 19),
                         layout l: IconLayout, selected: Bool, running: Bool = false, dimmed: Bool = false) {
        picture?.draw(in: l.icon, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        if dimmed { checker(l.icon, color: .white) }
        if let letter { smallText(String(letter), at: NSPoint(x: l.icon.minX + letterAt.x, y: l.icon.minY + letterAt.y), color: .black) }
        if selected { NSColor.black.setFill(); l.block.fill() } else { NSColor.white.setFill(); l.lines.forEach { $0.box.fill() } }
        let ink: NSColor = selected ? .white : .black
        for (i, line) in l.lines.enumerated() {
            var x = line.box.minX + labelPad
            if i == 0, l.isApp {
                if running { diamond(at: NSPoint(x: x, y: line.box.minY + 2), color: ink) }
                x += markRoom
            }
            GEMFont.draw(line.text, face: GEMFont.label, at: NSPoint(x: x, y: line.box.minY + 1), color: ink)
        }
    }

    /// The running mark, ◆: a diamond five units across (ten points at TOS original), black on the
    /// white label, white on the inverted one.
    static func diamond(at p: NSPoint, color: NSColor) {
        color.setFill()
        for (y, (x, w)) in [(2, 1), (1, 3), (0, 5), (1, 3), (2, 1)].enumerated() {
            NSRect(x: p.x + CGFloat(x), y: p.y + CGFloat(y), width: CGFloat(w), height: 1).fill()
        }
    }

    // MARK: The desktop's colour and pattern (Set Color & Style)

    /// GEM's fill patterns, eight rows of eight, the top bit the left pixel; 0 is plain colour.
    static let patterns: [[UInt8]] = [
        [0, 0, 0, 0, 0, 0, 0, 0],
        [0x80, 0, 0x08, 0, 0x80, 0, 0x08, 0],
        [0x88, 0, 0x22, 0, 0x88, 0, 0x22, 0],
        [0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55, 0xAA, 0x55],
        [0xFF, 0, 0, 0, 0xFF, 0, 0, 0],
        [0x88, 0x88, 0x88, 0x88, 0x88, 0x88, 0x88, 0x88],
        [0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01],
        [0xFF, 0x80, 0x80, 0x80, 0xFF, 0x08, 0x08, 0x08],
    ]
    static let colours = [blue, "#00AAA9", "#CFCFCF", "#FFFFFF", "#55AA55", "#AA5555", "#FFFF55", "#AA55AA"]
    static var deskPattern: Int { min(max(0, UserDefaults.standard.integer(forKey: "gemDeskPattern")), patterns.count - 1) }

    /// One pattern cell as a pattern colour, in points: AppKit lays patterns out in the window's
    /// own space, not the view's units.
    static func patternColour(_ i: Int) -> NSColor? {
        guard i > 0, i < patterns.count else { return nil }
        let rows = patterns[i], s = scale
        let img = NSImage(size: NSSize(width: 8 * s, height: 8 * s), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, bits) in rows.enumerated() { for x in 0..<8 where bits & (0x80 >> x) != 0 { NSRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s).fill() } }
            return true
        }
        return NSColor(patternImage: img)
    }

    static func fillDesk(_ r: NSRect, colour: NSColor = desk, pattern: Int = deskPattern) {
        colour.setFill(); r.fill()
        if let p = patternColour(pattern) { p.setFill(); r.fill(using: .sourceOver) }
    }

    // MARK: The small font of the drive letters

    /// The 6 × 6 font GEM wrote under desktop icons, five rows of five dots in a six-dot cell,
    /// read off the blue series' labels. The labels now use the 8 × 8 font (Lastenheft: readable
    /// from a normal seat); the drive letter in the disk's window keeps the small one.
    static let small: [Character: [UInt8]] = {
        func g(_ rows: [String]) -> [UInt8] { rows.map { (UInt8($0, radix: 2) ?? 0) << 3 } }   // column 0 in the top bit
        let t: [Character: [String]] = [
            "A": ["01110", "10001", "11111", "10001", "10001"], "B": ["11110", "10001", "11110", "10001", "11110"],
            "C": ["01111", "10000", "10000", "10000", "01111"], "D": ["11110", "10001", "10001", "10001", "11110"],
            "E": ["11111", "10000", "11110", "10000", "11111"], "F": ["11111", "10000", "11110", "10000", "10000"],
            "G": ["01111", "10000", "10011", "10001", "01111"], "H": ["10001", "10001", "11111", "10001", "10001"],
            "I": ["01110", "00100", "00100", "00100", "01110"], "J": ["00111", "00010", "00010", "10010", "01100"],
            "K": ["01001", "01010", "01100", "01010", "01001"], "L": ["01000", "01000", "01000", "01000", "01111"],
            "M": ["10001", "11011", "10101", "10001", "10001"], "N": ["10001", "11001", "10101", "10011", "10001"],
            "O": ["01110", "10001", "10001", "10001", "01110"], "P": ["11110", "10001", "11110", "10000", "10000"],
            "Q": ["01110", "10001", "10101", "10010", "01101"], "R": ["11110", "10001", "11110", "10100", "10011"],
            "S": ["01111", "10000", "01110", "00001", "11110"], "T": ["11111", "00100", "00100", "00100", "00100"],
            "U": ["10001", "10001", "10001", "10001", "01111"], "V": ["10001", "10001", "10001", "01010", "00100"],
            "W": ["10001", "10001", "10101", "11011", "10001"], "X": ["10001", "01010", "00100", "01010", "10001"],
            "Y": ["10001", "10001", "01010", "00100", "00100"], "Z": ["11111", "00010", "00100", "01000", "11111"],
            "Ä": ["01010", "01110", "10001", "11111", "10001"], "Ö": ["01010", "01110", "10001", "10001", "01110"],
            "Ü": ["01010", "00000", "10001", "10001", "01111"],
            "0": ["01110", "10011", "10101", "11001", "01110"], "1": ["00100", "01100", "00100", "00100", "01110"],
            "2": ["11110", "00001", "01110", "10000", "11111"], "3": ["11110", "00001", "00110", "00001", "11110"],
            "4": ["00110", "01010", "10010", "11111", "00010"], "5": ["11111", "10000", "11110", "00001", "11110"],
            "6": ["01110", "10000", "11110", "10001", "01110"], "7": ["11111", "00001", "00010", "00100", "00100"],
            "8": ["01110", "10001", "01110", "10001", "01110"], "9": ["01110", "10001", "01111", "00001", "01110"],
            ".": ["00000", "00000", "00000", "00110", "00110"], "-": ["00000", "00000", "01110", "00000", "00000"],
            "_": ["00000", "00000", "00000", "00000", "11111"], "&": ["01100", "10010", "01101", "10010", "01101"],
            "'": ["00100", "00100", "00000", "00000", "00000"], "(": ["00010", "00100", "00100", "00100", "00010"],
            ")": ["01000", "00100", "00100", "00100", "01000"], "+": ["00000", "00100", "01110", "00100", "00000"],
            ":": ["00000", "00100", "00000", "00100", "00000"], "!": ["00100", "00100", "00100", "00000", "00100"],
            "?": ["01110", "00001", "00110", "00000", "00100"], "/": ["00001", "00010", "00100", "01000", "10000"],
            ",": ["00000", "00000", "00000", "00100", "01000"], " ": ["00000", "00000", "00000", "00000", "00000"],
        ]
        return t.mapValues(g)
    }()

    /// Text in the small font, its first cell's top left at `p`.
    static func smallText(_ s: String, at p: NSPoint, color: NSColor) {
        color.setFill()
        for (i, ch) in s.enumerated() {
            guard let rows = small[ch] else { continue }
            for (y, bits) in rows.enumerated() where bits != 0 {
                for x in 0..<6 where bits & (0x80 >> x) != 0 {
                    NSRect(x: p.x + CGFloat(i * 6 + x), y: p.y + CGFloat(y), width: 1, height: 1).fill()
                }
            }
        }
    }

    // MARK: Bitmaps

    /// A one-colour bitmap, "#" set, anything else clear, rows from the top.
    static func bitmap(_ rows: [String], at p: NSPoint, color: NSColor) {
        color.setFill()
        for (y, row) in rows.enumerated() {
            for (x, c) in row.enumerated() where c == "#" {
                NSRect(x: p.x + CGFloat(x), y: p.y + CGFloat(y), width: 1, height: 1).fill()
            }
        }
    }

    /// The close box's mark (the window in `_3.png`).
    static let closeMark = [".#####.", "..###..", "#.###.#", "#..#..#", "##.#.##", "##...##", "##.#.##", "#..#..#", "#.###.#", "..###..", ".#####."]
    /// The full box's mark.
    static let fullMark = [".#####", "######", "##....", "##....", "##.###", "##.###", "##..##", "##..##", "##..##", "##..##", "######", ".####."]
    /// The menu's tick, 8 across.
    static let tick = ["       #", "       #", "      ##", "      ##", "     ## ", "     ## ", "#   ##  ", "#   ##  ", "## ##   ", " # ##   ", " ###    ", "  ##    ", "  #     "]
    /// The Atari mark in Desktop Info, 29 × 30, off `_2.png`.
    static let fuji = [
        "          ## ### ##          ", "          ## ### ##          ", "          ## ### ##          ", "          ## ### ##          ",
        "          ## ### ##          ", "          ## ### ##          ", "         ### ### ###         ", "         ### ### ###         ",
        "         ### ### ###         ", "         ### ### ###         ", "        #### ### ####        ", "        #### ### ####        ",
        "       ##### ### #####       ", "      #####  ###  #####      ", "     ######  ###  ######     ", "   #######   ###   #######   ",
        "#########    ###    #########", "########     ###     ########", "######       ###       ######", "####         ###         ####",
        "                             ", "   #  ######  #    #####   ##", "  ### ###### ###   ######  ##", "  ###   ##   ###   ##  ### ##",
        " ## ##  ##  ## ##  ##  ### ##", " ## ##  ##  ## ##  ## ###  ##", "####### ## ####### ## ##   ##", "####### ## ####### ## ###  ##",
        "##   ## ## ##   ## ##  ### ##", "##   ## ## ##   ## ##   ## ##",
    ]

    /// Half the pixels in `r`, alternately: the stipple GEM put over dimmed text and into slider tracks.
    static func checker(_ r: NSRect, color: NSColor) {
        color.setFill()
        let x0 = Int(r.minX), y0 = Int(r.minY)
        for y in y0..<Int(r.maxY) {
            var x = x0 + ((x0 + y) & 1)
            while x < Int(r.maxX) { NSRect(x: x, y: y, width: 1, height: 1).fill(); x += 2 }
        }
    }

    /// A raised gadget: white along the top and left, the shade along the bottom and right, grey between.
    static func raised(_ r: NSRect) {
        face.setFill(); r.fill()
        NSColor.white.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width - 1, height: 1).fill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height - 1).fill()
        shade.setFill()
        NSRect(x: r.minX + 1, y: r.maxY - 1, width: r.width - 1, height: 1).fill()
        NSRect(x: r.maxX - 1, y: r.minY + 1, width: 1, height: r.height - 1).fill()
    }

    /// A 1 pt black outline inside `r`.
    static func outline(_ r: NSRect, width w: CGFloat = 1) {
        NSColor.black.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: w).fill()
        NSRect(x: r.minX, y: r.maxY - w, width: r.width, height: w).fill()
        NSRect(x: r.minX, y: r.minY, width: w, height: r.height).fill()
        NSRect(x: r.maxX - w, y: r.minY, width: w, height: r.height).fill()
    }

    /// A dialog box (Desktop Info in `_2.png`): a grey edge and two white rows outside on the top
    /// and left, three of the shade on the bottom and right, then three of black around the grey face.
    static func dialog(_ r: NSRect) {
        shade.setFill(); r.fill()
        face.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width - 3, height: 1).fill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height - 3).fill()
        NSColor.white.setFill()
        NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 4, height: 2).fill(); NSRect(x: r.minX + 1, y: r.minY + 1, width: 2, height: r.height - 4).fill()
        let inner = NSRect(x: r.minX + 3, y: r.minY + 3, width: r.width - 6, height: r.height - 6)
        face.setFill(); inner.fill()
        outline(inner, width: 3)
    }

    /// A button: raised, in a black line (three for the default one), its label centred.
    static func button(_ r: NSRect, title: String, isDefault: Bool, pressed: Bool = false) {
        let w: CGFloat = isDefault ? 3 : 1
        outline(r, width: w)
        let inner = r.insetBy(dx: w, dy: w)
        if pressed { NSColor.black.setFill(); inner.fill() } else { raised(inner) }
        text(title, at: NSPoint(x: (r.midX - textWidth(title) / 2).rounded(), y: (r.midY - 8).rounded()), color: pressed ? .white : .black)
    }
}

/// A GEM surface: flipped, its bounds in GEM units, so its frame is `GEMChrome.scale` times as
/// large in points and every unit lands on whole device pixels on Retina and 1× screens alike.
class GEMView: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); rescale() }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); rescale() }
    func rescale() {
        let b = NSSize(width: frame.width / GEMChrome.scale, height: frame.height / GEMChrome.scale)
        if bounds.size != b { setBoundsSize(b) }
    }
    /// A size in units as the frame size in points.
    static func points(_ s: NSSize) -> NSSize { NSSize(width: s.width * GEMChrome.scale, height: s.height * GEMChrome.scale) }

    /// GEM's arrow over its own surfaces; the busy form while the surface really keeps the user waiting.
    var busy = false {
        didSet {
            guard busy != oldValue, let window else { return }
            window.invalidateCursorRects(for: self)
            if window.isKeyWindow, bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
                GEMCursors.cursor(busy ? GEMCursors.busy : GEMCursors.arrow).set()
            }
        }
    }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: GEMCursors.cursor(busy ? GEMCursors.busy : GEMCursors.arrow)) }
}

/// GEM's window bar over other apps' windows (TitleBarOverlayController's `.gem`): the APPS
/// window's top row, drawn in GEM units at the desktop's resolution. Grey gadgets in black lines,
/// the title centred in the 8 × 16 font; behind, the marks turn white, as in the Falcon's windows.
enum GEMOverlayBar {
    static let units: CGFloat = 20

    static func draw(_ b: NSRect, title: String, front: Bool, buttons: [(ChromeButtonKind, NSRect)], pressed: (ChromeButtonKind) -> Bool) {
        let s = GEMChrome.scale
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.scaleBy(x: s, y: s)
        defer { NSGraphicsContext.restoreGraphicsState() }
        let w = (b.width / s).rounded(.down), g = units
        let ink: NSColor = front ? .black : .white
        func unit(_ r: NSRect) -> NSRect { NSRect(x: r.minX / s, y: r.minY / s, width: r.width / s, height: r.height / s) }
        func gadget(_ r: NSRect, down: Bool) {
            GEMChrome.outline(r)
            if down { NSColor.black.setFill(); r.insetBy(dx: 1, dy: 1).fill() } else { GEMChrome.raised(r.insetBy(dx: 1, dy: 1)) }
        }
        let left = buttons.filter { $0.0 == .close }.map { unit($0.1).maxX }.max() ?? 0
        let right = buttons.filter { $0.0 != .close }.map { unit($0.1).minX }.min() ?? w
        let bar = NSRect(x: left - 1, y: 0, width: right - left + 2, height: g)
        gadget(bar, down: false)
        let maxChars = max(0, Int((bar.width - 16) / GEMChrome.charW))
        let t = title.count > maxChars ? String(title.prefix(max(0, maxChars - 1))) + "…" : title
        GEMChrome.text(t, at: NSPoint(x: (bar.midX - GEMChrome.textWidth(t) / 2).rounded(), y: 2), color: ink)
        for (k, r0) in buttons {
            let r = unit(r0), down = pressed(k)
            gadget(r, down: down)
            let c: NSColor = down ? .white : ink
            switch k {
            case .close: GEMChrome.bitmap(GEMChrome.closeMark, at: NSPoint(x: (r.midX - 3).rounded(.down), y: (r.midY - 5).rounded(.down)), color: c)
            case .maximize: GEMChrome.bitmap(GEMChrome.fullMark, at: NSPoint(x: (r.midX - 3).rounded(.down), y: (r.midY - 6).rounded(.down)), color: c)
            default:
                // MultiTOS's iconify box: the window, and the small one it becomes in its bottom left corner.
                GEMChrome.bitmap(["#########", "#.......#", "#.......#", "#.......#", "####....#", "####....#", "####....#", "####....#", "#########"],
                                 at: NSPoint(x: (r.midX - 4).rounded(.down), y: (r.midY - 4).rounded(.down)), color: c)
            }
        }
    }
}

// MARK: - Window gadgets shared by APPS and drive A

extension GEMChrome {
    /// A window gadget: outlined, raised.
    static func gadget(_ r: NSRect) { outline(r); raised(r.insetBy(dx: 1, dy: 1)) }

    /// The hollow arrows of the scroll boxes: 0 up, 1 down, 2 left, 3 right.
    static func scrollArrow(_ r: NSRect, _ dir: Int, _ ink: NSColor) {
        let up = ["...#...", "..#.#..", ".#...#.", "##...##", "..#.#..", "..#.#..", "..#.#..", "..###.."]
        var rows = up
        switch dir {
        case 1: rows = up.reversed()
        case 2, 3:
            rows = (0..<7).map { x in String((0..<8).map { y in Array(up[y])[x] }) }
            if dir == 3 { rows = rows.map { String($0.reversed()) } }
        default: break
        }
        let w = CGFloat(rows.first?.count ?? 0), h = CGFloat(rows.count)
        bitmap(rows, at: NSPoint(x: (r.midX - w / 2).rounded(), y: (r.midY - h / 2).rounded()), color: ink)
    }

    /// The slider in a track: its length the visible share, its place the scrolled share.
    static func thumb(in track: NSRect, vertical: Bool, total: CGFloat, visible: CGFloat, offset: CGFloat, minimum: CGFloat) -> NSRect {
        let len = vertical ? track.height : track.width
        let t = total <= visible ? len : max(minimum, (len * visible / total).rounded())
        let off = total <= visible ? 0 : ((len - t) * offset / (total - visible)).rounded()
        return vertical ? NSRect(x: track.minX, y: track.minY + off, width: track.width, height: t)
                        : NSRect(x: track.minX + off, y: track.minY, width: t, height: track.height)
    }

    /// The stippled track with its slider.
    static func track(_ track: NSRect, thumb: NSRect) {
        NSColor.white.setFill(); track.fill()
        checker(track.insetBy(dx: 1, dy: 1), color: .black)
        outline(track)
        gadget(thumb)
    }
}
