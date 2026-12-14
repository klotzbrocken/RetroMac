import AppKit
import Carbon.HIToolbox

/// A Windows 3.0 dialog (Lastenheft 65, 6), measured off GUIdebook's Task List (tasks.png) in
/// reference pixels: a black line and four pixels of the title's checkerboard round a white
/// field, the system box with its long bar, the checkered title and push buttons with a black
/// outline, a two-pixel bevel and, on the default one, a second black ring.
class Win30DialogView: NSView {
    let title: String
    var onClose: (() -> Void)?
    private var dragStart: NSPoint?

    init(title: String, ref: NSSize) {
        self.title = title
        super.init(frame: NSRect(x: 0, y: 0, width: (ref.width * Win30.u).rounded(), height: (ref.height * Win30.u).rounded()))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var g: Win30.Grid { Win30.Grid(bounds, scale: window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2) }
    var systemBox: NSRect { g.r(6, 5, 18, 18) }
    var titleBar: NSRect { g.r(25, 5, g.w - 31, 18) }

    func drawChrome() {
        let g = g, W = g.w, H = g.h, s = window?.backingScaleFactor ?? 2
        g.fill(.black, 0, 0, W, H)
        Win30.fill(g.r(1, 1, W - 2, H - 2), with: Win30.titlePattern(scale: s), phase: bounds.origin, in: self)
        g.fill(.white, 5, 4, W - 10, H - 9)
        g.fill(Win30.face, 6, 5, 18, 18)
        g.fill(.black, 8, 12, 13, 3); g.fill(.white, 9, 13, 11, 1)
        g.fill(Win30.gray, 21, 13, 1, 2); g.fill(Win30.gray, 9, 15, 13, 1)
        g.fill(.black, 24, 5, 1, 18)
        Win30.fill(titleBar, with: Win30.titlePattern(scale: s), phase: bounds.origin, in: self)
        g.fill(.black, 6, 23, W - 12, 1)
        text(title, x: nil, in: titleBar, baseline: 18, colour: .white)
    }

    /// Text in the system font, its baseline under reference row `baseline`, centred in `r` without an `x`.
    func text(_ s: String, x: CGFloat?, in r: NSRect, baseline: CGFloat, colour: NSColor, underline: Int? = nil) {
        let font = Win30.systemFont(g.u)
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: colour])
        let left = x.map { g.r($0, 0, 1, 1).minX } ?? (r.midX - a.size().width / 2).rounded()
        a.draw(at: NSPoint(x: left, y: g.r(0, baseline, 1, 0).minY + font.descender))
        if let i = underline, i < s.count {   // the mnemonic's line, one reference row under the baseline
            let pre = NSAttributedString(string: String(s.prefix(i)), attributes: [.font: font]).size().width
            let ch = NSAttributedString(string: String(Array(s)[i]), attributes: [.font: font]).size().width
            colour.setFill()
            let row = g.r(0, baseline + 1, 1, 1)
            NSRect(x: left + pre, y: row.minY, width: ch, height: row.height).fill()
        }
    }

    /// A push button at reference (x, y, w, h); `def` adds the default button's inner black ring.
    func button(_ label: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                mnemonic: Int?, def: Bool = false, pressed: Bool = false, enabled: Bool = true) {
        let g = g
        g.fill(.black, x + 1, y, w - 2, h); g.fill(.black, x, y + 1, w, h - 2)
        let (bx, by, bw, bh) = def ? (x + 1, y + 1, w - 2, h - 2) : (x, y, w, h)
        g.fill(Win30.face, bx + 1, by + 1, bw - 2, bh - 2)
        if pressed {
            g.fill(Win30.gray, bx + 1, by + 1, bw - 2, 1); g.fill(Win30.gray, bx + 1, by + 1, 1, bh - 2)
        } else {
            g.fill(Win30.gray, bx + 1, by + bh - 3, bw - 2, 2); g.fill(Win30.gray, bx + bw - 3, by + 1, 2, bh - 2)
            g.fill(.white, bx + 1, by + 1, bw - 3, 1); g.fill(.white, bx + 1, by + 2, bw - 4, 1)
            g.fill(.white, bx + 1, by + 1, 1, bh - 3); g.fill(.white, bx + 2, by + 1, 1, bh - 4)
        }
        let r = g.r(x, y, w, h).offsetBy(dx: pressed ? g.u : 0, dy: 0)
        text(label, x: nil, in: r, baseline: y + 16 + (pressed ? 1 : 0), colour: enabled ? .black : Win30.gray, underline: enabled ? mnemonic : nil)
    }

    /// The system box's menu (or a double-click on it) closes; the title bar moves the dialog.
    func handleChromeClick(_ event: NSEvent) -> Bool {
        let p = convert(event.locationInWindow, from: nil)
        if systemBox.contains(p) {
            if event.clickCount >= 2 { onClose?(); return true }
            Win31Menu.present(items: [Win31MenuItem("&Move"), Win31MenuItem("&Close", accelerator: "Alt+F4") { [weak self] in self?.onClose?() }],
                              topLeft: NSPoint(x: systemBox.minX, y: systemBox.minY), in: self)
            return true
        }
        if titleBar.contains(p) { dragStart = event.locationInWindow; return true }
        return false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, let w = window else { return }
        let o = w.frame.origin
        w.setFrameOrigin(NSPoint(x: o.x + event.locationInWindow.x - start.x, y: o.y + event.locationInWindow.y - start.y))
    }
    override func mouseUp(with event: NSEvent) { dragStart = nil }

    /// A key panel for the dialog, centred on the whole screen as 3.0's were, edges on device pixels.
    static func present(_ view: Win30DialogView) -> Win31DialogPanel {
        let p = Win31DialogPanel(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        p.level = .modalPanel
        p.hasShadow = false
        p.title = view.title
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        p.contentView = view
        if let screen = NSScreen.main {
            let s = screen.backingScaleFactor, f = screen.frame
            p.setFrameOrigin(NSPoint(x: ((f.midX - view.bounds.width / 2) * s).rounded() / s, y: ((f.midY - view.bounds.height / 2) * s).rounded() / s))
        }
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(view)
        return p
    }
}

/// Windows 3.0's Task List: 290 × 203, the list box with 13-pixel rows in the bold system font,
/// the choice black, and Switch To, End Task, Cancel over Cascade, Tile, Arrange Icons.
final class Win30TaskListView: Win30DialogView {
    static let ref = NSSize(width: 290, height: 203)

    private let tasks: [Win31TaskList.Task]
    private(set) var selected: Int
    private var scroll = 0
    private var pressed: Int?

    var onSwitch: ((Win31TaskList.Task) -> Void)?
    var onEndTask: ((Win31TaskList.Task) -> Void)?
    var onCascade: (() -> Void)?
    var onTile: (() -> Void)?
    var onArrangeIcons: (() -> Void)?

    private let buttons: [(String, Int?)] = [("Switch To", 0), ("End Task", 0), ("Cancel", nil), ("Cascade", 0), ("Tile", 0), ("Arrange Icons", 0)]
    private static let cells: [(CGFloat, CGFloat)] = [(7, 79), (96, 79), (185, 96)]
    private let rows = 7

    init(tasks: [Win31TaskList.Task], selected: Int) {
        self.tasks = tasks
        self.selected = max(0, min(selected, tasks.count - 1))
        super.init(title: "Task List", ref: Self.ref)
        scrollToSelection()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func buttonRef(_ i: Int) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        let c = Self.cells[i % 3]
        return (c.0, i < 3 ? 138 : 170, c.1, 23)
    }
    private func buttonRect(_ i: Int) -> NSRect { let b = buttonRef(i); return g.r(b.0, b.1, b.2, b.3) }
    private var listRect: NSRect { g.r(9, 28, 272, 93) }
    private var needsScroll: Bool { tasks.count > rows }
    private func rowTop(_ i: Int) -> CGFloat { 29 + CGFloat(i - scroll) * 13 }
    private func enabled(_ i: Int) -> Bool { i == 3 || i == 4 ? AXIsProcessTrusted() : true }

    override func draw(_ dirtyRect: NSRect) {
        drawChrome()
        let g = g
        g.fill(.black, 9, 28, 272, 93); g.fill(.white, 10, 29, 270, 91)
        let textW: CGFloat = needsScroll ? 270 - Win31Chrome.scrollbarThickness / g.u : 270
        NSGraphicsContext.saveGraphicsState(); g.r(10, 29, textW, 91).clip()
        for i in tasks.indices where i >= scroll && i < scroll + rows {
            let top = rowTop(i)
            if i == selected { g.fill(.black, 10, top, textW, 13) }
            text(tasks[i].title, x: 13, in: .zero, baseline: top + 11, colour: i == selected ? .white : .black)
        }
        NSGraphicsContext.restoreGraphicsState()
        if needsScroll { drawScrollBar() }
        g.fill(.black, 5, 165, g.w - 10, 2)
        for (i, b) in buttons.enumerated() {
            let r = buttonRef(i)
            button(b.0, r.0, r.1, r.2, r.3, mnemonic: b.1, def: i == 0, pressed: pressed == i, enabled: enabled(i))
        }
    }

    private var scrollBar: NSRect {
        let t = Win31Chrome.scrollbarThickness, l = g.r(10, 29, 270, 91)
        return NSRect(x: l.maxX - t, y: l.minY, width: t, height: l.height)
    }
    private func drawScrollBar() {
        let sb = scrollBar, t = Win31Chrome.scrollbarThickness
        Win31Chrome.drawScrollTrack(sb)
        Win31Chrome.drawScrollArrow(NSRect(x: sb.minX, y: sb.maxY - t, width: t, height: t), dir: .up)
        Win31Chrome.drawScrollArrow(NSRect(x: sb.minX, y: sb.minY, width: t, height: t), dir: .down)
        let frac = CGFloat(scroll) / CGFloat(max(1, tasks.count - rows))
        Win31Chrome.drawScrollThumb(NSRect(x: sb.minX, y: (sb.maxY - 2 * t - frac * (sb.height - 3 * t)).rounded(), width: t, height: t))
    }

    private func select(_ i: Int) {
        selected = max(0, min(i, tasks.count - 1))
        scrollToSelection()
        needsDisplay = true
    }
    private func scrollToSelection() {
        if selected < scroll { scroll = selected }
        if selected >= scroll + rows { scroll = selected - rows + 1 }
    }

    private func perform(_ i: Int) {
        guard enabled(i), tasks.indices.contains(selected) else { NSSound.beep(); return }
        let t = tasks[selected]
        switch i {
        case 0: onSwitch?(t)
        case 1: onEndTask?(t)
        case 2: onClose?()
        case 3: onCascade?()
        case 4: onTile?()
        default: onArrangeIcons?()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if handleChromeClick(event) { return }
        let p = convert(event.locationInWindow, from: nil)
        if needsScroll, scrollBar.contains(p) {
            let t = Win31Chrome.scrollbarThickness
            scroll = max(0, min(scroll + (p.y > scrollBar.maxY - t ? -1 : p.y < scrollBar.minY + t ? 1 : 0), tasks.count - rows))
            needsDisplay = true
            return
        }
        if listRect.contains(p) {
            let i = scroll + Int((g.r(0, 29, 1, 0).minY - p.y) / (13 * g.u))
            guard tasks.indices.contains(i) else { return }
            select(i)
            if event.clickCount >= 2 { perform(0) }
            return
        }
        if let i = buttons.indices.first(where: { buttonRect($0).contains(p) }), enabled(i) { pressed = i; needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard let i = pressed else { return }
        pressed = nil; needsDisplay = true
        if buttonRect(i).contains(convert(event.locationInWindow, from: nil)) { perform(i) }
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_UpArrow: select(selected - 1)
        case kVK_DownArrow: select(selected + 1)
        case kVK_Home: select(0)
        case kVK_End: select(tasks.count - 1)
        case kVK_Return, kVK_ANSI_KeypadEnter: perform(0)
        case kVK_Escape: onClose?()
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "s": perform(0)
            case "e": perform(1)
            case "c": perform(3)
            case "t": perform(4)
            case "a": perform(5)
            default: super.keyDown(with: event)
            }
        }
    }

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Task List" }
    override func accessibilityChildren() -> [Any]? {
        let list = tasks.indices.filter { $0 >= scroll && $0 < scroll + rows }.map { i in
            AccessibleHotspot.make(in: self, label: tasks[i].title, rect: g.r(10, rowTop(i), 270, 13)) { [weak self] in self?.select(i); self?.perform(0) }
        }
        let btns = buttons.indices.map { i -> AccessibleHotspot in
            let b = AccessibleHotspot.make(in: self, label: buttons[i].0, rect: buttonRect(i)) { [weak self] in self?.perform(i) }
            b.setAccessibilityEnabled(enabled(i))
            return b
        }
        axParts = list + btns
        return axParts
    }
}

/// Program Manager's File → Run… in 3.0 (Lastenheft 65, 5): Command Line, Run Minimized, OK,
/// Cancel and RetroMac's Browse…. Nothing typed is handed to a shell: a program item's name or its
/// DOS file name, an installed app or a file or folder that exists opens; anything else keeps
/// the line for correcting and says so in a 3.0 message.
final class Win30RunView: Win30DialogView {
    static let ref = NSSize(width: 290, height: 112)

    let field = NSTextField()
    private var minimized = false
    private var pressed: Int?
    private let resolve: (String) -> Win30Run.Target?
    var onRun: ((Win30Run.Target, Bool) -> Void)?
    var onBrowse: (() -> Void)?

    private let buttons: [(String, Int?)] = [("OK", nil), ("Cancel", nil), ("Browse...", 0)]

    init(resolve: @escaping (String) -> Win30Run.Target?) {
        self.resolve = resolve
        super.init(title: "Run", ref: Self.ref)
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .white
        field.focusRingType = .none
        field.font = Win30.systemFont(Win30.u)
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.target = self; field.action = #selector(enter)
        addSubview(field)
        NotificationCenter.default.addObserver(forName: NSControl.textDidChangeNotification, object: field, queue: .main) { [weak self] _ in self?.needsDisplay = true }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        field.frame = g.r(12, 49, 177, 17)
    }

    private var text: String { field.stringValue.trimmingCharacters(in: .whitespaces) }
    private func buttonRef(_ i: Int) -> (CGFloat, CGFloat, CGFloat, CGFloat) { (202, 30 + CGFloat(i) * 27, 79, 23) }
    private func buttonRect(_ i: Int) -> NSRect { let b = buttonRef(i); return g.r(b.0, b.1, b.2, b.3) }
    private var checkBox: NSRect { g.r(10, 82, 13, 13) }
    /// Run Minimized only where it holds: an app or a document the Mac opens, not a starter of RetroMac's own.
    private var canMinimize: Bool { if case .url = resolve(text) { return true } else { return false } }
    private func enabled(_ i: Int) -> Bool { i == 0 ? !text.isEmpty : true }

    override func draw(_ dirtyRect: NSRect) {
        drawChrome()
        let g = g
        text("Command Line:", x: 10, in: .zero, baseline: 42, colour: .black, underline: 0)
        g.fill(.black, 10, 47, 181, 21); g.fill(.white, 11, 48, 179, 19)
        let on = canMinimize
        g.fill(on ? .black : Win30.gray, 10, 82, 13, 13); g.fill(.white, 11, 83, 11, 11)
        if minimized && on {   // the cross of 3.0's check boxes
            for k in 0..<11 { let c = CGFloat(k); g.fill(.black, 11 + c, 83 + c, 1, 1); g.fill(.black, 21 - c, 83 + c, 1, 1) }
        }
        text("Run Minimized", x: 29, in: .zero, baseline: 93, colour: on ? .black : Win30.gray, underline: on ? 4 : nil)
        for (i, b) in buttons.enumerated() {
            let r = buttonRef(i)
            button(b.0, r.0, r.1, r.2, r.3, mnemonic: b.1, def: i == 0, pressed: pressed == i, enabled: enabled(i))
        }
    }

    @objc private func enter() { perform(0) }

    private func perform(_ i: Int) {
        switch i {
        case 0:
            guard !text.isEmpty else { NSSound.beep(); return }
            guard let target = resolve(text) else {
                Win30Run.cannotFind(text, over: window)
                window?.makeFirstResponder(field)
                return
            }
            onRun?(target, minimized && canMinimize)
        case 1: onClose?()
        default: onBrowse?()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if handleChromeClick(event) { return }
        let p = convert(event.locationInWindow, from: nil)
        if checkBox.union(g.r(10, 80, 100, 17)).contains(p), canMinimize { minimized.toggle(); needsDisplay = true; return }
        if let i = buttons.indices.first(where: { buttonRect($0).contains(p) }), enabled(i) { pressed = i; needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard let i = pressed else { return }
        pressed = nil; needsDisplay = true
        if buttonRect(i).contains(convert(event.locationInWindow, from: nil)) { perform(i) }
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) { onClose?() } else { super.keyDown(with: event) }
    }
}

/// What Run… opens, and the dialog's life.
enum Win30Run {
    enum Target: Equatable {
        case entry(DockThemeConfig.DesktopIconEntry)
        case url(URL)
        static func == (a: Target, b: Target) -> Bool {
            switch (a, b) {
            case let (.entry(x), .entry(y)): return x.name == y.name
            case let (.url(x), .url(y)): return x == y
            default: return false
            }
        }
    }

    /// 3.0's program files, for the names typed at a DOS prompt.
    static let dosNames = ["winfile": "File Manager", "control": "Control Panel", "printman": "Print Manager", "clipbrd": "Clipboard",
                           "setup": "Windows Setup", "write": "Write", "pbrush": "Paintbrush", "notepad": "Notepad", "cardfile": "Cardfile",
                           "calendar": "Calendar", "calc": "Calculator", "clock": "Clock", "sol": "Solitaire", "command": "DOS Prompt"]

    /// A program item by its name or DOS file name, an installed app by its name, or a path that
    /// exists; `nil` when nothing answers. Never a shell: the line is a name or a path, no more.
    static func resolve(_ line: String, entries: [DockThemeConfig.DesktopIconEntry], apps: [KDEApps.App],
                        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Target? {
        let s = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        guard !s.isEmpty else { return nil }
        let path = (s as NSString).expandingTildeInPath
        if path.hasPrefix("/") { return exists(path) ? .url(URL(fileURLWithPath: path)) : nil }
        var name = s.lowercased()
        for ext in [".exe", ".com", ".app"] where name.hasSuffix(ext) { name = String(name.dropLast(ext.count)) }
        let wanted = dosNames[name]?.lowercased() ?? name
        if let e = entries.first(where: { $0.name.lowercased() == wanted && $0.type != "unavailable" }) { return .entry(e) }
        if let a = apps.first(where: { $0.title.lowercased() == wanted }) { return .url(URL(fileURLWithPath: a.path)) }
        return nil
    }

    static func open(_ t: Target, minimized: Bool) {
        switch t {
        case .entry(let e): DesktopLauncher.launch(e)
        case .url(let url):
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.hides = minimized
            NSWorkspace.shared.open(url, configuration: cfg) { _, error in if error != nil { DispatchQueue.main.async { NSSound.beep() } } }
        }
        ProgramItemView.didLaunch?()
    }

    /// The message 3.x gave for a name it could not find, in its frame, over the dialog.
    static func cannotFind(_ line: String, over window: NSWindow?) {
        let a = NSAlert()
        a.messageText = "Run"
        a.informativeText = "Cannot find file \(line) (or one of its components). Check to ensure the path and filename are correct and that all required libraries are available."
        a.alertStyle = .warning
        a.addButton(withTitle: "OK")
        if let window { a.beginSheetModal(for: window) } else { a.runModal() }
    }

    private static var panel: Win31DialogPanel?

    static func show(entries: [DockThemeConfig.DesktopIconEntry]) {
        if let panel, panel.isVisible { panel.makeKeyAndOrderFront(nil); return }
        let view = Win30RunView { resolve($0, entries: entries, apps: KDEApps.apps()) }
        view.onClose = { close() }
        view.onRun = { t, min in close(); open(t, minimized: min) }
        view.onBrowse = { [weak view] in
            let p = NSOpenPanel()
            p.directoryURL = URL(fileURLWithPath: "/Applications")
            p.canChooseDirectories = false
            p.treatsFilePackagesAsDirectories = false
            p.begin { r in
                guard r == .OK, let url = p.url, let view else { return }
                view.field.stringValue = url.path
                view.needsDisplay = true
                view.window?.makeKeyAndOrderFront(nil)
                view.window?.makeFirstResponder(view.field)
            }
        }
        panel = Win30DialogView.present(view)
        panel?.makeFirstResponder(view.field)
        Win30.dialogOpen = true
    }

    static func close() {
        panel?.orderOut(nil); panel = nil
        Win30.dialogOpen = Win31TaskList.shared.isOpen
    }
}
