import XCTest
@testable import RetroMac

/// Lastenheft 64a W02: the Alt+Tab panel's size off the two XP references, and the order.
final class CoolSwitchTests: XCTestCase {
    func testReferenceSizes() {
        let classic = CoolSwitchLayout(look: .classic, count: 21)
        XCTAssertEqual(classic.size, NSSize(width: 330, height: 193))
        XCTAssertEqual(classic.cell(1, firstRow: 0)?.minX, 58)   // the frame measured at x 58, y 19
        XCTAssertEqual(classic.cell(1, firstRow: 0)?.minY, 19)
        XCTAssertEqual(classic.titleBox.minY, 158)
        let luna = CoolSwitchLayout(look: .luna, count: 12)
        XCTAssertEqual(luna.columns, 6)
        XCTAssertEqual(luna.size, NSSize(width: 322, height: 160))
        XCTAssertEqual(luna.cell(7, firstRow: 0)?.minX, 78)   // second column, second row: the frame at x 79
    }

    func testScrollsByRows() {
        let l = CoolSwitchLayout(look: .classic, count: 30)
        XCTAssertEqual(l.rows, 3); XCTAssertEqual(l.columns, 7)
        XCTAssertEqual(l.firstRow(for: 21, current: 0), 1)   // the fourth row comes in, the selection stays visible
        XCTAssertNotNil(l.cell(21, firstRow: 1)); XCTAssertNil(l.cell(0, firstRow: 1))
        XCTAssertEqual(l.firstRow(for: 0, current: 2), 0)
    }

    /// Vista's Flip with five targets (Vista-17-596): 736 × 168, the third selected at x 297, 142 wide.
    func testFlipReference() {
        let l = FlipLayout(count: 5, screenWidth: 1440)
        XCTAssertEqual(l.size, NSSize(width: 736, height: 168))
        XCTAssertEqual(l.selection(2).minX, 297)
        XCTAssertEqual(l.selection(2).width, 142)
        let many = FlipLayout(count: 12, screenWidth: 1024)
        XCTAssertEqual(many.columns, 6); XCTAssertEqual(many.rows, 2)
        XCTAssertLessThanOrEqual(many.size.width, 1024)
    }

    /// Flip 3D (Vista-17-589): the front window lower right, the others up and to the left and
    /// further back, the last one still on screen with many windows; sizes keep their ratio.
    func testFlip3DStack() {
        let screen = NSSize(width: 1440, height: 900)
        let l = Flip3DLayout(screen: screen, count: 20)
        let a = l.seen(depth: 0), b = l.seen(depth: 1), z = l.seen(depth: 19)
        XCTAssertGreaterThan(a.x, b.x); XCTAssertLessThan(a.y, b.y); XCTAssertGreaterThan(a.z, b.z)
        XCTAssertGreaterThan(z.x, 0); XCTAssertLessThan(z.y, screen.height)
        XCTAssertEqual(a.x, l.place(depth: 0).x)   // the front one sits where it is seen
        // Behind, the point before perspective lands where it is seen once the stage's m34 applies.
        let p = l.place(depth: 19), w = 1 - p.z / (screen.width * Flip3DLayout.eye)
        XCTAssertEqual(screen.width / 2 + (p.x - screen.width / 2) / w, z.x, accuracy: 0.01)
        // A click: the front card's left middle is on it, a point left of its left edge is not.
        let card = NSSize(width: 400, height: 300), q = l.outline(depth: 0, size: card)
        XCTAssertTrue(Flip3DLayout.contains(q, CGPoint(x: a.x + 5, y: a.y)))
        XCTAssertFalse(Flip3DLayout.contains(q, CGPoint(x: a.x - 5, y: a.y)))
        XCTAssertEqual(q[0].x, a.x, accuracy: 0.01)   // the left edge is not turned away
        XCTAssertLessThan(q[1].x - q[0].x, card.width)   // the right edge is foreshortened
        let s = Flip3DLayout.scale(for: [NSSize(width: 2000, height: 1000), NSSize(width: 500, height: 400)], screen: screen)
        XCTAssertEqual(s, 0.36, accuracy: 0.001)
    }

    func testOrderFrontToBackThenMinimized() {
        func e(_ wid: CGWindowID, _ min: Bool = false) -> MinimizedWindowTracker.Entry {
            var x = MinimizedWindowTracker.Entry(pid: 1, bundleID: "b", title: "\(wid)", window: AXUIElementCreateApplication(1))
            x.isMinimized = min; x.wid = wid
            return x
        }
        let o = CoolSwitch.ordered([e(1, true), e(2), e(3), e(4)], zOrder: [3, 2])
        XCTAssertEqual(o.map(\.title), ["3", "2", "4", "1"])
    }
}
