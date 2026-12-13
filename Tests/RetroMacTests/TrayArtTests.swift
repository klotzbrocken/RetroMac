import XCTest
@testable import RetroMac

/// Lastenheft 64a W08 and W08a: which Windows gets which of its own tray pictures.
final class TrayArtTests: XCTestCase {
    func testProfilesAndNetwork() {
        XCTAssertEqual(TrayArt.profile("com.retromac.microsoft.gaming-pc-1999"), "Win98SE")
        XCTAssertNil(TrayArt.profile("com.retromac.microsoft.windowsxp"))   // keeps its own art for now
        for p in ["Win95", "NT4", "Win98", "Win98SE", "Me"] { XCTAssertFalse(TrayArt.showsNetwork(p), p) }
        XCTAssertTrue(TrayArt.showsNetwork("Win2000"))
    }

    func testBatteryRoles() {
        XCTAssertEqual(TrayArt.batteryRole("Win95", fraction: 0.9, charging: false), "power-200")
        XCTAssertEqual(TrayArt.batteryRole("NT4", fraction: 0.1, charging: false), "power-202")
        XCTAssertEqual(TrayArt.batteryRole("Win95", fraction: 0.1, charging: true), "power-150")
        XCTAssertEqual(TrayArt.batteryRole("Me", fraction: 0.3, charging: false), "power-01")
        XCTAssertEqual(TrayArt.batteryRole("Win2000", fraction: 0.5, charging: true), "power-08")
    }

    /// Every picture a role can ask for is in the bundle's folder.
    func testEveryRoleHasItsPicture() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Widgets/Tray").standardized
        for p in ["Win95", "NT4", "Win98", "Win98SE", "Me", "Win2000"] {
            var roles = ["sound-on", "sound-mute"]
            for (f, c) in [(0.9, false), (0.3, false), (0.05, false), (0.5, true)] { roles.append(TrayArt.batteryRole(p, fraction: f, charging: c)) }
            if TrayArt.showsNetwork(p) { roles += ["lan-idle", "lan-down"] }
            for r in roles {
                XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("\(p)/\(r).png").path), "\(p)/\(r)")
            }
        }
    }
}
