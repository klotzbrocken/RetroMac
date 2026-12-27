import AppKit

/// The toolbar of Mac OS X · Luna's Finder: 10.0's row (Back, the three views, the folder you are in,
/// Computer, Home, Applications, Sherlock) in XP's warm grey. Laid out off the design, 68 points high.
class LunaToolbar: NSView {
    override required init(frame: NSRect) { super.init(frame: frame) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static let height: CGFloat = 68
    /// Below this width the places would run into the location field.
    static let minWidth: CGFloat = 640

    var onBack: (() -> Void)?, onForward: (() -> Void)?, onSherlock: (() -> Void)?
    var onMode: ((TigerFinder.Mode) -> Void)?
    var onGo: ((URL) -> Void)?
    /// The folder shown: its name and picture stand in the location field.
    var folder = URL(fileURLWithPath: "/") { didSet { needsDisplay = true } }
    var folderName: String?
    private var canGo = (back: false, forward: false)
    fileprivate var mode = TigerFinder.Mode.icons

    fileprivate enum Item: Equatable { case back, forward, mode(TigerFinder.Mode), location, computer, home, applications, sherlock }
    private var pressed: Item?, inside = false
    private var popupClosed: TimeInterval?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setNav(back: Bool, forward: Bool) { canGo = (back, forward); needsDisplay = true }
    func setMode(_ m: TigerFinder.Mode) { mode = m; needsDisplay = true }

    fileprivate func rect(_ i: Item) -> NSRect {
        let r = bounds.width
        switch i {
        case .back: return NSRect(x: 15, y: 12, width: 26, height: 26)
        case .forward: return NSRect(x: 47, y: 12, width: 26, height: 26)
        case .mode(let m): return NSRect(x: 91 + CGFloat(m.rawValue) * 29, y: 13, width: 30, height: 24)
        case .location: return NSRect(x: 196, y: 13, width: 155, height: 24)
        case .computer: return NSRect(x: r - 264, y: 6, width: 60, height: 58)
        case .home: return NSRect(x: r - 198, y: 6, width: 46, height: 58)
        case .applications: return NSRect(x: r - 147, y: 6, width: 74, height: 58)
        case .sherlock: return NSRect(x: r - 66, y: 6, width: 56, height: 58)
        }
    }
    private static let modes: [(TigerFinder.Mode, String)] = [(.icons, "icons"), (.list, "list"), (.columns, "columns")]
    fileprivate static let places: [(Item, String, String)] = [(.computer, "computer.png", "Computer"), (.home, "home.png", "Home"),
                                                           (.applications, "applicationsfolder.png", "Applications"), (.sherlock, "sherlock.png", "Sherlock")]
    fileprivate var items: [Item] { [.back, .forward, .location] + Self.modes.map { .mode($0.0) } + Self.places.map(\.0) }
    fileprivate func enabled(_ i: Item) -> Bool { i == .back ? canGo.back : i == .forward ? canGo.forward : true }
    private func label(_ i: Item) -> String {
        switch i {
        case .back: return "Back"
        case .forward: return "Forward"
        case .location: return "Location, \(name)"
        case .mode(let m): return "View as \(Self.modes[m.rawValue].1)"
        default: return Self.places.first { $0.0 == i }?.2 ?? ""
        }
    }
    private var name: String { folderName ?? FinderItem.displayName(folder) }
    fileprivate func held(_ i: Item) -> Bool { pressed == i && inside }

    override func draw(_ dirtyRect: NSRect) {
        let active = window?.isKeyWindow ?? true
        MacLuna.face.setFill(); bounds.fill()
        // The bar's shadow along the top, the line above the files.
        for (i, c) in [0x949CB0, 0xC2C3BE, 0xE4E1D3].enumerated() { MacLuna.rgb(c).setFill(); NSRect(x: 0, y: CGFloat(i), width: bounds.width, height: 1).fill() }
        MacLuna.rgb(0xBBB8A7).setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()

        for (i, n) in [(Item.back, "back"), (.forward, "forward")] {
            MacLuna.drawControl(n, in: rect(i), enabled: enabled(i), pressed: held(i), active: active)
        }
        caption("Back", at: 44)
        for (m, n) in Self.modes {
            let r = rect(.mode(m)), on = m == mode || held(.mode(m))
            if on { MacLuna.rgb(0xC1D6F2).setFill(); r.fill() }
            else { NSGradient(starting: MacLuna.rgb(0xFFFEFE), ending: MacLuna.rgb(0xE2DFD1))?.draw(in: r, angle: 90) }
            MacLuna.rgb(0xA2A192).setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            MacLuna.drawControl(n, in: NSRect(x: r.midX - 8, y: r.midY - 8, width: 16, height: 16), pressed: held(.mode(m)), active: active)
        }
        MacLuna.rgb(0x3064AA).setStroke(); NSBezierPath(rect: rect(.mode(mode)).insetBy(dx: 0.5, dy: 0.5)).stroke()   // last: over its neighbours' edges
        caption("View", at: 135)

        let f = rect(.location), knob = NSRect(x: f.maxX - 19, y: f.minY + 2, width: 17, height: f.height - 4)
        NSColor.white.setFill(); f.fill()
        MacLuna.rgb(0x7F9DB9).setStroke(); NSBezierPath(rect: f.insetBy(dx: 0.5, dy: 0.5)).stroke()
        MacLuna.draw(FinderItem.lunaIcon(folder), in: NSRect(x: f.minX + 6, y: f.midY - 8, width: 16, height: 16))
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingMiddle
        (name as NSString).draw(in: NSRect(x: f.minX + 26, y: f.midY - 8, width: knob.minX - f.minX - 29, height: 16),
                                withAttributes: [.font: MacLuna.font(12), .foregroundColor: NSColor.black, .paragraphStyle: p])
        NSGradient(starting: MacLuna.rgb(0xE1EAFE), ending: MacLuna.rgb(0xAEC8F7))?.draw(in: knob, angle: 90)
        MacLuna.drawControl("location", in: NSRect(x: knob.midX - 8, y: knob.midY - 8, width: 16, height: 16), pressed: held(.location), active: active)
        caption("Location", at: f.midX)

        for (i, icon, title) in Self.places {
            let r = rect(i)
            MacLuna.draw(MacLuna.icon(icon), in: NSRect(x: r.midX - 15, y: 10, width: 30, height: 30))
            if held(i) {   // a shade over the picture while it is held
                NSGraphicsContext.saveGraphicsState()
                NSColor(white: 0, alpha: 0.12).setFill(); NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            caption(title, at: r.midX)
        }
    }
    private func caption(_ s: String, at x: CGFloat) {
        let a: [NSAttributedString.Key: Any] = [.font: MacLuna.font(12), .foregroundColor: NSColor.black]
        s.draw(at: NSPoint(x: (x - s.size(withAttributes: a).width / 2).rounded(), y: 46), withAttributes: a)
    }

    // MARK: Clicks

    private func item(at e: NSEvent) -> Item? {
        let p = convert(e.locationInWindow, from: nil)
        return items.first { rect($0).contains(p) && enabled($0) }
    }
    override func mouseDown(with e: NSEvent) {
        pressed = item(at: e); inside = pressed != nil; needsDisplay = true
        if pressed == .location { pressed = nil; if popupClosed != e.timestamp { openLocation() } }
    }
    override func mouseDragged(with e: NSEvent) {
        guard let pressed else { return }
        let now = rect(pressed).contains(convert(e.locationInWindow, from: nil))
        if now != inside { inside = now; needsDisplay = true }
    }
    override func mouseUp(with e: NSEvent) {
        defer { pressed = nil; inside = false; needsDisplay = true }
        if let i = pressed, item(at: e) == i { act(i) }
    }
    private func act(_ i: Item) {
        switch i {
        case .back: onBack?()
        case .forward: onForward?()
        case .mode(let m): onMode?(m)
        case .location: openLocation()
        case .computer: onGo?(URL(fileURLWithPath: "/Volumes"))
        case .home: onGo?(FileManager.default.homeDirectoryForCurrentUser)
        case .applications: onGo?(URL(fileURLWithPath: "/Applications"))
        case .sherlock: onSherlock?()
        }
    }

    /// The folders above this one, then the places, as 10.0's "From" menu had them.
    static func locations(of folder: URL) -> [URL] {
        var path: [URL] = [], u = folder.standardizedFileURL
        while true { path.append(u); if u.path == "/" { break }; u = u.deletingLastPathComponent().standardizedFileURL }
        return path.filter { $0.path != "/Volumes" } + [URL(fileURLWithPath: "/Volumes")]
    }
    private func openLocation() {
        guard let window else { return }
        let menus = PlatinumMenuController.shared
        func row(_ u: URL) -> PlatinumMenuItem {
            .action(FinderItem.displayName(u), icon: FinderItem.lunaIcon(u), ticked: u.standardizedFileURL == folder.standardizedFileURL) { [weak self] in self?.onGo?(u) }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let path = Self.locations(of: folder)
        let more = [home, URL(fileURLWithPath: "/Applications")].filter { u in !path.contains { $0.standardizedFileURL == u.standardizedFileURL } }
        menus.show(path.map(row) + (more.isEmpty ? [] : [.separator()] + more.map(row)),
                   below: window.convertToScreen(convert(rect(.location), to: nil)), look: .luna)
        menus.onDismiss = { [weak self] in self?.popupClosed = NSApp.currentEvent?.timestamp }
    }

    // MARK: The window comes to the front or leaves it

    private var keyObservers: [NSObjectProtocol] = []
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObservers.forEach(NotificationCenter.default.removeObserver); keyObservers = []
        guard let window else { return }
        keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak self] _ in self?.needsDisplay = true }
        }
    }

    // MARK: VoiceOver

    private var axItems: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .toolbar }
    override func accessibilityChildren() -> [Any]? {
        axItems = items.filter(enabled).map { i in
            AccessibleHotspot.make(in: self, label: label(i), rect: rect(i), role: i == .location ? .popUpButton : .button) { [weak self] in self?.act(i) }
        }
        return axItems
    }
}

/// The same row in BeOS' look (Lastenheft 83, 5.2): Back, the three views in one field with the
/// chosen one pressed in, the four places. The place shown stands on the tab, so there is no
/// location field; Forward keeps its key.
final class BeToolbar: LunaToolbar {
    static let beHeight: CGFloat = 59
    override fileprivate var items: [Item] { super.items.filter { $0 != .forward && $0 != .location } }
    override fileprivate func rect(_ i: Item) -> NSRect {
        switch i {
        case .back: return NSRect(x: 6, y: 3, width: 48, height: 54)
        case .mode(let m): return NSRect(x: 68 + CGFloat(m.rawValue) * 34, y: 5, width: 35, height: 30)
        case .computer: return NSRect(x: 230, y: 3, width: 68, height: 54)
        case .home: return NSRect(x: 338, y: 3, width: 52, height: 54)
        case .applications: return NSRect(x: 432, y: 3, width: 82, height: 54)
        case .sherlock: return NSRect(x: 546, y: 3, width: 66, height: 54)
        case .forward, .location: return .zero
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        BeLook.face.setFill(); bounds.fill()
        func picture(_ file: String, _ r: NSRect, on: Bool = true) {
            MacBeOS.icon(file)?.draw(in: r, from: .zero, operation: .sourceOver, fraction: on ? 1 : 0.35, respectFlipped: true,
                                     hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        func word(_ s: String, _ x: CGFloat, on: Bool = true) {
            BeLook.text(s, in: NSRect(x: x - 60, y: 39, width: 120, height: 17), font: BeLook.font(13), color: on ? BeLook.ink : BeLook.shade, align: .center)
        }
        for i in [Item.back] + Self.places.map(\.0) where held(i) { BeLook.box(rect(i), .pressed, fill: BeLook.sunken, flipped: true) }
        let back = rect(.back), can = enabled(.back)
        picture("tb-back.png", NSRect(x: back.midX - 16, y: 4, width: 32, height: 32), on: can)
        word("Back", back.midX, on: can)
        for (m, file) in [(TigerFinder.Mode.icons, "tb-icons.png"), (.list, "tb-list.png"), (.columns, "tb-columns.png")] {
            let r = rect(.mode(m)), on = m == mode || held(.mode(m))
            BeLook.box(r, on ? .pressed : .raised, fill: on ? BeLook.sunken : BeLook.face, flipped: true)
            picture(file, NSRect(x: r.midX - 8 + (on ? 1 : 0), y: r.midY - 8 + (on ? 1 : 0), width: 16, height: 16))
        }
        word("View", rect(.mode(.list)).midX)
        for (i, file, title) in Self.places {
            let r = rect(i)
            picture(file == "home.png" ? "home-folder.png" : file, NSRect(x: r.midX - 16, y: 4, width: 32, height: 32))
            word(title, r.midX)
        }
    }
}

/// XP's chosen row, flat; grey while another part of the window has the keyboard.
final class LunaSelectionRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        (isEmphasized ? (MacBeOS.isOn ? BeLook.selection : MacLuna.selection) : MacBeOS.isOn ? BeLook.pale : MacLuna.face).setFill(); bounds.fill()
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { isSelected && isEmphasized ? .emphasized : .normal }
}

extension FinderItem {
    /// The theme's picture of a folder; the Mac's own of anything else.
    static func lunaIcon(_ url: URL) -> NSImage {
        if MacBeOS.isOn { return beIcon(url) ?? NSWorkspace.shared.icon(forFile: url.path) }
        if let f = MacLuna.iconFile(for: url), let i = MacLuna.icon(f) { return i }
        if FileOperations.isPlainFolder(url), let i = MacLuna.icon("folder.png") { return i }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
