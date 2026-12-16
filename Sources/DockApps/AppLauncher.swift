import AppKit
import ApplicationServices
import os
import SkyLightBridge

enum AppLauncher {

    /// Each bring-to-front's turn. The app is asked on its own queue, and one that answers late
    /// gives way to a later click instead of taking the front back (Lastenheft 57, W03).
    private static let latest = OSAllocatedUnfairLock(initialState: 0)
    static func newActivation() -> Int { latest.withLock { $0 += 1; return $0 } }
    static func isLatest(_ turn: Int) -> Bool { latest.withLock { $0 == turn } }

    /// `failed` is called on the main queue when a program that was not running could not be started.
    static func launchOrActivate(bundleID: String, failed: (() -> Void)? = nil) {
        // The Windows themes' Finder is their Explorer: Start menu, Quick Launch and the rest.
        if bundleID == ExplorerController.finderBundleID, ExplorerController.isEnabled { ExplorerController.showDefault(); return }
        if bundleID == ExplorerController.finderBundleID, ExplorerController.isFileManager { ExplorerController.showFileManager(nil); return }
        let ws = NSWorkspace.shared
        guard let url = ws.urlForApplication(withBundleIdentifier: bundleID) else {
            print("[Dock] App not found: \(bundleID)")
            failed?()
            return
        }

        if let running = ws.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            // Read here, on the main thread; the rest asks the app and waits on it, off it.
            let pid = running.processIdentifier
            let tracked = MinimizedWindowTracker.shared.allWindows.contains(where: { $0.pid == pid && !$0.isAppLevel })
            let turn = newActivation()
            TitleBarOverlayController.axQueue(pid).async {
                guard isLatest(turn) else { return }
                activate(running, url: url, bundleID: bundleID, tracked: tracked, turn: turn)
            }
        } else {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            ws.openApplication(at: url, configuration: config) { _, error in
                if let error = error {
                    print("[Dock] Launch failed for \(bundleID): \(error)")
                    DispatchQueue.main.async { failed?() }
                } else {
                    print("[Dock] Launched \(bundleID)")
                }
            }
        }
    }

    private static func activate(_ running: NSRunningApplication, url: URL, bundleID: String, tracked: Bool, turn: Int) {
        let ws = NSWorkspace.shared
        do {
            // No window on this Space, not even a minimised one (Accessibility leaves out those on
            // other Spaces): the Mac's own Dock goes to the app's Space. Made frontmost as below,
            // the app got the focus on macOS 27.2.1 and the Space stayed (GitHub #19).
            // A window the tracker saw here (a minimised one coming back right now is not on
            // screen yet, and Accessibility may not list it that moment) keeps the Mac's Dock out:
            // pressed, it played its own way back out of its hidden tile.
            if frontWindowID(pid: running.processIdentifier) == nil, axWindows(pid: running.processIdentifier).isEmpty,
               !tracked, isLatest(turn), pressMacDockTile(bundleID: bundleID) {
                print("[Dock] Activated \(bundleID) (the Mac's Dock)")
                // The pressed Dock may come out; checked once the Space has moved.
                for delay in [2.5, 5.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { DockController.shared.recheckMacDock() } }
                return
            }
            // Raise the app's front window via AX first — on Sonoma/Sequoia
            // NSRunningApplication.activate alone often fails to pull a background
            // app's windows forward (this is why the Win98/XP taskbar, which uses AX,
            // worked while plain Dock tiles didn't). Then activate, ignoring others.
            guard isLatest(turn) else { return }   // a later click while this app was asked
            raiseFrontWindow(pid: running.processIdentifier)
            if running.isHidden { running.unhide() }
            // Since macOS 14 a background app's activate() is ignored, and the window came up only
            // behind the one in front. The window server brings the app's front window forward
            // instead, found in its window list, which needs no permission.
            if let wid = frontWindowID(pid: running.processIdentifier), skb_focus_window(running.processIdentifier, wid) {
                print("[Dock] Activated \(bundleID) (window server)")
                return
            }
            running.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
            if !hasVisibleWindows(pid: running.processIdentifier) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                ws.openApplication(at: url, configuration: config) { _, _ in }
            }
            print("[Dock] Activated \(bundleID)")
        }
    }

    /// Bring an already-running app's front window forward via Accessibility.
    /// macOS's window list isn't guaranteed front-to-back, but the first non-minimized
    /// window is the app's main window in practice; raising it + marking it main makes
    /// the click behave like the real Dock. No-op without AX trust.
    private static func raiseFrontWindow(pid: pid_t) {
        guard SystemBridge.shared.ensureAccessibility() else { print("[Dock] raise: AX not trusted"); return }
        let axApp = AXUIElementCreateApplication(pid)
        // Mark the whole app frontmost via AX — the reliable cross-app bring-to-front on
        // modern macOS, where NSRunningApplication.activate often won't raise a background
        // app's windows from a background (LSUIElement) agent.
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        let wins = axWindows(pid: pid)
        // Prefer the first non-minimized window; fall back to the first window.
        let target = wins.first { w in
            var minRef: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &minRef)
            return (minRef as? Bool) != true
        } ?? wins.first
        guard let window = target else { return }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
    }

    private static func elements(_ e: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(e, attribute as CFString, &ref)
        return ref as? [AXUIElement] ?? []
    }

    /// The app's windows on this Space, minimised ones included; empty without Accessibility.
    private static func axWindows(pid: pid_t) -> [AXUIElement] {
        elements(AXUIElementCreateApplication(pid), kAXWindowsAttribute)
    }

    /// Presses the app's tile in the Mac's own Dock, which still runs, hidden, under a theme and
    /// has a tile for every running app. False without Accessibility or such a tile.
    private static func pressMacDockTile(bundleID: String) -> Bool {
        guard let dock = runningApp(bundleID: "com.apple.dock") else { return false }
        let tiles = elements(AXUIElementCreateApplication(dock.processIdentifier), kAXChildrenAttribute)
            .flatMap { elements($0, kAXChildrenAttribute) }
        guard let tile = tiles.first(where: { tile in
            var sub: CFTypeRef?, url: CFTypeRef?
            AXUIElementCopyAttributeValue(tile, kAXSubroleAttribute as CFString, &sub)
            guard sub as? String == "AXApplicationDockItem" else { return false }   // not a document or a minimised window
            AXUIElementCopyAttributeValue(tile, kAXURLAttribute as CFString, &url)
            return (url as? URL).flatMap { Bundle(url: $0)?.bundleIdentifier } == bundleID
        }) else { return false }
        return AXUIElementPerformAction(tile, kAXPressAction as CFString) == .success
    }

    /// The app's frontmost ordinary window on screen, from the window server's list (front to
    /// back); nil when all of its windows are minimised or hidden.
    private static func frontWindowID(pid: pid_t) -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.first { info in
            (info[kCGWindowOwnerPID as String] as? pid_t) == pid && (info[kCGWindowLayer as String] as? Int) == 0
                && ((info[kCGWindowBounds as String] as? [String: CGFloat])?["Width"] ?? 0) > 1
        }.flatMap { $0[kCGWindowNumber as String] as? CGWindowID }
    }

    private static func hasVisibleWindows(pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return list.contains { info in
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = bounds["Width"], let h = bounds["Height"],
                  w > 1, h > 1 else { return false }
            return true
        }
    }

    static func isRunning(bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    static func runningApp(bundleID: String) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }
    }

    static func terminate(bundleID: String) {
        runningApp(bundleID: bundleID)?.terminate()
    }

    static func forceTerminate(bundleID: String) {
        runningApp(bundleID: bundleID)?.forceTerminate()
    }

    static func showInFinder(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
