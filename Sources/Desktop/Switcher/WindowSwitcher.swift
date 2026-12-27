import AppKit
import SkyLightBridge
import Carbon.HIToolbox

/// What each theme's era could do to change windows (Lastenheft 3.0, SW-01): one explicit entry
/// per theme id, with the mode, how sure the reference is and where it comes from. An app
/// switcher, a window switcher, an overview and a plain focus cycle are different things, and a
/// "Mac" or "Windows" family says nothing about which one an era had.
struct SwitcherCapability: Equatable {
    enum Mode: Equatable {
        case none
        /// Each press moves the focus straight to the next window; no panel (CDE's Alt+Tab).
        case focusCycle
        /// The overview RetroMac already draws (Exposé, Snow Leopard).
        case expose
        /// macOS's own Mission Control (Mountain Lion).
        case missionControl
        /// A panel of window icons chosen while the modifiers are held (Windows 95 … XP).
        case altTab
        /// Windows Flip, and Flip 3D on its own entry (Vista, 7).
        case flip
    }
    /// SW-02: a mode without a reference stays off until one is in.
    enum Reference: Equatable { case confirmed, documented, pending }

    let mode: Mode
    let reference: Reference
    let source: String
    /// What the switcher does here, for Settings ▸ Shortcuts.
    let summary: String

    var isAvailable: Bool { mode != .none && reference != .pending }

    static let version = 1
    static let unsupported = SwitcherCapability(mode: .none, reference: .documented, source: "", summary: "This theme has no window switcher.")

    private static func none(_ why: String) -> SwitcherCapability {
        SwitcherCapability(mode: .none, reference: .documented, source: "Lastenheft 3.0, 8.2", summary: why)
    }
    private static func pending(_ mode: Mode, _ what: String) -> SwitcherCapability {
        SwitcherCapability(mode: mode, reference: .pending, source: "Lastenheft 3.0, 8.2",
                           summary: String(format: L("%@ comes once its reference screenshots are in."), L(what)))
    }

    /// Windows 95 to XP's panel (64a W02); 4051 keeps XP's until its own is checked on the build.
    private static let altTab = SwitcherCapability(
        mode: .altTab, reference: .documented, source: "Lastenheft 64a, W02",
        summary: "Hold the keys: a panel with an icon for each window, the next one framed; each press moves on, letting go brings it forward and a minimized one back. A quick press switches at once. Esc cancels.")

    /// The release matrix of Lastenheft 3.0, 8.2.
    static let matrix: [String: SwitcherCapability] = [
        "com.retromac.sun.solaris8-cde": SwitcherCapability(
            mode: .focusCycle, reference: .documented, source: "Solaris CDE User's Guide 806-1360 [S4]",
            summary: "Each press moves to the next window, Shift to the one before, as CDE's Alt+Tab did. No panel."),
        "com.retromac.apple.snow-leopard": SwitcherCapability(
            mode: .expose, reference: .documented, source: "Exposé since Mac OS X 10.3 [A1]",
            summary: "Opens Exposé with every window."),
        "com.retromac.apple.tiger": SwitcherCapability(
            mode: .expose, reference: .documented, source: "Exposé since Mac OS X 10.3 [A1]",
            summary: "Opens Exposé with every window."),
        "com.retromac.apple.mountain-lion": SwitcherCapability(
            mode: .missionControl, reference: .documented, source: "Mission Control since Mac OS X 10.7",
            summary: "Opens Mission Control."),
        "com.retromac.apple.mavericks": SwitcherCapability(
            mode: .missionControl, reference: .documented, source: "Mission Control since Mac OS X 10.7",
            summary: "Opens Mission Control."),
        "com.retromac.microsoft.windows95": altTab,
        "com.retromac.microsoft.windows-nt4-workstation": altTab,
        "com.retromac.microsoft.windows98": altTab,
        "com.retromac.microsoft.gaming-pc-1999": altTab,
        "com.retromac.microsoft.windowsme": altTab,
        "com.retromac.microsoft.windows2000": altTab,
        "com.retromac.microsoft.windowsxp": altTab,
        "com.retromac.microsoft.windowsxp-aqua": altTab,
        "com.retromac.microsoft.longhorn4051": altTab,
        "com.retromac.microsoft.windowsvista": SwitcherCapability(
            mode: .flip, reference: .documented, source: "Lastenheft 64a, W02",
            summary: "Windows Flip: hold the keys for a glass panel with a picture of each window and the desktop last; letting go brings the framed one forward. Pictures need Screen Recording, without it the programs' icons stand in. Esc cancels. With ⌘ added the keys show Flip 3D, the windows as a stack in perspective. ⌃⌘ with the same key keeps it open: Tab or the mouse wheel turns it, Return or a click takes a window, Esc closes it."),
        "com.retromac.microsoft.windows7": SwitcherCapability(
            mode: .flip, reference: .documented, source: "Lastenheft 64a, W02",
            summary: "Windows Flip: hold the keys for a glass panel with a picture of each window and the desktop last; resting on one shows it alone on the desktop (Aero Peek). Pictures and Peek need Screen Recording. Esc cancels. With ⌘ added the keys show Flip 3D, the windows as a stack in perspective. ⌃⌘ with the same key keeps it open: Tab or the mouse wheel turns it, Return or a click takes a window, Esc closes it."),
        "com.retromac.kde.kde1": pending(.focusCycle, "kwm's Alt+Tab through the current desktop's windows (Lastenheft KDE K13)"),
        "com.retromac.qnx.neutrino621-photon": pending(.focusCycle, "Photon's Alt+Tab cycle (documented for later versions, not yet for 6.2.1)"),
        "com.retromac.apple.aqua-cheetah": none("Mac OS X 10.0 had neither Exposé nor a Command-Tab panel."),
        MacLuna.id: none("Mac OS X 10.0, after which it works, had neither Exposé nor a Command-Tab panel."),
        "com.retromac.apple.system6": none("System 6 keeps its application menu."),
        "com.retromac.apple.system7-authentic": none("System 7 keeps its application menu."),
        "com.retromac.apple.macos9": none("Mac OS 9 keeps its application menu."),
        "com.retromac.apple.macos9-authentic": none("Mac OS 9 keeps its application menu."),
        "com.retromac.apple.copland": none("Copland D11E4 shows no window switcher in any of its screenshots."),
        "com.retromac.apple.rhapsody-dr2": none("Rhapsody DR2 switches with the application menu at the right end of the menu bar."),
        "com.retromac.microsoft.windows31": none("Windows 3.1 keeps the Task List of its Program Manager."),
        "com.retromac.microsoft.windows30": none("Windows 3.0 keeps the Task List of its Program Manager."),
        "com.retromac.be.beos5": none("BeOS keeps its Deskbar."),
        "com.retromac.next.nextstep": none("NeXTSTEP keeps its dock."),
        "com.retromac.ibm.os2warp4": none("OS/2 keeps its WarpCenter."),
        "com.retromac.sgi.irix": none("IRIX keeps its Toolchest."),
        "com.retromac.amiga.workbench41": none("Workbench keeps its screens."),
        "com.retromac.atari.tos404": none("TOS 4.04 ran one program at a time; the application list in the Desk menu came with MultiTOS."),
        "com.retromac.tv.futurama": none("A made-up theme gets no made-up switcher."),
        "com.retromac.personal.maiks-favourite": none("A made-up theme gets no made-up switcher."),
        "com.retromac.personal.maiks-favourite-2": none("A made-up theme gets no made-up switcher."),
        "com.retromac.seasonal.halloween": none("Today's Mac with a costume on: the Mac's own switcher stays."),
    ]

    /// SW-A1: a theme without an entry starts no switcher.
    static func forTheme(_ id: String?) -> SwitcherCapability { ThemeManager.hostID(id).flatMap { matrix[$0] } ?? unsupported }
}

/// The historic window switcher (Lastenheft 3.0, 8). ⌃⌥Tab by default, Shift the other way. Its
/// hotkeys exist only while the active theme has a switcher and it is on for that theme, so a
/// switcher that is off takes no key (SW-04). Exposé and the switcher never run together, and
/// Rescue Desktop stops it (SW-11).
final class WindowSwitcher {
    static let shared = WindowSwitcher()

    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private static let signature = OSType(0x52535754)   // "RSWT"

    private var capability: SwitcherCapability {
        guard AppSettings.shared.dockEnabled else { return .unsupported }
        return SwitcherCapability.forTheme(ThemeManager.shared.activeTheme?.config.id)
    }

    static var isOnForActiveTheme: Bool {
        guard let id = ThemeManager.shared.activeTheme?.config.id else { return false }
        return !AppSettings.shared.switcherOffThemes.contains(id)
    }

    /// Takes the hotkeys when the theme has a switcher and it is on, lets them go otherwise.
    func update() {
        stop()
        let s = AppSettings.shared
        guard capability.isAvailable, Self.isOnForActiveTheme, s.switcherHotkeyModifiers != 0 else { return }
        installHandler()
        var keys = [(UInt32(1), s.switcherHotkeyModifiers), (2, s.switcherHotkeyModifiers | UInt32(shiftKey))]
        // Flip 3D's Win+Tab: the same keys with ⌘ added, unless ⌘ is already one of them.
        if capability.mode == .flip, s.switcherHotkeyModifiers & UInt32(cmdKey) == 0 {
            keys += [(4, s.switcherHotkeyModifiers | UInt32(cmdKey)), (5, s.switcherHotkeyModifiers | UInt32(cmdKey | shiftKey))]
            // Ctrl+Win+Tab, the stack that stays open: ⌃⌘ with the same key, unless that is Win+Tab already.
            let sticky = UInt32(controlKey | cmdKey)
            if s.switcherHotkeyModifiers | UInt32(cmdKey) != sticky { keys += [(6, sticky), (7, sticky | UInt32(shiftKey))] }
        }
        for (id, mods) in keys {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(s.switcherHotkeyCode, mods, EventHotKeyID(signature: Self.signature, id: id),
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref { hotKeys.append(ref) }
        }
    }

    /// Lets every key go and ends a cycle in progress (theme off, rescue, error).
    func stop() {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys = []
        endCycle()
        if CoolSwitch.shared.isRunning { CoolSwitch.shared.cancel() }
    }

    private var modeKeys: [EventHotKeyRef] = []
    /// Keys taken only while the switcher shows: Esc with its keys held cancels; Flip 3D's stack
    /// that stays open also takes Tab and ⇧Tab to turn, Return to take the front one and Esc alone.
    func setModeKeys(_ on: Bool, extra: UInt32 = 0, sticky: Bool = false) {
        modeKeys.forEach { UnregisterEventHotKey($0) }
        modeKeys = []
        guard on else { return }
        installHandler()   // Vista's Quick Launch button opens the stack with the switcher's keys off too
        var keys = [(kVK_Escape, AppSettings.shared.switcherHotkeyModifiers | extra, UInt32(3))]
        if sticky {
            keys += [(kVK_Escape, 0, 3), (kVK_Tab, 0, 8), (kVK_Tab, UInt32(shiftKey), 9), (kVK_Return, 0, 10), (kVK_ANSI_KeypadEnter, 0, 10)]
        }
        for (code, mods, id) in keys {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(code), mods, EventHotKeyID(signature: Self.signature, id: id),
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref { modeKeys.append(ref) }
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == WindowSwitcher.signature else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async {
                switch id.id {
                case 3: CoolSwitch.shared.cancel()
                case 4, 5: CoolSwitch.shared.press(backward: id.id == 5, style: .flip3D)
                case 6, 7: CoolSwitch.shared.press(backward: id.id == 7, style: .flip3D, sticky: true)
                case 8, 9: if CoolSwitch.shared.isRunning { CoolSwitch.shared.press(backward: id.id == 9) }
                case 10: CoolSwitch.shared.commit()
                default: WindowSwitcher.shared.fire(backward: id.id == 2)
                }
            }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    private func fire(backward: Bool) {
        guard !ExposeController.shared.isOpen || capability.mode == .expose else { return }   // SW-11
        switch capability.mode {
        case .focusCycle: step(backward: backward)
        case .expose: ExposeController.shared.toggle(.allWindows)
        case .missionControl: CDEActions.missionControl()
        case .altTab: CoolSwitch.shared.press(backward: backward)
        case .flip: CoolSwitch.shared.press(backward: backward, style: .flip)
        case .none: break
        }
    }

    // MARK: Focus cycle (CDE)

    /// A window the cycle can move to: the WindowServer's id and its owner.
    struct Target: Equatable { let wid: CGWindowID; let pid: pid_t }

    private var cycle: [Target] = []
    private var index = 0
    private var modifierWatch: Timer?

    /// The windows in front-to-back order, as the WindowServer stacks them: ordinary windows of
    /// regular apps, never RetroMac's own (bars, panels, overlays) and nothing tiny (SW-07).
    static func cycleTargets() -> [Target] {
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let wid = w[kCGWindowNumber as String] as? CGWindowID,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], (b["Width"] ?? 0) >= 60, (b["Height"] ?? 0) >= 40,
                  NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular else { return nil }
            return Target(wid: wid, pid: pid)
        }
    }

    /// The next index of a cycle over `count` windows, round in either direction.
    static func nextIndex(_ i: Int, count: Int, backward: Bool) -> Int {
        guard count > 0 else { return 0 }
        return ((backward ? i - 1 : i + 1) % count + count) % count
    }

    /// One press: the list is taken at the first press and kept while the modifiers are held
    /// (SW-06), so repeated presses walk through every window; a window that has gone is dropped.
    private func step(backward: Bool) {
        if modifierWatch == nil {
            cycle = Self.cycleTargets()
            index = 0
            let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
                if NSEvent.modifierFlags.intersection([.control, .option, .command]).isEmpty { self?.endCycle() }
            }
            RunLoop.main.add(t, forMode: .common)
            modifierWatch = t
        }
        while cycle.count > 1 {
            index = Self.nextIndex(index, count: cycle.count, backward: backward)
            let t = cycle[index]
            if focus(t) { return }
            cycle.remove(at: index)
            if index >= cycle.count { index = 0 }
        }
    }

    private func endCycle() {
        modifierWatch?.invalidate(); modifierWatch = nil
        cycle = []
    }

    /// Raise the window and give its app the focus. False when the window is no longer there.
    /// Whether it is there the WindowServer says at once; the raise goes through Accessibility,
    /// off the main thread, as every slow query must (PERF-05).
    private func focus(_ t: Target) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: t.pid), !app.isTerminated,
              let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, t.wid) as? [[String: Any]], !info.isEmpty else { return false }
        // The window server, not activate(): since macOS 14 an inactive app's request is ignored.
        if !skb_focus_window(t.pid, t.wid) { app.activate(options: [.activateIgnoringOtherApps]) }
        TitleBarOverlayController.axQueue(t.pid).async {
            guard let w = TitleBarOverlayController.findAXWindow(t.wid, pid: t.pid) else { return }
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        return true
    }
}
