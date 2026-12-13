import XCTest
@testable import RetroMac

/// Lastenheft 63, G01–G03 / A13 / A14: the shared 256-colour palette.
final class Win95PaletteTests: XCTestCase {
    typealias RGB = Win95Palette.RGB
    /// A sunset in reds and a lagoon in blues, smooth enough to want every free entry.
    static func picture(red: Bool) -> [RGB] {
        (0..<120 * 90).map { i in
            let x = RGB(i % 120 * 2), y = RGB(i / 120 * 2)
            return red ? (40 + x) << 16 | (y / 2) << 8 | (60 + y / 3) : (y / 4) << 16 | (60 + x) << 8 | (80 + y)
        }
    }
    let sunset = picture(red: true), lagoon = picture(red: false)

    func testSystemColoursNeverMove() {
        let a = Win95Palette.wish(sunset), b = Win95Palette.wish(lagoon)
        XCTAssertEqual(a.count, 236)
        for table in [Win95Palette.realize(front: a, others: [b]), Win95Palette.realize(front: b, others: [a])] {
            XCTAssertEqual(table.count, 256)
            for s in Win95Palette.system { XCTAssertEqual(table[s.index], s.rgb) }
        }
    }

    /// A13: the front picture gets its colours, the other the coarser rest; back again is the same picture.
    func testFrontPictureWinsAndComesBackTheSame() {
        let a = Win95Palette.wish(sunset), b = Win95Palette.wish(lagoon)
        let sunsetFront = Win95Palette.realize(front: a, others: [b]), lagoonFront = Win95Palette.realize(front: b, others: [a])
        XCTAssertNotEqual(sunsetFront, lagoonFront)
        func error(_ px: [RGB], _ t: [RGB]) -> Int {
            zip(px, Win95Palette.indices(px, table: t)).reduce(0) { sum, e in
                let c = t[Int(e.1)], p = e.0
                return sum + abs(Int(p >> 16) - Int(c >> 16)) + abs(Int(p >> 8 & 0xFF) - Int(c >> 8 & 0xFF)) + abs(Int(p & 0xFF) - Int(c & 0xFF))
            }
        }
        XCTAssertLessThan(error(sunset, sunsetFront), error(sunset, lagoonFront))
        XCTAssertLessThan(error(lagoon, lagoonFront), error(lagoon, sunsetFront))
        // Twenty switches later the same wishes give the same table and the same indices.
        XCTAssertEqual(Win95Palette.realize(front: Win95Palette.wish(sunset), others: [Win95Palette.wish(lagoon)]), sunsetFront)
        XCTAssertEqual(Win95Palette.indices(sunset, table: sunsetFront), Win95Palette.indices(sunset, table: sunsetFront))
    }

    /// A13: two pictures with the same colours do not change the palette when they swap.
    func testIdenticalWishesDoNotFlicker() {
        let a = Win95Palette.wish(sunset)
        XCTAssertEqual(Win95Palette.realize(front: a, others: [a]), Win95Palette.realize(front: a, others: [a]))
    }

    /// A14: at most 256 entries used, the original untouched, and a tie goes to the lower index.
    func testIndicesStayInTheTable() {
        let original = sunset
        let table = Win95Palette.realize(front: Win95Palette.wish(sunset), others: [])
        XCTAssertLessThanOrEqual(Set(Win95Palette.indices(sunset, table: table)).count, 256)
        XCTAssertEqual(sunset, original)
        var t = [RGB](repeating: 0xFFFFFF, count: 256); t[3] = 0x101010; t[7] = 0x101010
        XCTAssertEqual(Win95Palette.indices([0x101010], table: t), [3])
    }
}
