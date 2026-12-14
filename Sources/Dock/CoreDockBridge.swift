import AppKit

/// Thin wrapper over the private **CoreDock** API (HIServices). Toggles the system
/// Dock's auto-hide and orientation **live**, without `killall Dock` — so it never
/// restacks the user's windows the way restarting the Dock does (that was the cause of
/// "all background windows jump to front on a theme/dock switch").
///
/// Symbols are resolved at runtime via `dlsym`. If any is missing (a future macOS that
/// drops them), `isAvailable` is false and callers fall back to the defaults + killall
/// path. Same posture as the rest of RetroMac's private-dock usage.
enum CoreDockBridge {

    private typealias SetAutoHideFn = @convention(c) (DarwinBoolean) -> Void

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil } // RTLD_DEFAULT
        return unsafeBitCast(p, to: T.self)
    }

    static var isAvailable: Bool {
        symbol("CoreDockSetAutoHideEnabled", as: SetAutoHideFn.self) != nil
    }

    @discardableResult
    static func setAutoHide(_ enabled: Bool) -> Bool {
        guard let f = symbol("CoreDockSetAutoHideEnabled", as: SetAutoHideFn.self) else { return false }
        OriginalSettings.remember("com.apple.dock", "autohide")
        if AppSettings.shared.debugLogging { print("[Spaces] CoreDock auto-hide → \(enabled)") }
        f(DarwinBoolean(enabled))
        return true
    }

    private typealias GetTileSizeFn = @convention(c) () -> Float
    private typealias SetTileSizeFn = @convention(c) (Float) -> Void
    private static let savedTileSize = "sysDockOrigTileSize"

    /// The Mac's Dock at its smallest while a theme hides it, so that in Mission Control, which
    /// always shows it, it lies wholly behind RetroMac's dock. Its own size is kept for `false`
    /// (and for the crash recovery, which calls it too).
    static func shrink(_ on: Bool) {
        guard let set = symbol("CoreDockSetTileSize", as: SetTileSizeFn.self),
              let get = symbol("CoreDockGetTileSize", as: GetTileSizeFn.self) else { return }
        let d = UserDefaults.standard
        if on {
            if d.object(forKey: savedTileSize) == nil { d.set(get(), forKey: savedTileSize); d.synchronize() }
            guard get() > 0.001 else { return }
            set(0)
            // A new size shows the hidden Dock, and with the endless delay it stayed out (Maik saw its
            // magnified icons over RetroMac's dock): auto-hide asserted again puts it away. Several
            // times, because a Dock still restarting (RetroMac's launch) takes the size later and
            // shows itself after a single assert (Maik, 2026-12-13); while it is meant to stay hidden only.
            for delay in [0.5, 1.5, 3.0, 6.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard DockController.shared.hidesSystemDock, !ThemeSpaces.shared.heldBack else { return }
                    hideAgain()
                }
            }
        } else if let size = d.object(forKey: savedTileSize) as? NSNumber {
            set(size.floatValue)
            d.removeObject(forKey: savedTileSize)
        }
    }

    /// Puts a Dock that came out back away: auto-hide asserted again hides it even though it is on.
    static func hideAgain() {
        symbol("CoreDockSetAutoHideEnabled", as: SetAutoHideFn.self)?(DarwinBoolean(true))
    }

    /// Whether the Mac's Dock lies on a screen now (its tile list inside a screen); false without
    /// Accessibility. Hidden, the list sits just past the screen edge.
    static func isOnScreen() -> Bool {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        var kids: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(dock.processIdentifier), kAXChildrenAttribute as CFString, &kids)
        guard let list = (kids as? [AXUIElement])?.first(where: { e in
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &role)
            return role as? String == kAXListRole
        }) else { return false }
        var p: CFTypeRef?, s: CFTypeRef?
        AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &p)
        AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &s)
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return false }
        let tiles = CGRect(origin: origin, size: size)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0   // AX counts from the primary's top left
        return NSScreen.screens.contains { screen in
            let f = screen.frame
            let overlap = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height).intersection(tiles)
            return overlap.width > 1 && overlap.height > 1
        }
    }

}
