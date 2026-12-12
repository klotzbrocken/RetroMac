import AppKit

/// A GEM alert or dialog (D7): centred on the screen in the grey box of Desktop Info (`_2.png`),
/// its lines centred, the buttons below with the default one in a three-point line. Return takes
/// the default, Esc Cancel where there is one, else the last button.
final class GEMDialog {
    /// `input`: an editable 8.3 name after its label, as in TOS's New Folder dialog.
    enum Line { case text(String), rule, logo, gap, input(String) }

    private static var open: [NSPanel] = []

    static func show(_ lines: [Line], buttons: [String], completion: ((Int) -> Void)? = nil) {
        let view = GEMDialogView(lines: lines, buttons: buttons)
        present(view, size: view.preferredSize,
                title: lines.compactMap { if case .text(let s) = $0 { return s }; return nil }.first ?? "Alert") { close in
            view.finish = { close($0); completion?($0) }
        }
    }

    /// A GEM panel for `view`, `size` in units, centred on the main screen; `bind` hands the view
    /// the closure that closes the panel with the chosen button.
    static func present(_ view: GEMView, size: NSSize, title: String, bind: (@escaping (Int) -> Void) -> Void) {
        let pts = GEMView.points(size)
        let screen = NSScreen.screens.first ?? NSScreen.main!
        let f = NSRect(x: (screen.frame.midX - pts.width / 2).rounded(), y: (screen.frame.midY - pts.height / 2).rounded(), width: pts.width, height: pts.height)
        let p = GEMDialogPanel(contentRect: f, styleMask: [.borderless], backing: .buffered, defer: false)
        p.level = .modalPanel
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.title = title   // what VoiceOver reads first
        view.frame = NSRect(origin: .zero, size: pts)
        bind { [weak p] _ in
            guard let p else { return }
            p.orderOut(nil)
            open.removeAll { $0 === p }
        }
        p.contentView = view
        open.append(p)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(view)
    }

    /// TOS's New Folder dialog: a name typed into "________.___", upper case as GEMDOS kept it;
    /// nil when cancelled or left empty.
    static func askFolderName(completion: @escaping (String?) -> Void) {
        let view = GEMDialogView(lines: [.text("NEW FOLDER"), .gap, .input("Name: ")], buttons: ["OK", "Cancel"])
        present(view, size: view.preferredSize, title: "New Folder") { close in
            view.finish = { choice in
                close(choice)
                completion(choice == 0 && !view.typed.isEmpty ? view.typed : nil)
            }
        }
    }

    /// Desktop Info, as TOS 4.04 put it up (`_2.png`).
    static func desktopInfo() {
        show([.text("GEM, Graphic Environment Manager"), .gap, .text("TOS"), .rule, .gap, .logo, .gap, .gap,
              .text("Copyright © 1985-1993"), .text("Atari Corporation"), .text("Digital Research, Inc."), .text(" All Rights Reserved")],
             buttons: ["OK"])
    }

    /// Show Info: the full name the label may have cut, where the copy lies, its version.
    static func info(for app: GEMApp) {
        guard !app.missing else { show([.text("Application Information"), .rule, .gap, .text(app.name), .text("in \(app.location)"), .text("Its disk is not connected.")], buttons: ["OK"]); return }
        let version = Bundle(url: app.url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        show([.text("Application Information"), .rule, .gap, .text(app.name), .text("in \(app.location)")]
             + (version.map { [.text("Version \($0)")] } ?? []), buttons: ["OK"])
    }

    static func info(for item: GEMDesktopView.Item) {
        var lines: [Line] = [.text("Item Information"), .rule, .gap, .text(item.name)]
        switch item.kind {
        case .boot(let u), .volume(let u):
            let v = try? u.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
            let fmt = ByteCountFormatter()
            if let total = v?.volumeTotalCapacity { lines.append(.text("\(fmt.string(fromByteCount: Int64(total))) in all")) }
            if let free = v?.volumeAvailableCapacityForImportantUsage { lines.append(.text("\(fmt.string(fromByteCount: free)) free")) }
        case .floppy:
            if let disk = FloppyDrive.shared.inserted {
                lines += [.text(disk.label), .text("\(disk.usage.used) bytes used"), .text("\(disk.usage.free) bytes free")]
            } else { lines.append(.text("No disk in the drive")) }
        case .apps: lines.append(.text("Every application on this Mac"))
        case .trash: lines.append(.text("The Mac's Trash"))
        case .app(let u):
            lines.append(.text("in \(u.deletingLastPathComponent().path)"))
            if item.missing { lines.append(.text("Not reachable: its disk is not connected.")) }
        case .printer: lines.append(.text("RetroMac's dot matrix printer"))
        case .more: lines.append(.text("Applications without room"))
        }
        show(lines, buttons: ["OK"])
    }
}

final class GEMDialogPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class GEMDialogView: GEMView {
    let lines: [GEMDialog.Line]
    let buttons: [String]
    var finish: ((Int) -> Void)?
    private var pressed: Int?
    /// What was typed into an `input` line.
    private(set) var typed = ""

    init(lines: [GEMDialog.Line], buttons: [String]) {
        self.lines = lines; self.buttons = buttons
        super.init(frame: .zero)
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private static func height(_ l: GEMDialog.Line) -> CGFloat {
        switch l { case .text, .input: return GEMChrome.rowH; case .rule: return 8; case .logo: return 30; case .gap: return 16 }
    }
    private var buttonSize: NSSize {
        NSSize(width: max(74, CGFloat(buttons.map(\.count).max() ?? 0) * GEMChrome.charW + 26), height: 26)
    }
    var preferredSize: NSSize {
        let textW = lines.compactMap { if case .text(let s) = $0 { return GEMChrome.textWidth(s) }; return nil }.max() ?? 0
        let w = max(288, textW + 64, CGFloat(buttons.count) * (buttonSize.width + 24) + 40)
        return NSSize(width: w, height: 24 + lines.reduce(0) { $0 + Self.height($1) } + 16 + buttonSize.height + 18)
    }
    func buttonRect(_ i: Int) -> NSRect {
        let s = buttonSize, gap: CGFloat = 24
        let total = CGFloat(buttons.count) * s.width + CGFloat(buttons.count - 1) * gap
        return NSRect(x: (bounds.midX - total / 2).rounded() + CGFloat(i) * (s.width + gap), y: bounds.height - 18 - s.height, width: s.width, height: s.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        GEMChrome.dialog(bounds)
        var y: CGFloat = 24
        for l in lines {
            switch l {
            case .text(let s): GEMChrome.text(s, at: NSPoint(x: (bounds.midX - GEMChrome.textWidth(s) / 2).rounded(), y: y))
            case .rule:
                // The dimmed row of dashes under "TOS".
                NSColor.black.setFill()
                var x = (bounds.midX - 116).rounded()
                while x < bounds.midX + 116 {
                    for c in 1...6 { NSRect(x: x + CGFloat(c), y: y + 2 + CGFloat((c + 1) % 2), width: 1, height: 1).fill() }
                    x += 8
                }
            case .logo: GEMChrome.bitmap(GEMChrome.fuji, at: NSPoint(x: (bounds.midX - 14).rounded(), y: y), color: .black)
            case .gap: break
            case .input(let label):
                let field = label + Self.template(typed)
                GEMChrome.text(field, at: NSPoint(x: (bounds.midX - GEMChrome.textWidth(field) / 2).rounded(), y: y))
            }
            y += Self.height(l)
        }
        for (i, b) in buttons.enumerated() { GEMChrome.button(buttonRect(i), title: b, isDefault: i == 0, pressed: pressed == i) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let i = buttons.indices.first(where: { buttonRect($0).contains(p) }) else { return }
        pressed = i; needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let was = pressed
        pressed = nil; needsDisplay = true
        if let i = was, buttonRect(i).contains(p) { finish?(i) }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: finish?(0)
        case 53: finish?(buttons.firstIndex(of: "Cancel") ?? buttons.count - 1)
        case 51 where hasInput: typed = String(typed.dropLast()); needsDisplay = true
        default:
            guard hasInput, let c = event.characters?.uppercased().first, Self.accepts(c, after: typed) else { super.keyDown(with: event); return }
            typed.append(c); needsDisplay = true
        }
    }

    private var hasInput: Bool { lines.contains { if case .input = $0 { return true }; return false } }

    /// GEMDOS's characters, eight before the dot and three after.
    static func accepts(_ c: Character, after s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        if c == "." { return !s.isEmpty && parts.count == 1 }
        guard "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-!#$%&'()@^{}~".contains(c) else { return false }
        return parts.count == 1 ? s.count < 8 : (parts.last?.count ?? 0) < 3
    }

    /// The typed name in TOS's "________.___" form.
    static func template(_ s: String) -> String {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let base = parts.first ?? "", ext = parts.count > 1 ? parts[1] : ""
        return base.padding(toLength: 8, withPad: "_", startingAt: 0) + "." + ext.padding(toLength: 3, withPad: "_", startingAt: 0)
    }

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        lines.compactMap { if case .text(let s) = $0 { return s }; return nil }.joined(separator: ", ")
    }
    override func accessibilityChildren() -> [Any]? {
        axParts = buttons.indices.map { i in AccessibleHotspot.make(in: self, label: buttons[i], rect: buttonRect(i)) { [weak self] in self?.finish?(i) } }
        return axParts
    }
}

// MARK: - Set Color & Style (the View menu)

extension GEMDialog {
    /// The desktop's colour and fill pattern, chosen from GEM's swatches; OK keeps them.
    static func colorAndStyle() {
        let view = GEMStyleView(frame: .zero)
        present(view, size: GEMStyleView.size, title: "Set Color & Style") { close in
            view.finish = { choice in
                close(choice)
                guard choice == 0 else { return }
                UserDefaults.standard.set(GEMChrome.colours[view.colour], forKey: "gemDeskColor")
                UserDefaults.standard.set(view.pattern, forKey: "gemDeskPattern")
                GEMDesktopController.shared.styleChanged()
            }
        }
    }
}

final class GEMStyleView: GEMView {
    static let size = NSSize(width: 304, height: 176)
    var finish: ((Int) -> Void)?
    private(set) var colour = max(0, GEMChrome.colours.firstIndex(of: UserDefaults.standard.string(forKey: "gemDeskColor") ?? GEMChrome.blue) ?? 0)
    private(set) var pattern = GEMChrome.deskPattern
    private var pressed: Int?
    private let buttons = ["OK", "Cancel"]

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func swatch(_ i: Int, row: Int) -> NSRect { NSRect(x: 24 + CGFloat(i) * 33, y: row == 0 ? 54 : 102, width: 28, height: 22) }
    func buttonRect(_ i: Int) -> NSRect { NSRect(x: 64 + CGFloat(i) * 104, y: bounds.height - 18 - 26, width: 74, height: 26) }

    override func draw(_ dirtyRect: NSRect) {
        GEMChrome.dialog(bounds)
        let title = "Set Color & Style"
        GEMChrome.text(title, at: NSPoint(x: (bounds.midX - GEMChrome.textWidth(title) / 2).rounded(), y: 12))
        GEMChrome.text("Color", at: NSPoint(x: 24, y: 34))
        GEMChrome.text("Pattern", at: NSPoint(x: 24, y: 82))
        let c = NSColor.fromHex(GEMChrome.colours[colour])
        for i in GEMChrome.colours.indices {
            let r = swatch(i, row: 0)
            GEMChrome.fillDesk(r, colour: NSColor.fromHex(GEMChrome.colours[i]), pattern: pattern)
            GEMChrome.outline(r.insetBy(dx: -1, dy: -1), width: i == colour ? 3 : 1)
        }
        for i in GEMChrome.patterns.indices {
            let r = swatch(i, row: 1)
            GEMChrome.fillDesk(r, colour: c, pattern: i)
            GEMChrome.outline(r.insetBy(dx: -1, dy: -1), width: i == pattern ? 3 : 1)
        }
        for (i, b) in buttons.enumerated() { GEMChrome.button(buttonRect(i), title: b, isDefault: i == 0, pressed: pressed == i) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = GEMChrome.colours.indices.first(where: { swatch($0, row: 0).insetBy(dx: -2, dy: -2).contains(p) }) { colour = i; needsDisplay = true; return }
        if let i = GEMChrome.patterns.indices.first(where: { swatch($0, row: 1).insetBy(dx: -2, dy: -2).contains(p) }) { pattern = i; needsDisplay = true; return }
        if let i = buttons.indices.first(where: { buttonRect($0).contains(p) }) { pressed = i; needsDisplay = true }
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let was = pressed
        pressed = nil; needsDisplay = true
        if let i = was, buttonRect(i).contains(p) { finish?(i) }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: finish?(0)
        case 53: finish?(1)
        case 123: colour = (colour + GEMChrome.colours.count - 1) % GEMChrome.colours.count; needsDisplay = true
        case 124: colour = (colour + 1) % GEMChrome.colours.count; needsDisplay = true
        case 125: pattern = (pattern + 1) % GEMChrome.patterns.count; needsDisplay = true
        case 126: pattern = (pattern + GEMChrome.patterns.count - 1) % GEMChrome.patterns.count; needsDisplay = true
        default: super.keyDown(with: event)
        }
    }

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Set Color & Style" }
    override func accessibilityChildren() -> [Any]? {
        var parts = GEMChrome.colours.indices.map { i in
            AccessibleHotspot.make(in: self, label: "Color \(i + 1)\(i == colour ? ", chosen" : "")", rect: swatch(i, row: 0)) { [weak self] in self?.colour = i; self?.needsDisplay = true }
        }
        parts += GEMChrome.patterns.indices.map { i in
            AccessibleHotspot.make(in: self, label: "Pattern \(i + 1)\(i == pattern ? ", chosen" : "")", rect: swatch(i, row: 1)) { [weak self] in self?.pattern = i; self?.needsDisplay = true }
        }
        parts += buttons.indices.map { i in AccessibleHotspot.make(in: self, label: buttons[i], rect: buttonRect(i)) { [weak self] in self?.finish?(i) } }
        axParts = parts
        return parts
    }
}
