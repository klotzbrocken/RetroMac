import XCTest
@testable import RetroMac

/// Snow Leopard's Dock menu against 512 Pixels' 10.6 Dock Exposé shot: "Hide" alone makes a box
/// 79 × 33 pixels, its text inking 25 pixels wide, 27 in from either outer edge.
final class DockMenuLookTests: XCTestCase {
    func testHideBoxHasTheShotsSize() throws {
        let rep = try XCTUnwrap(PlatinumMenuController.shared.snapshot([.action("Hide") {}], look: .dock))
        let scale = rep.pixelsWide / Int(rep.size.width)
        XCTAssertEqual(rep.size.width, 79)
        XCTAssertEqual(rep.size.height, 33)
        var ink: [Int] = []
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.6 && x > 3 * scale && x < rep.pixelsWide - 3 * scale && y > 3 * scale && y < rep.pixelsHigh - 3 * scale { ink.append(x) } }
        let left = Double(try XCTUnwrap(ink.min())) / Double(scale), right = Double(try XCTUnwrap(ink.max()) + 1) / Double(scale)
        XCTAssertEqual(right - left, 25, accuracy: 1.5)
        XCTAssertEqual(left, 27, accuracy: 1.5)
    }

    /// Option's alternate takes its plain row's place, and only then.
    func testAlternateReplacesItsRowOnlyWithOption() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit", action: nil, keyEquivalent: "")
        let force = menu.addItem(withTitle: "Force Quit", action: nil, keyEquivalent: "")
        force.keyEquivalentModifierMask = .option; force.isAlternate = true
        XCTAssertEqual(PlatinumMenuItem.rows(of: menu, option: false).map(\.title), ["Quit"])
        XCTAssertEqual(PlatinumMenuItem.rows(of: menu, option: true).map(\.title), ["Force Quit"])
    }
}
