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

    private typealias SetTileSizeFn = @convention(c) (Float) -> Void
    private static let savedTileSize = "sysDockOrigTileSize"

    /// The Mac Dock's own size back. 3.3 set it to its smallest under a theme (for Mission Control),
    /// but a new size brings the hidden Dock out: 8 of 8 cold starts, none without (2026-12-14), so
    /// that was dropped. Kept for Macs that still carry the small size (quit, crash recovery).
    static func restoreTileSize() {
        let d = UserDefaults.standard
        guard let size = d.object(forKey: savedTileSize) as? NSNumber,
              let set = symbol("CoreDockSetTileSize", as: SetTileSizeFn.self) else { return }
        set(size.floatValue)
        d.removeObject(forKey: savedTileSize)
    }

    /// Puts a Dock that came out back away: auto-hide asserted again hides it even though it is on.
    static func hideAgain() {
        symbol("CoreDockSetAutoHideEnabled", as: SetAutoHideFn.self)?(DarwinBoolean(true))
    }

    enum Visibility { case hidden, visible, unknown }

    /// Where the Mac's Dock is now, asked through Accessibility. Call it off the main thread: the
    /// Dock answers slowly while it restarts. `edge` is the edge it is hidden at, `screens` the
    /// AppKit frames, the primary first. Unknown without permission, Dock or an answer.
    static func visibility(edge: String, screens: [CGRect]) -> Visibility {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return .unknown }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &kids) == .success,
              let list = (kids as? [AXUIElement])?.first(where: { e in
                  var role: CFTypeRef?
                  AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &role)
                  return role as? String == kAXListRole
              }) else { return .unknown }
        AXUIElementSetMessagingTimeout(list, 0.25)
        var p: CFTypeRef?, s: CFTypeRef?
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return .unknown }
        return isOut(list: CGRect(origin: origin, size: size), edge: edge, screens: screens) ? .visible : .hidden
    }

    /// Out means on a screen and in the half of it along the Dock's edge. Hidden, the list sits just
    /// past the edge, which can be the far side of a neighbouring screen (one below the primary):
    /// that is not out. `list` in Accessibility coordinates (from the primary's top left).
    static func isOut(list: CGRect, edge: String, screens: [CGRect]) -> Bool {
        let top = screens.first?.height ?? 0
        return screens.contains { f in
            let screen = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
            let overlap = screen.intersection(list)
            guard overlap.width > 1, overlap.height > 1 else { return false }
            switch edge {
            case "left":  return list.midX < screen.midX
            case "right": return list.midX > screen.midX
            default:      return list.midY > screen.midY
            }
        }
    }
}
