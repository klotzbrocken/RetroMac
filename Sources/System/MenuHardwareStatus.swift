import AppKit
import CoreWLAN
import SystemConfiguration

/// Shared by the AppKit menu bar and taskbar on the main thread. A draw, hit test
/// and accessibility query often happen together; read hardware only once.
struct MenuHardwareStatus {
    let wifiPowered: Bool?
    let wifiSignal: Int
    let route: String?
    let wifiInterface: String?
    let battery: Double?
    let charging: Bool
    let volume: Float?
    let muted: Bool

    private static let store = SCDynamicStoreCreate(nil, "RetroMac status menus" as CFString, nil, nil)
    private static var sample: MenuHardwareStatus?
    private static var lastRead: TimeInterval = 0

    static func invalidate() { sample = nil }

    static var current: Self {
        let now = ProcessInfo.processInfo.systemUptime
        if let sample, now - lastRead < 3 { return sample }
        let card = CWWiFiClient.shared().interface()
        let power = BatteryModule.read()
        let primary = ["IPv4", "IPv6"].compactMap { family -> String? in
            guard let store, let state = SCDynamicStoreCopyValue(store, "State:/Network/Global/\(family)" as CFString) as? [String: Any] else { return nil }
            return state["PrimaryInterface"] as? String
        }.first
        let result = Self(wifiPowered: card?.powerOn(), wifiSignal: card?.rssiValue() ?? 0,
                          route: primary, wifiInterface: card?.interfaceName,
                          battery: power.0, charging: power.1, volume: SystemVolume.level, muted: SystemVolume.isMuted)
        sample = result
        lastRead = now
        return result
    }

    var wifiConnected: Bool { wifiPowered == true && (wifiSignal < 0 || (route != nil && route == wifiInterface)) }
    /// Relative RSSI for a status glyph, not a bandwidth estimate. A privacy-
    /// restricted radio can still be the active route without publishing RSSI.
    var wifiStrength: Double {
        guard wifiConnected else { return 0 }
        guard wifiSignal < 0 else { return 1 }
        return max(0.25, min(1, Double(wifiSignal + 100) / 55))
    }

    var wifiLabel: String { wifiPowered != true ? "Off" : (wifiConnected ? "Connected" : "Not connected") }
    var usesWiFi: Bool { wifiConnected && route != nil && route == wifiInterface }

    /// The small monitor with radio waves used by the XP-era wireless tray.
    var wirelessTrayImage: NSImage {
        var rows = [
            "..........bb....", "...........wb...", ".........b..wb..", "..........b..wb.",
            ".#########..b.b.", ".#wwwwwww#...b.b", ".#bbbbbbb#......", ".#bbbbbbb#......",
            ".#bbbbbbb#......", ".#bbbbbbb#......", ".#lllllll#......", ".#########......",
            "....#gg#........", "..########......", "................", "................"
        ]
        if wifiStrength < 0.6 {
            for y in 0..<6 { rows[y] = String(rows[y].enumerated().map { x, pixel in x >= 12 && pixel != "." ? "g" : pixel }) }
        }
        return StripArt.image(rows)
    }

    var networkLabel: String {
        guard let route else { return "Network — not connected" }
        return route == wifiInterface ? "Network — Wi-Fi" : "Network — \(route)"
    }
    var batteryLabel: String {
        guard let battery else { return "No internal battery" }
        return "Battery — \(Int((battery * 100).rounded()))%" + (charging ? " (charging)" : "")
    }
    var batteryGlyph: String {
        if charging { return "battery.100.bolt" }
        let step = Int(((battery ?? 0) * 4).rounded()) * 25
        return "battery.\(min(100, max(0, step)))"
    }
    var speakerGlyph: String {
        guard !muted, let volume, volume > 0 else { return "speaker.slash.fill" }
        return "speaker.wave.\(max(1, min(3, Int(ceil(volume * 3))))).fill"
    }
}

extension MenuHardwareStatus {
    /// Horizontal outline and charge fill of the OS X battery extra. Retain the
    /// real level even when the lightning bolt is visible.
    func aquaBattery(ink: NSColor) -> NSImage {
        let fraction = max(0, min(1, battery ?? 0))
        return NSImage(size: NSSize(width: 23, height: 12), flipped: false) { _ in
            ink.setStroke()
            let outline = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 1.5, width: 20, height: 9), xRadius: 1.4, yRadius: 1.4)
            outline.lineWidth = 1
            outline.stroke()
            ink.setFill()
            NSRect(x: 21, y: 4, width: 1.5, height: 4).fill()
            NSRect(x: 2, y: 3, width: (17 * fraction).rounded(), height: 6).fill()
            if charging {
                let bolt = NSBezierPath()
                bolt.move(to: NSPoint(x: 12, y: 11))
                for point in [NSPoint(x: 7, y: 5), NSPoint(x: 10, y: 5), NSPoint(x: 8, y: 1),
                              NSPoint(x: 14, y: 7), NSPoint(x: 11, y: 7)] { bolt.line(to: point) }
                bolt.close()
                NSColor.white.setStroke()
                bolt.lineWidth = 1.5
                bolt.stroke()
                ink.setFill()
                bolt.fill()
            }
            return true
        }
    }
}
