import AppKit
import Foundation
import ServiceManagement
import Carbon.HIToolbox

struct TVBookmark: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var url: String
    var presetID: String?  // nil = no preset ("None")
}

/// Performance profile presets that bundle resolution, fps, and overlay settings
enum PerformanceProfile: String, CaseIterable, Identifiable {
    case high = "high"
    case balanced = "balanced"
    case low = "low"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .high: return "High"
        case .balanced: return "Balanced"
        case .low: return "Low"
        }
    }

    var description: String {
        switch self {
        case .high: return "Retina 2×, 30 fps, all overlays"
        case .balanced: return "1× resolution, 30 fps, all overlays"
        case .low: return "1× resolution, 30 fps, no overlays"
        }
    }

    var icon: String {
        switch self {
        case .high: return "hare"
        case .balanced: return "gauge.with.dots.needle.50percent"
        case .low: return "tortoise"
        }
    }

    var halfResolution: Bool {
        switch self {
        case .high: return false
        case .balanced, .low: return true
        }
    }

    var lowLatencyMode: Bool { false }  // 60fps only via manual override

    /// Frame rate a profile falls back to. Every value here MUST also be a tag of the
    /// frame-rate picker in AdvancedTab, otherwise the control renders with no selection.
    /// (.low used to return 24 for that reason; it saves power through halfResolution and
    /// disableOverlays instead.)
    var targetFPS: Int {
        switch self {
        case .high, .balanced, .low: return 30
        }
    }

    var disableOverlays: Bool {
        switch self {
        case .high, .balanced: return false
        case .low: return true
        }
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults
    private let presetsDir: URL

    @Published var defaultPreset: String {
        didSet { defaults.set(defaultPreset, forKey: "defaultPreset") }
    }
    @Published var defaultIntensity: Float {
        didSet { defaults.set(defaultIntensity, forKey: "defaultIntensity") }
    }
    @Published var vignetteIntensity: Float {
        didSet { defaults.set(vignetteIntensity, forKey: "vignetteIntensity") }
    }
    @Published var hideSystemUI: Bool {
        didSet { defaults.set(hideSystemUI, forKey: "hideSystemUI") }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: "launchAtLogin")
            updateLoginItem()
        }
    }
    @Published var enableOnLaunch: Bool {
        didSet { defaults.set(enableOnLaunch, forKey: "enableOnLaunch") }
    }
    @Published var hotkeyCode: UInt32 {
        didSet { defaults.set(hotkeyCode, forKey: "hotkeyCode") }
    }
    @Published var hotkeyModifiers: UInt32 {
        didSet { defaults.set(hotkeyModifiers, forKey: "hotkeyModifiers") }
    }
    /// Stable identity of the display the shader is pinned to ("" = all displays / main).
    /// Display IDs are handed out fresh on reboot and cable swaps, so the UUID is persisted.
    @Published var targetDisplayUUID: String {
        didSet { defaults.set(targetDisplayUUID, forKey: "targetDisplayUUID") }
    }
    /// The pinned display's CURRENT id (0 = all displays), resolved from the UUID on every read.
    /// Kept as an id-shaped API because the overlay works in `CGDirectDisplayID`, but nothing
    /// stores a raw id any more: after an id reshuffle a stale one silently points at the wrong
    /// monitor, which is exactly how the shader ended up rendering on the second screen.
    var targetDisplayID: CGDirectDisplayID {
        get {
            guard !targetDisplayUUID.isEmpty else { return 0 }
            return NSScreen.screen(withUUID: targetDisplayUUID)?.displayID ?? 0
        }
        set {
            targetDisplayUUID = (newValue == 0)
                ? ""
                : (NSScreen.screens.first { $0.displayID == newValue }?.displayUUID ?? "")
        }
    }
    @Published var performanceProfile: PerformanceProfile {
        didSet {
            defaults.set(performanceProfile.rawValue, forKey: "performanceProfile")
            applyPerformanceProfile()
        }
    }
    @Published var lowLatencyMode: Bool {
        didSet { defaults.set(lowLatencyMode, forKey: "lowLatencyMode") }
    }
    @Published var halfResolution: Bool {
        didSet { defaults.set(halfResolution, forKey: "halfResolution") }
    }
    @Published var targetFPS: Int {
        didSet {
            // Assigning inside didSet does not re-enter it, so this is a plain clamp.
            let clamped = Self.clampFPS(targetFPS)
            if clamped != targetFPS { targetFPS = clamped; return }
            defaults.set(targetFPS, forKey: "targetFPS")
        }
    }
    /// True once the user picked a frame rate themselves. Keeps applyPerformanceProfile()
    /// from silently resetting a deliberate 60/120 fps choice when the quality picker changes.
    @Published var targetFPSUserSet: Bool {
        didSet { defaults.set(targetFPSUserSet, forKey: "targetFPSUserSet") }
    }

    static func clampFPS(_ fps: Int) -> Int { min(max(fps, 15), 240) }

    /// One-time resolution of the frame rate at launch, split out of `init` so it can be tested.
    /// `lowLatencyMode` was a hidden 60 fps switch; anyone who had it on gets 60 and counts as
    /// having chosen a frame rate deliberately.
    static func resolveFPS(stored: Int?, lowLatency: Bool, userSet: Bool,
                           profileFPS: Int) -> (fps: Int, userSet: Bool) {
        let storedClamped = stored.map(clampFPS)
        if lowLatency && (storedClamped ?? profileFPS) < 60 { return (60, true) }
        return (storedClamped ?? profileFPS, userSet)
    }
    @Published var stopOnSleep: Bool {
        didSet { defaults.set(stopOnSleep, forKey: "stopOnSleep") }
    }
    @Published var resumeAfterSleep: Bool {
        didSet { defaults.set(resumeAfterSleep, forKey: "resumeAfterSleep") }
    }
    @Published var resetOnWake: Bool {
        didSet { defaults.set(resetOnWake, forKey: "resetOnWake") }
    }
    @Published var perAppPresets: [String: String] {
        didSet { defaults.set(perAppPresets, forKey: "perAppPresets") }
    }
    @Published var scanlineOverlayName: String {
        didSet { defaults.set(scanlineOverlayName, forKey: "scanlineOverlayName") }
    }
    @Published var scanlineOverlayIntensity: Float {
        didSet { defaults.set(scanlineOverlayIntensity, forKey: "scanlineOverlayIntensity") }
    }
    @Published var reflectionName: String {
        didSet { defaults.set(reflectionName, forKey: "reflectionName") }
    }
    @Published var reflectionIntensity: Float {
        didSet { defaults.set(reflectionIntensity, forKey: "reflectionIntensity") }
    }

    // Onboarding / Features
    @Published var onboardingComplete: Bool {
        didSet { defaults.set(onboardingComplete, forKey: "onboardingComplete") }
    }
    /// The one-time coach marks (arrow → floating button → menu-bar icon → GitHub) shown after setup.
    @Published var hasSeenCoachMarks: Bool {
        didSet { defaults.set(hasSeenCoachMarks, forKey: "hasSeenCoachMarks") }
    }
    @Published var lastSeenVersion: String {
        didSet { defaults.set(lastSeenVersion, forKey: "lastSeenVersion") }
    }
    /// When the user last ticked "I already bought a coffee" — suppresses the coffee page for 30 days.
    @Published var coffeeAckDate: Date? {
        didSet { defaults.set(coffeeAckDate, forKey: "coffeeAckDate") }
    }

    /// Dock Mode: show a Dock icon (theme-aware) with a launcher popover. When off, the app
    /// stays a menu-bar-only accessory. Posts `.dockModeChanged` so AppDelegate applies it.
    @Published var dockModeEnabled: Bool {
        didSet {
            defaults.set(dockModeEnabled, forKey: "dockModeEnabled")
            NotificationCenter.default.post(name: .dockModeChanged, object: nil)
        }
    }

    /// When a theme is selected, automatically turn on its CRT shader (if it defines one).
    @Published var shaderOnThemeChange: Bool {
        didSet { defaults.set(shaderOnThemeChange, forKey: "shaderOnThemeChange") }
    }
    /// When a theme is selected, also show its desktop widgets (currently the Clock); when
    /// off, themes only apply dock & wallpaper.
    @Published var themeIncludeWidgets: Bool {
        didSet { defaults.set(themeIncludeWidgets, forKey: "themeIncludeWidgets") }
    }
    /// Set once the post-install Setup Assistant has been completed/dismissed.
    @Published var setupWizardComplete: Bool {
        didSet { defaults.set(setupWizardComplete, forKey: "setupWizardComplete") }
    }
    /// Show the floating, draggable launcher button (bottom-right by default).
    @Published var floatingLauncherEnabled: Bool {
        didSet {
            defaults.set(floatingLauncherEnabled, forKey: "floatingLauncherEnabled")
            FloatingLauncherButton.shared.setEnabled(floatingLauncherEnabled)
        }
    }
    /// Quick-access flyout: up to 8 ordered theme names ("" = empty slot).
    @Published var quickAccessSlots: [String] {
        didSet { defaults.set(quickAccessSlots, forKey: "quickAccessSlots") }
    }
    /// The flyout's Quick Access, one row of eight per tab ("Apple", "Windows", "Various", "What if").
    /// Empty until the flyout first fills it, from `quickAccessSlots` and the themes by age.
    @Published var quickAccessTabs: [String: [String]] {
        didSet { defaults.set(quickAccessTabs, forKey: "quickAccessTabs") }
    }
    @Published var quickAccessTab: String {
        didSet { defaults.set(quickAccessTab, forKey: "quickAccessTab") }
    }
    /// Quick-access flyout: when on, activating a theme restyles only the Dock (no wallpaper).
    @Published var dockOnly: Bool {
        didSet { defaults.set(dockOnly, forKey: "dockOnly") }
    }

    // Retro Mode (one-click distraction-free favourite)
    @Published var retroModeTheme: String {
        didSet { defaults.set(retroModeTheme, forKey: "retroModeTheme") }
    }
    @Published var retroModeShader: String {
        didSet { defaults.set(retroModeShader, forKey: "retroModeShader") }
    }
    @Published var retroModeHideDock: Bool {
        didSet { defaults.set(retroModeHideDock, forKey: "retroModeHideDock") }
    }
    @Published var retroModeHideMenuBar: Bool {
        didSet { defaults.set(retroModeHideMenuBar, forKey: "retroModeHideMenuBar") }
    }
    @Published var retroModeHideDesktopIcons: Bool {
        didSet { defaults.set(retroModeHideDesktopIcons, forKey: "retroModeHideDesktopIcons") }
    }
    @Published var retroModeActivateShader: Bool {
        didSet { defaults.set(retroModeActivateShader, forKey: "retroModeActivateShader") }
    }
    /// "Maiks Favourite" dock: animate the Pac-Man around the pellet border.
    @Published var pacmanAnimationEnabled: Bool {
        didSet {
            defaults.set(pacmanAnimationEnabled, forKey: "pacmanAnimationEnabled")
            NotificationCenter.default.post(name: .pacmanAnimationChanged, object: nil)
        }
    }
    /// Desktop pet (Windows XP / 98 themes) — a small sprite that wanders the desktop.
    @Published var desktopPetEnabled: Bool {
        didSet {
            defaults.set(desktopPetEnabled, forKey: "desktopPetEnabled")
            DesktopPetController.shared.applyForCurrentTheme()
        }
    }
    /// Clock mode: dots become 24 hour numbers around the dock; Pac-Man is the hand
    /// (steps every 15 min). Only applies when the animation is enabled.
    @Published var pacmanClockMode: Bool {
        didSet {
            defaults.set(pacmanClockMode, forKey: "pacmanClockMode")
            NotificationCenter.default.post(name: .pacmanAnimationChanged, object: nil)
        }
    }

    @Published var classicMacModeActive: Bool {
        didSet { defaults.set(classicMacModeActive, forKey: "classicMacModeActive") }
    }

    // Doom Slayer (theme "Maiks Favourite II", dock.borderStyle == "doomslayer").
    /// The one knob normally touched — slayer scale.
    @Published var slayerScale: Double {
        didSet { defaults.set(slayerScale, forKey: "slayerScale") }
    }
    @Published var slayerRunSpeed: Double {
        didSet { defaults.set(slayerRunSpeed, forKey: "slayerRunSpeed") }
    }
    /// "Calm" | "Normal" | "Intense" — controls firing & frag frequency.
    @Published var slayerCombat: String {
        didSet { defaults.set(slayerCombat, forKey: "slayerCombat") }
    }
    /// "Auto-cycle" | "Shotgun" | "Chaingun" | "Rocket" | "Plasma" | "Chainsaw" | "BFG".
    @Published var slayerWeapon: String {
        didSet { defaults.set(slayerWeapon, forKey: "slayerWeapon") }
    }
    /// "Right" | "Left" — travel + facing direction.
    @Published var slayerDirection: String {
        didSet { defaults.set(slayerDirection, forKey: "slayerDirection") }
    }
    /// Launch target for the DOOM logo dock tile: an app path (/Applications/…​.app) or a
    /// bundle identifier. Empty = auto-detect an installed DOOM app.
    @Published var doomLaunchTarget: String {
        didSet { defaults.set(doomLaunchTarget, forKey: "doomLaunchTarget") }
    }
    /// Show the dock / deskbar clock in 24-hour (military) time instead of 12-hour AM/PM.
    @Published var clockUse24Hour: Bool {
        didSet {
            defaults.set(clockUse24Hour, forKey: "clockUse24Hour")
            NotificationCenter.default.post(name: .clockFormatChanged, object: nil)
        }
    }
    /// Match the macOS appearance (light/dark) + accent colour to the active theme.
    @Published var themeAdaptAppearance: Bool {
        didSet { defaults.set(themeAdaptAppearance, forKey: "themeAdaptAppearance") }
    }
    /// "Classic Finder": apply the active theme's cosmetic system `defaults` tweaks (opaque
    /// windows, classic scrollbars, list view…) to the REAL Finder. Off by default — it changes
    /// system-wide look; SystemTweaksAdapter snapshots + reverts on theme-off/quit.
    @Published var themeApplySystemTweaks: Bool {
        didSet { defaults.set(themeApplySystemTweaks, forKey: "themeApplySystemTweaks") }
    }
    /// Install + select a Terminal profile matching the active theme (DOS, BeOS, …).
    /// "Hide the notch" (NotchHider): off unless chosen, as it changes the display's resolution.
    @Published var hideNotch: Bool {
        didSet { defaults.set(hideNotch, forKey: "hideNotch") }
    }
    @Published var themeTerminalProfile: Bool {
        didSet { defaults.set(themeTerminalProfile, forKey: "themeTerminalProfile") }
    }
    /// Replace the system-wide cursor with the theme's set (classic Mac pointer +
    /// wristwatch for Apple System 6/9). On by default so those themes ship with it.
    @Published var themeAdaptCursor: Bool {
        didSet { defaults.set(themeAdaptCursor, forKey: "themeAdaptCursor") }
    }
    /// Windows XP cursor size the user picks in Settings (0 = Normal, 1 = Large, 2 = XL).
    /// modernXP is designed to scale, so this just changes the registered point size.
    @Published var xpCursorSize: Int {
        didSet { defaults.set(xpCursorSize, forKey: "xpCursorSize") }
    }
    /// Point-size multiplier for the Windows XP cursor set.
    var xpCursorScale: CGFloat { [1.0, 1.4, 1.9][max(0, min(2, xpCursorSize))] }
    /// Mac OS 6: replace the Control Strip with a Mountain-Lion-style dock (B/W).
    @Published var macos6UseDock: Bool {
        didSet { defaults.set(macos6UseDock, forKey: "macos6UseDock") }
    }
    /// Mac OS 9 Classic: replace the Control Strip with the Platinum dock (merged-in
    /// former "Mac OS 9.2" theme).
    @Published var macos9UseDock: Bool {
        didSet { defaults.set(macos9UseDock, forKey: "macos9UseDock") }
    }
    /// BeOS: use the regular RetroMac dock instead of the classic Deskbar panel
    /// (merged-in former "BeOS Classic" theme). Off (default) = the Deskbar.
    @Published var beosUseDock: Bool {
        didSet { defaults.set(beosUseDock, forKey: "beosUseDock") }
    }
    /// Convert a 12-hour DateFormatter pattern to 24-hour when `clockUse24Hour` is on.
    /// e.g. "h:mm a" → "H:mm", "hh:mm:ss a" → "HH:mm:ss"; already-24h patterns are unchanged.
    static func applyClockFormat(_ base: String) -> String {
        guard shared.clockUse24Hour else { return base }
        var f = base.replacingOccurrences(of: "a", with: "")
        f = f.replacingOccurrences(of: "h", with: "H")
        return f.trimmingCharacters(in: .whitespaces)
    }

    // Television Bookmarks
    @Published var tvBookmarks: [TVBookmark] {
        didSet {
            if let data = try? JSONEncoder().encode(tvBookmarks) {
                defaults.set(data, forKey: "tvBookmarks")
            }
        }
    }

    /// Bookmarks that shipped before 2.3.
    static let baseTVBookmarks: [TVBookmark] = [
        TVBookmark(name: "Retro", url: "http://stream.mediawork.cz/retrotv/retrotvHQ1/chunklist_w627639048.m3u8"),
        TVBookmark(name: "Now 90s", url: "https://lightning-now90s-samsungnz.amagi.tv/playlist.m3u8"),
        TVBookmark(name: "Now 80s", url: "https://lightning-now80s-samsunguk.amagi.tv/playlist.m3u8"),
        TVBookmark(name: "Classic Movies", url: "https://rpn.bozztv.com/gusa/gusa-tvsclassicmovies/index.m3u8"),
        TVBookmark(name: "Quiz Show", url: "https://rpn.bozztv.com/gusa/gusa-tvsgameshow/index.m3u8"),
        TVBookmark(name: "Baywatch", url: AppSettings.baywatchURL),
    ]

    /// Music-video / retro streams added in 2.3. Merged into existing installs once (see init).
    static let newTVBookmarksV23: [TVBookmark] = [
        TVBookmark(name: "Stingray Nothin' But 90s", url: "https://lotus.stingray.com/manifest/ose-142ads-montreal/samsungtvplus/master.m3u8"),
        TVBookmark(name: "XITE 90s Throwback", url: AppSettings.xite90sURL),
        TVBookmark(name: "NOW 90s00s", url: "https://amg01076-amg01076c19-rakuten-gb-8653.playouts.now.amagi.tv/playlist/amg01076-lightning-now90s00s-rakutengb/playlist.m3u8"),
        TVBookmark(name: "XITE 80s Flashback", url: AppSettings.xite80sURL),
        TVBookmark(name: "Totalmusic 80s", url: "https://cdn.global.elektamedia.com/live/c7eds/Totalmusic_80s/SA_LIVE_hls_enc/master.m3u8"),
    ]

    /// Retro cartoon and classic-TV streams added in 2.9. Merged into existing installs once.
    ///
    /// The two `jmp2.uk` addresses are redirectors: each request mints a fresh playlist with a
    /// 24-hour token in it, so the redirector is what belongs in the list, not whatever it
    /// resolves to today. Storing a resolved URL would give everyone a channel that stops working
    /// tomorrow.
    static let newTVBookmarksV29: [TVBookmark] = [
        TVBookmark(name: "Totally Turtles", url: "https://jmp2.uk/plu-5d0c16d686454ead733d08f8.m3u8"),
        TVBookmark(name: "RetroTV", url: AppSettings.retroTVURL),
        TVBookmark(name: "The Addams Family", url: "https://jmp2.uk/plu-5d81607ab737153ea3c1c80e.m3u8"),
        // Vevo returns on links that work. The amagi.tv addresses these replace are the ones the
        // XITE swap takes out, so a list that had the old ones ends up with exactly one of each.
        TVBookmark(name: "VEVO 90s", url: "https://jmp2.uk/plu-5fd7bb1f86d94a000796e2c2.m3u8"),
        TVBookmark(name: "VEVO 80s", url: "https://jmp2.uk/plu-5fd7b8bf927e090007685853.m3u8"),
        TVBookmark(name: "VEVO 2K", url: "https://jmp2.uk/plu-5fd7bca3e0a4ee0007a38e8c.m3u8"),
    ]

    /// Added in 3.2 (Maik, 2026-12-04), Pluto channels through the redirector like the 2.9 ones.
    static let newTVBookmarksV32: [TVBookmark] = [
        TVBookmark(name: "90s Throwback", url: "https://jmp2.uk/plu-5f4d86f519358a00072b978e.m3u8"),
        TVBookmark(name: "That's 80s", url: "https://jmp2.uk/plu-69ef54f3c700cf0140272def.m3u8"),
        TVBookmark(name: "Garfield and Friends", url: "https://jmp2.uk/plu-677f927554f43dad4b3258aa.m3u8"),
    ]

    /// The full built-in set for a fresh install.
    static var defaultTVBookmarks: [TVBookmark] {
        baseTVBookmarks + newTVBookmarksV23 + newTVBookmarksV29 + newTVBookmarksV32
    }

    // ── The XITE swap ──
    //
    // Editing the lists above only reaches a fresh install: everyone who has ever reordered or
    // added a channel carries their own copy in `tvBookmarks`, and `tvBookmarksMerged_v2_3` has
    // long been true, so nothing would touch it. Hence a second one-time pass.

    static let xite90sURL = "https://xite-rakuten.amagi.tv/playlist.m3u8"
    static let xite80sURL = "https://lotus.stingray.com/manifest/ose-128ads-montreal/samsungtvplus/master.m3u8"
    /// Pluto's Baywatch through the redirector, for the reason given at `newTVBookmarksV29`.
    static let baywatchURL = "https://jmp2.uk/plu-62bdae69a47b6c00076af298.m3u8"
    static let retroTVURL = "https://rpn.bozztv.com/gusa/gusa-nostalgia/index.m3u8"

    // ── The 3.2 swap ── Four streams that stopped answering, each to its working address
    // (Maik, 2026-12-04). Matched by URL and kept in place, name and preset, as the XITE swap.
    static let streamSwap32: [String: String] = [
        "https://amg00145-fremantlemedian-baywatch-samsungau-gtsd6.amagi.tv/playlist/amg00145-fremantlemedian-baywatch-samsungau/playlist.m3u8": baywatchURL,
        "https://d284aawtm5vi48.cloudfront.net/XITE_90s_Throwback.m3u8": xite90sURL,
        "https://d1n314cytqn9r3.cloudfront.net/XITE_80s_Flashback.m3u8": xite80sURL,
        "https://freecast-lukentvlive.vgcdn.net/out/v1/665e9f91614b43b0a0654e9317f1d9f3/index.m3u8": retroTVURL,
    ]

    static func applyingStreamSwap32(to list: [TVBookmark]) -> (list: [TVBookmark], changed: Bool) {
        var changed = false
        let out = list.map { b -> TVBookmark in
            guard let url = streamSwap32[b.url] else { return b }
            changed = true
            var n = b; n.url = url
            return n
        }
        return (out, changed)
    }

    private static let vevo90sURL = "https://amg00056-vevotv-vevo90saunz-samsungau-n6a0d.amagi.tv/playlist/amg00056-vevotv-vevo90saunz-samsungau/playlist.m3u8"
    private static let vevo80sURL = "https://amg00056-vevotv-vevo80saunz-samsungau-rp5e3.amagi.tv/playlist/amg00056-vevotv-vevo80saunz-samsungau/playlist.m3u8"
    private static let vevo2kURL = "https://d1s6jz7jeei17.cloudfront.net/playlist/amg00056-vevotv-vevo2kau-samsungau/playlist.m3u8"
    private static let vevoRetroRockURL = "https://d2lyea6if8kkz9.cloudfront.net/playlist/amg00056-vevotv-vevoretrorockau-samsungau/playlist.m3u8"

    /// Put XITE where the two Vevo channels were, and drop the two that go without a successor.
    ///
    /// Matched by URL and never by name, and the replacement keeps the old entry's position: a
    /// channel somebody renamed is still theirs, one they already pointed somewhere else must not
    /// be touched, and nobody's list should get reshuffled by an update.
    static func applyingXiteSwap(to list: [TVBookmark]) -> (list: [TVBookmark], changed: Bool) {
        let replacements = [
            vevo90sURL: TVBookmark(name: "XITE 90s Throwback", url: xite90sURL),
            vevo80sURL: TVBookmark(name: "XITE 80s Flashback", url: xite80sURL),
        ]
        let removals: Set<String> = [vevo2kURL, vevoRetroRockURL]
        var out: [TVBookmark] = []
        var changed = false
        for bookmark in list {
            if var replacement = replacements[bookmark.url] {
                // Keep whatever preset the user had picked for that slot.
                replacement.presetID = bookmark.presetID
                out.append(replacement)
                changed = true
            } else if removals.contains(bookmark.url) {
                changed = true
            } else {
                out.append(bookmark)
            }
        }
        return (out, changed)
    }

    // ── Stream window ──
    /// "normal": the regular stream window; "theme": the active theme's own media player
    /// (Windows 95's Media Player, QuickTime 4…) where it has one. Lastenheft Stream-Player F1.
    @Published var tvWindowMode: String {
        didSet { defaults.set(tvWindowMode, forKey: "tvWindowMode") }
    }
    @Published var tvTubeDisplayID: CGDirectDisplayID {   // the stream window's screen; 0 = the main one
        didSet { defaults.set(Int(tvTubeDisplayID), forKey: "tvTubeDisplayID") }
    }
    @Published var tvLastBookmarkURL: String {
        didSet { defaults.set(tvLastBookmarkURL, forKey: "tvLastBookmarkURL") }
    }

    // Per-theme preset overrides (theme name → preset ID, empty = "None")
    @Published var themePresetOverrides: [String: String] {
        didSet { defaults.set(themePresetOverrides, forKey: "themePresetOverrides") }
    }

    /// Themes the user has explicitly switched the shader off for.
    ///
    /// Kept apart from `themePresetOverrides` on purpose. "Off" used to be stored as an empty
    /// preset in that map, so switching the shader off in the flyout silently threw away which
    /// preset the theme was assigned, and switching it back on gave you the global default
    /// rather than what the theme had.
    @Published var themeShaderDisabled: [String: Bool] {
        didSet { defaults.set(themeShaderDisabled, forKey: "themeShaderDisabled") }
    }

    /// Has the user turned the shader off for the theme that is active right now?
    var shaderDisabledForActiveTheme: Bool {
        guard dockEnabled else { return false }
        let key = ThemeManager.shared.activeTheme?.config.settingsKey ?? dockTheme
        return themeShaderDisabled[key] == true
    }

    // Per-theme orientation overrides (theme name → "vertical" or "horizontal")
    @Published var themeOrientationOverrides: [String: String] {
        didSet { defaults.set(themeOrientationOverrides, forKey: "themeOrientationOverrides") }
    }
    /// Per-theme dock edge override: "top" / "bottom" / "left" / "right".
    @Published var themeDockPositionOverride: [String: String] {
        didSet { defaults.set(themeDockPositionOverride, forKey: "themeDockPositionOverride") }
    }
    /// Which screen edge the Mac OS Control Strip docks to: "left" (default) or "right".
    /// The strip stays horizontal and sits at the bottom; "right" mirrors the chrome so the
    /// collapse tab / grip faces the screen interior — like the historical Control Strip.
    /// Mac OS 9 (authentic) Control Strip: how far above the screen's bottom edge it sits, per
    /// display (keyed by display id), and whether it is collapsed to its tab.
    @Published var controlStripOffsets: [String: Double] {
        didSet { defaults.set(controlStripOffsets, forKey: "controlStripOffsets") }
    }
    @Published var controlStripCollapsed: Bool {
        didSet { defaults.set(controlStripCollapsed, forKey: "controlStripCollapsed") }
    }
    /// Visible width of the module area in points; 0 = every module.
    @Published var controlStripVisibleWidth: Double {
        didSet { defaults.set(controlStripVisibleWidth, forKey: "controlStripVisibleWidth") }
    }
    /// The strip's size: 1 = the 24 pt of a 1× screen, 1.5 (the default) and 2 = one and a
    /// half and twice that. Half steps only, so the pixel art stays pixel art.
    @Published var controlStripScale: Double {
        didSet { defaults.set(controlStripScale, forKey: "controlStripScale") }
    }
    /// The modules' order (ids), as the user arranged them with Option-drag; empty = the default.
    @Published var controlStripModuleOrder: [String] {
        didSet { defaults.set(controlStripModuleOrder, forKey: "controlStripModuleOrder") }
    }
    @Published var controlStripSide: String {
        didSet { defaults.set(controlStripSide, forKey: "controlStripSide") }
    }
    /// Per-theme dock auto-hide enable (only for themes whose original had auto-hide).
    /// Quick Launch taken away with the taskbar menu's Toolbars, per theme.
    @Published var themeQuickLaunchHidden: [String: Bool] {
        didSet { defaults.set(themeQuickLaunchHidden, forKey: "themeQuickLaunchHidden") }
    }
    @Published var themeDockAutoHide: [String: Bool] {
        didSet { defaults.set(themeDockAutoHide, forKey: "themeDockAutoHide") }
    }

    /// Theme id → how its wallpaper lies on the screen, for themes with `desktopStyle` "windows":
    /// "fill", "center" or "stretch"; absent, it is fitted, so nothing of it is cut off.
    @Published var themeWallpaperPosition: [String: String] {
        didSet { defaults.set(themeWallpaperPosition, forKey: "themeWallpaperPosition") }
    }
    // Per-theme wallpaper overrides (theme name → wallpaper filename)
    @Published var themeWallpaperOverrides: [String: String] {
        didSet { defaults.set(themeWallpaperOverrides, forKey: "themeWallpaperOverrides") }
    }
    /// Per-theme custom wallpaper picked via "Browse…" — absolute file path outside the bundle.
    @Published var themeCustomWallpaper: [String: String] {
        didSet { defaults.set(themeCustomWallpaper, forKey: "themeCustomWallpaper") }
    }

    // The Winamp of the Win98/XP themes; the key is from when that was Re:Amp
    @Published var winampEnabled: Bool {
        didSet { defaults.set(winampEnabled, forKey: "reampEnabled") }
    }

    // Dock
    @Published var dockEnabled: Bool {
        didSet { defaults.set(dockEnabled, forKey: "dockEnabled") }
    }
    /// Opt-in: re-activate the remembered theme (dock + desktop) automatically on launch, instead
    /// of the default clean start. Off by default so the clean-start behaviour is unchanged.
    @Published var activateThemeOnLaunch: Bool {
        didSet { defaults.set(activateThemeOnLaunch, forKey: "activateThemeOnLaunch") }
    }
    @Published var dockHideSystemDock: Bool {
        didSet { defaults.set(dockHideSystemDock, forKey: "dockHideSystemDock") }
    }
    /// A theme with a dock of its own leaves the Mac's Dock in place instead (GitHub #20).
    @Published var dockUseMacDock: Bool {
        didSet { defaults.set(dockUseMacDock, forKey: "dockUseMacDock") }
    }
    /// Prototype: draw a theme-coloured border around the focused window of every app
    /// (via Accessibility, no SIP). See WindowBorderController.
    @Published var themeWindowBorders: Bool {
        didSet {
            defaults.set(themeWindowBorders, forKey: "themeWindowBorders")
            WindowBorderController.shared.update()
        }
    }
    /// Experiment: a Platinum or Luna title bar over every real window (Mac OS 9 and Windows
    /// XP themes). See TitleBarOverlayController.
    @Published var themeTitleBars: Bool {
        didSet {
            defaults.set(themeTitleBars, forKey: "themeTitleBars")
            WindowBorderController.shared.update()   // restyles the borders square, then the bars
        }
    }
    /// Moving a window under the title bars: "era" (an outline where the era dragged one),
    /// "outline" (always an outline; while a window moves by its own title bar the bars and
    /// borders step aside for it, so nothing trails behind), "live" (the window itself, always).
    @Published var titleBarDragMode: String {
        didSet { defaults.set(titleBarDragMode, forKey: "titleBarDragMode") }
    }
    /// Atari TOS's desktop resolution: "original" (two points a Falcon pixel) or "half".
    @Published var gemResolution: String {
        didSet {
            defaults.set(gemResolution, forKey: "gemResolution")
            if gemResolution != oldValue { GEMDesktopController.shared.resolutionChanged() }
        }
    }
    /// Match Firefox (Lastenheft 59): Firefox takes the theme's colours through RetroMac's add-on
    /// and gets no RetroMac title bar. Works without Accessibility.
    @Published var matchFirefox: Bool {
        didSet { defaults.set(matchFirefox, forKey: "matchFirefox"); if matchFirefox != oldValue { FirefoxMatch.shared.settingChanged() } }
    }
    /// Bundle identifiers whose windows keep their native title bar.
    @Published var themeTitleBarsExcludedApps: [String] {
        didSet {
            defaults.set(themeTitleBarsExcludedApps, forKey: "themeTitleBarsExcludedApps")
            TitleBarOverlayController.shared.update()
        }
    }
    /// Chosen Windows 98 Plus! scheme ("" = default Windows 98). See Win98Scheme / applyWin98PlusVariant.
    @Published var win98Scheme: String {
        didSet { defaults.set(win98Scheme, forKey: "win98Scheme") }
    }
    /// Paint a solid strip of menu-bar height into the top of the theme wallpaper. macOS gives
    /// no way to colour the menu bar, but it is translucent over the desktop picture — and the
    /// wallpaper is something RetroMac already owns and pre-renders per screen.
    ///
    /// Defaults to on. A Mac era whose menu bar is plainly the wrong one is the first thing the
    /// eye lands on, so this is not really an extra: it is part of the theme being right.
    @Published var menuBarTint: Bool {
        didSet { defaults.set(menuBarTint, forKey: "menuBarTint") }
    }
    /// The Mac themes with a menu bar of their own draw it over the Mac's, status items included
    /// (ClassicMenuBarProfile). Off keeps the Mac's bar, with the tint above (GitHub #17).
    @Published var themeMenuBar: Bool {
        didSet {
            defaults.set(themeMenuBar, forKey: "themeMenuBar")
            ClassicMenuBarController.shared.update()
            SETIController.shared.updateTelescope()   // from the theme's bar into the Mac's, or back
        }
    }
    /// Live Wallpaper reaches past the wallpaper and onto the dock and the desktop icons.
    ///
    /// Only meaningful while `shaderWallpaperOnly` is on: it is the second rung of that feature,
    /// not a feature of its own. The wallpaper is filtered live in its own window; the dock and
    /// the icons cannot join that window, so they get the same shader baked into their pixels
    /// instead. Application windows are never touched either way.
    ///
    /// Off by default: it costs a Metal pass per redraw of the dock.
    @Published var liveWallpaperPlus: Bool {
        didSet { defaults.set(liveWallpaperPlus, forKey: "liveWallpaperPlus") }
    }
    /// Which messenger sits in the Windows 95/98/Me system tray: "msn" or "icq".
    ///
    /// Both were there in that era and neither is more correct than the other — ICQ arrived in
    /// 1996 and MSN Messenger in 1999, so for the Windows 95 desktop the flower is if anything
    /// the more period one. The default stays MSN because that is what the tray has shown until
    /// now, and a setting should not rearrange somebody's taskbar on its own.
    @Published var trayMessenger: String {
        didSet { defaults.set(trayMessenger, forKey: "trayMessenger") }
    }
    /// Windows 95 as a Pentium 120 with 16 MB, IDE disk, S3 Trio64 and a 15″ Trinitron (Lastenheft 63). Off by default.
    @Published var win95HardwareSim: Bool {
        didSet { defaults.set(win95HardwareSim, forKey: "win95HardwareSim"); if win95HardwareSim != oldValue { P120.shared.refresh() } }
    }
    /// The Windows Gaming PC 99's hardware where it is not the theme's own, by the names of `PC` in
    /// Widgets/Sandra/hardware.js. SiSoft Sandra, Norton Utilities and Regedit report it.
    /// Windows 95's simulated PC: "cpu", "ram", "disk" and "gpu" ids of `Win95PC`; missing ones are the Pentium 120's.
    @Published var win95Hardware: [String: String] {
        didSet { defaults.set(win95Hardware, forKey: "win95Hardware"); if win95Hardware != oldValue { P120.shared.refresh() } }
    }
    @Published var gamingPCHardware: [String: String] {
        didSet { defaults.set(gamingPCHardware, forKey: "gamingPCHardware"); if gamingPCHardware != oldValue { SandraController.reload() } }
    }
    @Published var hideMenuBar: Bool {
        didSet {
            defaults.set(hideMenuBar, forKey: "hideMenuBar")
            if hideMenuBar { SystemUIHelper.setMenuBarAutoHide(true) } else { SystemUIHelper.restoreMenuBarAutoHide() }
            ClassicMenuBarController.shared.update()   // its bar sits on the Mac's and goes with it
            RainbowAppleController.shared.update()   // apple cover depends on menu-bar visibility
        }
    }
    /// Menu-bar Apple cover style: 0 = off, 1 = rainbow, 2 = aqua blue.
    @Published var menuBarAppleStyle: Int {
        didSet {
            defaults.set(menuBarAppleStyle, forKey: "menuBarAppleStyle")
            RainbowAppleController.shared.update()
        }
    }
    @Published var hideDesktopIcons: Bool {
        didSet {
            defaults.set(hideDesktopIcons, forKey: "hideDesktopIcons")
            // For themes without a desktop source of their own; a chosen one stays as it is.
            if activeDesktopSource == nil { SystemUIHelper.setDesktopIconsHidden(hideDesktopIcons) }
        }
    }
    /// Settings ▸ Shader: only while the shader runs. They write nothing a theme has chosen
    /// (`ShaderHiding` works out what holds without them once the shader is off).
    @Published var shaderHidesMenuBar: Bool {
        didSet { defaults.set(shaderHidesMenuBar, forKey: "shaderHidesMenuBar"); ShaderHiding.update() }
    }
    @Published var shaderHidesDesktopIcons: Bool {
        didSet { defaults.set(shaderHidesDesktopIcons, forKey: "shaderHidesDesktopIcons"); ShaderHiding.update() }
    }
    /// What lies on the desktop under a theme: RetroMac's drawn one, or the Finder's. Never both.
    enum DesktopSource: String { case widgets, finder }
    /// "Complete the look": the choice per theme (stable id → `DesktopSource`). Absent: the
    /// theme's icons and `hideDesktopIcons` decide, as they did before there was a choice.
    @Published var themeDesktopSource: [String: String] {
        didSet { defaults.set(themeDesktopSource, forKey: "themeDesktopSource") }
    }
    /// The source chosen for the theme that is on; nil while none was chosen, or under "Dock only".
    var activeDesktopSource: DesktopSource? {
        // Not `dockEnabled`: the dock starts while that is still being set.
        guard !dockOnly, let id = ThemeManager.shared.activeTheme?.stableID else { return nil }
        return themeDesktopSource[id].flatMap(DesktopSource.init(rawValue:))
    }
    @Published var dockHotkeyCode: UInt32 {
        didSet { defaults.set(dockHotkeyCode, forKey: "dockHotkeyCode") }
    }
    @Published var dockHotkeyModifiers: UInt32 {
        didSet { defaults.set(dockHotkeyModifiers, forKey: "dockHotkeyModifiers") }
    }
    @Published var dockTransparency: Float {
        didSet { defaults.set(dockTransparency, forKey: "dockTransparency") }
    }
    @Published var dockTheme: String {
        didSet { defaults.set(dockTheme, forKey: "dockTheme") }
    }
    @Published var dockShowRunningApps: Bool {
        didSet { defaults.set(dockShowRunningApps, forKey: "dockShowRunningApps") }
    }
    /// Maiks Favourite: show the Downloads folder (with file fan) in the dock.
    @Published var dockShowApplications: Bool {
        didSet { defaults.set(dockShowApplications, forKey: "dockShowApplications") }
    }
    /// Unread counts on dock icons, in the themes whose system had them (see DockBadges).
    @Published var dockBadges: Bool {
        didSet {
            defaults.set(dockBadges, forKey: "dockBadges")
            DockBadges.shared.poll()
            NotificationCenter.default.post(name: .dockBadgesChanged, object: nil)
        }
    }
    /// Mac OS X 10.6 and later: a minimised window goes into its app's icon, not into a tile
    /// of its own beside the Trash. Off, as the system shipped it.
    @Published var dockMinimizeIntoAppIcon: Bool {
        didSet { defaults.set(dockMinimizeIntoAppIcon, forKey: "dockMinimizeIntoAppIcon") }
    }
    @Published var dockShowDownloads: Bool {
        didSet {
            defaults.set(dockShowDownloads, forKey: "dockShowDownloads")
            NotificationCenter.default.post(name: .deskbarSettingsChanged, object: nil)
        }
    }
    /// Icon scales are stored PER THEME (`loadIconScales(forTheme:)` is called on every
    /// theme switch), so each theme remembers its own dock/desktop sizes.
    private var iconScaleTheme = ""
    private var suppressIconScaleSave = false
    private func iconScaleKey(_ kind: String, _ theme: String? = nil) -> String {
        let name = theme ?? iconScaleTheme
        return "iconScale_\(kind)_\(name.isEmpty ? "default" : name)"
    }
    @Published var dockIconScale: Float {
        didSet { if !suppressIconScaleSave { defaults.set(dockIconScale, forKey: iconScaleKey("dock")) } }
    }
    /// Independent desktop-icon/widget size. Ignored while linked (then desktop icons
    /// follow dockIconScale); used once the user unlocks the second slider.
    @Published var desktopIconScale: Float {
        didSet { if !suppressIconScaleSave { defaults.set(desktopIconScale, forKey: iconScaleKey("desktop")) } }
    }
    /// When true (default) the desktop-icon slider tracks the dock slider.
    @Published var desktopIconScaleLinked: Bool {
        didSet { if !suppressIconScaleSave { defaults.set(desktopIconScaleLinked, forKey: iconScaleKey("linked")) } }
    }
    /// The three sizes of the classic Windows taskbar (Audit 30): one Windows pixel is 1, 1.25 or
    /// 1.5 points, for the taskbar, the Start menu and (while linked) the desktop alike.
    enum TaskbarSize: Float, CaseIterable {
        case original = 1.0, standard = 1.25, large = 1.5
        var title: String {
            switch self { case .original: return "Original"; case .standard: return "Standard"; case .large: return "Large" }
        }
        /// The step a stored scale stands for; nil for a size of its own, such as 120 %.
        static func step(for scale: Float) -> TaskbarSize? { allCases.first { abs($0.rawValue - scale) < 0.01 } }
        /// The size a theme opens with: a stored step, else Standard (never an old size of its own).
        static func initial(stored: Float?) -> Float { stored.flatMap { step(for: $0) }?.rawValue ?? standard.rawValue }
    }

    /// Effective desktop-icon multiplier: the dock slider while linked, else its own.
    var effectiveDesktopIconScale: Float { desktopIconScaleLinked ? dockIconScale : desktopIconScale }

    /// Load the icon scales saved for `name` (falling back to the legacy global value, then
    /// 1.0). Suppresses the per-theme save while loading so it doesn't echo back.
    /// `sizeSteps` (95 to 2000): only a stored step counts, else Standard (Maik, 5 December 2026);
    /// 2000 came later and keeps a size picked with its old slider (Audit 52).
    func loadIconScales(forTheme name: String, sizeSteps: Bool = false) {
        let s = iconScales(forTheme: name, sizeSteps: sizeSteps)
        iconScaleTheme = name
        suppressIconScaleSave = true
        dockIconScale = s.dock
        desktopIconScale = s.desktop
        desktopIconScaleLinked = s.linked
        suppressIconScaleSave = false
    }

    struct IconScales: Equatable { var dock: Float, desktop: Float, linked: Bool }
    /// What `loadIconScales` would load, for a theme that need not be on.
    func iconScales(forTheme name: String, sizeSteps: Bool) -> IconScales {
        let stored = defaults.object(forKey: iconScaleKey("dock", name)) as? Float
        return IconScales(dock: sizeSteps ? (name == "com.retromac.microsoft.windows2000" ? stored : nil) ?? TaskbarSize.initial(stored: stored) : stored ?? defaults.object(forKey: "dockIconScale") as? Float ?? 1,
                          desktop: defaults.object(forKey: iconScaleKey("desktop", name)) as? Float ?? defaults.object(forKey: "desktopIconScale") as? Float ?? 1,
                          linked: defaults.object(forKey: iconScaleKey("linked", name)) as? Bool ?? true)
    }
    /// The theme that is on changes at once; another finds them when it comes on.
    func setIconScales(_ s: IconScales, forTheme name: String) {
        guard name != iconScaleTheme else {
            if desktopIconScaleLinked != s.linked { desktopIconScaleLinked = s.linked }
            if desktopIconScale != s.desktop { desktopIconScale = s.desktop }
            if dockIconScale != s.dock { dockIconScale = s.dock }
            return
        }
        defaults.set(s.dock, forKey: iconScaleKey("dock", name))
        defaults.set(s.desktop, forKey: iconScaleKey("desktop", name))
        defaults.set(s.linked, forKey: iconScaleKey("linked", name))
    }
    /// Stable identity of the pinned dock display (empty = follow the primary). Display IDs are
    /// reassigned across reboots and cable swaps, so the UUID is what gets persisted.
    @Published var dockTargetDisplayUUID: String {
        didSet { defaults.set(dockTargetDisplayUUID, forKey: "dockTargetDisplayUUID") }
    }
    @Published var dockTargetDisplayID: CGDirectDisplayID {
        didSet { defaults.set(dockTargetDisplayID, forKey: "dockTargetDisplayID") }
    }
    @Published var dockMagnification: Bool {
        didSet { defaults.set(dockMagnification, forKey: "dockMagnification") }
    }
    @Published var dockAutoHide: Bool {
        didSet { defaults.set(dockAutoHide, forKey: "dockAutoHide") }
    }
    @Published var dockFix: Bool {
        didSet { defaults.set(dockFix, forKey: "dockFix") }
    }
    @Published var applySystemIcons: Bool {
        didSet { defaults.set(applySystemIcons, forKey: "applySystemIcons") }
    }

    // Virtual Camera — capture source. Empty = automatic (first physical camera).
    // Holds an AVCaptureDevice.uniqueID so a specific camera (e.g. iPhone
    // Continuity Camera) can be pinned even when other webcams are attached.
    @Published var cameraSourceID: String {
        didSet { defaults.set(cameraSourceID, forKey: "cameraSourceID") }
    }

    // Virtual Camera — Lower Third
    @Published var lowerThirdEnabled: Bool {
        didSet { defaults.set(lowerThirdEnabled, forKey: "lowerThirdEnabled") }
    }
    @Published var lowerThirdName: String {
        didSet { defaults.set(lowerThirdName, forKey: "lowerThirdName") }
    }
    @Published var lowerThirdTitle: String {
        didSet { defaults.set(lowerThirdTitle, forKey: "lowerThirdTitle") }
    }
    @Published var lowerThirdStyle: String {
        didSet { defaults.set(lowerThirdStyle, forKey: "lowerThirdStyle") }
    }
    /// Custom accent colour (hex "#RRGGBB"); empty = the style's default (gold / red).
    @Published var lowerThirdAccentHex: String {
        didSet { defaults.set(lowerThirdAccentHex, forKey: "lowerThirdAccentHex") }
    }
    /// Optional social handle line, e.g. "@maik".
    @Published var lowerThirdHandle: String {
        didSet { defaults.set(lowerThirdHandle, forKey: "lowerThirdHandle") }
    }
    /// Optional logo image path drawn at the right of the lower third.
    @Published var lowerThirdLogoPath: String {
        didSet { defaults.set(lowerThirdLogoPath, forKey: "lowerThirdLogoPath") }
    }

    // Webcam scenes (Creator/Streamer wedge) — user-saved looks; built-ins live in code.
    @Published var cameraScenes: [CameraScene] {
        didSet {
            if let data = try? JSONEncoder().encode(cameraScenes) {
                defaults.set(data, forKey: "cameraScenes")
            }
        }
    }
    @Published var activeCameraSceneID: String {
        didSet { defaults.set(activeCameraSceneID, forKey: "activeCameraSceneID") }
    }
    /// Show the floating scene switcher while the virtual camera is running.
    @Published var quickSwitchEnabled: Bool {
        didSet {
            defaults.set(quickSwitchEnabled, forKey: "quickSwitchEnabled")
            QuickSwitchController.shared.refreshVisibility()
        }
    }

    // Games — Doom
    @Published var doomWadFolder: String {
        didSet { defaults.set(doomWadFolder, forKey: "doomWadFolder") }
    }
    /// Single global switch for the CRT look across all bundled PC games (replaces the old
    /// per-game CRT/VHS/Warp toggles). Drives the GZDoom/Raze SH_CRTEnable shader pass.
    @Published var gamesCRTEnabled: Bool {
        didSet { defaults.set(gamesCRTEnabled, forKey: "gamesCRTEnabled") }
    }
    @Published var doomWindowWidth: Int {
        didSet { defaults.set(doomWindowWidth, forKey: "doomWindowWidth") }
    }
    @Published var doomWindowHeight: Int {
        didSet { defaults.set(doomWindowHeight, forKey: "doomWindowHeight") }
    }

    // Games — Warcraft I + II (bundled Stratagus engine, user-supplied game data)
    /// Folder holding the user's own Warcraft data. Either a raw game installation (which
    /// `wartool` extracts) or an already-extracted data folder — see `WarcraftGame`.
    @Published var warcraft2DataFolder: String {
        didSet { defaults.set(warcraft2DataFolder, forKey: "warcraft2DataFolder") }
    }
    @Published var warcraft1DataFolder: String {
        didSet { defaults.set(warcraft1DataFolder, forKey: "warcraft1DataFolder") }
    }
    /// Which CRT preset RetroMac lays over the Warcraft window.
    /// "" = follow the app's current/default preset, "off" = no shader, else a preset id.
    @Published var warcraftPresetID: String {
        didSet { defaults.set(warcraftPresetID, forKey: "warcraftPresetID") }
    }

    // Games — Duke Nukem 3D (Raze)
    @Published var razeGrpFolder: String {
        didSet { defaults.set(razeGrpFolder, forKey: "razeGrpFolder") }
    }
    @Published var razeWindowWidth: Int {
        didSet { defaults.set(razeWindowWidth, forKey: "razeWindowWidth") }
    }
    @Published var razeWindowHeight: Int {
        didSet { defaults.set(razeWindowHeight, forKey: "razeWindowHeight") }
    }

    // Games — Quake 1 & 2 (vkQuake / Yamagi Quake II + Lite overlay shader)
    @Published var quakeBasePath: String {
        didSet { defaults.set(quakeBasePath, forKey: "quakeBasePath") }
    }
    @Published var quake2BasePath: String {
        didSet { defaults.set(quake2BasePath, forKey: "quake2BasePath") }
    }
    @Published var quakeLitePreset: String {
        didSet { defaults.set(quakeLitePreset, forKey: "quakeLitePreset") }
    }
    @Published var quake2LitePreset: String {
        didSet { defaults.set(quake2LitePreset, forKey: "quake2LitePreset") }
    }

    // Bloom (MPS-based post-process glow)
    @Published var bloomEnabled: Bool {
        didSet { defaults.set(bloomEnabled, forKey: "bloomEnabled") }
    }
    @Published var bloomIntensity: Float {
        didSet { defaults.set(bloomIntensity, forKey: "bloomIntensity") }
    }
    /// Phosphor afterglow (0 = off, 1 = maximum). Handled by the renderer, not a shader preset:
    /// persistence needs the previous frame, which a single-pass shader cannot see.
    @Published var phosphorPersistence: Float {
        didSet { defaults.set(phosphorPersistence, forKey: "phosphorPersistence") }
    }
    @Published var bloomRadius: Float {
        didSet { defaults.set(bloomRadius, forKey: "bloomRadius") }
    }

    // Retro Viewport
    @Published var viewportPreset: String {
        didSet { defaults.set(viewportPreset, forKey: "viewportPreset") }
    }

    /// When true, the desktop effect renders ONLY on the wallpaper (animated, beneath icons and
    /// windows, no screen recording) instead of over the whole screen. Default false = whole screen.
    @Published var shaderWallpaperOnly: Bool {
        didSet {
            defaults.set(shaderWallpaperOnly, forKey: "shaderWallpaperOnly")
            NotificationCenter.default.post(name: .shaderScopeChanged, object: nil)
        }
    }

    // Settings Redesign — tab persistence
    @Published var lastSettingsTab: String {
        didSet { defaults.set(lastSettingsTab, forKey: "lastSettingsTab") }
    }
    /// Settings' sidebar as symbols alone (56 pt), on every page and after a restart. Folded until
    /// its own button unfolds it; nothing else does.
    @Published var settingsSidebarCollapsed: Bool {
        didSet { defaults.set(settingsSidebarCollapsed, forKey: "settingsSidebarCollapsed") }
    }
    /// The unfolded sidebar's "Features" group, closed.
    @Published var settingsFeaturesClosed: Bool {
        didSet { defaults.set(settingsFeaturesClosed, forKey: "settingsFeaturesClosed") }
    }

    @Published var menuBarToggleHotkeyCode: UInt32 {
        didSet { defaults.set(menuBarToggleHotkeyCode, forKey: "menuBarToggleHotkeyCode") }
    }
    @Published var menuBarToggleHotkeyModifiers: UInt32 {
        didSet { defaults.set(menuBarToggleHotkeyModifiers, forKey: "menuBarToggleHotkeyModifiers") }
    }
    @Published var screenshotHotkeyCode: UInt32 {
        didSet { defaults.set(screenshotHotkeyCode, forKey: "screenshotHotkeyCode") }
    }
    @Published var screenshotHotkeyModifiers: UInt32 {
        didSet { defaults.set(screenshotHotkeyModifiers, forKey: "screenshotHotkeyModifiers") }
    }
    /// Ctrl+F12 by default. The original was plain F12, but on a modern Mac that key is usually
    /// volume, so the default carries a modifier; it is freely rebindable like the others.
    @Published var dashboardHotkeyCode: UInt32 {
        didSet { defaults.set(dashboardHotkeyCode, forKey: "dashboardHotkeyCode") }
    }
    @Published var dashboardHotkeyModifiers: UInt32 {
        didSet { defaults.set(dashboardHotkeyModifiers, forKey: "dashboardHotkeyModifiers") }
    }
    /// Ctrl+F9 and Ctrl+F10 by default. 10.6 used bare F9/F10, but those are media keys on a
    /// modern Mac unless the function-key setting is flipped, so the defaults carry a modifier.
    @Published var exposeHotkeyCode: UInt32 {
        didSet { defaults.set(exposeHotkeyCode, forKey: "exposeHotkeyCode") }
    }
    @Published var exposeHotkeyModifiers: UInt32 {
        didSet { defaults.set(exposeHotkeyModifiers, forKey: "exposeHotkeyModifiers") }
    }
    @Published var exposeAppHotkeyCode: UInt32 {
        didSet { defaults.set(exposeAppHotkeyCode, forKey: "exposeAppHotkeyCode") }
    }
    @Published var exposeAppHotkeyModifiers: UInt32 {
        didSet { defaults.set(exposeAppHotkeyModifiers, forKey: "exposeAppHotkeyModifiers") }
    }
    /// The old F11: every app out of the way, the desktop bare; again brings them back. ⌃F11.
    @Published var exposeDesktopHotkeyCode: UInt32 {
        didSet { defaults.set(exposeDesktopHotkeyCode, forKey: "exposeDesktopHotkeyCode") }
    }
    @Published var exposeDesktopHotkeyModifiers: UInt32 {
        didSet { defaults.set(exposeDesktopHotkeyModifiers, forKey: "exposeDesktopHotkeyModifiers") }
    }
    /// Keyboard access (3.0): the theme's main menu — Start, Apple, Be, Workspace, Launch, the
    /// NeXT menu, the Toolchest. ⌃Esc by default, the shortcut Windows itself opens Start with.
    @Published var launcherHotkeyCode: UInt32 {
        didSet { defaults.set(launcherHotkeyCode, forKey: "launcherHotkeyCode") }
    }
    @Published var launcherHotkeyModifiers: UInt32 {
        didSet { defaults.set(launcherHotkeyModifiers, forKey: "launcherHotkeyModifiers") }
    }
    /// Into the dock, taskbar or panel with the arrow keys: ⌃⇧Esc by default.
    @Published var dockFocusHotkeyCode: UInt32 {
        didSet { defaults.set(dockFocusHotkeyCode, forKey: "dockFocusHotkeyCode") }
    }
    @Published var dockFocusHotkeyModifiers: UInt32 {
        didSet { defaults.set(dockFocusHotkeyModifiers, forKey: "dockFocusHotkeyModifiers") }
    }
    private var retroMacHotkeys: [(UInt32, UInt32)] {
        [(hotkeyCode, hotkeyModifiers), (screenshotHotkeyCode, screenshotHotkeyModifiers),
         (menuBarToggleHotkeyCode, menuBarToggleHotkeyModifiers), (dashboardHotkeyCode, dashboardHotkeyModifiers),
         (exposeHotkeyCode, exposeHotkeyModifiers), (exposeAppHotkeyCode, exposeAppHotkeyModifiers),
         (exposeDesktopHotkeyCode, exposeDesktopHotkeyModifiers),
         (launcherHotkeyCode, launcherHotkeyModifiers), (dockFocusHotkeyCode, dockFocusHotkeyModifiers)]
    }
    /// Whether one of RetroMac's own hotkeys already uses this combination.
    func isRetroMacHotkey(code: UInt32, modifiers: UInt32) -> Bool {
        retroMacHotkeys.contains { $0.0 == code && $0.1 == modifiers && modifiers != 0 }
    }
    /// Whether a combination is taken by another of RetroMac's shortcuts than the one being
    /// set: the global ones, Rescue Desktop and the switcher (either way round).
    func isHotkeyTaken(code: UInt32, modifiers: UInt32, byOtherThan own: (UInt32, UInt32)) -> Bool {
        guard modifiers != 0 else { return false }
        let others = retroMacHotkeys + [(rescueHotkeyCode, rescueHotkeyModifiers), (switcherHotkeyCode, switcherHotkeyModifiers),
                                        (switcherHotkeyCode, switcherHotkeyModifiers == 0 ? 0 : switcherHotkeyModifiers | 0x0200)]
        return others.filter { $0.0 == code && $0.1 == modifiers }.count > (own == (code, modifiers) ? 1 : 0)
    }

    /// Rescue Desktop (Lastenheft 3.0, RET-01): ⌃⌥⌘R by default.
    /// Detailed lines in About ▸ Diagnostics (the dock's show/hide decisions and the like). Off
    /// by default: they are for tracking down a problem, not for every day.
    @Published var debugLogging: Bool {
        didSet { defaults.set(debugLogging, forKey: "debugLogging") }
    }
    /// The theme only on the Spaces in `themeSpaces` (their uuids), plain macOS on the others.
    @Published var themeOnChosenSpaces: Bool {
        didSet { defaults.set(themeOnChosenSpaces, forKey: "themeOnChosenSpaces"); ThemeSpaces.shared.evaluate(); AppDelegate.shared?.refreshStatusMenu() }
    }
    @Published var themeSpaces: [String] {
        didSet { defaults.set(themeSpaces, forKey: "themeSpaces"); ThemeSpaces.shared.evaluate(); AppDelegate.shared?.refreshStatusMenu() }
    }
    /// The report after Rescue Desktop. Turned off with its "Don't show this again"; a rescue
    /// that fails or needs a permission still shows it.
    @Published var rescueReportShown: Bool {
        didSet { defaults.set(rescueReportShown, forKey: "rescueReportShown") }
    }
    @Published var rescueHotkeyCode: UInt32 {
        didSet { defaults.set(rescueHotkeyCode, forKey: "rescueHotkeyCode") }
    }
    @Published var rescueHotkeyModifiers: UInt32 {
        didSet { defaults.set(rescueHotkeyModifiers, forKey: "rescueHotkeyModifiers") }
    }
    /// The historic window switcher (Lastenheft 3.0, SW-03): ⌃⌥Tab by default, Shift the other way.
    @Published var switcherHotkeyCode: UInt32 {
        didSet { defaults.set(switcherHotkeyCode, forKey: "switcherHotkeyCode") }
    }
    @Published var switcherHotkeyModifiers: UInt32 {
        didSet { defaults.set(switcherHotkeyModifiers, forKey: "switcherHotkeyModifiers") }
    }
    /// Theme ids in which the switcher is turned off; on everywhere it exists by default.
    @Published var switcherOffThemes: [String] {
        didSet { defaults.set(switcherOffThemes, forKey: "switcherOffThemes") }
    }
    /// Boot Phases, for every theme that has no choice of its own.
    @Published var bootPhaseMode: BootPhaseMode {
        didSet { defaults.set(bootPhaseMode.rawValue, forKey: "bootPhaseMode") }
    }
    /// Per-theme Boot Phases (stable id → `BootPhaseMode` raw value). Absent = the global choice.
    @Published var themeBootPhase: [String: String] {
        didSet { defaults.set(themeBootPhase, forKey: "themeBootPhase") }
    }
    // MARK: - Retro Crashes

    /// "authentic" (rare, plausible) or "party" (manual triggers, countdowns, demos).
    @Published var crashMode: String {
        didSet { defaults.set(crashMode, forKey: "crashMode") }
    }
    /// off / veryRare / rare / authentic / chaotic / manual. Off by default, deliberately:
    /// nobody should meet their first simulated blue screen without having asked for it.
    @Published var crashIntensity: String {
        didSet { defaults.set(crashIntensity, forKey: "crashIntensity") }
    }
    /// Scenario ids the user switched off, by id.
    @Published var crashDisabledScenarios: [String] {
        didSet { defaults.set(crashDisabledScenarios, forKey: "crashDisabledScenarios") }
    }
    /// Party mode: seconds of warning before the crash. 0 = immediately.
    @Published var crashCountdown: Int {
        didSet { defaults.set(crashCountdown, forKey: "crashCountdown") }
    }
    /// The failing-drive sound during the freeze. Synthesised, not sampled.
    @Published var crashSoundEnabled: Bool {
        didSet { defaults.set(crashSoundEnabled, forKey: "crashSoundEnabled") }
    }

    /// A tap of the left Command key opens the Start menu (`StartKeyTap`).
    @Published var startMenuCommandTap: Bool {
        didSet { defaults.set(startMenuCommandTap, forKey: "startMenuCommandTap"); StartKeyTap.shared.update() }
    }

    /// Windows 7: Aero Snap, Aero Shake and Aero Peek (`Win7Aero.swift`).
    @Published var win7Snap: Bool { didSet { defaults.set(win7Snap, forKey: "win7Snap"); AeroSnap.shared.update() } }
    @Published var win7Shake: Bool { didSet { defaults.set(win7Shake, forKey: "win7Shake"); AeroSnap.shared.update() } }
    @Published var win7Peek: Bool { didSet { defaults.set(win7Peek, forKey: "win7Peek") } }

    /// Settings ▸ Sounds: keyboard, drive and fan.
    @Published var sounds: SoundPrefs {
        didSet {
            if let data = try? JSONEncoder().encode(sounds) { defaults.set(data, forKey: "sounds") }
        }
    }
    /// The simulated BIOS setup's settings (Boot Phases ▸ Firmware).
    @Published var bios: BIOSPrefs {
        didSet {
            if let data = try? JSONEncoder().encode(bios) { defaults.set(data, forKey: "bios") }
        }
    }
    /// Settings ▸ Features ▸ Desktop companion: the sheep or an Office assistant, and its jobs.
    @Published var companion: CompanionPrefs {
        didSet {
            // Remember who was on, so the flyout can bring them back after Hide.
            if companion.character != "off", companion.lastCharacter != companion.character { companion.lastCharacter = companion.character }
            if let data = try? JSONEncoder().encode(companion) { defaults.set(data, forKey: "companion") }
            guard companion != oldValue else { return }
            CompanionController.shared.apply()
            DesktopPetController.shared.applyForCurrentTheme()
        }
    }
    /// The SETI@home Classic simulation (Settings ▸ Features ▸ Screensaver).
    @Published var seti: SETIPrefs {
        didSet {
            if let data = try? JSONEncoder().encode(seti) { defaults.set(data, forKey: "seti") }
        }
    }
    /// The red "simulated crash" badge. On by default and deliberately hard to argue with:
    /// somebody walking past the desk should not think the machine has died.
    @Published var crashShowBadge: Bool {
        didSet { defaults.set(crashShowBadge, forKey: "crashShowBadge") }
    }
    /// The slow build-up: the pointer starts lagging and the drive starts working before the
    /// error appears. Off makes a crash a single screen instead of a scene.
    @Published var crashFullSequence: Bool {
        didSet { defaults.set(crashFullSequence, forKey: "crashFullSequence") }
    }
    /// Corrupt the frozen desktop before the error — torn bands, colour separation, blocks of
    /// stale video memory.
    @Published var crashGlitches: Bool {
        didSet { defaults.set(crashGlitches, forKey: "crashGlitches") }
    }
    /// How a text-mode screen fills the display: "fill" stretches it edge to edge, "4:3" keeps
    /// the shape of the monitor of the day at full height. Never a black frame all round — a
    /// blue screen was the whole screen.
    @Published var crashPictureRatio: String {
        didSet { defaults.set(crashPictureRatio, forKey: "crashPictureRatio") }
    }
    /// When the last simulated crash ran, and how many have run today. Persisted so relaunching
    /// cannot be used — or happen by accident — as a way around the daily budget.
    @Published var crashLastFiredAt: Double {
        didSet { defaults.set(crashLastFiredAt, forKey: "crashLastFiredAt") }
    }
    @Published var crashesToday: Int {
        didSet { defaults.set(crashesToday, forKey: "crashesToday") }
    }
    @Published var crashBudgetDay: Double {
        didSet { defaults.set(crashBudgetDay, forKey: "crashBudgetDay") }
    }
    /// After a simulated restart, sometimes the machine does not come straight back: a disk
    /// check, a missing NTLDR, a sad Mac, before the boot screen.
    @Published var crashBootFailures: Bool {
        didSet { defaults.set(crashBootFailures, forKey: "crashBootFailures") }
    }
    /// The mild moments between the failures: the beach ball, the hourglass, a picture that
    /// rolls for a second. On their own clock, more often than the crashes.
    @Published var crashMoments: Bool {
        didSet { defaults.set(crashMoments, forKey: "crashMoments") }
    }
    @Published var crashMomentLastFiredAt: Double {
        didSet { defaults.set(crashMomentLastFiredAt, forKey: "crashMomentLastFiredAt") }
    }

    /// Screensaver master switch.
    @Published var screensaverEnabled: Bool {
        didSet { defaults.set(screensaverEnabled, forKey: "screensaverEnabled") }
    }
    /// Idle minutes before the screensaver starts.
    @Published var screensaverIdleMinutes: Int {
        didSet { defaults.set(screensaverIdleMinutes, forKey: "screensaverIdleMinutes") }
    }
    /// Per-theme chosen screensaver id (overrides the theme's default). "none" disables it.
    @Published var themeScreensaverOverrides: [String: String] {
        didSet { defaults.set(themeScreensaverOverrides, forKey: "themeScreensaverOverrides") }
    }

    // Settings Redesign — per-app rules with reason
    struct PerAppRule: Codable, Equatable {
        var presetID: String   // empty string = "None — overlay off"
        var reason: String?
    }
    @Published var perAppRules: [String: PerAppRule] {
        didSet {
            if let data = try? JSONEncoder().encode(perAppRules) {
                defaults.set(data, forKey: "perAppRules")
            }
        }
    }

    var customPresetsDirectory: URL { presetsDir }

    static let defaultHotkeyCode = UInt32(kVK_ANSI_R)
    static let defaultHotkeyModifiers = UInt32(cmdKey | shiftKey)

    /// `defaults` is the standard store; the migration test hands in a store of its own.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // MUST be the first thing here: it rewrites the theme-keyed defaults from display name to
        // stable id, and everything below reads those defaults. Running it later would mean
        // assigning through the @Published setters instead — and writing `dockTheme` re-enters
        // DockController's sink, replaying the whole theme switch on every launch.
        ThemeIdentityMigration.runIfNeeded(defaults: defaults)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        presetsDir = appSupport.appendingPathComponent("RetroMac/Presets")
        try? FileManager.default.createDirectory(at: presetsDir, withIntermediateDirectories: true)

        defaultPreset = defaults.string(forKey: "defaultPreset") ?? "zfast-crt"
        defaultIntensity = defaults.object(forKey: "defaultIntensity") as? Float ?? 1.0
        vignetteIntensity = defaults.object(forKey: "vignetteIntensity") as? Float ?? 0.0
        hideSystemUI = defaults.bool(forKey: "hideSystemUI")
        launchAtLogin = defaults.bool(forKey: "launchAtLogin")
        enableOnLaunch = defaults.bool(forKey: "enableOnLaunch")
        hotkeyCode = defaults.object(forKey: "hotkeyCode") as? UInt32 ?? Self.defaultHotkeyCode
        hotkeyModifiers = defaults.object(forKey: "hotkeyModifiers") as? UInt32 ?? Self.defaultHotkeyModifiers
        // One-time migration of the old raw-id setting, resolved while that id still means what
        // the user picked. (Locals only — `self` is not fully initialized here yet.)
        if let stored = defaults.string(forKey: "targetDisplayUUID") {
            targetDisplayUUID = stored
        } else {
            let oldID = defaults.object(forKey: "targetDisplayID") as? CGDirectDisplayID ?? 0
            let migrated = (oldID == 0) ? "" : (NSScreen.screens.first { $0.displayID == oldID }?.displayUUID ?? "")
            targetDisplayUUID = migrated
            defaults.set(migrated, forKey: "targetDisplayUUID")
        }
        let profile = PerformanceProfile(rawValue: defaults.string(forKey: "performanceProfile") ?? "") ?? .balanced
        performanceProfile = profile
        lowLatencyMode = defaults.bool(forKey: "lowLatencyMode")
        halfResolution = defaults.object(forKey: "halfResolution") as? Bool ?? profile.halfResolution
        // The old "Low-latency mode" switch was a hidden 60 fps toggle. Fold it into the real
        // frame-rate setting once, so the choice is visible instead of implied by a switch name.
        let resolved = Self.resolveFPS(stored: defaults.object(forKey: "targetFPS") as? Int,
                                       lowLatency: defaults.bool(forKey: "lowLatencyMode"),
                                       userSet: defaults.bool(forKey: "targetFPSUserSet"),
                                       profileFPS: profile.targetFPS)
        targetFPS = resolved.fps
        targetFPSUserSet = resolved.userSet
        if defaults.bool(forKey: "lowLatencyMode") {
            defaults.set(resolved.fps, forKey: "targetFPS")
            defaults.set(resolved.userSet, forKey: "targetFPSUserSet")
            defaults.set(false, forKey: "lowLatencyMode")
        }
        stopOnSleep = defaults.object(forKey: "stopOnSleep") as? Bool ?? true
        resumeAfterSleep = defaults.bool(forKey: "resumeAfterSleep")
        resetOnWake = defaults.bool(forKey: "resetOnWake")
        perAppPresets = defaults.dictionary(forKey: "perAppPresets") as? [String: String] ?? [:]
        scanlineOverlayName = defaults.string(forKey: "scanlineOverlayName") ?? ""
        scanlineOverlayIntensity = defaults.object(forKey: "scanlineOverlayIntensity") as? Float ?? 0.5
        reflectionName = defaults.string(forKey: "reflectionName") ?? ""
        reflectionIntensity = defaults.object(forKey: "reflectionIntensity") as? Float ?? 0.3

        // Onboarding / Features
        onboardingComplete = defaults.bool(forKey: "onboardingComplete")
        hasSeenCoachMarks = defaults.bool(forKey: "hasSeenCoachMarks")
        lastSeenVersion = defaults.string(forKey: "lastSeenVersion") ?? ""
        coffeeAckDate = defaults.object(forKey: "coffeeAckDate") as? Date
        dockModeEnabled = defaults.object(forKey: "dockModeEnabled") as? Bool ?? false
        shaderOnThemeChange = defaults.object(forKey: "shaderOnThemeChange") as? Bool ?? false
        themeAdaptAppearance = defaults.object(forKey: "themeAdaptAppearance") as? Bool ?? true
        themeApplySystemTweaks = defaults.bool(forKey: "themeApplySystemTweaks")   // default false (opt-in)
        themeTerminalProfile = defaults.object(forKey: "themeTerminalProfile") as? Bool ?? true
        hideNotch = defaults.bool(forKey: "hideNotch")
        themeAdaptCursor = defaults.object(forKey: "themeAdaptCursor") as? Bool ?? true
        xpCursorSize = defaults.object(forKey: "xpCursorSize") as? Int ?? 0
        macos6UseDock = defaults.object(forKey: "macos6UseDock") as? Bool ?? false
        macos9UseDock = defaults.object(forKey: "macos9UseDock") as? Bool ?? false
        beosUseDock = defaults.object(forKey: "beosUseDock") as? Bool ?? false
        themeIncludeWidgets = defaults.object(forKey: "themeIncludeWidgets") as? Bool ?? false
        setupWizardComplete = defaults.bool(forKey: "setupWizardComplete")
        // Floating launcher defaults ON. One-time migration flips legacy installs
        // (earlier builds shipped it off / persisted false) so this update turns the
        // floating quick-access button on for everyone, once.
        if defaults.object(forKey: "floatingLauncherDefaultOnMigrated") == nil {
            defaults.set(true, forKey: "floatingLauncherEnabled")
            defaults.set(true, forKey: "floatingLauncherDefaultOnMigrated")
        }
        floatingLauncherEnabled = defaults.object(forKey: "floatingLauncherEnabled") as? Bool ?? true
        quickAccessSlots = defaults.stringArray(forKey: "quickAccessSlots") ?? []
        quickAccessTabs = defaults.dictionary(forKey: "quickAccessTabs") as? [String: [String]] ?? [:]
        quickAccessTab = defaults.string(forKey: "quickAccessTab") ?? "Apple"
        dockOnly = defaults.bool(forKey: "dockOnly")
        retroModeTheme = defaults.string(forKey: "retroModeTheme") ?? "Maiks Favourite"
        retroModeShader = defaults.string(forKey: "retroModeShader") ?? ""
        retroModeHideDock = defaults.object(forKey: "retroModeHideDock") as? Bool ?? true
        retroModeHideMenuBar = defaults.object(forKey: "retroModeHideMenuBar") as? Bool ?? true
        retroModeHideDesktopIcons = defaults.object(forKey: "retroModeHideDesktopIcons") as? Bool ?? true
        retroModeActivateShader = defaults.object(forKey: "retroModeActivateShader") as? Bool ?? true
        pacmanAnimationEnabled = defaults.object(forKey: "pacmanAnimationEnabled") as? Bool ?? true
        // Desktop pet (sheep) NEVER auto-starts: not on app launch, not on theme selection.
        // It only appears when the user explicitly runs sheep.exe (in-memory, not persisted).
        desktopPetEnabled = false
        pacmanClockMode = defaults.object(forKey: "pacmanClockMode") as? Bool ?? false
        classicMacModeActive = defaults.bool(forKey: "classicMacModeActive")
        slayerScale = defaults.object(forKey: "slayerScale") as? Double ?? 0.75
        slayerRunSpeed = defaults.object(forKey: "slayerRunSpeed") as? Double ?? 40
        slayerCombat = defaults.object(forKey: "slayerCombat") as? String ?? "Normal"
        slayerWeapon = defaults.object(forKey: "slayerWeapon") as? String ?? "Auto-cycle"
        slayerDirection = defaults.object(forKey: "slayerDirection") as? String ?? "Right"
        doomLaunchTarget = defaults.object(forKey: "doomLaunchTarget") as? String ?? ""
        clockUse24Hour = defaults.object(forKey: "clockUse24Hour") as? Bool ?? false

        // Per-theme preset overrides
        var overrides = defaults.dictionary(forKey: "themePresetOverrides") as? [String: String] ?? [:]
        var disabled  = defaults.dictionary(forKey: "themeShaderDisabled") as? [String: Bool] ?? [:]
        // One-shot: lift the old "" entries out of the preset map into the new flag. Anyone who
        // ever switched the shader off in the flyout has a "" for that theme, which also wiped
        // its preset — dropping the "" hands the theme's own defaultPreset back. Written straight
        // to defaults here because didSet does not run during init.
        if !defaults.bool(forKey: "didSplitThemeShaderOff") {
            for (k, v) in overrides where v.isEmpty {
                disabled[k] = true
                overrides[k] = nil
            }
            defaults.set(overrides, forKey: "themePresetOverrides")
            defaults.set(disabled, forKey: "themeShaderDisabled")
            defaults.set(true, forKey: "didSplitThemeShaderOff")
        }
        themePresetOverrides = overrides
        themeShaderDisabled = disabled
        themeOrientationOverrides = defaults.dictionary(forKey: "themeOrientationOverrides") as? [String: String] ?? [:]
        Self.keepWarpCenterAtBottom(defaults)
        themeDockPositionOverride = defaults.dictionary(forKey: "themeDockPositionOverride") as? [String: String] ?? [:]
        controlStripSide = defaults.string(forKey: "controlStripSide") ?? "left"
        controlStripOffsets = (defaults.dictionary(forKey: "controlStripOffsets") as? [String: Double]) ?? [:]
        controlStripCollapsed = defaults.bool(forKey: "controlStripCollapsed")
        controlStripVisibleWidth = defaults.double(forKey: "controlStripVisibleWidth")
        controlStripModuleOrder = defaults.stringArray(forKey: "controlStripModuleOrder") ?? []
        let scale = defaults.double(forKey: "controlStripScale")
        controlStripScale = scale >= 1 ? scale : 1.5
        themeDockAutoHide = defaults.dictionary(forKey: "themeDockAutoHide") as? [String: Bool] ?? [:]
        themeQuickLaunchHidden = defaults.dictionary(forKey: "themeQuickLaunchHidden") as? [String: Bool] ?? [:]
        themeWallpaperOverrides = defaults.dictionary(forKey: "themeWallpaperOverrides") as? [String: String] ?? [:]
        themeWallpaperPosition = defaults.dictionary(forKey: "themeWallpaperPosition") as? [String: String] ?? [:]
        themeCustomWallpaper = defaults.dictionary(forKey: "themeCustomWallpaper") as? [String: String] ?? [:]
        Self.migrateBootPhases(defaults)
        themeBootPhase = defaults.dictionary(forKey: "themeBootPhase") as? [String: String] ?? [:]
        screensaverEnabled = defaults.bool(forKey: "screensaverEnabled")
        screensaverIdleMinutes = defaults.object(forKey: "screensaverIdleMinutes") as? Int ?? 5
        themeScreensaverOverrides = defaults.dictionary(forKey: "themeScreensaverOverrides") as? [String: String] ?? [:]
        winampEnabled = defaults.bool(forKey: "reampEnabled")

        // Television
        if let data = defaults.data(forKey: "tvBookmarks"),
           let bookmarks = try? JSONDecoder().decode([TVBookmark].self, from: data) {
            // One-time merge: append the streams added in 2.3 that the user doesn't already
            // have (matched by URL), without disturbing their order or resurrecting anything
            // they deliberately removed. `didSet` does NOT fire for this first assignment in
            // init, so persist the merged list explicitly before setting the done-flag.
            var list = bookmarks
            var changed = false

            // Each release's new streams are appended once, matched by URL so nothing the user
            // deliberately removed comes back and nothing they reordered gets moved. Written as
            // a loop rather than a local function because Swift will not let init call one.
            let additions: [(streams: [TVBookmark], key: String)] = [
                (Self.newTVBookmarksV23, "tvBookmarksMerged_v2_3"),
                (Self.newTVBookmarksV29, "tvBookmarksMerged_v2_9"),
                (Self.newTVBookmarksV32, "tvBookmarksMerged_v3_2"),
            ]
            for step in additions where !defaults.bool(forKey: step.key) {
                let existing = Set(list.map { $0.url })
                let missing = step.streams.filter { !existing.contains($0.url) }
                if !missing.isEmpty { list += missing; changed = true }
                defaults.set(true, forKey: step.key)
            }

            // Vevo's 90s and 80s channels become XITE's; Vevo 2K and Retro Rock go.
            let xiteKey = "tvBookmarksXite_v1"
            if !defaults.bool(forKey: xiteKey) {
                let result = Self.applyingXiteSwap(to: list)
                list = result.list
                changed = changed || result.changed
                defaults.set(true, forKey: xiteKey)
            }

            let swap32Key = "tvBookmarksSwap_v3_2"
            if !defaults.bool(forKey: swap32Key) {
                let result = Self.applyingStreamSwap32(to: list)
                list = result.list
                changed = changed || result.changed
                if let last = defaults.string(forKey: "tvLastBookmarkURL"), let now = Self.streamSwap32[last] {
                    defaults.set(now, forKey: "tvLastBookmarkURL")
                }
                defaults.set(true, forKey: swap32Key)
            }

            tvBookmarks = list
            // `didSet` does not fire for this first assignment in init, so persist explicitly.
            if changed, let data = try? JSONEncoder().encode(list) {
                defaults.set(data, forKey: "tvBookmarks")
            }
        } else {
            tvBookmarks = Self.defaultTVBookmarks
            // A fresh install already has all of this; don't run any pass later.
            defaults.set(true, forKey: "tvBookmarksMerged_v2_3")
            defaults.set(true, forKey: "tvBookmarksMerged_v2_9")
            defaults.set(true, forKey: "tvBookmarksMerged_v3_2")
            defaults.set(true, forKey: "tvBookmarksXite_v1")
            defaults.set(true, forKey: "tvBookmarksSwap_v3_2")
        }
        tvWindowMode = defaults.string(forKey: "tvWindowMode") ?? "theme"   // Maik, 2026-11-30: the theme player by default
        tvTubeDisplayID = CGDirectDisplayID(defaults.integer(forKey: "tvTubeDisplayID"))
        tvLastBookmarkURL = defaults.string(forKey: "tvLastBookmarkURL") ?? ""

        // Dock
        dockEnabled = defaults.bool(forKey: "dockEnabled")
        activateThemeOnLaunch = defaults.bool(forKey: "activateThemeOnLaunch")
        dockHideSystemDock = defaults.object(forKey: "dockHideSystemDock") as? Bool ?? true
        dockUseMacDock = defaults.bool(forKey: "dockUseMacDock")
        themeWindowBorders = defaults.bool(forKey: "themeWindowBorders")
        themeTitleBars = defaults.bool(forKey: "themeTitleBars")
        titleBarDragMode = defaults.string(forKey: "titleBarDragMode") ?? "era"
        gemResolution = defaults.string(forKey: "gemResolution") ?? "original"
        matchFirefox = defaults.bool(forKey: "matchFirefox")
        themeTitleBarsExcludedApps = Self.withOwnChromeExcluded(defaults.stringArray(forKey: "themeTitleBarsExcludedApps") ?? [], defaults: defaults)
        win98Scheme = defaults.string(forKey: "win98Scheme") ?? ""
        trayMessenger = defaults.string(forKey: "trayMessenger") ?? "msn"
        win95HardwareSim = defaults.bool(forKey: "win95HardwareSim")
        gamingPCHardware = defaults.dictionary(forKey: "gamingPCHardware") as? [String: String] ?? [:]
        win95Hardware = defaults.dictionary(forKey: "win95Hardware") as? [String: String] ?? [:]
        hideMenuBar = defaults.bool(forKey: "hideMenuBar")
        // On unless the user turned it off. The tint only ever reaches an Apple theme with a
        // visible bar — `ThemeManager.menuBarStyle(for:)` returns nil for every other family, and
        // the switch is not even shown there — so defaulting to true means "on for the Mac eras,
        // nothing at all for Windows", which is what it is for. `object(forKey:)` rather than
        // `bool(forKey:)`: an explicit false has to survive, and only a missing key means yes.
        menuBarTint = defaults.object(forKey: "menuBarTint") as? Bool ?? true
        themeMenuBar = defaults.object(forKey: "themeMenuBar") as? Bool ?? true
        liveWallpaperPlus = defaults.bool(forKey: "liveWallpaperPlus")
        // Menu-bar Apple style (migrate the legacy menuBarRainbowApple bool: true → rainbow).
        if let style = defaults.object(forKey: "menuBarAppleStyle") as? Int {
            menuBarAppleStyle = style
        } else if let legacy = defaults.object(forKey: "menuBarRainbowApple") as? Bool {
            menuBarAppleStyle = legacy ? 1 : 0
        } else {
            menuBarAppleStyle = 0
        }
        hideDesktopIcons = defaults.bool(forKey: "hideDesktopIcons")
        shaderHidesMenuBar = defaults.bool(forKey: "shaderHidesMenuBar")
        shaderHidesDesktopIcons = defaults.bool(forKey: "shaderHidesDesktopIcons")
        themeDesktopSource = defaults.dictionary(forKey: "themeDesktopSource") as? [String: String] ?? [:]
        dockHotkeyCode = defaults.object(forKey: "dockHotkeyCode") as? UInt32 ?? UInt32(kVK_ANSI_D)
        dockHotkeyModifiers = defaults.object(forKey: "dockHotkeyModifiers") as? UInt32 ?? UInt32(cmdKey | optionKey | controlKey)
        dockTransparency = defaults.object(forKey: "dockTransparency") as? Float ?? 0.85
        dockShowRunningApps = defaults.object(forKey: "dockShowRunningApps") as? Bool ?? true
        dockShowDownloads = defaults.object(forKey: "dockShowDownloads") as? Bool ?? true
        dockMinimizeIntoAppIcon = defaults.bool(forKey: "dockMinimizeIntoAppIcon")
        dockBadges = defaults.object(forKey: "dockBadges") as? Bool ?? true
        dockShowApplications = defaults.object(forKey: "dockShowApplications") as? Bool ?? true
        let savedTheme = defaults.string(forKey: "dockTheme") ?? "Maiks Favourite"
        dockTheme = savedTheme
        dockIconScale = defaults.object(forKey: "dockIconScale") as? Float ?? 1.0
        desktopIconScale = defaults.object(forKey: "desktopIconScale") as? Float ?? 1.0
        desktopIconScaleLinked = defaults.object(forKey: "desktopIconScaleLinked") as? Bool ?? true
        dockTargetDisplayID = defaults.object(forKey: "dockTargetDisplayID") as? CGDirectDisplayID ?? 0
        // One-time migration: a previously pinned display was stored by its unstable ID. Resolve
        // it to a UUID while that ID still points at the intended screen, then stop using the ID.
        // (Uses locals only — `self` is not fully initialized yet at this point.)
        let storedUUID = defaults.string(forKey: "dockTargetDisplayUUID")
        let storedID = defaults.object(forKey: "dockTargetDisplayID") as? CGDirectDisplayID ?? 0
        if let storedUUID {
            dockTargetDisplayUUID = storedUUID
        } else if storedID != 0,
                  let migrated = NSScreen.screens.first(where: { $0.displayID == storedID })?.displayUUID {
            dockTargetDisplayUUID = migrated
            defaults.set(migrated, forKey: "dockTargetDisplayUUID")
        } else {
            dockTargetDisplayUUID = ""
        }
        dockMagnification = defaults.object(forKey: "dockMagnification") as? Bool ?? true
        dockAutoHide = defaults.bool(forKey: "dockAutoHide")
        dockFix = defaults.object(forKey: "dockFix") as? Bool ?? true   // keep windows clear of the bar
        applySystemIcons = defaults.bool(forKey: "applySystemIcons")

        // Virtual Camera — capture source
        cameraSourceID = defaults.string(forKey: "cameraSourceID") ?? ""

        // Virtual Camera — Lower Third
        lowerThirdEnabled = defaults.bool(forKey: "lowerThirdEnabled")
        lowerThirdName = defaults.string(forKey: "lowerThirdName") ?? ""
        lowerThirdAccentHex = defaults.string(forKey: "lowerThirdAccentHex") ?? ""
        lowerThirdHandle = defaults.string(forKey: "lowerThirdHandle") ?? ""
        lowerThirdLogoPath = defaults.string(forKey: "lowerThirdLogoPath") ?? ""
        if let data = defaults.data(forKey: "cameraScenes"),
           let decoded = try? JSONDecoder().decode([CameraScene].self, from: data) {
            cameraScenes = decoded
        } else {
            cameraScenes = []
        }
        activeCameraSceneID = defaults.string(forKey: "activeCameraSceneID") ?? ""
        quickSwitchEnabled = defaults.object(forKey: "quickSwitchEnabled") as? Bool ?? true
        lowerThirdTitle = defaults.string(forKey: "lowerThirdTitle") ?? ""
        lowerThirdStyle = defaults.string(forKey: "lowerThirdStyle") ?? "latenight"

        // Games — Doom
        let defaultWadDir = NSHomeDirectory() + "/Library/Application Support/gzdoom"
        doomWadFolder = defaults.string(forKey: "doomWadFolder") ?? defaultWadDir
        gamesCRTEnabled = defaults.object(forKey: "gamesCRTEnabled") as? Bool ?? true
        doomWindowWidth = defaults.object(forKey: "doomWindowWidth") as? Int ?? 640
        doomWindowHeight = defaults.object(forKey: "doomWindowHeight") as? Int ?? 480

        // Games — Warcraft I + II (empty = not configured; the user points these at their
        // own game data, so there is no sensible default location to guess).
        warcraft2DataFolder = defaults.string(forKey: "warcraft2DataFolder") ?? ""
        warcraft1DataFolder = defaults.string(forKey: "warcraft1DataFolder") ?? ""
        warcraftPresetID = defaults.string(forKey: "warcraftPresetID") ?? ""   // "" = follow the app preset

        // Games — Duke Nukem 3D (Raze)
        let defaultGrpDir = NSHomeDirectory() + "/Library/Application Support/RetroMac/Games"
        razeGrpFolder = defaults.string(forKey: "razeGrpFolder") ?? defaultGrpDir
        razeWindowWidth = defaults.object(forKey: "razeWindowWidth") as? Int ?? 640
        razeWindowHeight = defaults.object(forKey: "razeWindowHeight") as? Int ?? 480

        // Games — Quake 1 & 2 (vkQuake / Yamagi)
        let defaultQuakeDir = NSHomeDirectory() + "/Library/Application Support/RetroMac/Games/Quake"
        quakeBasePath = defaults.string(forKey: "quakeBasePath") ?? defaultQuakeDir
        let defaultQuake2Dir = NSHomeDirectory() + "/Library/Application Support/RetroMac/Games/Quake2"
        quake2BasePath = defaults.string(forKey: "quake2BasePath") ?? defaultQuake2Dir
        quakeLitePreset = defaults.string(forKey: "quakeLitePreset") ?? "crt-lite"
        quake2LitePreset = defaults.string(forKey: "quake2LitePreset") ?? "crt-lite"

        // Bloom
        bloomEnabled = defaults.bool(forKey: "bloomEnabled")
        bloomIntensity = defaults.object(forKey: "bloomIntensity") as? Float ?? 0.3
        phosphorPersistence = defaults.object(forKey: "phosphorPersistence") as? Float ?? 0
        bloomRadius = defaults.object(forKey: "bloomRadius") as? Float ?? 8.0

        // Viewport
        viewportPreset = defaults.string(forKey: "viewportPreset") ?? "crt-royale-lite"
        shaderWallpaperOnly = defaults.bool(forKey: "shaderWallpaperOnly")

        // Settings Redesign
        lastSettingsTab = defaults.string(forKey: "lastSettingsTab") ?? "overview"
        settingsSidebarCollapsed = defaults.object(forKey: "settingsSidebarCollapsed") as? Bool ?? true
        settingsFeaturesClosed = defaults.bool(forKey: "settingsFeaturesClosed")
        menuBarToggleHotkeyCode = defaults.object(forKey: "menuBarToggleHotkeyCode") as? UInt32 ?? 0
        menuBarToggleHotkeyModifiers = defaults.object(forKey: "menuBarToggleHotkeyModifiers") as? UInt32 ?? 0
        screenshotHotkeyCode = defaults.object(forKey: "screenshotHotkeyCode") as? UInt32 ?? 0
        screenshotHotkeyModifiers = defaults.object(forKey: "screenshotHotkeyModifiers") as? UInt32 ?? 0
        // kVK_F12 = 0x6F, controlKey = 0x1000
        dashboardHotkeyCode = defaults.object(forKey: "dashboardHotkeyCode") as? UInt32 ?? 0x6F
        dashboardHotkeyModifiers = defaults.object(forKey: "dashboardHotkeyModifiers") as? UInt32 ?? 0x1000
        // kVK_F9 = 0x65, kVK_F10 = 0x6D, controlKey = 0x1000
        exposeHotkeyCode = defaults.object(forKey: "exposeHotkeyCode") as? UInt32 ?? 0x65
        exposeHotkeyModifiers = defaults.object(forKey: "exposeHotkeyModifiers") as? UInt32 ?? 0x1000
        exposeAppHotkeyCode = defaults.object(forKey: "exposeAppHotkeyCode") as? UInt32 ?? 0x6D
        rescueReportShown = defaults.object(forKey: "rescueReportShown") as? Bool ?? true
        debugLogging = defaults.bool(forKey: "debugLogging")
        themeOnChosenSpaces = defaults.bool(forKey: "themeOnChosenSpaces")
        themeSpaces = defaults.stringArray(forKey: "themeSpaces") ?? []
        rescueHotkeyCode = defaults.object(forKey: "rescueHotkeyCode") as? UInt32 ?? 0x0F   // R
        rescueHotkeyModifiers = defaults.object(forKey: "rescueHotkeyModifiers") as? UInt32 ?? 0x1900   // ⌃⌥⌘
        switcherHotkeyCode = defaults.object(forKey: "switcherHotkeyCode") as? UInt32 ?? 0x30   // Tab
        switcherHotkeyModifiers = defaults.object(forKey: "switcherHotkeyModifiers") as? UInt32 ?? 0x1800   // ⌃⌥
        switcherOffThemes = defaults.stringArray(forKey: "switcherOffThemes") ?? []
        launcherHotkeyCode = defaults.object(forKey: "launcherHotkeyCode") as? UInt32 ?? 0x35   // Esc
        launcherHotkeyModifiers = defaults.object(forKey: "launcherHotkeyModifiers") as? UInt32 ?? 0x1000   // ⌃
        dockFocusHotkeyCode = defaults.object(forKey: "dockFocusHotkeyCode") as? UInt32 ?? 0x35   // Esc
        dockFocusHotkeyModifiers = defaults.object(forKey: "dockFocusHotkeyModifiers") as? UInt32 ?? 0x1200   // ⌃⇧
        exposeAppHotkeyModifiers = defaults.object(forKey: "exposeAppHotkeyModifiers") as? UInt32 ?? 0x1000
        // kVK_F11 = 0x67, controlKey = 0x1000
        exposeDesktopHotkeyCode = defaults.object(forKey: "exposeDesktopHotkeyCode") as? UInt32 ?? 0x67
        exposeDesktopHotkeyModifiers = defaults.object(forKey: "exposeDesktopHotkeyModifiers") as? UInt32 ?? 0x1000
        bootPhaseMode = BootPhaseMode(rawValue: defaults.string(forKey: "bootPhaseMode") ?? "") ?? .desktop
        crashMode = defaults.string(forKey: "crashMode") ?? "authentic"
        crashIntensity = defaults.string(forKey: "crashIntensity") ?? "off"
        crashDisabledScenarios = defaults.stringArray(forKey: "crashDisabledScenarios") ?? []
        crashCountdown = defaults.object(forKey: "crashCountdown") as? Int ?? 3
        crashPictureRatio = defaults.string(forKey: "crashPictureRatio") ?? "fill"
        crashSoundEnabled = defaults.object(forKey: "crashSoundEnabled") as? Bool ?? true
        startMenuCommandTap = defaults.bool(forKey: "startMenuCommandTap")
        win7Snap = defaults.object(forKey: "win7Snap") as? Bool ?? true
        win7Shake = defaults.object(forKey: "win7Shake") as? Bool ?? true
        win7Peek = defaults.object(forKey: "win7Peek") as? Bool ?? true
        sounds = defaults.data(forKey: "sounds").flatMap(SoundPrefs.load) ?? SoundPrefs()
        bios = defaults.data(forKey: "bios").flatMap { decodeOverDefaults($0, BIOSPrefs()) } ?? BIOSPrefs()
        seti = defaults.data(forKey: "seti").flatMap { decodeOverDefaults($0, SETIPrefs()) } ?? SETIPrefs()
        companion = defaults.data(forKey: "companion").flatMap { decodeOverDefaults($0, CompanionPrefs()) } ?? CompanionPrefs()
        crashShowBadge = defaults.object(forKey: "crashShowBadge") as? Bool ?? true
        crashFullSequence = defaults.object(forKey: "crashFullSequence") as? Bool ?? true
        crashGlitches = defaults.object(forKey: "crashGlitches") as? Bool ?? true
        crashLastFiredAt = defaults.double(forKey: "crashLastFiredAt")
        crashesToday = defaults.integer(forKey: "crashesToday")
        crashBudgetDay = defaults.double(forKey: "crashBudgetDay")
        crashBootFailures = defaults.object(forKey: "crashBootFailures") as? Bool ?? true
        crashMoments = defaults.object(forKey: "crashMoments") as? Bool ?? true
        crashMomentLastFiredAt = defaults.double(forKey: "crashMomentLastFiredAt")

        // Per-app rules (migrate from old perAppPresets if needed)
        if let data = defaults.data(forKey: "perAppRules"),
           let rules = try? JSONDecoder().decode([String: PerAppRule].self, from: data) {
            perAppRules = rules
        } else {
            // Migrate from old format
            let oldPresets = defaults.dictionary(forKey: "perAppPresets") as? [String: String] ?? [:]
            var migrated: [String: PerAppRule] = [:]
            for (bundleID, presetID) in oldPresets {
                migrated[bundleID] = PerAppRule(presetID: presetID, reason: nil)
            }
            perAppRules = migrated
        }
        // Coming from 2.8: a shortcut of yours that already sits on a new default keeps it; the new
        // action starts without one (set it in Settings ▸ Shortcuts) instead of taking yours.
        if defaults.object(forKey: "rescueHotkeyModifiers") == nil, isRetroMacHotkey(code: rescueHotkeyCode, modifiers: rescueHotkeyModifiers) {
            rescueHotkeyModifiers = 0
        }
        if defaults.object(forKey: "switcherHotkeyModifiers") == nil,
           [switcherHotkeyModifiers, switcherHotkeyModifiers | 0x0200].contains(where: { isRetroMacHotkey(code: switcherHotkeyCode, modifiers: $0) }) {
            switcherHotkeyModifiers = 0
        }
        if defaults.object(forKey: "launcherHotkeyModifiers") == nil,
           isHotkeyTaken(code: launcherHotkeyCode, modifiers: launcherHotkeyModifiers, byOtherThan: (launcherHotkeyCode, launcherHotkeyModifiers)) {
            launcherHotkeyModifiers = 0
        }
        if defaults.object(forKey: "dockFocusHotkeyModifiers") == nil,
           isHotkeyTaken(code: dockFocusHotkeyCode, modifiers: dockFocusHotkeyModifiers, byOtherThan: (dockFocusHotkeyCode, dockFocusHotkeyModifiers)) {
            dockFocusHotkeyModifiers = 0
        }
    }
    /// Apps of ours that draw their own retro window, so a theme title bar on top would be a
    /// second one: Reframe, our browser, once it is installed, and the bundled Pac-Man, which
    /// draws the theme's frame itself. Each goes on the exclusion list once; taken off, it stays
    /// off. Worked out on the stored list BEFORE the property is first set: setting it later in
    /// init runs its didSet, which asks the title bars to update, which reads
    /// `AppSettings.shared` while it is still being made, and the app crashed at launch.
    static func withOwnChromeExcluded(_ list: [String], defaults: UserDefaults) -> [String] {
        var list = list
        for (id, flag, present) in [
            (reframeBundleID, "reframeTitleBarExcluded",
             NSWorkspace.shared.urlForApplication(withBundleIdentifier: reframeBundleID) != nil),
            (pacmanBundleID, "pacmanTitleBarExcluded", true),
        ] where present && !defaults.bool(forKey: flag) {
            if !list.contains(id) { list.append(id) }
            defaults.set(list, forKey: "themeTitleBarsExcludedApps")
            defaults.set(true, forKey: flag)
        }
        return list
    }
    static let reframeBundleID = "app.myretromac.reframe"
    static let pacmanBundleID = "com.retromac.demo.pacman"   // as build.sh signs it

    func presetForApp(bundleID: String) -> String? {
        Self.preset(for: bundleID, rules: perAppRules, legacy: perAppPresets)
    }

    /// perAppRules is the current model; perAppPresets is the older one it was migrated from and
    /// is still written alongside it. Rules win, the legacy dictionary is the fallback.
    static func preset(for bundleID: String, rules: [String: PerAppRule],
                       legacy: [String: String]) -> String? {
        rules[bundleID]?.presetID ?? legacy[bundleID]
    }

    /// Returns the preset for a theme: user override > theme.json default > nil
    /// `name` may be a stable theme id (what we store now) or a display name (older callers).
    func presetForTheme(name: String) -> String? {
        let key = ThemeManager.shared.theme(for: name)?.stableID ?? name
        if let override = themePresetOverrides[key] {
            // An empty entry is a leftover from when "off" was stored here; whether the shader
            // runs is `themeShaderDisabled` now. Kept so a defaults file that skipped the
            // migration still reads sensibly.
            return override.isEmpty ? nil : override
        }
        // Fall back to theme.json defaultPreset
        return ThemeManager.shared.theme(for: name)?.config.defaultPreset
    }

    var hotkeyDisplayString: String {
        var parts: [String] = []
        if hotkeyModifiers & UInt32(controlKey) != 0 { parts.append("\u{2303}") }
        if hotkeyModifiers & UInt32(optionKey) != 0 { parts.append("\u{2325}") }
        if hotkeyModifiers & UInt32(shiftKey) != 0 { parts.append("\u{21E7}") }
        if hotkeyModifiers & UInt32(cmdKey) != 0 { parts.append("\u{2318}") }
        parts.append(Self.keyName(for: hotkeyCode))
        return parts.joined()
    }

    static func keyName(for keyCode: UInt32) -> String {
        let names: [UInt32: String] = [
            UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
            UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
            UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
            UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
            UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
            UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
            UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
            UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
            UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
            UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
            UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
            UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
            UInt32(kVK_ANSI_9): "9",
            UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3",
            UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6",
            UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8", UInt32(kVK_F9): "F9",
            UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
            UInt32(kVK_Space): "Space", UInt32(kVK_Return): "Return",
            UInt32(kVK_Tab): "Tab", UInt32(kVK_Escape): "Esc",
        ]
        return names[keyCode] ?? "Key\(keyCode)"
    }

    /// Applies a performance profile by updating the individual settings it controls
    func applyPerformanceProfile() {
        let profile = performanceProfile
        halfResolution = profile.halfResolution
        if !targetFPSUserSet { targetFPS = profile.targetFPS }

        // Deliberately NOT clearing scanlineOverlayName / reflectionName here. They are user
        // choices, exactly like the frame rate one line above, which is guarded by
        // `targetFPSUserSet` for that very reason. Erasing them meant a trip through the low
        // profile silently threw both away for good, with no way back after a relaunch.
        // Suppression happens at the point of use instead, see `effectiveScanlineOverlayName`.
    }

    /// The scanline overlay to actually load, empty while the current profile disables overlays.
    var effectiveScanlineOverlayName: String {
        performanceProfile.disableOverlays ? "" : scanlineOverlayName
    }

    /// The reflection overlay to actually load, empty while the current profile disables overlays.
    var effectiveReflectionName: String {
        performanceProfile.disableOverlays ? "" : reflectionName
    }

    private func updateLoginItem() {
        if #available(macOS 13.0, *) {
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                print("[Settings] Login item update failed: \(error)")
            }
        }
    }
}

/// How much of a start a theme shows when it is switched on: straight to the desktop, the OS
/// booting, or the machine's firmware first and then the OS.
enum BootPhaseMode: String, CaseIterable {
    case desktop, os, full

    var title: String {
        switch self {
        case .desktop: return "Desktop"
        case .os:      return "OS Boot \u{2192} Desktop"
        case .full:    return "Firmware \u{2192} OS Boot \u{2192} Desktop"
        }
    }

    /// What a theme actually plays: the choice cut down to what the theme has. A theme without
    /// firmware boots its OS only; one without any boot goes straight to the desktop; VoiceOver
    /// and Reduce Motion skip the show.
    static func effective(_ chosen: BootPhaseMode, hasOS: Bool, hasFirmware: Bool,
                          voiceOver: Bool = false, reduceMotion: Bool = false) -> BootPhaseMode {
        if voiceOver || reduceMotion { return .desktop }
        switch chosen {
        case .desktop: return .desktop
        case .os:      return hasOS ? .os : .desktop
        case .full:    return hasFirmware ? .full : (hasOS ? .os : .desktop)
        }
    }
}

extension AppSettings {
    /// One-time move from the two boot-screen switches to Boot Phases. A new install starts on
    /// the desktop; an existing one keeps what it had: boot screens on → OS boot, off → desktop,
    /// and a theme switched off on its own stays off.
    static func migrateBootPhases(_ defaults: UserDefaults) {
        guard defaults.object(forKey: "bootPhaseMigrated") == nil else { return }
        defaults.set(true, forKey: "bootPhaseMigrated")
        let existing = defaults.object(forKey: "dockTheme") != nil || defaults.bool(forKey: "setupWizardComplete")
        let on = defaults.object(forKey: "showSplashScreen") as? Bool ?? true
        guard existing else { defaults.set(BootPhaseMode.desktop.rawValue, forKey: "bootPhaseMode"); return }
        defaults.set((on ? BootPhaseMode.os : .desktop).rawValue, forKey: "bootPhaseMode")
        guard on, let old = defaults.dictionary(forKey: "themeBootscreenEnabled") as? [String: Bool] else { return }
        let off = old.filter { !$0.value }.mapValues { _ in BootPhaseMode.desktop.rawValue }
        if !off.isEmpty { defaults.set(off, forKey: "themeBootPhase") }
    }

    /// The WarpCenter starts along the top now, as on a fresh Warp 4. An install from before keeps
    /// it at the bottom, where it always was, until its user moves it.
    static func keepWarpCenterAtBottom(_ defaults: UserDefaults) {
        let done = "warpCenterPositionMigrated", id = "com.retromac.ibm.os2warp4"
        guard defaults.object(forKey: done) == nil else { return }
        defaults.set(true, forKey: done)
        guard defaults.object(forKey: "dockTheme") != nil || defaults.bool(forKey: "setupWizardComplete") else { return }
        var all = defaults.dictionary(forKey: "themeDockPositionOverride") as? [String: String] ?? [:]
        guard all[id] == nil else { return }
        all[id] = "bottom"
        defaults.set(all, forKey: "themeDockPositionOverride")
    }

    /// The Boot Phases choice for a theme: its own, else the global one.
    func bootPhase(for stableID: String) -> BootPhaseMode {
        themeBootPhase[stableID].flatMap(BootPhaseMode.init(rawValue:)) ?? bootPhaseMode
    }
}
