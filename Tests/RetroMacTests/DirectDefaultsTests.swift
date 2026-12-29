import XCTest
@testable import RetroMac

/// `DirectDefaults` against the real `/usr/bin/defaults`, in a domain of the tests' own.
final class DirectDefaultsTests: XCTestCase {
    private let domain = "com.retromac.tests.directdefaults"
    override func setUp() { tool(["delete", domain]) }
    override func tearDown() { tool(["delete", domain]) }

    @discardableResult private func tool(_ args: [String]) -> String? {
        if case .success(let s) = SystemBridge.shared.runProcess("/usr/bin/defaults", args) { return s }
        return nil
    }
    private func direct(_ args: [String]) -> String? {
        if case .success(let s)? = DirectDefaults.run(args) { return s }
        return nil
    }

    func testWhatIsWrittenHereTheToolReads() {
        for (flag, v, printed) in [("-bool", "true", "1"), ("-bool", "false", "0"), ("-int", "3", "3"), ("-int", "-1", "-1"),
                                   ("-float", "0.5", "0.5"), ("-float", "0", "0"), ("-string", "WhenScrolling", "WhenScrolling")] {
            XCTAssertNotNil(direct(["write", domain, "k", flag, v]))
            XCTAssertEqual(tool(["read", domain, "k"]), printed, "\(flag) \(v)")
            XCTAssertEqual(direct(["read", domain, "k"]), printed, "\(flag) \(v)")
        }
    }

    func testTheSameTypeIsStored() {
        for (flag, v) in [("-bool", "true"), ("-int", "3"), ("-float", "0.5"), ("-string", "x")] {
            _ = direct(["write", domain, "k", flag, v])
            let mine = tool(["read-type", domain, "k"])
            tool(["write", domain, "k", flag, v])
            XCTAssertNotNil(mine)
            XCTAssertEqual(mine, tool(["read-type", domain, "k"]), flag)
        }
    }

    func testWhatTheToolWritesIsReadHere() {
        tool(["write", domain, "k", "-int", "7"])
        XCTAssertEqual(direct(["read", domain, "k"]), "7")
        tool(["write", domain, "k", "-float", "0.15"])
        XCTAssertEqual(direct(["read", domain, "k"]), tool(["read", domain, "k"]))
        tool(["delete", domain, "k"])
        XCTAssertNil(direct(["read", domain, "k"]))
    }

    func testAMissingKeyFailsAndADeleteWorksOnce() {
        guard case .failure? = DirectDefaults.run(["read", domain, "none"]) else { return XCTFail("read") }
        guard case .failure? = DirectDefaults.run(["delete", domain, "none"]) else { return XCTFail("delete") }
        _ = direct(["write", domain, "k", "-int", "1"])
        XCTAssertNotNil(direct(["delete", domain, "k"]))
        XCTAssertNil(tool(["read", domain, "k"]))
    }

    func testTheRestIsLeftToTheTool() {
        XCTAssertNil(DirectDefaults.run(["read", "com.apple.universalaccess", "reduceTransparency"]))
        XCTAssertNil(DirectDefaults.run(["read", domain]))
        XCTAssertNil(DirectDefaults.run(["write", domain, "k", "Dark"]))
        XCTAssertNil(DirectDefaults.run(["write", domain, "k", "-bool", "1"]))   // the tool refuses it too
        XCTAssertNil(DirectDefaults.run(["write", domain, "k", "-int", "x"]))
        tool(["write", domain, "k", "-array", "a", "b"])
        XCTAssertNil(DirectDefaults.run(["read", domain, "k"]))
    }
}
