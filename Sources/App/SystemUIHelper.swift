import AppKit

enum SystemUIHelper {
    private static let defaults = UserDefaults.standard
    private static let savedMenuBarAutoHideKey = "systemUI_originalMenuBarAutoHide"
    private static let savedDockAutoHideKey = "systemUI_originalDockAutoHide"
    private static let hasSavedStateKey = "systemUI_hasSavedState"

    static func hideMenuBarAndDock() {
        // Save original state if not already saved
        if !defaults.bool(forKey: hasSavedStateKey) {
            let menuBarAutoHide = readAppleScriptBool(
                "tell application \"System Events\" to tell dock preferences to return autohide menu bar"
            )
            let dockAutoHide = readAppleScriptBool(
                "tell application \"System Events\" to return the autohide of the dock preferences"
            )
            defaults.set(menuBarAutoHide, forKey: savedMenuBarAutoHideKey)
            defaults.set(dockAutoHide, forKey: savedDockAutoHideKey)
            defaults.set(true, forKey: hasSavedStateKey)
            print("[SystemUI] Saved original state: menuBarAutoHide=\(menuBarAutoHide), dockAutoHide=\(dockAutoHide)")
        }

        let ok1 = runAppleScript("tell application \"System Events\" to tell dock preferences to set autohide menu bar to true")
        let ok2 = runAppleScript("tell application \"System Events\" to set the autohide of the dock preferences to true")
        if !ok1 { setMenuBarAutoHideViaDefaults(true) }
        if !ok2 {
            SystemBridge.shared.runDefaults(["write", "com.apple.dock", "autohide", "-bool", "true"])
            SystemBridge.shared.killall("Dock")
        }
    }

    static func showMenuBarAndDock() {
        // Restore original values (or fall back to false)
        let menuBarAutoHide = defaults.bool(forKey: savedMenuBarAutoHideKey)
        let dockAutoHide = defaults.bool(forKey: savedDockAutoHideKey)

        let ok1 = runAppleScript("tell application \"System Events\" to tell dock preferences to set autohide menu bar to \(menuBarAutoHide)")
        let ok2 = runAppleScript("tell application \"System Events\" to set the autohide of the dock preferences to \(dockAutoHide)")
        if !ok1 { setMenuBarAutoHideViaDefaults(menuBarAutoHide) }
        if !ok2 {
            SystemBridge.shared.runDefaults(["write", "com.apple.dock", "autohide", "-bool", dockAutoHide ? "true" : "false"])
            SystemBridge.shared.killall("Dock")
        }

        // Clear saved state
        defaults.removeObject(forKey: savedMenuBarAutoHideKey)
        defaults.removeObject(forKey: savedDockAutoHideKey)
        defaults.set(false, forKey: hasSavedStateKey)
        print("[SystemUI] Restored original state: menuBarAutoHide=\(menuBarAutoHide), dockAutoHide=\(dockAutoHide)")
    }

    /// Restore system UI on launch if app crashed while UI was hidden
    static func restoreIfNeeded() {
        if defaults.bool(forKey: hasSavedStateKey) {
            print("[SystemUI] Found unsaved state from previous session — restoring")
            showMenuBarAndDock()
        }
    }

    static func testAutomation() -> Bool {
        runAppleScript("tell application \"System Events\" to return name of first process")
    }

    /// Whether RetroMac may already send System Events Apple events, asked without putting up
    /// macOS's prompt: at launch the prompt came up unasked, under the welcome window, and
    /// VoiceOver users lost it. False when undecided or refused; `testAutomation` asks.
    /// Off the main thread: it may wait up to two seconds for System Events to start.
    static func automationAlreadyGranted() -> Bool {
        let status = systemEventsPermission()
        // System Events quits when idle, and asked while it is not running macOS answers -600
        // (no such process) whatever the grant: Settings showed Automation off on a Mac where
        // System Settings had it on (reported on a Mac mini M4). Start it, quietly, and ask again.
        guard status == OSStatus(procNotFound) else { return status == noErr }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systemevents") else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false; config.hides = true; config.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: app, configuration: config)
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.1)
            let again = systemEventsPermission()
            if again != OSStatus(procNotFound) { return again == noErr }
        }
        return false
    }

    /// noErr granted, -1743 refused, -1744 not asked yet, -600 System Events not running.
    static func systemEventsPermission() -> OSStatus {
        var target = AEAddressDesc()
        let id = "com.apple.systemevents"
        let made = id.withCString { AECreateDesc(DescType(typeApplicationBundleID), $0, id.utf8.count, &target) }
        guard made == noErr else { return OSStatus(made) }
        defer { AEDisposeDesc(&target) }
        return AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), false)
    }

    // MARK: - Menu Bar Auto-Hide

    /// Whether the user had macOS hide the menu bar before RetroMac first changed it.
    static var userHidesMenuBar: Bool { (OriginalSettings.value("-g", "_HIHideMenuBar") ?? nil) as? Bool ?? false }

    /// Undo RetroMac's hiding: back to the user's own choice. Writing "shown" here turned off a
    /// menu bar the user had set to hide themselves, for good, at every theme switch and quit.
    static func restoreMenuBarAutoHide() { setMenuBarAutoHide(userHidesMenuBar) }

    static func setMenuBarAutoHide(_ hide: Bool) {
        OriginalSettings.remember("-g", "_HIHideMenuBar")
        // Primary: AppleScript via System Events (updates both preference and live state)
        let success = runAppleScript(
            "tell application \"System Events\" to tell dock preferences to set autohide menu bar to \(hide)"
        )

        if !success {
            // Fallback when Automation permission is denied (TCC error -1743):
            // Write the defaults key directly + notify the Dock via DistributedNotification
            setMenuBarAutoHideViaDefaults(hide)
        }

        print("[SystemUI] Menu bar auto-hide: \(hide) (AppleScript: \(success ? "ok" : "fallback"))")
        // The wallpaper's menu-bar strip is painted only where macOS reports a menu bar, and it
        // reports none until the bar is back. A display without a notch therefore kept the plain
        // wallpaper when a theme with the bar hidden (Windows) handed over to a Mac one. Paint it
        // again once the bar is there; an unchanged picture is not set twice.
        if !hide {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                if ThemeManager.shared.activeTheme != nil { ThemeManager.shared.applyWallpaper() }
            }
        }
    }

    private static func setMenuBarAutoHideViaDefaults(_ hide: Bool) {
        SystemBridge.shared.runDefaults(["write", "NSGlobalDomain", "_HIHideMenuBar", "-bool", hide ? "true" : "false"])

        // Post the notification that the Dock listens to for menu bar state changes
        DistributedNotificationCenter.default().postNotificationName(
            NSNotification.Name("AppleInterfaceMenuBarHidingChangedNotification"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    // MARK: - Dock Auto-Hide

    static func setDockAutoHide(_ hide: Bool) {
        let ok = runAppleScript("tell application \"System Events\" to set the autohide of the dock preferences to \(hide)")
        if !ok {
            SystemBridge.shared.runDefaults(["write", "com.apple.dock", "autohide", "-bool", hide ? "true" : "false"])
            SystemBridge.shared.killall("Dock")
        }
        print("[SystemUI] Dock auto-hide: \(hide) (AppleScript: \(ok ? "ok" : "fallback"))")
    }

    // MARK: - Desktop Icons

    private static let savedCreateDesktopKey = "systemUI_originalCreateDesktop"

    /// The Finder's icons as the active theme wants them: its chosen desktop source, else
    /// `hideDesktopIcons`. False when macOS did not take the change.
    @discardableResult
    static func syncDesktopSource() -> Bool {
        if ShaderHiding.desktopIcons {
            sourceHoldsFinder = true   // put back once the shader is off
            return overrideFinderIcons(shown: false)
        }
        if let source = AppSettings.shared.activeDesktopSource {
            sourceHoldsFinder = true
            return overrideFinderIcons(shown: source == .finder)
        }
        // Only what a source changed is put back here: the Favourite mode hides the icons itself.
        if AppSettings.shared.hideDesktopIcons || sourceHoldsFinder { setDesktopIconsHidden(AppSettings.shared.hideDesktopIcons) }
        sourceHoldsFinder = false
        return true
    }
    private static var sourceHoldsFinder = false

    /// The theme goes off: the Finder's icons as they were found.
    static func releaseDesktopSource() {
        guard !ShaderHiding.desktopIcons else { return }
        if AppSettings.shared.hideDesktopIcons || sourceHoldsFinder { setDesktopIconsHidden(false) }
        sourceHoldsFinder = false
    }

    /// What to write for the Finder to show (or hide) its icons, and what to keep as the user's
    /// own state; nil where it is so already. Restarting the Finder for nothing closes its windows.
    static func finderIconsChange(shown: Bool, now: Bool, saved: Bool?) -> (write: Bool, keep: Bool)? {
        now == shown ? nil : (shown, saved ?? now)
    }

    private static func overrideFinderIcons(shown: Bool) -> Bool {
        let defaults = UserDefaults.standard
        // Remember the user's current Finder state once, before we override it,
        // so a 3rd-party "hide desktop icons" choice survives our restore.
        guard let change = finderIconsChange(shown: shown, now: readFinderShowsIcons(),
                                             saved: defaults.object(forKey: savedCreateDesktopKey) as? Bool) else { return true }
        defaults.set(change.keep, forKey: savedCreateDesktopKey)
        // Flush immediately so a Force Quit / crash can't lose the saved original —
        // restoreDesktopIconsIfNeeded() needs it to put the desktop back on next launch.
        defaults.synchronize()
        writeFinderShowsIcons(change.write)
        guard readFinderShowsIcons() == shown else { return false }
        restartFinder()
        return true
    }

    static func setDesktopIconsHidden(_ hidden: Bool) {
        let defaults = UserDefaults.standard
        if hidden {
            _ = overrideFinderIcons(shown: false)
        } else {
            // Restore to whatever the user had BEFORE RetroMac hid them — not a hard
            // "icons on". If we never hid them (no saved state), leave Finder alone so
            // we don't undo a 3rd-party app that hid the desktop.
            guard let original = defaults.object(forKey: savedCreateDesktopKey) as? Bool else { return }
            let changed = readFinderShowsIcons() != original
            if changed { writeFinderShowsIcons(original) }
            defaults.removeObject(forKey: savedCreateDesktopKey)
            if changed { restartFinder() }
        }
        print("[SystemUI] Desktop icons hidden: \(hidden)")
    }

    /// Crash / force-quit / uninstall recovery: if a previous session hid the desktop icons
    /// but never restored them, the saved original survives — put the desktop back on launch.
    /// Keyed on the saved original, so a 3rd-party "hide desktop icons" choice is respected
    /// (we only ever undo what RetroMac itself hid). Call once at launch.
    static func restoreDesktopIconsIfNeeded() {
        let defaults = UserDefaults.standard
        guard let original = defaults.object(forKey: savedCreateDesktopKey) as? Bool else { return }
        writeFinderShowsIcons(original)
        defaults.removeObject(forKey: savedCreateDesktopKey)
        defaults.synchronize()
        restartFinder()
        print("[SystemUI] Recovered desktop icons from previous session (shown=\(original))")
    }

    // MARK: - State readers (pre-flight: callers only hide what isn't already hidden,
    // so restores never overwrite a deliberate user preference)

    /// Whether the menu bar is already set to auto-hide (user preference).
    static func isMenuBarAutoHidden() -> Bool {
        let v = SystemBridge.shared.readDefault("NSGlobalDomain", "_HIHideMenuBar") ?? "0"
        return (v as NSString).boolValue
    }

    /// Whether the system Dock is already set to auto-hide (user preference).
    static func isDockAutoHidden() -> Bool {
        let v = SystemBridge.shared.readDefault("com.apple.dock", "autohide") ?? "0"
        return (v as NSString).boolValue
    }

    /// Whether Finder desktop icons are currently hidden.
    static func areDesktopIconsHidden() -> Bool { !readFinderShowsIcons() }

    /// Whether the Finder showed its icons before RetroMac changed that, if it did.
    static var userShowsDesktopIcons: Bool {
        defaults.object(forKey: savedCreateDesktopKey) as? Bool ?? readFinderShowsIcons()
    }

    /// Reads com.apple.finder CreateDesktop. Unset → true (Finder default: icons shown).
    private static func readFinderShowsIcons() -> Bool {
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        switch CFPreferencesCopyAppValue("CreateDesktop" as CFString, "com.apple.finder" as CFString) {
        case let n as NSNumber: return n.boolValue
        case let s as String: return (s as NSString).boolValue   // some tools write "0" or "false"
        default: return true   // key unset → Finder shows icons
        }
    }

    private static func writeFinderShowsIcons(_ shown: Bool) {
        SystemBridge.shared.runDefaults(["write", "com.apple.finder", "CreateDesktop", "-bool", shown ? "true" : "false"])
    }

    private static func restartFinder() {
        SystemBridge.shared.killall("Finder")
    }

    /// Every Apple event RetroMac sends waits at most this long. The default is two minutes,
    /// and a System Events or Finder that is busy (or being relaunched by the theme's own
    /// tweaks) would hold the main thread — and a boot screen — for all of it.
    static func withTimeout(_ source: String, seconds: Int = 4) -> String {
        "with timeout of \(seconds) seconds\n\(source)\nend timeout"
    }

    private static func readAppleScriptBool(_ source: String) -> Bool {
        guard let script = NSAppleScript(source: withTimeout(source)) else { return false }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error != nil { return false }
        return result.booleanValue
    }

    @discardableResult
    static func runAppleScript(_ source: String) -> Bool {
        guard let script = NSAppleScript(source: withTimeout(source)) else { return false }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error = error {
            print("[SystemUI] AppleScript error: \(error)")
            return false
        }
        return true
    }
}

/// "While the shader is on, hide…": a rule for as long as the shader runs. Off again, what the
/// theme on show then wants holds, whichever theme that is by now.
enum ShaderHiding {
    private(set) static var menuBar = false
    private(set) static var desktopIcons = false

    /// What each rule does now; separate from the Mac, for the tests.
    static func wanted(shaderOn: Bool, rule: Bool) -> Bool { shaderOn && rule }

    /// Whether the menu bar is away: for the theme on show, or for the shader's rule. Not under
    /// VoiceOver: without the menu bar RetroMac's own item is out of its reach.
    static func menuBarAway(theme: Bool, shader: Bool, voiceOver: Bool = NSWorkspace.shared.isVoiceOverEnabled) -> Bool {
        (theme || shader) && !voiceOver
    }

    /// Asked again whenever the shader goes on or off, or a rule is switched.
    static func update(shaderOn: Bool = AppDelegate.shared?.isActive ?? false) {
        let s = AppSettings.shared
        let icons = wanted(shaderOn: shaderOn, rule: s.shaderHidesDesktopIcons)
        if icons != desktopIcons {
            desktopIcons = icons
            if icons || s.dockEnabled { SystemUIHelper.syncDesktopSource() } else { SystemUIHelper.releaseDesktopSource() }
        }
        let bar = menuBarAway(theme: false, shader: wanted(shaderOn: shaderOn, rule: s.shaderHidesMenuBar))
        if bar != menuBar {
            menuBar = bar
            if s.dockEnabled { ThemeManager.shared.syncMenuBarVisibility() } else { s.hideMenuBar = bar }
        }
    }
}
