import XCTest
@testable import RetroMac

/// Audit 24, P1.2–P1.5: nothing already there is lost on the way to its replacement.
final class SafeReplaceTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("safe-replace-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }

    private func write(_ s: String, _ name: String) throws -> URL {
        let u = dir.appendingPathComponent(name); try Data(s.utf8).write(to: u); return u
    }

    func testReplaceSafelySwapsAndKeepsTheOldOnFailure() throws {
        let target = try write("old", "export.zip"), source = try write("new", "src.zip")
        try FileManager.default.replaceSafely(target, with: source)
        XCTAssertEqual(try String(contentsOf: target), "new")

        try Data("old".utf8).write(to: target)
        let missing = dir.appendingPathComponent("gone.zip")
        XCTAssertThrowsError(try FileManager.default.replaceSafely(target, with: missing))
        XCTAssertEqual(try String(contentsOf: target), "old", "a failed copy leaves the old bytes")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".tmp-") }, [])
    }

    func testShaderSelfImportKeepsTheFile() throws {
        let presets = dir.appendingPathComponent("presets")
        try FileManager.default.createDirectory(at: presets, withIntermediateDirectories: true)
        let installed = presets.appendingPathComponent("mine.metal")
        try Data("kernel".utf8).write(to: installed)
        try CustomShaders.install([installed], into: presets)
        XCTAssertEqual(try String(contentsOf: installed), "kernel")

        let newer = try write("kernel v2", "mine.metal")
        try CustomShaders.install([newer], into: presets)
        XCTAssertEqual(try String(contentsOf: installed), "kernel v2")
        XCTAssertThrowsError(try CustomShaders.install([dir.appendingPathComponent("absent.metal")], into: presets))
        XCTAssertEqual(try String(contentsOf: installed), "kernel v2")
    }

    func testPDFServicesTouchesOnlyItsOwnLink() throws {
        let saved = DotMatrix.servicesFolder
        defer { DotMatrix.servicesFolder = saved }
        DotMatrix.servicesFolder = dir.appendingPathComponent("PDF Services")
        let fm = FileManager.default

        // Ours: a link to a RetroMac app (one since deleted counts too).
        try DotMatrix.setInPrintDialog(true, app: dir.appendingPathComponent("RetroMac.app"))
        XCTAssertTrue(DotMatrix.isInPrintDialog)
        try DotMatrix.setInPrintDialog(false)
        XCTAssertFalse(fm.fileExists(atPath: DotMatrix.serviceLink.path))

        // Somebody's link and somebody's folder under the name stay.
        try fm.createSymbolicLink(at: DotMatrix.serviceLink, withDestinationURL: dir.appendingPathComponent("Other.app"))
        XCTAssertFalse(DotMatrix.isInPrintDialog)
        XCTAssertThrowsError(try DotMatrix.setInPrintDialog(false))
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: DotMatrix.serviceLink.path))
        try fm.removeItem(at: DotMatrix.serviceLink)

        try fm.createDirectory(at: DotMatrix.serviceLink, withIntermediateDirectories: true)
        XCTAssertThrowsError(try DotMatrix.setInPrintDialog(true))
        var isDir: ObjCBool = false
        XCTAssertTrue(fm.fileExists(atPath: DotMatrix.serviceLink.path, isDirectory: &isDir) && isDir.boolValue)
    }

    /// Audit 68 P3-01: an app whose ID only starts like RetroMac's is somebody's own.
    func testPDFServicesLinkToAPrefixNeighbourIsNotOurs() throws {
        let saved = DotMatrix.servicesFolder
        defer { DotMatrix.servicesFolder = saved }
        DotMatrix.servicesFolder = dir.appendingPathComponent("PDF Services")
        let fm = FileManager.default
        func app(_ name: String, id: String) throws -> URL {
            let u = dir.appendingPathComponent(name)
            try fm.createDirectory(at: u.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            try (["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"] as NSDictionary)
                .write(to: u.appendingPathComponent("Contents/Info.plist"))
            return u
        }
        try fm.createDirectory(at: DotMatrix.servicesFolder, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: DotMatrix.serviceLink, withDestinationURL: try app("Neighbour.app", id: "com.retromac.appx.pdf"))
        XCTAssertFalse(DotMatrix.isInPrintDialog)
        XCTAssertThrowsError(try DotMatrix.setInPrintDialog(false))
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: DotMatrix.serviceLink.path))
        try fm.removeItem(at: DotMatrix.serviceLink)

        try fm.createSymbolicLink(at: DotMatrix.serviceLink, withDestinationURL: try app("RetroMac Dev.app", id: "com.retromac.app.dev"))
        XCTAssertTrue(DotMatrix.isInPrintDialog)
    }

    func testMigrationKeepsTheOldCopyUntilTheKeychainHasIt() {
        XCTAssertFalse(LicenseManager.migrate(legacy: "KEY", read: { .missing }, save: { _ in false }), "refused: keep it")
        var stored: String?
        XCTAssertTrue(LicenseManager.migrate(legacy: "KEY", read: { stored.map { .value($0) } ?? .missing }, save: { stored = $0; return true }))
        XCTAssertTrue(LicenseManager.migrate(legacy: "KEY", read: { .value("KEY") }, save: { _ in XCTFail(); return false }))
        XCTAssertFalse(LicenseManager.migrate(legacy: "KEY", read: { .value("OTHER") }, save: { _ in true }), "another value: keep both")
        XCTAssertFalse(LicenseManager.migrate(legacy: "KEY", read: { .unavailable }, save: { _ in XCTFail(); return true }), "locked: touch nothing")
        XCTAssertFalse(LicenseManager.migrate(legacy: nil, read: { .missing }, save: { _ in true }))
    }

    func testShaderInstallSeesHardLinksAndGoesOnAfterAFailure() throws {
        let presets = dir.appendingPathComponent("presets")
        try FileManager.default.createDirectory(at: presets, withIntermediateDirectories: true)
        let installed = presets.appendingPathComponent("mine.metal")
        try Data("kernel".utf8).write(to: installed)
        let hard = dir.appendingPathComponent("mine.metal")
        try FileManager.default.linkItem(at: installed, to: hard)
        XCTAssertTrue(CustomShaders.isSameFile(hard, installed))
        try CustomShaders.install([hard], into: presets)
        XCTAssertEqual(try String(contentsOf: installed), "kernel")

        let other = try write("other", "other.metal")
        XCTAssertThrowsError(try CustomShaders.install([dir.appendingPathComponent("absent.metal"), other], into: presets))
        XCTAssertEqual(try String(contentsOf: presets.appendingPathComponent("other.metal")), "other", "the next file still came in")
    }

    func testServerTroubleAndLateAnswersRevokeNothing() {
        let r = LicenseManager.parseGumroad(["success": false, "message": "Oops"], status: 503)
        XCTAssertFalse(r.definitive)
        XCTAssertFalse(LicenseManager.parseGumroad(["success": false], status: 429).definitive)
        XCTAssertTrue(LicenseManager.parseGumroad(["success": false], status: 404).definitive)
        XCTAssertFalse(LicenseManager.answerApplies(checked: "OLD", current: "NEW"))
        XCTAssertTrue(LicenseManager.answerApplies(checked: "KEY", current: "KEY"))
    }
}
