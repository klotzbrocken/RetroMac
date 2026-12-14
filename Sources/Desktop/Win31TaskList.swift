import AppKit
import Carbon.HIToolbox
import ApplicationServices

/// A borderless panel that takes the keyboard, for the Win 3.1 dialogs RetroMac draws itself.
final class Win31DialogPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// A Win 3.1 dialog's frame: black outline, raised band, navy title bar and system box. The
/// title bar moves the window; the system box's menu (or a double-click on it) closes it.
class Win31DialogView: NSView {
    let title: String
    var onClose: (() -> Void)?
    let border: CGFloat = 4
    let titleH: CGFloat = 25
    private var dragStart: NSPoint?

    init(title: String, size: NSSize) {
        self.title = title
        super.init(frame: NSRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var titleRect: NSRect { NSRect(x: border, y: border, width: bounds.width - border * 2, height: titleH) }
    var systemBox: NSRect { NSRect(x: titleRect.minX + 1, y: titleRect.minY + 1, width: titleH - 2, height: titleH - 2) }
    /// Below the title bar, inside the band.
    var clientRect: NSRect { NSRect(x: border, y: titleRect.maxY, width: bounds.width - border * 2, height: bounds.height - titleRect.maxY - border) }

    func drawChrome() {
        Win31Chrome.face.setFill(); bounds.fill()
        NSColor.black.setFill(); bounds.frame(withWidth: 1)
        Self.drawRaised(bounds.insetBy(dx: 1, dy: 1))
        Win31Chrome.drawTitleBar(titleRect, active: true)
        let r = systemBox
        Win31Chrome.face.setFill(); r.fill()
        NSColor.black.setFill(); r.frame(withWidth: 1)
        Self.drawRaised(r.insetBy(dx: 1, dy: 1))
        NSColor.black.setFill()
        NSRect(x: r.minX + 5, y: r.midY - 1, width: r.width - 10, height: 3).fill()
        Win31Chrome.drawText(title, in: NSRect(x: systemBox.maxX, y: titleRect.minY, width: titleRect.width - systemBox.width, height: titleRect.height),
                             size: 14, color: Win31Chrome.titleText, centered: true)
    }

    static func drawRaised(_ r: NSRect) {
        Win31Chrome.white.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
        Win31Chrome.darkGray.setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
        NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
    }

    /// Handles the title bar and system box; true when the click was theirs.
    func handleChromeClick(_ event: NSEvent) -> Bool {
        let p = convert(event.locationInWindow, from: nil)
        if systemBox.contains(p) {
            if event.clickCount >= 2 { onClose?(); return true }
            Win31Menu.present(items: [Win31MenuItem("&Move"), Win31MenuItem("&Close", accelerator: "Alt+F4") { [weak self] in self?.onClose?() }],
                              topLeft: NSPoint(x: systemBox.minX, y: bounds.height - systemBox.maxY), in: self)
            return true
        }
        if titleRect.contains(p) { dragStart = event.locationInWindow; return true }
        return false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, let w = window else { return }
        let o = w.frame.origin
        w.setFrameOrigin(NSPoint(x: o.x + event.locationInWindow.x - start.x, y: o.y + event.locationInWindow.y - start.y))
    }

    override func mouseUp(with event: NSEvent) { dragStart = nil }

    /// A panel for the dialog, centred on the main screen, in front and with the keyboard.
    static func present(_ view: Win31DialogView) -> Win31DialogPanel {
        let p = Win31DialogPanel(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        p.level = .modalPanel
        p.hasShadow = false
        p.title = view.title
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        p.contentView = view
        if let vf = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: (vf.midX - p.frame.width / 2).rounded(), y: (vf.midY - p.frame.height / 2).rounded()))
        }
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(view)
        return p
    }
}

/// Windows 3.1's Task List (Lastenheft 35, Getting Started p. 51): every running program, the
/// Program Manager first. Opened with Ctrl+Esc, a double-click on the free desktop or Switch To
/// in the Program Manager's system menu. Switch To (Enter, double-click) brings the choice
/// forward and restores its minimized windows, End Task asks the program to quit the normal
/// way (so it asks to save), Cascade and Tile arrange the programs' windows (Accessibility
/// needed, else greyed), Arrange Icons lines up the desktop's minimized-program icons.
final class Win31TaskList {
    static let shared = Win31TaskList()

    struct Task: Equatable {
        let title: String
        /// nil for the Program Manager itself.
        let pid: pid_t?
        let bundleID: String?
    }

    /// Hooks into the Program Manager, set while it shows.
    var onSwitchToManager: (() -> Void)?
    var onExitWindows: (() -> Void)?
    var onArrangeIcons: (() -> Void)?

    private var panel: Win31DialogPanel?
    private var resignToken: NSObjectProtocol?
    private var clickMonitor: Any?

    var isOpen: Bool { panel?.isVisible == true }

    /// The running programs, the Program Manager first, each with its front window's title
    /// ("Microsoft Word – Projektplan") where the tracker knows one.
    static func tasks(apps: [NSRunningApplication] = NSWorkspace.shared.runningApplications,
                      windows: [MinimizedWindowTracker.Entry] = MinimizedWindowTracker.shared.allWindows,
                      own: String? = Bundle.main.bundleIdentifier) -> [Task] {
        let running = apps
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && ShowcaseFilter.allows($0) && $0.bundleIdentifier != own }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
        return [Task(title: "Program Manager", pid: nil, bundleID: nil)] + running.map { app in
            let name = app.localizedName ?? app.bundleIdentifier ?? "Program"
            let mine = windows.filter { $0.pid == app.processIdentifier && !$0.isAppLevel }
            let front = mine.first { $0.isFocused } ?? mine.first { !$0.isMinimized } ?? mine.first
            let title = front.map { $0.title == name ? name : "\(name) – \($0.title)" } ?? name
            return Task(title: title, pid: app.processIdentifier, bundleID: app.bundleIdentifier)
        }
    }

    /// 3.0's list: the programs in the order their windows lie on screen, front first, those with
    /// none showing after them by name, the Program Manager last; "Notepad - README.TXT".
    static func tasks30(apps: [NSRunningApplication] = NSWorkspace.shared.runningApplications,
                        windows: [MinimizedWindowTracker.Entry] = MinimizedWindowTracker.shared.allWindows,
                        stacking: [pid_t] = onScreenOrder(), own: String? = Bundle.main.bundleIdentifier) -> [Task] {
        let byName = tasks(apps: apps, windows: windows, own: own).dropFirst().map {
            Task(title: $0.title.replacingOccurrences(of: " – ", with: " - "), pid: $0.pid, bundleID: $0.bundleID)
        }
        let rank = { (t: Task) in t.pid.flatMap { stacking.firstIndex(of: $0) } ?? Int.max }
        return byName.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
            + [Task(title: "Program Manager", pid: nil, bundleID: nil)]
    }

    /// The owners of the normal windows on screen, front to back.
    static func onScreenOrder() -> [pid_t] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var seen: [pid_t] = []
        for w in info where (w[kCGWindowLayer as String] as? Int) == 0 {
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t, !seen.contains(pid) { seen.append(pid) }
        }
        return seen
    }

    func show() {
        if let panel, panel.isVisible { panel.makeKeyAndOrderFront(nil); return }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let p: Win31DialogPanel
        if Win30.isActive {
            // 3.0: the order of the windows on screen, the Program Manager behind them all.
            let list = Self.tasks30()
            let view = Win30TaskListView(tasks: list, selected: list.firstIndex { $0.pid != nil && $0.pid == front } ?? 0)
            view.onSwitch = { [weak self] t in self?.close(); self?.switchTo(t) }
            view.onEndTask = { [weak self] t in self?.close(); self?.endTask(t) }
            view.onClose = { [weak self] in self?.close() }
            view.onCascade = { [weak self] in self?.close(); Self.arrange(tile: false) }
            view.onTile = { [weak self] in self?.close(); Self.arrange(tile: true) }
            view.onArrangeIcons = { [weak self] in self?.close(); self?.onArrangeIcons?() }
            p = Win30DialogView.present(view)
            Win30.dialogOpen = true
        } else {
            let list = Self.tasks()
            let view = Win31TaskListView(tasks: list, selected: list.firstIndex { $0.pid != nil && $0.pid == front }
                                         ?? (list.count > 1 ? 1 : 0))
            view.onSwitch = { [weak self] t in self?.close(); self?.switchTo(t) }
            view.onEndTask = { [weak self] t in self?.close(); self?.endTask(t) }
            view.onClose = { [weak self] in self?.close() }
            view.onCascade = { [weak self] in self?.close(); Self.arrange(tile: false) }
            view.onTile = { [weak self] in self?.close(); Self.arrange(tile: true) }
            view.onArrangeIcons = { [weak self] in self?.close(); self?.onArrangeIcons?() }
            p = Win31DialogView.present(view)
        }
        panel = p
        // Like a click beside a menu: going to another program closes it.
        resignToken = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { [weak self] _ in
            self?.close()
        }
        // The Program Manager's panels never take the keyboard on a click, so a click into
        // them would leave the list open on top: a click into any other of our windows closes it.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            if e.window !== self?.panel { self?.close() }
            return e
        }
    }

    func close() {
        if let resignToken { NotificationCenter.default.removeObserver(resignToken) }
        resignToken = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel?.orderOut(nil)
        panel = nil
        if Win30.dialogOpen { Win30.dialogOpen = false }
    }

    /// The theme is going: the dialog, the key and the hooks go with it.
    func stop() {
        close()
        setHotKey(false)
        onSwitchToManager = nil; onExitWindows = nil; onArrangeIcons = nil
    }

    // MARK: Commands

    /// The chosen program has gone since the list opened: never another one in its place, the list again.
    private func gone(_ t: Task) -> Bool {
        guard let pid = t.pid, NSRunningApplication(processIdentifier: pid)?.isTerminated ?? true else { return false }
        NSSound.beep(); show()
        return true
    }

    private func switchTo(_ t: Task) {
        guard let pid = t.pid else { onSwitchToManager?(); return }
        guard !gone(t) else { return }
        guard let bid = t.bundleID else { NSRunningApplication(processIdentifier: pid)?.activate(); return }
        Win31TaskList.restore(bundleID: bid)
    }

    /// Brings a program forward with its minimized windows restored: the Dock's path, which
    /// works without Accessibility too (the app is unhidden and its window raised).
    static func restore(bundleID: String) {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }?.unhide()
        MinimizedWindowTracker.shared.restoreWindows(for: bundleID)
        AppLauncher.launchOrActivate(bundleID: bundleID)
        MinimizedWindowTracker.shared.refreshSoon()
    }

    private func endTask(_ t: Task) {
        guard let pid = t.pid else { onExitWindows?(); return }
        guard !gone(t) else { return }
        if Win30.isActive {   // 3.0 (Lastenheft 65, 6): a program as a whole only after asking, by its name
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? t.title
            let a = NSAlert()
            a.messageText = "End Task"
            a.informativeText = String(format: L("Quit %@? It asks about unsaved documents itself."), name)
            a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        // The normal quit: the program asks about unsaved documents itself.
        NSRunningApplication(processIdentifier: pid)?.terminate()
    }

    /// Cascade or tile the open windows of the running programs on the main screen.
    static func arrange(tile: Bool) {
        guard AXIsProcessTrusted(), let screen = NSScreen.main else { NSSound.beep(); return }
        let wins = MinimizedWindowTracker.shared.allWindows.filter { !$0.isMinimized && !$0.isAppLevel }
        let frames = tile ? tileFrames(count: wins.count, in: screen.visibleFrame) : cascadeFrames(count: wins.count, in: screen.visibleFrame)
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY   // AX counts down from the primary's top
        for (w, f) in zip(wins.reversed(), frames.reversed()) {
            var pos = CGPoint(x: f.minX, y: top - f.maxY), size = f.size
            if let v = AXValueCreate(.cgPoint, &pos) { AXUIElementSetAttributeValue(w.window, kAXPositionAttribute as CFString, v) }
            if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(w.window, kAXSizeAttribute as CFString, v) }
            AXUIElementPerformAction(w.window, kAXRaiseAction as CFString)
        }
        MinimizedWindowTracker.shared.refreshSoon()
    }

    /// Each window one title bar lower and to the right; together they fill the screen.
    static func cascadeFrames(count n: Int, in vf: NSRect, step: CGFloat = 28) -> [NSRect] {
        guard n > 0 else { return [] }
        let w = max(vf.width * 0.6, vf.width - step * CGFloat(n - 1))
        let h = max(vf.height * 0.6, vf.height - step * CGFloat(n - 1))
        return (0..<n).map { i in
            let off = min(step * CGFloat(i), vf.width - w, vf.height - h)
            return NSRect(x: vf.minX + off, y: vf.maxY - h - off, width: w, height: h).integral
        }
    }

    /// Side by side in a grid as square as the count allows, the first one top left.
    static func tileFrames(count n: Int, in vf: NSRect) -> [NSRect] {
        guard n > 0 else { return [] }
        let cols = Int(ceil(sqrt(Double(n)))), rows = Int(ceil(Double(n) / Double(cols)))
        let w = vf.width / CGFloat(cols), h = vf.height / CGFloat(rows)
        return (0..<n).map { i in
            NSRect(x: vf.minX + CGFloat(i % cols) * w, y: vf.maxY - CGFloat(i / cols + 1) * h, width: w, height: h).integral
        }
    }

    // MARK: Ctrl+Esc

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let signature = OSType(0x524D544C)   // "RMTL"

    func setHotKey(_ on: Bool) {
        if on, hotKey == nil {
            if handler == nil {
                var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
                InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                    var id = EventHotKeyID()
                    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &id)
                    guard id.signature == Win31TaskList.signature else { return OSStatus(eventNotHandledErr) }
                    DispatchQueue.main.async { Win31TaskList.shared.isOpen ? Win31TaskList.shared.close() : Win31TaskList.shared.show() }
                    return noErr
                }, 1, &spec, nil, &handler)
            }
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(kVK_Escape), UInt32(controlKey), EventHotKeyID(signature: Self.signature, id: 1),
                                   GetApplicationEventTarget(), 0, &ref) == noErr {
                hotKey = ref
            }
        } else if !on, let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
    }
}

/// The Task List dialog as Windows 3.1 drew it, measured off Lastenheft 35's Task-List template:
/// a 452 × 294 dialog, a white list box and six buttons in two rows.
final class Win31TaskListView: Win31DialogView {
    static let size = NSSize(width: 452, height: 294)

    private let tasks: [Win31TaskList.Task]
    private(set) var selected: Int
    private var scroll = 0
    private var pressed: Int?
    private var thumbGrab: CGFloat?

    var onSwitch: ((Win31TaskList.Task) -> Void)?
    var onEndTask: ((Win31TaskList.Task) -> Void)?
    var onCascade: (() -> Void)?
    var onTile: (() -> Void)?
    var onArrangeIcons: (() -> Void)?

    private let rowH: CGFloat = 28
    private let buttons = ["Switch To", "End Task", "Cancel", "Cascade", "Tile", "Arrange Icons"]

    init(tasks: [Win31TaskList.Task], selected: Int) {
        self.tasks = tasks
        self.selected = max(0, min(selected, tasks.count - 1))
        super.init(title: "Task List", size: Self.size)
        scrollToSelection()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Geometry (flipped, top-left origin)

    private var listRect: NSRect { NSRect(x: 19, y: 48, width: 414, height: 126) }
    private var visibleRows: Int { Int((listRect.height - 4) / rowH) }
    private var needsScroll: Bool { tasks.count > visibleRows }
    private var scrollBar: NSRect {
        let t = Win31Chrome.scrollbarThickness
        return NSRect(x: listRect.maxX - t, y: listRect.minY, width: t, height: listRect.height)   // on the list's own border
    }
    private func buttonRect(_ i: Int) -> NSRect {
        NSRect(x: 19 + CGFloat(i % 3) * 140, y: i < 3 ? 187 : 232, width: 130, height: 34)
    }
    private func rowRect(_ i: Int) -> NSRect {
        let w = listRect.width - 4 - (needsScroll ? Win31Chrome.scrollbarThickness : 0)
        return NSRect(x: listRect.minX + 2, y: listRect.minY + 2 + CGFloat(i - scroll) * rowH, width: w, height: rowH)
    }

    /// Cascade and Tile move other programs' windows, which only Accessibility allows.
    private func enabled(_ i: Int) -> Bool { i == 3 || i == 4 ? AXIsProcessTrusted() : true }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        drawChrome()

        // List box
        NSColor.white.setFill(); listRect.fill()
        NSColor.black.setFill(); listRect.frame(withWidth: 1)
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: listRect.minX + 1, y: listRect.minY + 1, width: listRect.width - 2, height: listRect.height - 2).clip()
        for i in tasks.indices where i >= scroll && i < scroll + visibleRows {
            let r = rowRect(i)
            if i == selected { Win31Chrome.selection.setFill(); r.fill() }
            Win31Chrome.drawText(tasks[i].title, in: r.insetBy(dx: 6, dy: 0), size: 14, color: i == selected ? .white : .black, bold: false)
        }
        NSGraphicsContext.restoreGraphicsState()
        if needsScroll { drawScrollBar() }

        for (i, label) in buttons.enumerated() { drawButton(buttonRect(i), label, pressed: pressed == i, enabled: enabled(i)) }
    }

    /// A Win 3.1 push button: black outline with clipped corners, a two-pixel raised bevel that
    /// sinks while pressed, grey text when the command cannot run.
    private func drawButton(_ r: NSRect, _ label: String, pressed: Bool, enabled: Bool) {
        Win31Chrome.face.setFill(); r.fill()
        NSColor.black.setFill()
        NSRect(x: r.minX + 1, y: r.minY, width: r.width - 2, height: 1).fill()
        NSRect(x: r.minX + 1, y: r.maxY - 1, width: r.width - 2, height: 1).fill()
        NSRect(x: r.minX, y: r.minY + 1, width: 1, height: r.height - 2).fill()
        NSRect(x: r.maxX - 1, y: r.minY + 1, width: 1, height: r.height - 2).fill()
        let inner = r.insetBy(dx: 1, dy: 1)
        if pressed {
            Win31Chrome.darkGray.setFill()
            NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: 1).fill()
            NSRect(x: inner.minX, y: inner.minY, width: 1, height: inner.height).fill()
        } else {
            Win31Chrome.white.setFill()
            NSRect(x: inner.minX, y: inner.minY, width: inner.width - 1, height: 2).fill()
            NSRect(x: inner.minX, y: inner.minY, width: 2, height: inner.height - 1).fill()
            Win31Chrome.darkGray.setFill()
            NSRect(x: inner.minX, y: inner.maxY - 2, width: inner.width, height: 2).fill()
            NSRect(x: inner.maxX - 2, y: inner.minY, width: 2, height: inner.height).fill()
        }
        let text = pressed ? r.offsetBy(dx: 1, dy: 1) : r
        Win31Chrome.drawText(label, in: text, size: 14, color: enabled ? .black : Win31Chrome.darkGray, centered: true, bold: false)
    }

    private var thumbTravel: CGFloat { scrollBar.height - 3 * Win31Chrome.scrollbarThickness }
    /// The square thumb, in this (flipped) view: its top moves from under the up arrow down.
    private var thumbRect: NSRect {
        let t = Win31Chrome.scrollbarThickness
        let frac = CGFloat(scroll) / CGFloat(max(1, tasks.count - visibleRows))
        return NSRect(x: scrollBar.minX, y: scrollBar.minY + t + (frac * thumbTravel).rounded(), width: t, height: t)
    }

    /// Win31Chrome draws for views with y up; the scroll bar is drawn mirrored about its middle
    /// so its arrows point the right way and its bevels light from the top left.
    private func drawScrollBar() {
        let sb = scrollBar, t = Win31Chrome.scrollbarThickness
        NSGraphicsContext.saveGraphicsState()
        let flip = NSAffineTransform()
        flip.translateX(by: 0, yBy: sb.minY + sb.maxY)
        flip.scaleX(by: 1, yBy: -1)
        flip.concat()
        Win31Chrome.drawScrollTrack(sb)
        Win31Chrome.drawScrollArrow(NSRect(x: sb.minX, y: sb.maxY - t, width: t, height: t), dir: .up)
        Win31Chrome.drawScrollArrow(NSRect(x: sb.minX, y: sb.minY, width: t, height: t), dir: .down)
        let th = thumbRect
        Win31Chrome.drawScrollThumb(NSRect(x: th.minX, y: sb.minY + sb.maxY - th.maxY, width: t, height: t))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Interaction

    private func select(_ i: Int) {
        selected = max(0, min(i, tasks.count - 1))
        scrollToSelection()
        needsDisplay = true
    }

    private func scrollToSelection() {
        if selected < scroll { scroll = selected }
        if selected >= scroll + visibleRows { scroll = selected - visibleRows + 1 }
    }

    private func scrollBy(_ d: Int) {
        scroll = max(0, min(scroll + d, max(0, tasks.count - visibleRows)))
        needsDisplay = true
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
            if p.y < scrollBar.minY + t { scrollBy(-1) }
            else if p.y > scrollBar.maxY - t { scrollBy(1) }
            else if thumbRect.contains(p) { thumbGrab = p.y - thumbRect.minY }
            else { scrollBy(p.y < thumbRect.minY ? -visibleRows : visibleRows) }   // a page
            return
        }
        if listRect.contains(p) {
            let i = scroll + Int((p.y - listRect.minY - 2) / rowH)
            guard tasks.indices.contains(i) else { return }
            select(i)
            if event.clickCount >= 2 { perform(0) }
            return
        }
        if let i = buttons.indices.first(where: { buttonRect($0).contains(p) }), enabled(i) {
            pressed = i; needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grab = thumbGrab else { super.mouseDragged(with: event); return }
        let y = convert(event.locationInWindow, from: nil).y - grab - scrollBar.minY - Win31Chrome.scrollbarThickness
        let frac = max(0, min(1, y / max(1, thumbTravel)))
        let target = Int((frac * CGFloat(tasks.count - visibleRows)).rounded())
        if target != scroll { scroll = target; needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        thumbGrab = nil
        super.mouseUp(with: event)
        guard let i = pressed else { return }
        pressed = nil; needsDisplay = true
        if buttonRect(i).contains(convert(event.locationInWindow, from: nil)) { perform(i) }
    }

    private var wheel: CGFloat = 0
    /// A row per row's height of trackpad travel (a mouse wheel's notch is one row).
    override func scrollWheel(with event: NSEvent) {
        guard needsScroll else { return }
        wheel -= event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * rowH
        let rows = Int(wheel / rowH)
        if rows != 0 { scrollBy(rows); wheel -= CGFloat(rows) * rowH }
        if event.phase == .ended || event.momentumPhase == .ended { wheel = 0 }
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
            // Alt plus the underlined letter of Win 3.1 is plain letter here: S, E, C, T, A.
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

    // MARK: VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Task List" }
    override func accessibilityChildren() -> [Any]? {
        let rows = tasks.indices.filter { $0 >= scroll && $0 < scroll + visibleRows }.map { i in
            AccessibleHotspot.make(in: self, label: tasks[i].title, rect: rowRect(i)) { [weak self] in self?.select(i); self?.perform(0) }
        }
        let btns = buttons.indices.map { i -> AccessibleHotspot in
            let b = AccessibleHotspot.make(in: self, label: buttons[i], rect: buttonRect(i)) { [weak self] in self?.perform(i) }
            b.setAccessibilityEnabled(enabled(i))
            return b
        }
        axParts = rows + btns
        return axParts
    }
}
