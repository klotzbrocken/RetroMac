import AppKit

/// Windows' own tray pictures for the classic taskbars (Lastenheft 64a, W08 and W08a): the
/// speaker and its mute, the battery and the 2000 connection, 16 px from the original modules
/// (Resources/Widgets/Tray, see its README). XP, 4051, Vista and 7 keep their own art for now.
enum TrayArt {
    /// The Auswahl folder of the theme's Windows, or nil for a taskbar without these pictures.
    static func profile(_ themeID: String?) -> String? {
        switch themeID {
        case "com.retromac.microsoft.windows95": return "Win95"
        case "com.retromac.microsoft.windows-nt4-workstation": return "NT4"
        case "com.retromac.microsoft.windows98": return "Win98"
        case "com.retromac.microsoft.gaming-pc-1999": return "Win98SE"
        case "com.retromac.microsoft.windowsme": return "Me"
        case "com.retromac.microsoft.windows2000": return "Win2000"
        default: return nil
        }
    }
    static var current: String? { profile(ThemeManager.shared.activeTheme?.config.id) }

    /// W08: only 2000 showed a LAN connection in its tray; 95, NT 4.0, 98 and Me only a dial-up one,
    /// which a Mac does not have, so they show none rather than an invented one.
    static func showsNetwork(_ profile: String) -> Bool { profile == "Win2000" }

    static func speaker(_ profile: String, muted: Bool) -> NSImage? { image(profile, muted ? "sound-mute" : "sound-on") }
    static func network(_ profile: String, connected: Bool) -> NSImage? { image(profile, connected ? "lan-idle" : "lan-down") }

    /// The battery's whole picture by state (never a fill part alone).
    static func battery(_ profile: String, fraction: Double, charging: Bool) -> NSImage? {
        image(profile, batteryRole(profile, fraction: fraction, charging: charging))
    }

    /// 95 and NT 4.0 (systray.exe): 200 high, 201 lower, 202 critical, 150 plug and battery while it
    /// charges. 98 to 2000 (batmeter.dll 301): 0 high, 1 lower, 2 low, 8 charging.
    /// shortcut: a full battery on the charger shows as high, not as the plug alone (204 / 6), since
    /// BatteryModule reads no AC state; add it there when Maik wants the plug.
    static func batteryRole(_ profile: String, fraction: Double, charging: Bool) -> String {
        let old = profile == "Win95" || profile == "NT4"
        if charging { return old ? "power-150" : "power-08" }
        if fraction >= 0.5 { return old ? "power-200" : "power-00" }
        if fraction >= 0.15 { return old ? "power-201" : "power-01" }
        return old ? "power-202" : "power-02"
    }

    private static var cache: [String: NSImage] = [:]
    private static func image(_ profile: String, _ role: String) -> NSImage? {
        let key = profile + "/" + role
        if let img = cache[key] { return img }
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Tray/\(key).png"),
              let img = NSImage(contentsOf: url) else { return nil }
        img.size = NSSize(width: 16, height: 16)
        cache[key] = img
        return img
    }
}
