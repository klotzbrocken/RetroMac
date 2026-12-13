import XCTest
@testable import RetroMac

/// Lastenheft 64a W08 and W08a: which Windows gets which of its own tray pictures.
final class TrayArtTests: XCTestCase {
    func testProfilesAndNetwork() {
        XCTAssertEqual(TrayArt.profile("com.retromac.microsoft.gaming-pc-1999"), "Win98SE")
        XCTAssertEqual(TrayArt.profile("com.retromac.microsoft.windowsvista"), "Vista")
        XCTAssertNil(TrayArt.profile("com.retromac.microsoft.windows31"))   // no tray at all
        for p in ["Win95", "NT4", "Win98", "Win98SE", "Me"] { XCTAssertFalse(TrayArt.showsNetwork(p), p) }
        for p in ["Win2000", "XP", "LH4051", "Vista", "Win7"] { XCTAssertTrue(TrayArt.showsNetwork(p), p) }
    }

    func testSpeakerAndNetworkRoles() {
        XCTAssertEqual(TrayArt.speakerRole("XP", level: 0, muted: false), "sound-on")   // XP has two pictures only
        XCTAssertEqual(TrayArt.speakerRole("Win7", level: 0, muted: false), "sound-zero")   // no red sign at zero
        XCTAssertEqual(TrayArt.speakerRole("Win7", level: 0.5, muted: true), "sound-mute")
        XCTAssertEqual(TrayArt.speakerRole("Vista", level: 0.9, muted: false), "sound-high")
        XCTAssertEqual(TrayArt.speakerRole("Vista", level: nil, muted: false), "sound-error")
        XCTAssertEqual(TrayArt.networkRole("Win7", connected: true, wifi: true, wifiOn: true, strength: nil), "lan-up")   // no bars claimed
        XCTAssertEqual(TrayArt.networkRole("Win7", connected: true, wifi: true, wifiOn: true, strength: 0.25), "wifi-1")
        XCTAssertEqual(TrayArt.networkRole("Win7", connected: false, wifi: false, wifiOn: true, strength: nil), "wifi-down")
        XCTAssertEqual(TrayArt.networkRole("XP", connected: true, wifi: true, wifiOn: true, strength: 0.8), "wifi-idle")
        XCTAssertEqual(TrayArt.networkRole("Vista", connected: false, wifi: false, wifiOn: false, strength: nil), "lan-down")
    }

    func testBatteryRoles() {
        XCTAssertEqual(TrayArt.batteryRole("Win95", fraction: 0.9, charging: false), "power-200")
        XCTAssertEqual(TrayArt.batteryRole("NT4", fraction: 0.1, charging: false), "power-202")
        XCTAssertEqual(TrayArt.batteryRole("Win95", fraction: 0.1, charging: true), "power-150")
        XCTAssertEqual(TrayArt.batteryRole("Me", fraction: 0.3, charging: false), "power-01")
        XCTAssertEqual(TrayArt.batteryRole("Win2000", fraction: 0.5, charging: true), "power-08")
        XCTAssertEqual(TrayArt.batteryRole("Vista", fraction: 1, charging: true), "power-28")
        XCTAssertEqual(TrayArt.batteryRole("Win7", fraction: 1, charging: false), "power-08")
        XCTAssertEqual(TrayArt.batteryRole("Win7", fraction: 0, charging: true), "power-33")
    }

    /// Every picture a role can ask for is in the bundle's folder.
    func testEveryRoleHasItsPicture() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Widgets/Tray").standardized
        for p in ["Win95", "NT4", "Win98", "Win98SE", "Me", "Win2000", "XP", "LH4051", "Vista", "Win7"] {
            var roles: [String] = []
            for (l, m) in [(Float(0.5), false), (0, false), (0.1, false), (0.6, false), (0.5, true)] { roles.append(TrayArt.speakerRole(p, level: l, muted: m)) }
            if p == "Vista" || p == "Win7" { roles.append(TrayArt.speakerRole(p, level: nil, muted: false)); roles.append("more-closed-normal") }
            if p != "LH4051" {   // 4051 has no battery pictures of its own
                for f in stride(from: 0.0, through: 1.0, by: 0.05) {
                    for c in [false, true] { roles.append(TrayArt.batteryRole(p, fraction: f, charging: c)) }
                }
            }
            if TrayArt.showsNetwork(p) {
                for (c, w, on, st) in [(true, false, false, nil), (false, false, false, nil), (true, true, true, 0.2), (true, true, true, 1.0),
                                       (false, false, true, nil), (true, true, true, nil)] as [(Bool, Bool, Bool, Double?)] {
                    roles.append(TrayArt.networkRole(p, connected: c, wifi: w, wifiOn: on, strength: st))
                }
            }
            if p == "XP" { roles += ["more-blue-closed-normal", "more-homestead-closed-normal", "more-metallic-closed-normal"] }
            for r in roles {
                XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("\(p)/\(r).png").path), "\(p)/\(r)")
            }
        }
    }
}
