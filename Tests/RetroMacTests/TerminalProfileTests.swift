import XCTest
@testable import RetroMac

final class TerminalProfileTests: XCTestCase {
    func testOneOfOurProfilesIsNeverTheUsersOwn() {
        XCTAssertEqual(TerminalThemer.original("Homebrew"), "Homebrew")
        XCTAssertEqual(TerminalThemer.original("RetroMac BeOS"), "")   // Terminal's own default
        XCTAssertEqual(TerminalThemer.original(nil), "")
    }
}
