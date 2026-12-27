import AppKit

struct DockThemeConfig: Codable {
    var name: String
    var version: String = "1.0"
    var author: String = "RetroMac"

    // ── Manifest 2.0 identity (all optional — a 1.x theme.json still decodes unchanged) ──
    //
    // `name` used to be the theme's ONLY identity: display name, stored selection, and the key
    // for every per-theme setting. That made renaming lossy and let two themes collide. These
    // fields separate a stable, never-localised `id` from the human-facing `name`.
    //
    // NOTE: `ThemeBundle.save(config:)` re-encodes only the fields modelled here, so anything a
    // theme author puts in theme.json that is NOT in this struct is dropped on save. Every
    // manifest field we intend to preserve must therefore be declared.
    var schemaVersion: Int? = nil
    /// Permanent, lowercase, non-localised identifier (e.g. "com.retromac.microsoft.windows98").
    /// Never derived from the folder name — the folder and the display name can disagree
    /// (MacOSX-Aqua.retromactheme is called "Mountain Lion"). See `ThemeBundle.stableID`.
    var id: String? = nil
    var family: Family? = nil
    var release: Release? = nil
    /// How complete this theme's era illusion is: "full" | "partial" | "minimal".
    var experienceLevel: String? = nil
    /// Declared window/widget chrome. `chrome.style` replaces the display-name heuristic in
    /// `RetroFrameTheme.key()` — see that file.
    var chrome: ChromeDecl? = nil
    /// A desktop that never existed, made of two that did (Lastenheft 83).
    var concept: ConceptDecl? = nil
    /// "tiger": folders on the desktop open RetroMac's own 10.4 Finder instead of the Mac's.
    var finder: String? = nil
    /// The oldest RetroMac this theme works on ("2.9"). A theme that uses a manifest key or a
    /// desktop icon type this build does not know is skipped with a log line instead of loading
    /// half of itself. Compared numerically, component by component; nil means any version.
    var minAppVersion: String? = nil

    /// The OS family this theme belongs to, for grouping themes in the UI.
    struct Family: Codable {
        var id: String                // "windows", "apple", "be", …
        var name: String? = nil       // "Microsoft Windows"
        var order: Int? = nil         // sort position among families
    }

    /// `host` is the system whose actions, sounds, pointers and player the theme has, `look` who
    /// draws it ("beos"). Both stay with a copy under another id or name.
    struct ConceptDecl: Codable, Equatable {
        var host: String
        var look: String? = nil
        /// RetroMac's own originals a theme may work like, by the names their pointers go by.
        /// Any other host counts as none: a manifest cannot call up a foreign shell.
        static let hosts = ["com.retromac.microsoft.windowsxp": "Windows XP", "com.retromac.apple.aqua-cheetah": "Mac OS X"]
        var hostName: String? { Self.hosts[host] }
    }

    /// The specific OS release this theme recreates.
    struct Release: Codable {
        var label: String? = nil      // "Windows 98"
        var year: Int? = nil          // 1998
    }

    /// Declarative chrome selection. `style` is the key every chrome/border/widget renderer
    /// already switches on ("win98", "winxp", "win7", "macos9", "macos6", "macosx",
    /// "snowleopard", "win31", "beos", "maiksfav", "default").
    struct ChromeDecl: Codable {
        var style: String? = nil
        /// The Aqua title bar's material: absent → 10.0's pinstripes, "brushed" → 10.4's metal;
        /// with style "snowleopard", "lion" → 10.7–10.9's lighter bar and regular-weight title.
        var titleBar: String? = nil
    }
    var dock: DockStyle
    var icon: IconStyle
    var indicator: IndicatorStyle
    var fallbackIcon: String? = nil
    var wallpaper: String? = nil
    var wallpaperTiled: Bool? = nil   // true = wallpaper is a small pattern tile (e.g. System 6 8×8) — pre-rendered per screen
    var wallpapers: [WallpaperOption]? = nil
    var defaultPreset: String? = nil
    var iconMappings: [String: String]
    var desktopIcons: [DesktopIconEntry]? = nil
    var desktopIconSize: CGFloat? = nil        // per-theme desktop icon size (e.g. Win98: 40)
    /// Rows of desktop icons this far apart, in points (Rhapsody: about 80); default icon size + 66.
    var desktopCellHeight: CGFloat? = nil
    /// Columns of desktop icons this far apart, in points; default icon size + 46.
    var desktopCellWidth: CGFloat? = nil
    /// "windows": the desktop behaves as Windows' own did. Each `gridX` is a group that starts a
    /// column of its own and runs on into the next one on a low screen; a selected name is white on
    /// navy with a dotted frame; the arrow keys move the selection and Enter opens it.
    var desktopStyle: String? = nil
    /// How the desktop icons are labelled: a shipped or installed font by PostScript name, its
    /// size, the text colour, and a colour behind the text (Mac OS 9's label plate). Absent →
    /// white system text with a shadow.
    struct DesktopLabelStyle: Codable {
        var font: String? = nil
        var size: CGFloat? = nil
        var color: String? = nil
        var background: String? = nil
        /// The lines' pitch in points, where the theme measured it (Rhapsody: a two-line name in
        /// the room under the icon), and the points from the icon's square down to the plate.
        var lineHeight: CGFloat? = nil
        var gap: CGFloat? = nil
        /// A hard 1 pt drop shadow, for light lettering without a plate over a wallpaper with
        /// light parts (OS/2's white logo).
        var shadow: Bool? = nil
    }
    var desktopLabel: DesktopLabelStyle? = nil
    var programManager: ProgramManagerConfig? = nil
    var sgiDesktop: SGIDesktopConfig? = nil
    var menuBarApple: String? = nil   // default menu-bar Apple cover for this theme: off|rainbow|aqua|aqua-classic|hell|futurama|mono
    /// What the theme puts on the real menu bar besides the Apple cover.
    struct MenuBarConfig: Codable {
        /// Mac OS 9's Application menu at the right end: the front app's icon, and a menu of
        /// the running apps to switch between (Hide, Hide Others, Show All above it).
        var applicationMenu: Bool? = nil
        /// System 7.1's Application menu showed the icon alone; 8.5 added the name beside it.
        var applicationMenuIconOnly: Bool? = nil
        /// System 7's Balloon Help menu, between the Application menu and the rest.
        var balloonHelp: Bool? = nil
        /// The Apple menu of Mac OS 9 under the Apple cover: About This Computer, Applications,
        /// Calculator, Chooser, Control Panels, Favorites, Recent Applications/Documents/Servers…
        var appleMenu: Bool? = nil
        /// Which Apple menu: `"system7"` is System 7.1's (About This Macintosh, Alarm Clock,
        /// Key Caps, Note Pad, Scrapbook…); `"macosx"` is Mac OS X 10.0's, in Aqua (About This
        /// Mac, System Preferences, Dock, Location, Recent Items, Force Quit, Sleep…); absent,
        /// Mac OS 9's.
        var appleMenuStyle: String? = nil
        /// The palette the theme draws in. `"mac256"` is the Mac's standard 256-colour table
        /// (System 7.1 (authentic)): every icon — dock, desktop, menus, Applications window,
        /// Control Strip — is snapped to it with a 1-bit mask, as System 7 drew at "256".
        var palette: String? = nil
        /// Tiger's Spotlight: the blue magnifier at the right of the menu bar.
        var spotlight: Bool? = nil
    }
    var menuBar: MenuBarConfig? = nil
    var hideMenuBarDefault: Bool? = nil   // when set, activating this theme applies it to Settings.hideMenuBar (Win 95/XP hide it)
    /// Which edge the desktop icons start from: "left" or "right" (default). Windows has always
    /// stacked them down the LEFT; the Mac stacks them down the right, and everything here used
    /// to do it the Mac way regardless of what it was imitating.
    var desktopIconsSide: String? = nil
    /// Windows Vista's Sidebar on the right edge; `gadgets` lists which ones it starts with
    /// ("clock", "calendar", "cpu").
    var sidebar: SidebarConfig? = nil
    struct SidebarConfig: Codable { var gadgets: [String]? = nil; var skin: String? = nil }   // skin "longhorn": 4051's graphite column
    var appearance: String? = nil     // system appearance to match when "Match appearance" is on: light|dark
    var accentColor: String? = nil    // system accent to match: graphite|blue|red|orange|yellow|green|purple|pink
    var iconStyle: String? = nil      // "tinted": macOS 26's icon style, tinted in the accent colour (with Match appearance)
    var splashScreen: String? = nil   // boot splash image shown briefly on theme activation
    var splashFullscreen: Bool? = nil // true = fill the whole screen (e.g. Win 98 boot)
    var splashVideo: String? = nil    // boot video (H.264 mp4) played fullscreen with sound, if present
    var splashWelcome: Bool? = nil    // true = draw the classic "Welcome to Macintosh" boot screen (System 6)
    /// Boot Phases: the machine's firmware before the OS boot ("ami92", "award451", "award600";
    /// "uboot" for the AmigaOne; "chime" for a Mac: the start-up chord, then the OS boot),
    /// and an OS boot drawn in text mode instead of `splash*` ("nt4"). Both optional.
    var boot: BootDecl? = nil
    struct BootDecl: Codable, Equatable { var firmware: String? = nil; var os: String? = nil }
    var screensaver: String? = nil    // default screensaver id for this theme (pipes/flowerbox/flying-toasters/flurry/none)
    var systemTweaks: [SystemTweak]? = nil   // optional "Classic Finder" defaults writes (see SystemTweaksAdapter)
    var chromeColors: ChromeColors? = nil    // per-scheme window-chrome palette (Win98 Plus! themes); nil = built-in defaults

    struct WallpaperOption: Codable {
        var name: String
        var file: String
        /// true = a small pattern tile, repeated edge to edge rather than stretched (the
        /// Windows 95 "Black Thatch" and friends). Per option, so a theme can offer both a
        /// photograph and its patterns; `wallpaperTiled` on the theme still tiles everything.
        var tiled: Bool? = nil
    }

    /// A Windows-style appearance colour scheme (from a `.theme` `[Control Panel\Colors]` section):
    /// recolours the title bar, window face, and 3D button bevels. All hex ("#RRGGBB"), all optional
    /// so a partial scheme falls back to the built-in look. Fed to `ChromeStyle`, the dock, and the
    /// widgets (as CSS variables) so one scheme recolours every Win98 surface consistently.
    struct ChromeColors: Codable {
        var activeTitle: String? = nil       // active title bar (gradient start / solid)
        var activeTitleEnd: String? = nil    // gradient end (nil → solid activeTitle)
        var titleText: String? = nil
        var inactiveTitle: String? = nil
        var inactiveTitleText: String? = nil
        var face: String? = nil              // ButtonFace — the 3D grey (window/body/button fill)
        var hilight: String? = nil           // ButtonHilight — lightest bevel edge
        var light: String? = nil             // ButtonLight
        var shadow: String? = nil            // ButtonShadow
        var dkShadow: String? = nil          // ButtonDkShadow — darkest bevel edge
        var window: String? = nil            // content background
        var windowText: String? = nil
        var menu: String? = nil
        var menuText: String? = nil
        var selection: String? = nil         // Hilight (selection background)
        var selectionText: String? = nil
    }

    /// A single cosmetic `defaults write` that makes the real Finder/system look like this
    /// theme's era. Applied only when the user opts in (Settings ▸ Complete the look ▸ "Classic Finder");
    /// snapshotted + fully reverted by SystemTweaksAdapter. STRICTLY cosmetic — never security.
    struct SystemTweak: Codable {
        var domain: String        // "-g" (NSGlobalDomain) | "com.apple.finder" | "com.apple.dock" | "com.apple.universalaccess"
        var key: String
        var type: String          // "bool" | "int" | "float" | "string"
        var value: String         // literal, e.g. "true" | "36" | "0.001" | "Nlsv"
        var refresh: String? = nil // app to killall so the change shows: "Finder" | "Dock" | nil
    }

    /// Windows 3.1 Program Manager — outer MDI frame containing group windows.
    struct ProgramManagerConfig: Codable {
        var title: String = "Program Manager"
        var groups: [ProgramGroup]
    }

    /// A Program Manager group window (Main, Accessories, Games, Applications).
    struct ProgramGroup: Codable {
        var name: String                  // Title bar text ("Main")
        var x: Int? = nil                 // Initial frame within workspace (top-left origin)
        var y: Int? = nil
        var width: Int? = nil
        var height: Int? = nil
        var minimized: Bool? = nil        // Start collapsed to a group icon
        var items: [DesktopIconEntry]     // Program items (reuses DesktopIconEntry)
        /// Win 3.1's Applications: app items show only when the app is installed, an empty name
        /// takes the app's own (localized) name, and a shortcut the user added for an app
        /// already listed is merged into it.
        var installedOnly: Bool? = nil
        /// RetroMac's addition to Windows 3.0: hidden until the Program Manager's control menu
        /// opens it, gone again when closed, its icons 88 × 63 apart (Lastenheft 65, 4a).
        var onDemand: Bool? = nil
    }

    /// SGI IRIX (4Dwm) desktop — the Toolchest, the Icon Catalog's pages and the desktop's objects.
    struct SGIDesktopConfig: Codable {
        var toolchest: [ToolchestEntry]
        var iconCatalog: [ProgramGroup]    // the Icon Catalog's pages, in order; the first one's size is the window's
        var shelf: [DesktopIconEntry]      // the objects down the right edge of the desktop
    }

    /// A Toolchest menu entry — either a submenu or a leaf that launches something.
    struct ToolchestEntry: Codable {
        var title: String
        var submenu: [ToolchestEntry]? = nil
        var item: DesktopIconEntry? = nil
        /// What the row does, whatever its title says: "selected" (the selection's actions),
        /// "search", "catalog" (the last page) or "catalog:N" (page N).
        var role: String? = nil
    }

    /// A desktop icon defined by the theme — shown on the wallpaper overlay.
    struct DesktopIconEntry: Codable {
        var name: String             // Display label ("Trash", "Doom", "My Computer")
        var icon: String             // Filename in theme's icons/ dir ("trash_empty.png")
        var iconFull: String? = nil  // For type "trash" — full trash icon ("trash_full.png")
        var type: String             // "trash", "app", "folder", "url"
        var bundleID: String? = nil  // For type "app" — e.g. "org.gzdoom"
        var args: [String]? = nil    // For type "app" — launch arguments
        var url: String? = nil       // For type "url" — e.g. "https://..."
        var path: String? = nil      // For type "folder" — e.g. "~/Documents"
        var gridX: Int? = nil        // Column position (0-based, from right)
        var gridY: Int? = nil        // Row position (0-based, from top)
        var anchor: String? = nil    // "middle": rows counted from the screen's vertical middle (Rhapsody's launchers)
        var display: String? = nil   // A pin on another screen's desktop, by its display UUID (Atari TOS); nil: the main screen
    }

    struct DockStyle: Codable {
        var height: CGFloat = 80
        var iconSize: CGFloat = 64
        var padding: CGFloat = 12
        var spacing: CGFloat = 8
        var cornerRadius: CGFloat = 16
        var backgroundColor: String = "#FFFFFFCC"
        var backgroundImage: String? = nil
        var backgroundImageMode: String = "tile"
        var borderColor: String = "#00000040"
        var borderWidth: CGFloat = 1
        var shadowEnabled: Bool = true
        var shadowColor: String = "#00000060"
        var shadowRadius: CGFloat = 12
        var bevelTopColor: String? = nil
        var bevelBottomColor: String? = nil
        var bevelWidth: CGFloat = 0
        var backgroundGradientTop: String?
        var backgroundGradientBottom: String?
        var shelfLineColor: String?
        var orientation: String?
        var position: String?
        var fullWidth: Bool?
        var startButton: Bool?
        var startButtonLabel: String?
        var startButtonIcon: String?
        var showClock: Bool?
        var magnification: Bool?
        var magnificationScale: CGFloat?
        var shelfStyle: String?  // "flat" (default), "3d" (Snow Leopard perspective) or "frosted" (Mountain Lion)
        var alignment: String?   // "center" (default), "left", "right"
        var edgeOffset: CGFloat? // distance from screen edge in px (default 8)
        var borderStyle: String? // nil = normal bevel/border; "pacman" = animated pellet border; "doomslayer" = Doom Slayer patrols the lower edge; "ember" = glowing lava rim (Halloween)
        var dirtyGlass: Bool?    // grimy glass: smears, drips, dust (Halloween)
        var aboveLiveWallpaper: Bool?   // Live Wallpaper leaves the dock out: it stays on top, unfiltered (Halloween)
        var bulge: Bool?         // magnifying stretches the bar up round the icons like a rubber band (Halloween)
        var showTrash: Bool?     // show trash icon at end of dock
        var launchpad: Bool?     // Launchpad right after Finder, as Lion and Mountain Lion had it (the Apps app today)
        var showUrlLauncher: Bool?   // editable URL-launcher tile, placed left of the trash
        var pinstripe: Bool?         // fine horizontal Aqua pinstripe texture over the dock bg
        var showLabels: Bool?        // show the app name above the magnified icon (Aqua dock)
        var showGrip: Bool?      // show grip dots handle (BeOS deskbar style)
        var startMenuStyle: String?  // "classic" (Win98-style), "xp" (Luna Blue two-column)
        /// "classic": Windows 95, 98, Me, NT 4.0 and 2000. Their size is one of three steps (Original,
        /// Standard, Large) for taskbar, Start menu and desktop together instead of the icon slider.
        var taskbarProfile: String?
        var taskbarStyle: String?    // "superbar": Windows 7's one button per program, pins and windows together
        var showQuickLaunch: Bool?   // Windows Quick Launch (pinned tiles + Show Desktop); false = Win95, which had none
        /// Which classic Start menu: "win95" (no Windows Update, Favorites or Log Off), "nt4" (the same,
        /// with NT's program groups), "win2000" (Search instead of Find, no Favorites or Log Off) or
        /// "gaming1999" (98's, its programs the Gaming PC's).
        /// Absent: Windows 98's.
        var startMenuProfile: String?
        /// The side banner's text, "|" alternating bold and regular ("Windows NT|Workstation",
        /// "Windows |2000| Professional"); absent = the name.
        var startMenuBanner: String?
        var startButtonColor: String?
        var startButtonGradientTop: String?
        var startButtonGradientBottom: String?
        var startButtonImage: String?  // sprite sheet PNG with 3 vertical states (normal/hover/pressed)
        var startButtonStyle: String?  // "raised" (default, Win98), "sunken" (OS/2 WarpCenter tray), "flat"
        var clockFormat: String?       // strftime-style: "h:mm a" (default), "hh:mm:ss a", "HH:mm", etc.
        var clockFontSize: CGFloat?    // explicit clock font size override
        /// A Windows 9x tray with the speaker and the clock alone: no network, battery or messenger.
        var trayVolumeOnly: Bool?
        var showDiskFree: Bool?        // show disk free space tray (OS/2 WarpCenter style)
        var dockStyle: String?         // nil/"dock" (default), "controlStrip" (Mac OS 9 Control Strip of apps),
                                       // "controlStripModules" (Mac OS 9 Control Strip of system modules, no dock)
        var windowPreview: Bool?       // hover a running app's icon ~2s → show a (pixel) window preview
        var folderStacks: Bool?        // click a folder dock item → fan out its recent files
        var stackPreview: Bool?        // a folder in the dock shows its newest files piled up, live (10.5 – 10.8 "Display as Stack")
        var applicationsStack: Bool?   // false: folder stacks bring Downloads only, no Applications folder (Mountain Lion)
        var documentsStack: Bool?      // true: folder stacks bring ~/Documents too (Snow Leopard, Lastenheft 39)
        var appIcon: String?           // icons/<file>: app's Dock icon in Dock Mode (theme-aware)
        /// The Control Strip modules this theme shows, by id and in its own order
        /// (`["appletalk", "battery", …]`). Absent: every module RetroMac has.
        var stripModules: [String]?
        /// How the Control Strip is built: `"system7"` is System 7.5's colour strip, from the
        /// original's pixels; absent, Mac OS 9's Platinum strip.
        var controlStripStyle: String?
        /// How the dock divides apps from folders and the trash: `"line"` is Mac OS X 10.0's
        /// single solid light line, top to bottom of the shelf; `"slant"` is 10.9's thin dark line
        /// leaning with the glass shelf's perspective; absent, Snow Leopard's dashes.
        var separatorStyle: String?
        /// The Calendar tile shows today's date on the theme's blank page (`icons/calendar-empty.png`):
        /// `"running"` only while Calendar runs, as iCal did on 10.2 – 10.4; `"always"`, as the
        /// Dock tile plug-in has done since 10.5. Absent: the theme's fixed icon.
        var calendarDate: String?
        /// `false`: apps that are running but not kept in the dock line up after the others
        /// with no divider of their own, as before Mojave. Absent: they get one.
        var runningAppsSeparator: Bool?
        /// `true`: a bottom dock with rounded top corners only and no border along the screen
        /// edge it sits on (Mac OS X 10.0, with `edgeOffset` 0).
        var squareBottom: Bool?
        /// Extra room at each divider, in points at the theme's icon size (default: the icon
        /// spacing). Mac OS X 10.0 left about 20 px of dock either side of its line.
        var separatorGap: CGFloat?
        /// `true`: an application's icon hops while it launches, as the Mac OS X Dock's did.
        var launchBounce: Bool?
        /// The name shown above the magnified icon: `"outlined"` is Mac OS X 10.0's white
        /// letters with a black outline, straight on the desktop; absent, 10.6's dark plate.
        var labelStyle: String?
        /// AmiDock: every icon's name under it, white with a black outline, always shown.
        var labelsBelow: Bool?
        /// The names to show for apps that wear another system's name (bundle id → name),
        /// e.g. TextEdit as "NotePad" on the AmiDock. Apps without one keep their own.
        var labelNames: [String: String]?
        /// AmiDock's Dockies, after the pinned apps: "clock", "cpu", "winbar" (`AmigaDockies`).
        var dockies: [String]?
        /// The dock as the system came installed: apps it carries ahead of the user's own (the
        /// AmiDock's NotePad, Shell, MultiView, UnArc, Help), pinned while the theme is on and
        /// taken out with it (`AppManager.syncThemeApps`).
        var apps: [String]?
        /// Windows 7: the Start menu's pins above its line; under it the programs used last.
        /// Without it the Start menu lists the dock's pins.
        var startMenuPins: [String]?
        /// AmiDock's sub-docks: one tile each that opens a column of its apps above itself.
        /// Their apps leave the main row.
        var subdocks: [Subdock]?
        /// `false`: running apps get no tile of their own; the AmiDock showed only what was put
        /// in it (WinBar lists the windows).
        var showRunning: Bool?
    }

    struct Subdock: Codable, Equatable {
        var name: String
        /// A picture from the theme's icons; the drawer without one.
        var icon: String?
        var apps: [String]
    }

    struct IconStyle: Codable {
        var renderStyle: String = "smooth"
        var reflectionEnabled: Bool = true
        var reflectionOpacity: Float = 0.3
        var hoverScale: CGFloat = 1.15
        var hoverAnimationDuration: Double = 0.15
        var monochrome: Bool? = nil   // true = un-mapped (system) app icons are desaturated to B/W
    }

    struct IndicatorStyle: Codable {
        var style: String = "dot"
        var color: String = "#FFFFFF"
        var size: CGFloat = 4
        var offset: CGFloat = 4
    }
}

extension DockThemeConfig {
    /// THE key for every per-theme setting (preset, wallpaper, dock position, auto-hide, …).
    /// `ThemeBundle` guarantees `id` is populated for every loaded theme — a legacy theme gets a
    /// generated `legacy.*` id written into its manifest on first load — so this is the stable
    /// identity, not the renameable display name. The `name` fallback only covers a config that
    /// was built in memory rather than loaded through `ThemeBundle`.
    var settingsKey: String { id ?? name }
    /// The theme this one works like: the declared host, else itself. For behaviour only; settings
    /// are kept under `settingsKey`, the drawing asks `chromeKey`.
    var hostID: String? { concept?.hostName != nil ? concept?.host : id }
    /// Who draws it: the declared chrome, with BeOS R5's tabs over Windows XP a key of its own.
    /// Mac OS X · BeOS keeps "macosx" and asks `MacBeOS.isOn`, as Luna does.
    var chromeKey: String? { isXPBeOS ? "xpbeos" : chrome?.style }
    var isXPBeOS: Bool { concept?.look == "beos" && concept?.host == "com.retromac.microsoft.windowsxp" }
    var isMacBeOS: Bool { concept?.look == "beos" && concept?.host == "com.retromac.apple.aqua-cheetah" }

    var parsedBackgroundColor: NSColor { NSColor.fromHex(dock.backgroundColor) }
    var parsedBorderColor: NSColor { NSColor.fromHex(dock.borderColor) }
    var parsedShadowColor: NSColor { NSColor.fromHex(dock.shadowColor) }
    var parsedBevelTopColor: NSColor? { dock.bevelTopColor.map { NSColor.fromHex($0) } }
    var parsedBevelBottomColor: NSColor? { dock.bevelBottomColor.map { NSColor.fromHex($0) } }
    var parsedGradientTop: NSColor? { dock.backgroundGradientTop.map { NSColor.fromHex($0) } }
    var parsedGradientBottom: NSColor? { dock.backgroundGradientBottom.map { NSColor.fromHex($0) } }
    var parsedShelfLineColor: NSColor? { dock.shelfLineColor.map { NSColor.fromHex($0) } }
    var hasGradientBackground: Bool { dock.backgroundGradientTop != nil && dock.backgroundGradientBottom != nil }

    var isPixelated: Bool { icon.renderStyle == "pixelated" }
    var hasWindowsDesktop: Bool { desktopStyle == "windows" }

    /// The dock edge after applying any user override: "top"/"bottom"/"left"/"right".
    var effectiveDockPosition: String {
        if let p = AppSettings.shared.themeDockPositionOverride[settingsKey],
           ["top", "bottom", "left", "right"].contains(p) { return p }
        return dock.position ?? "bottom"
    }

    var isVertical: Bool {
        // A user position override on the left/right edges forces vertical layout.
        if let p = AppSettings.shared.themeDockPositionOverride[settingsKey] {
            return p == "left" || p == "right"
        }
        if let override = AppSettings.shared.themeOrientationOverrides[settingsKey] {
            return override == "vertical"
        }
        return dock.orientation == "vertical"
    }

    /// Themes whose real-world dock/taskbar supported auto-hide.
    var supportsAutoHide: Bool {
        concept?.hostName != nil || ["Mac OS X · Luna", "Mac OS X Tiger", "Snow Leopard", "Mountain Lion", "Mavericks", "Windows XP", "Windows XP · Aqua", "Windows 98", "Windows Gaming PC 99", "Windows 95", "Windows NT 4.0", "Windows 2000", "Windows Me", "Windows 7", "Windows Vista", "OS/2 Warp 4"].contains(name)
    }
    var dockAutoHideEnabled: Bool {
        supportsAutoHide && (AppSettings.shared.themeDockAutoHide[settingsKey] ?? false)
    }
    var isFullWidth: Bool { dock.fullWidth == true }
    var hasStartButton: Bool { dock.startButton == true }
    var hasClock: Bool { dock.showClock == true }
    var hasMagnification: Bool { dock.magnification == true }
    var magnificationMaxScale: CGFloat { dock.magnificationScale ?? 2.0 }
    var has3DShelf: Bool { dock.shelfStyle == "3d" || hasFrostedShelf }
    /// Mountain Lion: the same perspective, frosted glass with a lit front edge.
    var hasFrostedShelf: Bool { dock.shelfStyle == "frosted" }
    /// Room under a bottom dock for a glow round its bar (the Halloween ember rim), which the
    /// window's edge would otherwise cut off.
    var rimRoom: CGFloat { dock.borderStyle == "ember" && !isVertical ? 16 : 0 }
    /// This theme's default menu-bar Apple style (0 off, 1 rainbow, 2 aqua, 3 aqua classic), or nil to leave as-is.
    var menuBarAppleStyleDefault: Int? {
        switch menuBarApple?.lowercased() {
        case "off": return 0
        case "rainbow": return 1
        case "aqua": return 2
        case "aqua-classic", "aquaclassic", "classic": return 3
        case "hell", "apple-hell", "doom": return 4
        case "futurama", "teal": return 5
        case "mono", "black", "system7": return 6   // the 1-bit Mac's solid black apple
        case "pumpkin", "halloween": return 7       // the jack-o'-lantern
        default: return nil
        }
    }
    var dockAlignment: String { dock.alignment ?? "center" }
    var dockEdgeOffset: CGFloat { dock.edgeOffset ?? 8 }
    var hasTrash: Bool { dock.showTrash == true }
    /// Launchpad's bundle id on this Mac when the theme wants it in the dock: macOS 26 renamed it
    /// Apps (com.apple.apps.launcher); before that it was com.apple.launchpad.launcher.
    var launchpadBundleID: String? {
        guard dock.launchpad == true else { return nil }
        return ["com.apple.apps.launcher", "com.apple.launchpad.launcher"]
            .first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }
    var hasUrlLauncher: Bool { dock.showUrlLauncher == true }
    var hasGrip: Bool { dock.showGrip == true }
    var startMenuStyle: String { dock.startMenuStyle ?? "classic" }
    /// The theme's Quick Launch, unless the taskbar menu's Toolbars took it away (64a W07).
    var showQuickLaunch: Bool { (dock.showQuickLaunch ?? true) && AppSettings.shared.themeQuickLaunchHidden[settingsKey] != true }
    var isXPStartMenu: Bool { startMenuStyle == "xp" }
    /// A Windows taskbar: one button per open window (Windows 95 to 7).
    var hasTaskButtons: Bool { dock.startMenuStyle == "classic" || isXPStartMenu }
    /// Windows 7's Superbar (Lastenheft 38): one place per program for its pin and its windows.
    var isSuperbar: Bool { dock.taskbarStyle == "superbar" }
    var hasDiskFree: Bool { dock.showDiskFree == true }
    var isControlStrip: Bool { dock.dockStyle == "controlStrip" }
    /// Mac OS 9 (authentic): a Control Strip of system modules (network, sharing, colours,
    /// resolution, volume, battery, mirroring) and no dock at all; running apps are switched
    /// through the Application menu instead.
    var isControlStripModules: Bool { dock.dockStyle == "controlStripModules" }
    var hasApplicationMenu: Bool { menuBar?.applicationMenu == true }
    var applicationMenuIsIconOnly: Bool { menuBar?.applicationMenuIconOnly == true }
    var hasBalloonHelp: Bool { menuBar?.balloonHelp == true }
    var hasAppleMenu: Bool { menuBar?.appleMenu == true }
    var hasMac256Palette: Bool { menuBar?.palette?.lowercased() == "mac256" }
    /// The Control Strip modules this theme wants, in its own order; nil = all of them.
    var stripModuleIDs: [String]? { dock.stripModules }
    var controlStripStyle: String? { dock.controlStripStyle }
    var hasSystem7ControlStrip: Bool { dock.controlStripStyle?.lowercased() == "system7" }
    var hasSystem7AppleMenu: Bool { menuBar?.appleMenuStyle?.lowercased() == "system7" }
    var hasMacOSXAppleMenu: Bool { menuBar?.appleMenuStyle?.lowercased() == "macosx" }
    var hasMountainLionAppleMenu: Bool { menuBar?.appleMenuStyle?.lowercased() == "mountainlion" }
    var hasSnowLeopardAppleMenu: Bool { menuBar?.appleMenuStyle?.lowercased() == "snowleopard" }
    var hasTigerAppleMenu: Bool { menuBar?.appleMenuStyle?.lowercased() == "tiger" }
    /// Maiks-Favourite extras: hover a running icon → window preview; click a folder → file fan.
    var hasWindowPreview: Bool { dock.windowPreview == true }
    var hasFolderStacks: Bool { dock.folderStacks == true }
    var hasStackPreview: Bool { dock.stackPreview == true }
    /// Folder stacks with the Applications folder too (all but a theme that says no).
    var hasApplicationsStack: Bool { hasFolderStacks && dock.applicationsStack != false }
    var hasDocumentsStack: Bool { hasFolderStacks && dock.documentsStack == true }
    /// BeOS Classic Deskbar — a vertical panel (Be menu + status + app list) replacing the dock.
    var isDeskbar: Bool { dock.dockStyle == "deskbar" }
    /// When true, no dock/taskbar bar is shown (e.g. Windows 3.1 Program Manager desktop,
    /// the BeOS Deskbar, or NeXTSTEP — all provide their own panel instead of RetroMac's DockView).
    var hidesDock: Bool { dock.dockStyle == "none" || dock.dockStyle == "deskbar" || isWarpCenter || isControlStripModules || isNextStep }
    /// OS/2 Warp 4: the WarpCenter along the bottom (`WarpCenterController`) instead of the dock.
    var isWarpCenter: Bool { dock.dockStyle == "warpCenter" }

    /// NeXTSTEP theme: shows the always-on-screen vertical Workspace menu (top-left). Gated on the
    /// declared chrome so only the NeXT theme brings up that panel.
    var isNextStep: Bool { chrome?.style == "nextstep" }

    /// Amiga Workbench 4.1: the Workbench screen bar along the top (`AmigaScreenBarController`)
    /// and the right mouse button for its menus. Gated on the declared chrome, as NeXT is.
    var isAmiga: Bool { chrome?.style == "amiga" }
}

extension NSColor {
    static func fromHex(_ hex: String) -> NSColor {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }

        var rgba: UInt64 = 0
        Scanner(string: h).scanHexInt64(&rgba)

        let r, g, b, a: CGFloat
        switch h.count {
        case 6:
            r = CGFloat((rgba >> 16) & 0xFF) / 255
            g = CGFloat((rgba >> 8) & 0xFF) / 255
            b = CGFloat(rgba & 0xFF) / 255
            a = 1.0
        case 8:
            r = CGFloat((rgba >> 24) & 0xFF) / 255
            g = CGFloat((rgba >> 16) & 0xFF) / 255
            b = CGFloat((rgba >> 8) & 0xFF) / 255
            a = CGFloat(rgba & 0xFF) / 255
        default:
            return .white
        }
        return NSColor(red: r, green: g, blue: b, alpha: a)
    }

}
