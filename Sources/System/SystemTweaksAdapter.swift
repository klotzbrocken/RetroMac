import AppKit

/// Optionally makes the REAL Finder/system look like the active theme's era by applying a
/// curated set of cosmetic `defaults write` tweaks (Settings ▸ Complete the look ▸ "Classic Finder").
///
/// Reversibility is the whole point — this mirrors `AppearanceAdapter`: the user's original
/// value for every touched key is snapshotted the first time it's changed and restored when
/// the theme goes off, the switch is disabled, the app quits, or — crash-safe — on the next
/// launch (`restoreIfNeeded`). An empty snapshot value means the key was unset ⇒ restore = delete.
/// A `synchronize()` after each change survives a force-quit so the next launch can still undo.
///
/// STRICTLY cosmetic keys only (transparency, scrollbars, Finder view/chrome, animations,
/// Dock minimize effect). Never touches accent/highlight — those stay owned by
/// `AppearanceAdapter` ("Match appearance") so the two never fight over the same key.
enum SystemTweaksAdapter {

    private static let d = UserDefaults.standard

    /// Proof of ownership for the corner value (Audit 46): the value RetroMac last wrote to
    /// NSConvolutionOverride1, kept where the release and the dev build both see it. A 0.5 alone
    /// proves nothing; a user may have set it. Cleared once the original is back.
    private static let shared = UserDefaults(suiteName: "com.retromac.shared")
    private static let cornerOwnerKey = "cornerValueWritten"
    static func isOurs(_ value: String?, written: String?) -> Bool {
        guard let v = value.flatMap(Double.init), let w = written.flatMap(Double.init) else { return false }
        return v == w
    }
    private static func isCorner(_ domain: String, _ key: String) -> Bool { domain == "-g" && key == "NSConvolutionOverride1" }
    private static let snapKey = "systemTweaksSnapshotTaken"
    /// Originals as [[domain,key,type,orig,refresh]]; `orig` == "" means the key was unset.
    private static let origKey = "systemTweaksOriginals"

    /// All reconcile runs (apply / restore / crash-recovery) are serialized here so the snapshot's
    /// read-modify-write can never interleave — a concurrent queue could otherwise snapshot an
    /// already-tweaked value as the "original" and make the change permanently irreversible.
    private static let queue = DispatchQueue(label: "com.retromac.systemtweaks")
    /// Runs `then` once the tweaks asked for so far are written and their apps restarted.
    static func whenIdle(_ then: @escaping () -> Void) {
        guard pending == nil else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { whenIdle(then) }; return }
        queue.async(execute: then)
    }
    /// The newest pass asked for and not yet begun (main thread).
    private static var pending: (() -> Void)?

    /// The ONLY `(domain, key)` pairs a theme may touch: strictly cosmetic keys the bundled themes
    /// use, across the four Apple UI domains. Anything else in a theme's `systemTweaks` is ignored.
    /// This is defense-in-depth behind the built-in-only gate in `apply` — a theme cannot write to
    /// arbitrary domains/keys even if it somehow reaches `reconcile`.
    /// NSSplitViewItemGlassMinimumCornerRadius is off the list on purpose: set globally it made
    /// Time Machine restores fail silently (reported on macOS 27.2). Off the list, a tracked
    /// value is put back on the next reconcile.
    private static let allowedKeys: Set<String> = [
        "-g\tAppleReduceDesktopTinting", "-g\tAppleShowAllExtensions", "-g\tAppleShowScrollBars",
        "-g\tNSAutomaticWindowAnimationsEnabled", "-g\tNSConvolutionOverride1",
        "-g\tNSScrollAnimationEnabled",
        "-g\tNSSplitViewItemSidebarDefaultsToFloatingAppearance", "-g\tNSTableViewDefaultSizeMode",
        "-g\tNSUseAnimatedFocusRing", "-g\tSLSMenuBarUseBlurredAppearance",
        "com.apple.dock\tlaunchanim", "com.apple.dock\tmineffect",
        "com.apple.finder\tDisableAllAnimations", "com.apple.finder\tFXPreferredViewStyle",
        "com.apple.finder\tShowPathbar", "com.apple.finder\tShowStatusBar",
        "com.apple.finder\t_FXShowPosixPathInTitle",
        "com.apple.universalaccess\treduceTransparency",
    ]

    /// Every `(domain, key)` a theme or the title bars may write, for the emergency restore.
    static var allTweakKeys: [(domain: String, key: String)] {
        allowedKeys.sorted().map { let p = $0.split(separator: "\t"); return (String(p[0]), String(p[1])) }
    }

    /// Whether a tweak is on the cosmetic allowlist. `internal` so tests can exercise it directly.
    static func isTweakAllowed(_ t: DockThemeConfig.SystemTweak) -> Bool {
        allowedKeys.contains(t.domain + "\t" + t.key)
    }

    /// Apply the theme's tweaks (no-op unless the switch is on). Reconciles to the theme's set,
    /// so switching themes reverts the previous theme's tweaks that the new one doesn't declare.
    ///
    /// Only BUILT-IN themes may apply tweaks: imported (untrusted) themes never mutate the real
    /// system, they just reconcile to an empty set (reverting any previously-applied tweaks).
    static func apply(for config: DockThemeConfig, isBuiltIn: Bool) {
        var target: [DockThemeConfig.SystemTweak] = []
        if AppSettings.shared.themeApplySystemTweaks, isBuiltIn { target = config.systemTweaks ?? [] }
        target = withSquareCorners(target)
        if config.id?.hasPrefix("com.retromac.apple.") == true { target.append(menuBarBackground) }
        guard !target.isEmpty || d.bool(forKey: snapKey) else { return }   // nothing to write, nothing to undo
        // One theme switch asks several times, first with the old theme's window corners and then
        // with the new one's: only the last counts, or the Finder restarts for each.
        let dockHidden = AppSettings.shared.dockEnabled && AppSettings.shared.dockHideSystemDock && !DockController.usesMacDock
        let first = pending == nil
        pending = { reconcile(to: target, dockHidden: dockHidden) }
        guard first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if let pass = pending { pending = nil; queue.async(execute: pass) }
        }
    }

    /// The window corner radius AppKit reads at launch, set to 0.5 (0 means "not set") while
    /// the title-bar overlay draws its square bars. Measured on macOS 27 on the window's own
    /// alpha: 0.5 → 0 px of corner, 2 → 3 px, 4 → 7 px, unset → 35 px at 2x. Same snapshot,
    /// same restore, same limit as the theme's own corner tweak: an app reads it when it
    /// launches, so windows already open keep their corners until the app is reopened.
    static let squareCornerTweaks: [DockThemeConfig.SystemTweak] = cornerTweaks(radius: 0.5)

    static func cornerTweaks(radius: CGFloat) -> [DockThemeConfig.SystemTweak] {
        [.init(domain: "-g", key: "NSConvolutionOverride1", type: "float", value: String(format: "%g", radius), refresh: "Finder")]
    }

    /// The Apple themes turn on macOS's "Show menu bar background": without it a white shimmer
    /// shows around the bar drawn over the Mac's (Maik, 9 December 2026). Not behind the Classic
    /// Finder switch, as the corners are not: the drawn bar needs it. Same snapshot and restore.
    static let menuBarBackground = DockThemeConfig.SystemTweak(domain: "-g", key: "SLSMenuBarUseBlurredAppearance", type: "bool", value: "true")

    private static let reduceTransparencyKey = "reduceTransparency"

    /// Reduce Transparency lives in two keys: `com.apple.universalaccess reduceTransparency`, which
    /// System Settings shows, and `com.apple.Accessibility EnhancedBackgroundContrastEnabled`,
    /// which the running apps read once they are told. Writing only the first left a running
    /// Finder's sidebar as glass (measured 13 December 2026: sidebar 239,242,242 over Bliss either
    /// way; with both keys and both announcements it turns 242,245,243 and back, live). So the
    /// second follows the first, announced the way System Settings does it (as CopyCat found).
    static func announceReduceTransparency() {
        let on = holds(SystemBridge.shared.readDefault("com.apple.universalaccess", reduceTransparencyKey), type: "bool", value: "true")
        let domain = "com.apple.Accessibility" as CFString
        CFPreferencesSetValue("EnhancedBackgroundContrastEnabled" as CFString, NSNumber(value: on ? 1 : 0), domain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.apple.accessibility.cache.enhance.background.contrast" as CFString), nil, nil, true)
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("AXInterfaceReduceTransparencyStatusDidChange"), object: nil, userInfo: nil, deliverImmediately: true)
        if on { verifyReduceTransparency() }
    }

    /// Whether the switch is wanted on, and the system's key as `defaults` reads it from another
    /// process: this one keeps its own write even when the preferences daemon refused it.
    static func readReduceTransparency() -> (wanted: Bool, stored: String?) {
        (holds(SystemBridge.shared.readDefault("com.apple.universalaccess", reduceTransparencyKey), type: "bool", value: "true"),
         SystemBridge.shared.readDefault("com.apple.Accessibility", "EnhancedBackgroundContrastEnabled"))
    }

    /// Checks, as CopyCat does, that the system took the switch: up to `tries` more times 0.15 s
    /// apart. Still refused (a managed Mac) while still wanted → `refused`, by default the offer
    /// of the switch in System Settings, so "Classic Finder" never stands on over glass unsaid.
    static func verifyReduceTransparency(tries: Int = 10,
                                         read: @escaping () -> (wanted: Bool, stored: String?) = readReduceTransparency,
                                         refused: @escaping () -> Void = offerReduceTransparencySwitch) {
        DispatchQueue.global(qos: .userInitiated).async {
            let now = read()
            DispatchQueue.main.async {
                guard now.wanted, now.stored != "1" else { return }
                guard tries > 0 else { refused(); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    verifyReduceTransparency(tries: tries - 1, read: read, refused: refused)
                }
            }
        }
    }

    private static var transparencyOffered = false

    /// Once a session, and never in a screenshot run (its modal alert would block the run's quit).
    private static func offerReduceTransparencySwitch() {
        guard !transparencyOffered, ProcessInfo.processInfo.environment["RETROMAC_ONLY_APPS"] == nil else { return }
        transparencyOffered = true
        let alert = NSAlert()
        alert.messageText = L("macOS kept Reduce Transparency off")
        alert.informativeText = L("The classic themes turn on Reduce Transparency so windows are solid, as they were then, but this Mac did not accept the change, perhaps because it is managed. Turn it on yourself under Accessibility ▸ Display.")
        alert.addButton(withTitle: L("Open Accessibility Settings"))
        alert.addButton(withTitle: L("Not Now"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?Seeing_Display") {
            NSWorkspace.shared.open(url)
        }
    }

    /// WindowServer reads the key only when System Settings tells it to: tell it ourselves.
    private static func showMenuBarBackgroundNow() {
        guard let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let set = dlsym(sky, "SLSSetMenuBarUseBlurredAppearance") else { return }
        let on = Self.holds(SystemBridge.shared.readDefault("-g", menuBarBackground.key), type: "bool", value: "true")
        // One argument, no connection: a connection id passed first read as "on" (macOS 27.3).
        // WindowServer then writes the key itself (false deletes it), as System Settings does.
        _ = unsafeBitCast(set, to: (@convention(c) (Bool) -> Int32).self)(on)
    }

    private static func withSquareCorners(_ tweaks: [DockThemeConfig.SystemTweak]) -> [DockThemeConfig.SystemTweak] {
        guard let radius = TitleBarOverlayController.shared.desiredCornerRadius else { return tweaks }
        let mine = cornerTweaks(radius: radius)
        let keys = Set(mine.map { $0.key })
        return tweaks.filter { !keys.contains($0.key) } + mine
    }

    /// Put every tracked key back to the user's original value. Pass `sync: true` on the quit
    /// path — the app process exits right after `applicationWillTerminate`, so an async restore
    /// would be killed mid-flight and leave the Finder tweaks (font size, corners…) stuck.
    static func restore(sync: Bool = false) {
        pending = nil
        if sync { queue.sync { reconcile(to: []) } }
        else { queue.async { reconcile(to: []) } }
    }

    /// The corner radius is a global default each AppKit app reads only when it launches: the
    /// Finder is relaunched with it, every other open app keeps its old corners until it is
    /// reopened. When the user picks a theme that changes them, RetroMac offers to reopen the
    /// open apps now (each asked to quit normally, so it can ask about unsaved work first), with
    /// the apps listed to leave some out, and a "Don't ask again".
    /// `launchedBefore`: only the apps started before then still have the old corners.
    static func offerAppRestartIfNeeded(for config: DockThemeConfig, squareCorners: Bool = false,
                                        launchedBefore: Date? = nil,
                                        stillWanted: @escaping () -> Bool = { true }) {
        guard !d.bool(forKey: restartOfferKey) else { return }
        let hasCorner = squareCorners || (config.systemTweaks ?? []).contains {
            $0.key == "NSConvolutionOverride1" || $0.key == "NSSplitViewItemGlassMinimumCornerRadius"
        }
        guard hasCorner else { return }
        // Not now: a switch is several steps, and the boot screen is still up. The offer waits
        // until the switch has settled and the corners are still wanted. Run modal under the boot
        // cover, an alert once starved the timer that takes the cover down.
        offerTimer?.invalidate()
        offerTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { t in
            guard stillWanted() else { t.invalidate(); offerTimer = nil; return }
            guard NSApp.isRunning, !SplashController.shared.isPresenting else { return }
            t.invalidate(); offerTimer = nil
            let apps = restartableApps(launchedBefore: launchedBefore ?? .distantFuture)
            guard !apps.isEmpty, !d.bool(forKey: restartOfferKey) else { return }
            askToRestart(apps)
        }
    }

    private static let restartOfferKey = "appRestartOfferSuppressed"
    private static var offerTimer: Timer?
    static weak var offer: NSWindow?   // the open alert; set by a test too

    /// Another theme was picked: the offer goes, waiting or open, as Not Now.
    static func withdrawOffer() {
        offerTimer?.invalidate(); offerTimer = nil
        guard let offer, NSApp.modalWindow === offer else { return }
        NSApp.stopModal(withCode: .abort)
        // The modal loop looks up only at its next event.
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(wake, atStart: true) }
    }

    /// The open apps a relaunch would change: regular ones started before the corners changed,
    /// not RetroMac and not the Finder (relaunched with the corners already).
    private static func restartableApps(launchedBefore: Date) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleURL != nil
                && $0.processIdentifier != getpid() && $0.bundleIdentifier != "com.apple.finder"
                && ($0.launchDate ?? .distantPast) < launchedBefore
        }
        .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private static func askToRestart(_ apps: [NSRunningApplication]) {
        let alert = NSAlert()
        alert.messageText = L("Restart the open apps for the theme's window corners?")
        alert.informativeText = L("An app takes on this era's window corners when it starts, so the windows already open keep their rounded ones. RetroMac can quit the apps ticked below and open them again now. Each is asked to quit the normal way, so it can ask about unsaved work first. The Finder has the new corners already.")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("Restart Apps"))
        alert.addButton(withTitle: L("Not Now"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Don't ask again")

        let boxes = apps.map { app -> NSButton in
            let b = NSButton(checkboxWithTitle: app.localizedName ?? app.bundleIdentifier ?? "App", target: nil, action: nil)
            b.state = .on
            return b
        }
        let stack = NSStackView(views: boxes)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        let height = min(CGFloat(boxes.count) * 22, 220)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: height))
        scroll.hasVerticalScroller = boxes.count * 22 > 220
        scroll.drawsBackground = false
        stack.frame = NSRect(x: 0, y: 0, width: 300, height: CGFloat(boxes.count) * 22)
        let doc = FlippedView(frame: stack.frame)
        doc.addSubview(stack)
        scroll.documentView = doc
        alert.accessoryView = scroll

        NSApp.activate(ignoringOtherApps: true)
        offer = alert.window
        let answer = alert.runModal()
        offer = nil
        if alert.suppressionButton?.state == .on { d.set(true, forKey: restartOfferKey) }
        guard answer == .alertFirstButtonReturn else { return }
        restart(zip(apps, boxes).filter { $0.1.state == .on }.map(\.0))
    }

    private final class FlippedView: NSView { override var isFlipped: Bool { true } }

    /// Quit each app the normal way and open it again once it is gone. An app that does not quit
    /// (its user cancelled, or it hangs) is left running after half a minute.
    static func restart(_ apps: [NSRunningApplication]) {
        for app in apps {
            guard let url = app.bundleURL else { continue }
            guard app.terminate() else { continue }
            var waited = 0.0
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { t in
                waited += 0.5
                if app.isTerminated {
                    t.invalidate()
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = false
                    NSWorkspace.shared.openApplication(at: url, configuration: config)
                    print("[Corners] Reopened \(app.localizedName ?? url.lastPathComponent)")
                } else if waited >= 30 {
                    t.invalidate()
                }
            }
        }
    }

    /// Crash / force-quit recovery: a leftover snapshot at launch means the previous session
    /// never restored — undo unconditionally. If the theme is still active + the switch on,
    /// `applyWallpaper()` → `apply()` re-applies right after, so this can't fight a live theme.
    /// `sync`: done before returning, for the watchdog, which exits right after.
    static func restoreIfNeeded(sync: Bool = false) {
        if d.bool(forKey: snapKey) { restore(sync: sync) }
        queue.async { dropOrphanedSquareCorners() }
    }

    /// The dev build beside the release, or the other way round.
    static var anotherRetroMacRuns: Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.contains {
            $0.processIdentifier != me && ($0.bundleIdentifier ?? "").hasPrefix("com.retromac.app")
        }
    }

    /// The overlay's corner value left on the system with nothing tracking it: a session killed
    /// outright, or two RetroMacs (a dev build beside the release) where the second snapshotted
    /// the first one's value as the "original" and put it back on restore. It goes only when it
    /// is the value RetroMac recorded writing; anything else is the user's.
    private static func dropOrphanedSquareCorners() {
        // Another RetroMac running (the dev build beside the release) may be the one using the
        // value right now; it is then not an orphan, and deleting it would take that one's
        // square corners away mid-session.
        guard !anotherRetroMacRuns else { return }
        let stored = (d.array(forKey: origKey) as? [[String: String]]) ?? []
        let tracked = stored.contains { $0["domain"] == "-g" && $0["key"] == "NSConvolutionOverride1" }
        guard !tracked, let value = SystemBridge.shared.readDefault("-g", "NSConvolutionOverride1"),
              isOurs(value, written: shared?.string(forKey: cornerOwnerKey)) else { return }
        print("[SystemTweaks] untracked NSConvolutionOverride1=\(value) (ours, from a session that never restored): deleting")
        _ = SystemBridge.shared.runDefaults(["delete", "-g", "NSConvolutionOverride1"])
        shared?.removeObject(forKey: cornerOwnerKey)
        for app in refreshTargets(domain: "-g", refresh: "Finder") { _ = SystemBridge.shared.killall(app) }
    }

    // MARK: - Core

    /// Make the currently-applied set exactly equal `target`: revert tracked keys not in the
    /// target, snapshot+write new ones, then `killall` each affected app once.
    /// `dockHidden`: the theme hides the Mac's Dock, so what is written for it can wait for its
    /// next start (it gets one when it comes back): a restart brings every minimised window back.
    private static func reconcile(to requested: [DockThemeConfig.SystemTweak], dockHidden: Bool = false) {
        let sb = SystemBridge.shared
        func id(_ domain: String, _ key: String) -> String { domain + "\t" + key }

        // Enforce the cosmetic allowlist: anything off it is dropped here (the single sink), so a
        // dropped key that was tracked before falls out of `targetIDs` and gets reverted in step 1.
        let target = requested.filter { isTweakAllowed($0) }
        if target.count != requested.count {
            let dropped = requested.filter { !isTweakAllowed($0) }.map { $0.domain + "/" + $0.key }
            print("[SystemTweaks] ignored non-allowlisted tweaks: \(dropped)")
        }

        var stored = (d.array(forKey: origKey) as? [[String: String]]) ?? []
        let targetIDs = Set(target.map { id($0.domain, $0.key) })
        var kill = Set<String>()
        var menuBarChanged = false
        var transparencyChanged = false
        var changed = false
        var written: [String] = []

        // 1. Revert any tracked key that the new target no longer includes. CRITICAL: only stop
        //    tracking a key once the restore actually reached the user's original state. If a
        //    `defaults write/delete` fails, keep the snapshot entry so a later reconcile or the
        //    next launch retries — otherwise a single transient failure would lose the original
        //    value forever (the whole point of the snapshot is reversibility).
        var remaining: [[String: String]] = []
        for e in stored {
            guard let domain = e["domain"], let key = e["key"], let type = e["type"] else { continue }
            if targetIDs.contains(id(domain, key)) { remaining.append(e); continue }
            let orig = e["orig"] ?? ""
            let restored: Bool
            if orig.isEmpty {
                // Original was unset ⇒ restore = delete. A failed delete is fine only if the key
                // is already absent (goal reached); otherwise keep tracking to retry.
                if case .success = sb.runDefaults(["delete", domain, key]) { restored = true }
                else { restored = (sb.readDefault(domain, key) == nil) }
            } else {
                // Write the original back; keep tracking unless it succeeded.
                if case .success = sb.runDefaults(["write", domain, key, flag(type), literal(type, orig)]) { restored = true }
                else { restored = false }
            }
            if !restored { remaining.append(e); continue }   // retry later — do NOT drop the original
            changed = true
            if isCorner(domain, key) { shared?.removeObject(forKey: cornerOwnerKey) }
            if key == reduceTransparencyKey { transparencyChanged = true }
            if key == menuBarBackground.key { menuBarChanged = true; continue }   // no app to restart
            kill.formUnion(refreshTargets(domain: domain, refresh: e["refresh"], key: key))
        }
        stored = remaining
        let storedIDs = Set(stored.compactMap { e -> String? in
            guard let dm = e["domain"], let k = e["key"] else { return nil }
            return id(dm, k)
        })

        // 2. Snapshot every new target's original, and PERSIST the snapshot BEFORE writing any
        //    tweak. Otherwise a crash between the write and the persist leaves the change on the
        //    system with nothing recording how to undo it (e.g. the Finder font/view size stays
        //    stuck after a crash, since the next launch has no snapshot to revert).
        for t in target where !storedIDs.contains(id(t.domain, t.key)) {
            var orig = sb.readDefault(t.domain, t.key) ?? ""   // "" ⇒ was unset ⇒ restore deletes
            // A corner value RetroMac recorded writing is its own, not the user's: another RetroMac
            // (a dev build beside the release) or a session that never restored left it there.
            // Snapshotting it as the original would put it back for good on every restore.
            if isCorner(t.domain, t.key), isOurs(orig, written: shared?.string(forKey: cornerOwnerKey)) { orig = "" }
            stored.append([
                "domain": t.domain, "key": t.key, "type": t.type,
                "orig": orig, "refresh": t.refresh ?? ""
            ])
        }
        persistSnapshot(stored)   // crash-safe: snapshot on disk before the system is touched

        // 3. Write each target tweak that is not already so (the snapshot above records how to
        //    undo them). Only a real change restarts the Dock or the Finder: writing every key
        //    and restarting both on every pass made them flicker on each theme switch and display
        //    change, and on every Space switch with the theme on chosen Spaces.
        for t in target where !Self.holds(sb.readDefault(t.domain, t.key), type: t.type, value: t.value) {
            if isCorner(t.domain, t.key) { shared?.set(t.value, forKey: cornerOwnerKey); shared?.synchronize() }   // before the write: a crash in between still knows
            sb.runDefaults(["write", t.domain, t.key, flag(t.type), literal(t.type, t.value)])
            changed = true; written.append(t.key)
            if t.key == reduceTransparencyKey { transparencyChanged = true }
            if t.key == menuBarBackground.key { menuBarChanged = true; continue }
            kill.formUnion(refreshTargets(domain: t.domain, refresh: t.refresh, key: t.key))
        }
        persistSnapshot(stored)   // re-persist (keeps the empty-after-revert case in sync)

        // 4. One refresh per affected app + a color/appearance nudge for freshly-launched apps.
        if dockHidden { kill.remove("Dock") }
        for app in kill.sorted() { sb.killall(app) }
        if menuBarChanged { showMenuBarBackgroundNow() }
        // The system's key can lag the shown one already on (RetroMac 3.2.1 wrote only the shown
        // one, or a crash came between): catch it up too, as CopyCat does when either disagrees.
        let lagging = !transparencyChanged && target.contains { $0.key == reduceTransparencyKey }
            && sb.readDefault("com.apple.Accessibility", "EnhancedBackgroundContrastEnabled") != "1"
        if transparencyChanged || lagging { announceReduceTransparency() }
        if changed { notifyChanged() }   // every app hears it: not on a pass that changed nothing (GitHub #21)
        print("[SystemTweaks] target=\(target.count) tracked=\(stored.count) written=\(written) refreshed=\(kill.sorted())")
    }

    /// Persist the snapshot (or clear it when nothing is tracked) and flush to disk so a
    /// force-quit / crash can still undo on the next launch.
    private static func persistSnapshot(_ stored: [[String: String]]) {
        if stored.isEmpty {
            d.removeObject(forKey: origKey)
            d.removeObject(forKey: snapKey)
        } else {
            d.set(stored, forKey: origKey)
            d.set(true, forKey: snapKey)
        }
        d.synchronize()
    }

    /// Whether `current` (as `defaults read` prints it) already is `value`: bools as 1/0,
    /// numbers by value, anything else as text.
    static func holds(_ current: String?, type: String, value: String) -> Bool {
        guard let current = current?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        switch type {
        case "bool":
            func b(_ s: String) -> Bool? { ["1", "true", "yes"].contains(s.lowercased()) ? true : ["0", "false", "no"].contains(s.lowercased()) ? false : nil }
            return b(current) != nil && b(current) == b(value)
        case "int", "float":
            guard let c = Double(current), let v = Double(value) else { return false }
            return abs(c - v) < 1e-9
        default:
            return current == value
        }
    }

    private static func flag(_ type: String) -> String {
        switch type {
        case "bool":  return "-bool"
        case "int":   return "-int"
        case "float": return "-float"
        default:      return "-string"
        }
    }

    /// Normalise a value for `defaults write`. Critical for booleans: `defaults read` PRINTS a
    /// bool as `1`/`0`, but `defaults write -bool 1` is rejected outright (exit 255 — it only
    /// accepts true/false/yes/no). Snapshotted originals therefore come back as "1"/"0" and,
    /// written back verbatim, the restore silently failed every single time: the user's original
    /// setting was never returned and the snapshot entry could never be retired, so the app
    /// retried the same doomed command on every launch. Only bools need the translation; int,
    /// float and string round-trip through `defaults read` unchanged.
    static func literal(_ type: String, _ value: String) -> String {
        guard type == "bool" else { return value }
        switch value.trimmingCharacters(in: .whitespaces).lowercased() {
        case "1", "true", "yes":  return "true"
        case "0", "false", "no":  return "false"
        default:                  return value
        }
    }

    /// Which app(s) to `killall` so a change becomes visible. Explicit `refresh` wins; otherwise
    /// derive from the domain. A global key shows after refreshing the Finder (other apps pick it
    /// up on their next launch); the Dock only for the one that changes the Dock's own look.
    /// Restarting the Dock for scroll bars or window animations cost every app its badge — Mail
    /// sends its count again only when it changes — and switching Snow Leopard to Mountain Lion
    /// did exactly that.
    static func refreshTargets(domain: String, refresh: String?, key: String = "") -> Set<String> {
        // Clamp an explicit refresh to Finder/Dock only — a theme must never be able to `killall`
        // an arbitrary process (e.g. loginwindow, WindowServer). Anything else falls back to the
        // domain-derived default.
        if let r = refresh, r == "Finder" || r == "Dock" { return [r] }
        switch domain {
        case "com.apple.finder":         return ["Finder"]
        case "com.apple.dock":           return ["Dock"]
        case "com.apple.universalaccess": return ["Dock"]
        case "-g", "NSGlobalDomain":      return key == "AppleReduceDesktopTinting" ? ["Finder", "Dock"] : ["Finder"]
        default:                          return ["Finder", "Dock"]
        }
    }

    private static func notifyChanged() {
        for n in ["AppleColorPreferencesChangedNotification", "AppleInterfaceThemeChangedNotification"] {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name(n), object: nil, userInfo: nil, deliverImmediately: true)
        }
    }
}
