import AppKit
import Combine
import UniformTypeIdentifiers

/// Manages a transparent overlay window that displays theme-defined desktop icons
/// (Trash, app shortcuts, folders) arranged in a classic grid on the desktop.
final class DesktopIconsController {

    static let shared = DesktopIconsController()

    private var window: NSPanel?
    private var otherDisplays: [NSPanel] = []
    private var iconViews: [DesktopIconView] = []
    private var isVisible = false
    private var floppyObserver: NSObjectProtocol?
    private var trashObserver: Any?
    /// Mount, unmount and rename: the volumes on the desktop follow the disks there are.
    private var volumeObservers: [NSObjectProtocol] = []
    private var screenObserver: Any?
    private var trashPollTimer: Timer?
    private var custom = DesktopStore.ThemeCustom()
    /// Storage key for everything this controller persists per theme (desktop layout via
    /// `DesktopStore`, wallpaper overrides). This is the theme's stable id, not its display name,
    /// so renaming a theme keeps its desktop arrangement — see `DockThemeConfig.settingsKey`.
    private var themeName: String { ThemeManager.shared.activeTheme?.config.settingsKey ?? "?" }

    /// The icon grid of a theme at a desktop scale: "Complete the look" lays out its small
    /// desktop with the same one, for a theme that is not on.
    struct Grid {
        let iconSize: CGFloat, cellWidth: CGFloat, cellHeight: CGFloat
        /// Windows stacks its desktop icons down the left edge, the Mac down the right.
        let fromLeft: Bool

        init(_ cfg: DockThemeConfig?, scale: CGFloat) {
            // An explicit per-theme desktop size wins (e.g. Win98's 40); otherwise desktop
            // icons match the theme's DOCK icon size so they're identical. Either way the
            // icon-size slider (dockIconScale) applies — the old fixed 64/48 ignored it.
            if let s = cfg?.desktopIconSize, s > 8 { iconSize = s * scale }
            else if let dockSize = cfg?.dock.iconSize, dockSize > 8 { iconSize = dockSize * scale }
            else { iconSize = ((NSScreen.main?.backingScaleFactor ?? 2) >= 2 ? 64 : 48) * scale }
            let steps = cfg?.dock.taskbarProfile == "classic" ? scale : 1   // 95 to 2000: the whole cell grows
            // Breathing room between columns (fits longer labels like "My Computer")
            cellWidth = (cfg?.desktopCellWidth.map { $0 - (cfg?.desktopIconSize ?? 32) } ?? 46) * steps + iconSize
            cellHeight = cfg?.desktopCellHeight.map { $0 * steps } ?? (iconSize + 66)   // … and between rows (2-line labels + a comfortable gap)
            fromLeft = cfg?.desktopIconsSide == "left"
        }
    }
    private var grid: Grid { Grid(ThemeManager.shared.activeTheme?.config, scale: CGFloat(AppSettings.shared.effectiveDesktopIconScale)) }
    private var iconSize: CGFloat { grid.iconSize }
    private var cellWidth: CGFloat { grid.cellWidth }
    private var iconsFromLeft: Bool { grid.fromLeft }
    private var cellHeight: CGFloat { grid.cellHeight }
    private static let marginX: CGFloat = 16, marginY: CGFloat = 8
    private var marginX: CGFloat { Self.marginX }
    private var marginY: CGFloat { Self.marginY }
    private var scaleObserver: AnyCancellable?

    private init() {
        // Desktop icons rebuild live when either the dock slider (while linked), the
        // independent desktop slider, or the link toggle changes.
        let s = AppSettings.shared
        scaleObserver = Publishers.MergeMany(
            s.$dockIconScale.map { _ in () }.eraseToAnyPublisher(),
            s.$desktopIconScale.map { _ in () }.eraseToAnyPublisher(),
            s.$desktopIconScaleLinked.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst()
        .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
        .sink { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            self.update()
        }
    }

    // MARK: - Public API

    /// Show desktop icons for the active theme (call on theme change).
    /// The icon layer's window id, for the desktop-scope capture that has to include it and
    /// nothing else.
    var captureWindowID: CGWindowID? {
        guard let window, window.isVisible else { return nil }
        return CGWindowID(window.windowNumber)
    }

    func update() {
        // Dock-only changes nothing but the dock — no themed desktop icons.
        // Nor does the Finder's own desktop share the screen with them.
        if AppSettings.shared.dockOnly || AppSettings.shared.activeDesktopSource == .finder { hide(); return }
        let entries = Self.entries(for: ThemeManager.shared.activeTheme)
        if floppyObserver == nil {
            floppyObserver = NotificationCenter.default.addObserver(forName: FloppyDrive.changed, object: nil, queue: .main) { [weak self] _ in
                if FloppyDrive.isMacDesktop { self?.update() }
            }
        }
        // A theme without icons of its own (NeXT) still shows the shortcuts the user put there.
        let config = ThemeManager.shared.activeTheme?.config
        guard Self.isBareMac(config) || Self.hasIcons(entries: entries, saved: DesktopStore.load(theme: themeName), config: config) else {
            hide()
            return
        }
        show(entries: entries)
    }

    /// Everything `theme` puts on its desktop by itself: its icons, the disks, its Read Me.
    static func entries(for theme: ThemeBundle?) -> [DockThemeConfig.DesktopIconEntry] {
        var entries = theme?.config.desktopIcons ?? []
        // "{user}": the account's short name, as Rhapsody labelled the home folder.
        for i in entries.indices where entries[i].name == "{user}" { entries[i].name = NSUserName() }
        // Johnny Castaway, once installed from RetroHub, on the desktops of the Windows he ran on.
        if !entries.isEmpty, var e = JohnnyCastaway.desktopEntry(themeID: theme?.config.id) {
            e.gridX = 0
            e.gridY = (entries.compactMap { ($0.gridX ?? 0) == 0 ? ($0.gridY ?? 0) : nil }.max() ?? -1) + 1
            entries.append(e)
        }
        // Desktop Games, once installed from RetroHub, as stress.exe on the Windows 9x and XP desktops.
        if !entries.isEmpty, var e = AppCatalog.stressExeEntry(themeID: theme?.config.id) {
            e.gridX = 0
            e.gridY = (entries.compactMap { ($0.gridX ?? 0) == 0 ? ($0.gridY ?? 0) : nil }.max() ?? -1) + 1
            entries.append(e)
        }
        // Add a "Read Me" shortcut that opens the theme's About readme, for any theme that both
        // ships a readme.html AND shows a themed desktop (skips NeXT, whose desktop has no icons).
        // Not on Rhapsody's: DR2's desktop had none (its Read Me is Help › Rhapsody Help).
        // Nor where the theme has its own (OS/2's Assistance Center).
        // Nor on the Gaming PC, whose desktop is its owner's.
        let rhapsody = theme?.config.id == "com.retromac.apple.rhapsody-dr2"
        if !entries.isEmpty, !rhapsody, !entries.contains(where: { $0.type == "readme" }), let theme, !theme.config.hasWindowsDesktop, theme.rootResource("readme.html") != nil {
            let col0Rows = entries.compactMap { ($0.gridX ?? 0) == 0 ? ($0.gridY ?? 0) : nil }
            var e = DockThemeConfig.DesktopIconEntry(name: "Read Me", icon: readmeIconName(for: theme), type: "readme")
            e.gridX = 0
            e.gridY = (col0Rows.max() ?? -1) + 1
            entries.append(e)
        }
        // A theme that asks for them (`type: "volumes"`) gets one icon per mounted volume
        // under the hard disk, the way the Finder's desktop showed them.
        if let i = entries.firstIndex(where: { $0.type == "volumes" }) {
            let template = entries.remove(at: i)
            let first = template.gridY ?? 1
            let column = template.gridX ?? 0
            let volumes = mountedVolumes()
            // The volumes take their rows; everything that stood below them in the same column
            // closes up right under the last one, so no name lands on another and no gap is
            // left behind. Rows counted from the bottom (negative) stay where they are.
            let following = entries.indices
                .filter { (entries[$0].gridX ?? 0) == column && (entries[$0].gridY ?? 0) > first && entries[$0].anchor == nil }
                .sorted { (entries[$0].gridY ?? 0) < (entries[$1].gridY ?? 0) }
            for (n, j) in following.enumerated() { entries[j].gridY = first + volumes.count + n }
            for (n, vol) in volumes.enumerated() {
                // Rhapsody shows its CD's own picture only while a disc is in the drive (Lastenheft 18).
                let optical = ["cd9660", "udf", "cddafs"].contains((try? vol.resourceValues(forKeys: [.volumeTypeNameKey]))?.volumeTypeName?.lowercased() ?? "")
                var e = DockThemeConfig.DesktopIconEntry(name: vol.lastPathComponent, icon: rhapsody && optical ? "dr2-disc.png" : template.icon, type: "folder")
                e.path = vol.path
                e.gridX = column
                e.gridY = first + n
                entries.insert(e, at: i + n)
            }
        }
        // The disk in the drive, right under the hard disk, on the Macs that had the SuperDrive.
        if FloppyDrive.isMacDesktop, let disk = FloppyDrive.shared.inserted, let hd = entries.firstIndex(where: { $0.path == "/" }) {
            let column = entries[hd].gridX ?? 0, row = (entries[hd].gridY ?? 0) + 1
            for j in entries.indices where (entries[j].gridX ?? 0) == column && (entries[j].gridY ?? 0) >= row && entries[j].anchor == nil {
                entries[j].gridY = (entries[j].gridY ?? 0) + 1
            }
            var e = DockThemeConfig.DesktopIconEntry(name: disk.label, icon: "floppy.png", type: "floppy")
            e.path = disk.files.path; e.gridX = column; e.gridY = row
            entries.insert(e, at: hd + 1)
        }
        return entries
    }

    /// Mavericks' desktop is empty, yet it has a menu: with the Finder's icons hidden nobody else
    /// takes a right-click there, on any display.
    static func isBareMac(_ config: DockThemeConfig?) -> Bool { config?.family?.id == "apple" && (config?.desktopIcons ?? []).isEmpty }

    static func hasIcons(entries: [DockThemeConfig.DesktopIconEntry], saved: DesktopStore.ThemeCustom, config: DockThemeConfig? = nil) -> Bool {
        !entries.isEmpty || saved.added.contains { !saved.removed.contains($0.name) } || !printer(saved, config: config).isEmpty
    }

    /// The Printer, where this layer shows it: GEM draws its own, and Windows 3.1 keeps it in
    /// Program Manager's RetroMac group (document 60).
    static func printer(_ saved: DesktopStore.ThemeCustom, config: DockThemeConfig?) -> [DockThemeConfig.DesktopIconEntry] {
        guard printerOn(saved, config: config), config?.chrome?.style != "gem", config?.programManager == nil else { return [] }
        return [printerEntry]
    }
    /// On until switched off, wherever the theme has a desktop of its own; a theme with an empty
    /// one (NeXT, CDE, IRIX) does not get the icon layer switched on by it unasked. Vista and 7
    /// start without it (Maik, 16 December 2026).
    static func printerOn(_ saved: DesktopStore.ThemeCustom, config: DockThemeConfig?) -> Bool {
        let era = config?.id.flatMap(WindowsAppearance.Era.init(rawValue:))
        return saved.printer ?? (era != .vista && era != .seven && (config?.chrome?.style == "gem" || config?.programManager != nil || !(config?.desktopIcons ?? []).isEmpty))
    }
    static let printerEntry = DockThemeConfig.DesktopIconEntry(name: "Printer", icon: "retro-printer.png", type: "retroprinter")

    /// The volumes on the desktop beside the startup disk: what the Finder showed — mounted,
    /// browsable, not the boot volume itself.
    static func mountedVolumes() -> [URL] {
        let keys: [URLResourceKey] = [.volumeIsRootFileSystemKey, .volumeIsBrowsableKey, .volumeIsInternalKey]
        let all = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return all.filter { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return (v?.volumeIsBrowsable ?? false) && !(v?.volumeIsRootFileSystem ?? false)
        }.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// A period-appropriate document icon for the "Read Me" shortcut: the first of these that the
    /// active theme actually ships (SimpleText/TextEdit on Mac, Notepad on Windows, …). Empty
    /// string falls back to a generic document glyph (Amiga/SGI ship no text-document icon).
    private static func readmeIconName(for theme: ThemeBundle) -> String {
        let candidates = ["simpletext.png", "textedit.png", "win7_notepad.png", "notepad98.png",
                          "notepadclassic.png", "project.png", "notepad.png", "write.png", "new-text.png",
                          "document.png", "documents.png", "notes.png", "file.png"]
        let dir = theme.url.appendingPathComponent("icons")
        for c in candidates where FileManager.default.fileExists(atPath: dir.appendingPathComponent(c).path) {
            return c
        }
        return ""
    }

    /// Remove desktop icons window.
    private func removeVolumeObservers() {
        volumeObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        volumeObservers.removeAll()
    }

    // MARK: - Iconified windows (AmigaOS 4.1)

    /// AmigaOS put an iconified window on the Workbench as an icon, not in the dock: under the
    /// amiga chrome each minimised window shows as an icon down the right edge, and a double-click
    /// opens it again. Needs the per-window list (Accessibility); without it the dock keeps the tiles.
    static var iconifiesToWorkbench: Bool {
        RetroFrameTheme.key() == "amiga" && AppSettings.shared.dockEnabled && !AppSettings.shared.dockOnly
            && AppSettings.shared.activeDesktopSource != .finder
            && !MinimizedWindowTracker.shared.isLimited
    }
    private var iconified: [(view: DesktopIconView, entry: MinimizedWindowTracker.Entry)] = []
    private var iconifiedSignature = ""
    private var iconifyObserver: NSObjectProtocol?

    private func syncIconified() {
        if iconifyObserver == nil {
            iconifyObserver = NotificationCenter.default.addObserver(forName: .minimizedWindowsChanged, object: nil, queue: .main) { [weak self] _ in
                self?.syncIconified()
            }
        }
        let entries = Self.iconifiesToWorkbench && window != nil ? MinimizedWindowTracker.shared.entries.filter { !$0.isAppLevel } : []
        let signature = entries.map { "\($0.pid)|\($0.title)" }.joined(separator: "\n")
        guard signature != iconifiedSignature else { return }
        iconifiedSignature = signature
        iconified.forEach { $0.view.removeFromSuperview() }
        iconified = []
        guard let content = window?.contentView else { return }
        let label = ThemeManager.shared.activeTheme?.config.desktopLabel
        for (i, e) in entries.enumerated() {
            var name = e.title
            if name.count > 24 { name = String(name.prefix(23)) + "\u{2026}" }
            let v = DesktopIconView(entry: DockThemeConfig.DesktopIconEntry(name: name, icon: "", type: "iconified"),
                                    image: ThemeManager.shared.icon(for: e.bundleID, size: iconSize), fullImage: nil,
                                    iconSize: iconSize, isPixelated: false, labelStyle: label)
            v.frame = iconifySlot(i)
            v.target = self
            v.action = #selector(iconifiedDoubleClicked(_:))
            v.toolTip = e.title
            content.addSubview(v)
            iconified.append((v, e))
        }
    }

    /// Where the `index`th iconified window's icon stands (content coordinates): down the right
    /// edge from the top, then the next column in.
    private func iconifySlot(_ index: Int) -> NSRect {
        guard let screen = window?.screen ?? NSScreen.main else { return .zero }
        let area = Self.iconArea(of: screen, bar: DockController.shared.barScreenFrame).offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let rows = max(1, Int((area.height - marginY * 2) / cellHeight))
        let col = index / rows, row = index % rows
        return NSRect(x: area.maxX - marginX - cellWidth * CGFloat(col + 1), y: area.maxY - marginY - cellHeight * CGFloat(row + 1),
                      width: cellWidth, height: cellHeight)
    }

    /// Where the next window iconified goes, on screen: the zoom flies there.
    func nextIconifyScreenRect() -> NSRect? {
        guard let window else { return nil }
        let r = iconifySlot(iconified.count)
        return NSRect(x: window.frame.minX + r.midX - iconSize / 2, y: window.frame.minY + r.maxY - iconSize - 4, width: iconSize, height: iconSize)
    }

    @objc private func iconifiedDoubleClicked(_ sender: DesktopIconView) {
        guard let e = iconified.first(where: { $0.view === sender })?.entry else { return }
        MinimizedWindowTracker.shared.activate(e)
    }

    func hide() {
        iconified.forEach { $0.view.removeFromSuperview() }
        iconified = []
        iconifiedSignature = ""
        removeVolumeObservers()
        if let obs = trashObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            trashObserver = nil
        }
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        trashPollTimer?.invalidate(); trashPollTimer = nil
        window?.orderOut(nil)
        window = nil
        otherDisplays.forEach { $0.orderOut(nil) }
        otherDisplays = []
        iconViews.removeAll()
        isVisible = false
    }

    // MARK: - Window Setup

    /// `origin` moved just far enough that a `size` cell lies inside `area`.
    static func onScreen(_ origin: NSPoint, size: NSSize, in area: NSRect) -> NSPoint {
        NSPoint(x: min(max(origin.x, area.minX), max(area.minX, area.maxX - size.width)),
                y: min(max(origin.y, area.minY), max(area.minY, area.maxY - size.height)))
    }

    /// Where desktop icons may stand. RetroMac's own dock or taskbar is not macOS's, so
    /// `visibleFrame` leaves it in; its window — magnification and name headroom included —
    /// would sit over any icon below its top and swallow the clicks. The Finder kept the icons
    /// above the Dock too.
    /// ponytail: a bar along the bottom only; side docks still overlap the outer column.
    static func iconArea(of screen: NSScreen, bar: NSRect?) -> NSRect {
        let bar = bar ?? WarpCenterController.shared.frame
        var area = WorkArea.visible(of: screen)
        if let top = AmigaScreenBarController.reservedFrame(on: screen) { area.size.height = top.minY - area.minY }
        if let bar, bar.width > bar.height, bar.minY <= area.minY + 1, bar.maxY > area.minY, bar.maxY < area.maxY {
            area.size.height = area.maxY - bar.maxY
            area.origin.y = bar.maxY
        }
        // The WarpCenter along the top, under the Mac's menu bar.
        if WarpCenterController.atTop, let top = WarpCenterController.shared.frame, screen.frame.contains(top), top.minY < area.maxY {
            area.size.height = top.minY - area.minY
        }
        return area
    }

    /// Aero Peek: the icons over the peek's picture of the desktop, then back behind the apps.
    func raiseForPeek(_ up: Bool) {
        guard let window else { return }
        window.level = NSWindow.Level(rawValue: up ? DockWindow.defaultLevel - 1 : Int(CGWindowLevelForKey(.normalWindow)) - 4)
        if up { window.orderFrontRegardless() }
    }

    private func makePanel(_ frame: NSRect) -> NSPanel {
        let panel = DesktopIconsPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Sit just BELOW normal app windows (behind every app) but NOT at the desktop /
        // desktop-icon level: at desktop level macOS Sonoma treats a click here as a
        // "click wallpaper to reveal desktop" gesture and slides all windows off-screen.
        // A sub-normal level keeps the icons behind apps while a click is consumed as a
        // normal window click, so the reveal gesture no longer fires.
        // The band under the application windows, bottom to top: this icon layer at -4, the
        // retro dock at -3, an open start menu at -2, and the desktop-scope overlay at -1
        // covering all of them with their shaded copy. Distinct levels rather than shared
        // ones, so the order never depends on which window was ordered front last.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 4)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.title = "Desktop"   // what VoiceOver calls it; nothing shows it
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = false

        let contentView = DesktopIconsContentView(frame: NSRect(origin: .zero, size: frame.size))
        contentView.wantsLayer = true
        contentView.controller = self
        panel.contentView = contentView
        return panel
    }

    private func show(entries: [DockThemeConfig.DesktopIconEntry]) {
        guard let screen = NSScreen.main else { return }
        let visibleFrame = Self.iconArea(of: screen, bar: DockController.shared.barScreenFrame)
        let screenFrame = screen.frame

        if window == nil {
            window = makePanel(screenFrame)
        }

        // The other displays' empty desktops take the menu too; icons and dropped apps stay on this one.
        otherDisplays.forEach { $0.orderOut(nil) }
        otherDisplays = Self.isBareMac(ThemeManager.shared.activeTheme?.config) ? NSScreen.screens.filter { $0 != screen }.map { s in
            let p = makePanel(s.frame)
            p.contentView?.unregisterDraggedTypes()
            p.setFrame(s.frame, display: false)
            p.orderFront(nil)
            return p
        } : []

        guard let contentView = window?.contentView else { return }
        window?.setFrame(screenFrame, display: true)
        contentView.frame = NSRect(origin: .zero, size: screenFrame.size)

        // Remove old icons
        iconViews.forEach { $0.removeFromSuperview() }
        iconViews.removeAll()

        let theme = ThemeManager.shared.activeTheme
        let isPixelated = theme?.config.isPixelated ?? false
        let iSize = iconSize

        // Apply user customizations (added shortcuts, removals, drag positions, icon overrides)
        custom = DesktopStore.load(theme: themeName)
        // When the theme's DEFAULT icon layout changes (new/renamed/re-gridded entries),
        // stale user-dragged positions would stack old and new icons on top of each
        // other — drop saved positions once and re-align to the fresh grid.
        let layoutHash = Self.layoutHash(entries)
        if custom.layoutHash != layoutHash {
            custom.positions.removeAll()
            custom.layoutHash = layoutHash
            DesktopStore.save(custom, theme: themeName)
        }
        let windowsDesktop = theme?.config.hasWindowsDesktop == true
        let area = visibleFrame.offsetBy(dx: -screenFrame.origin.x, dy: -screenFrame.origin.y)
        for (entry, frame) in Self.layout(entries, custom: custom, config: theme?.config, grid: grid, area: area) {
            var iconImage = Self.loadIconImage(for: entry, theme: theme, size: iSize)
            if let ov = custom.iconOverrides[entry.name], let o = NSImage(contentsOfFile: ov) { iconImage = o }
            // Windows marked a printer on the desktop as a shortcut too; the other systems did not.
            if Self.isShortcut(entry) || (entry.type == "retroprinter" && windowsDesktop) { iconImage = ShortcutArrow.on(iconImage) }
            let fullImage: NSImage? = (entry.type == "trash" && entry.iconFull != nil)
                ? loadIconImageByName(entry.iconFull!, theme: theme, size: iSize) : nil

            let view = DesktopIconView(entry: entry, image: iconImage, fullImage: fullImage,
                                       iconSize: iSize, isPixelated: isPixelated, labelStyle: ThemeManager.shared.activeTheme?.config.desktopLabel)
            // A theme that drew each icon's selected state too (AmigaOS's …Sel images) ships it
            // as "<icon>-sel.png"; the icon then changes instead of its name being highlighted.
            if custom.iconOverrides[entry.name] == nil, !entry.icon.isEmpty {
                view.selectedImage = loadIconImageByName((entry.icon as NSString).deletingPathExtension + "-sel.png", theme: theme, size: iSize)
            }
            view.windowsStyle = windowsDesktop
            view.coplandStyle = PlatinumBar.isCopland
            view.target = self
            view.action = #selector(iconDoubleClicked(_:))
            view.onMoved = { [weak self] v in self?.iconMoved(v) }
            view.onContextMenu = { [weak self] v, e in self?.showIconMenu(v, e) }

            view.frame = frame
            contentView.addSubview(view)
            iconViews.append(view)
        }

        iconifiedSignature = "\u{0}"   // lay them out again (screen or theme may have changed)
        syncIconified()
        // A theme with volumes on the desktop redraws them when a disk comes or goes.
        let showsVolumes = ThemeManager.shared.activeTheme?.config.desktopIcons?.contains { $0.type == "volumes" } == true
        if showsVolumes && volumeObservers.isEmpty {
            let nc = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
                volumeObservers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.update() })
            }
        } else if !showsVolumes {
            removeVolumeObservers()
        }

        // Observe trash changes + poll periodically (notification can be unreliable)
        if trashObserver == nil {
            trashObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.finder.trashdirectory.changed"),
                object: nil, queue: .main
            ) { [weak self] _ in
                // Finder says it changed: drop the shared answer so this really re-reads it.
                TrashState.invalidate()
                self?.updateTrashState()
            }
            // Slow on purpose — see the note on the dock's poll in DockView.startTrashMonitor.
            // The notification above is what makes the icon react; this is only the safety net.
            trashPollTimer?.invalidate()
            trashPollTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
                self?.updateTrashState()
            }
            updateTrashState()
        }
        // Re-frame + rebuild when the display configuration changes. On a headless Mac (e.g.
        // Mac mini with one external 1080p monitor) the screen's final frame is sometimes
        // reported a beat after launch/wake; without this the panel keeps a stale frame,
        // showing a transparent border around the desktop and icons that only paint after a
        // click forces a redraw.
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                guard let self = self, self.isVisible else { return }
                self.update()
            }
        }
        // Always refresh after a (re)build so a freshly created trash icon (e.g. after a
        // theme switch) immediately reflects full/empty instead of waiting for the next poll.
        updateTrashState()

        window?.orderFront(nil)
        window?.displayIfNeeded()   // paint immediately — don't wait for a desktop click
        isVisible = true
    }

    static func layoutHash(_ entries: [DockThemeConfig.DesktopIconEntry]) -> String {
        entries.map { "\($0.name):\($0.gridX ?? -1):\($0.gridY ?? -1)\($0.anchor ?? "")" }.joined(separator: "|")
    }

    /// Where every icon stands, in panel coordinates; `area` is the part of the screen they may use.
    static func layout(_ entries: [DockThemeConfig.DesktopIconEntry], custom: DesktopStore.ThemeCustom, config: DockThemeConfig?,
                       grid: Grid, area: NSRect) -> [(entry: DockThemeConfig.DesktopIconEntry, frame: NSRect)] {
        var effective = entries.filter { !custom.removed.contains($0.name) } + custom.added.filter { !custom.removed.contains($0.name) }
            + printer(custom, config: config)
        let rowsPerColumn = max(4, Int((area.height - marginY * 2) / grid.cellHeight))
        var cw = grid.cellWidth
        let ch = grid.cellHeight
        if config?.hasWindowsDesktop == true {
            let placed = effective.indices.filter { effective[$0].gridY != nil }
            let cells = flow(groups: placed.map { effective[$0].gridX ?? 0 }, rows: rowsPerColumn)
            for (i, c) in zip(placed, cells) { (effective[i].gridX, effective[i].gridY) = (c.col, c.row) }
            cw = flowWidth(cells, cell: cw, least: grid.iconSize + 46, screen: area.width)
        }

        // Where an icon with no grid position goes. `index` was the old answer, and it put the
        // sixteenth icon on row sixteen — below the bottom of any screen. Added shortcuts now
        // take the first cell nothing else claims, walking down column 0 and then across.
        // A row counted from the bottom (the Trash's -1) is the same cell as one counted from the
        // top: with four more disks the Printer took the last row and lay on the Trash.
        var taken = Set<[Int]>(), fromBottom = Set<[Int]>()
        for e in effective {
            guard let y = e.gridY else { continue }
            if e.anchor != "middle", y < 0 { fromBottom.insert([e.gridX ?? 0, rowsPerColumn + y]) }
            taken.insert([e.gridX ?? 0, e.anchor == "middle" ? 1000 + y : y < 0 ? rowsPerColumn + y : y])
        }
        func firstFreeCell() -> (Int, Int) {
            var col = 0
            while col < 12 {
                for row in 0..<rowsPerColumn where !taken.contains([col, row]) {
                    taken.insert([col, row])
                    return (col, row)
                }
                col += 1
            }
            return (0, 0)
        }

        /// The frame of grid cell (`col`, `row`) in the panel.
        func cellFrame(_ col: Int, _ row: Int, middle: Bool = false) -> NSRect {
            // A negative column counts from the other side (-1 its outermost): OS/2's Shredder
            // stood in the bottom right corner, its other objects down the left.
            let c = CGFloat(col < 0 ? -col - 1 : col)
            let x = grid.fromLeft != (col < 0) ? area.minX + marginX + (c * cw) : area.maxX - marginX - cw - (c * cw)
            // A negative row counts from the bottom edge instead of the top (-1 is the
            // bottom row): the Trash sat down there whatever the screen's size was.
            // "middle": row 0 starts a cell and a half above the middle, so three sit centred on it.
            let y = middle
                ? area.midY + ch * 1.5 - ch - (CGFloat(row) * ch)
                : row < 0
                ? area.minY + marginY + (CGFloat(-row - 1) * ch)
                : area.maxY - marginY - ch - (CGFloat(row) * ch)
            return NSRect(x: x, y: y, width: cw, height: ch)
        }
        var out: [(entry: DockThemeConfig.DesktopIconEntry, frame: NSRect)] = []
        for entry in effective {
            let middle = entry.anchor == "middle"
            var frame: NSRect
            if let pos = custom.positions[entry.name] {
                // A spot saved on a bigger screen can lie beyond this one's edge (an icon moved
                // on an external display, now on the laptop's): keep it on screen, as near as can be.
                frame = NSRect(origin: onScreen(NSPoint(x: pos[0], y: pos[1]), size: NSSize(width: cw, height: ch), in: area),
                               size: NSSize(width: cw, height: ch))
                // Pushed to the edge it can land on another icon (Tiger's Applications, saved on
                // a wider display, sat on Macintosh HD): then back to its own cell, or the next free one.
                func overlaps(_ f: NSRect) -> Bool { out.contains { $0.frame.insetBy(dx: 8, dy: 8).intersects(f) } }
                if overlaps(frame) {
                    if let y = entry.gridY, y < rowsPerColumn, !overlaps(cellFrame(entry.gridX ?? 0, y, middle: middle)) {
                        frame = cellFrame(entry.gridX ?? 0, y, middle: middle)
                    } else {
                        let free = firstFreeCell()
                        frame = cellFrame(free.0, free.1)
                    }
                }
            } else if let y = entry.gridY, middle || (y < rowsPerColumn && !fromBottom.contains([entry.gridX ?? 0, y])) {
                frame = cellFrame(entry.gridX ?? 0, y, middle: middle)
            } else {
                // Below the last row that fits this screen, on the Trash's, or without a place of its own: into the
                // first free cell, the way the Finder wrapped icons that did not fit.
                let free = firstFreeCell()
                frame = cellFrame(free.0, free.1, middle: middle)
            }
            out.append((entry, frame))
        }
        return out
    }

    // MARK: - Trash State

    private func updateTrashState() {
        TrashState.isEmpty { [weak self] empty in
            guard let self = self else { return }
            for view in self.iconViews where view.entry.type == "trash" {
                view.setTrashFull(!empty)
            }
        }
    }

    /// The selected icon's entry, for the Workbench's Icons menu.
    var selectedEntry: DockThemeConfig.DesktopIconEntry? { iconViews.first { $0.selected }?.entry }
    func openSelected() { if let e = selectedEntry { DesktopLauncher.launch(e) } }
    /// Snapshot: the selected icon keeps the place it stands in now; Unsnapshot gives it back
    /// to the theme's layout.
    func snapshotSelected() { if let v = iconViews.first(where: { $0.selected }) { iconMoved(v) } }
    func unsnapshotSelected() {
        guard let e = selectedEntry else { return }
        custom.positions.removeValue(forKey: e.name)
        persist(); update()
    }

    /// Deselect all desktop icons (called when clicking on empty area).
    func deselectAll() {
        for view in iconViews {
            view.deselect()
        }
    }

    // MARK: - Icon Loading

    static func loadIconImage(for entry: DockThemeConfig.DesktopIconEntry, theme: ThemeBundle?, size: CGFloat) -> NSImage {
        // The Zip drive of the Retro Crashes: RetroMac's own artwork, not the theme's, because
        // the same drive sits on every Windows desktop and `iconResource` is confined to the
        // theme's own icons directory.
        if entry.type == "zipdrive", !XPAqua.isOn,   // which has a drive of its own drawing
           let url = Bundle.main.resourceURL?.appendingPathComponent("Crashes/zipdrive.png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        // sheep.exe: prefer the ORIGINAL eSheep icon (fetched at runtime like the sprite —
        // never bundled); the theme's own sheep.png is the offline fallback.
        if entry.type == "sheep", let img = NSImage(contentsOf: DesktopPetController.sheepIconCacheURL) {
            return img
        }
        if entry.type == "johnnycastaway", let img = JohnnyCastaway.icon { return img }
        if let theme = theme, let iconURL = theme.iconResource(entry.icon) {
            if let img = XPAqua.icon(contentsOf: iconURL) {
                return img
            }
        }

        // Fallback for "app" type — use system icon
        if entry.type == "app", let bid = entry.bundleID {
            return ThemeManager.shared.icon(for: bid, size: size)
        }

        // Widget shortcut types (TV / Clock / CPU): a system glyph when the theme ships no art.
        let widgetGlyph: [String: String] = ["tvfolder": "tv", "clock": "clock", "cpumonitor": "cpu", "nyanochrome": "cat", "readme": "doc.text.fill"]
        if let sym = widgetGlyph[entry.type] {
            let cfg = NSImage.SymbolConfiguration(pointSize: size * 0.6, weight: .regular)
            if let img = NSImage(systemSymbolName: sym, accessibilityDescription: entry.name)?
                .withSymbolConfiguration(cfg) {
                return img
            }
        }

        // Native-game shortcut types (Setup Assistant): use the bundled per-game icon, else a
        // game-controller glyph.
        if ["doom", "doom2", "duke3d", "quake", "quake2", "warcraft2", "warcraft1", "heretic", "pacman"].contains(entry.type) {
            // Doom II rides on Doom's icon: the box art differs, the shell icon never did.
            let art = entry.type == "doom2" ? "doom" : entry.type
            if let url = Bundle.main.resourceURL?.appendingPathComponent("GameIcons/\(art).png"),
               let img = NSImage(contentsOf: url) {
                img.size = NSSize(width: size, height: size)
                return img
            }
            let cfg = NSImage.SymbolConfiguration(pointSize: size * 0.66, weight: .regular)
            if let img = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: entry.name)?
                .withSymbolConfiguration(cfg) {
                return img
            }
        }

        // Fallback for "trash" type
        if entry.type == "trash" {
            return NSImage(systemSymbolName: "trash", accessibilityDescription: "Trash")
                ?? NSImage(size: NSSize(width: size, height: size))
        }

        // Fallback for "folder" type — use the real icon for that path (e.g. "/" = Macintosh HD)
        if entry.type == "folder" {
            let path = NSString(string: entry.path ?? "/").expandingTildeInPath
            if FileManager.default.fileExists(atPath: path) {
                let icon = NSWorkspace.shared.icon(forFile: path)
                icon.size = NSSize(width: size, height: size)
                return icon
            }
            return NSWorkspace.shared.icon(forFileType: NSFileTypeForHFSTypeCode(OSType(kGenericFolderIcon)))
        }

        return NSImage(size: NSSize(width: size, height: size))
    }

    private func loadIconImageByName(_ name: String, theme: ThemeBundle?, size: CGFloat) -> NSImage? {
        guard let theme = theme, let iconURL = theme.iconResource(name) else { return nil }
        return XPAqua.icon(contentsOf: iconURL)
    }

    // MARK: - Actions

    @objc private func iconDoubleClicked(_ sender: DesktopIconView) {
        DesktopLauncher.launch(sender.entry)
    }

    // MARK: - Customization (drag, context menus, persistence)

    private func persist() { DesktopStore.save(custom, theme: themeName) }

    private func iconMoved(_ v: DesktopIconView) {
        // The disk dragged onto the Trash comes out of the drive, as the Finder ejected it.
        if v.entry.type == "floppy", let trash = iconViews.first(where: { $0.entry.type == "trash" }), trash.frame.intersects(v.frame) {
            FloppyDrive.shared.eject()
            return
        }
        // Counted from the top: a selected Windows icon may be taller than its cell.
        custom.positions[v.entry.name] = [v.frame.minX, v.frame.maxY - cellHeight]
        persist()
    }

    /// Align each icon to the NEAREST grid cell of its current position (Clean Up).
    /// (Previously this cleared all free positions, snapping every icon back to its
    /// default column/row — i.e. the origin — instead of tidying it in place.)
    func snapToGrid() {
        guard let screen = NSScreen.main else { return }
        let visibleFrame = Self.iconArea(of: screen, bar: DockController.shared.barScreenFrame)
        let screenFrame = screen.frame
        let cw = cellWidth, ch = cellHeight
        let baseX = iconsFromLeft
            ? visibleFrame.minX + marginX - screenFrame.origin.x
            : visibleFrame.maxX - marginX - cw - screenFrame.origin.x   // x of column 0
        let baseY = visibleFrame.maxY - marginY - ch - screenFrame.origin.y   // y of row 0
        for v in iconViews {
            let dx = iconsFromLeft ? (v.frame.minX - baseX) : (baseX - v.frame.minX)
            let col = max(0, (dx / cw).rounded())
            let row = max(0, ((baseY - v.frame.minY) / ch).rounded())
            custom.positions[v.entry.name] = [iconsFromLeft ? baseX + col * cw : baseX - col * cw,
                                              baseY - row * ch]
        }
        persist()
        update()
    }

    // MARK: - The Windows desktop (Windows Gaming PC 99)

    /// The Gaming PC's links carry Windows' shortcut arrow. "shortcut" and "unported" ones (a game
    /// without a Mac version) open nothing, whatever asks for it: `DesktopLauncher` does not know them.
    static func isShortcut(_ e: DockThemeConfig.DesktopIconEntry) -> Bool { ["shortcut", "unported", "game", "hubapp", "tool", "sandra"].contains(e.type) }

    /// The cells of icons listed group by group: every group starts a column and runs on into the
    /// next when it reaches the last row.
    static func flow(groups: [Int], rows: Int) -> [(col: Int, row: Int)] {
        var out: [(col: Int, row: Int)] = []
        for (i, g) in groups.enumerated() {
            guard i > 0, let last = out.last else { out.append((0, 0)); continue }
            out.append(g == groups[i - 1] && last.row + 1 < rows ? (last.col, last.row + 1) : (last.col + 1, 0))
        }
        return out
    }

    /// A small screen needs more columns: narrower ones keep them in its left half, off the
    /// wallpaper's motif, as far as a name still fits.
    static func flowWidth(_ cells: [(col: Int, row: Int)], cell: CGFloat, least: CGFloat, screen: CGFloat) -> CGFloat {
        min(cell, max(least, screen / 2 / CGFloat((cells.map(\.col).max() ?? 0) + 1)))
    }

    /// Which of `frames` an arrow key reaches from the one at `i`: the nearest in that direction,
    /// one in the same row or column before one beside it. Not flipped: up is +y.
    static func neighbour(of i: Int, in frames: [NSRect], dx: CGFloat, dy: CGFloat) -> Int? {
        let from = frames[i]
        func cost(_ f: NSRect) -> CGFloat? {
            let x = f.midX - from.midX, y = f.maxY - from.maxY
            let along = x * dx + y * dy, across = abs(x * dy) + abs(y * dx)
            return along > 8 ? along + 3 * across : nil
        }
        return frames.indices.filter { $0 != i }.compactMap { k in cost(frames[k]).map { (k, $0) } }.min { $0.1 < $1.1 }?.0
    }

    /// A key on the Windows desktop; false when it is none of its own.
    func desktopKey(_ event: NSEvent) -> Bool {
        guard ThemeManager.shared.activeTheme?.config.hasWindowsDesktop == true, !iconViews.isEmpty else { return false }
        let selected = iconViews.firstIndex { $0.selected }
        var step: (CGFloat, CGFloat)?
        switch event.keyCode {
        case 36, 76: if let s = selected { DesktopLauncher.launch(iconViews[s].entry) }; return true
        case 123: step = (-1, 0)
        case 124: step = (1, 0)
        case 125: step = (0, -1)
        case 126: step = (0, 1)
        default: return false
        }
        let next = selected.map { s in step.flatMap { Self.neighbour(of: s, in: iconViews.map(\.frame), dx: $0.0, dy: $0.1) } ?? s } ?? 0
        deselectAll()
        iconViews[next].select()
        NSAccessibility.post(element: iconViews[next], notification: .focusedUIElementChanged)
        return true
    }

    /// Right-click on an icon.
    private func showIconMenu(_ v: DesktopIconView, _ event: NSEvent) {
        let menu = NSMenu()
        let windows = ThemeManager.shared.activeTheme?.config.hasWindowsDesktop == true
        if windows { deselectAll(); v.select() }
        if v.entry.type == "unported" {
            menu.autoenablesItems = false
            menu.addItem(withTitle: L("No Mac Version Yet"), action: nil, keyEquivalent: "").isEnabled = false
        } else {
            menu.addItem(withTitle: L("Open"), action: #selector(menuOpen(_:)), keyEquivalent: "").representedObject = v
        }
        if windows, v.entry.type == "trash" {   // Windows emptied its Recycle Bin from here
            menu.addItem(withTitle: L("Empty Recycle Bin"), action: #selector(menuEmptyTrash), keyEquivalent: "")
        }
        if v.entry.type == "game" {   // the full version after the shareware, or another copy
            menu.addItem(withTitle: L("Set Up…"), action: #selector(menuSetUp(_:)), keyEquivalent: "").representedObject = v
        }
        if !windows {   // the Gaming PC's dummies open nothing, a file panel included
            menu.addItem(withTitle: L("Change Icon…"), action: #selector(menuChangeIcon(_:)), keyEquivalent: "").representedObject = v
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Remove"), action: #selector(menuRemove(_:)), keyEquivalent: "").representedObject = v
        for it in menu.items { it.target = self }
        AquaDark.dress(menu)
        NSMenu.popUpContextMenu(menu, with: event, for: v)
    }

    /// Right-click on empty desktop.
    func showDesktopMenu(at event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        let newItem = menu.addItem(withTitle: L("New Shortcut…"), action: #selector(menuNewShortcut), keyEquivalent: "")
        newItem.target = self

        let wallItem = menu.addItem(withTitle: L("Change Wallpaper"), action: nil, keyEquivalent: "")
        let wallMenu = NSMenu()
        if let theme = ThemeManager.shared.activeTheme {
            for wp in theme.wallpaperOptions() {
                let mi = wallMenu.addItem(withTitle: wp.name, action: #selector(menuPickWallpaper(_:)), keyEquivalent: "")
                mi.target = self; mi.representedObject = wp.url.lastPathComponent
            }
            if !theme.wallpaperOptions().isEmpty { wallMenu.addItem(.separator()) }
        }
        let browse = wallMenu.addItem(withTitle: L("Browse…"), action: #selector(menuBrowseWallpaper), keyEquivalent: "")
        browse.target = self
        wallItem.submenu = wallMenu

        menu.addItem(.separator())
        let clean = menu.addItem(withTitle: L("Clean Up Icons (snap to grid)"), action: #selector(menuSnapGrid), keyEquivalent: "")
        clean.target = self

        if ThemeManager.shared.activeTheme.flatMap({ WindowsAppearance.Era(rawValue: $0.stableID) }) != nil {   // XP, Vista and 7
            menu.addItem(.separator())
            menu.addItem(withTitle: L("Customize Appearance…"), action: #selector(menuAppearance), keyEquivalent: "").target = self
        }

        AquaDark.dress(menu)
        #if DEBUG
        NSMenu.qaOpen = menu
        #endif
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    #if DEBUG
    /// QA: the empty desktop's menu at `p` (points from the screen's top-left), closed after `hold` seconds.
    func qaDesktopMenu(at p: NSPoint, hold: Double) {
        guard let w = window, let v = w.contentView, let s = w.screen ?? NSScreen.main else { return }
        let loc = w.convertPoint(fromScreen: NSPoint(x: s.frame.minX + p.x, y: s.frame.maxY - p.y))
        guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: loc, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        let t = Timer(timeInterval: hold, repeats: false) { _ in NSMenu.qaOpen?.cancelTracking() }
        RunLoop.main.add(t, forMode: .common)
        showDesktopMenu(at: e, in: v)
    }
    #endif

    @objc private func menuAppearance() {
        if let era = ThemeManager.shared.activeTheme.flatMap({ WindowsAppearance.Era(rawValue: $0.stableID) }) { WindowsAppearanceWindow.show(era) }
    }

    @objc private func menuOpen(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? DesktopIconView { DesktopLauncher.launch(v.entry) }
    }
    @objc private func menuSetUp(_ sender: NSMenuItem) {
        if let id = (sender.representedObject as? DesktopIconView)?.entry.args?.first { GamePorts.setUp(id) }
    }
    @objc private func menuChangeIcon(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? DesktopIconView else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .icns, .image]
        panel.message = L("Choose an icon image")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        custom.iconOverrides[v.entry.name] = url.path
        persist(); update()
    }
    @objc private func menuEmptyTrash() { if DockController.emptyTrashAfterAsking() { updateTrashState() } }
    @objc private func menuRemove(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? DesktopIconView else { return }
        custom.added.removeAll { $0.name == v.entry.name }
        // The Printer is only switched off: Complete the look offers it again.
        if v.entry.type == "retroprinter" { custom.printer = false } else { custom.removed.append(v.entry.name) }
        custom.positions[v.entry.name] = nil
        persist(); update()
    }
    /// Applications dragged onto the free desktop: a shortcut each, where they were dropped
    /// (Rhapsody's Workspace pinned them so; the other desktops take them the same way).
    func pin(_ urls: [URL], at point: NSPoint) {
        var placed = 0
        for url in urls where url.pathExtension == "app" {
            guard let bid = Bundle(url: url)?.bundleIdentifier else { continue }
            let name = url.deletingPathExtension().lastPathComponent
            guard !custom.added.contains(where: { $0.name == name }) else { continue }
            var entry = DockThemeConfig.DesktopIconEntry(name: name, icon: "", type: "app")
            entry.bundleID = bid
            custom.added.append(entry)
            custom.removed.removeAll { $0 == name }
            custom.positions[name] = [point.x - 32 + CGFloat(placed) * 12, point.y - 32 - CGFloat(placed) * 12]
            placed += 1
        }
        guard placed > 0 else { return }
        persist(); update()
    }

    /// A shortcut whose program is gone: the error at the icon, and the way to remove it.
    func launchFailed(_ entry: DockThemeConfig.DesktopIconEntry) {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = String(format: L("\u{201C}%@\u{201D} could not be opened."), entry.name)
        a.informativeText = L("The application is no longer on this Mac.")
        a.addButton(withTitle: L("OK"))
        let pinned = custom.added.contains { $0.name == entry.name }
        if pinned { a.addButton(withTitle: L("Remove Icon")) }
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertSecondButtonReturn, pinned else { return }
        custom.added.removeAll { $0.name == entry.name }
        custom.positions[entry.name] = nil
        persist(); update()
    }

    @objc private func menuNewShortcut() { newShortcut() }
    /// The desktop menu's work, for the Amiga Workbench's Tools menu too (the right button opens
    /// the Workbench menus there, not this menu).
    func newShortcut() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = L("Choose an application for the new shortcut")
        guard panel.runModal() == .OK, let url = panel.url, let bid = Bundle(url: url)?.bundleIdentifier else { return }
        let name = url.deletingPathExtension().lastPathComponent
        var entry = DockThemeConfig.DesktopIconEntry(name: name, icon: "", type: "app")
        entry.bundleID = bid
        custom.added.append(entry)
        custom.removed.removeAll { $0 == name }
        persist(); update()
    }
    @objc private func menuPickWallpaper(_ sender: NSMenuItem) {
        guard let file = sender.representedObject as? String else { return }
        pickWallpaper(file: file)
    }
    /// The theme's wallpaper chosen now: a custom picture, else the pick, else the theme's default.
    var currentWallpaperFile: String? {
        AppSettings.shared.themeCustomWallpaper[themeName].map { ($0 as NSString).lastPathComponent }
            ?? AppSettings.shared.themeWallpaperOverrides[themeName] ?? ThemeManager.shared.activeTheme?.config.wallpaper
    }
    func pickWallpaper(file: String) {
        AppSettings.shared.themeCustomWallpaper[themeName] = nil
        AppSettings.shared.themeWallpaperOverrides[themeName] = file
        ThemeManager.shared.applyWallpaper()
    }
    @objc private func menuBrowseWallpaper() { browseWallpaper() }
    func browseWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = L("Choose a wallpaper image")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AppSettings.shared.themeCustomWallpaper[themeName] = url.path
        ThemeManager.shared.applyWallpaper()
    }
    @objc private func menuSnapGrid() { snapToGrid() }
}

/// The desktop's icon layer. Rhapsody's takes the keyboard, after a click on an icon, so the
/// Workspace's ⌘O and ⌘W reach it, and a Windows desktop's for the arrow keys and Enter; every
/// other theme's never becomes key, as before.
final class DesktopIconsPanel: NSPanel {
    override var canBecomeKey: Bool { RetroFrameTheme.isRhapsody || ThemeManager.shared.activeTheme?.config.hasWindowsDesktop == true }
    override func keyDown(with event: NSEvent) { _ = DesktopIconsController.shared.desktopKey(event) }   // keys nothing takes: no beep
}

/// Windows 98's shortcut arrow, 11 by 10 pixels in the icon's lower left corner.
enum ShortcutArrow {
    /// g the grey rim, w white, b black.
    static let pixels = ["ggggggggggg",
                         "gwwwwwwwbwg",
                         "gwwwwbbbbwg",
                         "gwbbbbbbbwg",
                         "gwwbbbbbbwg",
                         "gwwbbbbbbwg",
                         "gwbbbwwwbwg",
                         "gwbbwwwwwwg",
                         "gbwwwwwwwwg",
                         "ggggggggggg"]

    static func on(_ icon: NSImage) -> NSImage {
        let side = 32
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .none
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        for (y, row) in pixels.enumerated() {
            for (x, c) in row.enumerated() {
                NSColor(deviceWhite: c == "g" ? 128.0 / 255 : c == "w" ? 1 : 0, alpha: 1).setFill()
                NSRect(x: x, y: pixels.count - 1 - y, width: 1, height: 1).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: side, height: side))
        out.addRepresentation(rep)
        return out
    }
}

// MARK: - Content View (handles click-on-empty to deselect + desktop context menu)

private final class DesktopIconsContentView: NSView {
    weak var controller: DesktopIconsController?

    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }

    // Applications dropped on the free desktop are pinned there.
    private func apps(_ info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { $0.pathExtension == "app" }
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { apps(info).isEmpty ? [] : .link }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { apps(info).isEmpty ? [] : .link }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let urls = apps(info)
        guard !urls.isEmpty else { return false }
        controller?.pin(urls, at: convert(info.draggingLocation, from: nil))
        return true
    }

    override func mouseDown(with event: NSEvent) {
        controller?.deselectAll()
        RhapsodyMenuBarController.shared.desktopClicked()   // Rhapsody: the Workspace's menus, though the Finder's windows stay in front
        // This layer covers the real desktop and takes its click, so the Finder never came to
        // the front the way a click on the desktop brings it on the Mac.
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
        if postRhapsodyMenu() { return }
        super.mouseDown(with: event)
    }

    /// Rhapsody: the Workspace Manager's application menu where the pointer is, on either button (Maik).
    private func postRhapsodyMenu() -> Bool {
        guard RetroFrameTheme.isRhapsody, let window else { return false }
        if PlatinumMenuController.shared.isOpen { PlatinumMenuController.shared.dismissAll(); return true }   // a second click puts it away
        controller?.deselectAll()
        RhapsodyMenuBarController.shared.desktopClicked()
        let p = NSEvent.mouseLocation
        ApplicationMenuController.shared.openRhapsody(below: NSRect(x: p.x, y: p.y, width: 1, height: 1), window: window, workspace: true)
        return true
    }

    override func rightMouseDown(with event: NSEvent) {
        // The Workbench menus, working on the backdrop now rather than a drawer.
        if AmigaScreenBarController.shared.beginMenus() { controller?.deselectAll(); AmigaDrawer.deactivate(); return }
        // KDE: kfm's own menu, posted at once, not a Mac menu.
        if KDEDesktopController.isActiveTheme {
            CDEMenu.show(KDEMenus.desktopMenu(), at: NSEvent.mouseLocation, look: .kde); return
        }
        if WarpCenterController.isActiveTheme {   // the Workplace Shell's Desktop menu
            controller?.deselectAll()
            CDEMenu.show(WarpMenus.desktopMenu(), at: NSEvent.mouseLocation, look: .warp); return
        }
        if postRhapsodyMenu() { return }
        controller?.showDesktopMenu(at: event, in: self)
    }
}
