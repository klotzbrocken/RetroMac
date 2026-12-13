import AppKit

/// Windows' own tray pictures for the classic taskbars (Lastenheft 64a, W08 and W08a): the
/// speaker and its mute, the battery and the 2000 connection, 16 px from the original modules
/// (Resources/Widgets/Tray, see its README), and XP's, 4051's, Vista's and 7's from theirs.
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
        case "com.retromac.microsoft.windowsxp": return "XP"
        case "com.retromac.microsoft.longhorn4051": return "LH4051"
        case "com.retromac.microsoft.windowsvista": return "Vista"
        case "com.retromac.microsoft.windows7": return "Win7"
        default: return nil
        }
    }
    static var current: String? { profile(ThemeManager.shared.activeTheme?.config.id) }
    /// The Windows before XP, with the grey 3D menus.
    static func classic(_ profile: String) -> Bool { ["Win95", "NT4", "Win98", "Win98SE", "Me", "Win2000"].contains(profile) }

    /// W08: only 2000 showed a LAN connection in its tray; 95, NT 4.0, 98 and Me only a dial-up one,
    /// which a Mac does not have, so they show none rather than an invented one.
    static func showsNetwork(_ profile: String) -> Bool { !["Win95", "NT4", "Win98", "Win98SE", "Me"].contains(profile) }

    static func speaker(_ profile: String, level: Float?, muted: Bool) -> NSImage? {
        image(profile, speakerRole(profile, level: level, muted: muted))
    }
    static func network(_ profile: String, _ s: MenuHardwareStatus) -> NSImage? {
        image(profile, networkRole(profile, connected: s.route != nil, wifi: s.usesWiFi, wifiOn: s.wifiPowered == true,
                                   strength: s.wifiSignal < 0 ? s.wifiStrength : nil))
    }
    /// The overflow button, closed and at rest (XP by its Luna colour, Vista, 7); nil keeps the drawn one.
    static func more(_ profile: String) -> NSImage? {
        switch profile {
        case "XP":
            let luna = WindowsAppearance.active?.luna
            return image(profile, "more-\(luna == .olive ? "homestead" : luna == .silver ? "metallic" : "blue")-closed-normal")
        case "Vista", "Win7": return image(profile, "more-closed-normal")
        default: return nil
        }
    }

    /// Up to XP two pictures; Vista and 7 by level (sndvolsso 120 mute, 121 zero without the red
    /// sign, 122-124 low to high, 125 no device).
    static func speakerRole(_ profile: String, level: Float?, muted: Bool) -> String {
        guard profile == "Vista" || profile == "Win7" else { return muted ? "sound-mute" : "sound-on" }
        guard let level else { return "sound-error" }
        if muted { return "sound-mute" }
        if level <= 0 { return "sound-zero" }
        return level < 0.34 ? "sound-low" : level < 0.67 ? "sound-mid" : "sound-high"
    }

    /// N1 to N4: XP's LAN or wireless monitor, Vista's monitors with the globe, 7's LAN screen or
    /// bars. Without a known signal 7 shows its LAN screen rather than claim bars (W-A13).
    static func networkRole(_ profile: String, connected: Bool, wifi: Bool, wifiOn: Bool, strength: Double?) -> String {
        switch profile {
        case "XP": return connected ? (wifi ? "wifi-idle" : "lan-idle") : (wifiOn ? "wifi-down" : "lan-down")
        case "Vista": return connected ? "internet-0" : "lan-down"
        case "Win7":
            guard connected else { return wifiOn ? "wifi-down" : "lan-down" }
            guard wifi, let strength else { return "lan-up" }
            return "wifi-\(min(5, max(1, Int((strength * 5).rounded()))))"
        default: return connected ? "lan-idle" : "lan-down"
        }
    }

    /// The battery's whole picture by state (never a fill part alone).
    static func battery(_ profile: String, fraction: Double, charging: Bool) -> NSImage? {
        image(profile, batteryRole(profile, fraction: fraction, charging: charging))
    }

    /// 95 and NT 4.0 (systray.exe): 200 high, 201 lower, 202 critical, 150 plug and battery while it
    /// charges. 98 to 2000 (batmeter.dll 301): 0 high, 1 lower, 2 low, 8 charging.
    /// shortcut: a full battery on the charger shows as high, not as the plug alone (204 / 6), since
    /// BatteryModule reads no AC state; add it there when Maik wants the plug.
    static func batteryRole(_ profile: String, fraction: Double, charging: Bool) -> String {
        // Vista and 7 (batmeter 303, whole pictures only): Vista 0-9 and 19-28 with the plug, 7 0-8 and 33-42.
        if profile == "Vista" || profile == "Win7" {
            let f = max(0, min(1, fraction))
            let n = charging ? (profile == "Vista" ? 19 : 33) + Int((f * 9).rounded())
                             : Int((f * (profile == "Vista" ? 9 : 8)).rounded())
            return String(format: "power-%02d", n)
        }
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
        if let rep = img.representations.first { img.size = NSSize(width: rep.pixelsWide, height: rep.pixelsHigh) }
        cache[key] = img
        return img
    }
}
