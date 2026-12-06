import AppKit

/// NeXTSTEP miniwindows: a miniaturized window became a 64×64 tile of its own on the workspace,
/// the app's icon under a black strip with the window's title, and a double-click put the window
/// back. Under the NeXT theme RetroMac lays one out for every minimised window, along the bottom of
/// the screen from the Dock leftwards (the app icons cascade in from the left). The window itself
/// still goes where macOS minimises it to.
final class NextMiniwindowsController {
    static let shared = NextMiniwindowsController()
    private var panels: [NextMiniwindowPanel] = []
    private var shown: [String] = []
    private var token: NSObjectProtocol?
    /// RetroMac's own NeXT windows put away by their miniaturize button (the File Viewer).
    private var own: [(id: String, title: String, icon: NSImage?, restore: () -> Void)] = []
    private init() {}

    var tileFrames: [NSRect] { panels.map(\.frame) }

    func addOwn(id: String, title: String, icon: NSImage?, restore: @escaping () -> Void) {
        own.removeAll { $0.id == id }
        own.append((id, title, icon, restore))
        rebuild()
    }
    func removeOwn(id: String) { own.removeAll { $0.id == id }; rebuild() }

    func update() {
        guard ThemeManager.shared.activeTheme?.config.isNextStep == true else { return hide() }
        if token == nil {
            token = NotificationCenter.default.addObserver(forName: .minimizedWindowsChanged, object: nil,
                                                           queue: .main) { [weak self] _ in self?.rebuild() }
        }
        rebuild()
    }

    func hide() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
        shown = []
        own = []
    }

    private func rebuild() {
        let minimized = MinimizedWindowTracker.shared.entries.filter { !$0.isAppLevel }
        // The tracker also reports focus changes: only a different set of miniwindows lays out anew.
        var tiles = minimized.map { entry in
            (id: "\(CFHash(entry.window))|\(entry.title)", title: entry.title,
             icon: Optional(ThemeManager.shared.icon(for: entry.bundleID, size: 64)), restore: { MinimizedWindowTracker.shared.activate(entry) })
        }
        tiles += own
        let ids = tiles.map(\.id)
        guard ids != shown else { return }
        shown = ids
        panels.forEach { $0.orderOut(nil) }
        panels = []
        guard let f = NSScreen.main.map(NextDockView.workspace(of:)) else { return }
        // From the Dock leftwards along the bottom, round the app icons, a row up when it is full.
        let cells = NextWorkspaceGrid.freeCells(count: tiles.count, in: NextWorkspaceGrid.area(f), fromRight: true,
                                                taken: NextRunningAppsController.shared.tileFrames)
        for (tile, origin) in zip(tiles, cells) {
            let panel = NextMiniwindowPanel(title: tile.title, icon: tile.icon, origin: origin, restore: tile.restore)
            panel.orderFront(nil)
            panels.append(panel)
        }
    }
}

/// The workspace's free places for 64-point tiles, shared by the app icons (from the left) and the
/// miniwindows (from the Dock leftwards), so neither lands on the other.
enum NextWorkspaceGrid {
    static let pitch = NextAppIconPanel.gridPitch

    /// The screen left of the Dock column, level with the Dock's tiles: from the Recycler's bottom
    /// edge to the Workspace tile's top.
    static func area(_ visible: NSRect) -> NSRect {
        NSRect(x: visible.minX, y: visible.minY + 4, width: visible.width - NextDockView.width, height: visible.height - 8)
    }

    /// The grid's columns, right to left, and rows, bottom up. They meet both ends: the last
    /// column 2 points beside the Dock's tiles and the first at the screen's left edge, the bottom
    /// row level with the Recycler and the top one with the Workspace tile, so the step between
    /// them is the 66-point pitch stretched by what the screen leaves over.
    static func columns(_ area: NSRect) -> [CGFloat] { spread(from: area.maxX - 64, to: area.minX) }
    static func rows(_ area: NSRect) -> [CGFloat] { spread(from: area.minY, to: area.maxY - 64) }
    private static func spread(from a: CGFloat, to b: CGFloat) -> [CGFloat] {
        let n = max(1, Int(abs(b - a) / pitch))
        return (0...n).map { (a + (b - a) * CGFloat($0) / CGFloat(n)).rounded() }
    }

    /// The grid place nearest `o`, for a tile let go there.
    static func snap(_ o: NSPoint, in area: NSRect) -> NSPoint {
        let x = columns(area).min { abs($0 - o.x) < abs($1 - o.x) } ?? o.x
        let y = rows(area).min { abs($0 - o.y) < abs($1 - o.y) } ?? o.y
        return NSPoint(x: x, y: y)
    }

    /// `count` free cells: along the bottom row from the left (or the right), then the row above.
    static func freeCells(count: Int, in area: NSRect, fromRight: Bool, taken: [NSRect]) -> [NSPoint] {
        let cols = fromRight ? columns(area) : columns(area).reversed()
        var out: [NSPoint] = [], used = taken
        for y in rows(area) {
            for x in cols where out.count < count {
                let o = NSPoint(x: x, y: y)
                let r = NSRect(origin: o, size: NSSize(width: 64, height: 64))
                guard !used.contains(where: { $0.intersects(r) }) else { continue }
                out.append(o); used.append(r)
            }
        }
        return out
    }

    /// A saved place, kept while it is on some screen; one left on a monitor that is gone comes
    /// back to the nearest place on `area`.
    static func visible(_ o: NSPoint, in area: NSRect, screens: [NSRect]) -> NSPoint {
        let r = NSRect(origin: o, size: NSSize(width: 64, height: 64))
        if screens.contains(where: { $0.contains(r) }) { return o }
        return NSPoint(x: min(max(o.x, area.minX), area.maxX - 64), y: min(max(o.y, area.minY), area.maxY - 64))
    }
}

/// One miniwindow: double-click to put the window back.
final class NextMiniwindowPanel: NSPanel {
    private let onRestore: () -> Void

    init(title: String, icon: NSImage?, origin: NSPoint, restore: @escaping () -> Void) {
        self.onRestore = restore
        super.init(contentRect: NSRect(x: origin.x, y: origin.y, width: 64, height: 64),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: 5)   // the NeXT icon tier, with the app icons and the Dock
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        let view = NextMiniwindowView(title: title, icon: icon)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel("\(title), miniaturized")
        view.onPress = { [weak self] in self?.restore() }
        contentView = view
        self.title = title
    }

    override var canBecomeKey: Bool { false }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount >= 2 { restore() }
    }

    private func restore() { onRestore() }
}

final class NextMiniwindowView: NSView {
    var onPress: (() -> Void)?
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }
    private let title: String
    private let icon: NSImage?

    init(title: String, icon: NSImage?) {
        self.title = title; self.icon = icon
        super.init(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.dockTile(bounds, flipped: false, in: ctx)
        // The black title strip along the top, the title small and white in it.
        let strip = NSRect(x: 2, y: bounds.height - 14, width: bounds.width - 4, height: 12)
        NeXTChrome.black.setFill()
        ctx.fill(strip)
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        p.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: strip.insetBy(dx: 2, dy: 0).offsetBy(dx: 0, dy: -1),
                                 withAttributes: [.font: NeXTChrome.titleFont(9), .foregroundColor: NeXTChrome.white,
                                                  .paragraphStyle: p])
        icon?.draw(in: NSRect(x: 14, y: 6, width: 36, height: 36), from: .zero, operation: .sourceOver, fraction: 1)
    }
}
