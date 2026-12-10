import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit
import Sparkle
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem!
    // Sparkle only runs in the notarized Developer-ID build. Debug ("…​.dev") bundles are
    // signed with Apple Development and aren't notarized, so Gatekeeper rejects Sparkle's
    // installer helpers ("An error occurred while launching the installer"). Don't start it.
    private static let sparkleEnabled = !(Bundle.main.bundleIdentifier ?? "").hasSuffix(".dev")
    /// Sparkle holds its delegate weakly; the channels live as long as the app.
    private static let updateChannels = UpdateChannels()
    private let updaterController = SPUStandardUpdaterController(startingUpdater: AppDelegate.sparkleEnabled, updaterDelegate: AppDelegate.updateChannels, userDriverDelegate: nil)
    private(set) var overlayController: OverlayWindowController?
    private(set) var crtLiteOverlay: CRTLiteOverlay?
    /// Wallpaper-only desktop effect (renders below icons/windows; no screen capture).
    private(set) var wallpaperShaderController: WallpaperShaderController?
    private var shaderScopeObserver: NSObjectProtocol?
    private(set) var isActive = false { didSet {
        // A moment later: changing the preset turns it off and on again, and hiding the desktop
        // icons restarts the Finder.
        if isActive != oldValue { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ShaderHiding.update() } }
    } }
    var currentPresetName: String!
    private var hotKeyRef: EventHotKeyRef?
    private var screenshotHotKeyRef: EventHotKeyRef?
    private var menuBarHotKeyRef: EventHotKeyRef?
    private var dashboardHotKeyRef: EventHotKeyRef?
    private var exposeHotKeyRef: EventHotKeyRef?
    private var exposeAppHotKeyRef: EventHotKeyRef?
    private var exposeDesktopHotKeyRef: EventHotKeyRef?
    private var rescueHotKeyRef: EventHotKeyRef?
    private var launcherHotKeyRef: EventHotKeyRef?
    private var dockFocusHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var menuBarHiddenByHotkey = false
    private(set) var currentIntensity: Float!
    private(set) var currentVignetteIntensity: Float!
    private let settingsWindow = SettingsWindowController()
    private let welcomeFlow = WelcomeFlowWindowController()
    private let setupWizard = SetupWizardWindowController()
    private let windowPicker = WindowPicker()
    let tvBrowser = TVBrowserWindow()   // internal: Tube Mode's "Classic Themed Window" hands channels over
    private var appLaunchObserver: NSObjectProtocol?
    private var appTerminateObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var lockObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var tvBookmarkObserver: NSObjectProtocol?
    private var tvTubeObserver: NSObjectProtocol?
    private var dockThemeObserver: NSObjectProtocol?
    private var dockModeObserver: NSObjectProtocol?
    private var cameraStateObserver: NSObjectProtocol?
    private var viewportCloseObserver: NSObjectProtocol?
    private var perAppBundleID: String?
    private var wasActiveBeforeSleep = false
    /// The lock screen is up: nothing resumes behind it, even when a display wakes to show it.
    private var screenLocked = false
    private var moreSleepObservers: [NSObjectProtocol] = []
    private var overlayStartTask: Task<Void, Never>?
    private var permissionPollTimer: Timer?
    /// The menu is laid out for VoiceOver or not (see More), so it is rebuilt when VoiceOver
    /// goes on or off.
    private var voiceOverObservation: NSKeyValueObservation?

    // Retro Viewport (movable shader window)
    private(set) var retroViewport = RetroViewport()

    // Save/restore state for TV window overlay
    var savedPreset: String?
    var savedWasActive = false

    // Live-updating menu views (updated in-place when toggle state changes)
    private var menuHeaderView: MenuHeaderView?
    private var shaderPillToggle: PillToggleView?
    private var liveWallpaperPillToggle: PillToggleView?
    private var cameraPillToggle: PillToggleView?
    private var viewportPillToggle: PillToggleView?
    private var desktopPictureObserver: NSObjectProtocol?


    var captureModeDescription: String {
        guard let controller = overlayController else { return "—" }
        switch controller.captureMode {
        case .fullScreen: return L("Full Screen")
        case .singleDisplay: return L("Single Display")
        case .singleWindow: return L("Single Window")
        case .desktopScope: return L("Desktop (wallpaper + icons)")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false  // Menu-bar app — keep running when TV window closes
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DiagnosticsLog.shared.start()   // capture console output for the About → Diagnostics view
        AppMover.offerIfNeeded()        // from the DMG or Downloads: offer Applications first
        AppDelegate.shared = self
        settingsWindow.updater = updaterController.updater
        DotMatrixWindow.syncPrinter()   // RetroMac Dot Matrix in the Print dialogs while licensed
        let settings = AppSettings.shared
        currentPresetName = settings.defaultPreset
        currentIntensity = settings.defaultIntensity
        currentVignetteIntensity = settings.vignetteIntensity

        // Probe OS capabilities once (async, off-main) so features can degrade gracefully.
        SystemBridge.shared.probeAll()

        // Reflect the persisted window-borders flag at launch (gated internally; no-op when off).
        WindowBorderController.shared.update()
        ThemeSpaces.shared.start()   // the theme on chosen Spaces only, when that is set
        AppMainMenu.install()        // ⌘W, Esc and the Edit keys in RetroMac's own windows

        // Restore system UI if previous session crashed while UI was hidden
        SystemUIHelper.restoreIfNeeded()
        SystemUIHelper.restoreDesktopIconsIfNeeded()   // crash/force-quit-safe desktop-icon restore
        AppearanceAdapter.restoreIfNeeded()            // ditto for matched appearance/accent
        CursorThemeManager.shared.restoreIfNeeded()    // ditto for the themed system cursor
        TerminalThemer.restoreIfNeeded()               // ditto for the matched Terminal profile
        SystemTweaksAdapter.restoreIfNeeded()          // ditto for the "Classic Finder" defaults tweaks
        ThemeManager.shared.restoreWallpapersIfNeeded() // ditto for the wallpaper (else it stuck on the theme's after a Mac restart)
        Self.restoreRetroModeSystemUI()
        DockController.shared.restoreSystemDockIfNeeded()
        SystemWatchdog.launch()   // the same recovery at once if this run ends without its own
        _ = DesktopPetController.shared   // registers theme observer; auto-shows on XP/98
        CompanionController.shared.apply()
        ScreensaverController.shared.beginIdleWatch()   // works regardless of the themed dock
        SETIController.shared.start()

        applyDockMode()   // .accessory (menu-bar only) or .regular (Dock icon) per setting
        if AppSettings.shared.floatingLauncherEnabled { FloatingLauncherButton.shared.show() }

        // Re-apply the last webcam scene so the look persists across launches (the camera's
        // shader/intensity aren't otherwise persisted).
        if !AppSettings.shared.activeCameraSceneID.isEmpty,
           let scene = CameraScene.all.first(where: { $0.id == AppSettings.shared.activeCameraSceneID }) {
            scene.apply()
        }
        // Floating scene switcher — observes the camera state; only shows while it's running.
        QuickSwitchController.shared.refreshVisibility()
        setupMenuBar()
        registerHotkey()
        startAppLaunchObserver()
        startSleepObserver()
        SoundEngine.shared.start()
        StartKeyTap.shared.update()

        // Listen for Start menu TV bookmark requests from DockView
        tvBookmarkObserver = NotificationCenter.default.addObserver(forName: .init("openTVBookmark"), object: nil, queue: .main) { [weak self] note in
            guard let idString = note.object as? String,
                  let uuid = UUID(uuidString: idString),
                  let bookmark = AppSettings.shared.tvBookmarks.first(where: { $0.id == uuid }) else { return }
            AppSettings.shared.tvLastBookmarkURL = bookmark.url
            self?.tvBrowser.open(bookmark: bookmark)
        }
        // The Start menu's and the deskbar's streams used to open the TV tube; they open the
        // theme player now, on the same channel (Lastenheft Stream-Player F6).
        tvTubeObserver = NotificationCenter.default.addObserver(forName: .init("openTVBookmarkTube"), object: nil, queue: .main) { [weak self] note in
            guard let idString = note.object as? String,
                  let uuid = UUID(uuidString: idString),
                  let bookmark = AppSettings.shared.tvBookmarks.first(where: { $0.id == uuid }) else { return }
            AppSettings.shared.tvLastBookmarkURL = bookmark.url
            self?.tvBrowser.open(bookmark: bookmark, mode: "theme")
        }

        // Apply theme shader and update desktop overlays when theme changes via Settings
        dockThemeObserver = NotificationCenter.default.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in
            HeldKeys.releaseAll()
            self?.applyThemePresetIfNeeded()
            self?.updateDockIcon()   // Dock Mode: keep the Dock icon in sync with the theme
            DesktopIconsController.shared.update()
            ProgramManagerController.shared.update()
            SGIDesktopController.shared.update()
            BeOSDeskbarController.shared.update()
            ControlStripController.shared.update()
            ApplicationMenuController.shared.update()
            SpotlightMenuController.shared.update()
            NextMenuController.shared.update()
            NextDockController.shared.update()
            CDEFrontPanelController.shared.update()
            AmigaScreenBarController.shared.update()
            PhotonDesktopController.shared.update()
            WarpCenterController.shared.update()
            KDEDesktopController.shared.update()
            GEMDesktopController.shared.update()
            RhapsodyMenuBarController.shared.update()
            ClassicMenuBarController.shared.update()
            WindowSwitcher.shared.update()
            AeroSnap.shared.update()
            SidebarController.shared.update()
            NextRunningAppsController.shared.update()
            NextMiniwindowsController.shared.update()
            WindowBorderController.shared.update()   // recolour theme window borders on theme change
            TaskManagerController.shared.update()    // Ctrl+Option+Delete under Windows XP
            // The active theme drives the menu-bar Apple logo (Mac OS 9 → rainbow, Mac OS X →
            // aqua-classic, Maiks Favourite II → hell); every other theme turns it off.
            // Setting the style triggers RainbowAppleController.update() via its didSet.
            AppSettings.shared.menuBarAppleStyle = ThemeManager.shared.activeTheme?.config.menuBarAppleStyleDefault ?? 0
            RainbowAppleController.shared.update()
            // Menu-bar hiding is tied to the theme: only themes that declare it (Windows 95/98, XP)
            // hide the macOS menu bar; every Mac OS theme AND theme-off (activeTheme == nil) force it
            // back visible. The theme switch itself already settles this before rendering the
            // wallpaper; this is the safety net for any path that does not, and it no longer writes
            // an unchanged value, so it cannot re-trigger a screen-parameter change of its own.
            ThemeManager.shared.syncMenuBarVisibility()
            // The wallpaper-only shader samples the desktop image — refresh its texture when
            // the theme swaps the wallpaper. Slight delay so setDesktopImageURL has landed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.wallpaperShaderController?.reloadWallpaper()
            }
            // The status menu shows the theme by name ("Themes ▸ Snow Leopard"): a switch made
            // in Settings must reach it too, not only one made from the menu itself.
            self?.rebuildMenu()
        }

        // Freeze the shaded desktop across a wallpaper swap. Posted BEFORE the picture changes —
        // hooking this to the theme-changed notification instead was too late by exactly the
        // frames that matter, because that one is sent after the wallpaper has already been set.
        desktopPictureObserver = NotificationCenter.default.addObserver(
            forName: .desktopPictureWillChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.overlayController?.holdCurrentFrame(for: 1.2)
        }

        // Switching "Apply to: Whole screen / Wallpaper only" restarts the running effect in the
        // newly-chosen scope so the change is visible immediately.
        shaderScopeObserver = NotificationCenter.default.addObserver(forName: .shaderScopeChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.isActive else { return }
            let preset = self.currentPresetName ?? AppSettings.shared.defaultPreset
            self.disableAll()
            if self.isWallpaperOnlyScope {
                self.startWallpaperShader(presetID: preset)
            } else if Self.isLitePreset(preset) {
                self.startCRTLite(mode: .fullScreen, presetName: preset)
            } else {
                self.startOverlay(mode: .fullScreen)
            }
        }

        // Apply Dock Mode when the user toggles it in Settings
        dockModeObserver = NotificationCenter.default.addObserver(forName: .dockModeChanged, object: nil, queue: .main) { [weak self] _ in
            self?.applyDockMode()
        }

        // Rebuild menu when virtual camera state changes (start/stop is async)
        cameraStateObserver = NotificationCenter.default.addObserver(forName: .virtualCameraStateChanged, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildMenu()
        }

        // Rebuild menu when viewport is closed via its window close button
        viewportCloseObserver = NotificationCenter.default.addObserver(forName: .retroViewportDidClose, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildMenu()
        }

        // Screen Recording permission is checked lazily when overlay is actually
        // started (line ~759). No upfront check here — both CGPreflight and
        // CGRequest can trigger the TCC dialog / System Settings redirect.

        let hotkeyStr = settings.hotkeyDisplayString
        print("[RetroMac] Ready. \(hotkeyStr) to toggle.")

        // Change request: RetroMac starts CLEAN by default — no theme, dock or shader overlay
        // is auto-activated on launch. The selected theme/preset stay remembered (ThemeManager
        // restored settings.dockTheme in its init), so the user can turn them on manually.
        // dockEnabled is reset so the menu/settings consistently reflect the inactive state.
        settings.dockEnabled = false
        isActive = false

        // Opt-in "start into the last theme": the user setting (Settings ▸ General) or the QA env
        // hook RETROMAC_AUTOACTIVATE_THEME immediately turns the remembered theme on at launch
        // (mirrors selecting it from the menu). Default off → clean start is unchanged.
        // A rescue that never finished, or --rescue-desktop: nothing comes on by itself, and
        // the rescue runs again once the app is up (RET-14).
        let rescueAtLaunch = DesktopRescue.pending || DesktopRescue.requestedAtLaunch
        if rescueAtLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { DesktopRescue.shared.run() }
        }
        let autoActivateTheme = !rescueAtLaunch && (settings.activateThemeOnLaunch
            || ProcessInfo.processInfo.environment["RETROMAC_AUTOACTIVATE_THEME"] != nil)
        if autoActivateTheme {
            DispatchQueue.main.async {
                ThemeManager.shared.setActiveTheme(name: settings.dockTheme, userPicked: false)
                if !settings.dockEnabled { settings.dockEnabled = true; DockController.shared.start() }
                // No boot screen (VoiceOver, or switched off): the theme came on right away, while
                // the dock was still off, so its shader preset was skipped; take it now. The shader
                // itself is the launch switch's to start, below — `isActive = true` used to stand
                // here with nothing running, which blocked that switch and made every shader
                // switch read "on" while the screen was plain.
                if !SplashController.shared.isPresenting { self.applyThemePresetIfNeeded() }
                // The menu was built while everything was still off, and said "Themes: Off" with
                // the theme on screen — to VoiceOver, no theme at all.
                self.rebuildMenu()
                // QA hook: the theme's main menu (Start, K menu, Apple menu, ...), as the launcher shortcut opens it.
                // RETROMAC_QA_DELAY (seconds) holds the menu, Read Me and dock hooks back, so a
                // screenshot script can settle which app is in front first: a switch closes a menu.
                let qaDelay = Double(ProcessInfo.processInfo.environment["RETROMAC_QA_DELAY"] ?? "") ?? 0
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_START_MENU"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2 + qaDelay) { ThemeLauncher.open() }
                }
                // QA: the Apple menu's About This Mac, as the row runs it.
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_ABOUT"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3 + qaDelay) {
                        if let row = AppleMenuController.shared.items().first(where: { $0.title == "About This Mac" }),
                           case let .action(run) = row.kind { run() }
                    }
                }
                // QA: a folder's stack as a grid over the dock's middle (RETROMAC_OPEN_STACK=<path>).
                if let path = ProcessInfo.processInfo.environment["RETROMAC_OPEN_STACK"], let screen = NSScreen.main {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3 + qaDelay) {
                        DockStackController.shared.show(folderPath: path, anchorScreenRect: NSRect(x: screen.frame.midX, y: screen.frame.minY + 8, width: 52, height: 52), forceGrid: true)
                    }
                }
                // QA: the open BeOS menu's entry of that name opens its submenu (Applications, an app's windows).
                if let entry = ProcessInfo.processInfo.environment["RETROMAC_OPEN_SUBMENU"] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4 + qaDelay) {
                        if !SGIDesktopController.shared.qaOpen(entry) { BeOSMenuController.shared.openSubmenu(named: entry) }
                    }
                }
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_TASK_OVERFLOW"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3 + qaDelay) {
                        // Warp has no overflow: its Window List holds every window.
                        if let warp = WarpCenterController.shared.view { warp.open(.windowList) } else if BeOSDeskbarController.shared.openAppList() {} else { DockController.shared.openTaskOverflow() }
                    }
                }
                // QA for screenshot sets: the theme's Read Me, and the pointer resting on dock item N.
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_README"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1 + qaDelay) {
                        ThemeReadmeController.shared.showForActiveTheme()
                        // RETROMAC_README_RIGHT: at the right edge, so the menu and a window on the left stay in view.
                        if ProcessInfo.processInfo.environment["RETROMAC_README_RIGHT"] != nil,
                           let w = ThemeReadmeController.shared.window, let vf = w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                            w.setFrameOrigin(NSPoint(x: vf.maxX - w.frame.width - 120, y: vf.maxY - w.frame.height - 50))
                        }
                    }
                }
                if let n = ProcessInfo.processInfo.environment["RETROMAC_HOVER_DOCK"].flatMap(Int.init) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3 + qaDelay) { DockController.shared.hoverForScreenshot(item: n) }
                }
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_SETI"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SETIController.shared.showWindow() }
                }
                if ProcessInfo.processInfo.environment["RETROMAC_SETI_SAVER"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ScreensaverController.shared.start(saverID: "seti") }
                }
                // QA: the dot matrix printer's window, empty (nothing prints).
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_DOTMATRIX"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { DotMatrixWindow.show() }
                }
                // QA: open the Windows Explorer (a path, or "" for My Computer) once the desktop is up.
                if let path = ProcessInfo.processInfo.environment["RETROMAC_OPEN_EXPLORER"] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                        let url = path.isEmpty ? nil : URL(fileURLWithPath: path)
                        // Windows 3.1 has the File Manager where the others have My Computer; "default"
                        // is what Start opens (Libraries on 7).
                        if path == "default" { ExplorerController.showDefault() }
                        else if TigerFinder.isEnabled { DesktopLauncher.openFolder(url ?? URL(fileURLWithPath: "/")) }
                        else { ExplorerController.isFileManager ? ExplorerController.showFileManager(url) : ExplorerController.show(url) }
                    }
                    // RETROMAC_EXPLORER_AT="x,y": its top-left corner, in points from the screen's top-left.
                    if let at = ProcessInfo.processInfo.environment["RETROMAC_EXPLORER_AT"]?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 7.5) {
                            guard let p = NSApp.windows.last(where: { $0 is KeyableWidgetPanel && $0.isVisible }), let s = p.screen ?? NSScreen.main else { return }
                            p.setFrameTopLeftPoint(NSPoint(x: s.frame.minX + at[0], y: s.frame.maxY - at[1]))
                        }
                    }
                    // RETROMAC_EXPLORER_MAX=1: the window maximised, as its Maximize button does.
                    if ProcessInfo.processInfo.environment["RETROMAC_EXPLORER_MAX"] != nil {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { ExplorerController.maximizeLastForQA() }
                    }
                }
                // QA: open a Workbench drawer ("SYS:", "RAM:" or a path) once the boot screen is gone.
                if let path = ProcessInfo.processInfo.environment["RETROMAC_OPEN_DRAWER"] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 9) { AmigaDrawer.show(path == AmigaDrawer.systemToken ? path : AmigaRAMDisk.resolve(path)) }
                }
                // QA: TOS's bar, desktop, APPS and View menu drawn to PNGs in this folder, no screen capture.
                if let dir = ProcessInfo.processInfo.environment["RETROMAC_GEM_SNAPSHOT"] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { GEMDesktopController.shared.snapshot(to: URL(fileURLWithPath: dir)) }
                }
                if ProcessInfo.processInfo.environment["RETROMAC_OPEN_APPS"] != nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        CPUMonitorController.shared.show()
                        ClockWidgetController.shared.show()
                        NotepadController.shared.show()
                        NextAppsWindowController.shared.show()
                    }
                }
            }
        }

        // Rainbow Apple is theme-independent — show it on launch if the user enabled it.
        RainbowAppleController.shared.update()

        // QA hook: open Settings straight away. The app has no menu bar of its own, so there is
        // otherwise no way to reach the panel without a human clicking the status item.
        if ProcessInfo.processInfo.environment["RETROMAC_OPEN_SETTINGS"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.openSettings() }
        }

        // QA hook: stage one crash and take it away again, so a live check can never leave a
        // blue screen sitting on somebody's desktop.
        // RETROMAC_CRASH_NOW=<scenario-id>:<seconds on screen>:<delay before firing>
        if let spec = ProcessInfo.processInfo.environment["RETROMAC_CRASH_NOW"] {
            let parts = spec.split(separator: ":")
            let id = parts.first.map(String.init) ?? ""
            let seconds = parts.count > 1 ? Double(parts[1]) ?? 6 : 6
            let delay = parts.count > 2 ? Double(parts[2]) ?? 2 : 2
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                CrashScheduler.shared.fire(scenarioID: id.isEmpty ? nil : id, source: .manual)
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                    CrashDirector.shared.teardown(.watchdog)
                }
            }
        }

        // QA hook: render every crash screen to PNGs and quit. The screens are pixel art on a
        // fixed grid, so they can be checked against the original screenshots without taking a
        // single pixel of the user's desktop.
        if let dir = ProcessInfo.processInfo.environment["RETROMAC_CRASH_DUMP"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                CrashDirector.dumpScreens(to: URL(fileURLWithPath: dir))
                NSApp.terminate(nil)
            }
        }

        // QA hook: print what the crash picker would choose, without showing anything.
        if let spec = ProcessInfo.processInfo.environment["RETROMAC_CRASH_PICK"] {
            let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
            let count = Int(parts.first ?? "") ?? 10
            let path = parts.count > 1 ? parts[1] : NSTemporaryDirectory() + "crashpicks.txt"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                let picks = CrashDirector.shared.dryRunPicks(count)
                try? picks.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            }
        }

        // The library's retro apps draw their own windows: off the theme's title bars once installed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { AppCatalog.startWatching() }
        voiceOverObservation = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            DispatchQueue.main.async { self?.rebuildMenu() }
        }

        // QA hook: open the Floppy Emulator, same reason as the Settings hook above.
        if ProcessInfo.processInfo.environment["RETROMAC_OPEN_FLOPPY"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { FloppyBoxWindow.show() }
        }

        // QA hook: open RetroHub, same reason as the Settings hook above.
        if ProcessInfo.processInfo.environment["RETROMAC_OPEN_GAME_LIBRARY"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.openGameLibrary() }
        }

        // QA hook: force the onboarding coach marks (bypasses the one-time gate).
        if ProcessInfo.processInfo.environment["RETROMAC_FORCE_COACH"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { CoachMarkController.shared.forceShow() }
        }

        // First run: the Setup Assistant is the primary onboarding (incl. permissions).
        // After it finishes, fall through to the welcome flow for What's New / Coffee.
        // On subsequent launches the wizard is skipped and only the welcome flow runs.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.checkStatusItemShows() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if !AppSettings.shared.setupWizardComplete {
                self.setupWizard.onFinishExtra = { [weak self] in
                    self?.welcomeFlow.showIfNeeded()
                    CoachMarkController.shared.showIfNeeded()   // self-defers until onboarding windows close
                }
                self.setupWizard.show()
            } else {
                self.welcomeFlow.showIfNeeded()
                CoachMarkController.shared.showIfNeeded()
            }

            // Honor "Turn the shader on when RetroMac launches" (Settings ▸ Shader). The clean-start
            // above leaves the shader off; this opts back in for users who asked for it. Only
            // auto-start when it won't pop the Screen-Recording dialog on every launch — i.e. Lite
            // presets / wallpaper scope / already-granted capture. First-time grant stays manual.
            // "off for this theme" outranks the launch switch. The app remembered that choice
            // and then contradicted itself on the next launch, which is what made the setting
            // look as though it were not being saved at all.
            if AppSettings.shared.enableOnLaunch && !self.isActive && !rescueAtLaunch
                && !AppSettings.shared.shaderDisabledForActiveTheme {
                let preset = self.currentPresetName ?? AppSettings.shared.defaultPreset
                let needsCapture = !Self.isLitePreset(preset) && !self.isWallpaperOnlyScope
                if !needsCapture || CGPreflightScreenCaptureAccess() {
                    self.toggleOverlay()
                }
            }
        }

        // Sparkle auto-updates (checks automatically on launch)

        // Virtual camera is started on-demand via menu, not at launch
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.setAccessibilityLabel("RetroMac")   // VoiceOver: a name, not "image"
        // The menu hangs on the icon only while it is open (`statusItemClicked`): hung there all
        // the time, the click that closed it opened it again 18 ms later (measured).
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        updateMenuBarIcon()
        rebuildMenu()
    }

    /// The menu-bar menu, rebuilt whenever what it shows changes; the one on screen stays put.
    private var statusMenu: NSMenu?
    /// The click that last closed the menu. If that same click also reaches the icon, it closes
    /// the menu and nothing more — told apart by the event itself, not by how soon it came.
    private var statusMenuClosedBy: TimeInterval = -1
    private weak var shownStatusMenu: NSMenu?

    @objc private func statusItemClicked() {
        guard let button = statusItem.button, let menu = statusMenu else { return }
        let click = NSApp.currentEvent?.timestamp ?? 0
        if AppSettings.shared.debugLogging { print("[Menu] icon click \(click) closedBy=\(statusMenuClosedBy)") }
        guard click != statusMenuClosedBy else { return }
        shownStatusMenu = menu
        // Hung on the icon just for this click, so macOS places it as its own (a pop-up placed
        // by hand opened scrolled under a notched menu bar), and taken off again when it closes.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - Dock Mode + Launcher

    /// Toggle the app between menu-bar-only (.accessory) and showing a Dock icon (.regular).
    func applyDockMode() {
        if AppSettings.shared.dockModeEnabled {
            NSApp.setActivationPolicy(.regular)
            updateDockIcon()
        } else {
            NSApp.setActivationPolicy(.accessory)
            LauncherController.shared.close()
            LauncherController.shared.closeWindow()
        }
    }

    /// Set the Dock icon to the active theme's icon (Dock Mode only); nil → default app icon.
    func updateDockIcon() {
        guard AppSettings.shared.dockModeEnabled else { return }
        if let url = ThemeManager.shared.activeTheme?.dockIconURL(),
           let img = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = img
        } else {
            NSApp.applicationIconImage = nil   // fall back to the bundled AppIcon
        }
    }

    /// Left-click on the Dock icon (no windows) → toggle the launcher window (movable).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if AppSettings.shared.dockModeEnabled {
            LauncherController.shared.toggleWindow()
        } else if !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
            // Opened again from Applications or Spotlight: the way in when the menu-bar icon
            // cannot be seen (a full menu bar, the notch, or hidden in System Settings). Not
            // `flag`: the theme's dock and desktop are windows too, so macOS always says yes.
            openSettings()
        }
        return true
    }

    /// The menu-bar icon is RetroMac's only door. macOS may not show it — a full menu bar, the
    /// notch, or the app switched off under System Settings ▸ Menu Bar — and then RetroMac
    /// seemed not to start at all. Once per launch it says so and offers a Dock icon instead.
    /// ponytail: "on screen" is the item's window being visible to the window server; an
    /// item drawn under the notch would still count.
    private func checkStatusItemShows() {
        // Not while the menu bar hides itself (a theme's, or the user's own): then the icon is
        // there, only out of sight until the pointer goes up. Nor under GEM, whose bar lies over it.
        let barHides = AppSettings.shared.hideMenuBar || (OriginalSettings.read("-g", "_HIHideMenuBar") as? Bool) == true
            || GEMDesktopController.isActiveTheme
        // Not under VoiceOver: its Screen Curtain leaves every window occluded, so the icon read
        // as missing while the blind tester was using it.
        // Nor in a screenshot run (RETROMAC_ONLY_APPS): the modal alert blocked its quit, and each
        // next theme started one more copy over it.
        guard ProcessInfo.processInfo.environment["RETROMAC_ONLY_APPS"] == nil,
              !AppSettings.shared.dockModeEnabled, !barHides, !NSWorkspace.shared.isVoiceOverEnabled,
              let window = statusItem?.button?.window else { return }
        let onScreen = window.occlusionState.contains(.visible)
            && NSScreen.screens.contains { $0.frame.intersects(window.frame) }
        guard !onScreen else { return }
        let alert = NSAlert()
        alert.messageText = L("RetroMac is running")
        alert.informativeText = L("macOS is not showing its icon in the menu bar — the menu bar may be full, or RetroMac is switched off under System Settings ▸ Menu Bar. Open RetroMac again from Applications to reach Settings, or give it a Dock icon.")
        alert.addButton(withTitle: L("Show in Dock"))
        alert.addButton(withTitle: L("Menu Bar Settings"))
        alert.addButton(withTitle: L("OK"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: AppSettings.shared.dockModeEnabled = true
        case .alertSecondButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        default: break
        }
    }

    /// Right-click on the Dock icon → a compact native menu (theme / shader / webcam / settings).
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard AppSettings.shared.dockModeEnabled else { return nil }
        let menu = NSMenu()

        let themeItem = NSMenuItem(title: L("Theme"), action: nil, keyEquivalent: "")
        let themeMenu = NSMenu()
        let active = ThemeManager.shared.activeTheme?.config.name
        for t in ThemeManager.shared.availableThemes {
            let mi = NSMenuItem(title: ThemeManager.displayName(for: t.config.name), action: #selector(selectTheme(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = t.config.name
            mi.state = (t.config.name == active) ? .on : .off
            themeMenu.addItem(mi)
        }
        themeItem.submenu = themeMenu
        menu.addItem(themeItem)
        let spaceItem = NSMenuItem(title: L("Theme Only on This Space"), action: #selector(toggleThemeOnThisSpace), keyEquivalent: "")
        spaceItem.target = self
        spaceItem.state = AppSettings.shared.themeOnChosenSpaces && ThemeSpaces.shared.showsThemeHere ? .on : .off
        menu.addItem(spaceItem)

        menu.addItem(.separator())
        let shader = NSMenuItem(title: L("Shader"), action: #selector(toggleOverlay), keyEquivalent: "")
        shader.target = self
        shader.state = isActive ? .on : .off
        menu.addItem(shader)
        let cam = NSMenuItem(title: L("Virtual Camera"), action: #selector(toggleVirtualCamera), keyEquivalent: "")
        cam.target = self
        cam.state = VirtualCameraManager.shared.isRunning ? .on : .off
        menu.addItem(cam)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: L("Settings…"), action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        return menu
    }

    // Internal entry points for the SwiftUI launcher (which lives in another file).
    func launcherActivateTheme(_ name: String) {
        let item = NSMenuItem(); item.representedObject = name
        selectTheme(item)
    }
    func launcherDisableTheme() { disableTheme() }

    /// Double-click on the floating launcher button: toggle the last-used theme. If a theme is
    /// currently active it turns Dock Mode off; otherwise it re-activates the theme ThemeManager
    /// still remembers (falling back to the first available theme on a fresh start).
    /// Flyout/menu "CRT Shader" = the whole-screen effect. Forces the scope to whole-screen so it
    /// can't get stuck on wallpaper after "Live Wallpaper" set `shaderWallpaperOnly = true`.
    func launcherToggleShader() {
        if isActive && !isWallpaperOnlyScope {
            disableAll()                                    // already whole-screen → off
            rememberShaderStateForActiveTheme(on: false)    // persist "off" per theme (flyout path)
            return
        }
        let wasActive = isActive
        AppSettings.shared.shaderWallpaperOnly = false   // posts .shaderScopeChanged
        // If wallpaper/Lite was running, the .shaderScopeChanged observer restarts it whole-screen;
        // otherwise nothing is running yet, so start it here.
        if !wasActive { startOverlay(mode: .fullScreen) }
        rememberShaderStateForActiveTheme(on: true)         // persist "on" per theme (flyout path)
    }
    func launcherOpenSettings() { openSettings() }
    func launcherSelectPreset(_ id: String) {
        let item = NSMenuItem(); item.representedObject = id
        selectPreset(item)
    }
    var launcherShaderActive: Bool { isActive }
    var launcherCurrentPreset: String { currentPresetName ?? AppSettings.shared.defaultPreset }

    /// The wallpaper-only ("Live Wallpaper") effect is currently running. Pro-gated.
    var launcherLiveWallpaperActive: Bool {
        isActive && AppSettings.shared.shaderWallpaperOnly && LicenseManager.shared.isLicensed
    }

    /// Flyout "Live Wallpaper" switch: run the shader on the wallpaper only (Pro). Toggling on
    /// sets the scope + starts it; toggling off stops the effect.
    func launcherToggleLiveWallpaper() {
        if launcherLiveWallpaperActive { disableAll(); return }
        guard LicenseManager.shared.isLicensed else { presentUnlockScreen(); return }
        let wasActive = isActive
        AppSettings.shared.shaderWallpaperOnly = true   // posts .shaderScopeChanged
        // If a whole-screen/Lite effect was running, the .shaderScopeChanged observer restarts
        // it in wallpaper scope; otherwise nothing is running yet, so start it here.
        if !wasActive {
            startWallpaperShader(presetID: currentPresetName ?? AppSettings.shared.defaultPreset)
        }
    }

    /// The menu-bar glyph as a template image (used by the floating launcher button).
    func menuBarIconImage(size: NSSize) -> NSImage {
        let icon = makeMenuBarIcon(size: size, active: isActive)
        icon.isTemplate = true
        return icon
    }

    private func updateMenuBarIcon() {
        guard let button = statusItem.button else { return }
        let icon = makeMenuBarIcon(size: NSSize(width: 18, height: 18), active: isActive)
        icon.isTemplate = true
        button.image = icon
        FloatingLauncherButton.shared.refreshIcon()
    }

    private func makeMenuBarIcon(size: NSSize, active: Bool = false) -> NSImage {
        let img = NSImage(size: size, flipped: false) { rect in
            let lw: CGFloat = 1.4

            // Body: rounded rectangle, leaving room for legs + antenna
            let bodyRect = NSRect(x: rect.minX + 1, y: rect.minY + 3, width: rect.width - 2, height: rect.height - 6)
            let body = NSBezierPath(roundedRect: bodyRect, xRadius: 2.5, yRadius: 2.5)
            body.lineWidth = lw
            NSColor.black.setStroke()
            body.stroke()

            // Screen area (left 70% of body)
            let screenW = bodyRect.width * 0.68
            let screenRect = NSRect(
                x: bodyRect.minX + 2,
                y: bodyRect.minY + 2,
                width: screenW,
                height: bodyRect.height - 4
            )
            let screen = NSBezierPath(roundedRect: screenRect, xRadius: 1.5, yRadius: 1.5)

            if active {
                // Filled screen = overlay is active
                NSColor.black.setFill()
                screen.fill()
                // Scanline hints
                NSColor.white.setStroke()
                let lineSpacing: CGFloat = 2.5
                var y = screenRect.minY + lineSpacing
                while y < screenRect.maxY - 1 {
                    let line = NSBezierPath()
                    line.move(to: NSPoint(x: screenRect.minX + 1, y: y))
                    line.line(to: NSPoint(x: screenRect.maxX - 1, y: y))
                    line.lineWidth = 0.5
                    line.stroke()
                    y += lineSpacing
                }
            } else {
                screen.lineWidth = lw
                NSColor.black.setStroke()
                screen.stroke()
            }

            // Two knobs on the right side
            let knobX = screenRect.maxX + (bodyRect.maxX - screenRect.maxX - 1) / 2
            let knobR: CGFloat = 1.3
            let knob1Center = NSPoint(x: knobX, y: bodyRect.midY + 2.5)
            let knob2Center = NSPoint(x: knobX, y: bodyRect.midY - 2.5)
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: knob1Center.x - knobR, y: knob1Center.y - knobR, width: knobR * 2, height: knobR * 2)).fill()
            NSBezierPath(ovalIn: NSRect(x: knob2Center.x - knobR, y: knob2Center.y - knobR, width: knobR * 2, height: knobR * 2)).fill()

            // V-antenna from top-right of body
            let antennaBase = NSPoint(x: bodyRect.maxX - 3, y: bodyRect.maxY)
            let antenna = NSBezierPath()
            antenna.move(to: antennaBase)
            antenna.line(to: NSPoint(x: antennaBase.x - 4, y: rect.maxY - 0.5))
            antenna.move(to: antennaBase)
            antenna.line(to: NSPoint(x: antennaBase.x + 2, y: rect.maxY - 0.5))
            antenna.lineWidth = lw
            antenna.stroke()

            // Two legs
            let legs = NSBezierPath()
            let legInset: CGFloat = 3.5
            legs.move(to: NSPoint(x: bodyRect.minX + legInset, y: bodyRect.minY))
            legs.line(to: NSPoint(x: bodyRect.minX + legInset - 1.5, y: rect.minY + 0.5))
            legs.move(to: NSPoint(x: bodyRect.maxX - legInset, y: bodyRect.minY))
            legs.line(to: NSPoint(x: bodyRect.maxX - legInset + 1.5, y: rect.minY + 0.5))
            legs.lineWidth = lw
            legs.stroke()

            return true
        }
        return img
    }

    /// macOS 27 no longer draws `NSMenuItem.image` (checked on a bare test menu, colour images
    /// too), so Themes, Crash Now and the rest lost their icons; drawn into the title they show.
    private func inlineIcons(_ menu: NSMenu) {
        guard #available(macOS 27, *) else { return }
        let font = NSFont.menuFont(ofSize: 0)
        for item in menu.items {
            if let sub = item.submenu { inlineIcons(sub) }
            guard item.view == nil, let img = item.image else { continue }
            // Templates take the text colour, resolved when drawn, so they follow dark mode.
            let icon = img.isTemplate ? NSImage(size: img.size, flipped: false) { r in
                img.draw(in: r); NSColor.labelColor.set(); r.fill(using: .sourceAtop); return true
            } : img
            let att = NSTextAttachment()
            att.image = icon
            let h: CGFloat = 15, w = img.size.height > 0 ? img.size.width * h / img.size.height : h
            att.bounds = NSRect(x: 0, y: -3, width: w, height: h)
            let title = NSMutableAttributedString(attachment: att)
            title.append(NSAttributedString(string: "  ", attributes: [.font: font]))
            let text = item.attributedTitle ?? NSAttributedString(string: item.title, attributes: [.font: font])
            title.append(text)
            // A paragraph takes its style from its first character: keep the value chips' tab stop.
            if text.length > 0, let para = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) {
                title.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: title.length))
            }
            item.attributedTitle = title
            item.image = nil
        }
    }

    private func sfIcon(_ name: String, scale: NSImage.SymbolScale = .medium) -> NSImage? {
        let config = NSImage.SymbolConfiguration(scale: scale)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    // MARK: - Menu Custom Views

    /// Header strip showing preset name, status, and gear button
    private final class MenuHeaderView: NSView {
        private let presetLabel = NSTextField(labelWithString: "")
        private let statusLabel = NSTextField(labelWithString: "")
        private let gearButton = NSImageView()
        private let quitButton = NSImageView()
        private let retroButton = NSImageView()
        private let floatButton = NSImageView()
        private let iconView = NSView()
        private let glowDot = NSView(frame: NSRect(x: 9, y: 9, width: 8, height: 8))
        private var onGear: (() -> Void)?
        private var onQuit: (() -> Void)?
        private var onRetro: (() -> Void)?
        private var onFloat: (() -> Void)?

        init(presetName: String, statusText: String, shaderOn: Bool, retroActive: Bool,
             onGear: @escaping () -> Void, onQuit: @escaping () -> Void,
             onRetro: @escaping () -> Void, onFloat: @escaping () -> Void) {
            self.onGear = onGear
            self.onQuit = onQuit
            self.onRetro = onRetro
            self.onFloat = onFloat
            super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 50))
            autoresizingMask = .width

            // Icon — rounded square with dark background
            iconView.frame = NSRect(x: 14, y: 12, width: 26, height: 26)
            iconView.wantsLayer = true
            iconView.layer?.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
            iconView.layer?.cornerRadius = 6
            addSubview(iconView)

            // Status dot in center
            glowDot.wantsLayer = true
            glowDot.layer?.cornerRadius = 4
            glowDot.layer?.shadowRadius = 4
            glowDot.layer?.shadowOpacity = 0.8
            glowDot.layer?.shadowOffset = .zero
            iconView.addSubview(glowDot)

            // Preset name
            presetLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            presetLabel.frame = NSRect(x: 48, y: 26, width: 180, height: 16)
            presetLabel.lineBreakMode = .byTruncatingTail
            addSubview(presetLabel)

            // Status line
            statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
            statusLabel.frame = NSRect(x: 48, y: 9, width: 180, height: 14)
            statusLabel.lineBreakMode = .byTruncatingTail
            addSubview(statusLabel)

            // Gear / quit / retro icons — far right. These use NSImageView, not
            // borderless NSButton: an image-only borderless button renders invisibly
            // inside a vibrant menu-item view on some setups (e.g. dark desktop on
            // Sequoia), while NSImageView honours contentTintColor reliably. Clicks are
            // dispatched from mouseUp(with:) below, mirroring MenuToggleRowView.
            let gearConfig = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
            gearButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: L("Settings"))?
                .withSymbolConfiguration(gearConfig)
            gearButton.contentTintColor = .secondaryLabelColor
            gearButton.toolTip = L("Settings")
            addSubview(gearButton)

            // Quit icon — left of the gear
            quitButton.image = NSImage(systemSymbolName: "power", accessibilityDescription: L("Quit RetroMac"))?
                .withSymbolConfiguration(gearConfig)
            quitButton.contentTintColor = .secondaryLabelColor
            quitButton.toolTip = L("Quit RetroMac")
            addSubview(quitButton)

            // Retro Mode toggle — left of quit (image + tint set in update())
            retroButton.toolTip = L("Favourite — your favourite look in one click, distractions hidden")
            addSubview(retroButton)

            // Floating launcher — left of Retro Mode. It used to be a line at the very bottom
            // of the menu, below the setup assistant, where it read as an afterthought rather
            // than as the always-there way back into RetroMac that it is.
            floatButton.toolTip = L("Floating launcher button")
            addSubview(floatButton)

            // Apply initial state
            update(shaderOn: shaderOn, presetName: presetName, statusText: statusText, retroActive: retroActive)
        }

        /// Update header in-place (while menu is open)
        func update(shaderOn: Bool, presetName: String, statusText: String, retroActive: Bool) {
            let retroConfig = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
            retroButton.image = NSImage(systemSymbolName: retroActive ? "wand.and.stars.inverse" : "wand.and.stars",
                                        accessibilityDescription: L("Favourite"))?.withSymbolConfiguration(retroConfig)
            retroButton.contentTintColor = retroActive ? .controlAccentColor : .secondaryLabelColor

            let floatOn = AppSettings.shared.floatingLauncherEnabled
            floatButton.image = NSImage(systemSymbolName: floatOn ? "circle.dashed.inset.filled" : "circle.dashed",
                                        accessibilityDescription: L("Floating launcher button"))?
                .withSymbolConfiguration(retroConfig)
            floatButton.contentTintColor = floatOn ? .controlAccentColor : .secondaryLabelColor

            let dotColor: NSColor = shaderOn
                ? NSColor(red: 0.2, green: 0.9, blue: 0.3, alpha: 1)
                : NSColor(red: 0.85, green: 0.25, blue: 0.2, alpha: 1)
            glowDot.layer?.backgroundColor = dotColor.cgColor
            glowDot.layer?.shadowColor = dotColor.cgColor

            presetLabel.stringValue = presetName
            presetLabel.textColor = shaderOn ? NSColor(red: 0.20, green: 0.45, blue: 0.22, alpha: 1) : .labelColor

            statusLabel.stringValue = statusText
            statusLabel.textColor = .secondaryLabelColor
        }

        override func layout() {
            super.layout()
            let gearSize: CGFloat = 24
            gearButton.frame = NSRect(x: bounds.width - gearSize - 12, y: 13, width: gearSize, height: gearSize)
            quitButton.frame = NSRect(x: bounds.width - gearSize * 2 - 16, y: 13, width: gearSize, height: gearSize)
            retroButton.frame = NSRect(x: bounds.width - gearSize * 3 - 20, y: 13, width: gearSize, height: gearSize)
            floatButton.frame = NSRect(x: bounds.width - gearSize * 4 - 24, y: 13, width: gearSize, height: gearSize)
            // Give the labels whatever is left, or the icons would run into the preset name.
            let textWidth = max(60, floatButton.frame.minX - 48 - 8)
            presetLabel.frame = NSRect(x: 48, y: 26, width: textWidth, height: 16)
            statusLabel.frame = NSRect(x: 48, y: 9, width: textWidth, height: 14)
        }

        required init?(coder: NSCoder) { fatalError() }

        /// The icons are NSImageViews, so route clicks here (same approach as
        /// MenuToggleRowView). Hit areas are padded since the icons are only 24×24.
        override func mouseUp(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            if gearButton.frame.insetBy(dx: -2, dy: -8).contains(p) { gearTapped() }
            else if quitButton.frame.insetBy(dx: -2, dy: -8).contains(p) { quitTapped() }
            else if retroButton.frame.insetBy(dx: -2, dy: -8).contains(p) { retroTapped() }
            else if floatButton.frame.insetBy(dx: -2, dy: -8).contains(p) { onFloat?() }
        }

        @objc private func gearTapped() {
            if let menu = enclosingMenuItem?.menu {
                menu.cancelTracking()
            }
            onGear?()
        }

        @objc private func quitTapped() {
            if let menu = enclosingMenuItem?.menu {
                menu.cancelTracking()
            }
            onQuit?()
        }

        @objc private func retroTapped() {
            if let menu = enclosingMenuItem?.menu {
                menu.cancelTracking()
            }
            onRetro?()
        }
    }

    /// Toggle row with SF Symbol, label, optional hotkey hint, and a custom green pill toggle
    private final class MenuToggleRowView: NSView {
        private let pillToggle: PillToggleView
        private var onToggle: (() -> Void)?
        private let highlightView = NSView()
        private var hotkeyField: NSTextField?

        private let label: String

        init(icon: String, label: String, hotkeyHint: String?, pill: PillToggleView, onToggle: @escaping () -> Void) {
            self.pillToggle = pill
            self.onToggle = onToggle
            self.label = L(label)
            super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
            autoresizingMask = .width

            // Highlight background (hidden by default)
            highlightView.wantsLayer = true
            highlightView.layer?.cornerRadius = 4
            highlightView.isHidden = true
            addSubview(highlightView)

            // Icon
            let iconImg = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            let iconConfig = NSImage.SymbolConfiguration(scale: .small)
            let iconView = NSImageView(image: iconImg?.withSymbolConfiguration(iconConfig) ?? NSImage())
            iconView.frame = NSRect(x: 14, y: 5, width: 16, height: 16)
            iconView.contentTintColor = .secondaryLabelColor
            addSubview(iconView)

            // Label
            let labelField = NSTextField(labelWithString: L(label))
            labelField.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            labelField.textColor = .labelColor
            labelField.frame = NSRect(x: 36, y: 5, width: 140, height: 16)
            addSubview(labelField)

            // Hotkey hint
            if let hint = hotkeyHint {
                let hf = NSTextField(labelWithString: hint)
                hf.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
                hf.textColor = .tertiaryLabelColor
                hf.alignment = .right
                addSubview(hf)
                hotkeyField = hf
            }

            addSubview(pillToggle)

            // Track mouse for hover
            updateTrackingAreas()
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let w = bounds.width
            // Position pill toggle at far right — pill is 36×18 (matches NSSwitch mini)
            let toggleW: CGFloat = 36
            let toggleH: CGFloat = 18
            let toggleX = w - toggleW - 12
            pillToggle.frame = NSRect(x: toggleX, y: (26 - toggleH) / 2, width: toggleW, height: toggleH)
            // Hotkey hint before toggle
            if let hf = hotkeyField {
                hf.frame = NSRect(x: toggleX - 52, y: 5, width: 44, height: 16)
            }
            // Highlight fill
            highlightView.frame = NSRect(x: 5, y: 1, width: w - 10, height: 24)
        }

        override func updateTrackingAreas() {
            for area in trackingAreas { removeTrackingArea(area) }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
        }

        override func mouseUp(with event: NSEvent) { toggle() }

        private func toggle() {
            pillToggle.toggle()
            onToggle?()
        }

        // One switch to VoiceOver, with its state: the row was a label and an unnamed picture,
        // so Virtual Camera, Retro Viewport and TV Tube never said whether they were on.
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
        override func accessibilitySubrole() -> NSAccessibility.Subrole? { .switch }
        override func accessibilityLabel() -> String? { label }
        override func accessibilityValue() -> Any? { pillToggle.isOn ? 1 : 0 }
        override func accessibilityChildren() -> [Any]? { [] }
        override func accessibilityPerformPress() -> Bool {
            toggle()
            NSAccessibility.post(element: self, notification: .valueChanged)
            return true
        }

        override func mouseEntered(with event: NSEvent) {
            highlightView.isHidden = false
            highlightView.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor
        }

        override func mouseExited(with event: NSEvent) {
            highlightView.isHidden = true
        }
    }

    /// A 36×18 pill-shaped toggle: green when on, gray when off, white knob.
    private final class PillToggleView: NSView {
        var isOn: Bool {
            didSet { needsDisplay = true }
        }

        init(isOn: Bool) {
            self.isOn = isOn
            super.init(frame: NSRect(x: 0, y: 0, width: 36, height: 18))
            wantsLayer = true
        }

        required init?(coder: NSCoder) { fatalError() }

        func toggle() {
            isOn.toggle()
        }

        override func draw(_ dirtyRect: NSRect) {
            let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)

            // Track color: green when on, gray when off
            let trackColor: NSColor = isOn
                ? NSColor(red: 0.20, green: 0.58, blue: 0.24, alpha: 1)  // phosphor green
                : NSColor(white: 0.72, alpha: 1)
            trackColor.setFill()
            path.fill()

            // Knob — white circle
            let knobDiameter: CGFloat = 14
            let knobY = (bounds.height - knobDiameter) / 2
            let knobX = isOn ? bounds.width - knobDiameter - 2 : CGFloat(2)
            let knobRect = NSRect(x: knobX, y: knobY, width: knobDiameter, height: knobDiameter)
            let knobPath = NSBezierPath(ovalIn: knobRect)
            NSColor.white.setFill()
            knobPath.fill()

            // Subtle shadow on knob
            NSColor(white: 0, alpha: 0.12).setStroke()
            knobPath.lineWidth = 0.5
            knobPath.stroke()
        }
    }

    // MARK: - Menu Builder Helpers

    /// Create an NSAttributedString with a label and right-aligned value chip
    private func menuTitle(_ label: String, value: String) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        let tabStop = NSTextTab(textAlignment: .right, location: 250)
        para.tabStops = [tabStop]

        let str = NSMutableAttributedString()
        str.append(NSAttributedString(
            string: L(label),
            attributes: [
                .font: NSFont.menuFont(ofSize: 14),
                .paragraphStyle: para,
            ]
        ))
        str.append(NSAttributedString(
            string: "\t\(value)",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: para,
            ]
        ))
        return str
    }

    /// Create a section header item (disabled, small-caps style)
    private func sectionLabel(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.attributedTitle = NSAttributedString(
            string: L(text),
            attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor.tertiaryLabelColor,
            ]
        )
        item.isEnabled = false
        return item
    }

    /// Look up preset display name by ID
    private func presetDisplayName(for id: String?) -> String {
        guard let id = id else { return "—" }
        if let preset = PresetRegistry.builtinPresets.first(where: { $0.id == id }) {
            return preset.displayName
        }
        if let preset = PresetRegistry.customPresets().first(where: { $0.id == id }) {
            return preset.displayName
        }
        return id
    }

    /// Get the current display name for the value chip
    private func currentDisplayName() -> String {
        let tid = AppSettings.shared.targetDisplayID
        if tid == 0 { return L("All") }
        for screen in NSScreen.screens {
            if screen.displayID == tid { return screen.localizedName }
        }
        return L("Unknown")
    }

    /// Get current bloom value string
    private func bloomValueString() -> String {
        let s = AppSettings.shared
        if !s.bloomEnabled { return L("Off") }
        return "\(Int(s.bloomIntensity * 100))%"
    }

    /// Get current vignette value string
    private func vignetteValueString() -> String {
        if currentVignetteIntensity < 0.01 { return L("Off") }
        return "\(Int(currentVignetteIntensity * 100))%"
    }

    /// Get current theme value string
    private func themeValueString() -> String {
        let s = AppSettings.shared
        if !s.dockEnabled { return L("Off") }
        // dockTheme stores the stable id — show the theme's display name instead.
        return ThemeManager.shared.theme(for: s.dockTheme)?.name ?? s.dockTheme
    }

    /// The menu-bar menu again, for state it shows that changed elsewhere (the Spaces ticks:
    /// without it "On This Space" kept its old tick, and a second try took the Space out again).
    func refreshStatusMenu() { rebuildMenu() }

    /// A theme opened from the Finder (double-click, or dropped on the app). Without this the
    /// declared document type only got macOS's "cannot open files in this format".
    func application(_ application: NSApplication, open urls: [URL]) {
        print("[Theme] Asked to open: \(urls.map(\.lastPathComponent))")
        for url in urls where url.isFileURL && ["retromactheme", "zip"].contains(url.pathExtension.lowercased()) {
            importThemeFile(url)
        }
        // PDFs from the Print dialog's PDF menu (or Open With): the dot-matrix printer, one after another.
        for pdf in urls where pdf.isFileURL && pdf.pathExtension.lowercased() == "pdf" { DotMatrixWindow.show(pdf: pdf) }
    }

    /// Install a theme file and show it in Settings ▸ Complete the look, whose Apply turns it on;
    /// say so when it fails.
    /// A .zip is unpacked off the main thread first: a theme with a long boot film no longer stalls
    /// the menus; installing it stays on the main thread with the rest of the theme state.
    func importThemeFile(_ url: URL) {
        let fail = { (error: Error) in
            let alert = NSAlert()
            alert.messageText = String(format: L("%@ could not be imported"), url.deletingPathExtension().lastPathComponent)
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        let install = { (bundle: URL) in
            do {
                LookSession.shared.open(themeID: try ThemeManager.shared.importTheme(from: bundle))
                self.settingsWindow.show()
            } catch { fail(error) }
        }
        guard url.pathExtension.lowercased() == "zip" else { install(url); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let unpacked = Result { try ThemeManager.unpack(url) }
            DispatchQueue.main.async {
                switch unpacked {
                case .success(let u): install(u.bundle); try? FileManager.default.removeItem(at: u.tmp)
                case .failure(let e): fail(e)
                }
            }
        }
    }

    private func rebuildMenu() {
        // Overlay/preset state has settled by the time the menu is rebuilt (incl. the
        // async full-overlay completion). Notify the flyout so its shader toggle and
        // preset dropdown reflect the real state even after async activation.
        NotificationCenter.default.post(name: .overlayStateChanged, object: nil)
        let menu = NSMenu()
        menu.autoenablesItems = false
        let settings = AppSettings.shared
        let lm = LicenseManager.shared
        let vcam = VirtualCameraManager.shared

        // ── Header strip ──
        let presetName = presetDisplayName(for: currentPresetName)
        let overlayStatus = isActive ? "Overlay on" : "Overlay off"
        let displayName = currentDisplayName()
        let statusText = "\(L(overlayStatus)) · \(displayName)"

        let headerView = MenuHeaderView(presetName: presetName, statusText: statusText, shaderOn: isActive, retroActive: retroModeActive, onGear: { [weak self] in
            self?.openSettings()
        }, onQuit: { [weak self] in
            self?.quitApp()
        }, onRetro: { [weak self] in
            self?.toggleRetroMode()
        }, onFloat: { [weak self] in
            self?.toggleFloatingLauncher()
            self?.updateMenuLive()
        })
        menuHeaderView = headerView
        let headerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        headerItem.view = headerView
        menu.addItem(headerItem)
        menu.addItem(NSMenuItem.separator())

        // ── Shader toggle (whole screen) ──
        let shaderPill = PillToggleView(isOn: isActive && !launcherLiveWallpaperActive)
        shaderPillToggle = shaderPill
        let shaderRow = MenuToggleRowView(
            icon: "power.circle",
            label: L("Shader"),
            hotkeyHint: "\u{21E7}\u{2318}R",
            pill: shaderPill
        ) { [weak self] in
            self?.launcherToggleShader()   // whole-screen (not scope-stuck on wallpaper)
            self?.updateMenuLive()
        }
        let shaderItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        shaderItem.view = shaderRow
        menu.addItem(shaderItem)

        // ── Live Wallpaper toggle (Pro) — run the filter on the wallpaper only ──
        let livePill = PillToggleView(isOn: launcherLiveWallpaperActive)
        liveWallpaperPillToggle = livePill
        let liveRow = MenuToggleRowView(
            icon: "photo.on.rectangle.angled",
            label: LicenseManager.shared.label("Live Wallpaper"),
            hotkeyHint: nil,
            pill: livePill
        ) { [weak self] in
            self?.launcherToggleLiveWallpaper()
            self?.updateMenuLive()
        }
        let liveItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        liveItem.view = liveRow
        menu.addItem(liveItem)

        // ── Virtual Camera toggle (Pro) ──
        let cameraPill = PillToggleView(isOn: vcam.isRunning || vcam.activationPending)
        cameraPillToggle = cameraPill
        let cameraRow = MenuToggleRowView(
            icon: "camera.fill",
            label: LicenseManager.shared.label("Virtual Camera"),
            hotkeyHint: nil,
            pill: cameraPill
        ) { [weak self] in
            self?.toggleVirtualCamera()
            self?.updateMenuLive()
        }
        let cameraItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        cameraItem.view = cameraRow
        menu.addItem(cameraItem)

        // ── Retro Viewport toggle ──
        let viewportPill = PillToggleView(isOn: retroViewport.isActive)
        viewportPillToggle = viewportPill
        let viewportRow = MenuToggleRowView(
            icon: "viewfinder",
            label: L("Retro Viewport"),
            hotkeyHint: nil,
            pill: viewportPill
        ) { [weak self] in
            self?.toggleViewport()
            self?.updateMenuLive()
        }
        let viewportToggleItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        viewportToggleItem.view = viewportRow
        menu.addItem(viewportToggleItem)

        // ── TV Tube toggle ──
        let tubePill = PillToggleView(isOn: tvBrowser.isOpen)
        let tubeRow = MenuToggleRowView(
            icon: "tv",
            label: L("TV"),
            hotkeyHint: nil,
            pill: tubePill
        ) { [weak self] in
            self?.toggleTubeMode()
            self?.updateMenuLive()
        }
        let tubeToggleItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        tubeToggleItem.view = tubeRow
        menu.addItem(tubeToggleItem)

        // Window borders live in Settings ▸ Complete the look and nowhere else. A switch that exists in
        // two places is a switch that eventually disagrees with itself.

        // Where the effect is drawn. Both entries are listed and the active one is ticked:
        // only the window entry existed, so once a customer had picked a window there was no
        // visible way back to the whole screen, and nothing said which mode they were in.
        let isWindowMode: Bool
        if case .singleWindow = overlayController?.captureMode { isWindowMode = true } else { isWindowMode = false }

        // One switch instead of two entries. Full screen is what the effect does unless told
        // otherwise, so it does not need a line of its own; turning this off IS "apply to full
        // screen", and the switch says which of the two you are in without having to read a tick
        // on the other line.
        let windowPill = PillToggleView(isOn: isActive && isWindowMode)
        let windowRow = MenuToggleRowView(
            icon: "macwindow",
            label: L("Apply to Window"),
            hotkeyHint: nil,
            pill: windowPill
        ) { [weak self] in
            guard let self else { return }
            if isWindowMode { self.applyFullScreen() } else { self.pickWindowVisual() }
        }
        let windowItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        windowItem.view = windowRow
        menu.addItem(windowItem)

        // ── PRESETS section ──
        menu.addItem(sectionLabel("PRESETS"))

        // Shader Presets submenu
        let presetsItem = NSMenuItem(title: L("Shader Presets"), action: nil, keyEquivalent: "")
        presetsItem.image = sfIcon("slider.horizontal.3")
        presetsItem.attributedTitle = menuTitle("Shader Presets", value: presetName)
        let presetsMenu = NSMenu()

        // Monochrome lock icon for premium presets
        let lockIcon = sfIcon("lock.fill", scale: .small)

        // Without Screen Recording only the Lite presets (and the wallpaper scope, which
        // never captures the screen) can run: the full shaders are shown but greyed, with
        // one line saying why, instead of being picked and failing.
        let captureMissing = !CGPreflightScreenCaptureAccess() && !isWallpaperOnlyScope

        // Basic (Free) — quick-access folder with all free presets + Surprise
        let basicItem = NSMenuItem(title: L("Basic (Free)"), action: nil, keyEquivalent: "")
        basicItem.image = sfIcon("star.circle")
        let basicMenu = NSMenu()
        basicMenu.autoenablesItems = false

        let surpriseItem = NSMenuItem(title: L("Surprise!"), action: #selector(selectSurprisePreset), keyEquivalent: "")
        surpriseItem.target = self
        surpriseItem.image = sfIcon("dice")
        surpriseItem.isEnabled = !captureMissing
        basicMenu.addItem(surpriseItem)
        basicMenu.addItem(NSMenuItem.separator())

        let allBuiltin = PresetRegistry.builtinPresets
        let byName: (PresetInfo, PresetInfo) -> Bool = { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        for preset in allBuiltin.filter({ LicenseManager.freePresetIDs.contains($0.id) }).sorted(by: byName) {
            let item = NSMenuItem(title: preset.displayName, action: #selector(selectPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.id
            item.isEnabled = !captureMissing || Self.isLitePreset(preset.id)
            if preset.id == currentPresetName { item.state = .on }
            basicMenu.addItem(item)
        }
        basicItem.submenu = basicMenu
        if allBuiltin.filter({ LicenseManager.freePresetIDs.contains($0.id) }).contains(where: { $0.id == currentPresetName }) {
            basicItem.state = .mixed
        }
        presetsMenu.addItem(basicItem)

        // "Lite (Permission free)" — directly under Free, ABOVE the divider, with its own icon.
        if let liteEntry = PresetRegistry.categorizedPresets.first(where: { $0.0 == .lite }) {
            let catItem = NSMenuItem(title: L(liteEntry.0.rawValue), action: nil, keyEquivalent: "")
            catItem.image = sfIcon("bolt.fill")
            let catMenu = NSMenu()
            for preset in liteEntry.1.sorted(by: byName) {
                let item = NSMenuItem(title: preset.displayName, action: #selector(selectPreset(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = preset.id
                if preset.id == currentPresetName { item.state = .on }
                catMenu.addItem(item)
            }
            catItem.submenu = catMenu
            if liteEntry.1.contains(where: { $0.id == currentPresetName }) { catItem.state = .mixed }
            presetsMenu.addItem(catItem)
        }
        presetsMenu.addItem(NSMenuItem.separator())

        if captureMissing {
            let note = NSMenuItem(title: L("Full shaders need Screen Recording (General)"), action: nil, keyEquivalent: "")
            note.isEnabled = false
            presetsMenu.addItem(note)
        }

        // Category submenus (alphabetical within each; Lite already shown above the divider)
        for (category, presets) in PresetRegistry.categorizedPresets where category != .lite {
            let catItem = NSMenuItem(title: L(category.rawValue), action: nil, keyEquivalent: "")
            let catMenu = NSMenu()
            catMenu.autoenablesItems = false
            for preset in presets.sorted(by: byName) {
                let isFree = LicenseManager.freePresetIDs.contains(preset.id)
                let locked = !isFree && !lm.hasAllPresets
                let item = NSMenuItem(title: preset.displayName, action: #selector(selectPreset(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = preset.id
                item.isEnabled = !captureMissing
                if preset.id == currentPresetName { item.state = .on }
                if locked { item.image = lockIcon }
                if preset.id == BeamSim.presetID, let blocker = beamSimBlocker {
                    item.isEnabled = false
                    if #available(macOS 14.4, *) { item.subtitle = blocker } else { item.toolTip = blocker }
                }
                catMenu.addItem(item)
            }
            catItem.submenu = catMenu
            if presets.contains(where: { $0.id == currentPresetName }) {
                catItem.state = .mixed
            }
            presetsMenu.addItem(catItem)
        }
        let custom = PresetRegistry.customPresets()
        if !custom.isEmpty {
            presetsMenu.addItem(NSMenuItem.separator())
            let catItem = NSMenuItem(title: L("Custom"), action: nil, keyEquivalent: "")
            let catMenu = NSMenu()
            catMenu.autoenablesItems = false
            for preset in custom {
                let item = NSMenuItem(title: preset.displayName, action: #selector(selectPreset(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = preset.id
                item.isEnabled = !captureMissing
                if preset.id == currentPresetName { item.state = .on }
                catMenu.addItem(item)
            }
            catItem.submenu = catMenu
            presetsMenu.addItem(catItem)
        }
        presetsItem.submenu = presetsMenu
        menu.addItem(presetsItem)

        // ── Shader Options submenu (Intensity / Vignette / Bloom) ──
        let shaderOptionsItem = NSMenuItem(title: L("Shader Options"), action: nil, keyEquivalent: "")
        shaderOptionsItem.image = sfIcon("slider.horizontal.3")
        let shaderOptionsMenu = NSMenu()
        shaderOptionsItem.submenu = shaderOptionsMenu
        menu.addItem(shaderOptionsItem)

        // Intensity submenu with value chip
        let intensityItem = NSMenuItem(title: L("Intensity"), action: nil, keyEquivalent: "")
        intensityItem.image = sfIcon("sun.max")
        intensityItem.title = String(format: L("Intensity — %d%%"), Int(currentIntensity * 100))
        let intensityMenu = NSMenu()
        for pct in stride(from: 10, through: 100, by: 10) {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(setIntensity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = pct
            if abs(Float(pct) / 100.0 - currentIntensity) < 0.01 { item.state = .on }
            intensityMenu.addItem(item)
        }
        intensityItem.submenu = intensityMenu
        shaderOptionsMenu.addItem(intensityItem)

        // Vignette submenu with value chip (disabled for Lite presets)
        let isLitePreset = Self.isLitePreset(currentPresetName)
        let vignetteItem = NSMenuItem(title: L("Vignette"), action: nil, keyEquivalent: "")
        vignetteItem.image = sfIcon("circle.circle")
        vignetteItem.title = String(format: L("Vignette — %@"), isLitePreset ? L("n/a") : vignetteValueString())
        vignetteItem.isEnabled = !isLitePreset
        let vignetteMenu = NSMenu()
        let vigOff = NSMenuItem(title: L("Off"), action: #selector(setVignette(_:)), keyEquivalent: "")
        vigOff.target = self
        vigOff.tag = 0
        if currentVignetteIntensity < 0.01 { vigOff.state = .on }
        vignetteMenu.addItem(vigOff)
        for pct in stride(from: 20, through: 100, by: 20) {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(setVignette(_:)), keyEquivalent: "")
            item.target = self
            item.tag = pct
            if abs(Float(pct) / 100.0 - currentVignetteIntensity) < 0.01 { item.state = .on }
            vignetteMenu.addItem(item)
        }
        vignetteItem.submenu = vignetteMenu
        shaderOptionsMenu.addItem(vignetteItem)

        // Bloom submenu with value chip (disabled for Lite presets)
        let bloomItem = NSMenuItem(title: L("Bloom"), action: nil, keyEquivalent: "")
        bloomItem.image = sfIcon("sparkles")
        bloomItem.title = String(format: L("Bloom — %@"), isLitePreset ? L("n/a") : bloomValueString())
        bloomItem.isEnabled = !isLitePreset
        let bloomMenu = NSMenu()

        let bloomToggle = NSMenuItem(
            title: settings.bloomEnabled ? "\u{2713} " + L("Enabled") : L("Off"),
            action: #selector(toggleBloom),
            keyEquivalent: ""
        )
        bloomToggle.target = self
        bloomMenu.addItem(bloomToggle)
        bloomMenu.addItem(.separator())

        for pct in [10, 20, 30, 50, 75, 100] {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(setBloomIntensity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = pct
            if settings.bloomEnabled && abs(Float(pct) / 100.0 - settings.bloomIntensity) < 0.01 {
                item.state = .on
            }
            bloomMenu.addItem(item)
        }
        bloomItem.submenu = bloomMenu
        shaderOptionsMenu.addItem(bloomItem)

        // Phosphor afterglow — persistence across frames (renderer feature, not a shader preset)
        let phosItem = NSMenuItem(title: L("Phosphor Glow"), action: nil, keyEquivalent: "")
        phosItem.image = sfIcon("light.max")
        phosItem.title = String(format: L("Phosphor Glow — %@"), isLitePreset ? L("n/a") : phosphorValueString())
        phosItem.isEnabled = !isLitePreset
        let phosMenu = NSMenu()
        let phosOff = NSMenuItem(title: settings.phosphorPersistence <= 0.001 ? "\u{2713} " + L("Off") : L("Off"),
                                 action: #selector(setPhosphorPersistence(_:)), keyEquivalent: "")
        phosOff.target = self; phosOff.tag = 0
        phosMenu.addItem(phosOff)
        phosMenu.addItem(.separator())
        for pct in [15, 30, 50, 75, 100] {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(setPhosphorPersistence(_:)), keyEquivalent: "")
            item.target = self
            item.tag = pct
            if abs(Float(pct) / 100.0 - settings.phosphorPersistence) < 0.01 { item.state = .on }
            phosMenu.addItem(item)
        }
        phosItem.submenu = phosMenu
        shaderOptionsMenu.addItem(phosItem)

        menu.addItem(NSMenuItem.separator())

        // ── RETROMAC section ──
        menu.addItem(sectionLabel("RETROMAC"))

        // Themes submenu with value chip
        let themesItem = NSMenuItem(title: L("Themes"), action: nil, keyEquivalent: "")
        themesItem.image = MenuPixelIcons.themes
        themesItem.attributedTitle = menuTitle("Themes", value: themeValueString())
        let themesMenu = NSMenu()
        let dockOn = AppSettings.shared.dockEnabled
        let currentTheme = AppSettings.shared.dockTheme

        for category in ThemeManager.categories {
            let inCategory = ThemeManager.shared.availableThemes.filter { ThemeManager.category(of: $0) == category }
            guard !inCategory.isEmpty else { continue }
            // Each category is its own submenu entry.
            let catItem = NSMenuItem(title: L(category), action: nil, keyEquivalent: "")
            let catMenu = NSMenu()
            for theme in ThemeManager.byAge(inCategory) {
                // A "100 %" Apple or Windows theme wears its family's logo instead of the 💯.
                let logo = ThemeManager.familyLogo(for: theme)
                let item = NSMenuItem(title: ThemeManager.displayName(for: theme.name, marker: logo == nil),
                                      action: #selector(selectTheme(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = theme.name
                item.image = logo
                if dockOn && theme.stableID == currentTheme { item.state = .on }
                catMenu.addItem(item)
            }
            catItem.submenu = catMenu
            themesMenu.addItem(catItem)
        }
        // Where the theme shows: on every Space, or only on the ones ticked here.
        themesMenu.addItem(.separator())
        let s = AppSettings.shared
        let allSpaces = NSMenuItem(title: L("On All Spaces"), action: #selector(themeOnAllSpaces), keyEquivalent: "")
        allSpaces.target = self
        allSpaces.state = s.themeOnChosenSpaces ? .off : .on
        themesMenu.addItem(allSpaces)
        let thisSpace = NSMenuItem(title: L("On This Space"), action: #selector(toggleThemeOnThisSpace), keyEquivalent: "")
        thisSpace.target = self
        thisSpace.state = s.themeOnChosenSpaces && ThemeSpaces.shared.showsThemeHere ? .on : .off
        thisSpace.isEnabled = ThemeSpaces.currentSpace != nil
        themesMenu.addItem(thisSpace)
        themesMenu.addItem(.separator())
        let offItem = NSMenuItem(title: L("Off"), action: #selector(disableTheme), keyEquivalent: "")
        offItem.target = self
        if !dockOn { offItem.state = .on }
        themesMenu.addItem(offItem)
        themesItem.submenu = themesMenu
        menu.addItem(themesItem)

        // (Television submenu removed — channels live in the TV Tube toggle + its
        // right-click menu; the dock/start-menu entries start the Tube directly.)

        // Crash now — where a demo can reach it without opening Settings. Only offered when the
        // active theme has crashes, and locked like every other paid feature.
        if CrashEra.current() != nil {
            let crashItem = NSMenuItem(title: LicenseManager.shared.label("Crash Now"),
                                       action: #selector(crashNow), keyEquivalent: "")
            crashItem.target = self
            crashItem.image = sfIcon("exclamationmark.triangle")
            menu.addItem(crashItem)
        }

        // Imported ROMs are a different thing from the Library — the user's own files, played
        // through RetroArch — so they keep their own submenu, and only when there are any.
        let romEntries = ROMLibrary.shared.entries
        if !romEntries.isEmpty {
            let retroItem = NSMenuItem(title: L("Retro Games"), action: nil, keyEquivalent: "")
            retroItem.image = sfIcon("gamecontroller.fill")
            let retroMenu = NSMenu()
            for rom in romEntries.prefix(15) {
                let romItem = NSMenuItem(
                    title: "\(rom.displayName)  (\(rom.system.shortName))",
                    action: #selector(launchRetroGame(_:)),
                    keyEquivalent: ""
                )
                romItem.target = self
                romItem.representedObject = rom.id
                romItem.image = sfIcon(rom.system.sfSymbol)
                romItem.isEnabled = rom.system.emulator.isInstalled
                retroMenu.addItem(romItem)
            }
            retroItem.submenu = retroMenu
            menu.addItem(retroItem)
        }

        let hubItem = NSMenuItem(title: "RetroHub\u{2026}", action: #selector(openGameLibrary), keyEquivalent: "")
        hubItem.target = self
        hubItem.image = MenuPixelIcons.retroHub
        menu.addItem(hubItem)

        menu.addItem(NSMenuItem.separator())

        // Display submenu with value chip
        let displayItem = NSMenuItem(title: L("Display"), action: nil, keyEquivalent: "")
        displayItem.image = sfIcon("display")
        displayItem.attributedTitle = menuTitle("Display", value: currentDisplayName())
        let displayMenu = NSMenu()
        let allDisplays = NSMenuItem(title: L("All Displays"), action: #selector(selectDisplay(_:)), keyEquivalent: "")
        allDisplays.target = self
        allDisplays.tag = 0
        if settings.targetDisplayID == 0 { allDisplays.state = .on }
        displayMenu.addItem(allDisplays)
        displayMenu.addItem(NSMenuItem.separator())
        for screen in NSScreen.screens {
            let displayID = screen.displayID
            let name = screen.localizedName
            let item = NSMenuItem(title: name, action: #selector(selectDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(displayID)
            if displayID == settings.targetDisplayID { item.state = .on }
            displayMenu.addItem(item)
        }
        displayItem.submenu = displayMenu

        // More: what is used now and then, out of the way of the everyday switches.
        let moreItem = NSMenuItem(title: L("More"), action: nil, keyEquivalent: "")
        moreItem.image = sfIcon("ellipsis.circle")
        let moreMenu = NSMenu()
        moreMenu.autoenablesItems = false
        let dockOnlyItem = NSMenuItem(title: L("Dock Only"), action: #selector(toggleDockOnly), keyEquivalent: "")
        dockOnlyItem.target = self
        dockOnlyItem.state = settings.dockOnly ? .on : .off
        dockOnlyItem.toolTip = L("Restyle the Dock, not the whole system")
        dockOnlyItem.image = sfIcon("dock.rectangle")
        moreMenu.addItem(displayItem)
        let wizardItem = NSMenuItem(title: L("Setup Assistant\u{2026}"), action: #selector(openSetupWizard), keyEquivalent: "")
        wizardItem.target = self
        // Not the wand: that is Retro Mode / favourite, up in the header.
        wizardItem.image = sfIcon("checklist")
        moreMenu.addItem(wizardItem)
        // The virtual floppy: one window with the drive and the box of disks.
        let floppyItem = NSMenuItem(title: L("3.5\" Floppy Emulator") + "\u{2026}", action: #selector(openDiskBox), keyEquivalent: "")
        floppyItem.target = self
        floppyItem.image = sfIcon("externaldrive")
        moreMenu.addItem(floppyItem)
        let printerItem = NSMenuItem(title: LicenseManager.shared.label("Dot Matrix Printer") + "\u{2026}", action: #selector(openDotMatrix), keyEquivalent: "")
        printerItem.target = self
        printerItem.image = sfIcon("printer.dotmatrix")
        moreMenu.addItem(printerItem)
        moreMenu.addItem(NSMenuItem.separator())
        // What changes the desktop (and restarts the Finder) at the end, never first: VoiceOver
        // opened More with Quick Nav on Dock Only and set it off with the first arrow key.
        moreMenu.addItem(dockOnlyItem)
        let rescueItem = NSMenuItem(title: L("Rescue Desktop"), action: #selector(rescueDesktop), keyEquivalent: "")
        rescueItem.target = self
        rescueItem.image = sfIcon("lifepreserver")
        moreMenu.addItem(rescueItem)
        // Under VoiceOver the entries stand in the menu itself: in the submenu an arrow
        // key read one entry and closed the menu, so More could not be used at all.
        if NSWorkspace.shared.isVoiceOverEnabled {
            for item in moreMenu.items { moreMenu.removeItem(item); menu.addItem(item) }
        } else {
            moreItem.submenu = moreMenu
            menu.addItem(moreItem)
        }

        // Quit moved to a power symbol in the header; Reset Permissions moved to Settings.
        inlineIcons(menu)
        menu.delegate = self
        statusMenu = menu
        // Under VoiceOver the menu hangs on the icon for good, as before 3.0: popped up from the
        // icon's action, VoiceOver saw a plain button, the menu never reached it and the focus
        // fell to RetroMac's Apple menu or desktop. The 18 ms reopen is a mouse matter only.
        if NSWorkspace.shared.isVoiceOverEnabled {
            statusItem.menu = menu
        } else if shownStatusMenu == nil {
            statusItem.menu = nil
        }
    }

    /// Reset this app's Screen Recording + Camera TCC grants, then point the user at the
    /// right System Settings panes. Useful after a rare update where macOS invalidates a
    /// grant — gives a clean path back into the permission prompts.
    @objc func resetPermissions() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.retromac.app"
        for service in ["ScreenCapture", "Camera"] {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            proc.arguments = ["reset", service, bundleID]
            try? proc.run()
            proc.waitUntilExit()
        }
        let alert = NSAlert()
        alert.messageText = L("Permissions reset")
        alert.informativeText = L("Screen Recording and Camera permissions for RetroMac were reset.\n\nQuit and reopen RetroMac, then allow them again when prompted (or enable them in System Settings).")
        alert.addButton(withTitle: L("Open Screen Recording"))
        alert.addButton(withTitle: L("Open Camera"))
        alert.addButton(withTitle: L("Later"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) }
        case .alertSecondButtonReturn:
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(u) }
        default: break
        }
    }

    /// Update the live menu views in-place (header dot/text + pill toggles) without rebuilding the menu.
    /// Called from toggle actions so the currently-visible menu popup reflects the new state immediately.
    private func updateMenuLive() {
        let presetName = presetDisplayName(for: currentPresetName)
        let overlayStatus = isActive ? "Overlay on" : "Overlay off"
        let displayName = currentDisplayName()
        let statusText = "\(L(overlayStatus)) · \(displayName)"

        menuHeaderView?.update(shaderOn: isActive, presetName: presetName, statusText: statusText, retroActive: retroModeActive)
        shaderPillToggle?.isOn = isActive && !launcherLiveWallpaperActive
        liveWallpaperPillToggle?.isOn = launcherLiveWallpaperActive
        cameraPillToggle?.isOn = VirtualCameraManager.shared.isRunning || VirtualCameraManager.shared.activationPending
        viewportPillToggle?.isOn = retroViewport.isActive
    }

    // MARK: - Carbon Global Hotkey

    // Hotkey IDs: signature "RMAC", different id per action
    private let hotkeySignature = OSType(0x524D4143) // "RMAC"

    func registerHotkey() {
        unregisterHotkey()

        let settings = AppSettings.shared

        // 1. Toggle overlay hotkey (id: 1) — require at least one system modifier
        if settings.hotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 1)
            if RegisterEventHotKey(settings.hotkeyCode, settings.hotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                hotKeyRef = ref
            }
        }

        // 2. Screenshot with shader hotkey (id: 6) — require at least one system modifier
        if settings.screenshotHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 6)
            if RegisterEventHotKey(settings.screenshotHotkeyCode, settings.screenshotHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                screenshotHotKeyRef = ref
            }
        }

        // 3. Toggle system menu bar hotkey (id: 7) — require at least one system modifier
        if settings.menuBarToggleHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 7)
            if RegisterEventHotKey(settings.menuBarToggleHotkeyCode, settings.menuBarToggleHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                menuBarHotKeyRef = ref
            }
        }

        // 4. Dashboard layer (id: 8) — require at least one system modifier
        if settings.dashboardHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 8)
            if RegisterEventHotKey(settings.dashboardHotkeyCode, settings.dashboardHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                dashboardHotKeyRef = ref
            }
        }

        // 5. Exposé, all windows (id: 9) and the frontmost app's windows (id: 10)
        if settings.exposeHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 9)
            if RegisterEventHotKey(settings.exposeHotkeyCode, settings.exposeHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                exposeHotKeyRef = ref
            }
        }
        if settings.exposeAppHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 10)
            if RegisterEventHotKey(settings.exposeAppHotkeyCode, settings.exposeAppHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                exposeAppHotKeyRef = ref
            }
        }
        if settings.exposeDesktopHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 14)
            if RegisterEventHotKey(settings.exposeDesktopHotkeyCode, settings.exposeDesktopHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                exposeDesktopHotKeyRef = ref
            }
        }

        // 6. Rescue Desktop (id: 11). A combination another app holds is said so in Settings
        //    ▸ Shortcuts rather than taken over (RET-02).
        DesktopRescue.hotkeyRegistered = true
        if settings.rescueHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 11)
            if RegisterEventHotKey(settings.rescueHotkeyCode, settings.rescueHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                rescueHotKeyRef = ref
            } else {
                DesktopRescue.hotkeyRegistered = false
            }
        }

        // 7. Keyboard access: the theme's main menu (id: 12) and the dock focus (id: 13).
        if settings.launcherHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 12)
            if RegisterEventHotKey(settings.launcherHotkeyCode, settings.launcherHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                launcherHotKeyRef = ref
            }
        }
        if settings.dockFocusHotkeyModifiers != 0 {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: hotkeySignature, id: 13)
            if RegisterEventHotKey(settings.dockFocusHotkeyCode, settings.dockFocusHotkeyModifiers,
                                   hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
                dockFocusHotKeyRef = ref
            }
        }

        // Install event handler (once)
        if eventHandlerRef == nil {
            var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(
                GetApplicationEventTarget(),
                { (_, event, userData) -> OSStatus in
                    guard let userData = userData, let event = event else { return OSStatus(eventNotHandledErr) }
                    let d = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
                    var hkID = EventHotKeyID()
                    GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &hkID)
                    switch hkID.id {
                    case 1: DispatchQueue.main.async {
                        // Said out loud: the shortcut changes nothing VoiceOver could see.
                        let on = !d.isActive
                        d.toggleOverlay()
                        MenuKeyboard.announce(L(on ? "Shader on" : "Shader off"))
                    }
                    case 6: DispatchQueue.main.async { d.captureScreenshotWithShader() }
                    case 7: DispatchQueue.main.async { d.toggleMenuBar() }
                    case 8: DispatchQueue.main.async { DashboardController.shared.toggle() }
                    case 9: DispatchQueue.main.async { ExposeController.shared.toggle(.allWindows) }
                    case 10: DispatchQueue.main.async { ExposeController.shared.toggle(.applicationWindows) }
                    case 11: DispatchQueue.main.async { DesktopRescue.shared.run() }
                    case 12: DispatchQueue.main.async { ThemeLauncher.open() }
                    case 13: DispatchQueue.main.async { KeyboardFocus.shared.toggle() }
                    case 14: DispatchQueue.main.async { DockView.toggleShowDesktop() }
                    default: return OSStatus(eventNotHandledErr)
                    }
                    return noErr
                },
                1, &eventSpec, selfPtr, &eventHandlerRef
            )
        }
    }

    private func unregisterHotkey() {
        for ref in [launcherHotKeyRef, dockFocusHotKeyRef].compactMap({ $0 }) { UnregisterEventHotKey(ref) }
        launcherHotKeyRef = nil
        dockFocusHotKeyRef = nil
        if let ref = rescueHotKeyRef {
            UnregisterEventHotKey(ref)
            rescueHotKeyRef = nil
        }
        if let ref = exposeHotKeyRef {
            UnregisterEventHotKey(ref)
            exposeHotKeyRef = nil
        }
        if let ref = exposeAppHotKeyRef {
            UnregisterEventHotKey(ref)
            exposeAppHotKeyRef = nil
        }
        if let ref = exposeDesktopHotKeyRef {
            UnregisterEventHotKey(ref)
            exposeDesktopHotKeyRef = nil
        }
        if let ref = dashboardHotKeyRef {
            UnregisterEventHotKey(ref)
            dashboardHotKeyRef = nil
        }
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let ref = screenshotHotKeyRef {
            UnregisterEventHotKey(ref)
            screenshotHotKeyRef = nil
        }
        if let ref = menuBarHotKeyRef {
            UnregisterEventHotKey(ref)
            menuBarHotKeyRef = nil
        }
    }

    /// Global hotkey: toggle the system menu bar auto-hide on/off.
    func toggleMenuBar() {
        menuBarHiddenByHotkey.toggle()
        if menuBarHiddenByHotkey { SystemUIHelper.setMenuBarAutoHide(true) } else { SystemUIHelper.restoreMenuBarAutoHide() }
    }

    // MARK: - Per-App Launch Observer

    private func startAppLaunchObserver() {
        let ws = NSWorkspace.shared
        appLaunchObserver = ws.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            self?.handleAppLaunch(notification)
        }
        appTerminateObserver = ws.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            self?.handleAppTerminate(notification)
        }
    }

    private func handleAppLaunch(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = app.bundleIdentifier,
              let preset = AppSettings.shared.presetForApp(bundleID: bundleID) else { return }

        print("[RetroMac] Per-app trigger: \(bundleID) launched → \(preset)")

        // Wait for the app's window to appear, then apply overlay
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self else { return }
            self.applyOverlayToApp(bundleID: bundleID, presetName: preset)
        }
    }

    private func handleAppTerminate(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let bundleID = app.bundleIdentifier else { return }

        if perAppBundleID == bundleID {
            print("[RetroMac] Per-app trigger: \(bundleID) terminated → disableAll")
            disableAll()
        }
    }

    private func applyOverlayToApp(bundleID: String, presetName: String) {
        Task {
            do {
                let windows = try await ScreenCaptureManager.listWindows()
                guard let targetWindow = windows.first(where: {
                    $0.owningApplication?.bundleIdentifier == bundleID
                }) else {
                    print("[RetroMac] Per-app: no window found for \(bundleID)")
                    return
                }
                let appName = targetWindow.owningApplication?.applicationName ?? bundleID
                print("[RetroMac] Per-app: applying \(presetName) to \(appName)")
                await MainActor.run {
                    self.currentPresetName = presetName
                    self.perAppBundleID = bundleID
                    self.startOverlay(mode: .singleWindow(targetWindow))
                }
            } catch {
                print("[RetroMac] Per-app error: \(error)")
            }
        }
    }

    // MARK: - Sleep / Lock Observer

    private func startSleepObserver() {
        let ws = NSWorkspace.shared

        sleepObserver = ws.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.handleSleep()
        }

        lockObserver = ws.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.handleSleep()
        }

        wakeObserver = ws.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            self?.handleWake()
        }

        // The displays asleep while the Mac is not, the lock screen, and coming back to this
        // session: the shader is off behind each and comes back after (if set to resume), so it
        // never captures a screen nobody sees.
        let wsn = ws.notificationCenter, dist = DistributedNotificationCenter.default()
        moreSleepObservers = [
            wsn.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.handleSleep() },
            wsn.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.handleWake() },
            wsn.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.handleWake() },
            dist.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                self?.screenLocked = true
                self?.handleSleep()
            },
            dist.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                self?.screenLocked = false
                self?.handleWake()
            },
        ]
    }

    /// ThemeSpaces: the shader is off on a Space without the theme and back on one with it.
    private var pausedForSpace = false
    func setEffectPausedForSpace(_ paused: Bool) {
        if paused {
            guard isActive else { return }
            pausedForSpace = true
            disableAll()
        } else {
            guard pausedForSpace else { return }
            pausedForSpace = false
            if !isActive, !screenLocked { startCurrentEffect() }
        }
    }

    private func handleSleep() {
        guard isActive, AppSettings.shared.stopOnSleep else { return }
        print("[RetroMac] Sleep/lock → disableAll")
        wasActiveBeforeSleep = true
        disableAll()
    }

    private func handleWake() {
        guard !screenLocked else { return }   // a display woke to show the lock screen: wait for the unlock
        guard wasActiveBeforeSleep, AppSettings.shared.resumeAfterSleep else {
            wasActiveBeforeSleep = false
            return
        }
        wasActiveBeforeSleep = false

        // Reset to default preset if enabled
        let settings = AppSettings.shared
        if settings.resetOnWake {
            print("[RetroMac] Wake → resetting to default preset: \(settings.defaultPreset)")
            currentPresetName = settings.defaultPreset
            currentIntensity = settings.defaultIntensity
        }

        print("[RetroMac] Wake → resuming overlay")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, !self.isActive, !self.screenLocked else { return }
            self.startCurrentEffect()   // the effect that was on: Live Wallpaper, Lite or the full overlay
        }
    }

    // MARK: - Actions

    /// Audit 46: a shader whose last capture stream the system ended goes off properly, and one
    /// that runs on only some screens says which ones it could not reach.
    private func watchStreams(of controller: OverlayWindowController) {
        controller.onStreamsLost = { [weak self, weak controller] in
            guard let self, let controller, self.overlayController === controller else { return }
            self.disableAll()
        }
        guard !controller.failedScreens.isEmpty else { return }
        let names = ListFormatter.localizedString(byJoining: controller.failedScreens)
        DispatchQueue.main.async {   // after the menu has caught up with the running shader
            let alert = NSAlert()
            alert.messageText = L("The effect is not on every display")
            alert.informativeText = String(format: L("RetroMac could not record %@, so the shader runs on the other displays only."), names)
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
        }
    }

    func disableAll() {
        print("[RetroMac] disableAll()")

        overlayStartTask?.cancel()
        overlayStartTask = nil
        permissionPollTimer?.invalidate()   // stop waiting for Screen Recording if we're turning off
        permissionPollTimer = nil
        DockController.shared.setLoweredForDesktopShader(false)
        ControlStripController.shared.setLoweredForDesktopShader(false)
        overlayController?.stop()
        overlayController = nil
        crtLiteOverlay?.stop()
        crtLiteOverlay = nil
        wallpaperShaderController?.stop()
        wallpaperShaderController = nil
        DisplayFilterHelper.restoreFilter()  // Safety net for B&W / Amber Lite
        isActive = false
        perAppBundleID = nil

        // Classic Mac Mode is gone; a flag left on by an older version is cleared here once.
        if AppSettings.shared.classicMacModeActive { AppSettings.shared.classicMacModeActive = false }

        updateMenuBarIcon()
        rebuildMenu()
    }

    /// Whether the given preset is a "Lite" overlay (no screen recording needed): the registry's
    /// Lite group, so a preset filed there cannot be forgotten here (LCD MacBook was).
    static let litePresetIDs: Set<String> = PresetRegistry.liteIDs

    static func isLitePreset(_ presetID: String?) -> Bool {
        guard let id = presetID else { return false }
        return litePresetIDs.contains(id)
    }

    /// Wallpaper-only mode renders through the full Metal shader (it never captures the screen,
    /// so the "Lite / no-recording" distinction is moot). Map Lite ids to a full-shader
    /// equivalent so picking e.g. "VHS Lite" still gives an animated VHS wallpaper.
    /// Water Damage and LCD MacBook map to themselves: they composite over their input, so the
    /// wallpaper keeps the same stain and gloss.
    static let liteToFullPreset: [String: String] = [
        "crt-lite": "zfast-crt", "lcd-lite": "lcd-grid", "lcd-retro-lite": "zfast-lcd",
        "lcd-sharp-lite": "lcd3x", "lcd-broken-lite": "zfast-lcd", "bw-lite": "bw-film",
        "amber-lite": "amber-monitor", "green-lite": "green-phosphor", "vhs-lite": "vhs", "scanlines-lite": "zfast-crt",
        "grain-lite": "cinema-film", "lcd-macbook": "lcd-macbook", "water-damage": "water-damage"
    ]

    /// The Lite look closest to a full preset, for when Screen Recording is missing.
    static func litePreset(for presetID: String) -> String {
        if isLitePreset(presetID) { return presetID }
        return liteToFullPreset.filter { $0.value == presetID }.keys.sorted().first ?? "crt-lite"
    }

    private static func fullPreset(for presetID: String) -> String {
        // The beam simulator only matters for motion, and the wallpaper does not move.
        if presetID == BeamSim.presetID { return liteToFullPreset[BeamSim.fallbackPreset] ?? "zfast-crt" }
        return isLitePreset(presetID) ? (liteToFullPreset[presetID] ?? "zfast-crt") : presetID
    }

    /// Why the CRT Beam Simulator cannot be picked right now, or nil when it can.
    private var beamSimBlocker: String? {
        if isWallpaperOnlyScope { return L("Whole screen only") }
        return BeamSim.isAvailableOnTarget ? nil : L("Needs a 100 Hz display")
    }

    /// Whether the desktop effect should render on the wallpaper only (vs the whole screen).
    /// Wallpaper mode is a Pro feature — gate on the license so a stale/expired key (or a lapsed
    /// license with the pref still set true) cleanly falls back to the free whole-screen effect.
    private var isWallpaperOnlyScope: Bool {
        AppSettings.shared.shaderWallpaperOnly && LicenseManager.shared.isLicensed
    }

    /// Present the unlock / coffee screen (inline key entry) for a locked Pro feature. Called
    /// from Settings when an unlicensed user tries to turn on a Pro-only control.
    func presentUnlockScreen() { welcomeFlow.showCoffee() }

    /// Start (or restart) the wallpaper-only desktop effect. Tears down any whole-screen /
    /// Lite overlay first — the two scopes are mutually exclusive.
    private func startWallpaperShader(presetID: String) {
        overlayStartTask?.cancel()
        overlayStartTask = nil
        DockController.shared.setLoweredForDesktopShader(false)
        ControlStripController.shared.setLoweredForDesktopShader(false)
        overlayController?.stop()
        overlayController = nil
        crtLiteOverlay?.stop()
        crtLiteOverlay = nil
        wallpaperShaderController?.stop()
        wallpaperShaderController = nil

        let effective = Self.fullPreset(for: presetID)

        // "Live Wallpaper includes dock and icons": one screen-space pass over the desktop
        // picture AND RetroMac's own icon layer, sat below every application window. Filtering
        // them separately is what made the scanlines restart in each piece, so this replaces the
        // wallpaper-only path rather than adding to it.
        if AppSettings.shared.liveWallpaperPlus {
            startDesktopScopeShader(presetID: presetID, effective: effective)
            return
        }
        startWallpaperShaderOnly(presetID: presetID, effective: effective)
    }

    /// The plain Live Wallpaper: the shader on the desktop picture only.
    private func startWallpaperShaderOnly(presetID: String, effective: String) {
        do {
            let controller = try WallpaperShaderController.create(presetName: effective)
            controller.intensity = currentIntensity
            controller.vignetteIntensity = currentVignetteIntensity
            let settings = AppSettings.shared
            controller.renderer.bloomEnabled = settings.bloomEnabled
            controller.renderer.bloomIntensity = settings.bloomIntensity
            controller.renderer.phosphorPersistence = settings.phosphorPersistence
            controller.renderer.bloomRadius = settings.bloomRadius
            controller.start()
            wallpaperShaderController = controller
            currentPresetName = presetID
            isActive = true
            updateMenuBarIcon()
            rebuildMenu()
            NotificationCenter.default.post(name: .overlayStateChanged, object: nil)
            print("[RetroMac] Wallpaper-only shader started: \(presetID) → \(effective)")
        } catch {
            print("[RetroMac] Wallpaper shader ERROR: \(error)")
            let alert = NSAlert()
            alert.messageText = L("RetroMac Error")
            alert.informativeText = "\(error.localizedDescription)"
            alert.runModal()
        }
    }

    /// The desktop scope: wallpaper, desktop icons AND the dock through one shader pass, under
    /// the application windows.
    private func startDesktopScopeShader(presetID: String, effective: String) {
        // Before the overlay exists, so the dock is already in the band the capture covers and
        // is in the window list the filter is built from.
        DockController.shared.setLoweredForDesktopShader(true)
        ControlStripController.shared.setLoweredForDesktopShader(true)
        overlayStartTask = Task { [weak self] in
            guard let self else { return }
            do {
                let controller = try await OverlayWindowController.create(mode: .desktopScope)
                guard !Task.isCancelled else { await MainActor.run { controller.stop() }; return }
                controller.intensity = self.currentIntensity
                controller.vignetteIntensity = self.currentVignetteIntensity
                try await controller.start(presetName: effective)
                let settings = AppSettings.shared
                if let renderer = controller.renderer {
                    renderer.bloomEnabled = settings.bloomEnabled
                    renderer.bloomIntensity = settings.bloomIntensity
                    renderer.phosphorPersistence = settings.phosphorPersistence
                    renderer.bloomRadius = settings.bloomRadius
                }
                guard !Task.isCancelled else { await MainActor.run { controller.stop() }; return }
                self.overlayController = controller
                self.currentPresetName = presetID
                self.isActive = true
                self.overlayStartTask = nil
                await MainActor.run { self.watchStreams(of: controller) }
                await MainActor.run {
                    self.updateMenuBarIcon()
                    self.rebuildMenu()
                    NotificationCenter.default.post(name: .overlayStateChanged, object: nil)
                }
                print("[RetroMac] Desktop-scope shader started: \(presetID) → \(effective)")
            } catch {
                guard !Task.isCancelled else { return }
                self.overlayStartTask = nil
                print("[RetroMac] Desktop-scope shader ERROR: \(error)")
                // Fall back to the plain wallpaper effect rather than leaving the user with
                // nothing. The wide scope needs RetroMac's own desktop windows in its capture,
                // and without a theme running there are none.
                await MainActor.run {
                    DockController.shared.setLoweredForDesktopShader(false)
                    ControlStripController.shared.setLoweredForDesktopShader(false)
                    self.startWallpaperShaderOnly(presetID: presetID, effective: effective)
                }
            }
        }
    }

    /// Restart the running effect so a change to the Live Wallpaper scope takes hold now.
    ///
    /// The two scopes are different controllers on different window levels, so this is a restart
    /// and not a repaint.
    func restartLiveWallpaperScope() {
        guard launcherLiveWallpaperActive else { return }
        startWallpaperShader(presetID: currentPresetName ?? AppSettings.shared.defaultPreset)
    }

    @objc func toggleOverlay() {
        if isActive {
            disableAll()
            rememberShaderStateForActiveTheme(on: false)
        } else {
            // Mutual exclusivity: stop camera and viewport first
            VirtualCameraManager.shared.stop()   // also a start still waiting for the extension
            if retroViewport.isActive { retroViewport.hide() }

            startCurrentEffect()
            rememberShaderStateForActiveTheme(on: true)
        }
    }

    /// Start whichever effect the current settings call for (wallpaper-only, Lite, or the full
    /// Metal overlay). Split out of `toggleOverlay` so a settings change can re-arm the same
    /// path without duplicating the dispatch.
    private func startCurrentEffect() {
        if isWallpaperOnlyScope {
            startWallpaperShader(presetID: currentPresetName ?? AppSettings.shared.defaultPreset)
        } else if Self.isLitePreset(currentPresetName) {
            // Lite presets use transparent overlay — no screen recording needed
            startCRTLite(mode: .fullScreen)
        } else {
            startOverlay(mode: .fullScreen)
        }
    }

    /// Re-arm the running effect so a changed capture setting (frame rate, quality) takes hold
    /// straight away instead of at the next manual restart. No-op when nothing is running.
    @objc func reapplyCaptureSettings() {
        guard isActive else { return }
        disableAll()
        // Next runloop turn: let the old capture tear down before the new one claims the display.
        DispatchQueue.main.async { [weak self] in self?.startCurrentEffect() }
    }

    /// Persist the shader on/off choice for the currently active theme, so switching away and
    /// back restores it. No-op when no theme is active.
    ///
    /// Off sets a flag and leaves the theme's preset assignment alone. It used to write an empty
    /// preset instead, which meant "off" and "no preset assigned" were the same stored value, so
    /// switching off in the flyout quietly discarded the theme's preset.
    private func rememberShaderStateForActiveTheme(on: Bool) {
        guard AppSettings.shared.dockEnabled,
              let name = ThemeManager.shared.activeTheme?.config.settingsKey else { return }
        if on {
            AppSettings.shared.themeShaderDisabled[name] = nil
            // The preset picked while this theme was up stays with it, as before.
            AppSettings.shared.themePresetOverrides[name] =
                currentPresetName ?? AppSettings.shared.defaultPreset
        } else {
            AppSettings.shared.themeShaderDisabled[name] = true
        }
    }

    private func startOverlay(mode: CaptureMode, presetOverride: String? = nil, parentWindow: NSWindow? = nil) {
        if presetOverride == nil, currentPresetName == BeamSim.presetID, !BeamSim.isAvailableOnTarget {
            currentPresetName = BeamSim.fallbackPreset
        }
        // Redirect to Lite overlay if that's the selected preset
        let effectivePreset = presetOverride ?? currentPresetName ?? ""

        // Wallpaper-only scope supersedes both full-capture and Lite for the DESKTOP modes
        // (full screen / single display). Per-window & TV overlays still capture as before.
        if isWallpaperOnlyScope {
            switch mode {
            case .fullScreen, .singleDisplay:
                startWallpaperShader(presetID: effectivePreset.isEmpty ? AppSettings.shared.defaultPreset : effectivePreset)
                return
            case .singleWindow, .desktopScope:
                break
            }
        }
        if Self.isLitePreset(effectivePreset) {
            if case .singleWindow(let scWindow) = mode,
               let bundleID = scWindow.owningApplication?.bundleIdentifier {
                startCRTLite(mode: .forApp(bundleID: bundleID))
            } else {
                startCRTLite(mode: .fullScreen)
            }
            return
        }

        // Cancel any in-flight overlay start
        overlayStartTask?.cancel()
        overlayStartTask = nil

        if isActive {
            overlayController?.stop()
            overlayController = nil
            isActive = false
        }

        let settings = AppSettings.shared
        var effectiveMode = mode
        if case .fullScreen = mode, settings.targetDisplayID != 0 {
            effectiveMode = .singleDisplay(settings.targetDisplayID)
        }

        // Use override if provided (e.g. TV window), otherwise use global preset
        var presetName = presetOverride ?? currentPresetName!
        if case .singleWindow(let scWindow) = effectiveMode,
           let bundleID = scWindow.owningApplication?.bundleIdentifier,
           let appPreset = settings.presetForApp(bundleID: bundleID) {
            presetName = appPreset
            currentPresetName = appPreset
            print("[RetroMac] Per-app preset: \(bundleID) → \(appPreset)")
        }

        // Check Screen Recording permission before attempting capture.
        // CGPreflightScreenCaptureAccess() is a pure check — no dialog.
        // After Sparkle updates the binary is re-signed and macOS revokes
        // the old grant, so this catches the common post-update case.
        if !CGPreflightScreenCaptureAccess() {
            // Not nothing in the meantime: the Lite look of the same preset needs no permission
            // (a lesson from mac-crt, which falls back the same way).
            var fellBack = false
            switch effectiveMode {
            case .fullScreen, .singleDisplay:
                startCRTLite(mode: .fullScreen, presetName: Self.litePreset(for: presetName))
                fellBack = true
            default: break
            }
            let alert = NSAlert()
            alert.messageText = L("Screen Recording Permission")
            alert.informativeText = L("After an update you need to re-grant Screen Recording:\n\n1. Remove RetroMac with the minus (\u{2212}) button\n2. Re-add RetroMac with the plus (+) button\n\nThe shader will start automatically once granted.")
                + (fellBack ? L(" Until then you see its Lite version, which needs no permission.") : "")
            alert.addButton(withTitle: L("Open System Settings"))
            alert.addButton(withTitle: L("Cancel"))
            let response = alert.runModal()
            guard response == .alertFirstButtonReturn else { return }
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            let captureMode = effectiveMode
            let capturePreset = presetName
            let captureParent = parentWindow
            permissionPollTimer?.invalidate()
            var pollTicks = 0
            permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
                if CGPreflightScreenCaptureAccess() {
                    timer.invalidate()
                    self?.permissionPollTimer = nil
                    self?.crtLiteOverlay?.stop(); self?.crtLiteOverlay = nil   // the stand-in goes
                    self?.startOverlay(mode: captureMode, presetOverride: capturePreset, parentWindow: captureParent)
                    return
                }
                // Give up after ~2 min so a never-granted (or denied) permission doesn't spin the
                // timer forever. The user can retry by toggling the shader again.
                pollTicks += 1
                if pollTicks >= 120 {
                    timer.invalidate()
                    self?.permissionPollTimer = nil
                    print("[RetroMac] Screen Recording not granted within 2 min — stopping permission poll.")
                }
            }
            return
        }

        overlayStartTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let controller = try await OverlayWindowController.create(mode: effectiveMode)

                // Check cancellation before committing
                guard !Task.isCancelled else {
                    await MainActor.run { controller.stop() }
                    return
                }

                controller.intensity = self.currentIntensity
                controller.vignetteIntensity = self.currentVignetteIntensity
                try await controller.start(presetName: presetName)

                // Apply bloom settings from preferences
                let bloomSettings = AppSettings.shared
                if let renderer = controller.renderer {
                    renderer.bloomEnabled = bloomSettings.bloomEnabled
                    renderer.bloomIntensity = bloomSettings.bloomIntensity
                    renderer.phosphorPersistence = bloomSettings.phosphorPersistence
                    renderer.bloomRadius = bloomSettings.bloomRadius
                }

                guard !Task.isCancelled else {
                    await MainActor.run { controller.stop() }
                    return
                }

                self.overlayController = controller
                self.isActive = true
                self.overlayStartTask = nil
                await MainActor.run { self.watchStreams(of: controller) }

                // Attach overlay as child of parent window (for TV overlay)
                // Child windows follow parent automatically and ignoresMouseEvents
                // passes clicks through to the parent.
                if let parent = parentWindow {
                    await MainActor.run {
                        controller.attachToParentWindow(parent)
                    }
                }

                await MainActor.run {
                    self.updateMenuBarIcon()
                    self.rebuildMenu()
                }
            } catch {
                guard !Task.isCancelled else { return }
                print("[RetroMac] ERROR: \(error)")
                self.overlayStartTask = nil
                await MainActor.run {
                    let alert = NSAlert()
                    alert.messageText = L("RetroMac Error")
                    alert.informativeText = "\(error.localizedDescription)"
                    alert.runModal()
                }
            }
        }
    }

    // MARK: - CRT Lite Overlay (no screen recording)

    enum CRTLiteMode {
        case fullScreen
        case forApp(bundleID: String)
    }

    func startCRTLite(mode: CRTLiteMode, presetName: String? = nil) {
        let preset = presetName ?? currentPresetName ?? "crt-lite"

        // Stop any existing overlay
        overlayController?.stop()
        overlayController = nil
        crtLiteOverlay?.stop()
        let overlay = CRTLiteOverlay()

        switch mode {
        case .fullScreen:
            overlay.startFullScreen(
                intensity: currentIntensity,
                vignetteIntensity: currentVignetteIntensity,
                preset: preset
            )
        case .forApp(let bundleID):
            overlay.startForApp(
                bundleID: bundleID,
                intensity: currentIntensity,
                vignetteIntensity: currentVignetteIntensity,
                preset: preset
            )
        }

        crtLiteOverlay = overlay
        currentPresetName = preset
        isActive = true

        // Apply bloom settings to Lite overlay
        let bloomSettings = AppSettings.shared
        overlay.bloomEnabled = bloomSettings.bloomEnabled
        overlay.bloomIntensity = bloomSettings.bloomIntensity
        overlay.bloomRadius = bloomSettings.bloomRadius

        updateMenuBarIcon()
        rebuildMenu()
        print("[RetroMac] Lite overlay started: \(preset) (mode: \(mode))")
    }

    @objc private func selectPreset(_ sender: NSMenuItem) {
        guard let presetId = sender.representedObject as? String else { return }

        // License check: block premium presets if not licensed
        if !LicenseManager.shared.isPresetAvailable(presetId) {
            let name = PresetRegistry.builtinPresets.first(where: { $0.id == presetId })?.displayName ?? presetId
            showPresetLockedAlert(presetName: name)
            return
        }

        // Manual selection is highest priority — clear any saved TV state
        savedPreset = nil
        savedWasActive = false

        // If the Virtual Camera is running, route preset changes to the camera
        // ONLY — just like the Retro Viewport. Do NOT touch the full-screen overlay.
        // Preset IDs and camera shader names share the same namespace
        // (both resolve through BuiltinShaders.source(for:)), so the preset ID can
        // be passed straight to changeShader. changeShader tolerates shaders with no
        // camera equivalent (it logs the failure rather than crashing).
        if VirtualCameraManager.shared.isRunning {
            currentPresetName = presetId
            VirtualCameraManager.shared.changeShader(presetId)
            rebuildMenu()
            return
        }

        // If Retro Viewport is active, route all preset changes to it
        if retroViewport.isActive {
            currentPresetName = presetId
            AppSettings.shared.defaultPreset = presetId
            AppSettings.shared.viewportPreset = presetId
            retroViewport.switchPreset(presetId)
            rebuildMenu()
            return
        }

        // Wallpaper-only scope: route every preset change to the wallpaper effect (no capture,
        // no Lite/full split — the wallpaper controller handles any preset).
        if isWallpaperOnlyScope {
            currentPresetName = presetId
            AppSettings.shared.defaultPreset = presetId
            if isActive, wallpaperShaderController != nil {
                applyPreset(presetId)
            } else {
                startWallpaperShader(presetID: presetId)
            }
            rebuildMenu()
            return
        }

        // Lite presets: switch overlay type if changing to/from lite
        if Self.isLitePreset(presetId) {
            // Stop full overlay if running, start Lite
            if isActive && overlayController != nil {
                disableAll()
            }
            currentPresetName = presetId
            AppSettings.shared.defaultPreset = presetId
            if !isActive {
                startCRTLite(mode: .fullScreen, presetName: presetId)
            } else {
                // Already running a lite overlay — switch shader
                disableAll()
                startCRTLite(mode: .fullScreen, presetName: presetId)
            }
        } else {
            // Set the preset name BEFORE starting overlay — startOverlay is async
            // and reads currentPresetName to load the correct shader.
            currentPresetName = presetId
            AppSettings.shared.defaultPreset = presetId

            // Stop Lite overlay if running
            if crtLiteOverlay?.isActive == true {
                disableAll()
            }

            if !isActive {
                // Start full overlay — will use currentPresetName (already set above)
                startOverlay(mode: .fullScreen)
            } else {
                // Already running a full overlay — just switch the shader in-place
                applyPreset(presetId)
            }
        }
    }

    @objc private func setIntensity(_ sender: NSMenuItem) {
        currentIntensity = Float(sender.tag) / 100.0
        if retroViewport.isActive {
            retroViewport.intensity = currentIntensity
        }
        overlayController?.intensity = currentIntensity
        crtLiteOverlay?.intensity = currentIntensity
        wallpaperShaderController?.intensity = currentIntensity
        rebuildMenu()
    }

    @objc private func setVignette(_ sender: NSMenuItem) {
        currentVignetteIntensity = Float(sender.tag) / 100.0
        if retroViewport.isActive {
            retroViewport.vignetteIntensity = currentVignetteIntensity
        }
        overlayController?.vignetteIntensity = currentVignetteIntensity
        crtLiteOverlay?.vignetteIntensity = currentVignetteIntensity
        wallpaperShaderController?.vignetteIntensity = currentVignetteIntensity
        rebuildMenu()
    }

    @objc private func selectDisplay(_ sender: NSMenuItem) {
        let displayID = CGDirectDisplayID(sender.tag)
        AppSettings.shared.targetDisplayID = displayID
        if isActive {
            startOverlay(mode: .fullScreen)
        }
        rebuildMenu()
    }

    @objc private func pickWindowVisual() {
        if isActive {
            disableAll()
        }

        windowPicker.pick { [weak self] scWindow in
            guard let self = self, let window = scWindow else { return }
            self.startOverlay(mode: .singleWindow(window))
            self.rebuildMenu()      // move the tick onto "Apply to Window"
        }
    }

    @objc private func applyFullScreen() {
        // Reachable from the menu now, so it has to cope with being chosen while a single-window
        // overlay is up, or while nothing is running at all.
        if isActive { disableAll() }
        startCurrentEffect()
        rememberShaderStateForActiveTheme(on: true)
        rebuildMenu()
    }

    @objc private func openSettings() {
        settingsWindow.show()
    }

    func showSettings(tab: SettingsTab) {
        AppSettings.shared.lastSettingsTab = tab.rawValue
        settingsWindow.show()
    }

    /// The classic "Windows Update" Start-menu entry: on-theme, it checks for RetroMac updates via
    /// Sparkle. In .dev builds Sparkle is off, so fall back to the GitHub releases page.
    @objc private func windowsUpdate() {
        if AppDelegate.sparkleEnabled {
            updaterController.checkForUpdates(nil)
        } else if let url = URL(string: "https://github.com/klotzbrocken/RetroMac/releases") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Launch the post-install Setup Assistant on demand (menu / Settings ▸ General).
    @objc func openSetupWizard() {
        setupWizard.show()
    }

    /// Toggle the floating, draggable launcher button.
    @objc func toggleFloatingLauncher() {
        AppSettings.shared.floatingLauncherEnabled.toggle()
        rebuildMenu()
    }

    /// Flyout / menu "TV" toggle: the last channel in the theme player, or closed again.
    @objc func toggleTubeMode() {
        if tvBrowser.isOpen { tvBrowser.close() }
        else {
            let all = AppSettings.shared.tvBookmarks
            if let bm = all.first(where: { $0.url == AppSettings.shared.tvLastBookmarkURL }) ?? all.first {
                tvBrowser.open(bookmark: bm, mode: "theme")
            }
        }
        rebuildMenu()
    }

    /// Save current overlay state so it can be restored later via `restorePreviousOverlay()`.
    func saveOverlayState() {
        savedPreset = currentPresetName
        savedWasActive = isActive
    }

    /// Restore previous overlay state after TV window closes
    func restorePreviousOverlay() {
        guard let preset = savedPreset else {
            // No saved state — just stop if still running
            if isActive {
                disableAll()
            }
            return
        }
        let wasActive = savedWasActive
        savedPreset = nil
        savedWasActive = false

        print("[RetroMac] TV closed: restoring (preset=\(preset), wasActive=\(wasActive))")

        // Stop current overlay (full or lite)
        overlayStartTask?.cancel()
        overlayStartTask = nil
        overlayController?.stop()
        overlayController = nil
        crtLiteOverlay?.stop()
        crtLiteOverlay = nil
        isActive = false

        // Restore previous preset
        currentPresetName = preset

        // Restore overlay if it was active before TV
        if wasActive {
            if Self.isLitePreset(preset) {
                startCRTLite(mode: .fullScreen, presetName: preset)
            } else {
                startOverlay(mode: .fullScreen)
            }
        } else {
            updateMenuBarIcon()
            rebuildMenu()
        }
    }

    /// Start shader overlay on a specific window (used by ROMLauncher for emulator windows)
    func startWindowOverlay(window: SCWindow, presetID: String) {
        startOverlay(mode: .singleWindow(window), presetOverride: presetID)
    }

    func applyPreset(_ presetID: String) {
        // Themes and per-app rules can name the beam simulator on a 60 Hz screen.
        let presetID = presetID == BeamSim.presetID && !BeamSim.isAvailableOnTarget ? BeamSim.fallbackPreset : presetID
        currentPresetName = presetID

        // Wallpaper scope: switch the shader in place, never restart.
        //
        // Both rungs need this, and only the narrow one had it. In the wide rung the running
        // effect is the desktop-scope OVERLAY, not `wallpaperShaderController`, so the check for
        // that controller failed and every preset change fell through to a full restart — which
        // a theme change triggers, because it applies that theme's preset. Tearing the overlay
        // down and building it again meant its first captured frame could be the black one macOS
        // shows mid-wallpaper-swap, and the overlay is opaque, so that black was what you saw:
        // right wallpaper, black, right wallpaper again.
        if isWallpaperOnlyScope {
            let settings = AppSettings.shared
            if let oc = overlayController, oc.isDesktopScope {
                oc.switchPreset(Self.fullPreset(for: presetID))
                oc.loadOverlays()
                currentVignetteIntensity = settings.vignetteIntensity
                oc.vignetteIntensity = currentVignetteIntensity
            } else if let wp = wallpaperShaderController, wp.isActive {
                wp.switchPreset(Self.fullPreset(for: presetID))
                wp.loadOverlays()
                currentVignetteIntensity = settings.vignetteIntensity
                wp.vignetteIntensity = currentVignetteIntensity
            } else {
                startWallpaperShader(presetID: presetID)
            }
            rebuildMenu()
            return
        }

        // Switching to a Lite preset: need to tear down full overlay and start lite
        if Self.isLitePreset(presetID) {
            overlayController?.stop()
            overlayController = nil
            startCRTLite(mode: .fullScreen, presetName: presetID)
            rebuildMenu()
            return
        }

        // Switching away from Lite to a full preset: tear down lite, start full
        if crtLiteOverlay?.isActive == true {
            crtLiteOverlay?.stop()
            crtLiteOverlay = nil
            isActive = false
            startOverlay(mode: .fullScreen)
            rebuildMenu()
            return
        }

        // Normal full overlay → full overlay switch
        overlayController?.switchPreset(presetID)
        overlayController?.loadOverlays()
        overlayController?.syncOverlayTextures()
        let settings = AppSettings.shared
        currentVignetteIntensity = settings.vignetteIntensity
        overlayController?.vignetteIntensity = currentVignetteIntensity
        rebuildMenu()
    }

    private func phosphorValueString() -> String {
        let v = AppSettings.shared.phosphorPersistence
        return v <= 0.001 ? L("Off") : "\(Int(v * 100))%"
    }

    /// Phosphor afterglow strength. Applied live to every active renderer.
    @objc private func setPhosphorPersistence(_ sender: NSMenuItem) {
        let settings = AppSettings.shared
        settings.phosphorPersistence = Float(sender.tag) / 100.0
        applyPhosphorToRenderers()
        rebuildMenu()
    }

    private func applyPhosphorToRenderers() {
        // Both Metal overlay paths (whole-screen and wallpaper-only). The Lite overlay is
        // deliberately absent: it has no frame history to decay.
        let v = AppSettings.shared.phosphorPersistence
        overlayController?.renderer.phosphorPersistence = v
        wallpaperShaderController?.renderer.phosphorPersistence = v
    }

    // MARK: - Bloom (MPS Glow)

    @objc private func toggleBloom() {
        let settings = AppSettings.shared
        settings.bloomEnabled.toggle()
        applyBloomSettings()
        rebuildMenu()
    }

    @objc private func setBloomIntensity(_ sender: NSMenuItem) {
        let settings = AppSettings.shared
        settings.bloomIntensity = Float(sender.tag) / 100.0
        if !settings.bloomEnabled { settings.bloomEnabled = true }
        applyBloomSettings()
        rebuildMenu()
    }

    private func applyBloomSettings() {
        let settings = AppSettings.shared
        if let renderer = overlayController?.renderer {
            renderer.bloomEnabled = settings.bloomEnabled
            renderer.bloomIntensity = settings.bloomIntensity
            renderer.bloomRadius = settings.bloomRadius
        }
        // Also apply to Lite overlay
        if let lite = crtLiteOverlay, lite.isActive {
            lite.bloomEnabled = settings.bloomEnabled
            lite.bloomIntensity = settings.bloomIntensity
            lite.bloomRadius = settings.bloomRadius
        }
    }

    // MARK: - Retro Viewport

    @objc func toggleViewport() {
        if retroViewport.isActive {
            retroViewport.hide()
        } else {
            // Mutual exclusivity: stop shader and camera first
            if isActive { disableAll() }
            VirtualCameraManager.shared.stop()   // also a start still waiting for the extension

            let preset = AppSettings.shared.viewportPreset
            retroViewport.show(preset: preset)
        }
        rebuildMenu()
    }

    /// The menu-bar status-item icon in screen coordinates (target for the onboarding coach mark).
    var statusButtonScreenRect: NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// Open the GitHub repo (used by the coach mark's "Updates & source" step).
    func openGitHubRepo() {
        if let url = URL(string: "https://github.com/klotzbrocken/RetroMac") { NSWorkspace.shared.open(url) }
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        showTheme(name)
    }

    /// Switch to `name` (display name or stable id) and turn the theme on, with its shader and
    /// widgets: the menu's theme items and Settings' "Show theme now" both come here.
    func showTheme(_ name: String) {
        let settings = AppSettings.shared
        ThemeManager.shared.setActiveTheme(name: name, applyWallpaper: !AppSettings.shared.dockOnly)
        // Menu-bar Apple logo is driven by the theme in the .dockThemeChanged handler.
        if !settings.dockEnabled {
            settings.dockEnabled = true
            DockController.shared.start()
        }
        // The menu hands us a DISPLAY name; per-theme settings are keyed by stable id.
        let themeKey = ThemeManager.shared.theme(for: name)?.stableID ?? name
        if settings.themeShaderDisabled[themeKey] == true {
            // Explicit per-theme "off" (user toggled the shader off here, or picked "None"):
            // force the shader off so switching back to this theme restores that choice.
            if isActive { disableAll() }
        } else if let preset = settings.presetForTheme(name: name) {
            if preset == "none" {
                // Theme wants no shader
                if isActive { disableAll() }
            } else if retroViewport.isActive {
                retroViewport.switchPreset(preset)
            } else if isActive {
                applyPreset(preset)
            } else if settings.shaderOnThemeChange && !settings.dockOnly {
                currentPresetName = preset
                startOverlay(mode: .fullScreen)
            } else {
                // Remember the theme's preset but don't auto-activate the shader.
                // Dock-only deliberately skips the full-screen CRT overlay.
                currentPresetName = preset
            }
        }
        applyThemeWidgets(for: name)
        rebuildMenu()
    }

    /// The switch in Settings ▸ Complete the look ▸ Desktop, applied to the active theme right away.
    func applyThemeWidgetsNow() {
        guard AppSettings.shared.dockEnabled, let theme = ThemeManager.shared.activeTheme else { return }
        applyThemeWidgets(for: theme.name)
    }

    /// Show or hide the theme's desktop widgets based on the `themeIncludeWidgets`
    /// preference (Complete the look ▸ Desktop, and the Setup Assistant). First version = the desktop Clock.
    private func applyThemeWidgets(for themeName: String) {
        // Dock-only deliberately changes nothing but the dock — no desktop widgets.
        if AppSettings.shared.themeIncludeWidgets && !AppSettings.shared.dockOnly
            && !ClockWidgetController.shared.userHidden {   // don't reopen a clock the user closed
            ClockWidgetController.shared.show()
        } else {
            ClockWidgetController.shared.destroy()   // fully release the WebView when widgets are off
        }
    }

    // MARK: - Dock-only policy
    //
    // "Dock only" means a theme restyles ONLY the dock — nothing else on the desktop.
    // It SUPPRESSES: wallpaper, boot splash, the full-screen CRT shader, desktop widgets
    // (e.g. the Clock), and themed desktop icons.
    // EXCEPTION: themes that have no DockView (dockStyle "deskbar"/"none" → `hidesDock`:
    // BeOS, Windows 3.1, SGI IRIX) render their dock AS a desktop overlay (BeOSDeskbar /
    // ProgramManager / SGIDesktop). For those themes that overlay IS the dock, so it is
    // intentionally shown even in dock-only mode (it is the dock, not extra chrome).
    // The decision is enforced at each effect's site; the gates are kept consistent with
    // this policy (selectTheme / applyThemePresetIfNeeded / applyThemeWidgets here,
    // DockController.start + the $dockTheme sink for wallpaper/splash, and the dockOnly
    // guard in DesktopIconsController).

    /// Re-apply the desktop scope when the "Dock only" toggle flips, so it takes
    /// effect immediately on the active theme without a full re-select. Dock-only
    /// keeps only the dock — wallpaper, full-screen shader, widgets and desktop
    /// chrome are removed; turning it off restores them for the active theme.
    func refreshDockOnlyScope() {
        let dockOnly = AppSettings.shared.dockOnly
        if dockOnly {
            ThemeManager.shared.restoreWallpapers()
            if isActive { disableAll() }   // no full-screen CRT overlay in dock-only
        } else if AppSettings.shared.dockEnabled {
            ThemeManager.shared.applyWallpaper()
        }
        DesktopIconsController.shared.update()
        ProgramManagerController.shared.update()
        SGIDesktopController.shared.update()
        BeOSDeskbarController.shared.update()
        ControlStripController.shared.update()
        ApplicationMenuController.shared.update()
        SpotlightMenuController.shared.update()
        NextMenuController.shared.update()
        NextDockController.shared.update()
        CDEFrontPanelController.shared.update()
        AmigaScreenBarController.shared.update()
        PhotonDesktopController.shared.update()
        WarpCenterController.shared.update()
        KDEDesktopController.shared.update()
        GEMDesktopController.shared.update()
        RhapsodyMenuBarController.shared.update()
        ClassicMenuBarController.shared.update()
        WindowSwitcher.shared.update()
        AeroSnap.shared.update()
        SidebarController.shared.update()
        NextRunningAppsController.shared.update()
        NextMiniwindowsController.shared.update()
        WindowBorderController.shared.update()
        RainbowAppleController.shared.update()
        applyThemeWidgets(for: AppSettings.shared.dockTheme)
    }

    /// Apply the active theme's shader preset when theme changes (from Settings or menu).
    /// Priority: theme preset > global default. TV overlay state is preserved.
    private func applyThemePresetIfNeeded() {
        let settings = AppSettings.shared
        guard settings.dockEnabled else { return }
        let themeName = settings.dockTheme

        if settings.themeShaderDisabled[themeName] == true {
            // Explicit per-theme "off" (remembered toggle / "None") — force the shader off.
            if isActive { disableAll() }
            rebuildMenu()
            return
        }
        if let preset = settings.presetForTheme(name: themeName) {
            // "none" means no shader for this theme — disable overlay
            if preset == "none" {
                if isActive { disableAll() }
                rebuildMenu()
                return
            }
            // Theme has a shader — apply it
            if retroViewport.isActive {
                retroViewport.switchPreset(preset)
            } else if isActive {
                applyPreset(preset)
            } else if settings.shaderOnThemeChange && !settings.dockOnly {
                currentPresetName = preset
                startOverlay(mode: .fullScreen)
            } else {
                // Dock-only deliberately skips the full-screen CRT overlay.
                currentPresetName = preset
            }
        }
        rebuildMenu()
    }

    /// Public entry point (e.g. Program Manager "Exit Windows") to turn off the active theme.
    func deactivateActiveTheme() { disableTheme() }

    // MARK: - Retro Mode (one-click distraction-free)

    private(set) var retroModeActive = false
    private var retroSavedThemeEnabled = false
    private var retroSavedTheme = ""
    private var retroSavedShaderActive = false
    private var retroSavedPreset = ""
    private var retroHidMenuBar = false
    private var retroHidDock = false
    private var retroHidDesktop = false

    @objc func toggleRetroMode() {
        if retroModeActive { exitRetroMode() } else { enterRetroMode() }
    }

    private func enterRetroMode() {
        let s = AppSettings.shared
        // Snapshot current state for restore
        retroSavedThemeEnabled = s.dockEnabled
        retroSavedTheme = s.dockTheme
        retroSavedShaderActive = isActive
        retroSavedPreset = currentPresetName

        // Favourite theme
        let theme = s.retroModeTheme
        if !theme.isEmpty {
            ThemeManager.shared.setActiveTheme(name: theme)
            s.dockEnabled = true
            DockController.shared.start()
        }
        // Favourite shader
        if s.retroModeActivateShader {
            let preset = !s.retroModeShader.isEmpty ? s.retroModeShader : (s.presetForTheme(name: theme) ?? (currentPresetName ?? ""))
            if !preset.isEmpty && preset != "none" {
                if isActive { applyPreset(preset) } else { currentPresetName = preset; startOverlay(mode: .fullScreen) }
            }
        }
        // Hide system UI — but only what isn't ALREADY hidden by the user's own prefs.
        // Otherwise the exit/crash restore would force menu bar / Dock / desktop icons
        // visible and overwrite a deliberate autohide / hidden-icons choice.
        retroHidMenuBar = s.retroModeHideMenuBar && !SystemUIHelper.isMenuBarAutoHidden() && !NSWorkspace.shared.isVoiceOverEnabled
        retroHidDock = s.retroModeHideDock && !SystemUIHelper.isDockAutoHidden()
        retroHidDesktop = s.retroModeHideDesktopIcons && !SystemUIHelper.areDesktopIconsHidden()
        if retroHidMenuBar { SystemUIHelper.setMenuBarAutoHide(true) }
        if retroHidDock { SystemUIHelper.setDockAutoHide(true) }
        if retroHidDesktop { SystemUIHelper.setDesktopIconsHidden(true) }
        // Persist what we hid so a quit / crash can restore it (the direct
        // setMenuBarAutoHide path is not covered by SystemUIHelper.restoreIfNeeded).
        let d = UserDefaults.standard
        d.set(retroHidMenuBar, forKey: "retroHidMenuBar")
        d.set(retroHidDock, forKey: "retroHidDock")
        d.set(retroHidDesktop, forKey: "retroHidDesktop")

        retroModeActive = true
        rebuildMenu()
    }

    /// Restore any system UI that Retro Mode hid (menu bar / dock / desktop icons),
    /// based on persisted flags. Runs on quit and on launch (crash recovery). No-op
    /// when nothing was hidden, so a normal quit causes no Finder/Dock restart.
    static func restoreRetroModeSystemUI() {
        let d = UserDefaults.standard
        if d.bool(forKey: "retroHidMenuBar") { SystemUIHelper.restoreMenuBarAutoHide() }
        if d.bool(forKey: "retroHidDock") { SystemUIHelper.setDockAutoHide(false) }
        if d.bool(forKey: "retroHidDesktop") { SystemUIHelper.setDesktopIconsHidden(false) }
        d.removeObject(forKey: "retroHidMenuBar")
        d.removeObject(forKey: "retroHidDock")
        d.removeObject(forKey: "retroHidDesktop")
    }

    private func exitRetroMode() {
        // Restore system UI
        if retroHidMenuBar { SystemUIHelper.restoreMenuBarAutoHide() }
        if retroHidDock { SystemUIHelper.setDockAutoHide(false) }
        if retroHidDesktop { SystemUIHelper.setDesktopIconsHidden(false) }
        let d = UserDefaults.standard
        d.removeObject(forKey: "retroHidMenuBar")
        d.removeObject(forKey: "retroHidDock")
        d.removeObject(forKey: "retroHidDesktop")

        let s = AppSettings.shared
        // Restore theme
        if retroSavedThemeEnabled {
            if s.dockTheme != retroSavedTheme { ThemeManager.shared.setActiveTheme(name: retroSavedTheme) }
            s.dockEnabled = true
            DockController.shared.start()
        } else {
            s.dockEnabled = false
            DockController.shared.stop()
            DesktopIconsController.shared.hide()
            ProgramManagerController.shared.hide()
            SGIDesktopController.shared.hide()
            NextMenuController.shared.hide()
            NextDockController.shared.hide()
            CDEFrontPanelController.shared.hide()
            AmigaScreenBarController.shared.hide()
            PhotonDesktopController.shared.hide()
            WarpCenterController.shared.hide()
            KDEDesktopController.shared.hide()
            GEMDesktopController.shared.hide()
            RhapsodyMenuBarController.shared.hide()
            ClassicMenuBarController.shared.hide()
            WindowSwitcher.shared.stop()
            SidebarController.shared.hide()
            NextRunningAppsController.shared.hide()
            NextMiniwindowsController.shared.hide()
            TaskManagerController.shared.stop()
            ThemeManager.shared.clearActiveTheme()
            ThemeManager.shared.restoreWallpapers()
        }
        // Restore shader
        if retroSavedShaderActive, !retroSavedPreset.isEmpty {
            if isActive { applyPreset(retroSavedPreset) } else { currentPresetName = retroSavedPreset; startOverlay(mode: .fullScreen) }
        } else if isActive {
            disableAll()
        }

        retroModeActive = false
        rebuildMenu()
    }

    /// Settings ▸ General ▸ "macOS defaults": the theme and the shader go off, Retro Mode
    /// ends, and `SystemDefaultsRestorer` puts the system back regardless of what RetroMac
    /// remembers changing. Confirmed by the caller.
    func restoreMacOSDefaults() {
        if retroModeActive { toggleRetroMode() }
        disableTheme()
        let report = SystemDefaultsRestorer.restoreEverything()
        rebuildMenu()
        let alert = NSAlert()
        alert.messageText = L("macOS defaults restored")
        alert.informativeText = report.text + "\n\n" + L("Apps already open keep their window corners until you open them again; log out and back in to apply everything at once.")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Settings ▸ General ▸ "Restore my settings": the Mac as the user had it before RetroMac.
    func restoreMySettings() {
        if retroModeActive { toggleRetroMode() }
        disableTheme()
        let report = SystemDefaultsRestorer.restoreMine()
        rebuildMenu()
        let alert = NSAlert()
        alert.messageText = L("Your settings are back")
        alert.informativeText = report.text + "\n\n" + L("Apps already open keep their window corners until you open them again.")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc func rescueDesktop() { DesktopRescue.shared.run() }

    @objc private func toggleDockOnly() {
        AppSettings.shared.dockOnly.toggle()
        refreshDockOnlyScope()
        rebuildMenu()
    }

    /// Rescue Desktop's first step: Retro Mode, the theme and the shader off — the same paths
    /// the user's own switches take, so nothing they chose is forgotten (RET-05).
    /// Rescue Desktop: the menu bar back, when RetroMac hid it (a theme such as Windows XP, or the
    /// menu-bar shortcut). The setting stays as it is (RET-05); the next theme start hides the bar
    /// again if that theme wants it so. A bar you set to hide in macOS yourself is left alone.
    /// Returns nil when RetroMac had not hidden it, else whether it shows now.
    func rescueShowMenuBar() -> Bool? {
        guard AppSettings.shared.hideMenuBar || menuBarHiddenByHotkey else { return nil }
        menuBarHiddenByHotkey = false
        SystemUIHelper.restoreMenuBarAutoHide()
        return SystemUIHelper.isMenuBarAutoHidden() == SystemUIHelper.userHidesMenuBar
    }

    func rescueTurnEverythingOff() {
        if retroModeActive { toggleRetroMode() }
        disableTheme()
        if isActive { disableAll() }
    }

    /// Rescue Desktop's first step: everything that restarts the Mac's Dock or the Finder, done
    /// and waited for, before any picture is put back. Desktop pictures go through the Dock, and
    /// one set while it restarted was lost — the rescue then reported a RetroMac picture still
    /// showing, and the backup it had used up was gone.
    func rescueRestoreSystemFirst() {
        if retroModeActive { toggleRetroMode() }
        DockController.shared.stop(synchronous: true)
        SystemTweaksAdapter.restore(sync: true)
        SystemUIHelper.restoreIfNeeded()
        SystemUIHelper.restoreDesktopIconsIfNeeded()
        DockController.shared.restoreSystemDockIfNeeded()
        DockController.waitUntilRunning()
    }

    @objc private func themeOnAllSpaces() {
        AppSettings.shared.themeOnChosenSpaces = false
    }

    /// From every Space to this one only; after that, this Space in or out of the list. The
    /// last one taken out means every Space again, not none.
    @objc func toggleThemeOnThisSpace() {
        guard let here = ThemeSpaces.currentSpace else { return }
        let s = AppSettings.shared
        if !s.themeOnChosenSpaces {
            s.themeSpaces = [here]
            s.themeOnChosenSpaces = true
        } else if s.themeSpaces.contains(here) {
            s.themeSpaces.removeAll { $0 == here }
            if s.themeSpaces.isEmpty { s.themeOnChosenSpaces = false }
        } else {
            s.themeSpaces.append(here)
        }
    }

    @objc private func disableTheme() {
        AppSettings.shared.dockEnabled = false
        AppSettings.shared.menuBarAppleStyle = 0   // menu-bar Apple logo returns to the system one
        DockController.shared.stop()
        DesktopIconsController.shared.hide()
        ProgramManagerController.shared.hide()
        SGIDesktopController.shared.hide()
        NextMenuController.shared.hide()
        NextDockController.shared.hide()
        CDEFrontPanelController.shared.hide()
        AmigaScreenBarController.shared.hide()
        PhotonDesktopController.shared.hide()
        WarpCenterController.shared.hide()
        KDEDesktopController.shared.hide()
        GEMDesktopController.shared.hide()
        RhapsodyMenuBarController.shared.hide()
        ClassicMenuBarController.shared.hide()
        WindowSwitcher.shared.stop()
        SidebarController.shared.hide()
        NextRunningAppsController.shared.hide()
        NextMiniwindowsController.shared.hide()
        TaskManagerController.shared.stop()
        ThemeManager.shared.clearActiveTheme()
        ThemeManager.shared.restoreWallpapers()
        ThemeSpaces.shared.evaluate()   // its windows back on every Space, the shader back if it paused
        // Also stop the CRT overlay when disabling theme
        if isActive { disableAll() }
        rebuildMenu()
    }

    @objc private func toggleDock() {
        let settings = AppSettings.shared
        settings.dockEnabled.toggle()
        if settings.dockEnabled {
            DockController.shared.start()
        } else {
            DockController.shared.stop()
        }
        rebuildMenu()
    }

    // MARK: - Screenshot with Shader

    /// Capture the full screen including the active CRT shader overlay and save to Desktop.
    func captureScreenshotWithShader() {
        guard isActive || retroViewport.isActive else {
            // Flash the menu bar icon to indicate no shader is active
            NSSound.beep()
            print("[Screenshot] No shader active — nothing to capture")
            return
        }

        // Brief delay to let any hotkey UI (key-up flash) settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.performScreenshotCapture()
        }
    }

    private func performScreenshotCapture() {
        // Capture the entire main display including all windows (shader overlay is a window)
        let displayID = CGMainDisplayID()
        guard let cgImage = CGDisplayCreateImage(displayID) else {
            print("[Screenshot] CGDisplayCreateImage failed")
            NSSound.beep()
            return
        }

        let image = NSImage(cgImage: cgImage, size: NSSize(
            width: CGFloat(cgImage.width),
            height: CGFloat(cgImage.height)
        ))

        // Save to Desktop with timestamp
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = dateFormatter.string(from: Date())
        let filename = "RetroMac Screenshot \(timestamp).png"
        let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        let fileURL = desktopURL.appendingPathComponent(filename)

        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            print("[Screenshot] Image conversion failed")
            NSSound.beep()
            return
        }

        do {
            try pngData.write(to: fileURL)
            print("[Screenshot] Saved to \(fileURL.path)")

            // Play camera shutter sound
            NSSound(named: "Grab")?.play()

            // Brief white flash on the overlay window for visual feedback
            flashScreenshotFeedback()
        } catch {
            print("[Screenshot] Save failed: \(error)")
            NSSound.beep()
        }
    }

    private func flashScreenshotFeedback() {
        guard let screen = NSScreen.main else { return }
        let flashWindow = NSWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        flashWindow.level = NSWindow.Level(rawValue: 100)
        flashWindow.isOpaque = false
        flashWindow.backgroundColor = NSColor.white.withAlphaComponent(0.4)
        flashWindow.collectionBehavior = [.canJoinAllSpaces, .stationary]
        flashWindow.ignoresMouseEvents = true
        flashWindow.orderFront(nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            flashWindow.orderOut(nil)
        }
    }

    // MARK: - Doom Launcher

    @objc private func launchDoom() {
        // Auto-install GZDoom on demand (same as Raze for Duke Nukem), then retry.
        guard FileManager.default.fileExists(atPath: "/Applications/GZDoom.app") else {
            ensureGZDoom(gameName: "Doom") { [weak self] in self?.launchDoom() }
            return
        }

        // Find a Doom WAD file — check user-configured WAD folder first, then defaults
        let gameSettings = AppSettings.shared
        let wadFolder = gameSettings.doomWadFolder
        let fm = FileManager.default

        // Build WAD search list: user folder contents first, then fallback paths
        var wadSearchPaths: [String] = []
        if let contents = try? fm.contentsOfDirectory(atPath: wadFolder) {
            let wadNames = contents.filter { $0.lowercased().hasSuffix(".wad") }.sorted { a, b in
                // Prefer full WADs: Doom2 > Doom1 > others
                let priority: (String) -> Int = { name in
                    let l = name.lowercased()
                    if l.contains("doom2") { return 0 }
                    if l.contains("plutonia") || l.contains("tnt") { return 1 }
                    if l.contains("doom") { return 2 }
                    return 3
                }
                return priority(a) < priority(b)
            }
            wadSearchPaths += wadNames.map { wadFolder + "/" + $0 }
        }
        wadSearchPaths += [
            "/Applications/GZDoom.app/Contents/MacOS/DOOM1.WAD",
        ]
        if let bundleWad = Bundle.main.resourcePath.map({ $0 + "/DOOM1.WAD" }) {
            wadSearchPaths.append(bundleWad)
        }

        guard let wadPath = wadSearchPaths.first(where: { fm.fileExists(atPath: $0) }) else {
            let alert = NSAlert()
            alert.messageText = L("No Doom WAD Found")
            alert.informativeText = String(format: L("Place a Doom WAD file (DOOM1.WAD, DOOM2.WAD, etc.) in:\n%@\n\nYou can change the WAD folder in Settings → Games."), wadFolder)
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
            return
        }

        // Read window size from settings
        let winW = gameSettings.doomWindowWidth
        let winH = gameSettings.doomWindowHeight

        // Launch GZDoom via open -a to let macOS handle the app bundle properly
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        var args = [
            "-a", "/Applications/GZDoom.app",
            "--args",
            "-iwad", wadPath,
            "+vid_fullscreen", "0",
            "+win_w", "\(winW)", "+win_h", "\(winH)",
            "-width", "\(winW)", "-height", "\(winH)"
        ]

        // Load native CRT shader PK3 if bundled and any shader is enabled
        let crtEnabled = gameSettings.gamesCRTEnabled
        let vhsEnabled = false
        let warpEnabled = gameSettings.gamesCRTEnabled
        if (crtEnabled || vhsEnabled || warpEnabled),
           let crtPath = Bundle.main.path(forResource: "RetroMac-CRT", ofType: "pk3") {
            args.append(contentsOf: ["-file", crtPath])
            args.append(contentsOf: [
                "+SH_CRTEnable", crtEnabled ? "true" : "false",
                "+SH_VHSEnable", vhsEnabled ? "true" : "false",
                "+SH_WarpEnable", warpEnabled ? "true" : "false"
            ])
            print("[Doom] Loading CRT shader: \(crtPath) (CRT:\(crtEnabled) VHS:\(vhsEnabled) Warp:\(warpEnabled))")
        }

        process.arguments = args
        do {
            try process.run()
            print("[Doom] Launched GZDoom with \(wadPath)")
        } catch {
            print("[Doom] Failed to launch: \(error)")
        }
    }

    // MARK: - Duke Nukem 3D Launcher (Raze)

    /// Entry point: ensures Raze + GRP are present, then launches
    @objc private func launchDuke3D() {
        let fm = FileManager.default

        // Step 1: Ensure Raze is installed
        if !fm.fileExists(atPath: "/Applications/Raze.app") {
            print("[Duke3D] Raze not found — installing automatically…")
            installRaze { [weak self] success in
                guard success else { return }
                self?.ensureDuke3DGRPAndLaunch()
            }
            return
        }

        ensureDuke3DGRPAndLaunch()
    }

    /// Step 2: Ensure DUKE3D.GRP exists, then launch
    private func ensureDuke3DGRPAndLaunch() {
        if let grpPath = findDuke3DGRP() {
            launchRazeWithGRP(grpPath: grpPath, gameName: "Duke Nukem 3D")
        } else {
            print("[Duke3D] GRP not found — downloading shareware…")
            downloadDuke3DShareware { [weak self] grpPath in
                if let grpPath = grpPath {
                    self?.launchRazeWithGRP(grpPath: grpPath, gameName: "Duke Nukem 3D")
                }
            }
        }
    }

    /// Search for DUKE3D.GRP in configured folder, common paths, and bundle
    private func findDuke3DGRP() -> String? {
        let fm = FileManager.default
        let grpFolder = AppSettings.shared.razeGrpFolder
        try? fm.createDirectory(atPath: grpFolder, withIntermediateDirectories: true, attributes: nil)

        var grpSearchPaths: [String] = []

        // User-configured folder
        if let contents = try? fm.contentsOfDirectory(atPath: grpFolder) {
            let grpFiles = contents.filter { $0.lowercased().hasSuffix(".grp") }.sorted { a, b in
                let priority: (String) -> Int = { name in
                    let l = name.lowercased()
                    if l.contains("duke3d") { return 0 }
                    return 1
                }
                return priority(a) < priority(b)
            }
            grpSearchPaths += grpFiles.map { grpFolder + "/" + $0 }
        }

        // Common Raze/Duke3D paths
        let homeDir = NSHomeDirectory()
        grpSearchPaths += [
            homeDir + "/Library/Application Support/Raze/DUKE3D.GRP",
            homeDir + "/Library/Application Support/Raze/duke3d.grp",
            "/Applications/Raze.app/Contents/MacOS/DUKE3D.GRP",
        ]

        // Bundled shareware
        if let bundleGrp = Bundle.main.resourcePath.map({ $0 + "/DUKE3D.GRP" }) {
            grpSearchPaths.append(bundleGrp)
        }

        return grpSearchPaths.first(where: { fm.fileExists(atPath: $0) })
    }

    /// Shared Raze launcher for Duke3D and Shadow Warrior
    private func launchRazeWithGRP(grpPath: String, gameName: String) {
        let settings = AppSettings.shared
        let winW = settings.razeWindowWidth
        let winH = settings.razeWindowHeight

        // Patch raze.ini to force windowed mode and correct size
        patchRazeConfig(width: winW, height: winH)

        // Launch Raze binary directly (open -a doesn't reliably pass args)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/Applications/Raze.app/Contents/MacOS/raze")
        var args = ["-iwad", grpPath]

        // NOTE: The RetroMac-CRT.pk3 is deliberately NOT loaded here. It drives its
        // post-process shader from a GZDoom StaticEventHandler/RenderOverlay(RenderEvent)
        // that sets the uniforms each frame — a rendering API Raze's (Build-engine)
        // ZScript VM doesn't implement. Injecting it made Raze abort at script-compile
        // time ("unknown base class StaticEventHandler", "RenderEvent as a type", …), so
        // Duke Nukem 3D / Shadow Warrior wouldn't launch at all. The CRT toggle only
        // applies to the GZDoom-based games (Doom/Freedoom).
        if settings.gamesCRTEnabled {
            print("[\(gameName)] CRT shader skipped — not supported by Raze's Build engine")
        }

        process.arguments = args

        // Set working directory so Raze finds its pk3
        process.currentDirectoryURL = URL(fileURLWithPath: "/Applications/Raze.app/Contents/MacOS")

        do {
            try process.run()
            print("[\(gameName)] Launched Raze with \(grpPath) (\(winW)x\(winH) windowed)")
        } catch {
            print("[\(gameName)] Failed to launch: \(error)")
        }
    }

    /// Patch raze.ini to enforce windowed mode and window size
    private func patchRazeConfig(width: Int, height: Int) {
        let iniPath = NSHomeDirectory() + "/Library/Preferences/raze.ini"
        let fm = FileManager.default

        guard fm.fileExists(atPath: iniPath),
              var content = try? String(contentsOfFile: iniPath, encoding: .utf8) else {
            // No config yet — Raze will create one on first launch; write a minimal one
            let dir = NSHomeDirectory() + "/Library/Preferences"
            try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: nil)
            let minimal = """
            [GlobalSettings]
            vid_fullscreen=false
            vid_defwidth=\(width)
            vid_defheight=\(height)
            win_w=\(width)
            win_h=\(height)

            """
            try? minimal.write(toFile: iniPath, atomically: true, encoding: .utf8)
            print("[Duke3D] Created raze.ini with windowed \(width)x\(height)")
            return
        }

        let replacements: [(String, String)] = [
            ("vid_fullscreen=true", "vid_fullscreen=false"),
            ("vid_nativefullscreen=true", "vid_nativefullscreen=false"),
        ]
        for (old, new) in replacements {
            content = content.replacingOccurrences(of: old, with: new)
        }

        // Update window size values
        let sizePatterns: [(String, String)] = [
            ("vid_defwidth=", "vid_defwidth=\(width)"),
            ("vid_defheight=", "vid_defheight=\(height)"),
            ("win_w=", "win_w=\(width)"),
            ("win_h=", "win_h=\(height)"),
        ]
        for (prefix, replacement) in sizePatterns {
            if let range = content.range(of: prefix) {
                // Find end of line from prefix
                let lineStart = range.lowerBound
                let afterPrefix = range.upperBound
                let lineEnd = content[afterPrefix...].firstIndex(of: "\n") ?? content.endIndex
                content.replaceSubrange(lineStart..<lineEnd, with: replacement)
            }
        }

        try? content.write(toFile: iniPath, atomically: true, encoding: .utf8)
        print("[Duke3D] Patched raze.ini: windowed \(width)x\(height)")
    }

    // MARK: - Heretic Launcher (GZDoom)

    /// Same as the menu entry, from the launcher flyout. The flyout has to close first: a crash
    /// screen with a popover still floating over it looks like a bug, not a crash.
    func launcherCrashNow() {
        LauncherController.shared.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.crashNow() }
    }

    @objc private func openDiskBox() { FloppyBoxWindow.show() }
    @objc private func openDotMatrix() { DotMatrixWindow.show() }

    @objc private func crashNow() {
        guard let countdown = crashPermitted() else { return }
        CrashScheduler.shared.fire(source: .manual, countdown: countdown)
    }

    /// The Zip drive on the desktop was opened. No countdown, whatever Party mode says: the
    /// user just double-clicked the thing, and the drive answers at once.
    func openZipDrive() {
        guard crashPermitted() != nil else { return }
        CrashScheduler.shared.fire(scenarioID: "win-zip-click-of-death", source: .manual)
    }

    /// Whether a crash may be staged right now, and with what countdown. nil = it may not, and
    /// the user has been told why (or shown the unlock screen).
    private func crashPermitted() -> Int? {
        guard LicenseManager.shared.isLicensed else { presentUnlockScreen(); return nil }
        let hold = CrashScheduler.shared.hold(ignoringSchedule: true)
        guard hold == .ready else {
            let alert = NSAlert()
            alert.messageText = L("Not right now")
            alert.informativeText = L(hold.explanation)
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
            return nil
        }
        return AppSettings.shared.crashMode == "party" ? AppSettings.shared.crashCountdown : 0
    }

    @objc func openGameLibrary() {
        GameLibraryWindowController.shared.show()
    }

    @objc private func launchHeretic() {
        guard FileManager.default.fileExists(atPath: "/Applications/GZDoom.app") else {
            ensureGZDoom(gameName: "Heretic") { [weak self] in self?.launchHeretic() }
            return
        }

        // Find HERETIC1.WAD
        let settings = AppSettings.shared
        let wadFolder = settings.doomWadFolder  // shares folder with Doom
        let fm = FileManager.default

        var wadPaths: [String] = []
        if let contents = try? fm.contentsOfDirectory(atPath: wadFolder) {
            wadPaths += contents.filter { $0.lowercased().contains("heretic") && $0.lowercased().hasSuffix(".wad") }
                .map { wadFolder + "/" + $0 }
        }
        // Bundled shareware
        if let bundled = Bundle.main.resourcePath.map({ $0 + "/HERETIC1.WAD" }) {
            wadPaths.append(bundled)
        }

        guard let wadPath = wadPaths.first(where: { fm.fileExists(atPath: $0) }) else {
            // Auto-download shareware
            downloadHereticShareware()
            return
        }

        launchGZDoomGame(wadPath: wadPath, gameName: "Heretic")
    }

    /// Shared GZDoom launcher for Doom-engine games (Heretic, etc.)
    private func launchGZDoomGame(wadPath: String, gameName: String) {
        let settings = AppSettings.shared
        let winW = settings.doomWindowWidth
        let winH = settings.doomWindowHeight

        // Detect shareware WAD — GZDoom blocks -file with shareware IWADs
        let wadName = (wadPath as NSString).lastPathComponent.lowercased()
        let isShareware = wadName.hasPrefix("doom1") || wadName.hasPrefix("heretic1")
            || wadName.hasPrefix("hexen") && wadName.contains("demo")
            || wadName.hasPrefix("strife0")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        var args = [
            "-a", "/Applications/GZDoom.app",
            "--args",
            "-iwad", wadPath,
            "+vid_fullscreen", "0",
            "+win_w", "\(winW)", "+win_h", "\(winH)",
            "-width", "\(winW)", "-height", "\(winH)"
        ]

        // Load CRT shader PK3 if enabled (NOT compatible with shareware WADs —
        // GZDoom blocks -file with shareware IWADs, so shader is simply skipped)
        let crtEnabled = settings.gamesCRTEnabled
        if isShareware {
            print("[\(gameName)] Shareware WAD detected — native PK3 shader not supported, skipping")
        } else if crtEnabled, let crtPath = Bundle.main.path(forResource: "RetroMac-CRT", ofType: "pk3") {
            args.append(contentsOf: ["-file", crtPath, "+SH_CRTEnable", "true"])
            print("[\(gameName)] Loading CRT shader PK3")
        }

        process.arguments = args
        do {
            try process.run()
            print("[\(gameName)] Launched GZDoom with \(wadPath)")
        } catch {
            print("[\(gameName)] Failed to launch: \(error)")
        }
    }

    /// Fetch the Heretic shareware WAD.
    ///
    /// `startWhenDone` is what the two callers differ in: launching Heretic without data has
    /// always downloaded and then started the game, which is right there and wrong in the Game
    /// Library, where the press meant "get me the data" and starting a game unasked would be a
    /// surprise. The default keeps the launcher's behaviour.
    private func downloadHereticShareware(startWhenDone: Bool = true,
                                          completion: ((Bool) -> Void)? = nil) {
        let targetDir = AppSettings.shared.doomWadFolder
        let targetWAD = targetDir + "/HERETIC1.WAD"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true, attributes: nil)

        // Never overwrites: a retail HERETIC.WAD and this one live side by side, and a second
        // press must not spend five megabytes to replace a file with itself.
        if fm.fileExists(atPath: targetWAD) {
            if startWhenDone { launchHeretic() }
            completion?(true)
            return
        }

        let progressWindow = createProgressWindow(title: L("Downloading Heretic…"), detail: L("Downloading Heretic Shareware…"))

        guard let url = URL(string: "https://archive.org/download/hereticsw/hereticsw.zip") else {
            progressWindow.close(); completion?(false); return
        }

        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            guard let tempURL = tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Download failed.")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion?(false)
                }
                return
            }

            let tempDir = NSTemporaryDirectory() + "heretic_extract"
            try? fm.removeItem(atPath: tempDir)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", "-j", tempURL.path, "-d", tempDir]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try? unzip.run()
            unzip.waitUntilExit()

            // Find HERETIC1.WAD
            var found: String?
            if let contents = try? fm.contentsOfDirectory(atPath: tempDir) {
                found = contents.first(where: { $0.lowercased().contains("heretic") && $0.lowercased().hasSuffix(".wad") })
                    .map { tempDir + "/" + $0 }
            }

            if let src = found {
                try? fm.copyItem(atPath: src, toPath: targetWAD)
                print("[Heretic] Shareware WAD installed to \(targetWAD)")
            }
            try? fm.removeItem(atPath: tempDir)

            DispatchQueue.main.async {
                progressWindow.close()
                if fm.fileExists(atPath: targetWAD) {
                    if startWhenDone { self?.launchHeretic() }
                    completion?(true)
                } else {
                    let alert = NSAlert()
                    alert.messageText = L("Extraction Failed")
                    alert.informativeText = L("HERETIC1.WAD not found in archive.")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion?(false)
                }
            }
        }.resume()
    }

    /// Fetch the Doom shareware episode.
    ///
    /// The whole 1995 shareware package, `doom.ZIP`, is a plain file in the item rather than a
    /// member to be extracted on the fly, so it arrives with a real Content-Length and one
    /// unzip gets DOOM1.WAD out of it. 2,431,248 bytes in, a 4,196,020-byte IWAD out; both
    /// measured.
    ///
    /// DOOM1.WAD and a retail DOOM.WAD live side by side, and `launchDoomIWAD` sorts its
    /// candidates, so "doom.wad" is still chosen ahead of "doom1.wad" where both are present.
    private func downloadDoomShareware(completion: @escaping (Bool) -> Void) {
        let targetDir = AppSettings.shared.doomWadFolder
        let targetWAD = targetDir + "/DOOM1.WAD"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true, attributes: nil)
        if fm.fileExists(atPath: targetWAD) { completion(true); return }

        let progressWindow = createProgressWindow(title: L("Downloading Doom…"),
                                                  detail: L("Downloading Shareware Episode 1: Knee-Deep in the Dead…"))
        guard let url = URL(string: "https://archive.org/download/DoomsharewareEpisode/doom.ZIP") else {
            progressWindow.close(); completion(false); return
        }

        URLSession.shared.downloadTask(with: url) { tempURL, _, error in
            guard let tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Could not download the Doom shareware episode.")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion(false)
                }
                return
            }

            let tempDir = NSTemporaryDirectory() + "doom_extract_\(ProcessInfo.processInfo.processIdentifier)"
            try? fm.removeItem(atPath: tempDir)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", "-j", tempURL.path, "-d", tempDir]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try? unzip.run()
            unzip.waitUntilExit()

            // The package also carries DOOM.EXE and the order form, so the WAD is picked by name
            // rather than by taking whatever came out first.
            if let contents = try? fm.contentsOfDirectory(atPath: tempDir),
               let wad = contents.first(where: { $0.lowercased() == "doom1.wad" }) {
                try? fm.copyItem(atPath: tempDir + "/" + wad, toPath: targetWAD)
                print("[Doom] Shareware WAD installed to \(targetWAD)")
            }
            try? fm.removeItem(atPath: tempDir)

            DispatchQueue.main.async {
                progressWindow.close()
                if fm.fileExists(atPath: targetWAD) {
                    completion(true)
                } else {
                    let alert = NSAlert()
                    alert.messageText = L("Extraction Failed")
                    alert.informativeText = L("DOOM1.WAD not found in the archive.")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion(false)
                }
            }
        }.resume()
    }

    // MARK: - Shadow Warrior Launcher (Raze)

    @objc private func launchShadowWarrior() {
        let fm = FileManager.default

        if !fm.fileExists(atPath: "/Applications/Raze.app") {
            installRaze { [weak self] success in
                guard success else { return }
                self?.ensureSWGRPAndLaunch()
            }
            return
        }
        ensureSWGRPAndLaunch()
    }

    private func ensureSWGRPAndLaunch() {
        if let grpPath = findSWGRP() {
            launchRazeWithGRP(grpPath: grpPath, gameName: "Shadow Warrior")
        } else {
            downloadSWShareware { [weak self] path in
                if let path = path {
                    self?.launchRazeWithGRP(grpPath: path, gameName: "Shadow Warrior")
                }
            }
        }
    }

    private func findSWGRP() -> String? {
        let fm = FileManager.default
        let grpFolder = AppSettings.shared.razeGrpFolder
        try? fm.createDirectory(atPath: grpFolder, withIntermediateDirectories: true, attributes: nil)

        var paths: [String] = []
        if let contents = try? fm.contentsOfDirectory(atPath: grpFolder) {
            paths += contents.filter { $0.lowercased() == "sw.grp" }.map { grpFolder + "/" + $0 }
        }
        let home = NSHomeDirectory()
        paths += [
            home + "/Library/Application Support/Raze/SW.GRP",
            home + "/Library/Application Support/Raze/sw.grp",
        ]
        return paths.first(where: { fm.fileExists(atPath: $0) })
    }

    private func downloadSWShareware(completion: @escaping (String?) -> Void) {
        let targetDir = AppSettings.shared.razeGrpFolder
        let targetGRP = targetDir + "/SW.GRP"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true, attributes: nil)

        if fm.fileExists(atPath: targetGRP) { completion(targetGRP); return }

        let progressWindow = createProgressWindow(title: L("Downloading Shadow Warrior…"), detail: L("Downloading Shadow Warrior Shareware…"))
        guard let url = URL(string: "https://archive.org/download/swp426shadowwarriorshareware/Swp426.zip") else {
            progressWindow.close(); completion(nil); return
        }

        URLSession.shared.downloadTask(with: url) { tempURL, _, error in
            guard let tempURL = tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert(); alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Download failed.")
                    alert.addButton(withTitle: L("OK")); alert.runModal()
                    completion(nil)
                }
                return
            }

            let tempDir = NSTemporaryDirectory() + "sw_extract"
            try? fm.removeItem(atPath: tempDir)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)

            // DO NOT use -j flag — file is in Swp426/ subfolder
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", tempURL.path, "-d", tempDir]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try? unzip.run()
            unzip.waitUntilExit()

            // Find SW.GRP recursively
            var found: String?
            if let enumerator = fm.enumerator(atPath: tempDir) {
                while let file = enumerator.nextObject() as? String {
                    if file.lowercased().hasSuffix("/sw.grp") || file.lowercased() == "sw.grp" {
                        found = tempDir + "/" + file
                        break
                    }
                }
            }

            if let src = found {
                try? fm.removeItem(atPath: targetGRP)
                try? fm.copyItem(atPath: src, toPath: targetGRP)
                print("[ShadowWarrior] Shareware GRP installed to \(targetGRP)")
            }
            try? fm.removeItem(atPath: tempDir)

            DispatchQueue.main.async {
                progressWindow.close()
                completion(fm.fileExists(atPath: targetGRP) ? targetGRP : nil)
            }
        }.resume()
    }

    // MARK: - Freedoom Launcher (GZDoom)

    @objc private func launchFreedoom() {
        let fm = FileManager.default

        // Auto-install GZDoom on demand, then retry.
        guard fm.fileExists(atPath: "/Applications/GZDoom.app") else {
            ensureGZDoom(gameName: "Freedoom") { [weak self] in self?.launchFreedoom() }
            return
        }
        ensureFreedoomAndLaunch()
    }

    private func ensureFreedoomAndLaunch() {
        let settings = AppSettings.shared
        let wadDir = settings.doomWadFolder
        let freedoomWAD = wadDir + "/freedoom1.wad"
        let fm = FileManager.default

        if fm.fileExists(atPath: freedoomWAD) {
            launchFreedoomGame(wadPath: freedoomWAD)
        } else {
            downloadFreedoom { [weak self] success in
                if success {
                    self?.launchFreedoomGame(wadPath: freedoomWAD)
                }
            }
        }
    }

    private func launchFreedoomGame(wadPath: String) {
        let settings = AppSettings.shared
        let winW = settings.doomWindowWidth
        let winH = settings.doomWindowHeight

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        var args = [
            "-a", "/Applications/GZDoom.app",
            "--args",
            "-iwad", wadPath,
            "+vid_fullscreen", "0",
            "+win_w", "\(winW)", "+win_h", "\(winH)",
            "-width", "\(winW)", "-height", "\(winH)"
        ]

        // Load native CRT shader PK3 — Freedoom is NOT shareware, -file always works
        if settings.gamesCRTEnabled,
           let crtPath = Bundle.main.path(forResource: "RetroMac-CRT", ofType: "pk3") {
            args.append(contentsOf: ["-file", crtPath, "+SH_CRTEnable", "true"])
            print("[Freedoom] Loading CRT shader PK3")
        }

        process.arguments = args
        do {
            try process.run()
            print("[Freedoom] Launched GZDoom with \(wadPath)")
        } catch {
            print("[Freedoom] Failed to launch: \(error)")
        }
    }

    private func downloadFreedoom(completion: @escaping (Bool) -> Void) {
        let settings = AppSettings.shared
        let wadDir = settings.doomWadFolder
        let targetWAD = wadDir + "/freedoom1.wad"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: wadDir, withIntermediateDirectories: true, attributes: nil)

        if fm.fileExists(atPath: targetWAD) { completion(true); return }

        let progressWindow = createProgressWindow(title: L("Downloading Freedoom…"), detail: L("Downloading Freedoom Phase 1…"))
        guard let url = URL(string: "https://github.com/freedoom/freedoom/releases/download/v0.13.0/freedoom-0.13.0.zip") else {
            progressWindow.close(); completion(false); return
        }

        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            guard let tempURL = tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Download failed.")
                    alert.addButton(withTitle: L("OK")); alert.runModal()
                    completion(false)
                }
                return
            }

            DispatchQueue.main.async {
                self?.updateProgressWindow(progressWindow, detail: L("Extracting freedoom1.wad…"))
            }

            let tempDir = NSTemporaryDirectory() + "freedoom_extract"
            try? fm.removeItem(atPath: tempDir)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", tempURL.path, "-d", tempDir]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try? unzip.run()
            unzip.waitUntilExit()

            // Find freedoom1.wad recursively
            var found: String?
            if let enumerator = fm.enumerator(atPath: tempDir) {
                while let file = enumerator.nextObject() as? String {
                    if file.lowercased().hasSuffix("freedoom1.wad") {
                        found = tempDir + "/" + file
                        break
                    }
                }
            }

            if let src = found {
                try? fm.removeItem(atPath: targetWAD)
                try? fm.copyItem(atPath: src, toPath: targetWAD)
                print("[Freedoom] freedoom1.wad installed to \(targetWAD)")
            }
            try? fm.removeItem(atPath: tempDir)

            DispatchQueue.main.async {
                progressWindow.close()
                completion(fm.fileExists(atPath: targetWAD))
            }
        }.resume()
    }

    // MARK: - Quake Launcher (vkQuake)

    @objc private func launchQuake() {
        let fm = FileManager.default
        let vkQuakePath = "/Applications/vkQuake.app"

        guard fm.fileExists(atPath: vkQuakePath) else {
            ensureEngineApp(named: "vkQuake", gameName: "Quake", size: "~11 MB",
                            source: "github.com/MacSourcePorts/vkQuake",
                            install: installVkQuake) { [weak self] in self?.launchQuake() }
            return
        }

        let settings = AppSettings.shared
        let basePath = settings.quakeBasePath
        let pakPath = basePath + "/id1/PAK0.PAK"

        if fm.fileExists(atPath: pakPath) {
            launchVkQuake(basePath: basePath)
        } else {
            downloadQuakeShareware { [weak self] success in
                if success {
                    self?.launchVkQuake(basePath: basePath)
                }
            }
        }
    }

    private func launchVkQuake(basePath: String) {
        let appURL = URL(fileURLWithPath: "/Applications/vkQuake.app")
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = ["-basedir", basePath]
        let preset = AppSettings.shared.quakeLitePreset
        print("[Quake] Launching vkQuake with preset=\(preset) basedir=\(basePath)")

        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { [weak self] app, error in
            if let error = error {
                print("[Quake] Failed to launch vkQuake: \(error)")
                return
            }
            let bundleID = app?.bundleIdentifier ?? "com.macsourceports.vkQuake"
            print("[Quake] Launched vkQuake (bundleID=\(bundleID))")

            guard preset != "none" else {
                print("[Quake] No overlay (preset=none)")
                return
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                print("[Quake] Applying overlay: \(preset) to \(bundleID)")
                self?.applyLiteOverlayToApp(bundleID: bundleID, presetID: preset)
            }
        }
    }

    // MARK: - Quake II Launcher (Yamagi Quake II)

    @objc private func launchQuake2() {
        let fm = FileManager.default
        // `yquake2.app` first: that is what the notarized macOS build is called. Only the two
        // older spellings were checked before, so even a hand-installed engine went unseen.
        let actualPath = InternetArchive.Engine.yquake2.appPaths.first { fm.fileExists(atPath: $0) }

        guard let appPath = actualPath else {
            ensureEngineApp(named: "Yamagi Quake II", gameName: "Quake II", size: "~7 MB",
                            source: "github.com/MacSourcePorts/yquake2",
                            install: installYQuake2) { [weak self] in self?.launchQuake2() }
            return
        }

        let settings = AppSettings.shared
        let basePath = settings.quake2BasePath
        let pakPath = basePath + "/baseq2/pak0.pak"

        if fm.fileExists(atPath: pakPath) {
            launchYamagiQuake2(appPath: appPath, basePath: basePath)
        } else {
            downloadQuake2Demo { [weak self] success in
                if success {
                    self?.launchYamagiQuake2(appPath: appPath, basePath: basePath)
                }
            }
        }
    }

    private func launchYamagiQuake2(appPath: String, basePath: String) {
        let appURL = URL(fileURLWithPath: appPath)
        let config = NSWorkspace.OpenConfiguration()
        // `basePath` was only ever TESTED for baseq2/pak0.pak and never handed to the engine,
        // unlike launchVkQuake. Anything installed outside the engine's own default folder was
        // therefore found by the check and then ignored at launch.
        //
        // The flag is `-datadir`, NOT the `-basedir` vkQuake takes: yquake2 documents `-datadir`
        // as the unicode-safe replacement for the old `+set basedir`, and does not accept a bare
        // `-basedir` at all.
        config.arguments = ["-datadir", basePath]
        let preset = AppSettings.shared.quake2LitePreset
        print("[Quake2] Launching Yamagi Quake II with preset=\(preset) datadir=\(basePath)")

        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { [weak self] app, error in
            if let error = error {
                print("[Quake2] Failed to launch Yamagi Quake II: \(error)")
                return
            }
            let bundleID = app?.bundleIdentifier ?? "org.yamagi.quake2"
            print("[Quake2] Launched Yamagi Quake II (bundleID=\(bundleID))")

            guard preset != "none" else {
                print("[Quake2] No overlay (preset=none)")
                return
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                print("[Quake2] Applying overlay: \(preset) to \(bundleID)")
                self?.applyLiteOverlayToApp(bundleID: bundleID, presetID: preset)
            }
        }
    }

    /// Apply a Lite overlay to an app by bundle ID (used for Quake engines).
    /// Polls until the app window is found (up to 10 seconds) to avoid the fullscreen fallback.
    private func applyLiteOverlayToApp(bundleID: String, presetID: String, attempt: Int = 0) {
        // Check if the app window is visible yet
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        let hasWindow: Bool = {
            guard let pid = apps.first?.processIdentifier,
                  let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
            return windowList.contains { info in
                guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                      ownerPID == pid,
                      let boundsDict = info[kCGWindowBounds as String] as? NSDictionary else { return false }
                var rect = CGRect.zero
                guard CGRectMakeWithDictionaryRepresentation(boundsDict, &rect) else { return false }
                return rect.width > 100 && rect.height > 100
            }
        }()

        if !hasWindow && attempt < 10 {
            // Retry in 1 second
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.applyLiteOverlayToApp(bundleID: bundleID, presetID: presetID, attempt: attempt + 1)
            }
            print("[RetroMac] Waiting for \(bundleID) window… (attempt \(attempt + 1))")
            return
        }

        let overlay = CRTLiteOverlay()
        overlay.startForApp(bundleID: bundleID, preset: presetID)
        self.crtLiteOverlay = overlay
        self.isActive = true
        self.currentPresetName = presetID
        updateMenuBarIcon()
        rebuildMenu()
        print("[RetroMac] Applied \(presetID) overlay to \(bundleID)")
    }

    private func downloadQuake2Demo(completion: @escaping (Bool) -> Void) {
        let settings = AppSettings.shared
        let basePath = settings.quake2BasePath
        let baseq2Path = basePath + "/baseq2"
        let targetPAK = baseq2Path + "/pak0.pak"
        let fm = FileManager.default

        try? fm.createDirectory(atPath: baseq2Path, withIntermediateDirectories: true, attributes: nil)
        if fm.fileExists(atPath: targetPAK) { completion(true); return }

        let progressWindow = createProgressWindow(title: L("Downloading Quake II…"), detail: L("Downloading Quake II Demo…"))
        // id Software's own FTP tree, mirrored at the GWDG in Göttingen. The `quake-ii-demo`
        // Archive item this used to point at has been taken down — its metadata API returns
        // nothing and the file answers 503 — so this download had stopped working. The mirror
        // serves the original `q2-314-demo-x86.exe`, 39,015,499 bytes, Last-Modified March 1998,
        // and its baseq2/pak0.pak is byte-identical to the one in the official demo installer.
        guard let url = URL(string: "https://ftp.gwdg.de/pub/misc/ftp.idsoftware.com/idstuff/quake2/q2-314-demo-x86.exe") else {
            progressWindow.close(); completion(false); return
        }

        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            guard let tempURL = tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Download failed.")
                    alert.addButton(withTitle: L("OK")); alert.runModal()
                    completion(false)
                }
                return
            }

            DispatchQueue.main.async {
                self?.updateProgressWindow(progressWindow, detail: L("Extracting pak0.pak…"))
            }

            let tempDir = NSTemporaryDirectory() + "quake2_extract"
            try? fm.removeItem(atPath: tempDir)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", tempURL.path, "-d", tempDir]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try? unzip.run()
            unzip.waitUntilExit()

            var found: String?
            if let enumerator = fm.enumerator(atPath: tempDir) {
                while let file = enumerator.nextObject() as? String {
                    if file.lowercased().hasSuffix("pak0.pak") {
                        found = tempDir + "/" + file
                        break
                    }
                }
            }

            if let src = found {
                try? fm.removeItem(atPath: targetPAK)
                try? fm.copyItem(atPath: src, toPath: targetPAK)
                print("[Quake2] pak0.pak installed to \(targetPAK)")
            }
            try? fm.removeItem(atPath: tempDir)

            DispatchQueue.main.async {
                progressWindow.close()
                completion(fm.fileExists(atPath: targetPAK))
            }
        }.resume()
    }

    @discardableResult
    private func runUnzip(_ zipPath: String, into dir: String) -> Bool {
        TrustedDownloadInstaller.unzip(URL(fileURLWithPath: zipPath), into: URL(fileURLWithPath: dir))
    }

    private func downloadQuakeShareware(completion: @escaping (Bool) -> Void) {
        let settings = AppSettings.shared
        let basePath = settings.quakeBasePath
        let id1Path = basePath + "/id1"
        let targetPAK = id1Path + "/PAK0.PAK"
        let fm = FileManager.default

        try? fm.createDirectory(atPath: id1Path, withIntermediateDirectories: true, attributes: nil)
        if fm.fileExists(atPath: targetPAK) { completion(true); return }

        let progressWindow = createProgressWindow(title: L("Downloading Quake…"), detail: L("Downloading Quake Shareware (Episode 1)…"))
        guard let url = URL(string: "https://archive.org/download/quakeshareware/QUAKE_SW.zip") else {
            progressWindow.close(); completion(false); return
        }

        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            guard let tempURL = tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Download failed.")
                    alert.addButton(withTitle: L("OK")); alert.runModal()
                    completion(false)
                }
                return
            }

            DispatchQueue.main.async {
                self?.updateProgressWindow(progressWindow, detail: L("Extracting PAK0.PAK…"))
            }

            let tempDir = NSTemporaryDirectory() + "quake_extract"
            try? fm.removeItem(atPath: tempDir)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", tempURL.path, "-d", tempDir]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            try? unzip.run()
            unzip.waitUntilExit()

            // Find PAK0.PAK recursively (it's at QUAKE_SW/ID1/PAK0.PAK)
            var found: String?
            if let enumerator = fm.enumerator(atPath: tempDir) {
                while let file = enumerator.nextObject() as? String {
                    if file.lowercased().hasSuffix("pak0.pak") {
                        found = tempDir + "/" + file
                        break
                    }
                }
            }

            if let src = found {
                try? fm.removeItem(atPath: targetPAK)
                try? fm.copyItem(atPath: src, toPath: targetPAK)
                print("[Quake] PAK0.PAK installed to \(targetPAK)")
            }
            try? fm.removeItem(atPath: tempDir)

            DispatchQueue.main.async {
                progressWindow.close()
                completion(fm.fileExists(atPath: targetPAK))
            }
        }.resume()
    }

    // MARK: - Raze Auto-Install

    /// Download and install Raze.app (Duke Nukem 3D / Shadow Warrior) from GitHub.
    private func installRaze(completion: @escaping (Bool) -> Void) {
        installZDoomApp(repo: "ZDoom/Raze", appName: "Raze", label: "Duke3D", completion: completion)
    }

    /// Download and install GZDoom.app from GitHub — same publisher and macOS packaging
    /// as Raze; Doom, Heretic and Freedoom all run on it.
    private func installGZDoom(completion: @escaping (Bool) -> Void) {
        installZDoomApp(repo: "ZDoom/gzdoom", appName: "GZDoom", label: "Doom", completion: completion)
    }

    /// Download and install vkQuake.app — the MacSourcePorts build, which is what the launcher
    /// has always expected (`com.macsourceports.vkQuake`). Novum/vkQuake itself ships no macOS
    /// binary, so the old "open the releases page" dialog sent people somewhere with nothing to
    /// download for their machine.
    private func installVkQuake(completion: @escaping (Bool) -> Void) {
        installReleaseApp(repo: "MacSourcePorts/vkQuake", appName: "vkQuake", label: "Quake",
                          expectedBundleID: "com.macsourceports.vkQuake", completion: completion)
    }

    /// Download and install yquake2.app (Yamagi Quake II), same publisher as vkQuake.
    private func installYQuake2(completion: @escaping (Bool) -> Void) {
        installReleaseApp(repo: "MacSourcePorts/yquake2", appName: "yquake2", label: "Quake2",
                          expectedBundleID: "com.macsourceports.yquake2", completion: completion)
    }

    /// Generic installer for a ZDoom-family macOS app (Raze / GZDoom): fetch the latest
    /// GitHub release, pick the macOS .dmg/.zip asset, and install <appName>.app to
    /// /Applications. `label` is only a log prefix.
    private func installZDoomApp(repo: String, appName: String, label: String,
                                 completion: @escaping (Bool) -> Void) {
        // ZDoom names its assets "…macos…"; MacSourcePorts just names them after the app.
        installReleaseApp(repo: repo, appName: appName, label: label,
                          matches: { $0.contains("macos") && ($0.hasSuffix(".dmg") || $0.hasSuffix(".zip")) },
                          completion: completion)
    }

    /// Fetch the latest GitHub release of `repo`, pick a macOS asset and install <appName>.app
    /// into /Applications. `expectedBundleID` is enforced where the signed identity is known.
    private func installReleaseApp(repo: String, appName: String, label: String,
                                   matches: @escaping (String) -> Bool = { $0.hasSuffix(".dmg") || $0.hasSuffix(".zip") },
                                   expectedBundleID: String? = nil,
                                   completion: @escaping (Bool) -> Void) {
        let progressWindow = createProgressWindow(title: String(format: L("Installing %@…"), appName), detail: L("Fetching latest release from GitHub…"))

        TrustedDownloadInstaller.latestReleaseAsset(repo: repo, matches: matches) { [weak self] result in
            switch result {
            case .failure(.fetchFailed(let message)):
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = String(format: L("Could not fetch %@ release info from GitHub.\n%@"), appName, message ?? "")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion(false)
                }
            case .failure(.noMatchingAsset(let version)):
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("No macOS Build Found")
                    alert.informativeText = String(format: L("The latest %1$@ release (%2$@) does not include a macOS build.\nPlease install %1$@ manually from:\nhttps://github.com/%3$@/releases"), appName, version, repo)
                    alert.addButton(withTitle: L("Open GitHub"))
                    alert.addButton(withTitle: L("Cancel"))
                    if alert.runModal() == .alertFirstButtonReturn, let url = URL(string: "https://github.com/\(repo)/releases") {
                        NSWorkspace.shared.open(url)
                    }
                    completion(false)
                }
            case .success(let asset):
                let isDMG = asset.name.lowercased().hasSuffix(".dmg")
                print("[\(label)] Downloading \(appName) \(asset.version): \(asset.name)")
                DispatchQueue.main.async {
                    self?.updateProgressWindow(progressWindow, detail: String(format: L("Downloading %@ %@ (%@)…"), appName, asset.version, asset.name))
                }
                URLSession.shared.downloadTask(with: asset.url) { tempURL, _, dlError in
                    guard let tempURL = tempURL, dlError == nil else {
                        DispatchQueue.main.async {
                            progressWindow.close()
                            let alert = NSAlert()
                            alert.messageText = L("Download Failed")
                            alert.informativeText = dlError?.localizedDescription ?? String(format: L("%@ download failed."), appName)
                            alert.addButton(withTitle: L("OK"))
                            alert.runModal()
                            completion(false)
                        }
                        return
                    }
                    DispatchQueue.main.async {
                        self?.updateProgressWindow(progressWindow, detail: String(format: L("Installing %@ to /Applications…"), appName))
                    }
                    let fm = FileManager.default
                    let tempDir = NSTemporaryDirectory() + "\(appName.lowercased())_install_\(ProcessInfo.processInfo.processIdentifier)"
                    try? fm.removeItem(atPath: tempDir)
                    try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)
                    let finish: (Bool) -> Void = { success in
                        try? fm.removeItem(atPath: tempDir)
                        DispatchQueue.main.async { progressWindow.close(); completion(success) }
                    }
                    if isDMG {
                        self?.installAppFromDMG(dmgPath: tempURL.path, tempDir: tempDir, appName: appName,
                                                label: label, expectedBundleID: expectedBundleID, completion: finish)
                    } else {
                        self?.installAppFromZip(zipPath: tempURL.path, tempDir: tempDir, appName: appName,
                                                label: label, expectedBundleID: expectedBundleID, completion: finish)
                    }
                }.resume()
            }
        }
    }

    /// Ask once, then install the engine and carry on into the game. The Quake engines used to
    /// stop here with a link to a web page, which for vkQuake did not even offer a macOS build.
    private func ensureEngineApp(named engineName: String, gameName: String, size: String,
                                 source: String,
                                 install: (@escaping (Bool) -> Void) -> Void,
                                 launch: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = String(format: L("%@ Required"), engineName)
        alert.informativeText = String(format: L("%1$@ runs on %2$@, which isn't installed yet.\n\nDownload and install it now? (%3$@ from %4$@)"), gameName, engineName, size, source)
        alert.addButton(withTitle: String(format: L("Install %@"), engineName))
        alert.addButton(withTitle: L("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        install { success in
            if success { launch() }
        }
    }

    /// Install whatever a Game Library title needs, if it is missing. The gallery calls this so
    /// engine and game data arrive in one go instead of the data landing next to a dead end.
    func ensureEngine(_ engine: InternetArchive.Engine, completion: @escaping (Bool) -> Void) {
        // Always back on the main queue: the installers finish on a URLSession thread, and the
        // gallery updates SwiftUI state in here.
        let done: (Bool) -> Void = { ok in
            if Thread.isMainThread { completion(ok) } else { DispatchQueue.main.async { completion(ok) } }
        }
        guard !engine.isInstalled else { done(true); return }
        switch engine {
        case .gzdoom:  installGZDoom(completion: done)
        case .raze:    installRaze(completion: done)
        case .vkQuake: installVkQuake(completion: done)
        case .yquake2: installYQuake2(completion: done)
        case .bundled: done(false)   // ships with RetroMac; nothing to fetch
        }
    }

    /// Fetch data that does not come out of the Internet Archive catalogue: Freedoom from its own
    /// GitHub release, and the publishers' shareware and demo episodes.
    ///
    /// Every one of these already had a downloader here — they are what happens today when you
    /// start Heretic or Quake with no data at all. Nothing new is downloaded from anywhere; the
    /// Game Library simply gets a way to reach them before the game is started rather than as a
    /// surprise in the middle of launching it.
    ///
    /// Each of them also refuses to overwrite data that is already in place, which is what makes
    /// it safe to offer the shareware Duke GRP and Quake pak beside the retail ones: they carry
    /// the same filenames.
    func fetchBuiltInGame(_ kind: InternetArchive.BuiltIn, completion: @escaping (Bool) -> Void) {
        let done: (Bool) -> Void = { ok in
            if Thread.isMainThread { completion(ok) } else { DispatchQueue.main.async { completion(ok) } }
        }
        switch kind {
        case .freedoom:          downloadFreedoom(completion: done)
        case .shadowWarrior:     downloadSWShareware { done($0 != nil) }
        case .doomShareware:     downloadDoomShareware(completion: done)
        case .hereticShareware:  downloadHereticShareware(startWhenDone: false) { done($0) }
        case .duke3dShareware:   downloadDuke3DShareware { done($0 != nil) }
        case .quakeShareware:    downloadQuakeShareware(completion: done)
        case .quake2Demo:        downloadQuake2Demo(completion: done)
        }
    }

    /// Start a Game Library title, using the same launchers the menu and desktop icons use.
    func launchGame(id: String) {
        switch id {
        case "doom":      launchDoom1()
        case "doom2":     launchDoom2()
        case "heretic":   launchHeretic()
        case "duke3d":    launchDuke3D()
        case "quake":     launchQuake()
        case "quake2":    launchQuake2()
        case "freedoom":  launchFreedoom()
        case "shadowwarrior": launchShadowWarrior()
        case "warcraft1": WarcraftGame.launch(.warcraft1)
        case "warcraft2": WarcraftGame.launch(.warcraft2)
        default:          break
        }
    }

    /// Doom and Doom II are separate games sharing one WAD folder, so the Library needs to start
    /// one specific IWAD. `launchDoom` picks the "best" WAD it can find, which is Doom II when
    /// both are installed — right for a single menu entry, wrong for two cards.
    @objc private func launchDoom1() { launchDoomIWAD(id: "doom", gameName: "Doom") }
    @objc private func launchDoom2() { launchDoomIWAD(id: "doom2", gameName: "Doom II") }

    private func launchDoomIWAD(id: String, gameName: String) {
        guard FileManager.default.fileExists(atPath: "/Applications/GZDoom.app") else {
            ensureGZDoom(gameName: gameName) { [weak self] in self?.launchDoomIWAD(id: id, gameName: gameName) }
            return
        }
        guard let t = InternetArchive.title(id: id),
              let wad = InternetArchive.installedFiles(t).first else {
            launchDoom()   // nothing specific found: fall back to the old broad search
            return
        }
        launchGZDoomGame(wadPath: wad.path, gameName: gameName)
    }

    /// Ensure GZDoom is installed, offering a one-click auto-download (like Raze) if not,
    /// then run `launch`. Used by every GZDoom-based game so none require a manual install.
    private func ensureGZDoom(gameName: String, launch: @escaping () -> Void) {
        if FileManager.default.fileExists(atPath: "/Applications/GZDoom.app") {
            launch()
            return
        }
        let alert = NSAlert()
        alert.messageText = String(format: L("%@ Required"), "GZDoom")
        alert.informativeText = String(format: L("%@ runs on GZDoom, which isn't installed yet.\n\nDownload and install the latest GZDoom now? (~40 MB from github.com/ZDoom/gzdoom)"), gameName)
        alert.addButton(withTitle: String(format: L("Install %@"), "GZDoom"))
        alert.addButton(withTitle: L("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        installGZDoom { success in
            if success { launch() }
        }
    }

    /// Extract <appName>.app from a ZIP and install to /Applications
    private func installAppFromZip(zipPath: String, tempDir: String, appName: String, label: String,
                                   expectedBundleID: String? = nil, completion: @escaping (Bool) -> Void) {
        guard runUnzip(zipPath, into: tempDir) else {
            print("[\(label)] Unzip failed (non-zero exit)")
            completion(false)
            return
        }

        // Find <appName>.app recursively
        guard let appPath = findAppBundle(named: appName, in: tempDir) else {
            print("[\(label)] \(appName).app not found in ZIP")
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = L("Installation Failed")
                alert.informativeText = String(format: L("%@.app was not found in the downloaded archive."), appName)
                alert.addButton(withTitle: L("OK"))
                alert.runModal()
            }
            completion(false)
            return
        }

        copyAppToApplications(appPath: appPath, targetName: "\(appName).app",
                              expectedBundleID: expectedBundleID, completion: completion)
    }

    /// Mount a DMG, find <appName>.app, copy it out, install to /Applications.
    private func installAppFromDMG(dmgPath: String, tempDir: String, appName: String, label: String,
                                   expectedBundleID: String? = nil, completion: @escaping (Bool) -> Void) {
        // Copy the app OUT of the read-only volume before it is detached.
        let localApp: URL? = TrustedDownloadInstaller.withMountedDMG(URL(fileURLWithPath: dmgPath)) { mount in
            guard let app = TrustedDownloadInstaller.findAppBundle(named: appName, in: mount) else { return nil }
            let localCopy = URL(fileURLWithPath: tempDir).appendingPathComponent("\(appName).app")
            try? FileManager.default.removeItem(at: localCopy)
            try? FileManager.default.copyItem(at: app, to: localCopy)
            return localCopy
        } ?? nil

        guard let app = localApp else {
            print("[\(label)] \(appName).app not found in DMG (or mount failed)")
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = L("Installation Failed")
                alert.informativeText = String(format: L("%@.app was not found in the downloaded DMG."), appName)
                alert.addButton(withTitle: L("OK"))
                alert.runModal()
            }
            completion(false)
            return
        }
        copyAppToApplications(appPath: app.path, targetName: "\(appName).app",
                              expectedBundleID: expectedBundleID, completion: completion)
    }

    private func findAppBundle(named name: String, in directory: String) -> String? {
        TrustedDownloadInstaller.findAppBundle(named: name, in: URL(fileURLWithPath: directory))?.path
    }

    /// Verify + install a downloaded .app to /Applications via the shared TrustedDownloadInstaller.
    /// The warn-but-allow prompt and failure alert (UI) live here; the security policy lives in the layer.
    /// Install a downloaded `.app` to /Applications. `expectedBundleID` enforces a per-download
    /// identity allowlist (rejects a different notarized app from a compromised endpoint). It is
    /// nil for RetroArch / Raze / GZDoom until their real bundle IDs are captured from the signed
    /// binaries (`codesign -dv --verbose=4`) — a wrong guess would hard-fail a legit install. The
    /// emulator path already enforces this (bundle IDs live in EmulatorInfo).
    private func copyAppToApplications(appPath: String, targetName: String,
                                       expectedBundleID: String? = nil,
                                       completion: @escaping (Bool) -> Void) {
        let result = TrustedDownloadInstaller.installVerifiedApp(
            bundleAt: URL(fileURLWithPath: appPath),
            to: URL(fileURLWithPath: "/Applications/" + targetName),
            expectedBundleID: expectedBundleID,
            confirmUnverified: { InstallProgressWindow.confirmUnverified(name: targetName) })
        switch result {
        case .installed: completion(true)
        case .cancelled: completion(false)
        case .failed(let message):
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = L("Installation Failed")
                alert.informativeText = String(format: L("Could not install %@: %@"), targetName, message)
                alert.addButton(withTitle: L("OK"))
                alert.runModal()
            }
            completion(false)
        }
    }

    // MARK: - Duke3D Shareware Auto-Download

    /// Download Duke Nukem 3D Shareware GRP, returns path on success.
    /// Archive structure: 3dduke13.zip → DN3DSW13.SHR (self-extracting PKZIP) → DUKE3D.GRP
    private func downloadDuke3DShareware(completion: @escaping (String?) -> Void) {
        let targetDir = AppSettings.shared.razeGrpFolder
        let targetGRP = targetDir + "/DUKE3D.GRP"
        let fm = FileManager.default

        try? fm.createDirectory(atPath: targetDir, withIntermediateDirectories: true, attributes: nil)

        // Already exists?
        if fm.fileExists(atPath: targetGRP) {
            completion(targetGRP)
            return
        }

        // Show progress window
        let progressWindow = createProgressWindow(title: L("Downloading Duke Nukem 3D…"), detail: L("Downloading Shareware Episode 1: L.A. Meltdown…"))

        // Duke3D Shareware v1.3D from Internet Archive (lowercase filename!)
        guard let downloadURL = URL(string: "https://archive.org/download/3dduke13/3dduke13.zip") else {
            progressWindow.close()
            completion(nil)
            return
        }

        print("[Duke3D] Downloading shareware from Internet Archive…")

        URLSession.shared.downloadTask(with: downloadURL) { [weak self] tempURL, response, error in
            guard let tempURL = tempURL, error == nil else {
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Download Failed")
                    alert.informativeText = error?.localizedDescription ?? L("Could not download Duke Nukem 3D Shareware.")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion(nil)
                }
                return
            }

            DispatchQueue.main.async {
                self?.updateProgressWindow(progressWindow, detail: L("Extracting game data…"))
            }

            let tempDir = NSTemporaryDirectory() + "duke3d_extract_\(ProcessInfo.processInfo.processIdentifier)"
            let tempDir2 = NSTemporaryDirectory() + "duke3d_grp_\(ProcessInfo.processInfo.processIdentifier)"
            try? fm.removeItem(atPath: tempDir)
            try? fm.removeItem(atPath: tempDir2)
            try? fm.createDirectory(atPath: tempDir, withIntermediateDirectories: true, attributes: nil)
            try? fm.createDirectory(atPath: tempDir2, withIntermediateDirectories: true, attributes: nil)

            // Step 1: Unzip the outer archive (3dduke13.zip → DN3DSW13.SHR)
            let unzip1 = Process()
            unzip1.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip1.arguments = ["-o", "-j", tempURL.path, "-d", tempDir]
            unzip1.standardOutput = FileHandle.nullDevice
            unzip1.standardError = FileHandle.nullDevice
            do {
                try unzip1.run()
                unzip1.waitUntilExit()
            } catch {
                print("[Duke3D] Outer unzip failed: \(error)")
            }

            // Step 2: Find the .SHR self-extracting archive (it's a PKZIP, unzip can handle it)
            var shrPath: String?
            if let contents = try? fm.contentsOfDirectory(atPath: tempDir) {
                shrPath = contents.first(where: { $0.lowercased().hasSuffix(".shr") })
                    .map { tempDir + "/" + $0 }
            }

            if let shrPath = shrPath {
                // Step 3: Unzip the SHR (DN3DSW13.SHR → DUKE3D.GRP + other files)
                let unzip2 = Process()
                unzip2.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                unzip2.arguments = ["-o", "-j", shrPath, "-d", tempDir2]
                unzip2.standardOutput = FileHandle.nullDevice
                unzip2.standardError = FileHandle.nullDevice
                do {
                    try unzip2.run()
                    unzip2.waitUntilExit()
                } catch {
                    print("[Duke3D] SHR unzip failed: \(error)")
                }
            }

            // Step 4: Find DUKE3D.GRP (case-insensitive) in either extraction directory
            var foundGRP: String?
            for dir in [tempDir2, tempDir] {
                if let contents = try? fm.contentsOfDirectory(atPath: dir) {
                    if let grp = contents.first(where: { $0.lowercased() == "duke3d.grp" }) {
                        foundGRP = dir + "/" + grp
                        break
                    }
                }
                // Also search subdirectories
                if foundGRP == nil, let enumerator = fm.enumerator(atPath: dir) {
                    while let file = enumerator.nextObject() as? String {
                        if file.lowercased().hasSuffix("duke3d.grp") {
                            foundGRP = dir + "/" + file
                            break
                        }
                    }
                }
                if foundGRP != nil { break }
            }

            // Cleanup helper
            let cleanup = {
                try? fm.removeItem(atPath: tempDir)
                try? fm.removeItem(atPath: tempDir2)
            }

            if let grpSource = foundGRP {
                do {
                    if fm.fileExists(atPath: targetGRP) {
                        try fm.removeItem(atPath: targetGRP)
                    }
                    try fm.copyItem(atPath: grpSource, toPath: targetGRP)
                    print("[Duke3D] Shareware GRP installed to \(targetGRP)")
                    cleanup()

                    DispatchQueue.main.async {
                        progressWindow.close()
                        completion(targetGRP)
                    }
                } catch {
                    print("[Duke3D] Failed to copy GRP: \(error)")
                    cleanup()
                    DispatchQueue.main.async {
                        progressWindow.close()
                        let alert = NSAlert()
                        alert.messageText = L("Installation Failed")
                        alert.informativeText = String(format: L("Could not install %@: %@"), "DUKE3D.GRP", error.localizedDescription)
                        alert.addButton(withTitle: L("OK"))
                        alert.runModal()
                        completion(nil)
                    }
                }
            } else {
                print("[Duke3D] DUKE3D.GRP not found in downloaded archive")
                cleanup()
                DispatchQueue.main.async {
                    progressWindow.close()
                    let alert = NSAlert()
                    alert.messageText = L("Extraction Failed")
                    alert.informativeText = L("DUKE3D.GRP was not found in the downloaded archive.")
                    alert.addButton(withTitle: L("OK"))
                    alert.runModal()
                    completion(nil)
                }
            }
        }.resume()
    }

    // MARK: - Progress Window Helper

    private func createProgressWindow(title: String, detail: String) -> NSWindow {
        InstallProgressWindow.make(title: title, detail: detail)
    }

    private func updateProgressWindow(_ window: NSWindow, detail: String) {
        InstallProgressWindow.update(window, detail: detail)
    }


    // MARK: - Retro ROM Launcher

    @objc private func launchRetroGame(_ sender: NSMenuItem) {
        guard let romID = sender.representedObject as? UUID,
              let rom = ROMLibrary.shared.entries.first(where: { $0.id == romID }) else {
            return
        }
        ROMLauncher.shared.launch(rom)
    }

    // MARK: - Virtual Camera

    @objc private func toggleVirtualCamera() {
        let vcam = VirtualCameraManager.shared
        // The pill shows on while the extension activates; a click then switches it off.
        if vcam.isRunning || vcam.activationPending {
            vcam.stop()
        } else {
            // Virtual Camera requires license
            if !LicenseManager.shared.isLicensed {
                showVirtualCameraLockedAlert()
                return
            }
            // Mutual exclusivity: stop shader and viewport first
            if isActive { disableAll() }
            if retroViewport.isActive { retroViewport.hide() }

            vcam.start()
        }
        rebuildMenu()
    }

    private func showVirtualCameraLockedAlert() {
        // Unified unlock screen (with inline key entry + buy/unlock), same as locked presets.
        welcomeFlow.showCoffee()
    }

    func applicationWillTerminate(_ notification: Notification) {
        VirtualCameraManager.shared.stop()
        cleanupBeforeQuit()
        SystemWatchdog.markCleanExit()   // the watchdog has nothing to do and leaves at once
    }

    /// The user quitting RetroMac (menu, flyout, Dock) — not a logout, a restart or an update,
    /// which must never wait on a question. With Spaces off screen that still wear the theme's
    /// wallpaper, they keep it, since only a running RetroMac gives it back when each is shown:
    /// said once, before it happens.
    @objc func quitApp() {
        guard confirmQuitWithThemedSpaces() else { return }
        NSApp.terminate(nil)
    }

    private func confirmQuitWithThemedSpaces() -> Bool {
        let others = ThemeManager.shared.otherSpacesWearingTheme
        guard others > 0, !UserDefaults.standard.bool(forKey: "quitSpacesWallpaperHintOff") else { return true }
        let alert = NSAlert()
        alert.messageText = others == 1 ? L("Another Space still shows the theme's wallpaper")
                                        : String(format: L("%d other Spaces still show the theme's wallpaper"), others)
        alert.informativeText = L("macOS lets RetroMac change only the Space on screen. Switch to each of them before you quit and they get your own picture back; quit now and they keep the theme's until you change it.")
        alert.addButton(withTitle: L("Quit Anyway"))
        alert.addButton(withTitle: L("Cancel"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Don't tell me again")
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
        if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: "quitSpacesWallpaperHintOff") }
        return answer == .alertFirstButtonReturn
    }


    private func cleanupBeforeQuit() {
        // First, before anything else can take time: never leave a simulated crash on screen.
        CrashDirector.shared.teardown(.appQuit)
        let nc = NSWorkspace.shared.notificationCenter
        for obs in [appLaunchObserver, appTerminateObserver, sleepObserver, lockObserver, wakeObserver].compactMap({ $0 }) {
            nc.removeObserver(obs)
        }
        for obs in [tvBookmarkObserver, tvTubeObserver, dockThemeObserver, dockModeObserver, cameraStateObserver, viewportCloseObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(obs)
        }
        disableAll()
        ScreensaverController.shared.endIdleWatch()
        // As Rescue Desktop does it: the title bars and borders let go, which puts every window
        // they moved down or rolled up back where it was (synchronously) — quitting left them.
        // dockEnabled is reset at every launch, so nothing the user chose is lost.
        AppSettings.shared.dockEnabled = false
        WindowBorderController.shared.update()
        DockController.shared.stop(synchronous: true)   // must finish before the process exits
        SystemTweaksAdapter.restore(sync: true)         // ditto — revert Classic Finder tweaks before exit
        Self.restoreRetroModeSystemUI()
        // The rest of the system look, each from the backup RetroMac took when it changed it.
        _ = rescueShowMenuBar()
        SystemUIHelper.restoreIfNeeded()
        SystemUIHelper.restoreDesktopIconsIfNeeded()
        DockController.shared.restoreSystemDockIfNeeded()
        // The picture last, once the Mac's Dock is back: desktop pictures go through the Dock
        // process, and one set while it restarted — every step above may restart it — was lost.
        // The screen kept the theme's picture after quitting.
        DockController.waitUntilRunning()
        ThemeManager.shared.restoreWallpapers()
        // And a moment before the process goes: the Dock takes the picture after the call
        // returns, and a RetroMac already gone left the theme's on screen.
        Thread.sleep(forTimeInterval: 0.8)
    }


    // MARK: - Surprise Preset

    @objc private func selectSurprisePreset() {
        let presetID = LicenseManager.surprisePresetID
        savedPreset = nil
        savedWasActive = false
        if !isActive {
            startOverlay(mode: .fullScreen)
        }
        applyPreset(presetID)
    }

    // MARK: - License / Nag

    private func showPresetLockedAlert(presetName: String) {
        // Show the unified coffee / unlock screen (with inline key entry) instead of the old alert.
        welcomeFlow.showCoffee()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuDidClose(_ menu: NSMenu) {
        guard menu === shownStatusMenu else { return }
        statusItem.menu = nil
        // Only a mouse click can also land on the icon. Closed by a key (Esc) or through
        // accessibility, the event on record is an older one — and the next VoiceOver press on
        // the icon, which brings no event of its own, read as "the same click" and never opened.
        let ev = NSApp.currentEvent
        let mouse: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
        statusMenuClosedBy = ev.map { mouse.contains($0.type) ? $0.timestamp : -1 } ?? -1
        if AppSettings.shared.debugLogging { print("[Menu] close by \(NSApp.currentEvent?.type.rawValue ?? 0) at \(statusMenuClosedBy)") }
    }
}
