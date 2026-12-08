import XCTest
@testable import RetroMac

/// Audit 46: a bundled game counts as available only where its code can run.
final class MachOCompatTests: XCTestCase {
    private func header(cpu: UInt32, minos: UInt32) -> Data {
        var words: [UInt32] = [0xFEED_FACF, cpu, 0, 2, 1, 24, 0, 0]   // mach_header_64, one command
        words += [0x32, 24, 1, minos, minos, 0]                         // LC_BUILD_VERSION
        return words.withUnsafeBufferPointer { Data(buffer: $0) }       // little-endian, as on disk
    }

    func testTheRunningCPUAndAnOlderMinimumRun() {
        XCTAssertNil(MachOCompat.thinProblem(header(cpu: MachOCompat.cpuARM64, minos: 0x0E_0000), cpu: MachOCompat.cpuARM64, os: 0x1B_0300))
    }

    func testANewerMinimumOrAnotherCPUDoesNot() {
        XCTAssertEqual(MachOCompat.thinProblem(header(cpu: MachOCompat.cpuARM64, minos: 0x1B_0200), cpu: MachOCompat.cpuARM64, os: 0x0E_0000),
                       "needs macOS 27.2")
        XCTAssertNotNil(MachOCompat.thinProblem(header(cpu: MachOCompat.cpuARM64, minos: 0x0E_0000), cpu: MachOCompat.cpuX86_64, os: 0x1B_0300))
    }

    func testThisTestBinaryRunsHere() throws {
        let exe = try XCTUnwrap(Bundle(for: Self.self).executableURL)
        XCTAssertNil(MachOCompat.problem(exe))
    }
}
