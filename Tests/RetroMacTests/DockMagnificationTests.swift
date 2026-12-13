import XCTest
@testable import RetroMac

/// Sweeps the pointer across the magnified dock in 2 pt steps (after CopyCat's own test): the
/// icons never overlap, never jump, and stay inside the padding.
final class DockMagnificationTests: XCTestCase {
    func testSweepNeverOverlapsJumpsOrLeaves() {
        for count in [1, 2, 5, 12, 30] {
            for base in [CGFloat(32), 48, 64] {
                let spacing: CGFloat = 4, padding: CGFloat = 8, maxScale: CGFloat = 2
                let gaps = (0..<count).map { $0 == count - 2 ? CGFloat(12) : 0 }   // a group gap before the last
                var restX: [CGFloat] = []
                var x = padding + 100
                for i in 0..<count { x += gaps[i]; restX.append(x + base / 2); x += base + spacing }
                let width = x + 100 + padding + base * 2   // room for the grown row
                var last: [CGFloat]?
                for p in stride(from: CGFloat(0), through: width, by: 2) {
                    let row = DockView.magnifiedRow(restX: restX, gaps: gaps, pointX: p, baseSize: base, spacing: spacing,
                                                    maxScale: maxScale, phase: 1, padding: padding, width: width)
                    for i in 0..<count - 1 {
                        XCTAssertGreaterThanOrEqual(row.starts[i + 1], row.starts[i] + base * row.scales[i] + spacing - 0.001,
                                                    "overlap: \(count) icons of \(base) at \(p)")
                    }
                    XCTAssertGreaterThanOrEqual(row.starts[0], padding - 0.001)
                    XCTAssertLessThanOrEqual(row.starts[count - 1] + base * row.scales[count - 1], width - padding + 0.001)
                    if let last {
                        let jump = zip(last, row.starts).map { abs($0 - $1) }.max() ?? 0
                        XCTAssertLessThan(jump, base / 4, "jump: \(count) icons of \(base) at \(p)")
                    }
                    last = row.starts
                }
            }
        }
    }
}
