import XCTest
@testable import RetroMac

/// The Apps tab: one entry per app, the right release file picked, and nothing offered for
/// install that RetroMac cannot install.
final class AppCatalogTests: XCTestCase {

    func testEntriesAreUnique() {
        let c = AppCatalog.catalogue
        XCTAssertEqual(c.count, 21)
        XCTAssertEqual(Set(c.map(\.id)).count, c.count)
        XCTAssertEqual(Set(c.map(\.bundleID)).count, c.count)
    }

    /// Reframe ships an Apple silicon and an Intel disk image; exactly one must match per Mac,
    /// and never the zip, the blockmap or the Windows and Linux builds.
    func testReframePicksOneDiskImage() throws {
        let reframe = try XCTUnwrap(AppCatalog.catalogue.first { $0.id == "reframe" })
        guard case .github(_, let matches) = reframe.source else { return XCTFail("Reframe comes from GitHub") }
        let assets = ["reframe-1.16.0-arm64-mac.zip", "reframe-1.16.0-arm64.dmg", "reframe-1.16.0-arm64.dmg.blockmap",
                      "reframe-1.16.0-mac.zip", "reframe-1.16.0.appimage", "reframe-1.16.0.dmg", "reframe-1.16.0.exe"]
        XCTAssertEqual(assets.filter(matches).count, 1)
    }

    /// The release files as they are named today: one disk image each, never the update zip,
    /// the Windows builds or the checksum files beside them.
    func testNewAppsPickTheirDiskImage() throws {
        let files: [String: [String]] = [
            "retrolux": ["retrolux-0.8.dmg", "retrolux-0.8.zip", "appcast.xml"],
            "retroncommander": ["retron-commander-1.0-macos-universal.dmg", "retron-commander-1.0-macos-universal.zip"],
            "macsplorer": ["macsplorer-macos.zip", "macsplorer-macos.zip.sha256", "macsplorer-linux-x86_64.tar.gz"],
            "nimblecommander": ["nimble-commander-1.9.0.dmg"],
            "ferramp": ["ferramp-v0.2.0-macos-universal.dmg", "ferramp-v0.2.0-windows-x86_64.zip", "ferramp-v0.2.0-linux-x86_64.tar.gz"],
            "macamp": ["macamp.dmg", "macamp-0.17.zip"],
            "twinc": ["twinc-1.2.0-macos.zip", "twinc-1.2.0.pkg", "twinc-1.2.0-windows-x86_64.zip", "twinc-1.2.0-linux-arm64.tar.gz"],
            "dopusmac": ["dopusmac-macos.zip", "dopusmac-macos.zip.sha256"],
            "icquel": ["icquel-1.0.dmg", "appcast.xml"],
            "desktopgames": ["desktop-games-1.0.0.dmg"],
            "arose": ["arose-screensaver-v1.0.3-macos-universal.dmg", "arose-screensaver-v1.0.3-macos-universal.dmg.sha256",
                      "arose-screensaver-v1.0.3-macos-update.zip", "arose-screensaver-v1.0.3-windows-x64.scr"],
        ]
        for (id, assets) in files {
            let app = try XCTUnwrap(AppCatalog.catalogue.first { $0.id == id })
            let matches: (String) -> Bool
            switch app.source {
            case .github(_, let m), .terminal(_, let m): matches = m
            default: return XCTFail("\(id) comes from GitHub")
            }
            XCTAssertEqual(assets.filter(matches), [assets[0]], id)
        }
    }

    /// Open Scrantic's checksums.txt, as its release writes it.
    func testCastawayReadsItsChecksum() {
        let text = """
        3472d1d109b22e1da3a7ff404974e4cc05f1ea7a1f3fa382d0d2092c6359f78e  open-scrantic-linux-x64
        5a24b7b42ae602af6fad235e5cc5adbfdf7d07d8cbe0ba8677f6dd5e6b982957  open-scrantic-macos
        """
        XCTAssertEqual(JohnnyCastaway.checksum(for: "open-scrantic-macos", in: text),
                       "5a24b7b42ae602af6fad235e5cc5adbfdf7d07d8cbe0ba8677f6dd5e6b982957")
        XCTAssertNil(JohnnyCastaway.checksum(for: "open-scrantic-windows-x64.exe", in: text))
    }

    func testCastawayOnlyOnHisWindows() {
        XCTAssertTrue(JohnnyCastaway.belongs(onThemeID: "com.retromac.microsoft.windows31"))
        XCTAssertTrue(JohnnyCastaway.belongs(onThemeID: "com.retromac.microsoft.windows95"))
        XCTAssertTrue(JohnnyCastaway.belongs(onThemeID: "com.retromac.microsoft.windowsme"))
        XCTAssertFalse(JohnnyCastaway.belongs(onThemeID: "com.retromac.microsoft.windowsxp"))
        XCTAssertFalse(JohnnyCastaway.belongs(onThemeID: "com.retromac.apple.snow-leopard"))
    }

    func testStoreOnlyAppIsNotInstalledByRetroMac() throws {
        let paint = try XCTUnwrap(AppCatalog.catalogue.first { $0.id == "mojavepaint" })
        XCTAssertFalse(AppCatalog.canInstall(paint))
    }

    /// A bare program passes only under its developer's signature: Apple's own tool is signed, but
    /// neither with a Developer ID nor under the name asked for.
    func testABareProgramNeedsItsDevelopersSignature() {
        XCTAssertFalse(AppSignatureVerifier.verifyProgram(at: "/bin/ls", identifier: "com.apple.ls"))
        XCTAssertFalse(AppSignatureVerifier.verifyProgram(at: "/nowhere", identifier: "org.vanderheiden.twinc"))
    }

    /// A mistyped bundle ID in the list of developers would check nothing.
    func testEveryKnownDeveloperBelongsToAnAppRetroMacInstalls() {
        let ids = Set(AppCatalog.catalogue.map(\.bundleID) + ["com.macsourceports.vkQuake"])
        XCTAssertEqual(Set(AppSignatureVerifier.teams.keys).subtracting(ids), [])
    }

    /// A Terminal program is no app: the themes offer it, but not for their Dock or taskbar.
    func testTerminalProgramsAreOfferedWithoutAPlaceInTheDock() throws {
        let dos = LookOffer.fitting(themeID: "com.retromac.microsoft.windows98")
        XCTAssertNil(try XCTUnwrap(dos.first { $0.id == "twinc" }).bundleID)
        XCTAssertEqual(dos.first?.bundleID, Ferramp.bundleID)
        XCTAssertEqual(LookOffer.fitting(themeID: "com.retromac.microsoft.windows2000").first?.id, "macsplorer")
    }
}

/// The install gate: an unsigned bundle passes only for an app known to ship unsigned, and only
/// after the user agreed. A swapped-in ad-hoc app for a notarized one must never get that far.
final class InstallGateTests: XCTestCase {
    private var dir: URL!
    private var src: URL!
    private var target: URL { dir.appendingPathComponent("Installed/Dummy.app") }

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("rm-gate-\(UUID().uuidString)")
        src = dir.appendingPathComponent("Dummy.app")
        let contents = src.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": "com.example.dummy", "CFBundleExecutable": "Dummy"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testUnsignedAppThatExpectsAnIdentityIsRefusedWithoutAsking() {
        var asked = false
        let r = TrustedDownloadInstaller.installVerifiedApp(bundleAt: src, to: target, expectedBundleID: "com.example.dummy",
                                                            confirmUnverified: { asked = true; return true })
        guard case .failed = r else { return XCTFail("an unsigned app that expects an identity must fail, got \(r)") }
        XCTAssertFalse(asked)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    func testKnownUnsignedAppStillNeedsConsent() {
        let r = TrustedDownloadInstaller.installVerifiedApp(bundleAt: src, to: target, expectedBundleID: "com.example.dummy",
                                                            allowUnverified: true, confirmUnverified: { false })
        guard case .cancelled = r else { return XCTFail("declining must cancel, got \(r)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    /// The catalogue's words and its flag must agree, or a "Not signed" app could not be installed.
    func testNotSignedCaveatMatchesTheFlag() {
        for a in AppCatalog.catalogue {
            XCTAssertEqual(a.unsigned, a.caveat?.hasPrefix("Not signed") == true, a.id)
        }
    }
}
