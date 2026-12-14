import AppKit

/// Manages the Windows 3.1 Program Manager desktop overlay — a transparent, full-screen
/// panel (desktop-icon level) hosting the custom-drawn Program Manager MDI frame.
/// Parallels DesktopIconsController; only one is active per theme.
final class ProgramManagerController {

    static let shared = ProgramManagerController()

    private var window: NSPanel?
    /// The Program Manager's own window: a normal window once clicked, so it comes in front of
    /// other programs as Windows' did; the desktop panel below keeps the icons on the desktop.
    private var pmWindow: ProgramManagerPanel?
    private var pmView: ProgramManagerView?
    #if DEBUG
    /// QA step pmapps: 4a's test state, Main minimized, Applications open, Word chosen.
    func qaApplications() { pmView?.qaApplications() }
    #endif
    private var tasksView: Win31TaskIconsView?
    private var wsObservers: [NSObjectProtocol] = []
    private var trackerObserver: NSObjectProtocol?
    /// The theme pick whose StartUp group has already run, so a rebuild does not run it again.
    private var startupRunFor: TimeInterval?
    private var isVisible = false

    private init() {}

    // MARK: - Public API

    /// Show the Program Manager for the active theme, or hide if the theme has none.
    func update() {
        // Note: for Windows 3.1 the Program Manager IS the dock (dockStyle "none" →
        // no DockView), so it must show even in dock-only mode — not gated on dockOnly.
        guard let theme = ThemeManager.shared.activeTheme,
              let pmConfig = theme.config.programManager else {
            hide()
            return
        }
        registerThemeFont(theme)
        show(config: pmConfig, themeBundle: theme)
    }

    func hide() {
        wsObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        wsObservers = []
        if let trackerObserver { NotificationCenter.default.removeObserver(trackerObserver) }
        trackerObserver = nil
        Win31TaskList.shared.stop()
        Win31ClipboardViewer.shared.close()
        ProgramItemView.didLaunch = nil
        window?.orderOut(nil)
        window = nil
        pmWindow?.orderOut(nil)
        pmWindow = nil
        pmView = nil
        tasksView = nil
        isVisible = false
    }

    // MARK: - Font

    private func registerThemeFont(_ theme: ThemeBundle) {
        let fontsDir = theme.url.appendingPathComponent("fonts")
        guard let files = try? FileManager.default.contentsOfDirectory(at: fontsDir, includingPropertiesForKeys: nil) else { return }
        for f in files where ["ttf", "otf"].contains(f.pathExtension.lowercased()) {
            Win31Chrome.registerFont(at: f)
        }
    }

    // MARK: - Window

    private func show(config: DockThemeConfig.ProgramManagerConfig, themeBundle: ThemeBundle) {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.frame
        let visible = screen.visibleFrame

        if window == nil {
            let panel = makePanel(NSPanel.self, frame: screenFrame, title: "Desktop")
            panel.ignoresMouseEvents = false   // the whole desktop: its icons and the free desktop's double-click
            self.window = panel
        }
        if pmWindow == nil {
            // Left to the window server's default: clicks on its transparent part fall through
            // to the programs and the desktop behind it.
            let panel = makePanel(ProgramManagerPanel.self, frame: screenFrame, title: "Program Manager")
            panel.onMouseDown = { [weak self] in self?.raiseManager() }
            panel.becomesKeyOnlyIfNeeded = true   // a click raises it without taking the keyboard
            self.pmWindow = panel
        }

        guard let content = window?.contentView, let pmContent = pmWindow?.contentView else { return }
        for w in [window, pmWindow] { w?.setFrame(screenFrame, display: false) }
        content.frame = NSRect(origin: .zero, size: screenFrame.size)
        pmContent.frame = content.frame

        // Remove old PM view
        pmView?.removeFromSuperview()

        // Centred in the visible area at the template's share of it, so it grows with the monitor.
        var pmW = (visible.width * 0.79).rounded()
        var pmH = (visible.height * 0.79).rounded()
        var originX = (visible.minX - screenFrame.minX + (visible.width - pmW) / 2).rounded()
        var originY = (visible.minY - screenFrame.minY + (visible.height - pmH) / 2).rounded()
        if Win30.isActive {
            // 3.0's first picture (Lastenheft 65, 3): 512 × 336 reference pixels, centred, a tenth
            // of the height above it; the icon slider applied once, smaller where it would not fit.
            let u = min(Win30.unit(for: visible.size) * ProgramItemView.scale, (visible.width - 16) / 512, (visible.height - 16) / 336)
            Win30.u = u
            pmW = (512 * u).rounded(); pmH = (336 * u).rounded()
            originX = (visible.minX - screenFrame.minX + (visible.width - pmW) / 2).rounded()
            originY = (visible.maxY - screenFrame.minY - visible.height * 0.10 - pmH).rounded()
        }
        let pmFrame = NSRect(x: originX, y: max(0, originY), width: pmW, height: pmH)

        let view = ProgramManagerView(config: config, themeBundle: themeBundle, frame: pmFrame)
        pmContent.addSubview(view)
        view.performInitialLayout()
        self.pmView = view

        // Minimized programs as icons on the desktop, since this theme hides the macOS Dock.
        tasksView?.removeFromSuperview()
        // The whole desktop, so an icon can be dragged anywhere; below the Program Manager, as
        // Win 3.1's icons lay under its windows.
        let tasks = Win31TaskIconsView(frame: content.bounds)
        tasks.autoresizingMask = [.width, .height]
        content.addSubview(tasks)
        tasks.onDesktopDoubleClick = { Win31TaskList.shared.show() }
        view.onMinimizedChange = { [weak tasks, weak self] minimized in
            tasks?.reservedSlots = minimized ? 1 : 0
            if minimized { self?.lowerManager() }   // its icon lies on the desktop, under the windows
        }
        tasks.reload()
        self.tasksView = tasks

        let list = Win31TaskList.shared
        list.onSwitchToManager = { [weak view, weak self] in view?.restoreFromTaskList(); self?.raiseManager(takeKey: true) }
        list.onExitWindows = { [weak view] in view?.confirmExit() }
        list.onArrangeIcons = { [weak tasks] in tasks?.arrange() }
        Win30.onDialogChange = { [weak view] in
            func redraw(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(redraw) }
            view.map(redraw)
        }
        list.setHotKey(true)
        if let trackerObserver { NotificationCenter.default.removeObserver(trackerObserver) }
        trackerObserver = NotificationCenter.default.addObserver(forName: .minimizedWindowsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.tasksView?.reload()
        }
        runStartUpGroup(config)

        // Refresh the icons as apps launch / quit / hide.
        wsObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        wsObservers = []
        let wsnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didDeactivateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            wsObservers.append(wsnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.tasksView?.reload()
                MinimizedWindowTracker.shared.refreshSoon()
            })
        }

        window?.orderFront(nil)
        lowerManager()
        isVisible = true
    }

    private func makePanel<P: NSPanel>(_ type: P.Type, frame: NSRect, title: String) -> P {
        let panel = P(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = Self.desktopLevel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.title = title   // what VoiceOver calls it; nothing shows it
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = false
        // NOTE: intentionally NOT layer-backed. A layer-backed content view forces
        // implicit layer-backing on the whole subtree, and re-ordering group windows
        // (bring-to-front) then clears their layers → transparent title bars / white
        // fills. Classic draw(_:)-based rendering is reliable here.
        panel.contentView = NSView(frame: NSRect(origin: .zero, size: frame.size))
        return panel
    }

    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))

    /// A click into the Program Manager brings it in front of the programs, among the normal windows.
    /// From the Task List it also takes the keyboard: the list was RetroMac's only key window, and
    /// without another one macOS hands the front back to the previous program, over the Manager.
    private func raiseManager(takeKey: Bool = false) {
        guard let pmWindow else { return }
        if pmWindow.level != .normal { pmWindow.level = .normal }
        if takeKey {
            NSApp.activate(ignoringOtherApps: true)
            pmWindow.makeKeyAndOrderFront(nil)
        } else {
            pmWindow.orderFrontRegardless()
        }
    }

    /// Back onto the desktop, above the desktop's icons.
    private func lowerManager() {
        pmWindow?.level = Self.desktopLevel
        pmWindow?.orderFront(nil)
    }

    /// The StartUp group's programs, once per theme the user picks (not at every launch of
    /// RetroMac or rebuild of the desktop), as Windows ran them once per session.
    private func runStartUpGroup(_ config: DockThemeConfig.ProgramManagerConfig) {
        guard let pick = ThemeManager.shared.lastUserPick, pick != startupRunFor,
              ProcessInfo.processInfo.systemUptime - pick < 60 else { return }
        startupRunFor = pick
        // 3.0 starts nothing, not even from a StartUp group made by hand (Lastenheft 65).
        guard !Win30.isActive, let group = config.groups.first(where: { $0.name == "StartUp" }) else { return }
        ProgramGroupView.entries(of: group, theme: ThemeManager.shared.activeTheme?.config.name ?? "?").forEach(DesktopLauncher.launch)
    }
}

/// The Program Manager's window: tells its controller about every click before handling it.
final class ProgramManagerPanel: NSPanel {
    var onMouseDown: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown { onMouseDown?() }
        super.sendEvent(event)
    }
}
