import AppKit
import Combine

/// Paper (Lastenheft 72b): a still paper surface over the screen, click-through and without
/// screen recording, plus macOS's own grayscale filter for the desaturation. Five profiles, each
/// keeping its own four values. Its own category, never a Metal shader: it has no Lite or full
/// variant and never goes to the camera, the viewport, the TV or a single window.
final class PaperLook: ObservableObject {
    static let shared = PaperLook()

    static let ids = ["paper-classic", "paper-sepia", "paper-kaleido", "paper-gallery", "paper-matte"]
    static let names = ["Classic", "Sepia", "Kaleido", "Gallery", "Matte"]
    static let notes = ["True grayscale", "Warm book tone", "Fine color screen", "Light color print paper", "Soft writing surface"]
    /// Paper tone, warmth (50 neutral), grain, desaturation; 0…100. Matte is the first start.
    static let factory: [[Int]] = [[54, 50, 56, 100], [79, 94, 47, 25], [62, 21, 66, 60], [37, 58, 44, 35], [33, 69, 38, 0]]
    static let swatches: [UInt32] = [0xe1e1df, 0xf1dfc2, 0xd9dce3, 0xe2e7df, 0xf5f2eb]
    static let presets: [PresetInfo] = ids.indices.map { PresetInfo(id: ids[$0], displayName: names[$0], description: notes[$0]) }

    static func isPaper(_ id: String?) -> Bool { id.map(ids.contains) ?? false }
    static func index(of id: String?) -> Int? { id.flatMap(ids.firstIndex) }

    private let store: UserDefaults
    @Published var profile: Int { didSet { store.set(profile, forKey: "paperProfile"); changed() } }
    @Published var values: [[Int]] { didSet { store.set(values, forKey: "paperValues"); changed() } }
    @Published var exceptionsOn: Bool { didSet { store.set(exceptionsOn, forKey: "paperExceptionsOn"); changed() } }
    /// Bundle IDs, in the order they were added.
    @Published var exceptions: [String] { didSet { store.set(exceptions, forKey: "paperExceptions"); changed() } }
    /// "Show Original": a pause for comparing, never stored.
    @Published var original = false { didSet { changed() } }

    init(store: UserDefaults = .standard) {
        self.store = store
        let p = store.object(forKey: "paperProfile") as? Int ?? 4
        profile = Self.ids.indices.contains(p) ? p : 4
        let v = store.array(forKey: "paperValues") as? [[Int]] ?? Self.factory
        values = v.count == 5 && v.allSatisfy { $0.count == 4 && $0.allSatisfy((0...100).contains) } ? v : Self.factory
        exceptionsOn = store.object(forKey: "paperExceptionsOn") as? Bool ?? true
        exceptions = store.stringArray(forKey: "paperExceptions") ?? []
    }

    var id: String { Self.ids[profile] }
    var name: String { Self.names[profile] }
    var current: [Int] { values[profile] }

    func set(_ slot: Int, _ value: Int) { values[profile][slot] = min(100, max(0, value)) }
    func resetProfile() { values[profile] = Self.factory[profile]; original = false }

    func addException(_ bundleID: String) { if !exceptions.contains(bundleID) { exceptions.append(bundleID) } }
    func excludes(_ bundleID: String?) -> Bool { exceptionsOn && bundleID.map(exceptions.contains) == true }

    /// Paper is no shader: a renderer of its own (TV, Remote Play, a per-app rule) gets the
    /// first built-in preset instead of a Paper ID (72b, A08).
    static func forOtherRenderer(_ id: String) -> String { isPaper(id) ? PresetRegistry.builtinPresets.first?.id ?? "crt-lite" : id }

    /// Desaturation only over all displays and only in the whole-screen scope: macOS's filter
    /// has no other reach, so on one display (or on the wallpaper) Paper is the surface alone.
    static var reachesAllDisplays: Bool {
        // A stored wallpaper scope without its licence never widens silently to the global filter.
        // The stored display, not its current id: a pinned display that is unplugged reads as 0.
        AppSettings.shared.targetDisplayUUID.isEmpty && !AppSettings.shared.shaderWallpaperOnly
    }
    var desaturation: Int { Self.reachesAllDisplays ? current[3] : 0 }

    /// The overlay, the menu and the footer follow this.
    private func changed() { NotificationCenter.default.post(name: .paperStateChanged, object: nil) }
}

/// The paper surface: one click-through window per covered screen, drawn once per change (a
/// profile, a slider, a display), never in a loop. The desaturation goes to DisplayFilterHelper,
/// shortly after the last slider move.
final class PaperOverlay {
    static let shared = PaperOverlay()

    private let paper = PaperLook.shared
    private(set) var isRunning = false
    private var wallpaper = false
    private var windows: [NSWindow] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    /// Why Paper is held back by the system: asleep, screens asleep, locked, another user's
    /// session. Each ends on its own, and Paper returns only when none is left.
    private var suspended: Set<String> = []
    /// The one chosen display is not connected: paused, the choice kept.
    private(set) var targetMissing = false
    private var filterWork: DispatchWorkItem?
    private var lastProfile = -1, lastShow = false

    var exceptionInFront: Bool { paper.excludes(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) }
    /// Drawing on screen right now.
    var isDrawing: Bool { isRunning && !paper.original && !exceptionInFront && suspended.isEmpty && !targetMissing }
    /// Paper's surface lies over this screen (whole-screen scope, drawing, a window there).
    func coversSurface(of screen: NSScreen?) -> Bool {
        guard isDrawing, !wallpaper, let screen else { return false }
        return windows.contains { $0.frame == screen.frame }
    }
    /// The desaturation was wanted but macOS's filter is someone else's or missing.
    var filterBlocked: Bool { isDrawing && paper.desaturation > 0 && !DisplayFilterHelper.isActive }

    func start(wallpaper: Bool) {
        self.wallpaper = wallpaper
        paper.original = false
        if !isRunning { watch() }
        isRunning = true
        rebuild()
        blockedChanged()
        print("[Paper] \(paper.name) on \(windows.count) screen(s)\(wallpaper ? ", wallpaper" : "")")
    }

    /// The menu header and the settings footer show whether Paper is paused or the filter is taken.
    private func blockedChanged() { NotificationCenter.default.post(name: .paperStatusChanged, object: nil) }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        lastProfile = -1; lastShow = false
        filterWork?.cancel()
        DisplayFilterHelper.restoreFilter()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
        suspended = []; targetMissing = false
        paper.original = false
        blockedChanged()
        print("[Paper] off")
    }

    /// Settings, menu, front app or wake: the surface follows, the filter after a short pause
    /// unless Paper just paused or resumed.
    func refresh() {
        guard isRunning else { return }
        let show = isDrawing
        for w in windows {
            (w.contentView as? PaperSurface)?.set(paper.profile, paper.current)
            if show { w.orderFrontRegardless() } else { w.orderOut(nil) }
        }
        // Pausing, resuming and a new profile at once; a slider after a short rest.
        applyFilter(now: show != lastShow || paper.profile != lastProfile)
        if show != lastShow || paper.profile != lastProfile { blockedChanged() }
        lastProfile = paper.profile; lastShow = show
    }

    private func applyFilter(now: Bool) {
        filterWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            let d = self.isDrawing && !self.wallpaper ? Double(self.paper.desaturation) / 100 : 0
            let held = DisplayFilterHelper.isActive
            if d > 0 { Self.announceScopeOnce() }
            if d > 0 { DisplayFilterHelper.enableGrayscale(strength: d) } else { DisplayFilterHelper.restoreFilter() }
            if held != DisplayFilterHelper.isActive { self.blockedChanged() }
        }
        filterWork = work
        if now { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work) }
    }

    /// Before the first global effect, by whichever way it comes (switch, menu, slider, launch):
    /// the desaturation is macOS's filter and reaches every display and app.
    static func announceScopeOnce(store: UserDefaults = .standard) {
        guard !store.bool(forKey: "paperScopeShown") else { return }
        store.set(true, forKey: "paperScopeShown")
        let alert = NSAlert()
        alert.messageText = L("Desaturation applies to all displays")
        alert.informativeText = L("Paper's desaturation uses the macOS color filter, so it reaches every display and every app. The paper texture and tone need no permission. Set Desaturation to 0 to keep your colors.")
        alert.runModal()
    }

    private func rebuild() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        // By the stored UUID: AppSettings reads an unplugged pinned display as "all displays".
        let uuid = AppSettings.shared.targetDisplayUUID
        let screens = uuid.isEmpty ? NSScreen.screens : NSScreen.screen(withUUID: uuid).map { [$0] } ?? []
        let missing = !uuid.isEmpty && screens.isEmpty   // never moved to displays nobody chose
        if missing != targetMissing { targetMissing = missing; print("[Paper] chosen display \(missing ? "missing: paused" : "back")") }
        for screen in screens {
            let win = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            win.setFrame(screen.frame, display: false)   // global coordinates, as CRTLiteOverlay does
            win.isReleasedWhenClosed = false
            // Whole screen: above everything, like the Lite overlays. Wallpaper: where the
            // wallpaper shader draws, behind the windows.
            win.level = NSWindow.Level(rawValue: wallpaper ? Int(CGWindowLevelForKey(.normalWindow)) - 2 : 28)
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.ignoresMouseEvents = true
            win.setAccessibilityElement(false)
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            win.contentView = PaperSurface(frame: NSRect(origin: .zero, size: screen.frame.size))
            windows.append(win)
        }
        refresh()
    }

    private func watch() {
        let ws = NSWorkspace.shared.notificationCenter, nc = NotificationCenter.default, dist = DistributedNotificationCenter.default()
        func on(_ c: NotificationCenter, _ name: Notification.Name, _ f: @escaping () -> Void) {
            observers.append((c, c.addObserver(forName: name, object: nil, queue: .main) { _ in f() }))
        }
        on(nc, .paperStateChanged) { [weak self] in self?.refresh() }
        on(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] in self?.refresh() }
        on(nc, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.rebuild() }
        let pairs: [(NotificationCenter, Notification.Name, Notification.Name, String)] = [
            (ws, NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep"),
            (ws, NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "screens"),
            (ws, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session"),
            (dist, .init("com.apple.screenIsLocked"), .init("com.apple.screenIsUnlocked"), "lock"),
        ]
        for (c, begin, end, why) in pairs {
            on(c, begin) { [weak self] in self?.suspend(why, true) }
            on(c, end) { [weak self] in self?.suspend(why, false) }
        }
    }
}

extension PaperOverlay {
    /// One system reason begins or ends; Paper draws again only once none is left.
    func suspend(_ why: String, _ on: Bool) {
        if on { suspended.insert(why) } else { suspended.remove(why) }
        refresh()
    }
}

extension Notification.Name {
    /// Any change of Paper's settings.
    static let paperStateChanged = Notification.Name("RetroMacPaperStateChanged")
    /// Paper's effective state: paused, resumed, the filter taken or given back.
    static let paperStatusChanged = Notification.Name("RetroMacPaperStatusChanged")
}

/// The texture and tone, as in the 72b prototype (Source/Paper.swift): a still fibre grain,
/// 768 px square, made once per profile when first needed.
enum PaperTexture {
    static let size = 768
    private static var tiles: [Int: CGImage] = [:]

    static func tile(_ k: Int) -> CGImage {
        if let t = tiles[k] { return t }
        let t = make(k)
        tiles[k] = t
        return t
    }

    private static func make(_ k: Int) -> CGImage {
        var r: UInt64 = 394815761
        func n() -> Double { r = r &* 6364136223846793005 &+ 1; return Double(r >> 40) / 16777216 - 0.5 }
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        let p = ctx.data!.assumingMemoryBound(to: UInt32.self)
        let step = [3, 6, 3, 4, 4][k], cols = size / step
        let mid = (0..<(cols * size / 2)).map { _ in n() }
        for y in 0..<size {
            let base = (y / 2) * cols, next = ((y / 2 + 1) % (size / 2)) * cols
            for x in 0..<size {
                let i = x / step, j = (i + 1) % cols, fx = Double(x % step) / Double(step)
                let t = mid[base + i] * (1 - fx) + mid[base + j] * fx
                let u = mid[next + i] * (1 - fx) + mid[next + j] * fx
                let fiber = y % 2 == 0 ? t : (t + u) * 0.5
                let value = 31 + (k == 1 ? 27 : 35) * n() + (k == 1 ? 39 : 29) * fiber
                let a = UInt32(min(72, max(0, value.rounded())))
                let phase = (x + 2 * y) % 3
                let shift: UInt32 = k == 2 ? min(a, 8) : 0   // Kaleido's colour screen
                let rr: UInt32 = phase == 0 ? shift : 0, gg: UInt32 = phase == 1 ? shift : 0, bb: UInt32 = phase == 2 ? shift : 0
                p[y * size + x] = (a << 24) | (rr << 16) | (gg << 8) | bb
            }
        }
        return ctx.makeImage()!
    }

    /// The tone over the page: warmth below 50 is cooler, above warmer; its strength is the paper tone.
    static func tone(_ v: [Int]) -> (r: Double, g: Double, b: Double, a: Double) {
        let w = Double(v[1] - 50) / 50, warm = max(0, w), cool = max(0, -w)
        return (0.12 + 0.52 * warm, 0.12 + 0.25 * warm + 0.19 * cool, 0.12 + 0.65 * cool - 0.12 * warm, Double(v[0]) / 100 * 0.135)
    }

    static func paint(_ c: CGContext, _ box: CGRect, scale: CGFloat, profile: Int, values v: [Int]) {
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to: box)
        c.clear(box)
        let t = tone(v)
        c.setFillColor(CGColor(srgbRed: t.r, green: t.g, blue: t.b, alpha: t.a))
        c.fill(box)
        guard v[2] > 0 else { return }
        c.interpolationQuality = .none
        c.setAlpha(Double(v[2]) / 100)
        let side = CGFloat(size) / scale   // one texture pixel per screen pixel
        c.draw(tile(profile), in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
    }
}

final class PaperSurface: NSView {
    private var profile = 4, values = PaperLook.factory[4]
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        PaperTexture.paint(c, bounds, scale: window?.backingScaleFactor ?? 2, profile: profile, values: values)
    }
    func set(_ p: Int, _ v: [Int]) {
        guard p != profile || v != values else { return }
        profile = p; values = v; needsDisplay = true
    }
}
