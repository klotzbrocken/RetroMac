import XCTest
@testable import RetroMac

/// Lastenheft 72b: the shared owner of macOS's color filter, Paper's profiles and its surface.
final class PaperTests: XCTestCase {
    private let suite = "RetroMacTests.Paper"
    private var filter = DisplayFilterState(enabled: false, type: 16, gray: 1, hue: 0.08, tint: 0.1)
    private var writes = 0
    private var readable = true, writable = true
    private var savedBackend = DisplayFilterHelper.backend
    private var savedDefaults = DisplayFilterHelper.defaults

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        DisplayFilterHelper.defaults = UserDefaults(suiteName: suite)!
        DisplayFilterHelper.backend = .init(read: { [unowned self] in self.readable ? self.filter : nil },
                                            write: { [unowned self] in if self.writable { self.filter = $0 }; self.writes += 1 })
        DisplayFilterHelper.settleTime = 0   // no late check unless a test asks for it
        DisplayFilterHelper.resume()
    }

    override func tearDown() {
        DisplayFilterHelper.settleTime = 0
        readable = true; writable = true
        DisplayFilterHelper.restoreFilter()   // also settles a pending way back before the real backend returns
        DisplayFilterHelper.resume()
        DisplayFilterHelper.settleTime = 1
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

    // 72b F04: an outside "off" while RetroMac held the filter is never written over, until the
    // user turns an effect on again.
    func testAnOutsideOffIsNotTakenBackUntilTheUserResumes() {
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        filter.enabled = false                                       // turned off in System Settings
        let theirs = filter
        DisplayFilterHelper.enableGrayscale(strength: 0.5)           // a slider, the front app
        DisplayFilterHelper.enableGrayscale(strength: 0.6)
        XCTAssertEqual(filter, theirs)
        XCTAssertTrue(DisplayFilterHelper.yielded)
        DisplayFilterHelper.resume()                                 // Paper switched on again
        XCTAssertTrue(DisplayFilterHelper.claim { var s = $0; s.gray = 0.6; return s })
        XCTAssertTrue(filter.enabled)
    }

    // 72b F06: a write that does not take is not RetroMac's, and leaves nothing behind.
    func testAWriteThatDoesNotTakeIsNotKept() {
        let before = filter
        writable = false
        XCTAssertFalse(DisplayFilterHelper.claim { var s = $0; s.gray = 0.5; return s })
        XCTAssertFalse(DisplayFilterHelper.isActive)
        XCTAssertEqual(filter, before)
        XCTAssertNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))
    }

    // 72b F07: an unreadable filter keeps the way back until it can be confirmed.
    func testTheWayBackStaysWhileTheFilterCannotBeRead() {
        let before = filter
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        readable = false
        DisplayFilterHelper.restoreFilter()
        XCTAssertNotNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))
        readable = true
        DisplayFilterHelper.restoreFilter()                          // tried again
        XCTAssertEqual(filter, before)
        XCTAssertNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))
    }

    // 72b P02: the same strength again writes nothing.
    /// 72b, P03: macOS put the older state back 0.1 s after the restore, and the screen stayed gray.
    func testAnOlderStatePutBackByMacOSIsUndoneAndNeverTakenAsTheUsers() {
        let before = filter
        DisplayFilterHelper.settleTime = 0.1
        func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        let written = filter
        DisplayFilterHelper.restoreFilter()
        XCTAssertNotNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))   // not confirmed yet
        filter.enabled = true; filter.type = 1                       // macOS, late
        wait()
        XCTAssertEqual(filter, before)
        wait()
        XCTAssertNil(DisplayFilterHelper.defaults.data(forKey: DisplayFilterHelper.recoveryKey))

        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        DisplayFilterHelper.restoreFilter()
        filter.type = 1; filter.gray = 0.5                           // a mix, and Paper on again at once
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        XCTAssertEqual(filter, written)
        wait()
        DisplayFilterHelper.restoreFilter()
        XCTAssertEqual(filter, before)
        wait()

        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        filter = before                                              // the claim undone
        wait()
        XCTAssertEqual(filter, written)
        wait()
        filter.enabled = false                                       // the user, later: stays
        wait()
        XCTAssertFalse(filter.enabled)
        XCTAssertFalse(DisplayFilterHelper.claim { $0 })
    }

    func testTheSameTargetIsNotWrittenTwice() {
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        let n = writes
        DisplayFilterHelper.enableGrayscale(strength: 0.5)
        XCTAssertEqual(writes, n)
    }

    // 72b F09: a damaged entry never leads to a blind write.
    func testADamagedRecoveryEntryIsDroppedWithoutAWrite() {
        DisplayFilterHelper.defaults.set(Data("{".utf8), forKey: DisplayFilterHelper.recoveryKey)
        DisplayFilterHelper.restoreIfNeeded()
        XCTAssertEqual(writes, 0)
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
