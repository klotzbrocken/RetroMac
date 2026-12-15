import Foundation
import Darwin

// MediaAccessibility framework functions, loaded dynamically: macOS Accessibility → Display →
// Color Filters. See https://github.com/brettferdosi/grayscale
//
// Signatures read from the framework's machine code on macOS 27.3 (Lastenheft 72b, P1): the
// category calls take the category (1, the system filter); hue, tint strength and grayscale
// strength take and return a Double and NO category. The old Float signatures sent a Float in the
// lower half of the register, and macOS stored that as a Double of about 5e-315, so Amber and
// Green Lite never set the hue they named, and the user's own tint settings came out broken.
private typealias GetEnabled = @convention(c) (Int32) -> Bool
private typealias SetEnabled = @convention(c) (Int32, Bool) -> Void
private typealias GetType = @convention(c) (Int32) -> Int32
private typealias SetType = @convention(c) (Int32, Int32) -> Void
private typealias GetValue = @convention(c) () -> Double
private typealias SetValue = @convention(c) (Double) -> Void
private typealias UADStart = @convention(c) (Int32) -> Void

/// One reading of the system color filter: everything RetroMac may change and has to put back.
struct DisplayFilterState: Codable, Equatable {
    var enabled: Bool
    var type: Int32
    var gray: Double
    var hue: Double
    var tint: Double

    static let grayscaleType: Int32 = 0x1
    static let tintType: Int32 = 0x10

    /// Equal as far as macOS keeps the values (it rounds what it stores).
    func matches(_ o: DisplayFilterState) -> Bool {
        enabled == o.enabled && type == o.type && abs(gray - o.gray) < 0.0001 && abs(hue - o.hue) < 0.0001 && abs(tint - o.tint) < 0.0001
    }
}

/// The one owner of the system color filter, shared by B&W, Amber and Green Lite and Paper.
///
/// Before the first write it keeps the state as it was (type, strengths, hue) and keeps it across
/// RetroMac's own changes (B&W → Paper → Amber), so off is always the user's own state. A filter
/// the user had on is left alone, and one changed by anyone else while RetroMac had it ends
/// RetroMac's hold without a restore: their setting wins. The way back is also stored before every
/// write, so the watchdog (a crash) or the next launch can restore it, and only while the filter
/// still shows what RetroMac wrote.
enum DisplayFilterHelper {
    /// The filter calls, or nil when this macOS lacks one of them. Swapped in tests.
    struct Backend {
        var read: () -> DisplayFilterState?
        var write: (DisplayFilterState) -> Void
    }

    static let recoveryKey = "displayFilterRecovery"
    static var backend: Backend = .system
    static var defaults: UserDefaults = .standard

    private struct Hold: Codable { var before: DisplayFilterState; var written: DisplayFilterState }
    private static var hold: Hold?
    /// A way back that could not be confirmed yet (the filter could not be read or did not take it).
    private static var pending: Hold?
    /// Someone else changed the filter while RetroMac had it: no new claim until the user turns
    /// an effect on again (`resume()`), so an outside "off" is never written over.
    private(set) static var yielded = false

    /// macOS sometimes puts part of the previous state back a moment after a write, when two come
    /// within about 0.1 s (72b, P03: off, yet the screen stayed gray). So for this long after a
    /// write what is read counts as RetroMac's, and then it is read once more. 0 in tests.
    static var settleTime: TimeInterval = 1
    private static var lastWrite = Date.distantPast
    private static var fresh: Bool { -lastWrite.timeIntervalSinceNow < settleTime }
    /// Given back, not yet confirmed: `before` stays the user's state, whatever is read meanwhile.
    private static var settling: Hold?
    private static var settleWork: DispatchWorkItem?

    /// Whether RetroMac currently holds the filter.
    static var isActive: Bool { hold != nil }
    /// Whether this macOS has the filter calls at all.
    static var isAvailable: Bool { backend.read() != nil }
    /// Whether a filter RetroMac did not set is on (the user's own, or one RetroMac gave up).
    static var isForeign: Bool { hold == nil && settling == nil && backend.read()?.enabled == true }

    /// The user turned an effect on: the filter may be taken again after an outside change.
    static func resume() { yielded = false }

    /// Sets the filter to `change(current)`. False, and the filter left as it is, when it is the
    /// user's, someone else changed it, this macOS lacks the calls or the write did not take.
    @discardableResult
    static func claim(_ change: (DisplayFilterState) -> DisplayFilterState) -> Bool {
        if let p = pending { giveBack(p) }
        guard !yielded, pending == nil, let now = backend.read() else { return false }
        if let h = hold, !now.matches(h.written), !fresh {
            print("[DisplayFilter] changed outside RetroMac: left as it is until an effect is turned on again")
            hold = nil; yielded = true
            defaults.removeObject(forKey: recoveryKey)
            return false
        }
        if hold == nil, settling == nil, now.enabled { return false }   // the user's own filter wins
        let before = hold?.before ?? settling?.before ?? now
        var target = change(hold?.written ?? before)
        target.enabled = true
        if let h = hold, now.matches(h.written), target.matches(h.written) { return true }   // nothing to write
        persist(Hold(before: before, written: target))   // the way back first
        write(target)
        guard let back = backend.read(), back.matches(target) else {
            // Not taken (or not readable): never keep it as RetroMac's; undo what did change.
            print("[DisplayFilter] write did not take: given back")
            hold = nil
            giveBack(Hold(before: before, written: backend.read() ?? target))
            return false
        }
        settling = nil
        hold = Hold(before: before, written: back)
        persist(hold!)
        return true
    }

    static func enableGrayscale(strength: Double = 1) {
        claim { var s = $0; s.type = DisplayFilterState.grayscaleType; s.gray = strength; return s }
    }

    /// hue 0…1 (0.08 amber, 0.33 green), intensity 0…1.
    static func enableColorTint(hue: Double, intensity: Double) {
        claim { var s = $0; s.type = DisplayFilterState.tintType; s.hue = hue; s.tint = intensity; return s }
    }

    /// Puts the user's state back, unless someone changed the filter since RetroMac's last write.
    static func restoreFilter() {
        if let h = hold { hold = nil; giveBack(h) } else if let p = pending { giveBack(p) }
    }

    /// After a crash: the stored way back, while the filter still shows what RetroMac wrote.
    /// `unconfirmed`: right after a normal quit, when only the late check is missing: what is
    /// read now is RetroMac's last second.
    static func restoreIfNeeded(unconfirmed: Bool = false) {
        guard hold == nil, let data = defaults.data(forKey: recoveryKey) else { return }
        guard let h = try? JSONDecoder().decode(Hold.self, from: data) else {
            defaults.removeObject(forKey: recoveryKey)   // damaged: never a blind write
            return
        }
        giveBack(unconfirmed ? Hold(before: h.before, written: backend.read() ?? h.written) : h, confirm: false)
        if pending == nil { print("[DisplayFilter] recovery checked after an unclean end") }
    }

    /// Writes `before` while the filter still shows `written`; keeps the way back (and tries again
    /// shortly) while the filter cannot be read or does not take it; drops it after an outside change.
    private static func giveBack(_ h: Hold, confirm: Bool = true) {
        pending = nil
        guard let now = backend.read() else { return keep(h) }
        if !now.matches(h.before) {
            guard now.matches(h.written) || fresh else { return drop() }   // someone else's now: theirs
            write(h.before)
            guard backend.read()?.matches(h.before) == true else { return keep(h) }
        }
        if confirm, fresh { settling = h } else { drop() }   // the stored way back goes once confirmed
    }

    private static func write(_ s: DisplayFilterState) {
        backend.write(s)
        lastWrite = Date()
        settle(tries: 3)
    }

    /// Reads once more after `settleTime` and writes again what macOS undid.
    private static func settle(tries: Int) {
        settleWork?.cancel()
        guard settleTime > 0 else { return }
        let work = DispatchWorkItem {
            guard let want = hold?.written ?? settling?.before, let now = backend.read() else { return }
            if now.matches(want) || tries == 0 {
                if hold == nil { drop() }
                return
            }
            print("[DisplayFilter] macOS put an older state back: written again")
            backend.write(want)
            lastWrite = Date()
            settle(tries: tries - 1)
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settleTime, execute: work)
    }

    private static var retries = 0
    private static func keep(_ h: Hold) {
        pending = h
        persist(h)   // the watchdog and the next launch try again too
        guard retries < 30 else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if let p = pending, hold == nil { giveBack(p) } }
    }

    private static func drop() { retries = 0; settling = nil; defaults.removeObject(forKey: recoveryKey) }

    private static func persist(_ h: Hold) {
        defaults.set(try? JSONEncoder().encode(h), forKey: recoveryKey)
        defaults.synchronize()   // a crash right after the write must still find it
    }
}

extension DisplayFilterHelper.Backend {
    static let system: Self = {
        let ma = dlopen("/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility", RTLD_LAZY)
        func fn<T>(_ name: String, _: T.Type) -> T? {
            ma.flatMap { dlsym($0, "MADisplayFilterPref" + name) }.map { unsafeBitCast($0, to: T.self) }
        }
        let ua = dlopen("/System/Library/PrivateFrameworks/UniversalAccess.framework/Versions/A/Frameworks/UniversalAccessCore.framework/UniversalAccessCore", RTLD_LAZY)
            ?? dlopen("/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess", RTLD_LAZY)
        let notify = ua.flatMap { dlsym($0, "_UniversalAccessDStart") }.map { unsafeBitCast($0, to: UADStart.self) }
        guard let getEnabled = fn("GetCategoryEnabled", GetEnabled.self), let setEnabled = fn("SetCategoryEnabled", SetEnabled.self),
              let getType = fn("GetType", GetType.self), let setType = fn("SetType", SetType.self),
              let getGray = fn("GetGrayscaleCorrectionIntensity", GetValue.self), let setGray = fn("SetGrayscaleCorrectionIntensity", SetValue.self),
              let getHue = fn("GetSingleColorHue", GetValue.self), let setHue = fn("SetSingleColorHue", SetValue.self),
              let getTint = fn("GetSingleColorIntensity", GetValue.self), let setTint = fn("SetSingleColorIntensity", SetValue.self),
              let notify else {
            print("[DisplayFilter] MediaAccessibility functions not available")
            return Self(read: { nil }, write: { _ in })
        }
        let c: Int32 = 0x1
        return Self(
            read: { DisplayFilterState(enabled: getEnabled(c), type: getType(c), gray: getGray(), hue: getHue(), tint: getTint()) },
            write: { s in
                setType(c, s.type); setGray(s.gray); setHue(s.hue); setTint(s.tint)
                setEnabled(c, s.enabled)
                notify(0x8)
            })
    }()
}
