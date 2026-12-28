import AppKit

/// Whether Mission Control is open. macOS says so nowhere, but its WindowManager puts up one
/// backdrop window per display for as long as it is: layer 19, exactly the display's size (found by
/// qeesung/JankyBorders). They come and go with the WindowServer's create and destroy events, which
/// `WindowBorderController` passes on. Main thread only.
enum MissionControlWatch {
    private static var backdrops: Set<CGWindowID> = []
    static var isOpen: Bool { !backdrops.isEmpty }
    private static var closedAt = Date.distantPast

    /// How long after closing the windows may still be on their way back to full size.
    static let settleTime: TimeInterval = 0.6
    /// Open, or closed a moment ago: a photograph of a window may catch it shrunken.
    static var windowsAreShrunken: Bool { shrunken(open: isOpen, closedAt: closedAt) }
    static func shrunken(open: Bool, closedAt: Date, now: Date = Date()) -> Bool {
        open || now.timeIntervalSince(closedAt) < settleTime
    }

    static func isBackdrop(owner: String?, layer: Int?, bounds: CGRect, displays: [CGRect]) -> Bool {
        owner == "WindowManager" && layer == 19 && displays.contains(bounds)
    }

    /// A window was made or came to a Space; true when that opened Mission Control.
    static func created(_ wid: CGWindowID) -> Bool {
        guard wid != 0, isBackdropNow(wid) else { return false }
        let wasOpen = isOpen
        backdrops.insert(wid)
        return !wasOpen
    }

    /// Backdrops that are gone are let go; true when that closed Mission Control. Asks nothing
    /// while it is closed, so the regular syncs call it as the net under a missed event.
    static func recheck() -> Bool {
        guard isOpen else { return false }
        backdrops = backdrops.filter(isBackdropNow)
        if !isOpen { closedAt = Date() }
        return !isOpen
    }

    private static func isBackdropNow(_ wid: CGWindowID) -> Bool {
        guard let w = (CGWindowListCopyWindowInfo(.optionIncludingWindow, wid) as? [[String: Any]])?.first,
              (w[kCGWindowIsOnscreen as String] as? Bool) == true,
              let d = w[kCGWindowBounds as String] as? NSDictionary else { return false }
        var bounds = CGRect.zero
        guard CGRectMakeWithDictionaryRepresentation(d, &bounds) else { return false }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let displays = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        return isBackdrop(owner: w[kCGWindowOwnerName as String] as? String, layer: w[kCGWindowLayer as String] as? Int,
                          bounds: bounds, displays: displays)
    }
}
