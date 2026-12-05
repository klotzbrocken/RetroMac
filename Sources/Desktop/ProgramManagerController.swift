import AppKit

/// Manages the Windows 3.1 Program Manager desktop overlay — a transparent, full-screen
/// panel (desktop-icon level) hosting the custom-drawn Program Manager MDI frame.
/// Parallels DesktopIconsController; only one is active per theme.
final class ProgramManagerController {

    static let shared = ProgramManagerController()

    private var window: NSPanel?
    private var pmView: ProgramManagerView?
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
            let panel = NSPanel(
                contentRect: screenFrame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.title = "Program Manager"   // what VoiceOver calls it; nothing shows it
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            panel.ignoresMouseEvents = false
            panel.isMovableByWindowBackground = false
            panel.hidesOnDeactivate = false
            panel.acceptsMouseMovedEvents = false

            // NOTE: intentionally NOT layer-backed. A layer-backed content view forces
            // implicit layer-backing on the whole subtree, and re-ordering group windows
            // (bring-to-front) then clears their layers → transparent title bars / white
            // fills. Classic draw(_:)-based rendering is reliable here.
            let content = NSView(frame: NSRect(origin: .zero, size: screenFrame.size))
            panel.contentView = content
            self.window = panel
        }

        guard let content = window?.contentView else { return }
        window?.setFrame(screenFrame, display: false)
        content.frame = NSRect(origin: .zero, size: screenFrame.size)

        // Remove old PM view
        pmView?.removeFromSuperview()

        // Centred in the visible area at the template's share of it, so it grows with the monitor.
        let pmW = (visible.width * 0.79).rounded()
        let pmH = (visible.height * 0.79).rounded()
        let originX = (visible.minX - screenFrame.minX + (visible.width - pmW) / 2).rounded()
        let originY = (visible.minY - screenFrame.minY + (visible.height - pmH) / 2).rounded()
        let pmFrame = NSRect(x: originX, y: max(0, originY), width: pmW, height: pmH)

        let view = ProgramManagerView(config: config, themeBundle: themeBundle, frame: pmFrame)
        content.addSubview(view)
        view.performInitialLayout()
        self.pmView = view

        // Minimized programs as icons on the desktop, since this theme hides the macOS Dock.
        tasksView?.removeFromSuperview()
        // The whole desktop, so an icon can be dragged anywhere; below the Program Manager, as
        // Win 3.1's icons lay under its windows.
        let tasks = Win31TaskIconsView(frame: content.bounds)
        tasks.autoresizingMask = [.width, .height]
        content.addSubview(tasks, positioned: .below, relativeTo: view)
        tasks.onDesktopDoubleClick = { Win31TaskList.shared.show() }
        view.onMinimizedChange = { [weak tasks] minimized in tasks?.reservedSlots = minimized ? 1 : 0 }
        tasks.reload()
        self.tasksView = tasks

        let list = Win31TaskList.shared
        list.onSwitchToManager = { [weak view] in view?.restoreFromTaskList() }
        list.onExitWindows = { [weak view] in view?.confirmExit() }
        list.onArrangeIcons = { [weak tasks] in tasks?.arrange() }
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
        isVisible = true
    }

    /// The StartUp group's programs, once per theme the user picks (not at every launch of
    /// RetroMac or rebuild of the desktop), as Windows ran them once per session.
    private func runStartUpGroup(_ config: DockThemeConfig.ProgramManagerConfig) {
        guard let pick = ThemeManager.shared.lastUserPick, pick != startupRunFor,
              ProcessInfo.processInfo.systemUptime - pick < 60 else { return }
        startupRunFor = pick
        guard let group = config.groups.first(where: { $0.name == "StartUp" }) else { return }
        ProgramGroupView.entries(of: group, theme: ThemeManager.shared.activeTheme?.config.name ?? "?").forEach(DesktopLauncher.launch)
    }
}
