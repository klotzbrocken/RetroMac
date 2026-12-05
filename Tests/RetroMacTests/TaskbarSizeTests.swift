import XCTest
@testable import RetroMac

/// Audit 30: the classic Windows taskbar's three sizes and how stored scales map onto them.
final class TaskbarSizeTests: XCTestCase {
    typealias Size = AppSettings.TaskbarSize

    func testStepsAreTheLastenheftHeights() {
        XCTAssertEqual(Size.allCases.map { 28 * $0.rawValue }, [28, 35, 42])
    }

    func testStoredScalesMapToTheirStep() {
        XCTAssertEqual(Size.step(for: 1.0), .original)
        XCTAssertEqual(Size.step(for: 1.25), .standard)
        XCTAssertEqual(Size.step(for: 1.5), .large)
    }

    func testAThemeOpensAtAStoredStepElseStandard() {
        XCTAssertNil(Size.step(for: 1.2))
        XCTAssertEqual(Size.initial(stored: nil), 1.25)
        XCTAssertEqual(Size.initial(stored: 1.2), 1.25)   // an old size of its own, e.g. from the icon slider
        XCTAssertEqual(Size.initial(stored: 1.5), 1.5)
        XCTAssertEqual(Size.initial(stored: 1.0), 1.0)
    }
}
