import AppKit

/// An installed app as APPS lists it.
struct GEMApp: Equatable {
    let url: URL
    let name: String
    let bundleID: String?
    /// The App Store category it declares, short ("productivity"); empty when it declares none.
    let category: String
    /// The bundle's date, for Sort by Date.
    var date: Date? = nil
    /// Remembered from a located place whose disk is not connected: listed, dimmed, not startable.
    var missing = false
    /// What the label says: the name, with its folder or disk when another entry shares the name
    /// or the bundle id, so two copies of an app stay apart.
    var display: String = ""
    var location: String { url.deletingLastPathComponent().path }
    var label: String { display.isEmpty ? name : display }
}

/// The apps the catalogue shows (Lastenheft P1): the system's, the shared and the personal
/// Applications folders and the Utilities, vendor folders inside them however they nest, and the
/// places added with Locate Application. An app is one entry however deep its helpers go: the
/// scan stops at every package and follows no folder link, so no link can loop it.
enum GEMApps {
    static var roots: [URL] {
        ["/Applications", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
            .map { URL(fileURLWithPath: $0) }
    }
    /// Folders below a root the scan goes into: Vendor/Suite/App.app is found, a deeper app is not.
    static let depth = 3

    /// Folders and apps added with Locate Application, and the apps last found in them.
    static var located: [String] {
        get { UserDefaults.standard.stringArray(forKey: "gemAppsLocated") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "gemAppsLocated") }
    }
    static var remembered: [String] {
        get { UserDefaults.standard.stringArray(forKey: "gemAppsRemembered") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "gemAppsRemembered") }
    }

    /// Every app below `roots`, the apps among `extra` and in the folders among it. File reading:
    /// off the main thread.
    static func scan(roots: [URL], extra: [URL] = []) -> [GEMApp] {
        let fm = FileManager.default
        var found: [URL] = []
        func walk(_ dir: URL, _ level: Int) {
            for child in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)) ?? [] {
                if child.pathExtension == "app" { found.append(child); continue }
                let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
                guard level < depth, v?.isDirectory == true, v?.isPackage != true, v?.isSymbolicLink != true else { continue }
                walk(child, level + 1)
            }
        }
        roots.forEach { walk($0, 0) }
        for e in extra where fm.fileExists(atPath: e.path) {
            if e.pathExtension == "app" { found.append(e) } else { walk(e, 0) }
        }
        var seen = Set<String>(), out: [GEMApp] = []
        let isLink = { (u: URL) in (try? u.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true }
        for url in found.filter({ !isLink($0) }) + found.filter(isLink) {   // the app itself, not a link to it, gives the name
            guard seen.insert(url.resolvingSymlinksInPath().path).inserted else { continue }
            let bundle = Bundle(url: url)
            let declared = bundle?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String ?? ""
            out.append(GEMApp(url: url, name: fm.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""),
                              bundleID: bundle?.bundleIdentifier,
                              category: declared.replacingOccurrences(of: "public.app-category.", with: ""),
                              date: (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate))
        }
        return distinguished(out)
    }

    /// Entries that share a name or a bundle id get their disk (another volume) or their folder.
    static func distinguished(_ apps: [GEMApp]) -> [GEMApp] {
        var byName: [String: Int] = [:], byID: [String: Int] = [:]
        for a in apps { byName[a.name.lowercased(), default: 0] += 1; if let id = a.bundleID { byID[id, default: 0] += 1 } }
        return apps.map { a in
            var a = a
            let twin = byName[a.name.lowercased(), default: 0] > 1 || (a.bundleID.map { byID[$0, default: 0] > 1 } ?? false)
            if twin {
                // Another disk (mounted under /Volumes) by its name, else the folder the copy lies in.
                let onOtherDisk = a.url.path.hasPrefix("/Volumes/")
                let place = onOtherDisk ? (try? a.url.resourceValues(forKeys: [.volumeNameKey]))?.volumeName : a.url.deletingLastPathComponent().lastPathComponent
                a.display = "\(a.name) (\(place ?? "?"))"
            }
            return a
        }
    }

    /// The whole catalogue: the scan, plus the remembered apps of located places that are away.
    /// Updates the memory of what each located place held. File reading: off the main thread.
    static func catalogue(located: [String], remembered: [String]) -> (apps: [GEMApp], remember: [String]) {
        let fm = FileManager.default
        let places = located.map { URL(fileURLWithPath: $0) }
        var apps = scan(roots: roots, extra: places)
        let present = places.filter { fm.fileExists(atPath: $0.path) }
        let fromPlaces = apps.filter { a in present.contains { a.url.path == $0.path || a.url.path.hasPrefix($0.path + "/") } }.map(\.url.path)
        // An app whose place is away stays listed; one whose place is back but is gone itself is forgotten.
        let away = remembered.filter { path in
            !fm.fileExists(atPath: path) && located.contains { path == $0 || path.hasPrefix($0 + "/") } && !present.contains { path == $0.path || path.hasPrefix($0.path + "/") }
        }
        for path in away {
            let u = URL(fileURLWithPath: path)
            apps.append(GEMApp(url: u, name: u.deletingPathExtension().lastPathComponent, bundleID: nil, category: "", missing: true))
        }
        return (apps, fromPlaces + away)
    }

    enum Sort: String { case name, date, size, type, none }

    /// The catalogue in the View menu's order. No sort keeps the scan's own order.
    static func sorted(_ apps: [GEMApp], by sort: GEMAppsSettings.Sort, sizes: [String: Int64] = [:]) -> [GEMApp] {
        guard sort != .none else { return apps }
        let byName = { (a: GEMApp, b: GEMApp) -> Bool in
            let n = a.label.localizedStandardCompare(b.label)
            return n == .orderedSame ? a.url.path < b.url.path : n == .orderedAscending
        }
        return apps.sorted { a, b in
            switch sort {
            case .type where a.category != b.category:
                if a.category.isEmpty || b.category.isEmpty { return !a.category.isEmpty }   // undeclared last
                return a.category < b.category
            case .date where a.date != b.date: return (a.date ?? .distantPast) > (b.date ?? .distantPast)    // newest first, as the desktop did
            case .size where sizes[a.url.path] != sizes[b.url.path]: return sizes[a.url.path, default: 0] > sizes[b.url.path, default: 0]
            default: return byName(a, b)
            }
        }
    }

    /// The disk space of a bundle, for Sort by Size. Walks the bundle: off the main thread.
    static func bundleSize(_ url: URL) -> Int64 {
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
        for case let f as URL in files {
            let v = try? f.resourceValues(forKeys: Set(keys))
            total += Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
        }
        return total
    }

    /// Starts the app, or brings it forward if it runs: the copy chosen, by its path.
    static func open(_ app: GEMApp) {
        guard !app.missing else {
            GEMDialog.show([.text(app.name), .text("is on a disk that is"), .text("not connected.")], buttons: ["OK"])
            return
        }
        // A running copy comes straight forward, its minimised windows with it.
        if let running = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleURL?.resolvingSymlinksInPath().path == app.url.resolvingSymlinksInPath().path && !$0.isTerminated }) {
            ApplicationMenuController.bringForward(running)
            return
        }
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { _, error in
            if error != nil { DispatchQueue.main.async { GEMDialog.show([.text("\(app.name)"), .text("could not be opened.")], buttons: ["OK"]) } }
        }
    }

    /// The picture of an app, normal and selected as a pair (P2): the user's own icon for it first,
    /// then the theme's motif (`iconMappings`, its `_sel` file beside it), then a delivered package,
    /// then TOS's program icon. An icon without a selected state of its own is darkened.
    private static var cache: [String: NSImage] = [:]
    static func clearIcons() { cache = [:] }
    static func icon(bundleID: String?, selected: Bool) -> NSImage? {
        guard let theme = ThemeManager.shared.activeTheme else { return nil }
        let key = "\(theme.stableID)|\(bundleID ?? "-")|\(selected)"
        if let i = cache[key] { return i }
        var image: NSImage?
        if let id = bundleID, ThemeManager.shared.customIconPath(for: id) != nil
            || (theme.config.iconMappings[id] == nil && ThemeManager.shared.hasThemedIcon(for: id)) {
            let own = ThemeManager.shared.icon(for: id, size: 64)
            image = selected ? darkened(own) : own
        } else if let file = bundleID.flatMap({ theme.config.iconMappings[$0] }) ?? theme.config.fallbackIcon {
            image = theme.iconResource(selected ? file.replacingOccurrences(of: ".png", with: "_sel.png") : file).flatMap { NSImage(contentsOf: $0) }
        }
        cache[key] = image
        return image
    }

    static func darkened(_ img: NSImage) -> NSImage {
        NSImage(size: img.size, flipped: false) { r in
            img.draw(in: r)
            NSColor.black.withAlphaComponent(0.5).setFill()
            r.fill(using: .sourceAtop)
            return true
        }
    }
}

/// View settings for APPS, kept between sessions: chosen with APPS closed, they hold for its next opening.
enum GEMAppsSettings {
    typealias Sort = GEMApps.Sort
    static var asText: Bool {
        get { UserDefaults.standard.bool(forKey: "gemAppsAsText") }
        set { UserDefaults.standard.set(newValue, forKey: "gemAppsAsText"); GEMAppsWindowController.shared.view?.relayout(keepSelection: true) }
    }
    static var sort: Sort {
        get {
            if let s = UserDefaults.standard.string(forKey: "gemAppsSort").flatMap(Sort.init) { return s }
            return UserDefaults.standard.bool(forKey: "gemAppsByType") ? .type : .name   // the setting before Date, Size and No sort
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "gemAppsSort"); GEMAppsWindowController.shared.view?.resort() }
    }
    static var sizeToFit: Bool {
        get { UserDefaults.standard.object(forKey: "gemAppsSizeToFit") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "gemAppsSizeToFit"); GEMAppsWindowController.shared.view?.relayout(keepSelection: true) }
    }
}

final class GEMWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class GEMAppsWindowController {
    static let shared = GEMAppsWindowController()
    private var window: GEMWindow?
    var view: GEMAppsView? { window?.contentView as? GEMAppsView }
    var isVisible: Bool { window?.isVisible == true }

    /// Where APPS first opens, after the Lastenheft's mock-ups: 184 points in, 104 down, 982 wide,
    /// as tall as the screen leaves room for, at most 578 (four rows of five).
    static func defaultFrame(on screen: NSScreen) -> NSRect {
        let f = screen.frame
        let w = min(982, f.width - 184 - 24), h = min(578, f.height - 104 - 60)
        return NSRect(x: f.minX + 184, y: f.maxY - 104 - h, width: w, height: h)
    }

    /// `screen`: the screen whose APPS icon was opened; the window comes over to it (P2a).
    func show(on screen: NSScreen? = nil) {
        if window == nil {
            let screen = screen ?? NSScreen.screens.first ?? NSScreen.main!
            let f = Self.defaultFrame(on: screen)
            let w = GEMWindow(contentRect: f, styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.hasShadow = false
            w.title = "APPS"
            w.minSize = NSSize(width: 320, height: 240)
            w.contentView = GEMAppsView(frame: NSRect(origin: .zero, size: f.size))
            w.setFrameAutosaveName("GEMAppsWindow")   // the user's place and size, kept per screen layout
            window = w
        }
        if let screen, let w = window, w.screen != screen { w.setFrame(Self.defaultFrame(on: screen), display: false) }
        keepOnScreen()
        view?.rescale()   // the desktop resolution may have changed while it was closed
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)   // an APPS window already open comes forward
        view?.rescan()
    }

    /// A window left on a display that went away comes back to the main one (P2).
    func keepOnScreen() {
        guard let w = window else { return }
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(w.frame).width >= 120 && $0.visibleFrame.intersection(w.frame).height >= 60 }),
           let screen = NSScreen.screens.first {
            w.setFrame(Self.defaultFrame(on: screen), display: true)
        }
    }

    func close() { window?.orderOut(nil) }
}

/// The APPS window in GEM's furniture (D6, `_3.png`, the Lastenheft's mock-ups): the close box at
/// the left of the title bar, the full box at its right, the info line under it, scroll arrows and
/// stippled tracks with a grey slider, the size box in the bottom right corner; 40-point gadgets.
final class GEMAppsView: GEMView {
    private var all: [GEMApp] = []
    private(set) var apps: [GEMApp] = []
    private var selectedURL: URL? { didSet { needsDisplay = true } }
    private var scroll = NSPoint.zero
    private var savedFrame: NSRect?
    private var typed = "", typedAt = Date.distantPast
    private var observers: [NSObjectProtocol] = []
    private static var sizes: [String: Int64] = [:]
    private var sizing = false

    static let g: CGFloat = 20   // a gadget with its line; neighbours share the line
    static let infoH: CGFloat = 20

    override init(frame: NSRect) {
        super.init(frame: frame)
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] note in
                if (note.object as? NSWindow) === self?.window { self?.needsDisplay = true }
            })
        }
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The selection is the app itself, so sorting, scrolling and switching the view keep it.
    var selected: Int? { selectedURL.flatMap { u in apps.firstIndex { $0.url == u } } }
    var selectedApp: GEMApp? { selected.map { apps[$0] } }

    /// The catalogue from the last scan shows at once; the scan runs behind it (P3).
    func rescan() {
        let located = GEMApps.located, remembered = GEMApps.remembered
        if all.isEmpty { busy = true }   // the busy form only while the window has nothing to show yet
        DispatchQueue.global(qos: .userInitiated).async {
            let found = GEMApps.catalogue(located: located, remembered: remembered)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                GEMApps.remembered = found.remember
                guard found.apps != self.all else { return }
                self.all = found.apps
                self.resort()
            }
        }
    }

    func resort() {
        let sort = GEMAppsSettings.sort
        apps = GEMApps.sorted(all, by: sort, sizes: Self.sizes)
        if sort == .size { measure() }
        relayout(keepSelection: true)
    }

    /// Sort by Size measures the bundles once, behind the window, and sorts again when done.
    private func measure() {
        let todo = all.filter { !$0.missing && Self.sizes[$0.url.path] == nil }.map(\.url)
        guard !todo.isEmpty, !sizing else { return }
        sizing = true
        DispatchQueue.global(qos: .utility).async {
            let measured = Dictionary(todo.map { ($0.path, GEMApps.bundleSize($0)) }, uniquingKeysWith: { a, _ in a })
            DispatchQueue.main.async { [weak self] in
                Self.sizes.merge(measured) { a, _ in a }
                self?.sizing = false
                if GEMAppsSettings.sort == .size { self?.resort() }
            }
        }
    }

    func relayout(keepSelection: Bool = false) {
        clampScroll()
        if keepSelection, let i = selected { reveal(i) }
        needsDisplay = true
    }

    func runningChanged(_ paths: Set<String>) {
        for i in apps.indices where paths.contains(apps[i].url.resolvingSymlinksInPath().path) {
            let r = entryFrame(i)
            if r.intersects(content) { setNeedsDisplay(r.insetBy(dx: -1, dy: -1)) }
        }
    }

    // MARK: Geometry

    private var W: CGFloat { bounds.width }
    private var H: CGFloat { bounds.height }
    private var g: CGFloat { Self.g }
    var closeBox: NSRect { NSRect(x: 0, y: 0, width: g, height: g) }
    var fullBox: NSRect { NSRect(x: W - g, y: 0, width: g, height: g) }
    var titleBar: NSRect { NSRect(x: g - 1, y: 0, width: W - 2 * g + 2, height: g) }
    var infoLine: NSRect { NSRect(x: 0, y: g - 1, width: W, height: Self.infoH) }
    var contentBox: NSRect { NSRect(x: 0, y: infoLine.maxY - 1, width: W - g + 1, height: H - infoLine.maxY + 1 - g + 1) }
    var content: NSRect { contentBox.insetBy(dx: 1, dy: 1) }
    var upBox: NSRect { NSRect(x: W - g, y: contentBox.minY, width: g, height: g) }
    var downBox: NSRect { NSRect(x: W - g, y: H - 2 * g + 1, width: g, height: g) }
    var vTrack: NSRect { NSRect(x: W - g, y: upBox.maxY - 1, width: g, height: downBox.minY - upBox.maxY + 2) }
    var leftBox: NSRect { NSRect(x: 0, y: H - g, width: g, height: g) }
    var rightBox: NSRect { NSRect(x: W - 2 * g + 1, y: H - g, width: g, height: g) }
    var hTrack: NSRect { NSRect(x: leftBox.maxX - 1, y: H - g, width: rightBox.minX - leftBox.maxX + 2, height: g) }
    var sizeBox: NSRect { NSRect(x: W - g, y: H - g, width: g, height: g) }

    private var cellW: CGFloat { GEMChrome.cellW }
    private var cellH: CGFloat { GEMChrome.cellH }
    /// Icon columns: as many as the window holds with Size to Fit, else a fixed eight.
    var columns: Int { GEMAppsSettings.sizeToFit ? max(1, Int(content.width / cellW)) : 8 }
    /// Size to Fit shares the room the columns leave between both sides.
    private var gridInset: CGFloat { GEMAppsSettings.sizeToFit ? max(0, ((content.width - CGFloat(columns) * cellW) / 2).rounded(.down)) : 0 }
    static let textChars = 64
    var contentSize: NSSize {
        if GEMAppsSettings.asText { return NSSize(width: CGFloat(Self.textChars) * GEMChrome.charW, height: CGFloat(apps.count) * GEMChrome.rowH + 4) }
        let rows = (apps.count + columns - 1) / columns
        return NSSize(width: CGFloat(columns) * cellW + 2 * gridInset, height: CGFloat(rows) * cellH + 4)
    }
    /// An entry's cell (a row in the text view) in view coordinates, scrolled.
    func entryRect(_ i: Int) -> NSRect {
        if GEMAppsSettings.asText {
            return NSRect(x: content.minX - scroll.x, y: content.minY + 2 + CGFloat(i) * GEMChrome.rowH - scroll.y,
                          width: max(content.width, contentSize.width), height: GEMChrome.rowH)
        }
        return NSRect(x: content.minX + gridInset + CGFloat(i % columns) * cellW - scroll.x, y: content.minY + 4 + CGFloat(i / columns) * cellH - scroll.y,
                      width: cellW, height: cellH)
    }
    func iconLayout(_ i: Int) -> GEMChrome.IconLayout { GEMChrome.iconLayout(cell: entryRect(i), name: apps[i].label, isApp: true) }
    /// What an entry covers on screen: its row, or its picture and label.
    func entryFrame(_ i: Int) -> NSRect { GEMAppsSettings.asText ? entryRect(i) : iconLayout(i).frame }

    private func clampScroll() {
        scroll.x = max(0, min(scroll.x, contentSize.width - content.width))
        scroll.y = max(0, min(scroll.y, contentSize.height - content.height))
    }

    /// The slider in a track: its length the visible share, its place the scrolled share.
    private func thumb(in track: NSRect, vertical: Bool) -> NSRect {
        let len = vertical ? track.height : track.width
        let total = vertical ? contentSize.height : contentSize.width
        let visible = vertical ? content.height : content.width
        let pos = vertical ? scroll.y : scroll.x
        let t = total <= visible ? len : max(g, (len * visible / total).rounded())
        let off = total <= visible ? 0 : ((len - t) * pos / (total - visible)).rounded()
        return vertical ? NSRect(x: track.minX, y: track.minY + off, width: track.width, height: t)
                        : NSRect(x: track.minX + off, y: track.minY, width: t, height: track.height)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.imageInterpolation = .none
        let active = window?.isKeyWindow == true
        let ink: NSColor = active ? .black : .white

        gadget(closeBox); GEMChrome.bitmap(GEMChrome.closeMark, at: NSPoint(x: closeBox.midX - 3, y: closeBox.midY - 5), color: ink)
        gadget(fullBox); GEMChrome.bitmap(GEMChrome.fullMark, at: NSPoint(x: fullBox.midX - 3, y: fullBox.midY - 6), color: ink)
        gadget(titleBar)
        let title = "D:\\*.*"
        GEMChrome.text(title, at: NSPoint(x: (titleBar.midX - GEMChrome.textWidth(title) / 2).rounded(), y: titleBar.minY + 2), color: ink)

        NSColor.white.setFill(); infoLine.fill(); GEMChrome.outline(infoLine)
        let info: String
        if let app = selectedApp, app.missing { info = "\(app.name) is not reachable." }
        else { info = selectedApp.map { _ in "1 of \(apps.count) applications selected." } ?? "\(apps.count) applications." }
        GEMChrome.text(info, at: NSPoint(x: infoLine.minX + 8, y: infoLine.minY + 2), color: active ? .black : GEMChrome.shade)

        NSColor.white.setFill(); contentBox.fill(); GEMChrome.outline(contentBox)
        NSGraphicsContext.current?.saveGraphicsState()
        content.intersection(dirtyRect).clip()
        let sel = selected
        for i in visibleRange() {
            let app = apps[i]
            let isSel = i == sel
            let running = !app.missing && GEMRunning.shared.isRunning(app.url)
            if GEMAppsSettings.asText {
                let r = entryRect(i)
                guard r.intersects(dirtyRect) else { continue }
                if isSel { NSColor.black.setFill(); r.fill() }
                let colour: NSColor = isSel ? .white : .black
                if running { GEMChrome.diamond(at: NSPoint(x: r.minX + 5, y: r.minY + 5), color: colour) }   // the same status column
                let name = app.label.count > 30 ? String(app.label.prefix(29)) + "…" : app.label
                GEMChrome.text(name.padding(toLength: 32, withPad: " ", startingAt: 0) + (app.missing ? "(not reachable)" : app.location),
                               at: NSPoint(x: r.minX + 16, y: r.minY), color: colour)
                if app.missing { GEMChrome.checker(r, color: isSel ? .black : .white) }
            } else {
                let l = iconLayout(i)
                guard l.frame.intersects(dirtyRect) else { continue }
                GEMChrome.drawIcon(GEMApps.icon(bundleID: app.bundleID, selected: isSel), letter: nil, layout: l,
                                   selected: isSel, running: running, dimmed: app.missing)
            }
        }
        NSGraphicsContext.current?.restoreGraphicsState()

        for (box, dir) in [(upBox, 0), (downBox, 1), (leftBox, 2), (rightBox, 3)] { gadget(box); arrow(box, dir, ink) }
        for (track, v) in [(vTrack, true), (hTrack, false)] {
            NSColor.white.setFill(); track.fill()
            GEMChrome.checker(track.insetBy(dx: 1, dy: 1), color: .black)
            GEMChrome.outline(track)
            gadget(thumb(in: track, vertical: v))
        }
        gadget(sizeBox)
        GEMChrome.bitmap(["#######", "#.....#", "#.....#", "#..####", "#..#..#", "#..#..#", "####..#"], at: NSPoint(x: sizeBox.midX - 4, y: sizeBox.midY - 4), color: ink)
    }

    /// The entries whose rows can be in view: only those are laid out and drawn (P3).
    private func visibleRange() -> Range<Int> {
        guard !apps.isEmpty else { return 0..<0 }
        let rowH = GEMAppsSettings.asText ? GEMChrome.rowH : cellH
        let perRow = GEMAppsSettings.asText ? 1 : columns
        let first = max(0, Int((scroll.y - 4) / rowH) - 1) * perRow
        let last = min(apps.count, (Int((scroll.y + content.height) / rowH) + 2) * perRow)
        return first < last ? first..<last : 0..<0
    }

    private func gadget(_ r: NSRect) { GEMChrome.outline(r); GEMChrome.raised(r.insetBy(dx: 1, dy: 1)) }

    /// The hollow arrows of the scroll boxes: 0 up, 1 down, 2 left, 3 right.
    private func arrow(_ r: NSRect, _ dir: Int, _ ink: NSColor) {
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
        GEMChrome.bitmap(rows, at: NSPoint(x: (r.midX - w / 2).rounded(), y: (r.midY - h / 2).rounded()), color: ink)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if closeBox.contains(p) { GEMAppsWindowController.shared.close(); return }
        if fullBox.contains(p) { toggleFull(); return }
        if sizeBox.contains(p) { track(event) { [weak self] q, start, frame in self?.resize(from: frame, by: NSSize(width: q.x - start.x, height: q.y - start.y)) }; return }
        if titleBar.contains(p) { window?.performDrag(with: event); return }
        let step = GEMAppsSettings.asText ? GEMChrome.rowH : cellH
        if upBox.contains(p) { scrollBy(0, -step); return }
        if downBox.contains(p) { scrollBy(0, step); return }
        if leftBox.contains(p) { scrollBy(-cellW, 0); return }
        if rightBox.contains(p) { scrollBy(cellW, 0); return }
        for (trackRect, v) in [(vTrack, true), (hTrack, false)] where trackRect.contains(p) {
            let t = thumb(in: trackRect, vertical: v)
            if t.contains(p) { dragThumb(event, track: trackRect, vertical: v); return }
            let page = v ? content.height : content.width
            let before = v ? p.y < t.minY : p.x < t.minX
            if v { scrollBy(0, before ? -page : page) } else { scrollBy(before ? -page : page, 0) }
            return
        }
        guard content.contains(p) else { return }
        guard let i = visibleRange().first(where: { entryHit($0, p) }) else { selectedURL = nil; return }
        selectedURL = apps[i].url
        // One click selects, the second opens, once (P1).
        if event.clickCount == 2 { GEMApps.open(apps[i]); return }
        guard event.clickCount == 1, !apps[i].missing else { return }
        dragOut(event, app: apps[i])
    }

    private func entryHit(_ i: Int, _ p: NSPoint) -> Bool {
        GEMAppsSettings.asText ? entryRect(i).contains(p) : iconLayout(i).contains(p)
    }

    /// Follows the pointer until the button comes up: `step(point in screen, start, window frame at start)`.
    private func track(_ event: NSEvent, _ step: (NSPoint, NSPoint, NSRect) -> Void) {
        guard let window else { return }
        let start = NSEvent.mouseLocation, frame = window.frame
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            step(NSEvent.mouseLocation, start, frame)
            if e.type == .leftMouseUp { break }
        }
    }

    private func resize(from frame: NSRect, by d: NSSize) {
        guard let window else { return }
        let w = max(window.minSize.width, frame.width + d.width), h = max(window.minSize.height, frame.height - d.height)
        window.setFrame(NSRect(x: frame.minX, y: frame.maxY - h, width: w, height: h), display: true)   // the top left stays
        relayout()
    }

    private func toggleFull() {
        guard let window, let screen = window.screen ?? NSScreen.screens.first else { return }
        if let saved = savedFrame { window.setFrame(saved, display: true); savedFrame = nil }
        else {
            savedFrame = window.frame
            let top = GEMDesktopController.barHeight(on: screen)
            window.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height - top), display: true)
        }
        relayout()
    }

    private func dragThumb(_ event: NSEvent, track: NSRect, vertical v: Bool) {
        let s0 = scroll
        let thumbLen = v ? thumb(in: track, vertical: true).height : thumb(in: track, vertical: false).width
        let room = (v ? track.height : track.width) - thumbLen
        let range = v ? contentSize.height - content.height : contentSize.width - content.width
        guard room > 0, range > 0 else { return }
        self.track(event) { [weak self] q, start, _ in
            guard let self else { return }
            let d = (v ? start.y - q.y : q.x - start.x) / GEMChrome.scale   // screen points grow upwards, the view's units downwards
            if v { self.scroll.y = s0.y + d * range / room } else { self.scroll.x = s0.x + d * range / room }
            self.relayout()
        }
    }

    private func scrollBy(_ dx: CGFloat, _ dy: CGFloat) { scroll.x += dx; scroll.y += dy; relayout() }
    override func scrollWheel(with event: NSEvent) {
        let k = (event.hasPreciseScrollingDeltas ? 1 : 10) / GEMChrome.scale
        scroll.x -= event.scrollingDeltaX * k
        scroll.y -= event.scrollingDeltaY * k
        relayout()
    }

    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); clampScroll() }

    /// Drags an app out as its file: onto the desktop it is pinned as an icon (D2).
    private func dragOut(_ event: NSEvent, app: GEMApp) {
        guard let window else { return }
        let start = event.locationInWindow
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { return }
            if hypot(e.locationInWindow.x - start.x, e.locationInWindow.y - start.y) > 4 {
                let item = NSDraggingItem(pasteboardWriter: app.url as NSURL)
                let pic = GEMApps.icon(bundleID: app.bundleID, selected: true) ?? NSWorkspace.shared.icon(forFile: app.url.path)
                let p = convert(e.locationInWindow, from: nil)
                item.setDraggingFrame(NSRect(x: p.x - 16, y: p.y - 16, width: 32, height: 32), contents: pic)
                beginDraggingSession(with: [item], event: e, source: self)
                return
            }
        }
    }

    // MARK: Keyboard: arrows, Return, type to jump, Tab to the menu bar

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" { GEMAppsWindowController.shared.close(); return }
        let cols = GEMAppsSettings.asText ? 1 : columns
        switch event.keyCode {
        case 36, 76: if !event.isARepeat, let a = selectedApp { GEMApps.open(a) }; return
        case 48: GEMDesktopController.shared.barView?.open(0); return
        case 125: move(cols); return
        case 126: move(-cols); return
        case 124: move(GEMAppsSettings.asText ? 0 : 1); return
        case 123: move(GEMAppsSettings.asText ? 0 : -1); return
        default: break
        }
        guard let chars = event.characters, !chars.isEmpty, !event.modifierFlags.contains(.command) else { super.keyDown(with: event); return }
        if Date().timeIntervalSince(typedAt) > 1 { typed = "" }
        typed += chars; typedAt = Date()
        if let i = apps.firstIndex(where: { $0.label.lowercased().hasPrefix(typed.lowercased()) }) { selectedURL = apps[i].url; reveal(i) }
    }

    func select(named name: String) {
        guard let i = apps.firstIndex(where: { $0.name == name }) else { return }
        selectedURL = apps[i].url; reveal(i)
    }

    private func move(_ by: Int) {
        guard !apps.isEmpty else { return }
        let i = min(apps.count - 1, max(0, (selected ?? -by.signum()) + by))
        selectedURL = apps[i].url
        reveal(i)
    }

    private func reveal(_ i: Int) {
        let r = GEMAppsSettings.asText ? entryRect(i) : iconLayout(i).frame.union(entryRect(i))
        if r.minY < content.minY { scroll.y -= content.minY - r.minY }
        if r.maxY > content.maxY { scroll.y += r.maxY - content.maxY }
        if !GEMAppsSettings.asText {
            if r.minX < content.minX { scroll.x -= content.minX - r.minX }
            if r.maxX > content.maxX { scroll.x += r.maxX - content.maxX }
        }
        clampScroll()
        needsDisplay = true
    }

    // MARK: VoiceOver

    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        var parts = [AccessibleHotspot.make(in: self, label: "Close", rect: closeBox) { GEMAppsWindowController.shared.close() },
                     AccessibleHotspot.make(in: self, label: "Full size", rect: fullBox) { [weak self] in self?.toggleFull() },
                     AccessibleHotspot.make(in: self, label: "Scroll up", rect: upBox) { [weak self] in self?.scrollBy(0, -(self?.content.height ?? 0)) },
                     AccessibleHotspot.make(in: self, label: "Scroll down", rect: downBox) { [weak self] in self?.scrollBy(0, self?.content.height ?? 0) }]
        for i in visibleRange() where entryFrame(i).intersects(content) {
            let app = apps[i]
            // The full name, whatever the label had room for; "running" whether selected or not.
            var label = app.label
            if app.missing { label += ", not reachable" } else if GEMRunning.shared.isRunning(app.url) { label += ", running" }
            parts.append(AccessibleHotspot.make(in: self, label: label, rect: entryFrame(i).intersection(content)) { GEMApps.open(app) })
        }
        axParts = parts
        return parts
    }
}

extension GEMAppsView: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.link, .delete] : [.copy, .link]
    }
}
