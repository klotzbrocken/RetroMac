import AppKit

/// "Hide the notch": a notched display offers each scaled resolution twice, once reaching up
/// around the camera and once a notch's height shorter, starting below it with the strip beside
/// the notch left black. The shorter one makes the notch part of the bezel, so the menu bar or
/// the top of the desktop runs straight across, as on every computer the themes come from (the
/// idea is CopyCat's). Switched for this login session only; each display's own mode is kept and
/// put back when the theme goes off, RetroMac quits, or the next launch after a crash.
enum NotchHider {
    private static let savedKey = "notchHiderOriginalModes"

    /// The parts of a mode that tell two apart.
    struct Mode: Equatable {
        var width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, rate: Double
        init(width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, rate: Double) {
            (self.width, self.height, self.pixelWidth, self.pixelHeight, self.rate) = (width, height, pixelWidth, pixelHeight, rate)
        }
        init(_ m: CGDisplayMode) {
            self.init(width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight, rate: m.refreshRate)
        }
        var record: [Double] { [Double(width), Double(height), Double(pixelWidth), Double(pixelHeight), rate] }
        init?(record r: [Double]) {
            guard r.count == 5 else { return nil }
            self.init(width: Int(r[0]), height: Int(r[1]), pixelWidth: Int(r[2]), pixelHeight: Int(r[3]), rate: r[4])
        }
    }

    /// Whether the row is worth showing: a display with a notch, or one switched below it now.
    static var isAvailable: Bool {
        !saved.isEmpty || NSScreen.screens.contains { $0.safeAreaInsets.top > 0 }
    }

    /// Hidden while the setting is on, the system's way otherwise.
    static func sync() {
        AppSettings.shared.hideNotch ? hide() : restore()
    }

    /// Of `modes`, the one as wide as `current` at the same density and rate, shorter by about
    /// `notch` points. Nil when there is none: something merely sharing the width is no twin.
    static func below(_ current: Mode, notch: Double, in modes: [Mode]) -> Mode? {
        let wanted = Double(current.height) - notch
        return modes.filter {
            $0.width == current.width && $0.pixelWidth == current.pixelWidth && $0.height < current.height
                && abs($0.rate - current.rate) < 0.5 && abs(Double($0.height) - wanted) <= 16
        }.min { abs(Double($0.height) - wanted) < abs(Double($1.height) - wanted) }
    }

    static func hide() {
        var kept = saved
        for screen in NSScreen.screens where screen.safeAreaInsets.top > 0 {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let current = CGDisplayCopyDisplayMode(id.uint32Value) else { continue }
            let display = id.uint32Value, modes = allModes(display)
            guard let target = below(Mode(current), notch: Double(screen.safeAreaInsets.top), in: modes.map(Mode.init)),
                  let mode = modes.first(where: { Mode($0) == target }) else { continue }
            // A display switched before keeps its first record: that one is the user's mode.
            let key = String(display), fresh = kept[key] == nil
            if fresh { kept[key] = Mode(current).record; saved = kept }   // before the switch: a crash in between still knows
            if !configure(display, mode), fresh { kept[key] = nil; saved = kept }
        }
    }

    static func restore() {
        var kept = saved
        guard !kept.isEmpty else { return }
        for (key, record) in kept {
            // A display not attached any more needs nothing: the switch was for the session only.
            guard let display = CGDirectDisplayID(key), let want = Mode(record: record),
                  CGDisplayIsOnline(display) != 0 else { kept[key] = nil; continue }
            let mode = allModes(display).filter {
                let m = Mode($0)
                return m.width == want.width && m.height == want.height && m.pixelWidth == want.pixelWidth && m.pixelHeight == want.pixelHeight
            }.min { abs($0.refreshRate - want.rate) < abs($1.refreshRate - want.rate) }
            if let mode, configure(display, mode) { kept[key] = nil }
        }
        saved = kept
    }

    private static func allModes(_ display: CGDirectDisplayID) -> [CGDisplayMode] {
        // A Retina display lists its scaled modes only with this option.
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return ((CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []).filter { $0.isUsableForDesktopGUI() }
    }

    private static func configure(_ display: CGDirectDisplayID, _ mode: CGDisplayMode) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, display, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config); return false
        }
        return CGCompleteDisplayConfiguration(config, .forSession) == .success
    }

    private static var saved: [String: [Double]] {
        get { UserDefaults.standard.dictionary(forKey: savedKey) as? [String: [Double]] ?? [:] }
        set {
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: savedKey) }
            else { UserDefaults.standard.set(newValue, forKey: savedKey) }
            UserDefaults.standard.synchronize()
        }
    }
}
