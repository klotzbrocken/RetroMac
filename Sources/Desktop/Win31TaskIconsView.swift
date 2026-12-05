import AppKit

/// Windows 3.1's minimized programs (Lastenheft 35): one icon on the desktop for each program
/// with at least one minimized window (a hidden program, without Accessibility), gone again
/// once its last minimized window is restored. A click selects an icon, a double-click
/// restores the program's windows and brings it forward; an icon can be dragged anywhere and
/// stays there (per app, across launches). A double-click on the free desktop opens the Task
/// List, as in Windows 3.1.
///
/// The view covers the whole desktop: the Program Manager's panel takes every click on it, so
/// the free desktop's double-click lands here.
final class Win31TaskIconsView: NSView {
    private var apps: [NSRunningApplication] = []
    private let cellW: CGFloat = 110
    private let cellH: CGFloat = 68
    private static let positionsKey = "win31TaskIconPositions"
    /// Where the user put each app's icon, by bundle id, in this view's coordinates.
    private var positions: [String: [CGFloat]] =
        UserDefaults.standard.dictionary(forKey: Win31TaskIconsView.positionsKey) as? [String: [CGFloat]] ?? [:]
    private var dragIndex: Int?
    private var dragOffset = NSPoint.zero
    private var didDrag = false
    private var selectedID: String?
    /// Slots at the start of the bottom row kept free, for the minimized Program Manager.
    var reservedSlots = 0 { didSet { if reservedSlots != oldValue { needsDisplay = true } } }
    var onDesktopDoubleClick: (() -> Void)?

    override var isFlipped: Bool { false }   // bottom-up: icon on top, label at the bottom

    /// Deliver the click even when RetroMac isn't the frontmost app (clicking a task icon
    /// from another app would otherwise just activate the panel and swallow the first click).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Win 3.1 glyph for a running app: the mapped theme icon if the theme has one, else the
    /// theme's default program icon (never the real macOS app icon, which breaks the look).
    private static func win31Icon(for bundleID: String, size: CGFloat) -> NSImage? {
        let theme = ThemeManager.shared.activeTheme
        if ThemeManager.shared.hasThemedIcon(for: bundleID) {
            return ThemeManager.shared.icon(for: bundleID, size: size)
        }
        let dir = theme?.iconsDirectory
        for name in ["group.png", "progman.png", "groupicon.png"] {
            if let url = dir?.appendingPathComponent(name), let img = NSImage(contentsOf: url) {
                img.size = NSSize(width: size, height: size); return img
            }
        }
        return nil
    }

    /// The programs with a minimized window, in the order their first one was minimized.
    static func minimizedApps(entries: [MinimizedWindowTracker.Entry] = MinimizedWindowTracker.shared.entries,
                              running: [NSRunningApplication] = NSWorkspace.shared.runningApplications) -> [NSRunningApplication] {
        var seen = Set<String>()
        return entries.compactMap { e in
            guard seen.insert(e.bundleID).inserted else { return nil }
            return running.first { $0.processIdentifier == e.pid && !$0.isTerminated }
        }
    }

    /// Rebuild from the tracker's minimized windows (RetroMac and screenshot filtering are
    /// already applied there).
    func reload() {
        apps = Self.minimizedApps()
        if let s = selectedID, !apps.contains(where: { $0.bundleIdentifier == s }) { selectedID = nil }
        needsDisplay = true
    }

    /// Arrange Icons: back into the row along the bottom.
    func arrange() {
        positions.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.positionsKey)
        needsDisplay = true
    }

    /// Each app's cell: where it was put, else the next free slot of the row along the bottom.
    private func cells() -> [NSRect] {
        var slot = reservedSlots
        return apps.map { app in
            if let p = positions[app.bundleIdentifier ?? ""], p.count == 2 {
                return NSRect(x: min(max(0, p[0]), bounds.width - cellW), y: min(max(0, p[1]), bounds.height - cellH),
                              width: cellW, height: cellH)
            }
            defer { slot += 1 }
            return NSRect(x: 11 + CGFloat(slot) * cellW, y: 12, width: cellW, height: cellH)
        }
    }

    private func index(at p: NSPoint) -> Int? {
        let c = cells()
        // Topmost first: the one drawn last wins where two overlap.
        return c.indices.reversed().first { c[$0].contains(p) && c[$0].maxX <= bounds.width }
    }

    override func draw(_ dirtyRect: NSRect) {
        let iconSize = ProgramItemView.iconSize
        NSGraphicsContext.current?.imageInterpolation = .none
        for (app, cell) in zip(apps, cells()) {
            if cell.maxX > bounds.width { continue }   // a row longer than the screen is clipped

            let iconRect = NSRect(x: cell.midX - iconSize / 2, y: cell.maxY - iconSize - 2,
                                  width: iconSize, height: iconSize)
            Self.win31Icon(for: app.bundleIdentifier ?? "", size: iconSize)?
                .draw(in: iconRect, from: .zero, operation: .sourceOver,
                      fraction: 1.0, respectFlipped: true, hints: nil)

            let name = app.localizedName ?? app.bundleIdentifier ?? "App"
            let labelRect = NSRect(x: cell.minX + 2, y: cell.minY + 2, width: cellW - 4, height: 17)
            // The selected icon gets the navy selection box (white text); others white on teal.
            if app.bundleIdentifier == selectedID {
                let attr = NSAttributedString(string: name, attributes: [.font: Win31Chrome.font(size: 13, bold: false)])
                let tw = min(attr.size().width + 6, cellW)
                Win31Chrome.selection.setFill()
                NSRect(x: cell.midX - tw / 2, y: labelRect.minY, width: tw, height: labelRect.height).integral.fill()
            }
            // Black on the desktop as in the template; white on the navy selection.
            let selected = app.bundleIdentifier == selectedID
            Win31Chrome.drawText(name, in: labelRect, size: 13, color: selected ? .white : .black, centered: true, bold: false)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let i = index(at: p) else {
            selectedID = nil; needsDisplay = true
            if event.clickCount == 2 { onDesktopDoubleClick?() }
            return
        }
        selectedID = apps[i].bundleIdentifier
        needsDisplay = true
        if event.clickCount >= 2 { dragIndex = nil; bringToFront(apps[i]); return }
        let cell = cells()[i]
        dragIndex = i
        dragOffset = NSPoint(x: p.x - cell.minX, y: p.y - cell.minY)
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let i = dragIndex, let id = apps[i].bundleIdentifier else { return }
        let p = convert(event.locationInWindow, from: nil)
        didDrag = true
        positions[id] = [p.x - dragOffset.x, p.y - dragOffset.y]
        needsDisplay = true
    }

    /// A drag only moves the icon; it is kept where it was let go.
    override func mouseUp(with event: NSEvent) {
        defer { dragIndex = nil }
        if dragIndex != nil, didDrag { UserDefaults.standard.set(positions, forKey: Self.positionsKey) }
    }

    /// A plain `activate` is ignored for a background app since macOS 14, so this takes the
    /// Dock's path: restore minimized windows, then raise the front window via the window server.
    private func bringToFront(_ app: NSRunningApplication) {
        guard let bid = app.bundleIdentifier else { app.unhide(); app.activate(options: [.activateAllWindows]); return }
        Win31TaskList.restore(bundleID: bid)
    }

    /// VoiceOver gets each drawn icon as a button named after its app; pressing it brings the
    /// app to the front, as a click does.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = zip(apps, cells()).filter { $0.1.maxX <= bounds.width }.map { app, cell in
            AccessibleHotspot.make(in: self, label: app.localizedName ?? app.bundleIdentifier ?? "App",
                              rect: cell) { [weak self] in self?.bringToFront(app) }
        }
        return axParts
    }

    /// The whole desktop below the Program Manager: icons and the free desktop's double-click.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }
}
