import AppKit

/// OS/2 Warp 4's WarpCenter (Lastenheft 32): one bar along the bottom of the main display, in
/// place of the dock. Measured off the 640 × 22 strip of a Warp 4 desktop (32-Assets-OS2-Warp),
/// one reference pixel `u` points. The bar is painted at reference size and scaled up without
/// smoothing, so text and icons keep Warp's pixels. Drawing, hit tests and menu anchors all use
/// the rectangles of `WarpCenterLayout`.
final class WarpCenterController {
    static let shared = WarpCenterController()
    private var bar: NSPanel?
    private var observers: [NSObjectProtocol] = []

    static var isActiveTheme: Bool { ThemeManager.shared.activeTheme?.config.isWarpCenter == true }

    var view: WarpCenterView? { bar?.contentView as? WarpCenterView }

    /// The launcher shortcut on Warp: the Warp button's object menu.
    func openWarpMenu() -> Bool {
        guard bar?.isVisible == true, let view else { return false }
        view.open(.warp)
        return true
    }

    func update() {
        guard AppSettings.shared.dockEnabled, Self.isActiveTheme, let theme = ThemeManager.shared.activeTheme else { hide(); return }
        show(theme: theme)
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        view?.stop()
        bar?.orderOut(nil)
        bar = nil
        if CDEMenu.look == .warp { CDEMenu.close() }
    }

    private func show(theme: ThemeBundle) {
        if bar == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: 5)   // over the windows, like the dock it stands in for
            p.isOpaque = true
            p.hasShadow = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.hidesOnDeactivate = false
            p.title = "WarpCenter"   // what VoiceOver calls it
            p.contentView = WarpCenterView(theme: theme)
            bar = p
            let nc = NotificationCenter.default
            observers = [
                nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.layout() },
            ]
            KDEApps.prepare()   // Programs lists the installed apps; read them before the menu opens
        }
        layout()
        bar?.orderFrontRegardless()
        view?.start()
    }

    /// The physical bottom, as the dock themes: the Mac's Dock is put away a moment after the
    /// theme starts, and a visible frame read before that would leave the bar 45 pt up.
    private func layout() {
        guard let screen = NSScreen.screens.first else { return }
        let f = screen.frame
        bar?.setFrame(NSRect(x: f.minX, y: f.minY, width: f.width, height: WarpCenterView.height), display: true)
    }

    /// The bar on screen, so the desktop's objects stand above it.
    var frame: NSRect? { bar?.isVisible == true ? bar?.frame : nil }

    /// The height the bar keeps free at the bottom, for maximised windows.
    var reserved: CGFloat? { bar == nil ? nil : WarpCenterView.height }
}

/// The WarpCenter's parts, left to right, in reference pixels (y down, the bar 22 high): the
/// Warp button, Window List, Lockup, Find and Shut down, the drive gauge, the tray switcher, the
/// tray, the info button and the clock. The info button and the clock keep their place at the
/// right; the tray takes what is left between, so the number of windows never moves it.
enum WarpCenterLayout {
    static let height: CGFloat = 22
    static let pitch: CGFloat = 23, button: CGFloat = 22

    enum Part: Hashable { case warp, windowList, lockup, find, shutdown, drive, switcher, tray, trayItem(Int), info, clock }

    struct Rects {
        var warp, windowList, lockup, find, shutdown, drive, switcher, tray, info, clock: NSRect
        /// The tray's objects that fit, from the left; the rest are on the switcher's menu.
        var trayItems: [NSRect]

        var parts: [(Part, NSRect)] {
            [(.warp, warp), (.windowList, windowList), (.lockup, lockup), (.find, find), (.shutdown, shutdown),
             (.drive, drive), (.switcher, switcher)]
                + trayItems.enumerated().map { (.trayItem($0.offset), $0.element) }
                + [(.tray, tray), (.info, info), (.clock, clock)]
        }
        /// The part under a point; a tray object before the empty tray around it.
        func part(at p: NSPoint) -> Part? { parts.first { $0.1.contains(p) }?.0 }
    }

    /// A bar `width` reference pixels wide holding `trayCount` objects in its current tray.
    static func rects(width: CGFloat, trayCount: Int) -> Rects {
        func r(_ x: CGFloat, _ w: CGFloat) -> NSRect { NSRect(x: x, y: 1, width: w, height: 21) }
        let clock = r(width - 91, 91), info = r(width - 114, 22)
        let tray = r(335, max(0, info.minX - 1 - 335))
        let fit = max(0, Int((tray.maxX - 1 - 336 + 1) / pitch))
        let items = (0..<min(trayCount, fit)).map { r(336 + CGFloat($0) * pitch, button) }
        return Rects(warp: r(1, 40), windowList: r(42, 23), lockup: r(65, 23), find: r(88, 23), shutdown: r(111, 23),
                     drive: r(134, 177), switcher: r(312, 22), tray: tray, info: info, clock: clock, trayItems: items)
    }
}

/// The trays: lists of objects (apps, folders, documents, by path), one of them shown. The first
/// starts with the dock's pins. Kept per user, so a tray holds its objects across restarts.
struct WarpTrays: Codable, Equatable {
    var trays: [[String]]
    var current: Int

    static let key = "warpCenterTrays"

    static func load(_ d: UserDefaults = .standard) -> WarpTrays {
        if let data = d.data(forKey: key), let t = try? JSONDecoder().decode(WarpTrays.self, from: data), !t.trays.isEmpty {
            return WarpTrays(trays: t.trays, current: min(max(0, t.current), t.trays.count - 1))
        }
        let pins = AppManager.shared.apps.compactMap { a -> String? in
            if let folder = a.folderPath { return folder }
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: a.bundleID)?.path
        }
        return WarpTrays(trays: [pins], current: 0)
    }

    func save(_ d: UserDefaults = .standard) { d.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    var shown: [String] { trays[current] }

    mutating func add(_ paths: [String]) { trays[current] += paths.filter { !trays[current].contains($0) } }
    mutating func remove(at i: Int) { if trays[current].indices.contains(i) { trays[current].remove(at: i) } }
    mutating func addTray() { trays.append([]); current = trays.count - 1 }
    mutating func deleteTray() {
        guard trays.count > 1 else { return }
        trays.remove(at: current)
        current = min(current, trays.count - 1)
    }
}

/// Presentation Manager's greys, measured off the strip and the Window List.
enum WarpColors {
    static let face = NSColor.fromHex("#CFCFCF")
    static let shade = NSColor.fromHex("#828282")
    static let selection = NSColor.fromHex("#828282")
    static let gauge = NSColor.fromHex("#0000AA")
    static let menuFont = NSFont(name: "Helvetica-Bold", size: 13) ?? .boldSystemFont(ofSize: 13)
    /// WarpSans on the bar, narrow, 9 pixels to the capital: Arial Narrow 12 sets "C:(HPFS)" in
    /// the strip's 42 pixels, Helvetica twelve too wide.
    static let barFont = NSFont(name: "ArialNarrow", size: 12) ?? NSFont(name: "Helvetica", size: 10) ?? .systemFont(ofSize: 10)

    /// A raised PM frame: white along the top and left, grey inside black along the bottom and right.
    static func raised(_ r: NSRect) {
        NSColor.white.setFill()
        NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
        NSColor.black.setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
        shade.setFill()
        NSRect(x: r.minX + 1, y: r.maxY - 2, width: r.width - 2, height: 1).fill(); NSRect(x: r.maxX - 2, y: r.minY + 1, width: 1, height: r.height - 2).fill()
    }
}

final class WarpCenterView: NSView, NSViewToolTipOwner {
    /// Points per reference pixel: 33 pt, as tall as the taskbar it replaces.
    static let u: CGFloat = 1.5
    static let height = WarpCenterLayout.height * u

    private let theme: ThemeBundle
    private var trays = WarpTrays.load()
    private var pressed: WarpCenterLayout.Part?
    private var timer: Timer?
    private var images: [String: NSImage] = [:]
    /// Which mounted volume the gauge shows; a click moves on to the next, as on Warp.
    private var volumeIndex = 0

    init(theme: ThemeBundle) {
        self.theme = theme
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.needsDisplay = true }   // the clock shows seconds
        RunLoop.main.add(t, forMode: .common)
        timer = t
        needsDisplay = true
    }
    func stop() { timer?.invalidate(); timer = nil }

    private var refWidth: CGFloat { (bounds.width / Self.u).rounded(.up) }
    var rects: WarpCenterLayout.Rects { WarpCenterLayout.rects(width: refWidth, trayCount: trays.shown.count) }

    /// A reference rectangle in view points, and back.
    private func points(_ r: NSRect) -> NSRect { NSRect(x: r.minX * Self.u, y: r.minY * Self.u, width: r.width * Self.u, height: r.height * Self.u) }
    private func reference(_ p: NSPoint) -> NSPoint { NSPoint(x: p.x / Self.u, y: p.y / Self.u) }

    private func image(_ file: String) -> NSImage? {
        if let i = images[file] { return i }
        let i = theme.iconResource(file).flatMap { NSImage(contentsOf: $0) }
        images[file] = i
        return i
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let w = Int(refWidth), h = Int(WarpCenterLayout.height)
        guard w > 0, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let cg = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return }
        cg.translateBy(x: 0, y: CGFloat(h)); cg.scaleBy(x: 1, y: -1)
        cg.setShouldAntialias(false); cg.setShouldSmoothFonts(false)
        let ctx = NSGraphicsContext(cgContext: cg, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .none
        paint(rects)
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = .none
        rep.draw(in: NSRect(x: 0, y: 0, width: CGFloat(w) * Self.u, height: CGFloat(h) * Self.u), from: .zero, operation: .copy,
                 fraction: 1, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)])
    }

    /// One button: white on its left, black on its right; sunk while pressed, its picture a
    /// pixel down and right. The bar's own white top line and black bottom line close it.
    private func button(_ r: NSRect, _ part: WarpCenterLayout.Part, picture: String? = nil, draw content: ((NSRect) -> Void)? = nil) {
        let down = pressed == part
        (down ? NSColor.black : .white).setFill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height - 1).fill()
        (down ? NSColor.white : .black).setFill(); NSRect(x: r.maxX - 1, y: r.minY + 1, width: 1, height: r.height).fill()
        if down {
            NSColor.black.setFill(); NSRect(x: r.minX, y: r.minY, width: r.width - 1, height: 1).fill()
            NSColor.white.setFill(); NSRect(x: r.minX + 1, y: r.maxY - 1, width: r.width - 1, height: 1).fill()
        }
        let inner = NSRect(x: r.minX + 1, y: 2, width: r.width - 2, height: 19).offsetBy(dx: down ? 1 : 0, dy: down ? 1 : 0)
        if let picture, let img = image(picture) {
            img.draw(in: NSRect(origin: inner.origin, size: img.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        content?(inner)
    }

    private func text(_ s: String, x: CGFloat, color: NSColor = .black) {
        let f = WarpColors.barFont
        (s as NSString).draw(at: NSPoint(x: x, y: 15 - f.ascender), withAttributes: [.font: f, .foregroundColor: color])
    }
    private func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: WarpColors.barFont]).width }

    private func paint(_ r: WarpCenterLayout.Rects) {
        let full = NSRect(x: 0, y: 0, width: refWidth, height: WarpCenterLayout.height)
        WarpColors.face.setFill(); full.fill()
        NSColor.white.setFill(); NSRect(x: 0, y: 1, width: full.width, height: 1).fill()
        NSColor.black.setFill(); NSRect(x: 0, y: 21, width: full.width, height: 1).fill()

        button(r.warp, .warp, picture: "wc_warp.png")
        button(r.windowList, .windowList, picture: "wc_windowlist.png")
        button(r.lockup, .lockup, picture: "wc_lockup.png")
        button(r.find, .find, picture: "wc_find.png")
        button(r.shutdown, .shutdown, picture: "wc_shutdown.png")
        button(r.drive, .drive) { inner in self.paintGauge(inner) }
        button(r.switcher, .switcher, picture: "wc_switcher.png")
        button(r.tray, .tray)
        for (i, rect) in r.trayItems.enumerated() {
            button(rect, .trayItem(i)) { inner in
                self.trayIcon(self.trays.shown[i])?.draw(in: NSRect(x: inner.minX + 2, y: inner.minY + 2, width: 16, height: 16), from: .zero,
                                                         operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        button(r.info, .info, picture: "wc_info.png")
        button(r.clock, .clock) { inner in
            let s = Self.clockText()
            self.text(s, x: (inner.midX - self.width(s) / 2).rounded())
        }
    }

    /// The drive gauge: the drive's picture, its letter and file system, then a box filled in
    /// navy as far as the drive is used, the free space written across it.
    private func paintGauge(_ inner: NSRect) {
        let v = Self.volumes()
        guard !v.isEmpty else { return }
        let d = v[volumeIndex % v.count]
        image("wc_drive.png")?.draw(in: NSRect(x: inner.minX, y: 2, width: 16, height: 16), from: .zero, operation: .sourceOver,
                                     fraction: 1, respectFlipped: true, hints: nil)
        text("\(d.letter):(\(d.fs))", x: inner.minX + 21)
        let box = NSRect(x: inner.minX + 68, y: 3, width: 105, height: 16)
        NSColor.black.setFill(); box.frame()
        let well = box.insetBy(dx: 1, dy: 1)
        let used = NSRect(x: well.minX, y: well.minY, width: (well.width * d.usedFraction).rounded(), height: well.height)
        WarpColors.gauge.setFill(); used.fill()
        let label = "\(Self.size(d.free)) Free"
        text(label, x: well.minX + 2)
        NSGraphicsContext.saveGraphicsState()
        used.clip()
        text(label, x: well.minX + 2, color: .white)
        NSGraphicsContext.restoreGraphicsState()
    }

    static func size(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_000_000
        if mb < 1000 { return "\(Int(mb)) MB" }
        let gb = mb / 1000
        return gb < 100 ? String(format: "%.1f GB", gb) : "\(Int(gb)) GB"
    }

    static func clockText(_ d: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "hh:mm:ss a"
        return f.string(from: d)
    }

    struct Volume { let url: URL; let letter: Character; let fs: String; let free: Int64; let usedFraction: CGFloat }

    /// The local volumes, the startup disk first as C:, the others on from D:.
    static func volumes() -> [Volume] {
        let keys: [URLResourceKey] = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsLocalKey]
        let urls = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? [URL(fileURLWithPath: "/")])
            .filter { (try? $0.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal != false }
        let letters = Array("CDEFGHIJKLMNOPQRSTUVWXYZ")
        return urls.prefix(letters.count).enumerated().map { i, url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            let total = Int64(v?.volumeTotalCapacity ?? 0)
            let free = v?.volumeAvailableCapacityForImportantUsage ?? Int64(v?.volumeAvailableCapacity ?? 0)
            var st = statfs()
            let fs = statfs(url.path, &st) == 0 ? withUnsafePointer(to: &st.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0).uppercased() }
            } : "APFS"
            return Volume(url: url, letter: letters[i], fs: fs, free: free,
                          usedFraction: total > 0 ? CGFloat(max(0, min(1, 1 - Double(free) / Double(total)))) : 0)
        }
    }

    /// A tray object's 16-pixel picture: the theme's own small drawing, else its 32-pixel
    /// drawing halved without smoothing, else the Mac's icon.
    private func trayIcon(_ path: String) -> NSImage? {
        let bundleID = Bundle(path: path)?.bundleIdentifier
        if let b = bundleID, let file = theme.config.iconMappings[b] {
            if let i = image("mini/" + file) { return i }
            if let i = image(file) { return i }
        }
        return Self.menuIcon(path: path)
    }

    /// An object's picture for a menu: the theme's mapped drawing, else the Mac's icon.
    static func menuIcon(path: String) -> NSImage? {
        KDEMenus.miniIcon(bundleID: Bundle(path: path)?.bundleIdentifier, path: path)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let part = rects.part(at: reference(convert(event.locationInWindow, from: nil))), part != .tray else { return }
        pressed = part
        needsDisplay = true
        // The menus open as the button goes down, as on Warp; the others act when it comes up.
        if [.warp, .windowList, .switcher].contains(part) { open(part) }
    }

    override func mouseUp(with event: NSEvent) {
        let part = pressed
        pressed = nil
        needsDisplay = true
        guard let part, rects.part(at: reference(convert(event.locationInWindow, from: nil))) == part else { return }
        if ![.warp, .windowList, .switcher].contains(part) { open(part) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard case .trayItem(let i)? = rects.part(at: reference(convert(event.locationInWindow, from: nil))) else { return }
        let path = trays.shown[i]
        post([CDEMenuItem(title: "Open", action: { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }),
              CDEMenuItem(title: "Delete from Tray", action: { [weak self] in self?.change { $0.remove(at: i) } })],
             under: rects.trayItems[i])
    }

    func open(_ part: WarpCenterLayout.Part) {
        let r = rects
        switch part {
        case .warp: post(WarpMenus.objectMenu(), under: r.warp)
        case .windowList: post(WarpMenus.windowList(), under: r.windowList)
        case .lockup: ScreensaverController.shared.start()
        case .find: WarpMenus.find()
        case .shutdown: WarpMenus.shutDown()
        case .drive:
            volumeIndex += 1
            needsDisplay = true
        case .switcher: post(switcherMenu(), under: r.switcher)
        case .trayItem(let i): NSWorkspace.shared.open(URL(fileURLWithPath: trays.shown[i]))
        case .info: ThemeReadmeController.shared.showForActiveTheme()
        case .clock: CDEActions.settings("com.apple.Date-Time-Settings.extension")()
        case .tray: break
        }
    }

    /// The menu over a button, its left edge on the button's, standing on the bar.
    private func post(_ items: [CDEMenuItem], under r: NSRect) {
        guard let window else { return }
        CDEMenu.look = .warp   // the size below is measured in Warp's metrics
        let h = CDEMenu.size(of: items, title: nil).height
        let origin = window.convertToScreen(convert(points(r), to: nil)).origin
        CDEMenu.show(items, at: NSPoint(x: origin.x, y: window.frame.maxY + h), look: .warp)
    }

    private func change(_ edit: (inout WarpTrays) -> Void) {
        edit(&trays)
        trays.save()
        needsDisplay = true
        rebuildToolTips()
    }

    /// The trays by name, the shown one ticked; the objects of the shown tray the bar has no
    /// room for; and the trays added or deleted.
    private func switcherMenu() -> [CDEMenuItem] {
        var items = trays.trays.indices.map { i in
            CDEMenuItem(title: (i == trays.current ? "\u{2713} " : "   ") + "Tray \(i + 1)", action: { [weak self] in self?.change { $0.current = i } })
        }
        let hidden = trays.shown.dropFirst(rects.trayItems.count)
        if !hidden.isEmpty {
            items.append(.separator)
            items += hidden.map { path in
                CDEMenuItem(title: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""),
                            icon: Self.menuIcon(path: path), action: { NSWorkspace.shared.open(URL(fileURLWithPath: path)) })
            }
        }
        items += [.separator,
                  CDEMenuItem(title: "Add a Tray", action: { [weak self] in self?.change { $0.addTray() } }),
                  CDEMenuItem(title: "Delete this Tray", enabled: trays.trays.count > 1, action: { [weak self] in self?.change { $0.deleteTray() } })]
        return items
    }

    // MARK: Drop: an app, folder or document dragged onto the tray joins it

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { trayDrop(sender) ? .link : [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { trayDrop(sender) ? .link : [] }
    private func trayDrop(_ sender: NSDraggingInfo) -> Bool {
        let p = reference(convert(sender.draggingLocation, from: nil))
        return rects.tray.contains(p) || rects.switcher.contains(p)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard trayDrop(sender),
              let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return false }
        change { $0.add(urls.map(\.path)) }
        return true
    }

    // MARK: Fly-over help and VoiceOver

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        rebuildToolTips()
    }

    private func label(_ part: WarpCenterLayout.Part) -> String {
        switch part {
        case .warp: return "Warp Button"
        case .windowList: return "Window List"
        case .lockup: return "Lockup now"
        case .find: return "Find"
        case .shutdown: return "Shut down"
        case .drive: return "Drive status"
        case .switcher: return "Tray \(trays.current + 1)"
        case .trayItem(let i): return FileManager.default.displayName(atPath: trays.shown[i]).replacingOccurrences(of: ".app", with: "")
        case .info: return "Information"
        case .clock: return "Clock, \(Self.clockText())"
        case .tray: return "Tray"
        }
    }

    private func rebuildToolTips() {
        removeAllToolTips()
        for (part, r) in rects.parts where part != .tray && part != .clock { addToolTip(points(r), owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        rects.part(at: reference(point)).map(label) ?? ""
    }

    /// Held until the next question: the accessibility server keeps no reference of its own.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = rects.parts.filter { $0.0 != .tray }.map { part, r in
            AccessibleHotspot.make(in: self, label: label(part), rect: points(r)) { [weak self] in self?.open(part) }
        }
        return axParts
    }
}

/// The WarpCenter's menus: the Warp button's objects, the Window List.
enum WarpMenus {
    static func icon(_ file: String) -> NSImage? {
        ThemeManager.shared.activeTheme?.iconResource(file).flatMap { NSImage(contentsOf: $0) }
    }

    /// The Warp button's menu: the objects of a fresh Warp 4 desktop, folders as cascades, then
    /// the WarpCenter's own commands. Drives and System Setup sit in OS/2 System, as Warp 4 put them.
    static func objectMenu() -> [CDEMenuItem] {
        let settings = CDEActions.settings
        return [
            CDEMenuItem(title: "Assistance Center", icon: icon("obj_assist.png"), action: { ThemeReadmeController.shared.showForActiveTheme() }),
            CDEMenuItem(title: "Connections", icon: icon("obj_connect.png"), action: settings("com.apple.Network-Settings.extension")),
            CDEMenuItem(title: "OS/2 System", icon: icon("obj_system.png"), submenu: systemFolder()),
            CDEMenuItem(title: "Programs", icon: icon("obj_programs.png"), submenu: programs()),
            CDEMenuItem(title: "Templates", submenu: templates()),
            CDEMenuItem(title: "WebExplorer", icon: icon("obj_web.png"), action: CDEActions.defaultApp(for: "https://")),
            CDEMenuItem(title: "Shredder", icon: icon("obj_shredder.png"), action: CDEActions.open(CDEActions.trash)),
            .separator,
            CDEMenuItem(title: "Window List", icon: icon("wc_windowlist.png"), submenu: windowList()),
            CDEMenuItem(title: "Lockup now", icon: icon("wc_lockup.png"), action: { ScreensaverController.shared.start() }),
            CDEMenuItem(title: "Find...", icon: icon("wc_find.png"), action: find),
            CDEMenuItem(title: "Shut down...", icon: icon("wc_shutdown.png"), action: shutDown),
        ]
    }

    /// The OS/2 System folder: Drives, System Setup and the command prompts.
    static func systemFolder() -> [CDEMenuItem] {
        let settings = CDEActions.settings
        return [
            CDEMenuItem(title: "Drives", icon: icon("wc_drive.png"), submenu: drives()),
            CDEMenuItem(title: "System Setup", icon: icon("obj_system.png"), submenu: [
                CDEMenuItem(title: "System", action: CDEActions.app("com.apple.systempreferences")),
                CDEMenuItem(title: "Display", action: settings("com.apple.Displays-Settings.extension")),
                CDEMenuItem(title: "Sound", action: settings("com.apple.Sound-Settings.extension")),
                CDEMenuItem(title: "Keyboard", action: settings("com.apple.Keyboard-Settings.extension")),
                CDEMenuItem(title: "Mouse", action: settings("com.apple.Mouse-Settings.extension")),
                CDEMenuItem(title: "System Clock", icon: icon("os2_clock.png"), action: settings("com.apple.Date-Time-Settings.extension")),
            ]),
            CDEMenuItem(title: "Command Prompts", submenu: [
                CDEMenuItem(title: "OS/2 Window", action: CDEActions.app("com.apple.Terminal")),
            ]),
        ]
    }

    /// A desktop object opened (`type: "warp"`, its id in `args`). A folder opens as the
    /// cascade the Warp button shows for it, where the pointer is.
    /// shortcut: folders open as a menu, not as a Workplace Shell icon view; build the window if Maik wants it.
    static func openObject(_ id: String?) {
        switch id {
        case "system": CDEMenu.show(systemFolder(), at: NSEvent.mouseLocation, look: .warp)
        case "templates": CDEMenu.show(templates(), at: NSEvent.mouseLocation, look: .warp)
        case "web": CDEActions.defaultApp(for: "https://")()
        default: NSSound.beep()
        }
    }

    static func templates() -> [CDEMenuItem] {
        [CDEMenuItem(title: "Folder", action: { newOnDesktop("Folder", folder: true) }),
         CDEMenuItem(title: "Data File", action: { newOnDesktop("Data File.txt", folder: false) })]
    }

    /// The Desktop's pop-up menu, what the Mac can do of it: arrange and refresh the objects,
    /// find, lock up and shut down, and the properties, which are RetroMac's settings.
    static func desktopMenu() -> [CDEMenuItem] {
        [CDEMenuItem(title: "Refresh", action: { DesktopIconsController.shared.update() }),
         CDEMenuItem(title: "Arrange", action: { DesktopIconsController.shared.snapToGrid() }),
         .separator,
         CDEMenuItem(title: "Find...", icon: icon("wc_find.png"), action: find),
         CDEMenuItem(title: "Lockup now", icon: icon("wc_lockup.png"), action: { ScreensaverController.shared.start() }),
         CDEMenuItem(title: "Shut down...", icon: icon("wc_shutdown.png"), action: shutDown),
         .separator,
         CDEMenuItem(title: "Properties", action: { AppDelegate.shared?.launcherOpenSettings() })]
    }

    /// Every installed Mac app, A to Z, each with its picture.
    static func programs() -> [CDEMenuItem] {
        let apps = KDEApps.apps().map { a in
            CDEMenuItem(title: a.title, icon: KDEMenus.miniIcon(bundleID: a.bundleID, path: a.path), action: { KDEApps.open(a) })
        }
        return apps.isEmpty ? [CDEMenuItem(title: "(Empty)", enabled: false)] : fit(apps)
    }

    static func drives() -> [CDEMenuItem] {
        WarpCenterView.volumes().map { v in
            CDEMenuItem(title: "Drive \(v.letter) – " + FileManager.default.displayName(atPath: v.url.path), icon: icon("wc_drive.png"),
                        action: CDEActions.open(v.url))
        }
    }

    /// One row per window with its title and its app's picture; a click brings exactly that
    /// window back. Without Accessibility the Mac names no windows, so the list holds the
    /// running apps and says how to get the windows.
    static func windowList() -> [CDEMenuItem] {
        let tracker = MinimizedWindowTracker.shared
        var items = tracker.allWindows.map { w in
            let app = NSRunningApplication(processIdentifier: w.pid)
            let title = w.title.isEmpty ? (app?.localizedName ?? "Window") : w.title
            return CDEMenuItem(title: title, icon: KDEMenus.miniIcon(bundleID: w.bundleID, pid: w.pid), action: { tracker.activate(w) })
        }
        if items.isEmpty { items = [CDEMenuItem(title: "(No windows)", enabled: false)] }
        if tracker.isLimited {
            items += [.separator, CDEMenuItem(title: "Show single windows...", action: CDEActions.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!))]
        }
        return fit(items)
    }

    /// A list taller than the screen ends in "More", which holds the rest.
    static func fit(_ list: [CDEMenuItem]) -> [CDEMenuItem] {
        let rows = max(8, Int(((NSScreen.screens.first?.visibleFrame.height ?? 800) - WarpCenterView.height - 40) / CDEMenu.warpRow))
        guard list.count > rows else { return list }
        return Array(list.prefix(rows - 1)) + [CDEMenuItem(title: "More", submenu: fit(Array(list.dropFirst(rows - 1))))]
    }

    /// Warp's Find looked for objects; the Mac's is the Finder's search.
    static func find() {
        if let finder = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder") { NSWorkspace.shared.open(finder) }
    }

    /// Warp asked before it shut down, and so does this: the Mac then asks each app to save.
    static func shutDown() {
        let a = NSAlert()
        a.messageText = "Shut down?"
        a.informativeText = "Shutdown closes all windows and turns the Mac off. Apps with unsaved documents ask first."
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        NSAppleScript(source: "tell application \"System Events\" to shut down")?.executeAndReturnError(nil)
    }

    /// A template dragged off: a new object of its kind on the desktop, under a free name.
    static func newOnDesktop(_ name: String, folder: Bool) {
        guard let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { return }
        let fm = FileManager.default
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var url = desktop.appendingPathComponent(name)
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = desktop.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        let ok = folder ? (try? fm.createDirectory(at: url, withIntermediateDirectories: false)) != nil : fm.createFile(atPath: url.path, contents: Data())
        if !ok { NSSound.beep() }
    }
}
