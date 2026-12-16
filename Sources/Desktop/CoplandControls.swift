import AppKit

/// Copland D11E4's push button, measured off its "Portable Digital Document Maker" message: 20 px
/// high, two-tone bevel, and around the default one a second ring 3 px out. A real NSButton, so
/// Return, VoiceOver and the mouse work as everywhere.
final class CoplandButton: NSButton {
    static let ring: CGFloat = 3
    private let standard: Bool

    /// `face` is the button itself; the default's ring lies outside it.
    init(_ title: String, face: NSRect, standard: Bool = false, target: AnyObject?, action: Selector) {
        self.standard = standard
        super.init(frame: standard ? face.insetBy(dx: -Self.ring, dy: -Self.ring) : face)
        self.title = title.plain
        self.target = target; self.action = action
        isBordered = false
        setButtonType(.momentaryChange)
        if standard { keyEquivalent = "\r" }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    static func width(_ title: String) -> CGFloat {
        max(58, ceil(title.plain.size(withAttributes: [.font: PlatinumMenuController.font]).width) + 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        func grey(_ v: Int) -> NSColor { NSColor(white: CGFloat(v) / 255, alpha: 1) }
        // Corners stepped by whole pixels, `cut` of them off the first row and one fewer each row on.
        func box(_ r: NSRect, _ cut: CGFloat, _ c: NSColor) {
            c.setFill()
            for i in stride(from: CGFloat(0), through: cut, by: 1) { NSRect(x: r.minX + cut - i, y: r.minY + i, width: r.width - 2 * (cut - i), height: r.height - 2 * i).fill() }
        }
        if standard {
            box(bounds, 3, .black); box(bounds.insetBy(dx: 1, dy: 1), 2, grey(0x77))
            box(NSRect(x: 1, y: 1, width: bounds.width - 3, height: bounds.height - 3), 2, grey(0xDD))
            box(NSRect(x: 2, y: 2, width: bounds.width - 4, height: bounds.height - 4), 2, grey(0xAA))
        }
        let f = standard ? bounds.insetBy(dx: Self.ring, dy: Self.ring) : bounds
        let down = isHighlighted
        box(f, 2, .black)
        box(f.insetBy(dx: 1, dy: 1), 1, grey(down ? 0x55 : 0xFF))
        box(NSRect(x: f.minX + 2, y: f.minY + 2, width: f.width - 3, height: f.height - 3), 1, grey(down ? 0x99 : 0x77))
        box(NSRect(x: f.minX + 2, y: f.minY + 2, width: f.width - 4, height: f.height - 4), 0, grey(down ? 0x77 : 0xDD))
        let font = PlatinumMenuController.font
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: down ? NSColor.white : .black]
        let w = ceil(title.size(withAttributes: attrs).width)
        title.draw(at: NSPoint(x: (f.midX - w / 2).rounded(), y: (f.midY - (font.ascender - font.descender) / 2).rounded()), withAttributes: attrs)
    }
}

private extension String {
    /// With the punctuation the bitmap faces have.
    var plain: String {
        [("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{2026}", "...")].reduce(self) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}

/// Copland's frame without a title bar, as its messages had it: black, a light edge above and to
/// the left, a dark one below and to the right.
private final class CoplandAlertView: AboutChromeView {
    private let text: String
    private let textRect: NSRect
    private var buttons: [CoplandButton] = []
    var chosen: ((Int) -> Void)?

    private static func style() -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle(); p.minimumLineHeight = 16; p.maximumLineHeight = 16
        return [.font: PlatinumMenuController.font, .foregroundColor: NSColor.black, .paragraphStyle: p]
    }

    init(_ text: String, buttons titles: [String], standard: Int) {
        self.text = text.plain
        let width: CGFloat = 374, textW: CGFloat = 278
        let h = ceil((self.text as NSString).boundingRect(with: NSSize(width: textW, height: 2000), options: [.usesLineFragmentOrigin], attributes: Self.style()).height)
        textRect = NSRect(x: 78, y: 13, width: textW, height: h)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: max(h, 48) + 13 + 16 + 20 + 13))
        // The default is the rightmost; the others go to its left in the order they are named.
        var right = width - 12
        for i in titles.indices.reversed() {
            let w = CoplandButton.width(titles[i])
            let b = CoplandButton(titles[i], face: NSRect(x: right - w, y: frame.height - 33, width: w, height: 20), standard: i == standard, target: self, action: #selector(pressed(_:)))
            b.tag = i
            addSubview(b); buttons.append(b)
            right -= w + 14
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func pressed(_ sender: NSButton) { chosen?(sender.tag) }

    override func draw(_ dirtyRect: NSRect) {
        CoplandFrame.draw(bounds)
        CoplandFrame.stopSign.draw(in: NSRect(x: 23, y: 13, width: 32, height: 32), from: .zero, operation: .sourceOver, fraction: 1,
                                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        (text as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin], attributes: Self.style())
    }
    override func accessibilityLabel() -> String? { text }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityChildren() -> [Any]? { buttons }
}

private enum CoplandFrame {
    static func fill(_ r: NSRect, _ v: Int) { NSColor(white: CGFloat(v) / 255, alpha: 1).setFill(); r.fill() }
    static func draw(_ b: NSRect) {
        fill(b, 0)
        fill(b.insetBy(dx: 1, dy: 1), 0x55)
        fill(NSRect(x: 1, y: 1, width: b.width - 3, height: b.height - 3), 0xBB)
        fill(NSRect(x: 2, y: 2, width: b.width - 4, height: b.height - 4), 0x99)
        fill(NSRect(x: 2, y: 2, width: b.width - 5, height: b.height - 5), 0xFF)
        fill(NSRect(x: 3, y: 3, width: b.width - 6, height: b.height - 6), 0xDD)
    }
    /// A white hand on a black octagon, drawn for RetroMac after the look of D11E4's own.
    static let stopSign: NSImage = {
        let hand = ["................................", "................................", "................................",
                    "...............##...............", "............##.##.##............", "............##.##.##............",
                    "............##.##.##.##.........", "............##.##.##.##.........", "............##.##.##.##.........",
                    "............##.##.##.##.........", "............##.##.##.##.........", "............##.##.##.##.........",
                    "............##.##.##.##.........", "............##.##.##.##.........", "............###########..##.....",
                    "............###########.###.....", "............###########.###.....", "............##############......",
                    "............##############......", "............#############.......", "............#############.......",
                    "............############........", "............############........", ".............##########.........",
                    ".............##########.........", "..............########..........", "..............########..........",
                    "................................"]
        return NSImage(size: NSSize(width: 32, height: 32), flipped: true) { _ in
            NSColor.black.setFill()
            for y in 0..<32 {   // the octagon, 9 px off each corner
                let cut = max(0, 9 - min(y, 31 - y))
                NSRect(x: cut, y: y, width: 32 - 2 * cut, height: 1).fill()
            }
            NSColor.white.setFill()
            for (y, row) in hand.enumerated() { for (x, c) in row.enumerated() where c == "#" { NSRect(x: x - 2, y: y + 1, width: 1, height: 1).fill() } }
            return true
        }
    }()
}

/// Copland's message box, for RetroMac's own questions under that theme. macOS's dialogs stay its own.
enum CoplandAlert {
    static func makeView(_ text: String, buttons: [String], standard: Int, chosen: @escaping (Int) -> Void) -> NSView {
        let v = CoplandAlertView(text, buttons: buttons, standard: standard)
        v.chosen = chosen
        return v
    }

    /// The button pressed; Escape and ⌘W are `cancel`.
    static func run(_ text: String, buttons: [String] = ["OK"], standard: Int = 0, cancel: Int = 0) -> Int {
        let view = makeView(text, buttons: buttons, standard: standard) { NSApp.stopModal(withCode: .init(rawValue: $0)) }
        let w = AboutWindow.make(view, title: "Message")
        w.onClose = { NSApp.stopModal(withCode: .init(rawValue: cancel)) }
        w.level = .modalPanel
        NSApp.activate(ignoringOtherApps: true)
        let answer = NSApp.runModal(for: w).rawValue
        w.onClose = nil
        w.close()
        return buttons.indices.contains(answer) ? answer : cancel
    }
}

/// Copland's window with a title bar that only closes: the control panel and About This Computer.
class CoplandWindowView: AboutChromeView {
    let title: String
    init(title: String, size: NSSize) { self.title = title; super.init(frame: NSRect(origin: .zero, size: size)) }
    required init?(coder: NSCoder) { fatalError() }
    override var closeRect: NSRect { NSRect(x: 5, y: 4, width: 13, height: 13) }

    override func draw(_ dirtyRect: NSRect) {
        CoplandFrame.draw(bounds)
        let bar = NSRect(x: 0, y: 0, width: bounds.width, height: PlatinumBar.height)
        PlatinumBar.drawBar(bar, active: active, stripes: active)
        if active {
            CoplandFrame.fill(NSRect(x: closeRect.minX - 2, y: closeRect.minY, width: closeRect.width + 4, height: closeRect.height), 0xDA)
            ChromeAssets.image(dir: "copland", base: "close", state: closePressed ? .pressed : .normal)?
                .draw(in: closeRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        }
        PlatinumBar.drawTitle(title, icon: nil, in: bar, active: active, minX: closeRect.maxX + 8, maxX: bounds.width - closeRect.maxX - 8)
        let face = NSRect(x: 5, y: PlatinumBar.height, width: bounds.width - 10, height: bounds.height - PlatinumBar.height - 5)
        CoplandFrame.fill(face, 0); CoplandFrame.fill(face.insetBy(dx: 1, dy: 1), 0xFF)
        CoplandFrame.fill(NSRect(x: face.minX + 2, y: face.minY + 2, width: face.width - 3, height: face.height - 3), 0xDD)
    }
    static var small: NSFont { RetroFonts.geneva9 }
    func text(_ s: String, x: CGFloat, y: CGFloat, width: CGFloat, font: NSFont = small, right: Bool = false) {
        let p = NSMutableParagraphStyle(); p.alignment = right ? .right : .left; p.lineBreakMode = .byTruncatingTail
        (s.plain as NSString).draw(in: NSRect(x: x, y: y, width: width, height: 18), withAttributes: [.font: font, .foregroundColor: NSColor.black, .paragraphStyle: p])
    }
}

/// About This Computer under Copland: what the theme is and what this Mac is, each on its own.
final class CoplandAboutView: CoplandWindowView {
    private let disk = CoplandFolder.volume(of: URL(fileURLWithPath: "/"))
    init() {
        super.init(title: "About This Computer", size: NSSize(width: 340, height: 196))
        let w = CoplandButton.width("System Information\u{2026}")
        addSubview(CoplandButton("System Information\u{2026}", face: NSRect(x: bounds.width - 18 - w, y: bounds.height - 38, width: w, height: 20), target: self, action: #selector(information)))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func information() { AppleMenuController.openTarget("/System/Applications/Utilities/System Information.app") }

    var facts: [(label: String, value: String)] {
        [("System:", "macOS " + ClassicAbout.versionLine), ("Processor:", ClassicAbout.processor),
         ("Built-in Memory:", ClassicAbout.size(ProcessInfo.processInfo.physicalMemory)),
         ("Startup Disk:", FileManager.default.displayName(atPath: "/") + ", " + CoplandFolder.size(disk?.free) + " available")]
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        ThemeManager.shared.activeTheme?.iconResource("computer.png").flatMap(NSImage.init(contentsOf:))?
            .draw(in: NSRect(x: 18, y: 34, width: 32, height: 32), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        text("Mac OS 8 (Copland D11E4)", x: 62, y: 34, width: 260, font: PlatinumMenuController.font)
        text("A RetroMac \(version) theme over this Mac\u{2019}s own system", x: 62, y: 52, width: 260)
        CoplandFrame.fill(NSRect(x: 16, y: 76, width: bounds.width - 32, height: 1), 0x99)
        CoplandFrame.fill(NSRect(x: 16, y: 77, width: bounds.width - 32, height: 1), 0xFF)
        for (i, f) in facts.enumerated() {
            text(f.label, x: 16, y: 86 + CGFloat(i) * 16, width: 96, right: true)
            text(f.value, x: 118, y: 86 + CGFloat(i) * 16, width: bounds.width - 134)
        }
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? {
        "Mac OS 8 (Copland D11E4), a RetroMac theme. " + facts.map { $0.label + " " + $0.value }.joined(separator: ". ")
    }
    override func accessibilityChildren() -> [Any]? { subviews }
}

/// Desktop Patterns: the theme's patterns by name, the chosen one tiled beside them. Nothing
/// changes on the desktop until OK.
final class CoplandPatternView: CoplandWindowView, NSTableViewDataSource, NSTableViewDelegate {
    private let patterns: [(name: String, url: URL)]
    private let list = NSTableView()
    private static let row: CGFloat = 15
    private let preview = NSRect(x: 186, y: 36, width: 160, height: 152)
    private let apply: (String) -> Void

    init(patterns: [(name: String, url: URL)], current: String?, apply: @escaping (String) -> Void) {
        self.patterns = patterns; self.apply = apply
        super.init(title: "Desktop Patterns", size: NSSize(width: 364, height: 246))
        // All names on view; more than ten scroll.
        let box = NSRect(x: 18, y: 36, width: 154, height: 152)
        let scroll = NSScrollView(frame: box.insetBy(dx: 1, dy: 1))
        let column = NSTableColumn(identifier: .init("name"))
        column.width = scroll.frame.width
        list.addTableColumn(column)
        list.headerView = nil; list.rowHeight = Self.row; list.intercellSpacing = .zero; list.style = .plain
        list.backgroundColor = .white; list.focusRingType = .none
        list.setAccessibilityLabel("Patterns")
        list.dataSource = self; list.delegate = self
        list.target = self; list.doubleAction = #selector(ok)
        scroll.documentView = list; scroll.drawsBackground = true; scroll.backgroundColor = .white
        scroll.automaticallyAdjustsContentInsets = false
        scroll.hasVerticalScroller = patterns.count > 10; scroll.borderType = .noBorder
        addSubview(scroll)
        if let i = patterns.firstIndex(where: { $0.url.lastPathComponent == current }) { list.selectRowIndexes([i], byExtendingSelection: false) }
        addSubview(CoplandButton("OK", face: NSRect(x: bounds.width - 21 - 58, y: bounds.height - 39, width: 58, height: 20), standard: true, target: self, action: #selector(ok)))
        addSubview(CoplandButton("Cancel", face: NSRect(x: bounds.width - 21 - 58 - 16 - 66, y: bounds.height - 39, width: 66, height: 20), target: self, action: #selector(cancel)))
    }
    required init?(coder: NSCoder) { fatalError() }

    var selected: String? { patterns.indices.contains(list.selectedRow) ? patterns[list.selectedRow].url.lastPathComponent : nil }
    func select(_ i: Int) { list.selectRowIndexes([i], byExtendingSelection: false) }
    @objc func ok() { if let selected { apply(selected) }; window?.close() }
    @objc func cancel() { window?.close() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.initialFirstResponder = list }

    func numberOfRows(in tableView: NSTableView) -> Int { patterns.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { Row() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView(), t = NSTextField(labelWithString: patterns[row].name)
        t.font = Self.small; t.textColor = .black
        t.frame = NSRect(x: 4, y: 0, width: 146, height: Self.row)
        cell.addSubview(t); cell.textField = t
        return cell
    }
    func tableViewSelectionDidChange(_ notification: Notification) { needsDisplay = true }

    private final class Row: NSTableRowView {
        override func drawSelection(in dirtyRect: NSRect) { NSColor(srgbRed: 1, green: 0xDA / 255, blue: 0x87 / 255, alpha: 1).setFill(); bounds.fill() }
        override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        CoplandFrame.fill(NSRect(x: 18, y: 36, width: 154, height: 152), 0)
        CoplandFrame.fill(preview, 0)
        guard patterns.indices.contains(list.selectedRow), let rep = NSImageRep(contentsOf: patterns[list.selectedRow].url),
              let cg = rep.cgImage(forProposedRect: nil, context: nil, hints: nil), let ctx = NSGraphicsContext.current?.cgContext else { return }
        // Pixel for pixel, from the top-left corner on, as on the desktop.
        let inner = preview.insetBy(dx: 1, dy: 1), w = CGFloat(cg.width), h = CGFloat(cg.height)
        ctx.saveGState()
        ctx.clip(to: inner); ctx.interpolationQuality = .none
        ctx.translateBy(x: inner.minX, y: inner.minY + h); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h), byTiling: true)
        ctx.restoreGState()
    }
}

enum CoplandPatterns {
    private static weak var open: NSWindow?
    static func show() {
        guard let theme = ThemeManager.shared.activeTheme else { return }
        if let open { open.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let desk = DesktopIconsController.shared
        let w = AboutWindow.make(CoplandPatternView(patterns: theme.wallpaperOptions(), current: desk.currentWallpaperFile) { desk.pickWallpaper(file: $0) },
                                 title: "Desktop Patterns")
        open = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
