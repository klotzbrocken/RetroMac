import XCTest
@testable import RetroMac

/// Lastenheft 72b: the shared owner of macOS's color filter, Paper's profiles and its surface.
final class PaperTests: XCTestCase {
    private let suite = "RetroMacTests.Paper"
    private var filter = DisplayFilterState(enabled: false, type: 16, gray: 1, hue: 0.08, tint: 0.1)
    private var writes = 0
    private var savedBackend = DisplayFilterHelper.backend
    private var savedDefaults = DisplayFilterHelper.defaults

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        DisplayFilterHelper.defaults = UserDefaults(suiteName: suite)!
        DisplayFilterHelper.backend = .init(read: { [unowned self] in self.filter },
                                            write: { [unowned self] in self.filter = $0; self.writes += 1 })
    }

    override func tearDown() {
        DisplayFilterHelper.restoreFilter()
        DisplayFilterHelper.backend = savedBackend
        DisplayFilterHelper.defaults = savedDefaults
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testOffPutsBackTypeAndStrengthsAcrossOwnChanges() {
        let before = filter
        DisplayFilterHelper.enableGrayscale()                       // B&W Lite
        DisplayFilterHelper.enableGrayscale(strength: 0.5)          // Paper
        XCTAssertEqual(filter.type, DisplayFilterState.grayscaleType)
        XCTAssertEqual(filter.gray, 0.5)
        DisplayFilterHelper.enableColorTint(hue: 0.33, intensity: 1)   // Green Lite
        XCTAssertTrue(filter.enabled)
        DisplayFilterHelper.restoreFilter()
        XCTAssertEqual(filter, before)                               // the stored strength too, not just the switch
        XCTAssertFalse(DisplayFilterHelper.isActive)
        XCTAssertNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))
    }

    func testTheUsersOwnFilterWins() {
        filter.enabled = true
        let theirs = filter
        XCTAssertFalse(DisplayFilterHelper.claim { $0 })
        DisplayFilterHelper.enableGrayscale(strength: 0.6)
        DisplayFilterHelper.restoreFilter()
        XCTAssertEqual(filter, theirs)
        XCTAssertEqual(writes, 0)
    }

    func testAChangeByAnyoneElseEndsTheHoldWithoutARestore() {
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        filter.gray = 0.8                                            // System Settings, meanwhile
        let theirs = filter
        XCTAssertFalse(DisplayFilterHelper.claim { $0 })
        DisplayFilterHelper.restoreFilter()
        XCTAssertEqual(filter, theirs)
        XCTAssertFalse(DisplayFilterHelper.isActive)
    }

    func testAfterACrashTheStoredWayBackRestoresOnlyRetroMacsOwnState() throws {
        let before = filter
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        let written = filter
        let entry = try XCTUnwrap(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))
        DisplayFilterHelper.restoreFilter()                          // stands in for the process ending
        filter = written
        DisplayFilterHelper.defaults.set(entry, forKey: DisplayFilterHelper.recoveryKey)
        DisplayFilterHelper.restoreIfNeeded()
        XCTAssertEqual(filter, before)

        // Someone changed the filter after the crash: theirs stays.
        DisplayFilterHelper.defaults.set(entry, forKey: DisplayFilterHelper.recoveryKey)
        filter = written; filter.gray = 0.9
        let theirs = filter
        DisplayFilterHelper.restoreIfNeeded()
        XCTAssertEqual(filter, theirs)
        XCTAssertNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))
    }

    func testProfilesAndIDsAreTheLastenheftsOwn() {
        XCTAssertEqual(PaperLook.ids, ["paper-classic", "paper-sepia", "paper-kaleido", "paper-gallery", "paper-matte"])
        XCTAssertEqual(PaperLook.factory, [[54, 50, 56, 100], [79, 94, 47, 25], [62, 21, 66, 60], [37, 58, 44, 35], [33, 69, 38, 0]])
        let store = UserDefaults(suiteName: suite)!
        XCTAssertEqual(PaperLook(store: store).profile, 4)          // Matte at the first start
        store.set([[1, 2, 3]], forKey: "paperValues")
        XCTAssertEqual(PaperLook(store: store).values, PaperLook.factory)   // a broken store falls back

        let paper = PaperLook(store: store)
        paper.profile = 2
        paper.set(0, 120)
        XCTAssertEqual(paper.current[0], 100)
        paper.resetProfile()
        XCTAssertEqual(paper.current, PaperLook.factory[2])
        paper.addException("com.apple.Photos"); paper.addException("com.apple.Photos")
        XCTAssertEqual(paper.exceptions, ["com.apple.Photos"])
        XCTAssertTrue(paper.excludes("com.apple.Photos"))
        paper.exceptionsOn = false
        XCTAssertFalse(paper.excludes("com.apple.Photos"))          // switched off, the list stays
        XCTAssertEqual(PaperLook(store: store).exceptions, ["com.apple.Photos"])
    }

    func testPaperIsNeitherALiteNorACapturePresetAndNeedsNoLicence() {
        for id in PaperLook.ids {
            XCTAssertFalse(AppDelegate.isLitePreset(id))
            XCTAssertFalse(PresetRegistry.builtinPresets.contains { $0.id == id })   // not in Shader Presets, pickers or the camera
            XCTAssertTrue(LicenseManager.shared.isPresetAvailable(id))
        }
    }

    func testSurfaceIsEmptyAtZeroAndGrainIsItsOwnSetting() {
        let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let box = CGRect(x: 0, y: 0, width: 64, height: 64)
        func sample(_ v: [Int]) -> Data {
            PaperTexture.paint(ctx, box, scale: 2, profile: 4, values: v)
            return Data(bytes: ctx.data!, count: 64 * 64 * 4)
        }
        XCTAssertEqual(sample([0, 50, 0, 0]), Data(count: 64 * 64 * 4))
        XCTAssertEqual(sample(PaperLook.factory[4]), sample(PaperLook.factory[4]))   // the same every time
        XCTAssertNotEqual(sample([0, 50, 70, 0]), sample([0, 50, 0, 0]))
    }
}
