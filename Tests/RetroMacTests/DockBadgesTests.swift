import XCTest
@testable import RetroMac

/// Badges only where the theme's system had them: a count on a Windows 95 taskbar or a NeXT
/// dock would be invented history.
final class DockBadgesTests: XCTestCase {
    func testOnlyTheSystemsThatHadBadges() {
        XCTAssertEqual(DockBadges.style(forThemeID: "com.retromac.apple.aqua-cheetah"), .cheetah)
        XCTAssertEqual(DockBadges.style(forThemeID: "com.retromac.apple.tiger"), .tiger)
        XCTAssertEqual(DockBadges.style(forThemeID: "com.retromac.apple.mavericks"), .leopard)
        XCTAssertEqual(DockBadges.style(forThemeID: "com.retromac.apple.snow-leopard"), .leopard)
        XCTAssertEqual(DockBadges.style(forThemeID: "com.retromac.apple.mountain-lion"), .leopard)
        XCTAssertEqual(DockBadges.style(forThemeID: "com.retromac.microsoft.windows7"), .win7)
        for none in ["com.retromac.microsoft.windowsvista", "com.retromac.microsoft.windowsxp",
                     "com.retromac.microsoft.windows95", "com.retromac.microsoft.windows31",
                     "com.retromac.apple.macos9", "com.retromac.next.nextstep", "com.retromac.be.beos5",
                     "com.retromac.seasonal.halloween", "com.retromac.microsoft.windows311-de", ""] {
            XCTAssertNil(DockBadges.style(forThemeID: none), none)
        }
        XCTAssertNil(DockBadges.style(forThemeID: nil))
    }

    func testOnlyTheSystemsThatAskedForAttention() {
        for id in ["tiger", "snow-leopard", "mountain-lion", "mavericks"] {
            XCTAssertEqual(DockAttention.style(forThemeID: "com.retromac.apple." + id), .bounce, id)
        }
        for id in ["windows95", "windows-nt4-workstation"] {
            XCTAssertEqual(DockAttention.style(forThemeID: "com.retromac.microsoft." + id), .press, id)
        }
        for id in ["windows98", "windowsme", "windows2000"] {
            XCTAssertEqual(DockAttention.style(forThemeID: "com.retromac.microsoft." + id), .highlight(flashes: 3), id)
        }
        XCTAssertEqual(DockAttention.style(forThemeID: "com.retromac.microsoft.windowsxp"), .orange(flashes: 3))
        XCTAssertEqual(DockAttention.style(forThemeID: "com.retromac.microsoft.windows7"), .orange(flashes: 7))
        // 10.0 and what works like it: the bounce came with 10.1.
        for none in ["com.retromac.apple.aqua-cheetah", MacLuna.id, MacBeOS.id, "com.retromac.microsoft.windows31",
                     "com.retromac.apple.macos9", "com.retromac.next.nextstep", "com.retromac.be.beos5",
                     "com.retromac.seasonal.halloween", ""] {
            XCTAssertNil(DockAttention.style(forThemeID: none), none)
        }
        XCTAssertNil(DockAttention.style(forThemeID: nil))
    }

    func testFlashesThenStays() {
        func lit(_ s: DockAttention.Style, _ steps: [Int], wanted: Bool = true) -> [Bool] {
            steps.map { DockAttention.lit(s, elapsed: (Double($0) + 0.1) * DockAttention.half, wanted: wanted) }
        }
        XCTAssertEqual(lit(.orange(flashes: 3), [0, 1, 2, 3, 4, 5, 6, 7, 99], wanted: false),
                       [true, false, true, false, true, false, true, true, true], "stays lit, also once the request is withdrawn")
        XCTAssertEqual(lit(.press, [0, 1, 98, 99]), [true, false, true, false], "as long as the program asks")
        XCTAssertEqual(lit(.press, [0, 1], wanted: false), [false, false])
        XCTAssertEqual(lit(.bounce, [0, 1]), [false, false])
    }

    func testBadgeFromLaunchServices() {
        XCTAssertEqual(LaunchServicesInfo.label(in: ["label": "12"]), "12")
        XCTAssertNil(LaunchServicesInfo.label(in: ["label": ""]))
        XCTAssertNil(LaunchServicesInfo.label(in: nil))
        XCTAssertNil(LaunchServicesInfo.badge(pid: -1))
    }

    func testPillGrowsWithTheNumber() {
        let one = DockBadgeArt.macBadge("3", style: .leopard, height: 20).size.width
        let three = DockBadgeArt.macBadge("128", style: .leopard, height: 20).size.width
        XCTAssertGreaterThan(three, one)
    }
}
