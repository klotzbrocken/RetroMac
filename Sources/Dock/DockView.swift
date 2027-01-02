import AppKit

final class DockView: NSView {
    private var itemViews: [DockItemView] = []
    private var taskButtonViews: [TaskButtonView] = []   // Win98/XP per-window taskbar buttons
    /// Windows 95 to 2000: the » button for the windows without a button of their own, and its list.
    private var overflowButton: TaskButtonView?
    private var overflowPanel: StartMenuPanel?
    private var reopenOverflow = false
    private var superbarOrder: [String] = []   // Windows 7: the programs' places, kept while they run
    private var superbarHover: DispatchWorkItem?
    private var jumpListPending: String?       // its tasks are being read; it opens when they are in
    private static let playerID = "com.retromac.tvplayer"
    private static var qaPreviewShown = false
    private static var qaJumpListShown = false
    // Resting Y-centres of vertical-dock icons, captured at layout time. The frame-based
    // vertical magnifier mutates item frames, so it must read REST positions from here
    // (not the live, already-magnified frames) to avoid compounding spacing/jitter.
    private var restCentersY: [CGFloat] = []
    private var restCentersX: [CGFloat] = []
    /// The tiles the icons were laid out from (one per item view), so the magnifier keeps the
    /// gaps before the groups and moves the dividers with the icons. Empty for layouts that
    /// are not a row of tiles (the Windows taskbar, the Control Strip).
    private var restTiles: [DockTile] = []
    private var runningBundleIDs: Set<String> = []
    private var lastItemBundleIDs: [String] = []
    /// The minimized windows the dock last heard of, by app and title.
    private var lastMinimizedSig: [String] = []

    /// The ids of the icon tiles the current list would make, as relayoutItems computes them.
    private func currentTileIDs() -> [String] {
        let scale = CGFloat(AppSettings.shared.dockIconScale) * dynamicScale
        let dock = ThemeManager.shared.activeTheme?.config.dock
        return iconDockTiles(iconSize: (dock?.iconSize ?? 48) * scale, spacing: (dock?.spacing ?? 4) * scale).map(\.id)
    }
    private var wsObserver: NSObjectProtocol?
    private var appsObserver: NSObjectProtocol?
    private var themeObserver: NSObjectProtocol?
    private var wsTerminateObserver: NSObjectProtocol?
    private var wsActivateObserver: NSObjectProtocol?
    /// Where a drop would land, along the dock's axis (x across, y down a vertical dock):
    /// between the icons it would fall between, drawn as the insertion line.
    private var dropMarker: CGFloat?
    /// Where a Windows taskbar keeps its pins, from the Start button to the divider; empty without
    /// Quick Launch (95, NT 4.0, 7, and while Longhorn's Sidebar holds it).
    private var quickLaunchFrame: NSRect = .zero
    /// Something that could be pinned is over the taskbar: Quick Launch is lit and, for a new pin,
    /// one place wider, so that there is a target even when it is empty (Audit 52).
    private var quickLaunchLit = false, quickLaunchRoom = false
    private var separatorX: CGFloat?
    private var startSeparatorX: CGFloat?
    private var separatorY: CGFloat?
    private var trashSeparatorX: CGFloat?
    /// A side dock's divider before its stacks, windows and Trash.
    private var trashSeparatorY: CGFloat?
    private var startButtonFrame: NSRect = .zero
    private var clockFrame: NSRect = .zero

    /// The clock well also contains status buttons. Keep their areas out of the
    /// clock button for both pointer input and VoiceOver exploration.
    private var clockButtonFrame: NSRect {
        guard !clockFrame.isEmpty else { return .zero }
        let icons = RetroFrameTheme.key() == "win7"
            ? [win7NetFrame, win7VolFrame, trayBatteryFrame]
            : [trayNetworkFrame, trayBatteryFrame, trayIconFrame, trayDiskFrame, traySpeakerFrame] + aquaTray.map(\.frame)
        let rightmost = icons.filter { !$0.isEmpty && $0.intersects(clockFrame) }.map(\.maxX).max()
        let left = min(clockFrame.maxX, rightmost.map { $0 + 4 } ?? clockFrame.minX)
        return NSRect(x: left, y: clockFrame.minY, width: clockFrame.maxX - left, height: clockFrame.height)
    }
    /// Windows 7's Show Desktop strip at the right end of the taskbar (Aero Peek).
    private var peekFrame: NSRect = .zero
    private var peekHovered = false
    private var clockTimer: Timer?
    private var clockString: String = ""
    private var startButtonIcon: NSImage?
    private var startButtonImages: (normal: NSImage, hover: NSImage, pressed: NSImage)?
    var startButtonPressed = false
    /// Drawn pressed while the mouse is down on it AND while its Start menu is open, as every
    /// Windows from 95 to 7 kept it.
    private var startButtonDown: Bool { startButtonPressed || startMenuPanel?.isVisible == true }
    private var startButtonHovered = false
    private var diskFreeFrame: NSRect = .zero
    private var diskFreeLabel: String = ""   // e.g. "APFS"
    private var diskFreeValue: String = ""   // e.g. "150"
    private var diskFreeUnit: String = ""    // e.g. "GB Free"
    private var trayIconFrame: NSRect = .zero  // ICQ tray icon (right of clock)
    /// The tray speaker for the classic Windows themes. Win7 has its own pair of glyphs.
    private var traySpeakerFrame: NSRect = .zero
    /// Windows 95's Pentium 120 profile: its IDE disk beside the speaker (Lastenheft 63, H09).
    private(set) var trayDiskFrame: NSRect = .zero
    private var trayDiskTip: NSView.ToolTipTag?
    /// addToolTip keeps its owner unretained, so the text lives here (a temporary crashed the app).
    private let trayDiskTipText: NSString = "IDE Hard Disk \u{00B7} 1.08 GB"
    /// A click put the keyboard on the disk cell: Shift+F10 or the menu key opens its menu (H10).
    private var trayDiskFocused = false { didSet { if oldValue != trayDiskFocused { setNeedsDisplay(trayDiskFrame.insetBy(dx: -3, dy: -3)) } } }
    private var diskKeyObserver: NSObjectProtocol?
    override var acceptsFirstResponder: Bool { trayDiskFocused }
    override func resignFirstResponder() -> Bool { trayDiskFocused = false; return true }
    override func keyDown(with event: NSEvent) {
        guard trayDiskFocused, !trayDiskFrame.isEmpty else { return super.keyDown(with: event) }
        switch Int(event.keyCode) {
        case 109 where event.modifierFlags.contains(.shift), 110: showDiskMenu()   // Shift+F10, the menu key
        case 53: trayDiskFocused = false; window?.makeFirstResponder(nil)          // Esc
        default: super.keyDown(with: event)
        }
    }
    private var trayNetworkFrame = NSRect.zero
    private var trayBatteryFrame = NSRect.zero

    // Both layout passes use the same hardware-dependent slots before the messenger.
    private func classicStatusSlots(at x: CGFloat, size: CGFloat, midY: CGFloat, hasBattery: Bool) -> CGFloat {
        let step = size + ClassicTrayLayout.gap
        let net = Self.trayShowsNetwork
        trayNetworkFrame = net ? NSRect(x: x, y: midY - size / 2, width: size, height: size) : .zero
        trayBatteryFrame = hasBattery ? NSRect(x: x + (net ? step : 0), y: midY - size / 2, width: size, height: size) : .zero
        return x + step * Self.statusSlots(hasBattery: hasBattery)
    }
    /// 64a W08: 95, NT 4.0, 98 and Me had no network icon in the tray (only a dial-up one).
    private static var trayShowsNetwork: Bool { TrayArt.current.map(TrayArt.showsNetwork) ?? true }
    private static func statusSlots(hasBattery: Bool) -> CGFloat { (trayShowsNetwork ? 1 : 0) + (hasBattery ? 1 : 0) }

    private var win7NetFrame: NSRect = .zero   // Win7 systray WLAN/network glyph (→ Network settings)
    private var win7VolFrame: NSRect = .zero   // Win7 systray volume glyph (→ Sound settings)
    private var magnificationTrackingArea: NSTrackingArea?
    private var startMenuPanel: StartMenuPanel?
    private var trashMonitorSource: DispatchSourceFileSystemObject?
    private var trashPollTimer: Timer?
    private var trashEmptyCached = true   // updated off-main via refreshTrashState()
    var magnificationOverflow: CGFloat = 0
    /// Extra width on each side of the window for magnification expansion
    var horizontalMagOverflow: CGFloat = 0
    /// Scale factor applied when the dock is too wide for the screen (1.0 = no shrink)
    var dynamicScale: CGFloat = 1.0
    /// Expanded dock bar rect during magnification (nil = use resting rect)
    private var magnifiedDockBarRect: NSRect?
    // Continuous eased magnification: a phase 0→1 ramps in/out so the bar AND icons
    // grow/shrink together (computed from the same phase each tick = always in sync).
    private var magPhase: CGFloat = 0
    private var magPhaseTarget: CGFloat = 0
    private var magTargetPoint: NSPoint = .zero
    private var magTimer: FrameTicker?
    private var magRampStart: CFTimeInterval = 0
    private var magRampFromPhase: CGFloat = 0
    private var magRestFrames: [NSRect] = []   // icon frames at rest (captured when magnify engages)
    private var magExitFrames: [NSRect] = []   // icon frames when the exit ramp began
    private var magExitBar: NSRect = .zero     // bar rect when the exit ramp began

    // Pac-Man pellet border animation (theme borderStyle == "pacman") — layer-based
    private var pacmanTimer: Timer?
    private var pacmanPhase: CGFloat = 0
    private var pacmanObserver: NSObjectProtocol?
    private var badgesObserver: NSObjectProtocol?
    private var attentionObserver: NSObjectProtocol?
    private var occlusionObserver: NSObjectProtocol?
    private var minimizedObserver: NSObjectProtocol?
    private var regularAppsObserver: NSObjectProtocol?
    private var explorerObserver: NSObjectProtocol?
    private var pelletLayer: CAShapeLayer?
    private var pacLayer: CAShapeLayer?
    private var pacmanConfiguredRect: NSRect = .zero
    private var pacmanConfiguredAnimated: Bool?
    private var pacPerimSegs: [(CGPoint, CGPoint)] = []
    private var pacPerimLen: [CGFloat] = []
    private var pacPerim: CGFloat = 0
    private var pacTopLen: CGFloat = 0
    private var pacPelletDists: [CGFloat] = []
    private var pacPelletR: CGFloat = 2.2
    private var pacRadius: CGFloat = 7
    private var pacLastEatenCount: Int = -1
    // Run-mode motion is now stateful (position + direction) so hovered icons can act as
    // barriers that reverse Pac-Man / the ghosts.
    private var pacDist: CGFloat = 0
    private var pacDir: CGFloat = 1        // +1 forward / -1 reversed
    private var pacBlockCooldown: Int = 0  // ticks to ignore barrier re-trigger after a bounce
    private var eatenPellets: Set<Int> = []
    // Perimeter positions of currently-hovered dock icons (bundleID → distance). A mover
    // heading into one of these is blocked and turns around.
    private var barrierDists: [String: CGFloat] = [:]
    private var pacmanConfiguredClock: Bool?
    private var pacmanIsClock = false

    // Doom Slayer — DOOM-themed counterpart to the Pac-Man border (borderStyle "doomslayer").
    private let doomSlayer = DoomSlayerController()
    private let emberRim = EmberRim()
    private var clockLabelLayers: [CATextLayer] = []
    private var lastClockHour: Int = -1
    // Ghosts that chase Pac-Man (spawned on icon hover; max 2).
    private final class PacGhost {
        let body = CAShapeLayer()
        var dist: CGFloat
        var dir: CGFloat = 1          // travel direction (+1/-1), flipped by barriers
        var blockCooldown: Int = 0    // ticks to keep the bounced direction after a barrier hit
        init(dist: CGFloat) { self.dist = dist }
    }
    private var ghosts: [PacGhost] = []
    private let maxGhosts = 2
    private var ghostCGImage: CGImage?
    // Cherry power-up: eating it lets Pac-Man hunt the ghosts for a while.
    private var cherryLayer: CALayer?
    private var cherryDist: CGFloat = 0
    private var nextCherryPhase: CGFloat = 150     // ~10s after start (15fps)
    private var poweredUntilPhase: CGFloat = -1

    // Control Strip state
    private var controlStripCollapsed = false
    private var controlStripLeftCap: NSImage?
    private var controlStripRightCap: NSImage?

    private var isVertical: Bool {
        ThemeManager.shared.activeTheme?.config.isVertical ?? false
    }

    /// Resolved dock edge: "bottom"/"left"/"right".
    private var dockPosition: String {
        ThemeManager.shared.activeTheme?.config.effectiveDockPosition ?? "bottom"
    }

    var hasStartButton: Bool {
        ThemeManager.shared.activeTheme?.config.hasStartButton ?? false
    }

    /// Longhorn's open Sidebar holds the clock and the tray (4074's desktop), so the taskbar has none.
    private var hasClock: Bool {
        (ThemeManager.shared.activeTheme?.config.hasClock ?? false) && !(RetroFrameTheme.isLonghorn && SidebarController.shared.isShown)
    }

    private var hasMagnification: Bool {
        (ThemeManager.shared.activeTheme?.config.hasMagnification ?? false) && AppSettings.shared.dockMagnification
    }

    private var hasTrash: Bool {
        ThemeManager.shared.activeTheme?.config.hasTrash ?? false
    }
    private var hasUrlLauncher: Bool {
        ThemeManager.shared.activeTheme?.config.hasUrlLauncher ?? false
    }
    /// DOOM logo launcher tile (Maiks Favourite II) — sits right of the trash, launches DOOM.
    private var hasDoomLauncher: Bool {
        ThemeManager.shared.activeTheme?.config.dock.borderStyle == "doomslayer"
    }
    /// Aspect ratio (w/h) of the DOOM logo, so its dock tile is as TALL as the icons (= trash)
    /// while keeping the wide wordmark un-squashed. Cached from the theme bundle.
    private var doomLogoAspectCache: CGFloat?
    private var doomLogoAspect: CGFloat {
        if let a = doomLogoAspectCache { return a }
        var a: CGFloat = 1.14
        if let url = ThemeManager.shared.activeTheme?.url.appendingPathComponent("doom-logo.png"),
           let img = NSImage(contentsOf: url), img.size.height > 0 {
            a = img.size.width / img.size.height
        }
        doomLogoAspectCache = a
        return a
    }
    private func doomTileWidth(_ iconSize: CGFloat) -> CGFloat { iconSize * doomLogoAspect }

    /// `DockView.iconDockTiles` with this dock's own state filled in. The pure function lives in
    /// DockTiles.swift so the sizing/layout invariant can be tested without a running dock.
    private func iconDockTiles(iconSize: CGFloat, spacing: CGFloat) -> [DockTile] {
        Self.iconDockTiles(taskbar: isWindowsTaskbar,
                           showQuickLaunch: ThemeManager.shared.activeTheme?.config.showQuickLaunch ?? false,
                           apps: AppManager.shared.apps.filter { !subdockMembers.contains($0.bundleID) },
                           transients: runningAppsNotInDock() + (!isWindowsTaskbar && AppDelegate.shared?.tvBrowser.isMinimizedToTask == true ? [TVBrowserWindow.dockTileID] : []),
                           transientsApart: ThemeManager.shared.activeTheme?.config.dock.runningAppsSeparator != false,
                           stacksOnRight: hasTrash && !isControlStrip,
                           hasDashboard: hasDashboard,
                           launchpad: ThemeManager.shared.activeTheme?.config.launchpadBundleID,
                           hasShowDesktop: hasShowDesktop,
                           hasUrlLauncher: hasUrlLauncher && !isControlStrip,
                           hasTrash: hasTrash && !isControlStrip,
                           hasDoomLauncher: hasDoomLauncher && !isControlStrip,
                           windows: isWindowsTaskbar || isControlStrip ? [] : MinimizeZoom.shared.windowTiles(),
                           subdocks: isWindowsTaskbar || isControlStrip ? [] : (ThemeManager.shared.activeTheme?.config.dock.subdocks ?? []).map(\.name),
                           dockies: isWindowsTaskbar || isControlStrip ? [] : (ThemeManager.shared.activeTheme?.config.dock.dockies ?? []),
                           iconSize: iconSize,
                           spacing: spacing,
                           groupGap: ThemeManager.shared.activeTheme.flatMap { t in t.config.dock.separatorGap.map { $0 * iconSize / max(1, t.config.dock.iconSize) } },
                           doomWidth: doomTileWidth(iconSize))
    }
    /// Apps that live in one of the theme's sub-docks, out of the main row.
    private var subdockMembers: Set<String> {
        guard !isWindowsTaskbar, !isControlStrip else { return [] }
        return Set((ThemeManager.shared.activeTheme?.config.dock.subdocks ?? []).flatMap(\.apps))
    }
    /// Win98-style taskbar (classic start menu): etched groove separators + Show Desktop.
    private var isClassicTaskbar: Bool {
        ThemeManager.shared.activeTheme?.config.dock.startMenuStyle == "classic"
    }
    /// Win98/XP-style taskbar: Quick Launch icons plus one elongated button per open window,
    /// rather than a row of dock tiles.
    private var isWindowsTaskbar: Bool {
        guard let t = ThemeManager.shared.activeTheme?.config else { return false }
        return t.dock.startMenuStyle == "classic" || t.isXPStartMenu
    }
    private var hasShowDesktop: Bool { isClassicTaskbar && !isVertical && !isControlStrip }
    /// Windows 95 to 2000's bar in its own pixels: one of them in points. The bar was 28 tall
    /// with a row of 22 for Start, Quick Launch and the tasks; every size below is Bevel95's
    /// measurement of 98 (docs/theme-spec.md, "The bar" to "Quick Launch") times this.
    /// Nil for OS/2's WarpCenter, which shares the classic menu but not the bar.
    private var win9xUnit: CGFloat? {
        guard isClassicTaskbar, !isVertical, !isControlStrip,
              ThemeManager.shared.activeTheme?.config.dock.startButtonStyle != "sunken" else { return nil }
        return dockBarRect.height / 28
    }

    /// On whole device pixels in the Windows 95 to 2000 bar: at 35 points its buttons fell on half
    /// ones, and their one-pixel edges blurred into two or three on a display without Retina.
    func onPixels(_ r: NSRect) -> NSRect {
        guard win9xUnit != nil else { return r }
        let s = window?.backingScaleFactor ?? 2
        let x = (r.minX * s).rounded() / s, y = (r.minY * s).rounded() / s
        return NSRect(x: x, y: y, width: (r.maxX * s).rounded() / s - x, height: (r.maxY * s).rounded() / s - y)
    }

    /// Vista's bar: the dock's factor, once (document 77); nil under every other theme.
    private var vistaUnit: CGFloat? { VistaTaskbar.isOn && !isControlStrip ? dockBarRect.height / VistaTaskbar.bar : nil }

    /// Windows XP · Aqua's bar: the dock's factor over its 36 points; nil under every other theme.
    private var aquaUnit: CGFloat? { XPAqua.isOn && !isVertical && !isControlStrip ? dockBarRect.height / XPAqua.bar : nil }
    /// Its tray's signs with the 16 points each is drawn in, and the ones a narrow bar leaves to the arrow.
    private var aquaTray: [(role: XPAqua.TrayRole, frame: NSRect)] = []
    private var aquaHidden: [XPAqua.TrayRole] = []
    private var aquaOpen: XPAqua.TrayRole?
    private var aquaTips: [(tag: NSView.ToolTipTag, text: NSString)] = []   // the texts too: see `trayDiskTipText`
    /// The windows behind », so that only one of them flies there.
    private var overflowModels: [TaskModel] = []

    /// The dotted focus frame inside the pressed Start button of 95, NT 4.0, 98 and Me, 3 pixels in;
    /// 2000 hides it until the keyboard is used.
    private func drawFocusDots(in r: NSRect, unit u: CGFloat) {
        let f = r.insetBy(dx: (3 * u).rounded(.down), dy: (3 * u).rounded(.down))
        let cols = Int(f.width), rows = Int(f.height)   // dots as wide as the button's edges
        NSColor.black.setFill()
        for row in 0..<rows {
            for col in 0..<cols where (row == 0 || row == rows - 1 || col == 0 || col == cols - 1) && (row + col) % 2 == 1 {
                NSRect(x: f.minX + CGFloat(col), y: f.maxY - CGFloat(row + 1), width: 1, height: 1).fill()
            }
        }
    }

    /// Mac OS X put Dashboard in the Dock right after Finder. Driven off the theme's own desktop
    /// icons so a theme that offers Dashboard at all offers it in both places.
    private var hasDashboard: Bool {
        ThemeManager.shared.activeTheme?.config.desktopIcons?.contains { $0.type == "dashboard" } == true
    }

    private var hasDiskFree: Bool {
        ThemeManager.shared.activeTheme?.config.hasDiskFree ?? false
    }

    private var hasGrip: Bool {
        ThemeManager.shared.activeTheme?.config.hasGrip ?? false
    }

    private var isControlStrip: Bool {
        ThemeManager.shared.activeTheme?.config.isControlStrip ?? false
    }

    /// Extra space at the top of a vertical dock for grip dots
    private var gripHeight: CGFloat {
        hasGrip && isVertical ? 22 : 0
    }

    /// The resting rect where the dock bar background is drawn (centered within wider window)
    private var dockBarRect: NSRect {
        if isVertical {
            // Vertical: magnification expands the bar THICKNESS (width axis) toward
            // the interior; the bar hugs the screen edge. Along the LONG axis the bar
            // spans the resting region, leaving headroom (horizontalMagOverflow per
            // side) for magnified icons to reflow into.
            let thickness = bounds.width - magnificationOverflow
            let x = (dockPosition == "right") ? magnificationOverflow : 0
            let len = bounds.height - horizontalMagOverflow * 2
            return NSRect(x: x, y: horizontalMagOverflow, width: thickness, height: len)
        }
        let barWidth = bounds.width - horizontalMagOverflow * 2
        let rim = ThemeManager.shared.activeTheme?.config.rimRoom ?? 0
        let barHeight = bounds.height - magnificationOverflow - rim
        return NSRect(x: horizontalMagOverflow, y: rim, width: barWidth, height: barHeight)
    }

    /// The rect to use for drawing — expands during magnification
    private var currentBarRect: NSRect {
        magnifiedDockBarRect ?? dockBarRect
    }

    /// The bottom of the bar, for running lights that sit on the shelf's front edge.
    var shelfBottomY: CGFloat { currentBarRect.minY }

    // MARK: - Dirty glass (Halloween)

    /// The grime on the Halloween dock's glass, made once: soft smears, drips running down from
    /// the top edge, dust, and dirt settled along the bottom. From a fixed seed, so the same
    /// dirt every time; laid over the bar as a layer and stretched with it, so magnifying the
    /// dock costs nothing.
    static let dirtImage: NSImage = {
        let size = NSSize(width: 900, height: 90)
        return NSImage(size: size, flipped: false) { r in
            var seed: UInt64 = 0x47_52_49_4D_45   // "GRIME"
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
            }
            let grime = NSColor(srgbRed: 0.55, green: 0.47, blue: 0.38, alpha: 1)
            // Dirt settled along the bottom.
            NSGradient(colors: [grime.withAlphaComponent(0.32), grime.withAlphaComponent(0)])?
                .draw(in: NSRect(x: 0, y: 0, width: r.width, height: r.height * 0.5), angle: 90)
            // Smears: soft blotches, lighter and darker.
            for _ in 0..<34 {
                let rad = 10 + rnd() * 46
                let c = NSPoint(x: rnd() * r.width, y: rnd() * r.height)
                let tone = rnd() > 0.5 ? NSColor(white: 0.85, alpha: 1) : grime
                NSGradient(colors: [tone.withAlphaComponent(0.08 + rnd() * 0.12), tone.withAlphaComponent(0)])?
                    .draw(fromCenter: c, radius: 0, toCenter: c, radius: rad, options: [])
            }
            // Drips: thin streaks running down from the top edge, fading as they go.
            for _ in 0..<9 {
                let x = rnd() * r.width, len = r.height * (0.3 + rnd() * 0.55), w = 1 + rnd() * 2.2
                let streak = NSRect(x: x, y: r.height - len, width: w, height: len)
                NSGradient(colors: [grime.withAlphaComponent(0), grime.withAlphaComponent(0.16 + rnd() * 0.12)])?
                    .draw(in: NSBezierPath(roundedRect: streak, xRadius: w / 2, yRadius: w / 2), angle: 90)
            }
            // Dust.
            for _ in 0..<260 {
                let d = 0.4 + rnd() * 1.3
                NSColor(white: 0.75 + rnd() * 0.25, alpha: 0.06 + rnd() * 0.18).setFill()
                NSBezierPath(ovalIn: NSRect(x: rnd() * r.width, y: rnd() * r.height, width: d, height: d)).fill()
            }
            return true
        }
    }()

    private var dirtLayer: CALayer?

    /// The dirt over the bar, under the icons (`dirtyGlass`), or none. Rounded by the layer's
    /// own corners, not a mask: a mask in the rubber band's shape was drawn again off screen at
    /// every step of the magnification, and the dock stuttered. The arch itself stays clear glass.
    private func updateDirt(rect: NSRect, radius: CGFloat, on: Bool) {
        guard on, let host = layer else { dirtLayer?.removeFromSuperlayer(); dirtLayer = nil; return }
        let dirt = dirtLayer ?? {
            let l = CALayer()
            l.contents = Self.dirtImage
            l.contentsGravity = .resize
            l.masksToBounds = true
            l.zPosition = -2
            host.addSublayer(l)
            dirtLayer = l
            return l
        }()
        guard dirt.frame != rect || dirt.cornerRadius != radius else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dirt.frame = rect
        dirt.cornerRadius = radius
        CATransaction.commit()
    }

    // MARK: - Rubber-band magnification (Halloween)

    /// The bar with its top edge lifted round magnified icons, as if a band lay over them: one
    /// smooth arch, flat where it meets the bar on either side. At rest it is the plain rounded bar.
    ///
    /// Everything about the arch moves continuously with the icons. It is centred on the icons'
    /// centre weighted by how much each grew, and as wide as it must be for each grown icon to
    /// stay under it, with the bar's own margin above the icons as the slack. Taken from the
    /// largest icon instead, the arch jumped a whole icon each time the largest one changed.
    /// `amount`: how much of the lift the band takes — 1 holding the icons, 0 back at rest after
    /// an icon tore out of it, a little below 0 as it springs back. `tear`: the rip the icon left
    /// — 0 closed, 1 open downward (torn walls down to the icon's top), below 0 the moment it
    /// tears, the torn ends flung up with the icon before they fall back into the rip.
    /// `ripX`: where the rip is — where the icon broke through, which it keeps.
    static func bulgePath(bar r: NSRect, radius: CGFloat, icons: [NSRect], amount: CGFloat = 1, tear: CGFloat = 0,
                          ripX: CGFloat? = nil) -> NSBezierPath {
        let rest = icons.map(\.height).min() ?? 0
        let lifted = icons.map { ($0, $0.height - rest) }.filter { $0.1 > 0.5 }
        let total = lifted.reduce(0) { $0 + $1.1 }
        guard let peak = lifted.map(\.1).max(), total > 0 else {
            return NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        }
        let centre = lifted.reduce(0) { $0 + $1.0.midX * $1.1 } / total
        let slack = max(0, (r.height - rest) / 2) * 0.8
        // A raised cosine, peak · ½(1 + cos(πd/h)): each icon needs it to reach (lift − slack) at
        // its far top corner, which is a continuous width for each.
        var half = rest * 1.5
        for (f, lift) in lifted where lift - slack > 0 {
            let d = abs(f.midX - centre) + f.width / 2
            let need = min(1, 2 * (lift - slack) / peak - 1)
            half = max(half, .pi * d / acos(max(-1, need)))
        }
        let big = icons.max(by: { $0.height < $1.height })?.width ?? rest
        let open = min(1, abs(tear))
        let ripHalf = big * (tear >= 0 ? 0.62 : 0.75) * open
        let ripDepth = max(0, (r.height - rest) / 2) + rest * 0.3
        let ripUp = rest * 0.5 * open
        func top(_ x: CGFloat) -> CGFloat {
            let d = abs(x - centre)
            var y = d >= half ? r.maxY : r.maxY + peak * amount * 0.5 * (1 + cos(.pi * d / half))
            let rd = abs(x - (ripX ?? centre))
            guard ripHalf > 1, rd < ripHalf else { return y }
            if tear >= 0 {
                // The rip, open downward: steep torn walls, a ragged floor. Fixed sines, so the
                // same rip every time.
                let wall = pow(sin(.pi / 2 * (1 - rd / ripHalf)), 0.3)
                let rag = sin(x * 0.9) * 0.22 + sin(x * 2.3 + 1) * 0.14 + sin(x * 5.1) * 0.08
                y -= (y - r.maxY + ripDepth) * wall * (0.85 + rag) * min(1, tear * 1.4)
            } else {
                // The moment it tears: the torn ends flung up with the icon, before they fall.
                let tuft = pow(sin(.pi * rd / ripHalf), 0.7)
                let shards = 0.45 + 0.55 * abs(sin(x * 1.6)) * (0.75 + 0.25 * sin(x * 0.55 + 2))
                y += ripUp * tuft * shards
            }
            return y
        }
        let p = NSBezierPath()
        p.move(to: NSPoint(x: r.minX + radius, y: r.minY))
        p.line(to: NSPoint(x: r.maxX - radius, y: r.minY))
        p.appendArc(from: NSPoint(x: r.maxX, y: r.minY), to: NSPoint(x: r.maxX, y: r.minY + radius), radius: radius)
        p.line(to: NSPoint(x: r.maxX, y: top(r.maxX - radius) - radius))
        p.appendArc(from: NSPoint(x: r.maxX, y: top(r.maxX - radius)), to: NSPoint(x: r.maxX - radius, y: top(r.maxX - radius)), radius: radius)
        var x = r.maxX - radius
        while x > r.minX + radius { x -= 2; p.line(to: NSPoint(x: max(x, r.minX + radius), y: top(max(x, r.minX + radius)))) }
        p.appendArc(from: NSPoint(x: r.minX, y: top(r.minX + radius)), to: NSPoint(x: r.minX, y: top(r.minX + radius) - radius), radius: radius)
        p.line(to: NSPoint(x: r.minX, y: r.minY + radius))
        p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + radius, y: r.minY), radius: radius)
        p.close()
        return p
    }

    // MARK: - The band tearing (Halloween)

    /// How much of the lift the band takes now, and how fast that is changing: a spring between
    /// holding the icons (1) and lying back at rest (0).
    private var bandAmount: CGFloat = 1
    private var bandVelocity: CGFloat = 0
    /// The rip (see `bulgePath`): flung up at -0.9 when it tears, falling to 1, healing to 0.
    private var bandTear: CGFloat = 0
    private var bandTearVelocity: CGFloat = 0
    private var bandTorn = false
    private var bandTimer: FrameTicker?

    /// Past three quarters of its full magnification an icon tears out of the band, which springs
    /// back down with a shower of sparks; once it has shrunk below a third the band takes hold of
    /// it again. The gap between the two keeps it from snapping back and forth at one point.
    static func bandTears(growth: CGFloat, torn: Bool) -> Bool { torn ? growth > 0.33 : growth > 0.75 }

    /// The tear waiting for the mouse to stay: the icon it would tear, and the pending tear.
    private var tearCandidate: Int?
    private var tearPending: DispatchWorkItem?
    /// The icon that tore out, and where: the rip stays there until that icon is caught again.
    private var tornIndex: Int?
    private var ripX: CGFloat?

    private func updateBandTear(icons: [NSRect], maxScale: CGFloat, bar: NSRect) {
        let rest = icons.map(\.height).min() ?? 0
        guard rest > 0, maxScale > 1,
              let idx = icons.indices.max(by: { icons[$0].height < icons[$1].height }) else { return }
        func growth(_ i: Int) -> CGFloat { (icons[i].height - rest) / (rest * (maxScale - 1)) }
        if bandTorn {
            // Caught again once the icon that tore out has shrunk — wherever the mouse is now.
            if let t = tornIndex, t < icons.count, !Self.bandTears(growth: growth(t), torn: true) { setBandTorn(false, burstAt: nil) }
            return
        }
        let wants = Self.bandTears(growth: growth(idx), torn: false)
        // It tears only when the mouse stays on one icon for a second: sweeping along the dock
        // only stretches the band.
        guard wants else { tearPending?.cancel(); tearPending = nil; tearCandidate = nil; return }
        guard tearPending == nil || tearCandidate != idx else { return }
        tearPending?.cancel()
        tearCandidate = idx
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.bandTorn else { return }
            self.tearPending = nil
            let now = self.itemViews.map(\.frame)
            let rest = now.map(\.height).min() ?? 0
            guard idx < now.count, now.max(by: { $0.height < $1.height }) == now[idx],
                  rest > 0, (now[idx].height - rest) / (rest * (maxScale - 1)) > 0.75 else { return }
            self.tornIndex = idx
            self.ripX = now[idx].midX
            self.setBandTorn(true, burstAt: CGPoint(x: now[idx].midX, y: self.currentBarRect.maxY + (now[idx].height - rest) * 0.5))
        }
        tearPending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tearDwell, execute: work)
    }

    /// How long the mouse stays on an icon before it tears out of the band.
    static let tearDwell: TimeInterval = 0

    private func setBandTorn(_ torn: Bool, burstAt point: CGPoint?) {
        bandTorn = torn
        if torn {
            bandVelocity = -9   // a snap, so it overshoots below rest and wobbles
            bandTear = -0.9; bandTearVelocity = 0   // the torn ends go up with the icon first
            if let point { emberRim.burst(at: point) }
        }
        startBandSpring()
    }

    private func startBandSpring() {
        guard bandTimer == nil else { return }
        bandTimer = FrameTicker(view: self) { [weak self] timer in
            guard let self else { timer.stop(); return }
            let dt = timer.dt
            let target: CGFloat = self.bandTorn ? 0 : 1
            // A damped spring: stiff enough to snap, loose enough to wobble once.
            let force = -260 * (self.bandAmount - target) - 15 * self.bandVelocity
            self.bandVelocity += force * dt
            self.bandAmount += self.bandVelocity * dt
            // The rip: it bursts open, and closes slowly once the band holds the icon again.
            let ripTarget: CGFloat = self.bandTorn ? 1 : 0
            // Torn: the ends fall from up to down with one small bounce. Healing: slowly, no bounce.
            let stiffness: CGFloat = self.bandTorn ? 110 : 60
            let damping = (self.bandTorn ? 1.4 : 2) * sqrt(stiffness)
            let ripForce = -stiffness * (self.bandTear - ripTarget) - damping * self.bandTearVelocity
            self.bandTearVelocity += ripForce * dt
            self.bandTear += self.bandTearVelocity * dt
            if !self.bandTorn { self.bandTear = max(0, self.bandTear) }
            if abs(self.bandAmount - target) < 0.002, abs(self.bandVelocity) < 0.01,
               abs(self.bandTear - ripTarget) < 0.002, abs(self.bandTearVelocity) < 0.01 {
                self.bandAmount = target; self.bandVelocity = 0
                self.bandTear = ripTarget; self.bandTearVelocity = 0
                if !self.bandTorn { self.ripX = nil; self.tornIndex = nil }   // healed
                timer.stop(); self.bandTimer = nil
            }
            self.needsDisplay = true
        }
    }

    // MARK: - Mountain Lion shelf

    /// Height of the shelf's front face, the lit edge the running lights sit on.
    static var frostedFrontHeight: CGFloat { MavericksLook.isActive ? MavericksLook.frontHeight : 5 }

    /// The Mountain Lion floor: the front face across the whole width, and above it the glass
    /// surface running back with its sides drawn in, as Snow Leopard's did; the front corners
    /// a little rounded.
    static func frostedShelfPath(_ r: NSRect) -> NSBezierPath {
        let face = frostedFrontHeight, top = r.minY + face
        let lean = (r.maxY - top) * (MavericksLook.isActive ? MavericksLook.lean : CGFloat(tan(27.3 * Double.pi / 180)))
        let p = NSBezierPath()
        p.move(to: NSPoint(x: r.minX + 2, y: r.minY))
        p.line(to: NSPoint(x: r.maxX - 2, y: r.minY))
        p.appendArc(from: NSPoint(x: r.maxX, y: r.minY), to: NSPoint(x: r.maxX, y: r.minY + 2), radius: 2)
        p.line(to: NSPoint(x: r.maxX, y: top))
        // The back corners are rounded too, as on Mountain Lion's shelf.
        p.appendArc(from: NSPoint(x: r.maxX - lean, y: r.maxY), to: NSPoint(x: r.minX + lean, y: r.maxY), radius: 4)
        p.appendArc(from: NSPoint(x: r.minX + lean, y: r.maxY), to: NSPoint(x: r.minX, y: top), radius: 4)
        p.line(to: NSPoint(x: r.minX, y: top))
        p.line(to: NSPoint(x: r.minX, y: r.minY + 2))
        p.appendArc(from: NSPoint(x: r.minX, y: r.minY), to: NSPoint(x: r.minX + 2, y: r.minY), radius: 2)
        p.close()
        return p
    }

    /// Frosted glass, lighter and less see-through than Snow Leopard's, lit along the back; a
    /// darker front face under a bright edge. `alpha` is the user's dock transparency.
    static func drawFrostedShelf(_ r: NSRect, alpha: CGFloat) {
        let path = frostedShelfPath(r)
        let top = r.minY + frostedFrontHeight
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        // Silver-grey glass, measured off a Mountain Lion dock: about 0.86 at the lit front,
        // 0.55 at the back, a touch of blue in it.
        NSGradient(colors: [NSColor(srgbRed: 0.84, green: 0.87, blue: 0.88, alpha: 0.92 * alpha),
                            NSColor(srgbRed: 0.52, green: 0.58, blue: 0.63, alpha: 0.85 * alpha)])?
            .draw(in: NSRect(x: r.minX, y: top, width: r.width, height: r.maxY - top), angle: 90)
        if MavericksLook.isActive {   // a flat grey face under one white point
            NSColor(srgbRed: 0.54, green: 0.59, blue: 0.64, alpha: 0.96 * alpha).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: top - 1 - r.minY).fill()
            NSColor.white.withAlphaComponent(alpha).setFill()
            NSRect(x: r.minX, y: top - 1, width: r.width, height: 1).fill()
        } else {
            NSGradient(colors: [NSColor(srgbRed: 0.56, green: 0.58, blue: 0.62, alpha: 0.92 * alpha),
                                NSColor(srgbRed: 0.68, green: 0.70, blue: 0.73, alpha: 0.92 * alpha)])?
                .draw(in: NSRect(x: r.minX, y: r.minY, width: r.width, height: frostedFrontHeight), angle: 90)
            NSColor.white.withAlphaComponent(0.85 * alpha).setFill()
            NSRect(x: r.minX, y: top - 0.5, width: r.width, height: 1).fill()            // the lit front edge
        }
        NSColor.white.withAlphaComponent(0.55 * alpha).setFill()
        NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()            // the back edge
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.22 * alpha).setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }

    /// Background + border paths for a vertical dock: flush (square) on the
    /// screen-edge side, rounded on the other three. The border path is open and
    /// covers only the top, bottom, and interior sides (no border on the edge side).
    private func verticalBarPaths(rect: NSRect, radius r: CGFloat) -> (fill: NSBezierPath, border: NSBezierPath) {
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        let fill = NSBezierPath()
        let border = NSBezierPath()
        if dockPosition == "right" {
            // Flush on the RIGHT (screen edge); rounded on the LEFT (interior).
            fill.move(to: NSPoint(x: maxX, y: minY))
            fill.line(to: NSPoint(x: maxX, y: maxY))
            fill.appendArc(from: NSPoint(x: minX, y: maxY), to: NSPoint(x: minX, y: minY), radius: r)
            fill.appendArc(from: NSPoint(x: minX, y: minY), to: NSPoint(x: maxX, y: minY), radius: r)
            fill.close()
            border.move(to: NSPoint(x: maxX, y: maxY))
            border.appendArc(from: NSPoint(x: minX, y: maxY), to: NSPoint(x: minX, y: minY), radius: r)
            border.appendArc(from: NSPoint(x: minX, y: minY), to: NSPoint(x: maxX, y: minY), radius: r)
            border.line(to: NSPoint(x: maxX, y: minY))
        } else {
            // Flush on the LEFT (screen edge); rounded on the RIGHT (interior).
            fill.move(to: NSPoint(x: minX, y: minY))
            fill.line(to: NSPoint(x: minX, y: maxY))
            fill.appendArc(from: NSPoint(x: maxX, y: maxY), to: NSPoint(x: maxX, y: minY), radius: r)
            fill.appendArc(from: NSPoint(x: maxX, y: minY), to: NSPoint(x: minX, y: minY), radius: r)
            fill.close()
            border.move(to: NSPoint(x: minX, y: maxY))
            border.appendArc(from: NSPoint(x: maxX, y: maxY), to: NSPoint(x: maxX, y: minY), radius: r)
            border.appendArc(from: NSPoint(x: maxX, y: minY), to: NSPoint(x: minX, y: minY), radius: r)
            border.line(to: NSPoint(x: minX, y: minY))
        }
        return (fill, border)
    }

    var onContextMenu: ((String, NSPoint) -> Void)?
    var onDockContextMenu: ((NSPoint) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        registerForDraggedTypes([.fileURL, .retromacDockItem, .retromacProgram])
        setupObservers()
        schedulePassThroughPoll(fast: false)
    }

    /// The window keeps empty room above the bar for magnified icons, and a transparent window
    /// still takes every click in its frame: the window underneath could not be clicked,
    /// resized or scrolled there. So the dock listens only over the bar and its icons, or all
    /// of it while it magnifies. With a button held it only starts listening (a file dragged
    /// in), never stops (an icon dragged out).
    private var passThroughPoll: Timer?
    private var pollIsFast = false
    private var lastPointer = NSPoint.zero
    private var lastPointerMove = Date.distantPast

    /// 25 times a second while the pointer moves near the dock (or it magnifies), twice a second
    /// otherwise; the dock's own mouse-moved events check at once.
    private func schedulePassThroughPoll(fast: Bool) {
        passThroughPoll?.invalidate()
        pollIsFast = fast
        let t = Timer(timeInterval: fast ? 0.04 : 0.5, repeats: true) { [weak self] _ in self?.pollPassThrough() }
        t.tolerance = fast ? 0.01 : 0.1
        RunLoop.main.add(t, forMode: .common)
        passThroughPoll = t
    }

    private func pollPassThrough() {
        guard let win = window else { return }
        let m = NSEvent.mouseLocation
        if m != lastPointer { lastPointer = m; lastPointerMove = Date() }
        let fast = isMagnifying || (win.frame.insetBy(dx: -48, dy: -48).contains(m) && Date().timeIntervalSince(lastPointerMove) < 1)
        if fast != pollIsFast { schedulePassThroughPoll(fast: fast) }
        updatePassThrough()
    }

    private func updatePassThrough() {
        guard let win = window else { return }
        let local = convert(win.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let listen = isMagnifying || !bounds.contains(local) || listens(at: local)
        guard win.ignoresMouseEvents == listen, listen || NSEvent.pressedMouseButtons == 0 else { return }
        win.ignoresMouseEvents = !listen
        // Deaf, the dock hears no mouse-moved events: watch closely until the pointer is on an icon again.
        if !listen, !pollIsFast { lastPointerMove = Date(); schedulePassThroughPoll(fast: true) }
    }

    /// Over the bar as drawn or an icon where it stands now (an icon may stand above the bar);
    /// the gaps between icons above a short 3D shelf and its slanted ends are not the dock's.
    private func listens(at p: NSPoint) -> Bool {
        // Vista: the bar to the pixel and the orb's round over it; what lies beside the orb is the window below's.
        if vistaUnit != nil { return dockBarRect.contains(p) || onStart(p) }
        return onDrawnBar(p, currentBarRect.insetBy(dx: -2, dy: -2))
            || itemViews.contains { ((($0.layer?.presentation() ?? $0.layer)?.frame ?? $0.frame).insetBy(dx: -2, dy: -2)).contains(p) }
    }

    /// The 3D shelves as drawn: only the lower 55 % of the bar, the ends leaning in toward the
    /// back (Snow Leopard's glass, Mountain Lion's frost). Keep in sync with the 3D floorY in the layout.
    /// How much of the bar's height the 3D shelf takes. Snow Leopard's glass is about nine
    /// tenths as deep as the icons' pictures are tall (49 under 54 in 10.6.6), and a picture
    /// fills about three quarters of its 52-point tile here; Mountain Lion's frost differs.
    static func shelfFraction(frosted: Bool) -> CGFloat { frosted ? 0.55 : 0.505 }

    /// The tile's middle below the shelf's back edge, in tiles (negative: above it). The pictures
    /// sit a little low in their tiles, and on 10.6.6 a picture's middle is on the shelf's back
    /// edge, so Snow Leopard's tiles stand slightly higher (measured on the Finder's picture).
    static func shelfIconDrop(frosted: Bool) -> CGFloat { frosted ? 0 : -0.06 }

    /// Icons at rest on Snow Leopard's shelf stand where the magnified layout puts them.
    private func restIconY(_ theme: DockThemeConfig, bar: NSRect, iconSize: CGFloat, scale: CGFloat) -> CGFloat {
        if theme.has3DShelf && !theme.hasFrostedShelf && !theme.isVertical {
            return bar.minY + bar.height * Self.shelfFraction(frosted: false) - iconSize * (0.5 + Self.shelfIconDrop(frosted: false))
        }
        return bar.minY + (bar.height - iconSize) / 2 + labelLift(theme, scale: scale)
    }

    static func shelfPath(_ rect: NSRect, frosted: Bool) -> NSBezierPath {
        let shelfRect = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * shelfFraction(frosted: frosted))
        if frosted { return frostedShelfPath(shelfRect) }
        // Snow Leopard glass shelf: side walls converge toward the back (top).
        // Target angles measured from the real dock (from vertical): left 26.7°,
        // right 27.9°. inset = shelf height * tan(angle). Asymmetric on purpose.
        let leftInset  = shelfRect.height * CGFloat(tan(26.7 * Double.pi / 180))
        let rightInset = shelfRect.height * CGFloat(tan(27.9 * Double.pi / 180))
        let path = NSBezierPath()
        path.move(to: NSPoint(x: shelfRect.minX, y: shelfRect.minY))
        path.line(to: NSPoint(x: shelfRect.maxX, y: shelfRect.minY))
        path.line(to: NSPoint(x: shelfRect.maxX - rightInset, y: shelfRect.maxY))
        path.line(to: NSPoint(x: shelfRect.minX + leftInset, y: shelfRect.maxY))
        path.close()
        return path
    }

    /// `p` on the bar `rect` as it is drawn: a 3D shelf's own outline, any other bar its rect.
    private func onDrawnBar(_ p: NSPoint, _ rect: NSRect) -> Bool {
        guard let t = ThemeManager.shared.activeTheme?.config, t.has3DShelf, !t.isVertical else { return rect.contains(p) }
        return Self.shelfPath(rect, frosted: t.hasFrostedShelf).contains(p)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let o = stackObserver { NotificationCenter.default.removeObserver(o) }
        passThroughPoll?.invalidate()
        belowDockWatch?.invalidate()
        magTimer?.stop()
        bandTimer?.stop()
        slideTimer?.stop()
        clockTimer?.invalidate()
        pacmanTimer?.invalidate()
        doomSlayer.teardown()
        emberRim.teardown()
        trashPollTimer?.invalidate()
        trashMonitorSource?.cancel()
        let wsNC = NSWorkspace.shared.notificationCenter
        if let obs = wsObserver { wsNC.removeObserver(obs) }
        if let obs = wsTerminateObserver { wsNC.removeObserver(obs) }
        if let obs = wsActivateObserver { wsNC.removeObserver(obs) }
        if let obs = appsObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = themeObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = badgesObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = attentionObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = pacmanObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = occlusionObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = minimizedObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = regularAppsObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = explorerObserver { NotificationCenter.default.removeObserver(obs) }
    }

    @objc private func p120Changed() {
        if trayDiskFrame.isEmpty == P120.shared.active { relayoutItems() } else { setNeedsDisplay(trayDiskFrame) }
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(p120Changed), name: P120.changed, object: nil)
        let nc = NSWorkspace.shared.notificationCenter
        wsObserver = nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            // The app is up: its icon stops hopping.
            if let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier {
                self?.stopBouncing(bid)
            }
            self?.updateRunningIndicators()
            // updateRunningIndicators fires onRunningAppsChanged immediately, but a just-launched
            // app often isn't a `.regular` process yet, so runningAppsNotInDock() excludes it and
            // the dock doesn't grow — and no further event arrives once it becomes regular. Re-run
            // the resize+relayout shortly after so the new app's transient tile actually appears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.onRunningAppsChanged?() }
        }

        let nc2 = NotificationCenter.default
        appsObserver = nc2.addObserver(forName: .dockAppsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildItems()
            self?.onRunningAppsChanged?()   // item count changed → resize the dock window to match
        }
        themeObserver = nc2.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in
            // The new theme may not have a "Show Desktop" tile — un-hide anything the old
            // theme's tile hid so those apps aren't stranded.
            DockView.restoreShowDesktop()
            self?.rebuildItems()
        }
        // Minimized windows of non-pinned apps surface as dock tiles; rebuild when they change.
        // Rebuild alone only refills the CURRENT window bounds — the tile count changed, so the
        // window must also resize, otherwise the dock stayed the wrong size until a hover/other
        // event forced a reposition (the "wrong size until mouse-over" bug on custom docks).
        minimizedObserver = nc2.addObserver(forName: .minimizedWindowsChanged, object: nil, queue: .main) { [weak self] _ in
            // Not during a genie: a rebuild in its flight stopped its frames for a tenth of a second.
            guard let self, !self.minimizedChangeWaits else { return }
            self.minimizedChangeWaits = true
            Genie.afterLanding { [weak self] in
                self?.minimizedChangeWaits = false
                self?.minimizedWindowsChanged()
            }
        }
        explorerObserver = nc2.addObserver(forName: ExplorerController.windowsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildItems()
            self?.onRunningAppsChanged?()   // the minimised player's tile comes and goes
        }
        // Unread counts from the Mac's Dock: onto the icons and taskbar buttons that are there.
        DockBadges.shared.start()
        badgesObserver = nc2.addObserver(forName: .dockBadgesChanged, object: nil, queue: .main) { [weak self] _ in
            self?.applyBadges()
        }
        DockAttention.shared.start()
        attentionObserver = nc2.addObserver(forName: .dockAttentionChanged, object: nil, queue: .main) { [weak self] _ in
            self?.applyAttention()
        }
        pacmanObserver = nc2.addObserver(forName: .pacmanAnimationChanged, object: nil, queue: .main) { [weak self] _ in
            self?.needsDisplay = true   // re-configure layers (draw() → updatePacmanBorder)
        }
        // Pause the Pac-Man animation while the dock window isn't visible (covered, other
        // Space, or display asleep) so it costs nothing in the background.
        occlusionObserver = nc2.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
            guard let self = self, (note.object as AnyObject?) === self.window else { return }
            self.refreshPacmanAnimationState()
            self.doomSlayer.refreshAnimationState(visible: self.window?.occlusionState.contains(.visible) ?? true)
            self.emberRim.refreshAnimationState(visible: self.window?.occlusionState.contains(.visible) ?? true)
        }

        let wsNC = NSWorkspace.shared.notificationCenter
        wsTerminateObserver = wsNC.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            // It quit before it had finished launching: nothing left to hop for.
            if let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier { self?.stopBouncing(bid) }
            self?.updateRunningIndicators()   // fires onRunningAppsChanged → dock shrinks past the quit app
        }
        wsActivateObserver = wsNC.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateRunningIndicators()
        }
        // An app that became regular after its launch (or stopped being one) gets or loses its tile.
        regularAppsObserver = nc2.addObserver(forName: .regularAppsChanged, object: nil, queue: .main) { [weak self] _ in
            if AppSettings.shared.dockShowRunningApps { self?.onRunningAppsChanged?() }
        }

        startTrashMonitor()
    }

    // MARK: - Trash Monitoring

    private func startTrashMonitor() {
        // ALWAYS poll — the fs-monitor below is a bonus and can fail (e.g. opening ~/.Trash is
        // TCC-gated); a failed open() used to return early and skip the poll entirely, so the
        // icon never updated.
        //
        // Every three seconds was far too often. Without Full Disk Access each answer costs a
        // Finder round trip over AppleScript on the main thread, and this timer plus the desktop
        // icons' own one made ~35 of those a minute. The monitor below and the desktop icons'
        // change notification are what make the icon react; this is only the safety net for when
        // neither fires, so it can be slow.
        trashPollTimer?.invalidate()
        trashPollTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            self?.refreshTrashState()
        }
        refreshTrashState()

        guard let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else { return }
        let fd = Darwin.open(trashURL.path, O_EVTONLY)
        guard fd >= 0 else { return }   // fs-monitor is optional; poll already covers us

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: .write,
            queue: .main
        )
        source.setEventHandler { [weak self] in
            // A real change: drop the shared answer so this asks Finder instead of being served
            // the cached one.
            TrashState.invalidate()
            self?.refreshTrashState()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        source.resume()
        trashMonitorSource = source
    }

    private func isTrashEmpty() -> Bool { trashEmptyCached }

    private func refreshTrashState() {
        TrashState.isEmpty { [weak self] empty in
            guard let self = self else { return }
            self.trashEmptyCached = empty
            self.updateTrashIcon()
        }
    }

    private func updateTrashIcon() {
        guard let theme = ThemeManager.shared.activeTheme?.config else { return }
        let iconSize = theme.dock.iconSize * dynamicScale
        for item in itemViews where item.bundleID == "__trash__" {
            let icon = trashIcon(size: iconSize)
            item.updateIcon(icon)
        }
    }

    func rebuildItems() {
        // Folders unpinned, or no longer piled in this theme, stop being watched (Audit 46).
        StackPreview.shared.keep(only: Set(AppManager.shared.apps.compactMap(\.folderPath).filter(Self.showsPile)))
        hoverNames.removeAll()
        itemViews.forEach { $0.removeFromSuperview() }
        itemViews.removeAll()
        taskButtonViews.forEach { $0.removeFromSuperview() }
        taskButtonViews.removeAll()
        overflowButton?.removeFromSuperview()
        overflowButton = nil
        // An open » list closes with its button; if the new bar has one again, it reopens there.
        // A menu of Windows XP · Aqua's tray stays: what it hangs from does not move.
        if aquaOpen == nil || !XPAqua.isOn {
            aquaOpen = nil
            reopenOverflow = overflowPanel?.isVisible == true
            DispatchQueue.main.async { [weak self] in self?.reopenOverflow = false }   // only for this rebuild
            overflowPanel?.onClose = nil
            overflowPanel?.dismiss()
        }
        separatorX = nil
        separatorY = nil
        trashSeparatorX = nil
        trashSeparatorY = nil
        startSeparatorX = nil
        restTiles = []
        startButtonIcon = nil
        startButtonImages = nil
        diskFreeFrame = .zero
        quickLaunchFrame = .zero
        aquaTray = []; aquaHidden = []; overflowModels = []

        guard let theme = ThemeManager.shared.activeTheme?.config else { return }
        let scale = CGFloat(AppSettings.shared.dockIconScale) * dynamicScale
        let iconSize = theme.dock.iconSize * scale
        let spacing = theme.dock.spacing * scale
        let padding = theme.dock.padding * scale
        let vertical = isVertical
        let barRect = dockBarRect

        // The row, enumerated once — see DockTiles.swift. relayoutItems() and requiredWidth()
        // read the same list.
        let tiles = iconDockTiles(iconSize: iconSize, spacing: spacing)
        // The Control Strip and the Windows taskbar have their own geometry below and take the
        // apps directly; everything else is driven by `tiles`.
        let apps = AppManager.shared.apps

        setupMagnificationTracking()

        if vertical {
            // Top→bottom, centred on the bar thickness, trash at the bottom. Same list and same
            // arithmetic as relayoutItems(), which is the point: the two used to space the stack
            // group differently, so a relayout quietly moved the icons rebuild had just placed.
            let bar = barRect
            let x = bar.midX - iconSize / 2
            var y = bar.maxY - padding - gripHeight
            for t in tiles {
                y -= t.gapBefore
                if t.separator == .transients { separatorY = y + (spacing + t.gapBefore) / 2 }   // mid-gap
                y -= iconSize
                addTile(t, frame: NSRect(x: x, y: y, width: iconSize, height: iconSize),
                        theme: theme, iconSize: iconSize)
                y -= spacing
            }
            restTiles = tiles
        } else if isControlStrip {
            // Mac OS 9 Control Strip layout: left cap PNG + icon modules + right cap PNG
            // Each module = icon + ▶ arrow, separated by grooves
            loadControlStripCaps()
            let arrowWidth: CGFloat = 14   // space for ▶ arrow after icon
            let grooveWidth: CGFloat = 2   // 1px dark + 1px light
            let scrollCellW: CGFloat = 12  // ◀ scroll-arrow cell before the first module
            var x = barRect.minX + controlStripLeadingCapWidth + scrollCellW + grooveWidth

            // Skip start button, clock, disk free, tray icon, trash for Control Strip
            startButtonFrame = .zero
            clockFrame = .zero
            clockTimer?.invalidate()
            clockTimer = nil
            trayIconFrame = .zero
            diskFreeFrame = .zero

            // Pinned apps
            for (i, app) in apps.enumerated() {
                let y = barRect.minY + (barRect.height - iconSize) / 2
                addItem(bundleID: app.bundleID,
                        frame: NSRect(x: x, y: y, width: iconSize, height: iconSize),
                        theme: theme, iconSize: iconSize)
                x += iconSize + arrowWidth
                if i < apps.count - 1 || !runningAppsNotInDock().isEmpty {
                    x += grooveWidth
                }
            }
            // Running apps not in dock (transient)
            let transientApps = runningAppsNotInDock()
            for (i, bundleID) in transientApps.enumerated() {
                let y = barRect.minY + (barRect.height - iconSize) / 2
                addItem(bundleID: bundleID,
                        frame: NSRect(x: x, y: y, width: iconSize, height: iconSize),
                        theme: theme, iconSize: iconSize)
                x += iconSize + arrowWidth
                if i < transientApps.count - 1 {
                    x += grooveWidth
                }
            }

        } else {
            var x = barRect.minX + padding + futuramaCapWidths().left

            if hasStartButton {
                loadStartButtonIcon()
                loadStartButtonImages()
                let isXP = theme.isXPStartMenu

                let btnHeight: CGFloat
                let btnWidth: CGFloat
                let btnY: CGFloat

                if let v = vistaUnit {   // the orb, over the bar's top edge
                    btnHeight = VistaTaskbar.overhangs ? VistaTaskbar.orb * v : barRect.height; btnWidth = btnHeight; btnY = 0
                } else if let a = aquaUnit {
                    btnHeight = barRect.height; btnWidth = XPAqua.start * a; btnY = 0
                } else if isXP, let imgs = startButtonImages {
                    // XP Luna bitmap start button: fills the full bar height (no top/bottom
                    // margin), width follows the sprite's aspect ratio, drawn 1:1.
                    btnHeight = barRect.height
                    btnY = 0
                    btnWidth = btnHeight * (imgs.normal.size.width / imgs.normal.size.height)
                } else if isXP {
                    // Fallback (no sprite): content-based programmatic green button.
                    btnHeight = barRect.height
                    btnY = 0
                    let iconSz = max(20, btnHeight * 0.52)
                    let label = theme.dock.startButtonLabel ?? "start"
                    let fontSize = max(15, btnHeight * 0.46)
                    let boldFont = NSFont.boldSystemFont(ofSize: fontSize)
                    let italicFont = NSFont(descriptor: boldFont.fontDescriptor.withSymbolicTraits(.italic), size: fontSize) ?? boldFont
                    let labelWidth = (label as NSString).size(withAttributes: [.font: italicFont]).width
                    btnWidth = 8 + iconSz + 3 + labelWidth + 7
                } else {
                    let isSunken = theme.dock.startButtonStyle == "sunken"
                    if isSunken, let imgs = startButtonImages {
                        // OS/2 WarpCenter: bitmap-based — use sprite aspect ratio
                        btnHeight = barRect.height
                        btnY = 0
                        let sliceW = imgs.normal.size.width
                        let sliceH = imgs.normal.size.height
                        btnWidth = btnHeight * (sliceW / sliceH)
                    } else if let u = win9xUnit {
                        // 98: 2 bevel + 2 padding, the 16 flag, 2, the bold label, 1, 2 + 2 (54 x 22 for "Start").
                        let label = theme.dock.startButtonLabel ?? "Start"
                        let labelWidth = label.isEmpty ? 0 : CGFloat(Win9xText.width(label, bold: true)) * Win9xText.pixel(u, scale: window?.backingScaleFactor ?? 2)
                        // shortcut: macOS's outline font sets "Start" 3 narrower than the bitmap font; the
                        // measured 54 holds for that label only, a theme's own label goes by its width.
                        btnWidth = label.isEmpty ? 24 * u : max(27 * u + labelWidth, label == "Start" ? 54 * u : 0)
                        btnHeight = 22 * u
                        btnY = barRect.minY + 2 * u
                    } else {
                        // Classic style: text-based sizing (bigger icon + label — Win95 taskbar)
                        let label = theme.dock.startButtonLabel ?? "Start"
                        let fontSize = max(13, iconSize * 0.55)
                        let font = NSFont.boldSystemFont(ofSize: fontSize)
                        let iconSz = max(18, iconSize * 0.78)
                        if label.isEmpty {
                            btnWidth = 4 + iconSz + 4
                        } else {
                            let pad: CGFloat = isSunken ? 4 : 6
                            let gap: CGFloat = isSunken ? 2 : 3
                            let labelWidth = (label as NSString).size(withAttributes: [.font: font]).width
                            btnWidth = pad + iconSz + gap + labelWidth + pad
                        }
                        if isSunken {
                            btnHeight = barRect.height
                            btnY = 0
                        } else {
                            btnHeight = barRect.height - 6
                            btnY = 3
                        }
                    }
                }

                let isSunkenLayout = theme.dock.startButtonStyle == "sunken"
                startButtonFrame = onPixels(NSRect(x: barRect.minX + (vistaUnit.map { VistaTaskbar.orbLeft * $0 } ?? win9xUnit.map { 2 * $0 } ?? (isXP || isSunkenLayout ? 0 : 3)), y: btnY, width: btnWidth, height: btnHeight))
                x = vistaUnit.map { barRect.minX + VistaTaskbar.quickLeft * $0 } ?? startButtonFrame.maxX + (aquaUnit.map { 6 * $0 } ?? spacing)
                if let u = win9xUnit {
                    // 98: an etched line 2 after Start, its grip, the first Quick Launch button at +11.
                    // 95 had no bands at all: its first task button sits 4 after Start.
                    if theme.showQuickLaunch {
                        startSeparatorX = startButtonFrame.maxX + 2 * u
                        x = startButtonFrame.maxX + 13 * u
                    } else {
                        x = startButtonFrame.maxX + 4 * u
                    }
                } else if isClassicTaskbar { startSeparatorX = x - spacing / 2; x += 2 }
            } else {
                startButtonFrame = .zero
            }

            // Right-side trays: clock + tray icon + disk free, positioned from right edge
            var rightEdge = barRect.maxX
            if RetroFrameTheme.isSeven && !isVertical {
                peekFrame = NSRect(x: rightEdge - 15, y: barRect.minY, width: 15, height: barRect.height)
                rightEdge -= 15
            } else {
                peekFrame = .zero
            }

            trayNetworkFrame = .zero
            trayBatteryFrame = .zero
            // Pre-calculate tray icon size for Win98/XP (needed to widen systray clockFrame)
            let hasTrayIcon: Bool
            let traySize: CGFloat
            let trayPad: CGFloat = 3
            // The Windows taskbars (95 to Vista) by their chrome, not their English names: a
            // theme saved under a new name keeps its tray.
            if ["win98", "winxp", "win7"].contains(RetroFrameTheme.key()) {
                hasTrayIcon = true
                traySize = (win9xUnit ?? vistaUnit).map { 16 * $0 } ?? max(14, iconSize * 0.55)
            } else {
                hasTrayIcon = false
                traySize = 0
            }
            // XP's tray is roomier than Win98's — it also carries the hidden-icons chevron —
            // and its speaker artwork is smaller in the frame than the ICQ badge next to it.
            // At Win98's 3pt gap and equal size the two read as one smudge.
            let isXPTray = theme.isXPStartMenu
            let speakerSize = isXPTray && TrayArt.current == nil ? traySize * 1.2 : traySize   // originals at their 16 px
            // Windows 95, 98 and Me share one tray and get one rhythm — see ClassicTrayLayout.
            // XP keeps its own spacing (chevron, larger speaker) and Windows 7 draws its own
            // glyphs in drawWin7Systray, so neither goes through it.
            let isClassicTray = hasTrayIcon && !isXPTray && RetroFrameTheme.key() != "win7"
            let speakerGap = isXPTray ? trayPad + 6 : (isClassicTray ? ClassicTrayLayout.gap : trayPad)
            let volumeOnly = isClassicTray && theme.dock.trayVolumeOnly == true

            if hasClock {
                updateClockString()
                startClockTimer()
                let isXP = theme.isXPStartMenu
                let clockFontSize = theme.dock.clockFontSize ?? max(11, iconSize * 0.45)
                let clockFont = NSFont.monospacedDigitSystemFont(ofSize: clockFontSize, weight: .regular)
                let clockTextWidth = win9xUnit.map { CGFloat(Win9xText.width(clockString)) * Win9xText.pixel($0, scale: window?.backingScaleFactor ?? 2) }
                    ?? (clockString as NSString).size(withAttributes: [.font: clockFont]).width
                var clockWidth = clockTextWidth + (isXP ? 20 : 16)
                // Widen systray for the tray icons. Adding the speaker without widening here is
                // what put it on top of the clock's first digit.
                if isClassicTray {
                    // Width follows from the gaps rather than the other way round, which is what
                    // let the three drift to 5, 3 and 11 points in the first place.
                    clockWidth = ClassicTrayLayout(iconSize: traySize,
                                                   hasSpeaker: SystemVolume.isAvailable && !volumeOnly,
                                                   clockTextWidth: clockTextWidth).width
                    if volumeOnly, !SystemVolume.isAvailable { clockWidth -= traySize + ClassicTrayLayout.gap }
                    if !volumeOnly, P120.shared.active { clockWidth += traySize + ClassicTrayLayout.gap }
                } else if hasTrayIcon {
                    clockWidth += traySize + trayPad * 2 + 2
                    if RetroFrameTheme.key() != "win7" && SystemVolume.isAvailable {
                        clockWidth += speakerSize + speakerGap
                    }
                    // On XP the ICQ icon is shifted right past the systray chevron, so
                    // reserve the extra clearance too (chevron half-width + gap).
                    if isXP {
                        clockWidth += max(14, iconSize * 0.55) * 0.9 + 2
                    }
                }
                if hasTrayIcon, !volumeOnly {
                    let hasBattery = MenuHardwareStatus.current.battery != nil
                    if RetroFrameTheme.key() == "win7" {
                        clockWidth += 42 + (hasBattery ? 22 : 0)   // the original chevron and 16 px glyphs
                    } else {
                        clockWidth += (traySize + ClassicTrayLayout.gap) * Self.statusSlots(hasBattery: hasBattery)
                    }
                }
                if let v = vistaUnit { clockWidth = vistaTrayWidth(v) }
                if let a = aquaUnit { clockWidth = layOutAquaTray(rightEdge: rightEdge, bar: barRect, unit: a) }
                let isSunkenClock = theme.dock.startButtonStyle == "sunken"
                if isXP || isSunkenClock {
                    clockFrame = NSRect(x: rightEdge - clockWidth, y: barRect.minY, width: clockWidth, height: barRect.height)
                } else {
                    if let u = win9xUnit {   // the well: in the 22-pixel button row, 2 from the edge
                        clockFrame = onPixels(NSRect(x: rightEdge - clockWidth - 2 * u, y: barRect.minY + 2 * u, width: clockWidth, height: 22 * u))
                    } else {
                    let clockHeight = barRect.height - 6
                    clockFrame = NSRect(x: rightEdge - clockWidth - 3, y: 3, width: clockWidth, height: clockHeight)
                    }
                }
                rightEdge = clockFrame.minX
            } else {
                clockFrame = .zero
                clockTimer?.invalidate()
                clockTimer = nil
            }

            // ICQ tray icon — inside the systray area for Windows 98 / Windows XP themes.
            // On XP the "show hidden icons" chevron is drawn centred on clockFrame.minX,
            // so it occupies the tray's left half-width. Shift the ICQ icon right past the
            // chevron's right half (≈ max(14, iconSize*0.55)*0.9) plus a small gap so they
            // don't overlap. Win98 has no chevron, so keep the tight original offset.
            if volumeOnly {   // the speaker in the messenger's place, the only one
                trayIconFrame = .zero
                traySpeakerFrame = SystemVolume.isAvailable && !clockFrame.isEmpty
                    ? NSRect(x: clockFrame.minX + ClassicTrayLayout.gap, y: clockFrame.midY - traySize / 2, width: traySize, height: traySize) : .zero
            } else if hasTrayIcon && !clockFrame.isEmpty {
                let trayStartX: CGFloat
                if theme.isXPStartMenu {
                    trayStartX = clockFrame.minX + max(14, iconSize * 0.55) * 0.9 + trayPad + 4
                } else {
                    trayStartX = clockFrame.minX + (isClassicTray ? ClassicTrayLayout.gap : trayPad + 2)
                }
                let messengerX = RetroFrameTheme.key() == "win7" ? trayStartX :
                    classicStatusSlots(at: trayStartX, size: traySize, midY: clockFrame.midY,
                                       hasBattery: MenuHardwareStatus.current.battery != nil)
                trayIconFrame = NSRect(
                    x: messengerX,
                    y: clockFrame.midY - traySize / 2,
                    width: traySize,
                    height: traySize
                )
                trayDiskFrame = isClassicTray && P120.shared.active
                    ? trayIconFrame.offsetBy(dx: traySize + ClassicTrayLayout.gap, dy: 0) : .zero
                // The speaker sat beside the other tray icons on every Windows of this era.
                // Skipped when the machine has no output whose volume we can actually move.
                traySpeakerFrame = (RetroFrameTheme.key() != "win7" && SystemVolume.isAvailable)
                    ? NSRect(x: (trayDiskFrame.isEmpty ? trayIconFrame : trayDiskFrame).maxX + speakerGap,
                             y: clockFrame.midY - speakerSize / 2,
                             width: speakerSize, height: speakerSize)
                    : .zero
            } else {
                trayIconFrame = .zero
                traySpeakerFrame = .zero
                trayDiskFrame = .zero
            }
            updateTrayDiskTip()

            if hasDiskFree {
                updateDiskFreeString()
                let fontSize = theme.dock.clockFontSize ?? max(11, iconSize * 0.45)
                let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
                let boldFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
                let labelW = (diskFreeLabel as NSString).size(withAttributes: [.font: font]).width
                let valueW = (diskFreeValue as NSString).size(withAttributes: [.font: boldFont]).width
                let unitW = (diskFreeUnit as NSString).size(withAttributes: [.font: font]).width
                // Layout: [pad] label [gap] [valueBox] [gap] unit [pad]
                let dfWidth: CGFloat = 8 + labelW + 6 + valueW + 8 + 6 + unitW + 8
                let isSunkenDF = theme.dock.startButtonStyle == "sunken"
                if isSunkenDF {
                    // OS/2 WarpCenter: the drive gauge comes before the object tray, as in Warp 4,
                    // in a place of its own: the tray and the window buttons start after it. It
                    // used to float between the bar's middle and the clock while the window
                    // buttons ran on to the clock underneath it (Lastenheft 32, P1).
                    diskFreeFrame = NSRect(x: x, y: barRect.minY, width: dfWidth, height: barRect.height)
                    x = diskFreeFrame.maxX + spacing
                } else {
                    diskFreeFrame = NSRect(x: rightEdge - dfWidth, y: barRect.minY, width: dfWidth, height: barRect.height)
                    rightEdge = diskFreeFrame.minX
                }
            } else {
                diskFreeFrame = .zero
            }

            // Win98 / XP show their open windows as elongated taskbar buttons (one per window),
            // plus a launch button for each pinned app that isn't running. Other horizontal
            // themes keep the classic icon tiles.
            let winTaskbar = theme.hasTaskButtons
            if winTaskbar && theme.isSuperbar {
                // Windows 7 has no Quick Launch: a program's pin and its windows share one button.
                let chevron = max(14, iconSize * 0.55) * 0.9 + 4
                addSuperbarGroups(startX: x, rightEdge: rightEdge - 2 - chevron, barRect: barRect, themePins: theme.dock.apps ?? [])
            } else if winTaskbar, let v = vistaUnit {
                addVistaStrip(startX: x, rightEdge: rightEdge, barRect: barRect, theme: theme, unit: v)
            } else if winTaskbar, let a = aquaUnit {
                addAquaStrip(startX: x, rightEdge: rightEdge, barRect: barRect, theme: theme, unit: a)
            } else if winTaskbar {
                // Authentic Win98/XP layout: Start | Quick Launch (pinned apps as small icon
                // tiles) | separator | task buttons (one elongated button per open window).
                // Windows 95 had no Quick Launch bar (it arrived with IE4/Win98) → skip it entirely.
                let quickLaunchStart = x
                // Longhorn's open Sidebar holds Quick Launch, so the taskbar has none (4074).
                if let u = win9xUnit, theme.showQuickLaunch {
                    // 98: touching 23 x 22 buttons, the 16 icon at +3,+3 (the item view insets its icon by 2).
                    let rowY = barRect.minY + 2 * u
                    func slot() -> NSRect {
                        let r = NSRect(x: x + 3 * u, y: rowY + 3 * u, width: 16 * u, height: 16 * u).insetBy(dx: -2, dy: -2)
                        x += 23 * u
                        return r
                    }
                    if hasShowDesktop { addShowDesktopItem(frame: slot(), theme: theme, iconSize: 16 * u + 4) }
                    for app in apps { addItem(bundleID: app.bundleID, frame: slot(), theme: theme, iconSize: 16 * u + 4) }
                    if quickLaunchRoom { x += 23 * u }
                } else if theme.showQuickLaunch && !SidebarController.shared.holdsQuickLaunch {
                    if hasShowDesktop {
                        addShowDesktopItem(frame: NSRect(x: x, y: barRect.minY + (barRect.height - iconSize) / 2,
                                                         width: iconSize, height: iconSize),
                                           theme: theme, iconSize: iconSize)
                        x += iconSize + spacing
                    }
                    for app in apps {
                        let y = barRect.minY + (barRect.height - iconSize) / 2
                        addItem(bundleID: app.bundleID,
                                frame: NSRect(x: x, y: y, width: iconSize, height: iconSize),
                                theme: theme, iconSize: iconSize)
                        x += iconSize + spacing
                    }
                    if quickLaunchRoom { x += iconSize + spacing }
                }
                if x > quickLaunchStart {   // 4 to the left of the first icon still mean the first place
                    quickLaunchFrame = NSRect(x: quickLaunchStart - 4, y: barRect.minY, width: x - quickLaunchStart + 4, height: barRect.height)
                }
                if let u = win9xUnit {
                    // 98: 4 face columns after the last button, the second line and grip, the tasks 11 after it.
                    if x > quickLaunchStart { separatorX = x + 4 * u; x += 15 * u }
                } else if x > quickLaunchStart {           // had quick-launch icons → divider before tasks
                    separatorX = x - spacing / 2
                    x += spacing
                }
                // Keep the tabs clear of the systray separator. On XP the "show hidden icons"
                // chevron straddles clockFrame.minX (its left half sits in the tab area), so
                // reserve that half-width; a small gap keeps Win98 off the divider too.
                var taskRightEdge = rightEdge - 2
                if theme.isXPStartMenu { taskRightEdge -= max(14, iconSize * 0.55) * 0.9 + 4 }
                addTaskButtonStrip(startX: x, rightEdge: taskRightEdge, barRect: barRect, theme: theme, iconSize: iconSize)
            } else {
                // One pass over the shared list — same order and same arithmetic as
                // relayoutItems(). The two used to be separate if-chains; when Dashboard was
                // added to the dock it reached three of the four places that enumerate the row
                // and not the fourth, so the bar came out a tile too narrow and the trash was
                // drawn beside it.
                let y = restIconY(theme, bar: barRect, iconSize: iconSize, scale: scale)
                for t in tiles {
                    if t.separator == .transients { separatorX = x + (t.gapBefore - spacing) / 2 }   // mid-gap
                    if t.separator == .rightGroup { trashSeparatorX = x + (t.gapBefore - spacing) / 2 }
                    x += t.gapBefore
                    addTile(t, frame: NSRect(x: x, y: y, width: t.width, height: iconSize),
                            theme: theme, iconSize: iconSize)
                    x += t.width + spacing
                }
                restTiles = tiles
            }
        }

        placeSeparators()
        lastItemBundleIDs = itemViews.map { $0.bundleID }
        launching.keys.forEach { startBounceIfLaunching($0) }   // a rebuilt tile keeps hopping
        applyAttention()
        restCentersX = itemViews.map { $0.frame.midX }
        updateRunningIndicators()
        needsDisplay = true
    }

    func relayoutItems() {
        guard let theme = ThemeManager.shared.activeTheme?.config else { return }
        let scale = CGFloat(AppSettings.shared.dockIconScale) * dynamicScale
        let iconSize = theme.dock.iconSize * scale
        let spacing = theme.dock.spacing * scale
        let padding = theme.dock.padding * scale

        // Same list rebuildItems() built the views from — if it no longer matches, the row's
        // contents changed and the views have to be made again.
        let tiles = iconDockTiles(iconSize: iconSize, spacing: spacing)
        if tiles.map({ $0.id }) != lastItemBundleIDs {
            rebuildItems()
            return
        }
        // A Windows taskbar places its Quick Launch icons, its divider and its task buttons in
        // one go; there is no second implementation of that here, so re-run the first one.
        if isWindowsTaskbar && !isControlStrip {
            rebuildItems()
            return
        }
        let vertical = isVertical
        let barRect = dockBarRect

        separatorX = nil
        separatorY = nil
        trashSeparatorX = nil
        trashSeparatorY = nil
        startSeparatorX = nil
        restTiles = []

        var idx = 0
        if vertical {
            // Icons are centred in the bar thickness and stacked top→bottom (Finder on top,
            // Trash at the bottom). One pass over the shared list, so this cannot drift from
            // rebuildItems() again — it had, spacing the stacks differently in each.
            let bar = dockBarRect
            let x = bar.midX - iconSize / 2
            var y = bar.maxY - padding - gripHeight
            for tile in tiles {
                guard idx < itemViews.count else { break }
                y -= tile.gapBefore
                if tile.separator == .transients { separatorY = y + (spacing + tile.gapBefore) / 2 }   // mid-gap
                y -= iconSize
                itemViews[idx].frame = NSRect(x: x, y: y, width: iconSize, height: iconSize)
                idx += 1
                y -= spacing
            }
            restTiles = tiles
            // Snapshot resting Y-centres for the frame-based magnifier (see restCentersY).
            restCentersY = itemViews.map { $0.frame.midY }
        } else if isControlStrip {
            // Mac OS 9 Control Strip relayout: left cap + icon modules + right cap
            let arrowWidth: CGFloat = 14
            let grooveWidth: CGFloat = 2
            let scrollCellW: CGFloat = 12  // ◀ scroll-arrow cell before the first module
            var x = barRect.minX + controlStripLeadingCapWidth + scrollCellW + grooveWidth

            startButtonFrame = .zero
            clockFrame = .zero
            trayIconFrame = .zero
            traySpeakerFrame = .zero
            trayNetworkFrame = .zero
            trayBatteryFrame = .zero
            diskFreeFrame = .zero

            // The Control Strip has no right-hand section, so nothing moves out of the row and
            // every pinned entry stays inline — it does not use the shared tile list.
            let apps = AppManager.shared.apps
            let transientApps = runningAppsNotInDock()
            let totalCount = apps.count + transientApps.count
            for i in 0..<apps.count {
                guard idx < itemViews.count else { break }
                let y = barRect.minY + (barRect.height - iconSize) / 2
                itemViews[idx].frame = NSRect(x: x, y: y, width: iconSize, height: iconSize)
                idx += 1
                x += iconSize + arrowWidth
                if i < apps.count - 1 || !transientApps.isEmpty {
                    x += grooveWidth
                }
            }
            for i in 0..<transientApps.count {
                guard idx < itemViews.count else { break }
                let y = barRect.minY + (barRect.height - iconSize) / 2
                itemViews[idx].frame = NSRect(x: x, y: y, width: iconSize, height: iconSize)
                idx += 1
                x += iconSize + arrowWidth
                if i < transientApps.count - 1 {
                    x += grooveWidth
                }
            }

        } else {
            var x = barRect.minX + padding + futuramaCapWidths().left

            if hasStartButton {
                loadStartButtonIcon()
                loadStartButtonImages()
                let isXP = theme.isXPStartMenu

                let btnHeight: CGFloat
                let btnWidth: CGFloat
                let btnY: CGFloat

                if let v = vistaUnit {   // the orb, over the bar's top edge
                    btnHeight = VistaTaskbar.overhangs ? VistaTaskbar.orb * v : barRect.height; btnWidth = btnHeight; btnY = 0
                } else if isXP, let imgs = startButtonImages {
                    btnHeight = barRect.height
                    let sliceW = imgs.normal.size.width
                    let sliceH = imgs.normal.size.height
                    btnWidth = btnHeight * (sliceW / sliceH)
                    btnY = 0
                } else if isXP {
                    let label = theme.dock.startButtonLabel ?? "start"
                    let fontSize = max(16, barRect.height * 0.47)
                    let boldFont = NSFont.boldSystemFont(ofSize: fontSize)
                    let font = NSFont(descriptor: boldFont.fontDescriptor.withSymbolicTraits(.italic), size: fontSize) ?? boldFont
                    let labelWidth = (label as NSString).size(withAttributes: [.font: font]).width
                    let iconSz = max(24, barRect.height * 0.60)
                    btnWidth = 8 + iconSz + 3 + labelWidth + 7
                    btnHeight = barRect.height
                    btnY = 0
                } else {
                    let isSunken = theme.dock.startButtonStyle == "sunken"
                    if isSunken, let imgs = startButtonImages {
                        // OS/2 WarpCenter: bitmap-based — use sprite aspect ratio
                        btnHeight = barRect.height
                        btnY = 0
                        let sliceW = imgs.normal.size.width
                        let sliceH = imgs.normal.size.height
                        btnWidth = btnHeight * (sliceW / sliceH)
                    } else {
                        let label = theme.dock.startButtonLabel ?? "Start"
                        let fontSize = max(11, iconSize * 0.45)
                        let font = NSFont.boldSystemFont(ofSize: fontSize)
                        let iconSz = max(14, iconSize * 0.55)
                        if label.isEmpty {
                            btnWidth = 4 + iconSz + 4
                        } else {
                            let pad: CGFloat = isSunken ? 4 : 6
                            let gap: CGFloat = isSunken ? 2 : 3
                            let labelWidth = (label as NSString).size(withAttributes: [.font: font]).width
                            btnWidth = pad + iconSz + gap + labelWidth + pad
                        }
                        if isSunken {
                            btnHeight = barRect.height
                            btnY = 0
                        } else {
                            btnHeight = barRect.height - 6
                            btnY = 3
                        }
                    }
                }

                let isSunkenLayout = theme.dock.startButtonStyle == "sunken"
                startButtonFrame = onPixels(NSRect(x: barRect.minX + (vistaUnit.map { VistaTaskbar.orbLeft * $0 } ?? win9xUnit.map { 2 * $0 } ?? (isXP || isSunkenLayout ? 0 : 3)), y: btnY, width: btnWidth, height: btnHeight))
                x = vistaUnit.map { barRect.minX + VistaTaskbar.quickLeft * $0 } ?? startButtonFrame.maxX + spacing
                if let u = win9xUnit {
                    // 98: an etched line 2 after Start, its grip, the first Quick Launch button at +11.
                    // 95 had no bands at all: its first task button sits 4 after Start.
                    if theme.showQuickLaunch {
                        startSeparatorX = startButtonFrame.maxX + 2 * u
                        x = startButtonFrame.maxX + 13 * u
                    } else {
                        x = startButtonFrame.maxX + 4 * u
                    }
                } else if isClassicTaskbar { startSeparatorX = x - spacing / 2; x += 2 }
            } else {
                startButtonFrame = .zero
            }

            // Right-side trays: clock + tray icon + disk free, positioned from right edge
            var rightEdge = barRect.maxX
            if RetroFrameTheme.isSeven && !isVertical {
                peekFrame = NSRect(x: rightEdge - 15, y: barRect.minY, width: 15, height: barRect.height)
                rightEdge -= 15
            } else {
                peekFrame = .zero
            }

            trayNetworkFrame = .zero
            trayBatteryFrame = .zero
            // Pre-calculate tray icon size for Win98/XP (needed to widen systray clockFrame)
            let hasTrayIcon: Bool
            let traySize: CGFloat
            let trayPad: CGFloat = 3
            // The Windows taskbars (95 to Vista) by their chrome, not their English names: a
            // theme saved under a new name keeps its tray.
            if ["win98", "winxp", "win7", "xpaqua", "xpbeos"].contains(RetroFrameTheme.key()) {
                hasTrayIcon = true
                traySize = (win9xUnit ?? vistaUnit).map { 16 * $0 } ?? max(14, iconSize * 0.55)
            } else {
                hasTrayIcon = false
                traySize = 0
            }
            // XP's tray is roomier than Win98's — it also carries the hidden-icons chevron —
            // and its speaker artwork is smaller in the frame than the ICQ badge next to it.
            // At Win98's 3pt gap and equal size the two read as one smudge.
            let isXPTray = theme.isXPStartMenu
            let speakerSize = isXPTray && TrayArt.current == nil ? traySize * 1.2 : traySize   // originals at their 16 px
            // Windows 95, 98 and Me share one tray and get one rhythm — see ClassicTrayLayout.
            // XP keeps its own spacing (chevron, larger speaker) and Windows 7 draws its own
            // glyphs in drawWin7Systray, so neither goes through it.
            let isClassicTray = hasTrayIcon && !isXPTray && RetroFrameTheme.key() != "win7"
            let speakerGap = isXPTray ? trayPad + 6 : (isClassicTray ? ClassicTrayLayout.gap : trayPad)
            let volumeOnly = isClassicTray && theme.dock.trayVolumeOnly == true

            if hasClock {
                updateClockString()
                startClockTimer()
                let isXP = theme.isXPStartMenu
                let clockFontSize = theme.dock.clockFontSize ?? max(11, iconSize * 0.45)
                let clockFont = NSFont.monospacedDigitSystemFont(ofSize: clockFontSize, weight: .regular)
                let clockTextWidth = win9xUnit.map { CGFloat(Win9xText.width(clockString)) * Win9xText.pixel($0, scale: window?.backingScaleFactor ?? 2) }
                    ?? (clockString as NSString).size(withAttributes: [.font: clockFont]).width
                var clockWidth = clockTextWidth + (isXP ? 20 : 16)
                // Widen systray for the tray icons. Adding the speaker without widening here is
                // what put it on top of the clock's first digit.
                if isClassicTray {
                    // Width follows from the gaps rather than the other way round, which is what
                    // let the three drift to 5, 3 and 11 points in the first place.
                    clockWidth = ClassicTrayLayout(iconSize: traySize,
                                                   hasSpeaker: SystemVolume.isAvailable && !volumeOnly,
                                                   clockTextWidth: clockTextWidth).width
                    if volumeOnly, !SystemVolume.isAvailable { clockWidth -= traySize + ClassicTrayLayout.gap }
                    if !volumeOnly, P120.shared.active { clockWidth += traySize + ClassicTrayLayout.gap }
                } else if hasTrayIcon {
                    clockWidth += traySize + trayPad * 2 + 2
                    if RetroFrameTheme.key() != "win7" && SystemVolume.isAvailable {
                        clockWidth += speakerSize + speakerGap
                    }
                    // On XP the ICQ icon is shifted right past the systray chevron, so
                    // reserve the extra clearance too (chevron half-width + gap).
                    if isXP {
                        clockWidth += max(14, iconSize * 0.55) * 0.9 + 2
                    }
                }
                if hasTrayIcon, !volumeOnly {
                    let hasBattery = MenuHardwareStatus.current.battery != nil
                    if RetroFrameTheme.key() == "win7" {
                        clockWidth += 42 + (hasBattery ? 22 : 0)   // the original chevron and 16 px glyphs
                    } else {
                        clockWidth += (traySize + ClassicTrayLayout.gap) * Self.statusSlots(hasBattery: hasBattery)
                    }
                }
                if let v = vistaUnit { clockWidth = vistaTrayWidth(v) }
                let isSunkenClock = theme.dock.startButtonStyle == "sunken"
                if isXP || isSunkenClock {
                    clockFrame = NSRect(x: rightEdge - clockWidth, y: barRect.minY, width: clockWidth, height: barRect.height)
                } else {
                    if let u = win9xUnit {   // the well: in the 22-pixel button row, 2 from the edge
                        clockFrame = onPixels(NSRect(x: rightEdge - clockWidth - 2 * u, y: barRect.minY + 2 * u, width: clockWidth, height: 22 * u))
                    } else {
                    let clockHeight = barRect.height - 6
                    clockFrame = NSRect(x: rightEdge - clockWidth - 3, y: 3, width: clockWidth, height: clockHeight)
                    }
                }
                rightEdge = clockFrame.minX
            } else {
                clockFrame = .zero
                clockTimer?.invalidate()
                clockTimer = nil
            }

            // ICQ tray icon — inside the systray area for Windows 98 / Windows XP themes.
            // On XP the "show hidden icons" chevron is drawn centred on clockFrame.minX,
            // so it occupies the tray's left half-width. Shift the ICQ icon right past the
            // chevron's right half (≈ max(14, iconSize*0.55)*0.9) plus a small gap so they
            // don't overlap. Win98 has no chevron, so keep the tight original offset.
            if volumeOnly {   // the speaker in the messenger's place, the only one
                trayIconFrame = .zero
                traySpeakerFrame = SystemVolume.isAvailable && !clockFrame.isEmpty
                    ? NSRect(x: clockFrame.minX + ClassicTrayLayout.gap, y: clockFrame.midY - traySize / 2, width: traySize, height: traySize) : .zero
            } else if hasTrayIcon && !clockFrame.isEmpty {
                let trayStartX: CGFloat
                if theme.isXPStartMenu {
                    trayStartX = clockFrame.minX + max(14, iconSize * 0.55) * 0.9 + trayPad + 4
                } else {
                    trayStartX = clockFrame.minX + (isClassicTray ? ClassicTrayLayout.gap : trayPad + 2)
                }
                let messengerX = RetroFrameTheme.key() == "win7" ? trayStartX :
                    classicStatusSlots(at: trayStartX, size: traySize, midY: clockFrame.midY,
                                       hasBattery: MenuHardwareStatus.current.battery != nil)
                trayIconFrame = NSRect(
                    x: messengerX,
                    y: clockFrame.midY - traySize / 2,
                    width: traySize,
                    height: traySize
                )
                trayDiskFrame = isClassicTray && P120.shared.active
                    ? trayIconFrame.offsetBy(dx: traySize + ClassicTrayLayout.gap, dy: 0) : .zero
                // The speaker sat beside the other tray icons on every Windows of this era.
                // Skipped when the machine has no output whose volume we can actually move.
                traySpeakerFrame = (RetroFrameTheme.key() != "win7" && SystemVolume.isAvailable)
                    ? NSRect(x: (trayDiskFrame.isEmpty ? trayIconFrame : trayDiskFrame).maxX + speakerGap,
                             y: clockFrame.midY - speakerSize / 2,
                             width: speakerSize, height: speakerSize)
                    : .zero
            } else {
                trayIconFrame = .zero
                traySpeakerFrame = .zero
                trayDiskFrame = .zero
            }
            updateTrayDiskTip()

            if hasDiskFree {
                updateDiskFreeString()
                let fontSize = theme.dock.clockFontSize ?? max(11, iconSize * 0.45)
                let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
                let boldFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
                let labelW = (diskFreeLabel as NSString).size(withAttributes: [.font: font]).width
                let valueW = (diskFreeValue as NSString).size(withAttributes: [.font: boldFont]).width
                let unitW = (diskFreeUnit as NSString).size(withAttributes: [.font: font]).width
                let dfWidth: CGFloat = 8 + labelW + 6 + valueW + 8 + 6 + unitW + 8
                let isSunkenDF = theme.dock.startButtonStyle == "sunken"
                if isSunkenDF {
                    // OS/2 WarpCenter: the drive gauge before the object tray. Keep this in sync with rebuildItems().
                    diskFreeFrame = NSRect(x: x, y: barRect.minY, width: dfWidth, height: barRect.height)
                    x = diskFreeFrame.maxX + spacing
                } else {
                    diskFreeFrame = NSRect(x: rightEdge - dfWidth, y: barRect.minY, width: dfWidth, height: barRect.height)
                    rightEdge = diskFreeFrame.minX
                }
            } else {
                diskFreeFrame = .zero
            }

            // One pass over the shared list. The Windows taskbar is not laid out here at all —
            // its Quick Launch group, divider and task-button strip are placed together in
            // rebuildItems(), and having a second, subtly different implementation here is what
            // made Show Desktop jump from the front of the group to the back after a relayout.
            let y = restIconY(theme, bar: barRect, iconSize: iconSize, scale: scale)
            for tile in tiles {
                guard idx < itemViews.count else { break }
                if tile.separator == .transients { separatorX = x + (tile.gapBefore - spacing) / 2 }   // mid-gap
                if tile.separator == .rightGroup { trashSeparatorX = x + (tile.gapBefore - spacing) / 2 }
                x += tile.gapBefore
                itemViews[idx].frame = NSRect(x: x, y: y, width: tile.width, height: iconSize)
                idx += 1
                x += tile.width + spacing
            }
            restTiles = tiles
        }

        restCentersX = itemViews.map { $0.frame.midX }
        placeSeparators()
        needsDisplay = true
    }

    /// Who asks for attention: the icon bounces or the first button of the program flashes, for
    /// macOS names the app, not the window.
    private func applyAttention() {
        let attention = DockAttention.shared
        for v in itemViews where !v.bundleID.hasPrefix("__") {
            if attention.bounces(v.bundleID) { startBounceIfLaunching(v.bundleID) }
            else if launching[v.bundleID] == nil { v.stopBouncing() }
        }
        var seen = Set<String>()
        for b in taskButtonViews { b.flash = seen.insert(b.bundleID).inserted ? attention.flash(b.bundleID) : nil }
    }

    private func applyBadges() {
        let badges = DockBadges.shared
        for v in itemViews { v.setBadge(badges.badge(for: v.bundleID), style: badges.style) }
        for b in taskButtonViews { b.badge = badges.badge(for: b.bundleID) }
    }

    private func addItem(bundleID: String, frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat, isTransient: Bool = false) {
        let itemView = DockItemView(bundleID: bundleID, frame: frame)
        itemView.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification

        // Check if this is a folder item
        if let app = AppManager.shared.apps.first(where: { $0.bundleID == bundleID }), app.isFolder,
           let folderPath = app.folderPath {
            if stackObserver == nil {
                stackObserver = NotificationCenter.default.addObserver(forName: DockStackController.openChanged, object: nil, queue: .main) { [weak self] n in
                    (n.userInfo?["paths"] as? [String])?.forEach { self?.refreshFolderTile($0) }
                }
            }
            folderTileSizes[folderPath] = iconSize
            let icon = folderIcon(path: folderPath, size: iconSize)
            itemView.updateIcon(icon)
            itemView.updateTheme(theme)
            itemView.onLeftClick = { [weak itemView] _ in
                guard FileManager.default.fileExists(atPath: folderPath) else { Self.offerRemoval(of: folderPath); return }
                // Themes with folder stacks fan out the folder's recent files; otherwise
                // a click just opens the folder in Finder.
                // A document kept in the dock opens like a double-click in Finder.
                guard theme.hasFolderStacks, StackOptions.isFolder(URL(fileURLWithPath: folderPath)),
                      let itemView = itemView, let win = itemView.window else {
                    NSWorkspace.shared.open(URL(fileURLWithPath: folderPath)); return
                }
                let rect = win.convertToScreen(itemView.convert(itemView.bounds, to: nil))
                DockStackController.shared.toggle(folderPath: folderPath, anchorScreenRect: rect)
            }
        } else if bundleID == TVBrowserWindow.dockTileID {
            // The minimised theme player, as its window sat in Mac OS X's Dock: a click brings it back.
            itemView.updateIcon(ThemeManager.shared.icon(for: "com.apple.QuickTimePlayerX", size: iconSize))
            itemView.updateTheme(theme)
            itemView.onLeftClick = { _ in AppDelegate.shared?.tvBrowser.task.restore() }
        } else {
            let icon: NSImage
            if isTransient && !ThemeManager.shared.hasThemedIcon(for: bundleID)
                && !theme.isPixelated && theme.icon.monochrome != true {
                // Transient (running) apps show their real system icon unless user set a
                // custom one — except in pixel/monochrome themes, where icon(for:)
                // pixelates/desaturates the real icon so the whole dock stays consistent,
                // and except apps the theme explicitly maps (e.g. Word/Chrome/Claude in
                // Futurama), which should wear their themed art whether pinned or running.
                icon = ThemeManager.shared.systemIcon(for: bundleID, size: iconSize)
            } else {
                icon = ThemeManager.shared.icon(for: bundleID, size: iconSize)
            }
            itemView.updateIcon(icon)
            itemView.updateTheme(theme)
            itemView.onLeftClick = { [weak self] bid in
                // Launchpad is RetroMac's own, over the desktop, as Lion and Mountain Lion had it.
                if bid == theme.launchpadBundleID { LaunchpadController.shared.toggle(); return }
                // Mac OS X bounced the icon of an application that was starting.
                // Not Launchpad: it opened over the desktop at once and never hopped (today's
                // Apps app reports no finished launch, so it hopped the full 20 seconds).
                if theme.dock.launchBounce == true, bid != theme.launchpadBundleID,
                   NSRunningApplication.runningApplications(withBundleIdentifier: bid).isEmpty {
                    self?.bounceWhileLaunching(bid)
                }
                // With the system Dock hidden, the app tile is how minimized windows come back:
                // the last one minimized, and only when none of the app's windows is open.
                MinimizedWindowTracker.shared.restoreForDockClick(bundleID: bid)
                AppLauncher.launchOrActivate(bundleID: bid) { [weak self] in self?.stopBouncing(bid) }
                self?.updateRunningIndicators()
            }
        }
        // Holding a dock icon opened its menu, except in 10.6, where it ran Exposé for that
        // application (MacDockGeneration).
        //
        // Attached to every real app tile, not only the ones AppManager knows: a running app that
        // is not pinned reaches the dock through runningAppsNotInDock(), so it is by definition
        // absent from that list — and those are the tiles you most want to hold. Whether the app
        // is running, and whether this theme is the one with the gesture, are both decided when
        // the press happens.
        if !bundleID.hasPrefix("__") {
            itemView.onLongPress = { [weak itemView] bid in
                let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first
                // 10.6 ran Exposé for a running app; 10.0 to 10.5 and Lion on open the menu.
                if let app, MacDockGeneration.current?.holdRunsExpose(appRunning: true) == true {
                    ExposeController.shared.show(.application(app.processIdentifier))
                    return
                }
                guard let v = itemView, let w = v.window else { return }
                let r = w.convertToScreen(v.convert(v.bounds, to: nil))
                v.onRightClick?(bid, NSPoint(x: r.midX, y: r.maxY))
            }
        }
        itemView.onRightClick = { [weak self] bid, point in
            self?.onContextMenu?(bid, point)
        }
        addSubview(itemView)
        itemViews.append(itemView)
        itemView.setBadge(DockBadges.shared.badge(for: bundleID), style: DockBadges.shared.style)
    }

    // MARK: - Launch bounce

    /// Apps whose icon is hopping, and until when at the latest (an app that never reports
    /// finishing its launch must not leave its icon hopping forever).
    private var launching: [String: Date] = [:]

    private func bounceWhileLaunching(_ bid: String) {
        launching[bid] = Date().addingTimeInterval(20)
        startBounceIfLaunching(bid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, let until = self.launching[bid], until <= Date() else { return }
            self.stopBouncing(bid)
        }
    }

    /// (Re)start the hop on `bid`'s current tile — also after a rebuild replaced the tile.
    private func startBounceIfLaunching(_ bid: String) {
        guard launching[bid] != nil || DockAttention.shared.bounces(bid), let item = itemViews.first(where: { $0.bundleID == bid }) else { return }
        let h = (ThemeManager.shared.activeTheme?.config.dock.iconSize ?? 48) * CGFloat(AppSettings.shared.dockIconScale) * dynamicScale * 0.5
        let offset: CGVector
        switch dockPosition {
        case "top":   offset = CGVector(dx: 0, dy: -h)
        case "left":  offset = CGVector(dx: h, dy: 0)
        case "right": offset = CGVector(dx: -h, dy: 0)
        default:      offset = CGVector(dx: 0, dy: h)
        }
        item.startBouncing(offset: offset)
    }

    private func stopBouncing(_ bid: String) {
        launching.removeValue(forKey: bid)
        guard !DockAttention.shared.bounces(bid) else { return }   // up, and asking for attention already
        itemViews.first(where: { $0.bundleID == bid })?.stopBouncing()
    }

    /// Mountain Lion and its forebears: the newest files piled up, live.
    /// Not Applications: its pile was the apps last installed, and the tile looked like one of them.
    /// Display as Folder or Stack on the tile's right-click overrides the theme either way.
    static func showsPile(_ path: String) -> Bool {
        StackOptions.load(path).display.map { $0 == .stack }
            ?? (ThemeManager.shared.activeTheme?.config.hasStackPreview == true && path != "/Applications")
    }

    private func folderIcon(path: String, size: CGFloat) -> NSImage {
        // A document kept in the dock (Audit 45, point 4): the user's own picture, else its Finder icon.
        if !StackOptions.isFolder(URL(fileURLWithPath: path)) {
            let custom = ThemeManager.shared.customIconPath(for: "__folder__" + path).flatMap(NSImage.init(contentsOfFile:))
            let img = custom ?? (NSWorkspace.shared.icon(forFile: path).copy() as! NSImage)
            img.size = NSSize(width: size, height: size)
            return img
        }
        // An open stack's tile turns into the arrow that closes it, as 10.5 to 10.9 drew it.
        if ThemeManager.shared.activeTheme?.config.hasStackPreview == true, DockStackController.shared.openPath == path {
            return StackPreview.openArrow(size: size)
        }
        if Self.showsPile(path) {
            // The dock drawing now: each theme change builds a new one, and the first had kept the call.
            StackPreview.shared.onChange = { [weak self] folder in self?.refreshFolderTile(folder) }
            let theme = ThemeManager.shared.activeTheme?.config
            let zoom = theme?.hasMagnification == true && AppSettings.shared.dockMagnification ? max(1, theme?.magnificationMaxScale ?? 1) : 1
            if let pile = StackPreview.shared.icon(for: path, size: size, density: window?.backingScaleFactor ?? 2, zoom: zoom) { return pile }
        }
        // The picture the user chose for this folder (Settings ▸ the item's icon) comes first,
        // as it does for an app; folders ignored it.
        if let custom = ThemeManager.shared.customIconPath(for: "__folder__" + path),
           let img = NSImage(contentsOfFile: custom) {
            img.size = NSSize(width: size, height: size)
            return img
        }
        // Theme-mapped folder art. iconMappings is keyed by the dock's synthetic folder id, so
        // a manifest can name any folder — see ThemeBundle.iconURL(for:) for the "~" folding.
        if let url = ThemeManager.shared.activeTheme?.iconURL(for: "__folder__" + path),
           let img = NSImage(contentsOf: url) {
            img.size = NSSize(width: size, height: size)
            return img
        }
        // Themed Downloads icon (e.g. Maiks Favourite's retro folder.icns), shown crisp — for the
        // user's Downloads and for any folder called Downloads (one on an external disk).
        let isDownloads: Bool = {
            if URL(fileURLWithPath: path).lastPathComponent.caseInsensitiveCompare("Downloads") == .orderedSame { return true }
            guard let downloads = try? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: false) else { return false }
            return URL(fileURLWithPath: path).standardizedFileURL == downloads.standardizedFileURL
        }()
        if isDownloads, let dir = ThemeManager.shared.activeTheme?.iconsDirectory {
            let custom = dir.appendingPathComponent("downloads.icns")
            if let img = NSImage(contentsOf: custom) {
                img.size = NSSize(width: size, height: size)
                return img
            }
        }
        let img = NSWorkspace.shared.icon(forFile: path)
        img.size = NSSize(width: size, height: size)
        return img
    }

    /// A folder's pile again, after a file arrived or a preview came in.
    /// A display of another density: the piles are painted for the one the dock is on.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        folderTileSizes.keys.filter(Self.showsPile).forEach(refreshFolderTile)
    }

    /// What a kept folder or document points to is gone (or its disk is not there): say so, and
    /// offer to take the tile off. Nothing happened on a click before.
    private static func offerRemoval(of path: String) {
        let alert = NSAlert()
        alert.messageText = String(format: L("“%@” can’t be opened because the original item can’t be found."), (path as NSString).lastPathComponent)
        alert.addButton(withTitle: L("OK"))
        alert.addButton(withTitle: L("Remove from Dock"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        AppManager.shared.removeApp(bundleID: "__folder__" + path)
    }

    func refreshFolderTile(_ folder: String) {
        guard let item = itemViews.first(where: { $0.bundleID == "__folder__" + folder }),
              let size = folderTileSizes[folder] else { return }
        item.updateIcon(folderIcon(path: folder, size: size))
    }
    /// The size each folder tile was drawn at, so a refreshed pile matches the icons beside it.
    private var folderTileSizes: [String: CGFloat] = [:]
    private var stackObserver: NSObjectProtocol?

    private func addTrashItem(frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let item = DockItemView(bundleID: "__trash__", frame: frame)
        item.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification
        let icon = trashIcon(size: iconSize)
        item.updateIcon(icon)
        item.updateTheme(theme)
        item.onLeftClick = { _ in
            if let trashURL = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false) {
                NSWorkspace.shared.open(trashURL)
            }
        }
        item.onRightClick = { [weak self] bid, point in
            self?.onContextMenu?(bid, point)
        }
        addSubview(item)
        itemViews.append(item)
    }

    static let urlLauncherDefault = "https://myretromac.app"
    static var urlLauncherURL: String {
        UserDefaults.standard.string(forKey: "urlLauncherURL") ?? urlLauncherDefault
    }

    // MARK: - Win98/XP task buttons

    /// One elongated taskbar button per open window (Win98/XP), plus a launch button for each
    /// pinned app that isn't running. Fills the bar from `startX` up to the right-side trays.
    private func addTaskButtonStrip(startX: CGFloat, rightEdge: CGFloat, barRect: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let style: TaskButtonView.Style
        switch RetroFrameTheme.key() {
        case "win7":  style = .win7
        case "winxp": style = .winxp
        case "xpaqua", "xpbeos": style = .aqua
        default:      style = theme.isXPStartMenu ? .winxp : .win98
        }
        let models = buildTaskModels()
        let limited = MinimizedWindowTracker.shared.isLimited
        guard !models.isEmpty || limited else { return }
        let u = win9xUnit
        let gap: CGFloat = u.map { 3 * $0 } ?? 2
        // Buttons sit a touch narrower than the bar (more "Rand" top/bottom), matching the real
        // Windows Me taskbar where the buttons don't fill the whole bar height. 98: 22 of 28, 2 below.
        let h = u.map { 22 * $0 } ?? barRect.height - 8
        let y = u.map { barRect.minY + 2 * $0 } ?? barRect.minY + (barRect.height - h) / 2
        var x = startX
        if limited {
            // Without Accessibility the buttons are programs, not windows. Say so where the
            // difference shows, with the way to change it one click away.
            let notice = TaskbarNoticeView(frame: onPixels(NSRect(x: x, y: y, width: h, height: h)), style: style)
            notice.toolTip = "Showing programs, not windows: RetroMac has no Accessibility permission. Click to grant it and get a button per window, minimised ones included."
            notice.onClick = { TaskbarNoticeView.requestAccessibility() }
            addSubview(notice)
            x += h + gap
        }
        var available = max(0, rightEdge - x - gap)
        // QA (RETROMAC_TASK_STRIP_WIDTH): a narrower window group, to see the » button without opening a dozen windows.
        if let w = Double(ProcessInfo.processInfo.environment["RETROMAC_TASK_STRIP_WIDTH"] ?? "") { available = min(available, CGFloat(w)) }
        var shownModels = models[...]
        var bw: CGFloat
        if let u {
            // Windows 95 to 2000: what has no room goes into the » list (Audit 30).
            let layout = Self.taskStripLayout(available: available, count: models.count, unit: u)
            bw = layout.width
            shownModels = models.prefix(layout.visible)
            if layout.overflow {
                addOverflowButton(Array(models.dropFirst(layout.visible)),
                                  frame: NSRect(x: x + available - 22 * u, y: y, width: 22 * u, height: h), unit: u)
            }
        } else {
            let n = CGFloat(max(1, models.count))
            bw = min(160, max(40, (available - gap * (n - 1)) / n))
        }
        for m in shownModels {
            if x + bw > rightEdge { break }   // don't draw under the trays
            let btn = windowButton(m, frame: onPixels(NSRect(x: x, y: y, width: bw, height: h)), style: style,
                                   // Quick Launch icons render inset by 2px (DockItemView) → their
                                   // visible size is iconSize-4; cap tab icons to that, never larger.
                                   maxIcon: max(0, iconSize - 4), unit: u)
            addSubview(btn)
            taskButtonViews.append(btn)
            x += bw + gap
        }
    }

    /// One window's button, 95 to Vista.
    private func windowButton(_ m: TaskModel, frame: NSRect, style: TaskButtonView.Style, maxIcon: CGFloat, unit u: CGFloat?) -> TaskButtonView {
        let btn = TaskButtonView(frame: frame, title: m.label, icon: m.icon, style: style, isActive: m.active,
                                 maxIconSize: maxIcon, enlargeIcon: m.system)
        btn.unit = u
        btn.axWindow = m.window
        if let own = m.own { btn.own = .init(window: own, restore: m.action, minimize: m.minimize, maximize: m.maximize, close: m.close) }
        btn.bundleID = m.bundleID
        btn.badge = DockBadges.shared.badge(for: m.bundleID)
        if MinimizedWindowTracker.shared.isLimited {
            btn.toolTip = "\(m.label) — the program, not a window. Grant Accessibility for one button per window."
        }
        let wasActive = m.active
        btn.onClick = { [weak self, weak btn] in
            m.action()
            // Immediate feedback: clicking an active window minimizes it (→ inactive);
            // clicking any other window raises it (→ active, others cleared). The 1.5s
            // tracker poll reconciles the real state afterwards.
            guard let self = self, let btn = btn else { return }
            if wasActive {
                btn.setActive(false)
            } else {
                for v in self.taskButtonViews { v.setActive(v === btn) }
            }
        }
        return btn
    }

    /// Vista's Quick Launch and window buttons (document 77, V01 and V02): who gets the room is
    /// `VistaTaskbar.strip`'s. A starter never changes when its program runs.
    private func addVistaStrip(startX: CGFloat, rightEdge: CGFloat, barRect: NSRect, theme: DockThemeConfig, unit u: CGFloat) {
        let px = window?.backingScaleFactor ?? 2
        func snap(_ r: NSRect) -> NSRect { VistaTaskbar.snap(r, scale: px) }
        let quick = theme.showQuickLaunch && !SidebarController.shared.holdsQuickLaunch
        let apps = quick ? AppManager.shared.apps : []
        let models = buildTaskModels()
        let limited = MinimizedWindowTracker.shared.isLimited
        var x = startX
        let side = VistaTaskbar.button * u, y = barRect.minY + VistaTaskbar.buttonInset * u
        let notice: CGFloat = limited ? VistaTaskbar.button + VistaTaskbar.gap : 0
        var room = max(0, (rightEdge - startX) / u - VistaTaskbar.gap - notice)
        if quickLaunchRoom { room -= VistaTaskbar.quickCell }
        if let w = Double(ProcessInfo.processInfo.environment["RETROMAC_TASK_STRIP_WIDTH"] ?? "") { room = min(room, CGFloat(w)) }
        let system = quick ? 2 : 0
        let strip = VistaTaskbar.strip(room: room, quick: system + apps.count, kept: system, apps: models.map(\.bundleID))

        let itemSide = VistaTaskbar.icon * u + 4   // the item view draws its picture 2 in
        for i in 0..<strip.quick {
            let frame = snap(NSRect(x: x + (VistaTaskbar.quickCell * u - itemSide) / 2, y: barRect.midY - itemSide / 2, width: itemSide, height: itemSide))
            switch i {
            case 0: addFlip3DItem(frame: frame, theme: theme, iconSize: itemSide)
            case 1: addShowDesktopItem(frame: frame, theme: theme, iconSize: itemSide)
            default: addItem(bundleID: apps[i - 2].bundleID, frame: frame, theme: theme, iconSize: itemSide)
            }
            x += VistaTaskbar.quickCell * u
        }
        if quickLaunchRoom { x += VistaTaskbar.quickCell * u }
        if strip.quick < system + apps.count {
            let own: [StartMenuPanel.MenuItem] = [
                .init(title: "Switch between windows", icon: Flip3D.quickLaunchIcon(size: 16), action: { Flip3D.openSticky() }),
                .init(title: "Show Desktop", icon: VistaTaskbar.showDesktopIcon(size: 16), action: { DockView.toggleShowDesktop() })]
            let starters = own + apps.map { app in
                StartMenuPanel.MenuItem(title: app.displayName, icon: ThemeManager.shared.icon(for: app.bundleID, size: 16),
                                        action: {
                    if let path = app.folderPath {
                        guard FileManager.default.fileExists(atPath: path) else { Self.offerRemoval(of: path); return }
                        NSWorkspace.shared.open(URL(fileURLWithPath: path)); return
                    }
                    MinimizedWindowTracker.shared.restoreForDockClick(bundleID: app.bundleID)
                    AppLauncher.launchOrActivate(bundleID: app.bundleID)
                })
            }
            let btn = moreButton(L("More programs"), frame: snap(NSRect(x: x, y: y, width: VistaTaskbar.more * u, height: side)), unit: u,
                                 items: Array(starters.dropFirst(strip.quick)))
            addSubview(btn)
            taskButtonViews.append(btn)
            x += VistaTaskbar.more * u
        }
        if quick, x > startX {
            quickLaunchFrame = NSRect(x: startX - 4, y: barRect.minY, width: x - startX + 4, height: barRect.height)
            x += VistaTaskbar.groupGap * u
        }
        if limited {
            let note = TaskbarNoticeView(frame: snap(NSRect(x: x, y: y, width: side, height: side)), style: .win7)
            note.toolTip = "Showing programs, not windows: RetroMac has no Accessibility permission. Click to grant it and get a button per window, minimised ones included."
            note.onClick = { TaskbarNoticeView.requestAccessibility() }
            addSubview(note)
            x += notice * u
        }
        for place in strip.places {
            let wins = place.windows.map { models[$0] }
            let frame = snap(NSRect(x: x, y: y, width: strip.width * u, height: side))
            let btn: TaskButtonView
            if wins.count == 1 {
                btn = windowButton(wins[0], frame: frame, style: .win7, maxIcon: VistaTaskbar.icon * u, unit: u)
                addVistaPreview(of: wins[0], to: btn)
            } else {
                btn = TaskButtonView(frame: frame, title: "\(wins.count) \(appDisplayName(wins[0].bundleID))", icon: wins[0].icon, style: .win7,
                                     isActive: wins.contains { $0.active }, maxIconSize: VistaTaskbar.icon * u)
                btn.unit = u
                btn.bundleID = wins[0].bundleID
                btn.badge = DockBadges.shared.badge(for: wins[0].bundleID)
                btn.axWindows = wins.compactMap(\.window)
                btn.isGroup = true
                openList(windowListItems(wins), from: btn)
            }
            addSubview(btn)
            taskButtonViews.append(btn)
            x += (strip.width + VistaTaskbar.gap) * u
        }
        if !strip.rest.isEmpty {
            let rest = strip.rest.map { models[$0] }
            let btn = moreButton(String(format: L("More windows (%d)"), rest.count),
                                 frame: snap(NSRect(x: x, y: y, width: VistaTaskbar.more * u, height: side)), unit: u, items: windowListItems(rest))
            addSubview(btn)
            overflowButton = btn
            if reopenOverflow { reopenOverflow = false; btn.onClick?() }
        }
        SuperbarPreview.shared.keep(owners: Set(strip.places.filter { $0.windows.count == 1 }.map { Self.previewOwner(models[$0.windows[0]]) }))
    }

    /// Windows XP · Aqua's Quick Launch and window buttons (A02): who gets the room is `XPAqua.strip`'s.
    /// A starter starts its program, a button is one window.
    private func addAquaStrip(startX: CGFloat, rightEdge: CGFloat, barRect: NSRect, theme: DockThemeConfig, unit u: CGFloat) {
        let px = window?.backingScaleFactor ?? 2
        func snap(_ r: NSRect) -> NSRect { VistaTaskbar.snap(r, scale: px) }
        let quick = theme.showQuickLaunch && !SidebarController.shared.holdsQuickLaunch
        let apps = quick ? AppManager.shared.apps : []
        var models = buildTaskModels()
        for (i, label) in Self.distinct(models.map { m in (m.label, m.bundleID.isEmpty ? "" : NSRunningApplication.runningApplications(withBundleIdentifier: m.bundleID).first?.localizedName ?? "") }).enumerated() { models[i].label = label }
        let limited = MinimizedWindowTracker.shared.isLimited
        let side = XPAqua.button * u, y = barRect.midY - side / 2
        let notice: CGFloat = limited ? XPAqua.button + XPAqua.gap : 0
        var room = max(0, (rightEdge - startX) / u - 6 - notice)
        if quickLaunchRoom { room -= XPAqua.quickCell }
        if let w = Double(ProcessInfo.processInfo.environment["RETROMAC_TASK_STRIP_WIDTH"] ?? "") { room = min(room, CGFloat(w)) }
        let strip = XPAqua.strip(room: room, quick: apps.count, windows: models.count)
        func more(_ label: String, _ items: [StartMenuPanel.MenuItem], x: CGFloat) -> TaskButtonView {
            let btn = TaskButtonView(frame: snap(NSRect(x: x, y: y, width: XPAqua.more * u, height: side)), title: label, icon: nil, style: .aqua,
                                     isActive: false, maxIconSize: 0)
            btn.isOverflow = true; btn.unit = u; btn.toolTip = label
            openList(items, from: btn)
            addSubview(btn)
            return btn
        }

        var x = startX
        let item = XPAqua.quickItem * u
        for app in apps.prefix(strip.quick) {
            addItem(bundleID: app.bundleID, frame: snap(NSRect(x: x + (XPAqua.quickCell * u - item) / 2, y: barRect.midY - item / 2, width: item, height: item)),
                    theme: theme, iconSize: item)
            x += XPAqua.quickCell * u
        }
        if quickLaunchRoom { x += XPAqua.quickCell * u }
        if strip.quick < apps.count {
            let hidden = apps.dropFirst(strip.quick).map { app in
                StartMenuPanel.MenuItem(title: app.displayName, icon: ThemeManager.shared.icon(for: app.bundleID, size: 16), action: { Self.start(app) })
            }
            taskButtonViews.append(more(L("More programs"), hidden, x: x))
            x += XPAqua.more * u
        }
        if quick, x > startX {
            quickLaunchFrame = NSRect(x: startX - 4, y: barRect.minY, width: x - startX + 4, height: barRect.height)
            separatorX = x + 5 * u
            x += XPAqua.groupGap * u
        }
        if limited {
            let note = TaskbarNoticeView(frame: snap(NSRect(x: x, y: y, width: side, height: side)), style: .aqua)
            note.toolTip = "Showing programs, not windows: RetroMac has no Accessibility permission. Click to grant it and get a button per window, minimised ones included."
            note.onClick = { TaskbarNoticeView.requestAccessibility() }
            addSubview(note)
            x += notice * u
        }
        for m in models.prefix(strip.visible) {
            let btn = windowButton(m, frame: snap(NSRect(x: x, y: y, width: strip.width * u, height: side)), style: .aqua, maxIcon: 17 * u, unit: u)
            btn.isAway = Self.isAway(m)
            if btn.toolTip == nil { btn.toolTip = m.label }
            addSubview(btn)
            taskButtonViews.append(btn)
            x += (strip.width + XPAqua.gap) * u
        }
        overflowModels = Array(models.dropFirst(strip.visible))
        if strip.overflow {
            var rows = windowListItems(overflowModels)
            for (i, m) in overflowModels.enumerated() where Self.isAway(m) { rows[i].detail = L("minimized") }
            let btn = more(String(format: L("More windows (%d)"), overflowModels.count), rows, x: x)
            overflowButton = btn
            if reopenOverflow { reopenOverflow = false; btn.onClick?() }
        }
    }

    /// Windows of the same name told apart: by their program where that differs, else by number.
    static func distinct(_ windows: [(label: String, app: String)]) -> [String] {
        let same = Dictionary(grouping: windows.indices, by: { windows[$0].label })
        var out = windows.map(\.label)
        for (label, at) in same where at.count > 1 {
            var seen: [String: Int] = [:]
            let byApp = Set(at.map { windows[$0].app }).count > 1
            for i in at {
                let name = byApp && !windows[i].app.isEmpty && windows[i].app != label ? "\(label) (\(windows[i].app))" : label
                seen[name, default: 0] += 1
                out[i] = seen[name]! > 1 ? "\(name) (\(seen[name]!))" : name
            }
        }
        return out
    }

    private static func isAway(_ m: TaskModel) -> Bool {
        m.window.flatMap { MinimizedWindowTracker.shared.entry(for: $0)?.isMinimized } ?? (m.own.map { !$0.isVisible } ?? false)
    }

    /// What a click on a starter does.
    private static func start(_ app: DockApp) {
        if let path = app.folderPath {
            guard FileManager.default.fileExists(atPath: path) else { offerRemoval(of: path); return }
            NSWorkspace.shared.open(URL(fileURLWithPath: path)); return
        }
        MinimizedWindowTracker.shared.restoreForDockClick(bundleID: app.bundleID)
        AppLauncher.launchOrActivate(bundleID: app.bundleID)
    }

    /// A03, from the clock leftward: the signs this Mac has, as many as the bar has room for.
    /// Returns how wide the tray is.
    private func layOutAquaTray(rightEdge: CGFloat, bar: NSRect, unit u: CGFloat) -> CGFloat {
        EjectableDrives.shared.watch { [weak self] in self?.rebuildItems() }
        let status = MenuHardwareStatus.current
        var present: [XPAqua.TrayRole] = [.more]
        if !EjectableDrives.shared.urls.isEmpty { present.append(.drives) }
        present += [.network, .volume]
        if status.battery != nil { present.append(.battery) }
        let (shown, hidden) = XPAqua.tray(present: present, width: bar.width / u)
        aquaHidden = hidden
        let time = ceil((clockString as NSString).size(withAttributes: [.font: XPAqua.font(13 * u)]).width)
        let step = (XPAqua.glyph + XPAqua.trayGap) * u, side = XPAqua.glyph * u
        let width = 13 * u + CGFloat(shown.count) * step + time + 13 * u + (XPBeOS.isOn ? 4 * u : 0)
        var x = rightEdge - width + 13 * u
        aquaTray = shown.map { role in
            defer { x += step }
            return (role, NSRect(x: x.rounded(), y: (bar.midY - side / 2).rounded(), width: side, height: side))
        }
        return width
    }

    private func aquaGlyph(_ role: XPAqua.TrayRole, white: Bool) -> NSImage? {
        let s = MenuHardwareStatus.current
        switch role {
        case .more: return XPAqua.glyph(XPBeOS.isOn && white ? "tray-overflow-open" : "tray-overflow", white: white)
        case .drives: return XPAqua.glyph(EjectableDrives.shared.failed.isEmpty ? "usb" : "usb-error", white: white)
        case .network: return XPAqua.glyph(XPAqua.networkRole(s), white: white)
        case .volume: return XPAqua.glyph(XPAqua.volumeRole(level: SystemVolume.level, muted: SystemVolume.isMuted), white: white)
        case .battery: return XPAqua.glyph(XPAqua.batteryRole(fraction: s.battery ?? 0, charging: s.charging), white: white)
        }
    }

    private func drawAquaTray(unit u: CGFloat) {
        if XPBeOS.isOn {   // the tray and the clock in one sunken field
            BeLook.box(NSRect(x: clockFrame.minX + 2 * u, y: dockBarRect.minY + 3 * u, width: clockFrame.width - 5 * u, height: dockBarRect.height - 6 * u), .pressed, flipped: false)
        } else { XPAqua.separator(x: clockFrame.minX, in: dockBarRect, unit: u) }
        for t in aquaTray {
            let open = aquaOpen == t.role
            if open, XPBeOS.isOn { XPAqua.drawSelection(in: t.frame.insetBy(dx: -4 * u, dy: -4 * u)) }
            else if open { XPAqua.drawSelection(in: NSRect(x: t.frame.minX - 6 * u, y: clockFrame.minY, width: t.frame.width + 12 * u, height: clockFrame.height - 1)) }
            aquaGlyph(t.role, white: open)?.draw(in: t.frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: XPAqua.font(13 * u), .foregroundColor: XPAqua.ink]
        let size = (clockString as NSString).size(withAttributes: attrs)
        (clockString as NSString).draw(at: NSPoint(x: clockFrame.maxX - 13 * u - size.width, y: (clockFrame.midY - size.height / 2).rounded()), withAttributes: attrs)
    }

    private func aquaTrayLabel(_ role: XPAqua.TrayRole) -> String {
        let s = MenuHardwareStatus.current
        switch role {
        case .more: return "Show hidden status items"
        case .drives: return "Removable drives"
        case .network: return s.networkLabel
        case .volume: return "Volume"
        case .battery: return s.batteryLabel
        }
    }

    private func aquaTrayRole(at p: NSPoint) -> XPAqua.TrayRole? {
        aquaTray.first { $0.frame.insetBy(dx: -XPAqua.trayGap / 2, dy: -10).contains(p) }?.role
    }

    private func openAquaTray(_ role: XPAqua.TrayRole) {
        guard let frame = aquaTray.first(where: { $0.role == role })?.frame else { return }
        let again = aquaOpen == role
        overflowPanel?.dismiss()
        if again { return }
        if role == .volume {
            VolumePopup.shared.onChange = { [weak self] in self?.needsDisplay = true }
            VolumePopup.shared.toggle(anchor: window?.convertToScreen(convert(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: dockBarRect.maxY - frame.minY), to: nil)) ?? frame)
            return
        }
        let items: [StartMenuPanel.MenuItem]
        switch role {
        case .more: items = XPAqua.statusMenu(hidden: aquaHidden)
        case .drives: items = XPAqua.drivesMenu()
        case .network: items = XPAqua.networkMenu()
        case .battery: items = XPAqua.batteryMenu()
        case .volume: return
        }
        guard !items.isEmpty else { return }
        let panel = StartMenuPanel()
        panel.title = aquaTrayLabel(role)
        panel.onClose = { [weak self] in self?.aquaOpen = nil; self?.needsDisplay = true }
        overflowPanel = panel
        aquaOpen = role
        needsDisplay = true
        panel.showAqua(items: items, anchor: NSRect(x: frame.minX, y: dockBarRect.minY, width: frame.width, height: dockBarRect.height), in: self)
    }

    /// Vista's double arrow: what had no room, in a light list over it.
    private func moreButton(_ label: String, frame: NSRect, unit u: CGFloat, items: [StartMenuPanel.MenuItem]) -> TaskButtonView {
        let btn = TaskButtonView(frame: frame, title: label, icon: nil, style: .win7, isActive: false, maxIconSize: 0)
        btn.isOverflow = true
        btn.unit = u
        btn.toolTip = label
        openList(items, from: btn)
        return btn
    }

    private func openList(_ items: [StartMenuPanel.MenuItem], from btn: TaskButtonView) {
        btn.onClick = { [weak self, weak btn] in
            guard let self, let btn else { return }
            let mine = btn.isOpen
            self.overflowPanel?.dismiss()
            if !mine { self.showOverflowList(items, from: btn) }
        }
    }

    /// Which window a picture belongs to: the bar is rebuilt while it is open.
    private static func previewOwner(_ m: TaskModel) -> String {
        if let own = m.own { return "window:own:\(own.windowNumber)" }
        if let ax = m.window, let wid = MinimizedWindowTracker.shared.entry(for: ax)?.wid, wid != 0 { return "window:\(wid)" }
        return "window:\(m.bundleID):\(m.label)"
    }

    /// V02: after 400 ms on a window's button its picture stands over it, this one window's and
    /// nothing else's. A click, another button or leaving ends it.
    private func addVistaPreview(of m: TaskModel, to btn: TaskButtonView) {
        let preview = SuperbarPreview.shared, owner = Self.previewOwner(m)
        let click = btn.onClick
        btn.onClick = { [weak self] in
            self?.superbarHover?.cancel(); preview.hide()
            click?()
        }
        btn.onHover = { [weak self, weak btn] inside in
            guard let self else { return }
            self.superbarHover?.cancel()
            guard inside else { if preview.owner == owner { preview.hide() }; return }
            if preview.owner != owner { preview.hide() }
            let work = DispatchWorkItem { [weak self, weak btn] in
                // Still there, and still the window this button stood for?
                guard let self, let btn, let win = btn.window, self.taskButtonViews.contains(where: { $0 === btn }),
                      self.overflowPanel?.isVisible != true, self.startMenuPanel?.isVisible != true,
                      Self.previewOwner(m) == owner else { return }
                let entry = m.window.flatMap { MinimizedWindowTracker.shared.entry(for: $0) }
                if m.window != nil, entry == nil { return }   // closed meanwhile
                var card = SuperbarPreview.Card(id: owner, title: entry?.title ?? m.label, icon: m.icon, activate: {}, close: nil)
                card.wid = Self.windowID(m)
                card.minimized = entry?.isMinimized ?? (m.own?.isVisible == false)
                preview.onHide = nil
                preview.show([card], owner: owner, anchor: win.convertToScreen(btn.convert(btn.bounds, to: nil)),
                             barTop: win.convertToScreen(self.convert(self.dockBarRect, to: nil)).maxY, sticky: false, single: true)
            }
            self.superbarHover = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
    }

    /// Windows 7's Superbar (Lastenheft 38): one icon button per program, its pin and its windows
    /// together, measured on 7-Start.png: in the 40 bar the buttons are 58 x 36 at a pitch of 62,
    /// 2 above the bottom, the 32 icon centred; several windows show a second edge behind.
    private func addSuperbarGroups(startX: CGFloat, rightEdge: CGFloat, barRect: NSRect, themePins: [String]) {
        let k = barRect.height / 40
        let h = 36 * k, w = 58 * k, pitch = 62 * k, iconSide = 32 * k
        let y = barRect.minY + 2 * k
        var x = startX + 3 * k
        let limited = MinimizedWindowTracker.shared.isLimited
        if limited {
            let notice = TaskbarNoticeView(frame: NSRect(x: x, y: y, width: h, height: h), style: .win7)
            notice.toolTip = "Showing apps only. Allow Accessibility access to choose individual windows from each app’s taskbar button."   // Lastenheft 41.8
            notice.onClick = { TaskbarNoticeView.requestAccessibility() }
            addSubview(notice)
            x += h + 4 * k
        }
        // The theme's own pins in Windows 7's order (IE, Explorer, Media Player), then the user's.
        let pinned = AppManager.shared.apps.filter { !$0.isFolder }.map(\.bundleID)
        let pins = themePins.filter(pinned.contains) + pinned.filter { !themePins.contains($0) }
        let groups = Superbar.groups(pins: pins, items: buildTaskModels(), key: { $0.bundleID }, previous: superbarOrder)
        superbarOrder = groups.map(\.bundleID)
        var available = max(0, rightEdge - x)
        if let qa = Double(ProcessInfo.processInfo.environment["RETROMAC_TASK_STRIP_WIDTH"] ?? "") { available = min(available, CGFloat(qa)) }
        let fits = max(0, Int(((available - w) / pitch + 1).rounded(.down)))
        var shown = groups[...]
        if groups.count > fits {
            // The last place goes to the » button for the programs that have no room.
            shown = groups.prefix(max(0, fits - 1))
            let rest = groups.dropFirst(shown.count).flatMap { g -> [TaskModel] in
                g.items.isEmpty ? [launchModel(g.bundleID)] : g.items
            }
            addOverflowButton(rest, frame: NSRect(x: x + CGFloat(shown.count) * pitch, y: y, width: 22 * k, height: h),
                              style: .win7, unit: nil)
        }
        for g in shown {
            let wins = g.items
            let realApp = g.bundleID == ExplorerController.finderBundleID
                || NSWorkspace.shared.urlForApplication(withBundleIdentifier: g.bundleID) != nil
            let icon = realApp ? ThemeManager.shared.icon(for: g.bundleID, size: iconSide) : wins.first?.icon
            let btn = TaskButtonView(frame: NSRect(x: x, y: y, width: pitch - k, height: h),
                                     title: realApp ? appDisplayName(g.bundleID) : wins.first?.label ?? g.bundleID, icon: icon, style: .win7,
                                     isActive: wins.contains { $0.active }, maxIconSize: iconSide)
            btn.windowCount = wins.count
            btn.bundleID = g.bundleID
            btn.axWindows = wins.compactMap(\.window)
            btn.axWindow = wins.count == 1 ? wins[0].window : nil
            btn.badge = DockBadges.shared.badge(for: g.bundleID)
            let preview = SuperbarPreview.shared
            btn.onClick = { [weak self, weak btn] in
                guard let self, let btn else { return }
                self.superbarHover?.cancel()
                switch wins.count {
                case 0:
                    preview.hide()
                    MinimizedWindowTracker.shared.restoreWindows(for: g.bundleID)
                    AppLauncher.launchOrActivate(bundleID: g.bundleID)
                case 1:
                    preview.hide()
                    // As the window is now, not as it was when the bar was drawn.
                    guard let now = self.current(wins[0]) else { return }
                    now.action()
                    for v in self.taskButtonViews { v.setActive(!now.active && v === btn) }
                default:
                    // Several windows: the previews open and stay until a click elsewhere.
                    if preview.sticky && preview.owner == g.bundleID { preview.hide(); return }
                    self.showSuperbarPreview(wins, of: g.bundleID, from: btn, sticky: true)
                }
            }
            btn.onHover = { [weak self, weak btn] inside in
                guard let self, let btn, !wins.isEmpty else { return }
                self.superbarHover?.cancel()
                guard inside else { preview.scheduleHide(); return }
                // A group opened by a click stays until it is answered or closed; a jump list too.
                guard !preview.sticky, self.jumpListPending == nil, !JumpListPanel.shared.isVisible else { return }
                // Windows 7 waited a moment before the previews came, and less for the next button's.
                let open = preview.isVisible
                let work = DispatchWorkItem { [weak self, weak btn] in
                    guard let self, let btn, !preview.sticky, self.jumpListPending == nil, !JumpListPanel.shared.isVisible else { return }
                    self.showSuperbarPreview(wins, of: g.bundleID, from: btn, sticky: false)
                }
                self.superbarHover = work
                DispatchQueue.main.asyncAfter(deadline: .now() + (open ? SuperbarPreview.nextDelay : SuperbarPreview.restDelay), execute: work)
            }
            btn.onJumpList = { [weak self, weak btn] keyboard in
                guard let self, let btn else { return }
                if JumpListPanel.shared.owner == g.bundleID { JumpListPanel.shared.hide(); return }
                self.showJumpList(g.bundleID, windows: wins, from: btn, keyboard: keyboard)
            }
            if let qa = ProcessInfo.processInfo.environment["RETROMAC_QA_JUMPLIST"], qa == g.bundleID, !Self.qaJumpListShown {
                Self.qaJumpListShown = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, let b = self.taskButtonViews.first(where: { $0.bundleID == g.bundleID }) else { return }
                    self.showJumpList(g.bundleID, windows: wins, from: b, keyboard: false)
                }
            }
            addSubview(btn)
            taskButtonViews.append(btn)
            // Rebuilt while its previews were open (a window came or went): they follow with the new cards.
            if preview.isVisible && preview.owner == g.bundleID {
                if wins.isEmpty { preview.hide() } else { showSuperbarPreview(wins, of: g.bundleID, from: btn, sticky: preview.sticky) }
            }
            if !wins.isEmpty, let qa = ProcessInfo.processInfo.environment["RETROMAC_QA_SUPERBAR_PREVIEW"], qa == g.bundleID, !Self.qaPreviewShown {
                Self.qaPreviewShown = true
                // The bar may be rebuilt meanwhile: the button of that moment opens them.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self, let b = self.taskButtonViews.first(where: { $0.bundleID == g.bundleID }) else { return }
                    self.showSuperbarPreview(wins, of: g.bundleID, from: b, sticky: true)
                }
            }
            x += pitch
        }
        // A program that is not pinned takes its button, and so its cards, along with its last window.
        let preview = SuperbarPreview.shared
        if let o = preview.owner, !shown.contains(where: { $0.bundleID == o && !$0.items.isEmpty }) { preview.hide() }
    }

    /// The window `m` stood for as it is now; nil once it has gone, also when another has its title.
    private func current(_ m: TaskModel) -> TaskModel? {
        let id = Self.previewOwner(m)
        guard let now = buildTaskModels().first(where: { Self.previewOwner($0) == id && $0.bundleID == m.bundleID }) else { return nil }
        guard let ax = m.window else { return now }
        guard let w = now.window, CFEqual(w, ax), let e = MinimizedWindowTracker.shared.entry(for: w), MinimizedWindowTracker.shared.isAlive(e) else { return nil }
        return now
    }

    /// A card brings its window to the front and never minimises it, whoever is in front by now.
    private func bringForward(_ m: TaskModel) {
        guard let now = current(m) else { return }
        if let w = now.window, let e = MinimizedWindowTracker.shared.entry(for: w) { MinimizedWindowTracker.shared.activate(e) }
        else if !now.active { now.action() }
    }

    private static func windowID(_ m: TaskModel) -> CGWindowID {
        if let own = m.own { return CGWindowID(max(0, own.windowNumber)) }
        return m.window.flatMap { MinimizedWindowTracker.shared.entry(for: $0)?.wid } ?? 0
    }

    /// The Superbar's thumbnail previews of a program's windows above its button (Lastenheft 38, W02).
    private func showSuperbarPreview(_ wins: [TaskModel], of bundleID: String, from btn: TaskButtonView, sticky: Bool) {
        guard let win = btn.window else { return }
        let cards = wins.map { m in
            let entry = m.window.flatMap { MinimizedWindowTracker.shared.entry(for: $0) }
            var c = SuperbarPreview.Card(id: Self.previewOwner(m), title: m.label, icon: m.icon, activate: { [weak self] in self?.bringForward(m) },
                                         close: m.close == nil ? nil : { [weak self] in self?.current(m)?.close?() })
            if m.bundleID == Self.playerID {
                if let tv = AppDelegate.shared?.tvBrowser, !tv.isWebPage { c.player = tv }
            } else { c.app = appDisplayName(m.bundleID) }
            c.wid = Self.windowID(m)
            c.minimized = entry?.isMinimized ?? (m.own?.isVisible == false)
            return c
        }
        let anchor = win.convertToScreen(btn.convert(btn.bounds, to: nil))
        let barTop = win.convertToScreen(convert(dockBarRect, to: nil)).maxY
        SuperbarPreview.shared.onHide = { [weak btn] in btn?.isOpen = false }
        for v in taskButtonViews where v !== btn { v.isOpen = false }
        btn.isOpen = sticky
        SuperbarPreview.shared.show(cards, owner: bundleID, anchor: anchor, barTop: barTop, sticky: sticky)
    }

    /// Windows 7's jump list above a Superbar button (Lastenheft 38, W03). The program's tasks
    /// are read from its menu bar off the main thread; the list opens when they are in.
    private func showJumpList(_ bundleID: String, windows wins: [TaskModel], from btn: TaskButtonView, keyboard: Bool) {
        // The preview and any peek go first, and none that was on its way may cover the list.
        superbarHover?.cancel()
        SuperbarPreview.shared.hide()
        jumpListPending = bundleID
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let realApp = bundleID == ExplorerController.finderBundleID || appURL != nil
        let frequent: [JumpList.Row] = realApp ? JumpList.recentDocuments(bundleID: bundleID).map { doc in
            let icon = NSWorkspace.shared.icon(forFile: doc.path)
            return JumpList.Row(kind: .item, title: doc.title, icon: icon, action: {
                let url = URL(fileURLWithPath: doc.path)
                if let appURL { NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration()) }
                else { NSWorkspace.shared.open(url) }
            })
        } : []
        let name = appDisplayName(bundleID)
        let appRow = JumpList.Row(kind: .item, title: name,
                                  icon: realApp ? ThemeManager.shared.icon(for: bundleID, size: 16) : wins.first?.icon,
                                  action: realApp ? { AppLauncher.launchOrActivate(bundleID: bundleID) } : wins.first?.action)
        var pin: JumpList.Row?
        if realApp {
            let pinned = AppManager.shared.apps.contains { $0.bundleID == bundleID }
            pin = JumpList.Row(kind: .item, title: pinned ? "Unpin this program from taskbar" : "Pin this program to taskbar", glyph: "›",
                               action: { pinned ? AppManager.shared.removeApp(bundleID: bundleID) : AppManager.shared.addApp(bundleID: bundleID) })
        }
        let limited = MinimizedWindowTracker.shared.isLimited
        let closes = wins.filter { $0.close != nil }.map { m in { [weak self] in self?.current(m)?.close?() } }
        var close: JumpList.Row?
        // Lastenheft 41.1: Close only what is one closable window each (a window gone meanwhile is
        // left alone, never the app); without Accessibility the only way out says that it quits.
        if !wins.isEmpty {
            if closes.count == wins.count {
                close = JumpList.Row(kind: .item, title: wins.count > 1 ? "Close all windows" : "Close window", glyph: "×", action: { closes.forEach { $0() } })
            } else if limited, let app {
                close = JumpList.Row(kind: .item, title: "Quit \(name)", glyph: "×", action: { app.terminate() })
            }
        }
        let anchor = { [weak self, weak btn] () -> (NSRect, CGFloat)? in
            guard let self, let btn, let win = btn.window else { return nil }
            return (win.convertToScreen(btn.convert(btn.bounds, to: nil)), win.convertToScreen(self.convert(self.dockBarRect, to: nil)).maxY)
        }
        let present = { [weak self, weak btn] (tasks: [JumpList.Row]) in
            guard self?.jumpListPending == bundleID else { return }   // another was asked for meanwhile
            self?.jumpListPending = nil
            guard let (rect, barTop) = anchor() else { return }
            self?.superbarHover?.cancel()
            SuperbarPreview.shared.hide()
            JumpListPanel.shared.onHide = { [weak btn] in btn?.isOpen = false }
            btn?.isOpen = true
            JumpListPanel.shared.show(JumpList.rows(frequent: frequent, tasks: tasks, app: appRow, pin: pin, close: close),
                                      owner: bundleID, anchor: rect, barTop: barTop, fromKeyboard: keyboard)
        }
        guard let app, !limited, realApp else { present([]); return }
        let pid = app.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            let tasks = JumpList.tasks(pid: pid).map { t in
                JumpList.Row(kind: .item, title: t.title, glyph: "›", action: {
                    TitleBarOverlayController.axQueue(for: t.item).async { AXUIElementPerformAction(t.item, kAXPressAction as CFString) }
                    app.activate()
                })
            }
            DispatchQueue.main.async { present(tasks) }
        }
    }

    /// A pinned program without a window, as a row of the » list: choosing it starts the program.
    private func launchModel(_ bundleID: String) -> TaskModel {
        (appDisplayName(bundleID), ThemeManager.shared.icon(for: bundleID, size: 24), false, false, nil, bundleID,
         { AppLauncher.launchOrActivate(bundleID: bundleID) }, nil, nil, nil, nil)
    }

    /// How many window buttons fit in `available` points and how wide they are, Windows 95 to 2000
    /// (Audit 30): 40 to 160 Windows pixels each, 3 apart. When all do not fit at 40, a square
    /// » button of 22 and a gap are kept free at the right and the rest share what is left.
    static func taskStripLayout(available: CGFloat, count: Int, unit u: CGFloat) -> (visible: Int, width: CGFloat, overflow: Bool) {
        guard count > 0 else { return (0, 0, false) }
        let gap = 3 * u, minW = 40 * u, maxW = 160 * u, n = CGFloat(count)
        if n * minW + (n - 1) * gap <= available + 0.001 {
            return (count, min(maxW, (available - gap * (n - 1)) / n), false)
        }
        let rest = available - 22 * u - gap
        let k = min(count, max(0, Int(((rest + gap) / (minW + gap) + 0.001).rounded(.down))))
        return (k, k > 0 ? min(maxW, (rest - gap * CGFloat(k - 1)) / CGFloat(k)) : 0, true)
    }

    /// The » list's titles: a title that is there more than once gets its program's name, and
    /// the same title of the same program a number in the bar's order (Audit 30).
    static func overflowTitles(_ entries: [(title: String, app: String)]) -> [String] {
        var seen: [String: Int] = [:]
        return entries.map { e in
            guard entries.filter({ $0.title == e.title }).count > 1 else { return e.title }
            let named = "\(e.title) – \(e.app)"
            guard entries.filter({ $0.title == e.title && $0.app == e.app }).count > 1 else { return named }
            seen[named, default: 0] += 1
            return "\(named) (\(seen[named]!))"
        }
    }

    /// The » button at the right end of the window buttons, for the windows that had no room.
    private func addOverflowButton(_ rest: [TaskModel], frame: NSRect, style: TaskButtonView.Style = .win98, unit u: CGFloat?) {
        let label = String(format: L("More windows (%d)"), rest.count)
        let btn = TaskButtonView(frame: onPixels(frame), title: label, icon: nil, style: style,
                                 isActive: rest.contains { $0.active }, maxIconSize: 0)
        btn.isOverflow = true
        btn.unit = u
        btn.toolTip = label
        let items = windowListItems(rest)
        btn.onClick = { [weak self, weak btn] in
            guard let self, let btn else { return }
            if self.overflowPanel?.isVisible == true { self.overflowPanel?.dismiss(); return }
            self.showOverflowList(items, from: btn)
        }
        addSubview(btn)
        overflowButton = btn
        // Rebuilt while its list was open (a window came or went): the list follows with the new rows.
        if reopenOverflow { reopenOverflow = false; showOverflowList(items, from: btn) }
    }

    /// The » list's rows: each window under its title, the one in front ticked.
    private func windowListItems(_ models: [TaskModel]) -> [StartMenuPanel.MenuItem] {
        let titles = Self.overflowTitles(models.map { ($0.label, appDisplayName($0.bundleID)) })
        return zip(models, titles).map { m, title in
            var item = StartMenuPanel.MenuItem(title: title, icon: m.icon, action: { if !m.active { m.action() } })
            item.isChecked = m.active
            return item
        }
    }

    private func showOverflowList(_ items: [StartMenuPanel.MenuItem], from btn: TaskButtonView) {
        let panel = StartMenuPanel()
        panel.title = btn.toolTip ?? ""
        panel.onClose = { [weak btn] in btn?.isOpen = false }
        overflowPanel = panel
        btn.isOpen = true
        // Above the bar, not over its top edge: the anchor runs from the button up to the bar's top.
        var anchor = btn.frame
        anchor.size.height = max(anchor.height, dockBarRect.maxY - anchor.minY)
        panel.showTaskOverflow(items: items, anchor: anchor, in: self, light: RetroFrameTheme.isVista)
    }

    /// Opens the » list, for QA screenshots (RETROMAC_OPEN_TASK_OVERFLOW).
    func openTaskOverflow() { overflowButton?.onClick?() }

    /// One task button per open window. Pinned apps already appear as Quick-Launch icon tiles,
    /// so they are NOT repeated here as launch buttons — only their open windows show (exactly
    /// like real Windows, where a quick-launch icon and its taskbar button are separate). Pinned
    /// apps' windows are grouped first for a stable order, then any remaining windows.
    private func buildTaskModels() -> [TaskModel] {
        var models: [TaskModel] = []
        let all = MinimizedWindowTracker.shared.allWindows
        let pinnedBundles = Set(AppManager.shared.apps.map { $0.bundleID })
        for bid in AppManager.shared.apps.map({ $0.bundleID }) {
            for w in all where w.bundleID == bid { models.append(windowModel(w)) }
        }
        for w in all where !pinnedBundles.contains(w.bundleID) {
            models.append(windowModel(w))
        }
        // RetroMac's own Explorer windows, which macOS does not list as another app's.
        let explorerIcon = ThemeManager.shared.icon(for: ExplorerController.finderBundleID, size: 24)
        for t in ExplorerController.tasks {
            models.append((t.title, explorerIcon, t.active, false, nil, ExplorerController.finderBundleID, t.toggle, t.window, t.close, t.minimize, t.maximize))
        }
        // The stream player, whichever window it is in, has its button like any program.
        if let tv = AppDelegate.shared?.tvBrowser, let t = tv.task.task(tv.taskTitle) {
            // The theme's own TV, also where it is not on this desktop; else a player's sign, never the Explorer's.
            let name = ThemeManager.shared.activeTheme?.baseConfig.desktopIcons?.first(where: { $0.type == "tvfolder" })?.icon
            models.append((t.title, name.flatMap(startMenuIcon) ?? ThemeManager.shared.icon(for: "com.apple.Music", size: 24), t.active, false, nil, Self.playerID, t.toggle, t.window, { tv.closePlayer() }, tv.task.minimize, nil))
        }
        if let t = SandraController.taskbar.task(SandraController.title) {
            models.append((t.title, startMenuIcon("sandra.png") ?? explorerIcon, t.active, false, nil, "com.retromac.sandra", t.toggle, t.window, SandraController.close, SandraController.taskbar.minimize, nil))
        }
        for tool in GamingTool.allCases {
            guard let t = tool.taskbar.task(tool.title) else { continue }
            models.append((t.title, startMenuIcon(tool.icon) ?? explorerIcon, t.active, false, nil, "com.retromac.\(tool.rawValue)", t.toggle, t.window, tool.close, tool.taskbar.minimize, nil))
        }
        // Notepad, Calculator and Task Manager, RetroMac windows too, sit there like the programs they were.
        if ExplorerController.isEnabled {
            let widgets: [(PanelTask, String, String, String, () -> Void)] = [
                (NotepadController.shared.taskbar, NotepadController.shared.taskTitle, "notepad", "notepadclassic.png", NotepadController.shared.close),
                (CalculatorController.shared.taskbar, "Calculator", "calculator", "calculator.png", CalculatorController.shared.close),
                (TaskManagerController.shared.taskbar, "Windows Task Manager", "taskmgr", "xp_taskmgr.png", TaskManagerController.shared.close)]
            for (task, title, type, fallback, close) in widgets {
                guard let t = task.task(title) else { continue }
                let name = ThemeManager.shared.activeTheme?.config.desktopIcons?.first(where: { $0.type == type })?.icon ?? fallback
                models.append((t.title, startMenuIcon(name) ?? explorerIcon, t.active, false, nil, "com.retromac.\(type)", t.toggle, t.window, close, task.minimize, nil))
            }
        }
        return models
    }

    /// `own`: a RetroMac window (Explorer, Notepad, ...); `close`: how a preview card closes the window;
    /// `minimize` and `maximize`: an own window's, for the button's right-click menu.
    private typealias TaskModel = (label: String, icon: NSImage?, active: Bool, system: Bool, window: AXUIElement?, bundleID: String,
                                   action: () -> Void, own: NSWindow?, close: (() -> Void)?, minimize: (() -> Void)?, maximize: (() -> Void)?)

    /// Where an app's icon is on screen, for a window minimising into it (Halloween).
    /// Where the tile stands, or is sliding to: a window flying in aims at the place its tile
    /// takes, not at the sliver it grows from.
    func itemScreenRect(bundleID: String) -> NSRect? {
        guard let item = itemViews.first(where: { $0.bundleID == bundleID }), let win = item.window else { return nil }
        let frame = slide != nil ? slideLayout[ObjectIdentifier(item)] ?? item.frame : item.frame
        return win.convertToScreen(convert(frame, to: nil))
    }

    /// A window's picture as its tile shows it: fitted, its own shape, a little inside the tile.
    static func thumbRect(_ size: CGSize, in r: NSRect) -> NSRect {
        guard size.width > 0, size.height > 0 else { return r }
        let s = min(r.width / size.width, r.height / size.height) * 0.92
        return NSRect(x: r.midX - size.width * s / 2, y: r.midY - size.height * s / 2, width: size.width * s, height: size.height * s)
    }

    /// Where a window's taskbar button is on screen, for the minimise to fly into: a window in
    /// the » list flies into the » button.
    /// Windows XP · Aqua goes by the window alone: » only for one that stands behind it.
    func taskButtonScreenRect(for window: AXUIElement) -> NSRect? {
        if XPAqua.isOn {
            return aquaButtonRect(taskButtonViews.first { $0.axWindow.map { CFEqual($0, window) } == true }
                                  ?? (overflowModels.contains { $0.window.map { CFEqual($0, window) } == true } ? overflowButton : nil))
        }
        guard let btn = taskButtonViews.first(where: { b in
                  b.axWindow.map { CFEqual($0, window) } == true || b.axWindows.contains { CFEqual($0, window) } }) ?? overflowButton,
              let win = btn.window else { return nil }
        return win.convertToScreen(btn.convert(btn.bounds, to: nil))
    }

    /// The same for one of RetroMac's own windows.
    func taskButtonScreenRect(forOwn window: NSWindow) -> NSRect? {
        aquaButtonRect(taskButtonViews.first { $0.own?.window === window } ?? (overflowModels.contains { $0.own === window } ? overflowButton : nil))
    }
    private func aquaButtonRect(_ btn: TaskButtonView?) -> NSRect? {
        guard let btn, let win = btn.window, win.isVisible else { return nil }
        return win.convertToScreen(btn.convert(btn.bounds, to: nil))
    }

    private func windowModel(_ w: MinimizedWindowTracker.Entry) -> TaskModel {
        // Use the themed icon (respects the theme's custom icon mapping / pixelation),
        // not the raw system icon, so program tabs match the rest of the themed dock.
        let icon = ThemeManager.shared.icon(for: w.bundleID, size: 24)
        // Apps the theme has no icon art for fall back to their real macOS icon, which carries
        // built-in transparent padding — so it renders visibly smaller than the edge-to-edge themed
        // tabs. Flag those so the tab can enlarge them to match.
        let mapped = ThemeManager.shared.hasThemedIcon(for: w.bundleID)
        // Active (focused, non-minimized) → minimize; minimized or background → restore + raise.
        return (w.title, icon, w.isFocused && !w.isMinimized, !mapped, w.isAppLevel ? nil : w.window, w.bundleID, {
            if !w.isMinimized && w.isFocused {
                // Through the title bar's minimise when there is one, so it flies into this button.
                if w.isAppLevel || !TitleBarOverlayController.shared.minimizeThroughBar(w.window) {
                    MinimizedWindowTracker.shared.minimize(w)
                }
            }
            else { MinimizedWindowTracker.shared.activate(w) }
        }, nil, w.isAppLevel ? nil : { MinimizedWindowTracker.shared.close(w) }, nil, nil)
    }

    private func appDisplayName(_ bundleID: String) -> String {
        if let n = ExplorerController.name(for: bundleID) { return n }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    /// The link tile's click. In Mac OS X · Luna's dock the tile is the Documents folder instead.
    static func openURLTile() {
        if MacLuna.isOn, let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first { DesktopLauncher.openFolder(u) }
        else if let u = URL(string: urlLauncherURL) { NSWorkspace.shared.open(u) }
    }

    private func addURLLauncherItem(frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let item = DockItemView(bundleID: "__urllauncher__", frame: frame)
        item.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification
        if let dir = ThemeManager.shared.activeTheme?.iconsDirectory {
            let url = dir.appendingPathComponent(MacLuna.isOn ? "documents.png" : "genericurl.png")
            if let img = XPAqua.icon(contentsOf: url) {
                img.size = NSSize(width: iconSize, height: iconSize)
                item.updateIcon(img)
            }
        }
        item.updateTheme(theme)
        item.onLeftClick = { _ in DockView.openURLTile() }
        item.onRightClick = { [weak self] bid, point in
            self?.onContextMenu?(bid, point)
        }
        addSubview(item)
        itemViews.append(item)
    }

    /// DOOM logo launcher tile — sits right of the trash (Maiks Favourite II). Click launches
    /// DOOM (auto-detected) or the program configured in Settings.
    private func addDoomLauncherItem(frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let item = DockItemView(bundleID: "__doomlauncher__", frame: frame)
        item.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification
        if let url = ThemeManager.shared.activeTheme?.url.appendingPathComponent("doom-logo.png"),
           let img = NSImage(contentsOf: url) {
            item.updateIcon(img)
        }
        item.updateTheme(theme)
        item.onLeftClick = { _ in DockView.launchDoom() }
        item.onRightClick = { [weak self] bid, point in self?.onContextMenu?(bid, point) }
        addSubview(item)
        itemViews.append(item)
    }

    /// Launch DOOM for the dock tile: prefer an installed DOOM app, else the configured
    /// program (Settings ▸ Dock), else a gentle beep.
    static func launchDoom() {
        let ws = NSWorkspace.shared
        // 1) Auto-detect an installed DOOM app in the usual application folders.
        let dirs = ["/Applications",
                    NSHomeDirectory() + "/Applications",
                    "/Applications/Utilities"]
        for dir in dirs {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            for n in names where n.hasSuffix(".app") && n.lowercased().contains("doom") {
                ws.open(URL(fileURLWithPath: dir).appendingPathComponent(n)); return
            }
        }
        // 2) Configured fallback: an app path or a bundle identifier.
        let target = AppSettings.shared.doomLaunchTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        if !target.isEmpty {
            if target.hasPrefix("/") {
                ws.open(URL(fileURLWithPath: target)); return
            }
            if let u = ws.urlForApplication(withBundleIdentifier: target) {
                ws.open(u); return
            }
        }
        // 3) Nothing found.
        NSSound.beep()
    }

    /// Win98 Quick-Launch "Show Desktop": hides every regular app (toggle restores them).
    private(set) static var showDesktopHidden: [NSRunningApplication] = []
    /// Show the Desktop has put programs away; its row then reads Show Open Windows.
    static var desktopShown: Bool { !showDesktopHidden.isEmpty }
    func isClock(at p: NSPoint) -> Bool { clockButtonFrame.contains(p) }
    /// The taskbar's menu in Windows' classic menu, like the disk's (95 to 2000).
    func showClassicMenu(_ menu: NSMenu, at p: NSPoint) {
        overflowPanel?.dismiss()
        let panel = StartMenuPanel()
        panel.title = "Taskbar"
        overflowPanel = panel
        panel.showContext(items: TaskbarMenu.classicItems(menu), at: p, in: self)
    }
    #if DEBUG
    var qaClockPoint: NSPoint { NSPoint(x: clockButtonFrame.midX, y: clockButtonFrame.midY) }
    func dismissMenuForQA() { overflowPanel?.dismiss() }
    #endif

    /// Decided by what is on screen, not by what it did last: any program window showing → they
    /// all go; nothing showing → what it put away comes back. Toggling by its own memory alone
    /// felt like cycling the windows once an app had been brought back by hand (Maik).
    static func toggleShowDesktop() {
        let own = Bundle.main.bundleIdentifier
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let onScreen = Set(info.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
        let showing = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != own && !$0.isHidden && onScreen.contains($0.processIdentifier)
        }
        if !showing.isEmpty {
            for app in showing {
                // Kept whatever hide() answers: from a background app it says false and hides all
                // the same, and the next press then had nothing to bring back.
                _ = app.hide()
                if !showDesktopHidden.contains(app) { showDesktopHidden.append(app) }
            }
            // The app in front sometimes ignores the first request while it is still active; ask
            // again once the others are gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { for app in showing where !app.isHidden { _ = app.hide() } }
        } else {
            for app in showDesktopHidden { app.unhide() }
            showDesktopHidden.removeAll()
        }
    }

    /// Un-hide any apps that "Show Desktop" hid, without toggling. Called when the Show
    /// Desktop tile goes away (theme switch, dock stop, app quit) so apps never stay hidden
    /// with no way to bring them back.
    static func restoreShowDesktop() {
        guard !showDesktopHidden.isEmpty else { return }
        for app in showDesktopHidden { app.unhide() }
        showDesktopHidden.removeAll()
    }

    /// Create the view for one tile of the shared row. The only place a `DockTile.Kind` turns
    /// into a view, so adding a kind forces you through here.
    private func addTile(_ tile: DockTile, frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        switch tile.kind {
        case let .app(bundleID, transient):
            addItem(bundleID: bundleID, frame: frame, theme: theme,
                    iconSize: iconSize, isTransient: transient)
        case .dashboard:    addDashboardItem(frame: frame, theme: theme, iconSize: iconSize)
        case .showDesktop:  addShowDesktopItem(frame: frame, theme: theme, iconSize: iconSize)
        case .urlLauncher:  addURLLauncherItem(frame: frame, theme: theme, iconSize: iconSize)
        case .trash:        addTrashItem(frame: frame, theme: theme, iconSize: iconSize)
        case .doomLauncher: addDoomLauncherItem(frame: frame, theme: theme, iconSize: iconSize)
        case .docky(let name): addDockyItem(name, frame: frame, theme: theme, iconSize: iconSize)
        case .subdock(let i):  addSubdockItem(i, frame: frame, theme: theme, iconSize: iconSize)
        case .window(let wid): addWindowItem(wid, frame: frame, theme: theme, iconSize: iconSize)
        }
    }

    // MARK: - Minimised windows (Mac OS X)

    static func windowTileID(_ wid: CGWindowID) -> String { "__window_\(wid)__" }
    /// The minimised window behind a window tile, as the tracker knows it.
    static func windowTileEntry(_ id: String) -> MinimizedWindowTracker.Entry? {
        guard id.hasPrefix("__window_"), let wid = CGWindowID(id.dropFirst(9).dropLast(2)) else { return nil }
        return MinimizedWindowTracker.shared.entries.first { $0.wid == wid }
    }

    private var minimizedChangeWaits = false

    /// A minimised window came, went or was renamed: its tile, and a click waiting for it.
    private func minimizedWindowsChanged() {
        for wid in MinimizeZoom.shared.takeWantedBack({ Self.windowTileEntry(Self.windowTileID($0)) != nil }) {
            if let e = Self.windowTileEntry(Self.windowTileID(wid)) { MinimizedWindowTracker.shared.activate(e) }
        }
        // The tracker also reports focus and title changes, so every switch between apps
        // came through here, and the rebuild dropped a running magnification for a moment.
        // An icon dock only changes when a minimized window comes, goes or is renamed; a
        // taskbar's buttons show titles and the front window, so it keeps rebuilding.
        let minimized = MinimizedWindowTracker.shared.entries.map { "\($0.bundleID)|\($0.title)" }
        defer { lastMinimizedSig = minimized }
        // A window tile comes before the tracker sees its window minimised: the tracker's
        // later report changes nothing on the dock and must not rebuild it a second time.
        if !isWindowsTaskbar, currentTileIDs() == lastItemBundleIDs {
            if minimized != lastMinimizedSig { hoverNames.removeAll() }   // a renamed window
            return
        }
        let before = isWindowsTaskbar ? nil : screenFrames()
        rebuildItems()
        onRunningAppsChanged?()   // resize the dock window to fit the new minimized-tile count
        remagnifyInPlace()
        slide(from: before)
    }

    /// The window in small, as it went, with its app's icon in the lower right corner; a
    /// window minimised before RetroMac saw it shows the icon alone.
    private func addWindowItem(_ wid: CGWindowID, frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let id = Self.windowTileID(wid)
        let item = DockItemView(bundleID: id, frame: frame)
        item.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification
        let bundleID = Self.windowTileEntry(id)?.bundleID ?? MinimizeZoom.shared.tileBundleIDs[wid]
        let appIcon = bundleID.map { ThemeManager.shared.icon(for: $0, size: iconSize) }
        let image = NSImage(size: NSSize(width: iconSize, height: iconSize), flipped: false) { r in
            guard let thumb = MinimizeZoom.shared.thumbs[wid] else { appIcon?.draw(in: r); return true }
            NSGraphicsContext.current?.cgContext.draw(thumb, in: Self.thumbRect(CGSize(width: thumb.width, height: thumb.height), in: r))
            appIcon?.draw(in: NSRect(x: r.maxX - r.width * 0.45, y: r.minY, width: r.width * 0.45, height: r.height * 0.45))
            return true
        }
        item.updateIcon(image)
        item.updateTheme(theme)
        item.onLeftClick = { bid in
            if MinimizeZoom.shared.restoreOwn(wid) { return }   // one of RetroMac's own windows
            if let e = Self.windowTileEntry(bid) { MinimizedWindowTracker.shared.activate(e) }
            else { MinimizeZoom.shared.wantBack(wid) }   // not reported minimised yet: as soon as it is
        }
        addSubview(item)
        itemViews.append(item)
    }

    /// An AmiDock Docky. The clock and the CPU graph are drawn again every second; WinBar opens
    /// the list of open windows, as winbar.docky did, and brings the chosen one forward.
    private func addDockyItem(_ name: String, frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let ticker = AmigaDockyTicker.shared
        let item = DockItemView(bundleID: AmigaDockies.id(name), frame: frame)
        item.updateIcon(AmigaDockies.image(name, size: iconSize, load: ticker.load))
        item.updateTheme(theme)
        item.toolTip = AmigaDockies.names[name]
        item.setAccessibilityLabel(AmigaDockies.names[name])
        switch name {
        case "winbar":
            item.onLeftClick = { [weak item] _ in
                guard let item, let win = item.window else { return }
                AmigaDockies.showWindowList(below: win.convertToScreen(item.convert(item.bounds, to: nil)))
            }
        case "clock": item.onLeftClick = { _ in ClockWidgetController.shared.show() }   // the bigger clock
        case "cpu": item.onLeftClick = { _ in CPUMonitorController.shared.show() }       // the full monitor
        default: break
        }
        item.onRightClick = { [weak self] bid, point in self?.onContextMenu?(bid, point) }
        addSubview(item)
        itemViews.append(item)
        guard name != "winbar" else { return }
        ticker.start()
        ticker.onTick = { [weak self] in
            guard let self else { AmigaDockyTicker.shared.stop(); return }
            let live = self.itemViews.filter { AmigaDockies.name(of: $0.bundleID).map { $0 != "winbar" } == true }
            if live.isEmpty { AmigaDockyTicker.shared.stop(); return }
            let size = live[0].frame.width
            for v in live { v.updateIcon(AmigaDockies.image(AmigaDockies.name(of: v.bundleID) ?? "", size: size, load: AmigaDockyTicker.shared.load)) }
        }
    }

    /// An AmiDock sub-dock: its picture, and a click opens its apps in a column above it.
    private func addSubdockItem(_ index: Int, frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        guard let subs = theme.dock.subdocks, subs.indices.contains(index) else { return }
        let sub = subs[index]
        let item = DockItemView(bundleID: AmigaSubdock.id(sub.name), frame: frame)
        if let url = ThemeManager.shared.activeTheme?.iconResource(sub.icon ?? "drawer.png"), let img = NSImage(contentsOf: url) {
            img.size = NSSize(width: iconSize, height: iconSize)
            item.updateIcon(img)
        }
        item.updateTheme(theme)
        item.toolTip = sub.name
        item.setAccessibilityLabel(sub.name)
        item.onLeftClick = { [weak item] _ in
            guard let item, let win = item.window else { return }
            AmigaSubdock.toggle(sub, theme: theme, above: win.convertToScreen(item.convert(item.bounds, to: nil)))
        }
        item.onRightClick = { [weak self] bid, point in self?.onContextMenu?(bid, point) }
        addSubview(item)
        itemViews.append(item)
    }

    private func addDashboardItem(frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let item = DockItemView(bundleID: "__dashboard__", frame: frame)
        item.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification
        if let dir = ThemeManager.shared.activeTheme?.iconsDirectory,
           let img = NSImage(contentsOf: dir.appendingPathComponent("dashboard.png")) {
            img.size = NSSize(width: iconSize, height: iconSize)
            item.updateIcon(img)
        }
        item.updateTheme(theme)
        item.toolTip = "Dashboard"
        item.onLeftClick = { _ in DashboardController.shared.toggle() }
        item.onRightClick = { [weak self] bid, point in self?.onContextMenu?(bid, point) }
        addSubview(item)
        itemViews.append(item)
    }

    private func addShowDesktopItem(frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let item = DockItemView(bundleID: "__showdesktop__", frame: frame)
        item.magnificationEnabled = theme.hasMagnification && AppSettings.shared.dockMagnification
        if let dir = ThemeManager.shared.activeTheme?.iconsDirectory,
           let img = NSImage(contentsOf: dir.appendingPathComponent("showdesktop.png")) {
            img.size = NSSize(width: iconSize, height: iconSize)
            item.updateIcon(img)
        } else if RetroFrameTheme.isVista { item.updateIcon(VistaTaskbar.showDesktopIcon(size: iconSize)) }
        item.updateTheme(theme)
        item.toolTip = "Show Desktop"
        item.onLeftClick = { _ in DockView.toggleShowDesktop() }
        item.onRightClick = { [weak self] bid, point in self?.onContextMenu?(bid, point) }
        addSubview(item)
        itemViews.append(item)
    }

    /// Vista's Switch between windows: Flip 3D's stack that stays open (Lastenheft 64a, W02).
    private func addFlip3DItem(frame: NSRect, theme: DockThemeConfig, iconSize: CGFloat) {
        let item = DockItemView(bundleID: "__flip3d__", frame: frame)
        item.updateIcon(Flip3D.quickLaunchIcon(size: iconSize))
        item.updateTheme(theme)
        item.toolTip = "Switch between windows"
        item.onLeftClick = { _ in Flip3D.openSticky() }
        addSubview(item)
        itemViews.append(item)
    }

    private func trashIcon(size: CGFloat) -> NSImage {
        // Pixelate for pixel themes so the trash matches the rest of the dock.
        return ThemeManager.shared.pixelatedIfNeeded(rawTrashIcon(size: size), size: size)
    }

    private func rawTrashIcon(size: CGFloat) -> NSImage {
        let trashFull = !isTrashEmpty()

        // Try theme-specific trash icon first. Scale to `size` on the LONGER edge so a
        // non-square can (e.g. Futurama's 52×69) keeps its aspect — forcing a square here
        // squashed the dock trash while the desktop trash (proportional) stayed correct.
        if let themeBundle = ThemeManager.shared.activeTheme {
            let iconsDir = themeBundle.iconsDirectory
            func fitted(_ img: NSImage) -> NSImage {
                let s = img.size
                if s.width > 0, s.height > 0 {
                    let sc = size / max(s.width, s.height)
                    img.size = NSSize(width: s.width * sc, height: s.height * sc)
                } else {
                    img.size = NSSize(width: size, height: size)
                }
                return img
            }
            // Accept both the hyphen names this theme ships and the legacy underscore names.
            let empty = ["trash-empty.png", "trash.png"]
            let full = ["trash-full.png", "trash_full.png"]
            for name in (trashFull ? full + empty : empty) {
                if let img = NSImage(contentsOf: iconsDir.appendingPathComponent(name)) { return fitted(img) }
            }
        }
        // Fallback: AppKit's authentic Aqua trash images, which DO reflect full vs.
        // empty (the .Trash *folder* icon from NSWorkspace does not, so we avoid it).
        let sysName = trashFull ? "NSTrashFull" : "NSTrashEmpty"
        if let img = NSImage(named: NSImage.Name(sysName)) {
            let copy = img.copy() as! NSImage
            copy.size = NSSize(width: size, height: size)
            return copy
        }
        // Last resort: the static folder icon.
        let trashPath = (FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")).path
        let sysIcon = NSWorkspace.shared.icon(forFile: trashPath)
        sysIcon.size = NSSize(width: size, height: size)
        return sysIcon
    }

    var onRunningAppsChanged: (() -> Void)?
    private var isRebuilding = false

    func updateRunningIndicators() {
        let running = Set(
            NSWorkspace.shared.runningApplications.filter(ShowcaseFilter.allows)
                .compactMap { $0.bundleIdentifier }
        )

        let changed = running != runningBundleIDs
        runningBundleIDs = running

        guard let theme = ThemeManager.shared.activeTheme?.config else { return }
        // Control Strip does NOT show running app indicator dots, but still needs rebuild
        if !theme.isControlStrip {
            for item in itemViews {
                if item.bundleID == "__trash__" || item.bundleID.hasPrefix("__folder__") { continue }
                item.setRunningIndicator(visible: running.contains(item.bundleID), theme: theme)
            }
        }

        if changed && AppSettings.shared.dockShowRunningApps && !isRebuilding {
            isRebuilding = true
            onRunningAppsChanged?()
            isRebuilding = false
        }
    }

    func requiredWidth() -> CGFloat {
        guard let theme = ThemeManager.shared.activeTheme?.config else { return 200 }
        let scale = CGFloat(AppSettings.shared.dockIconScale)
        let iconSize = theme.dock.iconSize * scale
        let spacing = theme.dock.spacing * scale
        let padding = theme.dock.padding * scale

        // Control Strip: left cap PNG + icon modules + right cap PNG
        if isControlStrip {
            loadControlStripCaps()
            // Collapsed → only the collapse tab (at the anchored edge) is visible.
            if controlStripCollapsed { return controlStripLeftCapWidth }
            return controlStripFullWidth
        }

        // One list, shared with rebuildItems() and relayoutItems() — see DockTiles.swift. Adding
        // a tile in one place and forgetting the other is what put the trash outside the bar.
        var width = padding * 2 + Self.iconDockRunLength(iconDockTiles(iconSize: iconSize,
                                                                      spacing: spacing),
                                                         spacing: spacing)

        // Futurama: reserve room for the gauge panel (left) and grille end cap (right).
        let futCaps = futuramaCapWidths()
        width += futCaps.left + futCaps.right

        // For vertical docks with grip, add grip height
        if isVertical && hasGrip {
            width += gripHeight
        }

        return width
    }

    private func runningAppsNotInDock() -> [String] {
        var pinnedIDs = Set(AppManager.shared.apps.map { $0.bundleID })
        if let lp = ThemeManager.shared.activeTheme?.config.launchpadBundleID { pinnedIDs.insert(lp) }   // the theme's own tile
        let ownBundleID = Bundle.main.bundleIdentifier ?? ""

        // Apps that currently have minimized windows MUST get a tile regardless of the
        // "show running apps" toggle: the system Dock is hidden, so the tile is the only
        // way to bring those windows back (clicking it calls restoreWindows(for:)).
        // (AmigaOS: they are icons on the Workbench instead.)
        let minimizedIDs = DesktopIconsController.iconifiesToWorkbench ? [] : Set(MinimizedWindowTracker.shared.entries
            .map { $0.bundleID }
            .filter { !pinnedIDs.contains($0) && $0 != ownBundleID })

        guard AppSettings.shared.dockShowRunningApps,
              ThemeManager.shared.activeTheme?.config.dock.showRunning != false else {
            return minimizedIDs.sorted()
        }

        var ids = Set(RegularApps.all.map(\.bundleID).filter { !pinnedIDs.contains($0) && $0 != ownBundleID })
        ids.formUnion(minimizedIDs)   // a minimized non-pinned app must never be missing
        return ids.sorted()
    }

    // MARK: - Drawing

    // MARK: - Pac-Man pellet border (layer-based)
    //
    // Pellets and Pac-Man live in dedicated CAShapeLayers on top of the dock, so the
    // animation NEVER re-rasterizes the whole dock view. A low-rate (15fps) timer moves
    // only those small layers; perimeter geometry + pellet positions are cached and only
    // recomputed when the bar rect (or on/off state) changes. The timer is paused whenever
    // the dock window isn't visible (covered / other Space / display asleep).

    private func ensurePacmanLayers() {
        guard pelletLayer == nil else { return }
        let pl = CAShapeLayer()
        pl.zPosition = 5
        pl.actions = ["path": NSNull()]   // no implicit path fades when pellets get eaten
        layer?.addSublayer(pl)
        pelletLayer = pl
        let pc = CAShapeLayer()
        pc.zPosition = 6
        pc.fillColor = NSColor(red: 1.0, green: 0.85, blue: 0.0, alpha: 1.0).cgColor
        layer?.addSublayer(pc)
        pacLayer = pc
    }

    private func tearDownPacmanLayers() {
        pacmanTimer?.invalidate(); pacmanTimer = nil
        clearClockLabels()
        clearGhosts()
        pacmanIsClock = false
        pelletLayer?.removeFromSuperlayer(); pelletLayer = nil
        pacLayer?.removeFromSuperlayer(); pacLayer = nil
        pacmanConfiguredRect = .zero
        pacmanConfiguredAnimated = nil
        pacmanConfiguredClock = nil
    }

    /// Called from draw() while the pacman-border theme is active. (Re)configures the
    /// layers only when the bar rect or on/off state changed; otherwise the timer keeps
    /// the existing layers moving without any dock redraw.
    private func updatePacmanBorder(rect: NSRect, scale: CGFloat) {
        ensurePacmanLayers()
        let animated = AppSettings.shared.pacmanAnimationEnabled
        let clock = AppSettings.shared.pacmanClockMode
        guard !rect.equalTo(pacmanConfiguredRect)
              || pacmanConfiguredAnimated != animated
              || pacmanConfiguredClock != clock else { return }
        configurePacmanGeometry(rect: rect, scale: scale, animated: animated)
    }

    private func configurePacmanGeometry(rect: NSRect, scale: CGFloat, animated: Bool) {
        pacmanConfiguredRect = rect
        pacmanConfiguredAnimated = animated

        let inset: CGFloat = 11 * scale   // margin between the border elements and the dock edge
        let spacing: CGFloat = 16 * scale
        pacPelletR = (animated ? 2.2 : 1.6) * scale
        pacRadius = 7 * scale
        let f = rect.insetBy(dx: inset, dy: inset)
        guard f.width > 4 * pacRadius, f.height > 2 * pacRadius else {
            pelletLayer?.path = nil; pacLayer?.path = nil; return
        }
        let tl = CGPoint(x: f.minX, y: f.maxY), tr = CGPoint(x: f.maxX, y: f.maxY)
        let br = CGPoint(x: f.maxX, y: f.minY), bl = CGPoint(x: f.minX, y: f.minY)
        pacPerimSegs = [(tl, tr), (tr, br), (br, bl), (bl, tl)]
        pacPerimLen = pacPerimSegs.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        pacPerim = pacPerimLen.reduce(0, +)
        pacTopLen = pacPerimLen.first ?? 0
        pacPelletDists = []
        var d: CGFloat = 0
        while d < pacPerim { pacPelletDists.append(d); d += spacing }

        pelletLayer?.frame = bounds
        pelletLayer?.fillColor = (animated ? NSColor(white: 0.95, alpha: 0.9)
                                           : NSColor(white: 0.55, alpha: 0.5)).cgColor
        pacLayer?.bounds = CGRect(x: 0, y: 0, width: pacRadius * 2, height: pacRadius * 2)

        pacmanPhase = 0
        pacLastEatenCount = -1
        pacDist = 0
        pacDir = 1
        pacBlockCooldown = 0
        eatenPellets.removeAll()
        pacmanConfiguredClock = AppSettings.shared.pacmanClockMode
        clearGhosts()   // reset on any reconfigure / mode switch

        if animated && AppSettings.shared.pacmanClockMode {
            configurePacmanClock()
        } else if animated {
            pacmanIsClock = false
            clearClockLabels()
            rebuildPellets(eatenUpTo: 0)
            updatePac(dist: 0, mouthDeg: 35, animateMove: false)
            startPacmanTimerIfVisible()
        } else {
            pacmanIsClock = false
            clearClockLabels()
            pacmanTimer?.invalidate(); pacmanTimer = nil
            rebuildPellets(eatenUpTo: -1)                       // all pellets visible
            updatePac(dist: pacTopLen / 3.0, mouthDeg: 30, animateMove: false)  // static, ~⅓ along top
        }
    }

    // MARK: - Clock mode (dots → 24 hour numbers, Pac-Man is the hand)

    private func clearClockLabels() {
        clockLabelLayers.forEach { $0.removeFromSuperlayer() }
        clockLabelLayers = []
    }

    private func configurePacmanClock() {
        pacmanIsClock = true
        clearClockLabels()
        pacmanTimer?.invalidate(); pacmanTimer = nil
        guard pacPerim > 0 else { return }

        // Full dot ring stays (same look as the run mode). 24 hour numbers are placed
        // around the dock but all hidden except the CURRENT hour ("current slot");
        // Pac-Man is the hand sitting on the current time. Dots are not eaten.
        pacPelletR *= 0.7   // smaller, less obtrusive in clock mode
        pelletLayer?.fillColor = NSColor(white: 0.62, alpha: 0.4).cgColor
        rebuildPellets(eatenUpTo: -1)   // all dots visible (dim + small)

        let hours = 24
        let fontSize = max(13, pacRadius * 2.4)
        let labelFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        for h in 0..<hours {
            let d = clockHourDist(h)
            let lab = CATextLayer()
            lab.string = "\(h)"
            lab.font = labelFont.fontName as CFString
            lab.fontSize = fontSize
            lab.foregroundColor = NSColor(white: 0.98, alpha: 1).cgColor
            lab.alignmentMode = .center
            lab.contentsScale = window?.backingScaleFactor ?? 2
            lab.bounds = CGRect(x: 0, y: 0, width: fontSize * 2.6, height: fontSize * 1.3)
            lab.position = pointOnPerimeter(d).0
            lab.opacity = 0   // hidden until it's the current slot
            lab.actions = ["opacity": NSNull(), "position": NSNull(), "bounds": NSNull(),
                           "contents": NSNull(), "string": NSNull()]
            layer?.addSublayer(lab)
            clockLabelLayers.append(lab)
        }
        lastClockHour = -1
        updateClockPac()
        startPacmanTimerIfVisible()
    }

    /// Hour `h` mapped around the dock with 06:00 at the start (far-left), wrapping once
    /// around per day.
    private func clockHourDist(_ h: Int) -> CGFloat {
        let idx = ((h - 6) % 24 + 24) % 24
        return CGFloat(idx) / 24.0 * pacPerim
    }

    /// Show the two current hours (current + next); move the Pac-Man hand to the current time.
    private func updateClockPac() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        if hour != lastClockHour {
            lastClockHour = hour
            let next = (hour + 1) % 24
            for (i, lab) in clockLabelLayers.enumerated() { lab.opacity = (i == hour || i == next) ? 1 : 0 }
        }
        // Pac-Man at the current time on the 06:00-anchored scale, snapped to 15 min.
        let totalMin = hour * 60 + minute
        let step = (totalMin / 15) * 15
        let minSince6 = ((step - 6 * 60) % 1440 + 1440) % 1440
        let pacDist = CGFloat(minSince6) / 1440.0 * pacPerim
        updatePac(dist: pacDist, mouthDeg: 32, animateMove: true)
    }

    // MARK: - Ghosts (chase Pac-Man, spawned on icon hover)

    /// Spawn a random-coloured ghost near a hovered icon; it will chase Pac-Man.
    /// Only in the running animation (not clock/static), max 2 at a time.
    func spawnGhostNearItem(frame: CGRect) {
        guard AppSettings.shared.pacmanAnimationEnabled, !AppSettings.shared.pacmanClockMode,
              !pacmanIsClock, pacPerim > 0, pelletLayer != nil, ghosts.count < maxGhosts else { return }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let g = PacGhost(dist: nearestPerimeterDist(to: center))
        g.dir = pacDir
        configureGhost(g)
        g.body.position = pointOnPerimeter(g.dist).0
        layer?.addSublayer(g.body)
        ghosts.append(g)
        startPacmanTimerIfVisible()   // ensure the tick is running to animate the chase
    }

    private func clearGhosts() {
        ghosts.forEach { $0.body.removeFromSuperlayer() }
        ghosts = []
        barrierDists.removeAll()
        // Reset cherry / power state so a fresh run starts clean.
        removeCherry()
        poweredUntilPhase = -1
        nextCherryPhase = 150
    }

    private func nearestPerimeterDist(to p: CGPoint) -> CGFloat {
        var best: CGFloat = 0, bestSq = CGFloat.greatestFiniteMagnitude
        var d: CGFloat = 0
        while d < pacPerim {
            let q = pointOnPerimeter(d).0
            let sq = (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)
            if sq < bestSq { bestSq = sq; best = d }
            d += 8
        }
        return best
    }

    private func loadGhostImageIfNeeded() {
        if ghostCGImage != nil { return }
        guard let dir = ThemeManager.shared.activeTheme?.iconsDirectory,
              let img = NSImage(contentsOf: dir.appendingPathComponent("ghost.png")) else { return }
        var rect = CGRect(origin: .zero, size: img.size)
        ghostCGImage = img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private func configureGhost(_ g: PacGhost) {
        loadGhostImageIfNeeded()
        g.body.zPosition = 7   // above pellets(5) and Pac-Man(6)
        g.body.actions = ["position": NSNull(), "path": NSNull(), "contents": NSNull()]
        g.body.sublayers?.forEach { $0.removeFromSuperlayer() }
        if let img = ghostCGImage {
            // Ghost image at Pac-Man's size.
            let size = pacRadius * 2.0
            g.body.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            g.body.path = nil
            g.body.fillColor = nil
            g.body.contents = img
            g.body.contentsGravity = .resizeAspect
        } else {
            // Fallback: drawn random-colour ghost.
            let gr = pacRadius * 0.95, gw = gr * 2, gh = gr * 2.3
            g.body.bounds = CGRect(x: 0, y: 0, width: gw, height: gh)
            g.body.contents = nil
            g.body.path = ghostPath(gr: gr, gw: gw, gh: gh)
            g.body.fillColor = NSColor(hue: .random(in: 0...1), saturation: 0.85, brightness: 0.95, alpha: 0.95).cgColor
            let er = gr * 0.3
            for ex in [gr * 0.62, gr * 1.38] {
                let eye = CALayer()
                eye.frame = CGRect(x: ex - er, y: gh - gr * 0.95 - er, width: er * 2, height: er * 2)
                eye.cornerRadius = er
                eye.backgroundColor = NSColor.white.cgColor
                g.body.addSublayer(eye)
            }
        }
    }

    private func ghostPath(gr: CGFloat, gw: CGFloat, gh: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let footY = gr * 0.5
        p.move(to: CGPoint(x: 0, y: footY))
        p.addLine(to: CGPoint(x: 0, y: gh - gr))
        p.addArc(center: CGPoint(x: gr, y: gh - gr), radius: gr, startAngle: .pi, endAngle: 0, clockwise: false)
        p.addLine(to: CGPoint(x: gw, y: footY))
        let humps = 3
        let hw = gw / CGFloat(humps)
        for i in 0..<humps {
            let xR = gw - CGFloat(i) * hw
            let xL = gw - CGFloat(i + 1) * hw
            p.addLine(to: CGPoint(x: xR, y: footY))
            p.addQuadCurve(to: CGPoint(x: xL, y: footY), control: CGPoint(x: (xR + xL) / 2, y: -gr * 0.15))
        }
        p.closeSubpath()
        return p
    }

    /// Advance ghosts toward Pac-Man (faster than him, via the shorter arc); a ghost that
    /// reaches him "catches" him → it vanishes and Pac-Man respawns at the start.
    private func perimGap(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        guard pacPerim > 0 else { return 0 }
        let g = (a - b + pacPerim).truncatingRemainder(dividingBy: pacPerim)
        return min(g, pacPerim - g)
    }

    /// Signed shortest perimeter offset of `a` relative to `b` (range ±perim/2).
    private func signedOffset(_ a: CGFloat, from b: CGFloat) -> CGFloat {
        guard pacPerim > 0 else { return 0 }
        var d = (a - b).truncatingRemainder(dividingBy: pacPerim)
        if d > pacPerim / 2 { d -= pacPerim }
        if d < -pacPerim / 2 { d += pacPerim }
        return d
    }

    /// Distance from `pos` to the nearest hovered-icon barrier travelling in `dir`.
    private func barrierGapAhead(pos: CGFloat, dir: CGFloat) -> CGFloat {
        guard pacPerim > 0, !barrierDists.isEmpty else { return .greatestFiniteMagnitude }
        var best = CGFloat.greatestFiniteMagnitude
        for b in barrierDists.values {
            let gap = dir >= 0
                ? (b - pos + pacPerim).truncatingRemainder(dividingBy: pacPerim)
                : (pos - b + pacPerim).truncatingRemainder(dividingBy: pacPerim)
            if gap < best { best = gap }
        }
        return best
    }

    private func wrapDist(_ d: CGFloat) -> CGFloat {
        guard pacPerim > 0 else { return 0 }
        return (d.truncatingRemainder(dividingBy: pacPerim) + pacPerim).truncatingRemainder(dividingBy: pacPerim)
    }

    /// Set/clear a barrier at the perimeter point nearest a hovered icon (run mode only).
    func setHoverBarrier(bundleID: String, frame: CGRect, active: Bool) {
        guard pacPerim > 0, !pacmanIsClock else { barrierDists.removeValue(forKey: bundleID); return }
        if active {
            let c = CGPoint(x: frame.midX, y: frame.midY)
            barrierDists[bundleID] = nearestPerimeterDist(to: c)
        } else {
            barrierDists.removeValue(forKey: bundleID)
        }
    }

    /// Run-mode pellets: hide the ones Pac-Man has eaten (tracked as a set so eating works
    /// in both directions); refill once the whole loop is cleared.
    private func rebuildPelletsEaten() {
        guard let pl = pelletLayer else { return }
        let path = CGMutablePath()
        for (i, d) in pacPelletDists.enumerated() where !eatenPellets.contains(i) {
            let (p, _) = pointOnPerimeter(d)
            path.addEllipse(in: CGRect(x: p.x - pacPelletR, y: p.y - pacPelletR,
                                       width: pacPelletR * 2, height: pacPelletR * 2))
        }
        pl.path = path
    }

    private func updateGhosts(pacDist: CGFloat, powered: Bool) {
        guard pacPerim > 0, !ghosts.isEmpty else { return }
        let catchDist = pacRadius + 4
        var survivors: [PacGhost] = []
        for g in ghosts {
            let speed: CGFloat = powered ? 4.4 * 1.35 * 0.6   // flee slower than Pac-Man
                                         : 4.4 * 1.35         // chase a bit faster
            g.body.opacity = powered ? 0.5 : 1.0

            // Pick the desired direction (unless we're still committed to a recent bounce).
            if g.blockCooldown > 0 {
                g.blockCooldown -= 1
            } else if powered {
                // Flee: move away from Pac-Man (opposite the shorter arc toward him).
                g.dir = signedOffset(pacDist, from: g.dist) >= 0 ? -1 : 1
            } else {
                // Chase from behind: travel the same way Pac-Man is going.
                g.dir = pacDir
            }

            // A hovered icon ahead blocks the ghost → it turns around (player influence).
            if barrierGapAhead(pos: g.dist, dir: g.dir) <= speed + pacRadius {
                g.dir = -g.dir
                g.blockCooldown = 10
            }
            g.dist = wrapDist(g.dist + g.dir * speed)

            let gap = perimGap(pacDist, g.dist)
            if powered {
                if gap < catchDist { g.body.removeFromSuperlayer(); continue }   // eaten
            } else if gap < catchDist {
                g.body.removeFromSuperlayer()   // caught Pac-Man
                pacmanPhase = 0
                self.pacDist = 0; pacDir = 1; pacBlockCooldown = 0   // respawn at the start
                continue
            }

            CATransaction.begin()
            CATransaction.setAnimationDuration(1.0 / 15.0)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
            g.body.position = pointOnPerimeter(g.dist).0
            CATransaction.commit()
            survivors.append(g)
        }
        ghosts = survivors
    }

    // MARK: - Cherry power-up

    private func removeCherry() { cherryLayer?.removeFromSuperlayer(); cherryLayer = nil }

    private func maybeSpawnCherry(pacDist: CGFloat) {
        guard cherryLayer == nil, pacmanPhase >= nextCherryPhase, pacPerim > 0 else { return }
        cherryDist = (pacDist + pacPerim * CGFloat.random(in: 0.3...0.6)).truncatingRemainder(dividingBy: pacPerim)
        let c = buildCherryLayer()
        c.position = pointOnPerimeter(cherryDist).0
        layer?.addSublayer(c)
        cherryLayer = c
    }

    private func buildCherryLayer() -> CALayer {
        let sz = pacRadius * 1.7
        let c = CALayer()
        c.bounds = CGRect(x: 0, y: 0, width: sz, height: sz)
        c.zPosition = 6.5
        c.actions = ["position": NSNull()]
        let r = sz * 0.26
        let berries = CAShapeLayer()
        let bp = CGMutablePath()
        bp.addEllipse(in: CGRect(x: sz * 0.10, y: sz * 0.06, width: r * 2, height: r * 2))
        bp.addEllipse(in: CGRect(x: sz * 0.50, y: sz * 0.06, width: r * 2, height: r * 2))
        berries.path = bp
        berries.fillColor = NSColor.systemRed.cgColor
        berries.frame = c.bounds
        c.addSublayer(berries)
        let stems = CAShapeLayer()
        let sp = CGMutablePath()
        let top = CGPoint(x: sz * 0.70, y: sz * 0.94)
        sp.move(to: CGPoint(x: sz * 0.10 + r, y: sz * 0.06 + r * 1.6)); sp.addQuadCurve(to: top, control: CGPoint(x: sz * 0.34, y: sz * 0.70))
        sp.move(to: CGPoint(x: sz * 0.50 + r, y: sz * 0.06 + r * 1.6)); sp.addQuadCurve(to: top, control: CGPoint(x: sz * 0.72, y: sz * 0.62))
        stems.path = sp
        stems.strokeColor = NSColor.systemGreen.cgColor
        stems.fillColor = nil
        stems.lineWidth = max(1, sz * 0.06)
        stems.frame = c.bounds
        c.addSublayer(stems)
        return c
    }

    private func pacWedgePath(mouthDeg: CGFloat) -> CGPath {
        let c = CGPoint(x: pacRadius, y: pacRadius)
        let p = CGMutablePath()
        p.move(to: c)
        p.addArc(center: c, radius: pacRadius,
                 startAngle: mouthDeg * .pi / 180, endAngle: (360 - mouthDeg) * .pi / 180, clockwise: false)
        p.closeSubpath()
        return p
    }

    private func pointOnPerimeter(_ dist: CGFloat) -> (CGPoint, CGFloat) {
        guard pacPerim > 0 else { return (.zero, 0) }
        var d = dist.truncatingRemainder(dividingBy: pacPerim); if d < 0 { d += pacPerim }
        for (i, s) in pacPerimSegs.enumerated() {
            if d <= pacPerimLen[i] || i == pacPerimSegs.count - 1 {
                let t = pacPerimLen[i] == 0 ? 0 : min(1, d / pacPerimLen[i])
                let p = CGPoint(x: s.0.x + (s.1.x - s.0.x) * t, y: s.0.y + (s.1.y - s.0.y) * t)
                return (p, atan2(s.1.y - s.0.y, s.1.x - s.0.x))
            }
            d -= pacPerimLen[i]
        }
        return (pacPerimSegs.first?.0 ?? .zero, 0)
    }

    /// Set Pac-Man path (mouth) + position + rotation. `animateMove` smooths the 15fps
    /// step over 1/15s so the render server interpolates to ~display rate.
    private func updatePac(dist: CGFloat, mouthDeg: CGFloat, animateMove: Bool, facing: CGFloat = 1) {
        guard let pac = pacLayer else { return }
        let (pt, angRad) = pointOnPerimeter(dist)
        CATransaction.begin()
        if animateMove {
            CATransaction.setAnimationDuration(1.0 / 15.0)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        } else {
            CATransaction.setDisableActions(true)
        }
        pac.path = pacWedgePath(mouthDeg: mouthDeg)
        pac.position = pt
        // Flip the mouth to point along the actual travel direction when reversed.
        pac.setAffineTransform(CGAffineTransform(rotationAngle: angRad + (facing < 0 ? .pi : 0)))
        CATransaction.commit()
    }

    /// eatenUpTo < 0 → all pellets; else hide pellets behind Pac-Man (dist < pacDist).
    private func rebuildPellets(eatenUpTo pacDist: CGFloat) {
        guard let pl = pelletLayer else { return }
        let path = CGMutablePath()
        for d in pacPelletDists where !(pacDist >= 0 && d < pacDist) {
            let (p, _) = pointOnPerimeter(d)
            path.addEllipse(in: CGRect(x: p.x - pacPelletR, y: p.y - pacPelletR,
                                       width: pacPelletR * 2, height: pacPelletR * 2))
        }
        pl.path = path
    }

    private func startPacmanTimerIfVisible() {
        guard pacmanTimer == nil, pacmanShouldAnimate else { return }
        // Clock mode only needs to refresh the hand every ~30s (15-min steps); the
        // run-around mode needs 15fps for smooth motion.
        let interval = pacmanIsClock ? 30.0 : 1.0 / 15.0
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.pacmanIsClock { self.updateClockPac() } else { self.pacmanTick() }
        }
        RunLoop.main.add(t, forMode: .common)
        pacmanTimer = t
    }

    private func pacmanTick() {
        guard pacPerim > 0 else { return }
        pacmanPhase += 1
        let speedPerTick: CGFloat = 4.4   // ~66 px/s at 15fps

        // Barrier handling: a hovered icon ahead reverses Pac-Man. A short cooldown after a
        // bounce prevents jittering in the barrier's catch band.
        if pacBlockCooldown > 0 {
            pacBlockCooldown -= 1
        } else if barrierGapAhead(pos: pacDist, dir: pacDir) <= speedPerTick + pacRadius {
            pacDir = -pacDir
            pacBlockCooldown = 8
        }
        pacDist = wrapDist(pacDist + pacDir * speedPerTick)

        let mouth = (sin(pacmanPhase * 0.5) * 0.5 + 0.5) * 38.0 + 2.0
        updatePac(dist: pacDist, mouthDeg: mouth, animateMove: true, facing: pacDir)

        // Eat any pellet Pac-Man is currently on (direction-independent).
        for (i, d) in pacPelletDists.enumerated() where !eatenPellets.contains(i) {
            if perimGap(d, pacDist) < pacRadius { eatenPellets.insert(i) }
        }
        if eatenPellets.count != pacLastEatenCount {
            pacLastEatenCount = eatenPellets.count
            rebuildPelletsEaten()
        }
        if !pacPelletDists.isEmpty, eatenPellets.count >= pacPelletDists.count {
            eatenPellets.removeAll()          // whole loop cleared → refill
            pacLastEatenCount = 0
            rebuildPelletsEaten()
        }

        // Cherry power-up: spawn sporadically; eating it lets Pac-Man hunt the ghosts.
        maybeSpawnCherry(pacDist: pacDist)
        if cherryLayer != nil, perimGap(cherryDist, pacDist) < pacRadius + 4 {
            removeCherry()
            poweredUntilPhase = pacmanPhase + 120                         // ~8s of power
            nextCherryPhase = pacmanPhase + CGFloat.random(in: 300...600) // next cherry in 20–40s
        }
        updateGhosts(pacDist: pacDist, powered: pacmanPhase < poweredUntilPhase)
    }

    /// Should the animation be running right now? (Theme on, animation enabled, dock visible.)
    private var pacmanShouldAnimate: Bool {
        guard AppSettings.shared.pacmanAnimationEnabled,
              ThemeManager.shared.activeTheme?.config.dock.borderStyle == "pacman",
              ThemeManager.shared.activeTheme?.config.isVertical == false else { return false }
        if let w = window { return w.occlusionState.contains(.visible) }
        return true
    }

    /// Pause/resume from the window-occlusion observer (covered window / other Space / sleep).
    func refreshPacmanAnimationState() {
        if pacmanShouldAnimate { startPacmanTimerIfVisible() }
        else { pacmanTimer?.invalidate(); pacmanTimer = nil }
    }

    private static var beamCache: [String: NSImage] = [:]
    private func beamImage(_ name: String) -> NSImage? {
        if let c = DockView.beamCache[name] { return c }
        guard let url = ThemeManager.shared.activeTheme?.iconResource(name),
              let img = NSImage(contentsOf: url) else { return nil }
        DockView.beamCache[name] = img
        return img
    }

    /// Width the Futurama girder end caps reserve on each side, so the layout can push the first/
    /// last icon clear of the gauge panel (left) and the grille end (right). The cap art keeps its
    /// own aspect: width scales from the resting bar height and each cut-out's native proportions.
    func futuramaCapWidths() -> (left: CGFloat, right: CGFloat) {
        // Key off the theme's declared chrome directly (NOT RetroFrameTheme.key(), which returns
        // "default" whenever dockEnabled is momentarily false) so the icon inset is reserved
        // consistently with what drawFuturamaBeam paints — otherwise icons land on the end caps.
        guard let cfg = ThemeManager.shared.activeTheme?.config,
              cfg.chrome?.style == "futurama",
              let left = beamImage("dock-left.png"), let right = beamImage("dock-right.png"),
              left.size.height > 0, right.size.height > 0 else { return (0, 0) }
        let scale = CGFloat(AppSettings.shared.dockIconScale)
        let barH = cfg.dock.height * scale
        return (left.size.width * (barH / left.size.height),
                right.size.width * (barH / right.size.height))
    }

    /// The Futurama "Planet Express girder": the whole empty dock cut from the mockup as three
    /// slices — the left gauge panel, a UNIFORM recessed-glass middle, and the right grille end.
    /// The middle is a flat, feature-free panel, so it STRETCHES cleanly (no blur, no tiling seams)
    /// while the icons rest on the glass. Each slice keeps its own aspect; the caps carry the
    /// rounded metal frame (its end shadows), so no separate moulding is drawn. Fully opaque —
    /// the metal is solid in the mockup, so the dock ignores the transparency slider here.
    private func drawFuturamaBeam(ctx: CGContext, rect: NSRect, path: NSBezierPath, alpha: CGFloat) {
        guard let left = beamImage("dock-left.png"),
              let mid = beamImage("dock-mid.png"),
              let right = beamImage("dock-right.png"),
              left.size.height > 0, right.size.height > 0 else { return }
        ctx.clear(rect)   // drop the flat rounded base — the beam art defines the shape
        let op = NSCompositingOperation.sourceOver
        let lw = left.size.width * (rect.height / left.size.height)
        let rw = right.size.width * (rect.height / right.size.height)
        // Stretch the uniform recessed-glass panel ONLY between the two caps — NOT across the whole
        // bar — so the caps' rounded, transparent corners stay see-through (a full-width fill behind
        // them squared the dock off). All three slices are cut at the same pixel height, so the metal
        // rails line up exactly at the joins (no step/seam). A 1pt overlap hides the hairline seam.
        let midLeft = rect.minX + lw
        let midRight = rect.maxX - rw
        if midRight > midLeft {
            mid.draw(in: NSRect(x: midLeft - 1, y: rect.minY, width: (midRight - midLeft) + 2, height: rect.height),
                     from: .zero, operation: op, fraction: 1.0)
        }
        left.draw(in: NSRect(x: rect.minX, y: rect.minY, width: lw, height: rect.height),
                  from: .zero, operation: op, fraction: 1.0)
        right.draw(in: NSRect(x: rect.maxX - rw, y: rect.minY, width: rw, height: rect.height),
                   from: .zero, operation: op, fraction: 1.0)
        // Top-edge highlight: a slightly thicker bright rail line along the flat top so the moulding
        // reads continuous through the cap↔mid joins (the stretched middle rail looked thinner than
        // the caps'). The girder's top rail sits ~12/121 of the art height down from the top.
        // Only across the flat middle — the caps' own top rail (now cut so it meets the mid at the
        // same height) carries the edge round the sloped corners, so the line must NOT run onto them.
        // Top-edge highlight that TRACES the girder's real rim: it follows each slice's actual top
        // edge (flat across the middle, curving down onto the rounded caps) and simply stops once the
        // edge drops past the flat band — so it never floats above the metal or ends in a hard step.
        let sfL = rect.height / left.size.height
        let sfM = rect.height / mid.size.height
        let sfR = rect.height / right.size.height
        let cutoff = 22   // stop tracing once the rim has curved down more than this (into a corner)
        var pts: [CGPoint] = []
        func appendEdge(_ name: String, _ x0: CGFloat, _ sf: CGFloat) {
            guard let (rows, _) = beamTopEdge(name) else { return }
            for (col, r) in rows.enumerated() where r >= 0 && r <= cutoff {
                pts.append(CGPoint(x: x0 + CGFloat(col) * sf, y: rect.maxY - (CGFloat(r) + 1.5) * sf))
            }
        }
        appendEdge("dock-left.png", rect.minX, sfL)
        if midRight > midLeft {
            // Same +1.5 rim offset the caps use, so the flat middle meets the caps' traced edge
            // at exactly the same height (no 1–2px notch at the joins).
            let midTopY = rect.maxY - (12.0 + 1.5) * sfM
            pts.append(CGPoint(x: midLeft, y: midTopY)); pts.append(CGPoint(x: midRight, y: midTopY))
        }
        appendEdge("dock-right.png", rect.maxX - rw, sfR)
        pts.sort { $0.x < $1.x }
        if pts.count > 1 {
            ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.setLineWidth(2.5)
            ctx.setStrokeColor(NSColor(srgbRed: 0.82, green: 0.90, blue: 0.82, alpha: 0.9).cgColor)
            ctx.beginPath(); ctx.move(to: pts[0])
            for p in pts.dropFirst() { ctx.addLine(to: p) }
            ctx.strokePath()
        }
    }

    static var beamTopEdgeCache: [String: (rows: [Int], H: Int)] = [:]
    /// Topmost opaque row per column of a beam slice (row 0 = top), so the moulding can follow the
    /// real rim. Cached — computed once per slice from its bitmap.
    private func beamTopEdge(_ name: String) -> (rows: [Int], H: Int)? {
        if let c = DockView.beamTopEdgeCache[name] { return c }
        guard let img = beamImage(name), let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        let W = rep.pixelsWide, H = rep.pixelsHigh
        var top = [Int](repeating: -1, count: W)
        for x in 0..<W {
            for y in 0..<H where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { top[x] = y; break }
        }
        let result = (top, H); DockView.beamTopEdgeCache[name] = result; return result
    }

    override func draw(_ dirtyRect: NSRect) {
        if Self.dockStats {
            let t0 = CACurrentMediaTime()
            defer { let d = CACurrentMediaTime() - t0; statDraws += 1; statDrawTime += d; statMaxDraw = max(statMaxDraw, d); statFlush() }
            drawBody(dirtyRect)
            return
        }
        drawBody(dirtyRect)
    }

    private func drawBody(_ dirtyRect: NSRect) {
        guard let theme = ThemeManager.shared.activeTheme?.config else { return }
        defer { if theme.dock.labelsBelow == true, !theme.isVertical { drawAmiDockExtras(theme) } }
        let ctx = NSGraphicsContext.current!.cgContext
        let scale = CGFloat(AppSettings.shared.dockIconScale)
        // The real Windows XP Luna start bar and the classic Mac Control Strip are fully
        // opaque — never apply the transparency slider to them.
        let isWin7 = RetroFrameTheme.key() == "win7"
        // Win7 Aero is the only translucent Windows taskbar. Classic Windows (95/98/Me → "win98"
        // chrome), XP Luna and the Mac Control Strip are fully opaque and ignore the slider.
        let opaqueBar = theme.isControlStrip
            || RetroFrameTheme.key() == "win98"
            || (theme.isXPStartMenu && !isWin7)
            || AeroLook.current?.glass == false
        let bgAlpha = opaqueBar ? 1.0 : CGFloat(AppSettings.shared.dockTransparency)

        let rect = currentBarRect  // Draw background — expands during magnification
        let cr = theme.dock.cornerRadius * scale

        // ── Mac OS 9 Control Strip ──────────────────────────────────────
        if theme.isControlStrip {
            emberRim.teardown(); updateDirt(rect: .zero, radius: 0, on: false)   // left from a theme before
            drawControlStrip(ctx: ctx, theme: theme, barRect: rect, bgAlpha: bgAlpha)
            return
        }

        // Background color with user transparency applied
        let dark = AquaDark.current
        let bgColor = (dark?.color(\.content) ?? theme.parsedBackgroundColor).withAlphaComponent(
            theme.parsedBackgroundColor.alphaComponent * bgAlpha
        )

        // Build background path first (3D shelf uses trapezoid, flat uses rounded rect)
        // Vertical docks: flush (square) on the screen-edge side, rounded on the
        // other three, with the border drawn on those three sides only.
        var verticalBorderPath: NSBezierPath?
        let bgPath: NSBezierPath
        let flushBottom = theme.dock.squareBottom == true && !theme.isVertical && !theme.has3DShelf && dockPosition != "top"
        // 3D shelf is drawn SHORT — only the lower part of the bar — so icons (placed
        // with their centre on the shelf top) stick out halfway above it. Keep this
        // fraction in sync with the 3D floorY in the layout code.
        let shelfRect = theme.has3DShelf
            ? NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * Self.shelfFraction(frosted: theme.hasFrostedShelf))
            : rect
        if theme.isVertical {
            let paths = verticalBarPaths(rect: rect, radius: cr)
            bgPath = paths.fill
            verticalBorderPath = paths.border
        } else if theme.has3DShelf {
            bgPath = Self.shelfPath(rect, frosted: theme.hasFrostedShelf)
        } else if flushBottom {
            // Sitting on the screen's bottom edge, as Mac OS X 10.0's did: rounded on top,
            // square where it meets the edge, and no border along that edge.
            bgPath = NSBezierPath()
            bgPath.move(to: NSPoint(x: rect.minX, y: rect.minY))
            bgPath.line(to: NSPoint(x: rect.minX, y: rect.maxY - cr))
            bgPath.appendArc(from: NSPoint(x: rect.minX, y: rect.maxY), to: NSPoint(x: rect.minX + cr, y: rect.maxY), radius: cr)
            bgPath.line(to: NSPoint(x: rect.maxX - cr, y: rect.maxY))
            bgPath.appendArc(from: NSPoint(x: rect.maxX, y: rect.maxY), to: NSPoint(x: rect.maxX, y: rect.maxY - cr), radius: cr)
            bgPath.line(to: NSPoint(x: rect.maxX, y: rect.minY))
            bgPath.close()
            let open = NSBezierPath()
            open.move(to: NSPoint(x: rect.minX + 0.5, y: rect.minY))
            open.line(to: NSPoint(x: rect.minX + 0.5, y: rect.maxY - cr))
            open.appendArc(from: NSPoint(x: rect.minX + 0.5, y: rect.maxY - 0.5), to: NSPoint(x: rect.minX + cr, y: rect.maxY - 0.5), radius: max(0, cr - 0.5))
            open.line(to: NSPoint(x: rect.maxX - cr, y: rect.maxY - 0.5))
            open.appendArc(from: NSPoint(x: rect.maxX - 0.5, y: rect.maxY - 0.5), to: NSPoint(x: rect.maxX - 0.5, y: rect.maxY - cr), radius: max(0, cr - 0.5))
            open.line(to: NSPoint(x: rect.maxX - 0.5, y: rect.minY))
            verticalBorderPath = open
        } else {
            if theme.dock.bulge == true {
                let icons = itemViews.map(\.frame)
                updateBandTear(icons: icons, maxScale: theme.magnificationMaxScale, bar: rect)
                bgPath = Self.bulgePath(bar: rect, radius: cr, icons: icons, amount: bandAmount, tear: bandTear, ripX: ripX)
            } else {
                bgPath = NSBezierPath(roundedRect: rect, xRadius: cr, yRadius: cr)
            }
        }

        // Shadow (uses the actual bgPath so it matches trapezoid shape)
        if theme.dock.shadowEnabled {
            ctx.saveGState()
            let shadowColor = theme.parsedShadowColor.cgColor
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: theme.dock.shadowRadius, color: shadowColor)
            bgColor.setFill()
            bgPath.fill()
            ctx.restoreGState()
        }
        if let dark {
            dark.drawDock(rect: theme.has3DShelf && !theme.isVertical ? shelfRect : rect, path: bgPath, edge: dockPosition, alpha: bgAlpha)
        } else if theme.hasFrostedShelf && !theme.isVertical {
            Self.drawFrostedShelf(shelfRect, alpha: bgAlpha)
        } else if theme.hasFrostedShelf {
            // Mountain Lion's side dock: smoked glass, not the frosted floor.
            NSColor(white: 0.12, alpha: 0.55 * bgAlpha).setFill()
            bgPath.fill()
        } else if let look = AeroLook.current {
            look.drawTaskbar(in: rect, alpha: bgAlpha)   // Vista and 7 in the chosen style and colour
        } else if MacBeOS.isOn {
            BeLook.drawFrame(rect, flipped: false)
        } else if MacLuna.isOn {
            ctx.saveGState()
            ctx.setAlpha(bgAlpha); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            MacLuna.drawDock(bgPath, in: rect, side: theme.isVertical)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        } else if theme.hasGradientBackground,
           let gradTop = theme.parsedGradientTop?.withAlphaComponent(
               (theme.parsedGradientTop?.alphaComponent ?? 1) * bgAlpha),
           let gradBottom = theme.parsedGradientBottom?.withAlphaComponent(
               (theme.parsedGradientBottom?.alphaComponent ?? 1) * bgAlpha) {
            ctx.saveGState()
            bgPath.addClip()
            let gradient = NSGradient(starting: gradBottom, ending: gradTop)
            gradient?.draw(in: rect, angle: 90)
            ctx.restoreGState()
        } else {
            bgColor.setFill()
            bgPath.fill()
        }

        updateDirt(rect: rect, radius: cr, on: theme.dock.dirtyGlass == true && !theme.isVertical)

        // Futurama: turn the flat teal bar into the riveted metal girder from the mockup. The metal
        // is solid in the mockup, so the beam is drawn fully opaque regardless of the slider.
        if RetroFrameTheme.key() == "futurama" {
            drawFuturamaBeam(ctx: ctx, rect: rect, path: bgPath, alpha: 1.0)
        }

        // Aqua pinstripe texture, as 10.0.4's dock had it: a four-point period, one row a touch
        // brighter and, two rows on, one a touch darker (#ADBDD7 and #A3B3CF on #A7B8D2),
        // counted down from the top edge. A shade stronger than the original, which was drawn
        // at 1x; on a Retina screen the same contrast read as no lines at all.
        if theme.dock.pinstripe == true, dark == nil {
            ctx.saveGState()
            bgPath.addClip()
            var yy = rect.maxY - 2
            while yy > rect.minY {
                NSColor.white.withAlphaComponent(0.11 * bgAlpha).setFill()
                ctx.fill(NSRect(x: rect.minX, y: yy, width: rect.width, height: 1))
                NSColor.black.withAlphaComponent(0.05 * bgAlpha).setFill()
                ctx.fill(NSRect(x: rect.minX, y: yy - 2, width: rect.width, height: 1))
                yy -= 4
            }
            ctx.restoreGState()
        }

        // Windows XP Luna taskbar: a bright highlight line along the very top edge + a thin
        // gloss band just below it, the way the real Luna start bar catches the light.
        if theme.isXPStartMenu && !theme.isVertical {
            ctx.saveGState()
            bgPath.addClip()
            if aquaUnit != nil {
                XPAqua.drawBar(in: rect)
            } else if AeroLook.current != nil {
                // Its light is part of drawTaskbar.
            } else if let luna = LunaPalette.current {
                luna.taskbar.draw(in: rect, flipped: false)
            } else if isWin7 {
                // Aero: a soft white highlight along the top edge (no bright Luna-blue line).
                NSColor.white.withAlphaComponent(0.45 * bgAlpha).setFill()
                ctx.fill(NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1))
                NSColor.white.withAlphaComponent(0.10 * bgAlpha).setFill()
                ctx.fill(NSRect(x: rect.minX, y: rect.maxY - 5, width: rect.width, height: 4))
            } else if RetroFrameTheme.isLonghorn {
                // Slate, row by row off 4074's 30-pixel bar (4051's Taskleiste.png the same): a dark
                // top line, a bright gloss under it, then neutral grey down to #4E4E4E, lifting at the foot.
                let rows: [CGFloat] = [0x88, 0xDE, 0xC3, 0xA5, 0x8E, 0x83, 0x7E, 0x7A, 0x7A, 0x76, 0x71, 0x6F, 0x6A, 0x67, 0x63,
                                       0x5F, 0x5C, 0x59, 0x56, 0x54, 0x52, 0x50, 0x4E, 0x4E, 0x4E, 0x4E, 0x4E, 0x4F, 0x52, 0x54]
                let h = rect.height / CGFloat(rows.count)
                for (i, v) in rows.enumerated() {
                    NSColor(white: v / 255, alpha: bgAlpha).setFill()
                    ctx.fill(NSRect(x: rect.minX, y: rect.maxY - CGFloat(i + 1) * h, width: rect.width, height: h + 0.5))
                }
            } else {
                NSColor(srgbRed: 0.62, green: 0.82, blue: 1.0, alpha: 0.9 * bgAlpha).setFill()
                ctx.fill(NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1))
                NSColor.white.withAlphaComponent(0.16 * bgAlpha).setFill()
                ctx.fill(NSRect(x: rect.minX, y: rect.maxY - 4, width: rect.width, height: 3))
            }
            ctx.restoreGState()
        }

        // 3D shelf: glass highlight on upper portion
        if theme.has3DShelf && !theme.hasFrostedShelf && !theme.isVertical, dark == nil {
            let topInset = shelfRect.height * 0.15
            let glassHeight = shelfRect.height * 0.4
            let glassRect = NSRect(x: shelfRect.minX + topInset * 0.6, y: shelfRect.maxY - glassHeight,
                                   width: shelfRect.width - topInset * 1.2, height: glassHeight)
            ctx.saveGState()
            bgPath.addClip()
            let glass = NSGradient(colors: [
                NSColor.white.withAlphaComponent(0.24 * bgAlpha),   // 10.6.6: the glass brightens towards its front
                NSColor.white.withAlphaComponent(0.02 * bgAlpha),
            ])
            glass?.draw(in: glassRect, angle: 90)
            ctx.restoreGState()
        }

        // Shelf highlight line (horizontal floor — only for bottom docks)
        if let shelfColor = theme.parsedShelfLineColor, !theme.isVertical {
            shelfColor.withAlphaComponent(shelfColor.alphaComponent * bgAlpha).setStroke()
            let shelfLine = NSBezierPath()
            let shelfY = shelfRect.minY + shelfRect.height * 0.38
            shelfLine.move(to: NSPoint(x: shelfRect.minX + cr, y: shelfY))
            shelfLine.line(to: NSPoint(x: shelfRect.maxX - cr, y: shelfY))
            shelfLine.lineWidth = 1
            shelfLine.stroke()
        }

        // 3D bevel (for Platinum / Win95 themes)
        if win9xUnit != nil {
            // 95 to 2000: the bar runs off the screen at both sides and below, so only its top shows
            // an edge, one pixel of light and one of white.
            let edge = Win98Scheme.activeBevelColors()
            (edge?.light ?? NSColor(white: 0.87, alpha: 1)).setFill()
            NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1).fill()
            (edge?.hilight ?? .white).setFill()
            NSRect(x: rect.minX, y: rect.maxY - 2, width: rect.width, height: 1).fill()
        } else if theme.dock.bevelWidth > 0, LunaPalette.current == nil {
            let bw = theme.dock.bevelWidth
            if let topColor = theme.parsedBevelTopColor {
                topColor.setStroke()
                let topLine = NSBezierPath()
                topLine.move(to: NSPoint(x: rect.minX + cr, y: rect.maxY - bw / 2))
                topLine.line(to: NSPoint(x: rect.maxX - cr, y: rect.maxY - bw / 2))
                topLine.lineWidth = bw
                topLine.stroke()

                let leftLine = NSBezierPath()
                leftLine.move(to: NSPoint(x: rect.minX + bw / 2, y: rect.minY + cr))
                leftLine.line(to: NSPoint(x: rect.minX + bw / 2, y: rect.maxY - cr))
                leftLine.lineWidth = bw
                leftLine.stroke()
            }
            if let bottomColor = theme.parsedBevelBottomColor {
                bottomColor.setStroke()
                let bottomLine = NSBezierPath()
                bottomLine.move(to: NSPoint(x: rect.minX + cr, y: rect.minY + bw / 2))
                bottomLine.line(to: NSPoint(x: rect.maxX - cr, y: rect.minY + bw / 2))
                bottomLine.lineWidth = bw
                bottomLine.stroke()

                let rightLine = NSBezierPath()
                rightLine.move(to: NSPoint(x: rect.maxX - bw / 2, y: rect.minY + cr))
                rightLine.line(to: NSPoint(x: rect.maxX - bw / 2, y: rect.maxY - cr))
                rightLine.lineWidth = bw
                rightLine.stroke()
            }
        }

        // Border — vertical docks stroke only the 3 visible sides (top, bottom, and
        // the interior side toward screen center); the screen-edge side stays flush.
        if theme.dock.borderWidth > 0, LunaPalette.current == nil, !(theme.hasFrostedShelf && !theme.isVertical) {
            (dark?.color(\.dockRim, theme.has3DShelf ? 0.45 : 0.9) ?? (theme.hasFrostedShelf ? NSColor.white.withAlphaComponent(0.28) : theme.parsedBorderColor)).setStroke()
            let strokePath = verticalBorderPath ?? bgPath
            strokePath.lineWidth = theme.dock.borderWidth
            strokePath.stroke()
        }

        // Pac-Man pellet border — drawn via dedicated CALayers (see updatePacmanBorder),
        // not into this view's backing, so the animation never re-rasterizes the dock.
        if theme.dock.borderStyle == "ember", let host = layer {
            emberRim.update(host: host, path: bgPath.cgPath, restBar: rect)
        } else {
            emberRim.teardown()
        }
        if theme.dock.borderStyle == "pacman", !theme.isVertical {
            updatePacmanBorder(rect: rect, scale: scale)
            doomSlayer.teardown()
        } else if theme.dock.borderStyle == "doomslayer", !theme.isVertical, let host = layer {
            doomSlayer.update(host: host, view: self, barRect: rect, scale: scale)
            tearDownPacmanLayers()
        } else {
            tearDownPacmanLayers()
            doomSlayer.teardown()
        }

        // Grip dots handle (BeOS deskbar style)
        if theme.hasGrip && theme.isVertical {
            let gripHeight: CGFloat = 18
            let gripY = rect.maxY - gripHeight - 3
            let dotSize: CGFloat = 2
            let dotSpacing: CGFloat = 4
            let centerX = rect.midX
            let cols = 3
            let rows = 3
            let totalW = CGFloat(cols - 1) * dotSpacing
            let totalH = CGFloat(rows - 1) * dotSpacing
            let startX = centerX - totalW / 2
            let startY = gripY + (gripHeight - totalH) / 2
            for row in 0..<rows {
                for col in 0..<cols {
                    let dx = startX + CGFloat(col) * dotSpacing
                    let dy = startY + CGFloat(row) * dotSpacing
                    // Light dot (highlight)
                    NSColor.white.setFill()
                    NSBezierPath(ovalIn: NSRect(x: dx - dotSize / 2, y: dy - dotSize / 2 + 0.5,
                                                width: dotSize, height: dotSize)).fill()
                    // Dark dot (shadow)
                    NSColor(white: 0.55, alpha: 1).setFill()
                    NSBezierPath(ovalIn: NSRect(x: dx - dotSize / 2 + 0.5, y: dy - dotSize / 2,
                                                width: dotSize, height: dotSize)).fill()
                }
            }
        }

        // Vertical taskbar separators. Win98/Me (classic start menu) draws the authentic
        // toolbar-band GRIPPER: a raised vertical ridge (highlight on the left, shadow on the
        // right), the little grab handle at the left of Quick Launch and the task-button band.
        // (A raised ridge, not a sunken groove — the groove was nearly invisible.)
        func drawTaskbarSeparator(atX sx: CGFloat) {
            if let u = win9xUnit {
                // 98: an etched line over the button row (shadow, then highlight) and 4 after it a
                // raised 3 x 18 grip, 2 below the row's top.
                let row = onPixels(NSRect(x: sx.rounded(), y: rect.minY + 2 * u, width: 1, height: 22 * u))
                NSColor(white: 0.5, alpha: 1).setFill(); row.fill()
                NSColor.white.setFill(); row.offsetBy(dx: 1, dy: 0).fill()
                let grip = onPixels(NSRect(x: (sx + 4 * u).rounded(), y: row.maxY - 20 * u, width: (3 * u).rounded(), height: 18 * u))
                NSColor.white.setFill()
                NSRect(x: grip.minX, y: grip.minY, width: 1, height: grip.height).fill()
                NSRect(x: grip.minX, y: grip.maxY - 1, width: grip.width, height: 1).fill()
                NSColor(white: 0.5, alpha: 1).setFill()
                NSRect(x: grip.maxX - 1, y: grip.minY, width: 1, height: grip.height).fill()
                NSRect(x: grip.minX, y: grip.minY, width: grip.width, height: 1).fill()
            } else if theme.dock.startMenuStyle == "classic" {
                let top = rect.minY + 3, gh = rect.height - 6
                NSColor.white.setFill()                                   // highlight (left)
                NSBezierPath(rect: NSRect(x: sx - 1, y: top, width: 1, height: gh)).fill()
                NSColor(white: 0.50, alpha: 1).setFill()                  // shadow (right)
                NSBezierPath(rect: NSRect(x: sx + 1, y: top, width: 1, height: gh)).fill()
            } else if theme.dock.separatorStyle == "groove" {
                // Mac OS X 10.4: a dark line with a light one either side, measured off a 10.4
                // dock (#213B78 between #9FA9C7 on a #8A97BB shelf).
                let x = (sx - 0.5).rounded(.down)
                let line = NSRect(x: x, y: shelfRect.minY + 1, width: 1, height: shelfRect.height - 2)
                NSColor(white: 1, alpha: 0.15).setFill()
                line.offsetBy(dx: -1, dy: 0).fill(); line.offsetBy(dx: 1, dy: 0).fill()
                NSColor(white: 0, alpha: 0.55).setFill()
                line.fill()
            } else if theme.dock.separatorStyle == "slant" {
                // OS X 10.9: a thin dark line across the glass floor, leaning like the shelf's
                // ends (more the further it sits from the middle), with a faint light edge on the
                // outer side. Measured off 13A603's dock: about 15 % darker than the glass.
                let front = shelfRect.minY + Self.frostedFrontHeight + 1, back = shelfRect.maxY - 1
                let lean = MavericksLook.lean * (sx - shelfRect.midX) / max(1, shelfRect.width / 2)
                let p = NSBezierPath()
                p.move(to: NSPoint(x: sx, y: front))
                p.line(to: NSPoint(x: sx - lean * (back - front), y: back))
                p.lineWidth = 1
                NSGraphicsContext.saveGraphicsState()
                let side: CGFloat = sx >= shelfRect.midX ? 1 : -1
                let shift = NSAffineTransform(); shift.translateX(by: side, yBy: 0); shift.concat()
                NSColor(white: 1, alpha: 0.12).setStroke(); p.stroke()
                NSGraphicsContext.restoreGraphicsState()
                // On dark glass a dark line would be lost: there the line itself is the light one.
                (dark?.color(\.dockEdge, 0.45) ?? NSColor(white: 0, alpha: 0.2)).setStroke(); p.stroke()
            } else if MacBeOS.isOn {
                BeLook.rule(NSRect(x: sx.rounded(), y: shelfRect.minY + 4, width: 2, height: shelfRect.height - 8), vertical: true)
            } else if MacLuna.isOn {
                MacLuna.drawDockRule(x: sx.rounded(), in: shelfRect)
            } else if theme.dock.separatorStyle == "line" {
                // Mac OS X 10.0: one solid light line, the shelf's full height, clearly paler
                // than the dock (#DBE2ED on #ACBDD6 in 10.0.4). White: the dock is a translucent
                // white now, and a grey line all but vanished on it.
                (dark?.color(\.dockEdge) ?? .white).setFill()
                let x = (sx - 0.5).rounded(.down)
                NSBezierPath(rect: NSRect(x: x, y: shelfRect.minY + 1, width: 1, height: shelfRect.height - 2)).fill()
            } else if theme.has3DShelf && !theme.hasFrostedShelf && !theme.isVertical {
                // Snow Leopard: a zebra crossing on the glass, its light bars widening, thickening
                // and spacing out towards the front. Measured off a 10.6.6 dock with a 49-point
                // shelf and 54-point icons: tops and heights against the shelf, widths against the icons.
                let h = shelfRect.height, iw = theme.dock.iconSize * scale / 54
                let tops: [CGFloat] = [3, 6, 9, 13, 17, 23, 30, 39]
                let heights: [CGFloat] = [2, 2, 2, 3, 3, 4, 5, 6]
                let widths: [CGFloat] = [9, 10, 12, 13, 15, 17, 20, 22]
                NSColor(white: 1, alpha: 0.32).setFill()
                for i in tops.indices {
                    let w = widths[i] * iw, bh = heights[i] * h / 49
                    NSRect(x: sx - w / 2, y: shelfRect.maxY - tops[i] * h / 49 - bh, width: w, height: bh).fill()
                }
            } else {
                // A single thin vertical "zebra" of short light dashes (not a solid line).
                NSColor(white: 0.9, alpha: 0.5).setFill()
                let top = shelfRect.minY + shelfRect.height * 0.20
                let bottom = shelfRect.minY + shelfRect.height * 0.88
                let dashW: CGFloat = 3, dashH: CGFloat = 1.5, gap: CGFloat = 2.5
                var yy = top
                while yy < bottom {
                    NSBezierPath(rect: NSRect(x: sx - dashW / 2, y: yy, width: dashW, height: dashH)).fill()
                    yy += dashH + gap
                }
            }
        }
        if let startSepX = startSeparatorX { drawTaskbarSeparator(atX: startSepX) }
        // Separator between pinned (quick launch) and running apps
        if let sepX = separatorX { if let u = aquaUnit { XPAqua.separator(x: sepX, in: dockBarRect, unit: u) } else { drawTaskbarSeparator(atX: sepX) } }
        for sepY in [separatorY, trashSeparatorY].compactMap({ $0 }) {
            let sepColor = theme.parsedBorderColor.withAlphaComponent(0.4)
            sepColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.width * 0.15, y: sepY - 0.5, width: rect.width * 0.7, height: 1),
                         xRadius: 0.5, yRadius: 0.5).fill()
        }
        if let trashSepX = trashSeparatorX { drawTaskbarSeparator(atX: trashSepX) }

        // Where a dragged program can be pinned
        if quickLaunchLit, !quickLaunchFrame.isEmpty {
            let zone = quickLaunchFrame.insetBy(dx: 0.5, dy: 2.5)
            NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
            zone.fill()
            NSColor.controlAccentColor.setStroke()
            NSBezierPath(rect: zone).stroke()
        }

        // Drop insertion indicator
        if let m = dropMarker {
            NSColor.controlAccentColor.setFill()
            if isVertical {
                NSBezierPath(roundedRect: NSRect(x: rect.minX + 4, y: m - 1, width: rect.width - 8, height: 2),
                             xRadius: 1, yRadius: 1).fill()
            } else {
                NSBezierPath(roundedRect: NSRect(x: m - 1, y: 4, width: 2, height: rect.height - 8),
                             xRadius: 1, yRadius: 1).fill()
            }
        }

        // OS/2 WarpCenter: draw sunken trays around each dock icon
        if theme.dock.startButtonStyle == "sunken" {
            let dark = NSColor(calibratedWhite: 0.502, alpha: 1)   // #808080
            let vdark = NSColor(calibratedWhite: 0.25, alpha: 1)   // #404040
            let light = NSColor.white
            let trayPad: CGFloat = 2  // padding around icon inside tray

            for item in itemViews {
                let f = item.frame
                let tr = NSRect(x: f.minX - trayPad, y: f.minY - trayPad,
                                width: f.width + trayPad * 2, height: f.height + trayPad * 2)
                // Fill
                NSColor(calibratedWhite: 0.753, alpha: 1).setFill()
                NSBezierPath(rect: tr).fill()
                // Outer: dark top+left, white bottom+right
                dark.setStroke()
                var line = NSBezierPath()
                line.move(to: NSPoint(x: tr.minX, y: tr.maxY - 0.5))
                line.line(to: NSPoint(x: tr.maxX, y: tr.maxY - 0.5))
                line.lineWidth = 1; line.stroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: tr.minX + 0.5, y: tr.minY))
                line.line(to: NSPoint(x: tr.minX + 0.5, y: tr.maxY))
                line.lineWidth = 1; line.stroke()
                light.setStroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: tr.minX, y: tr.minY + 0.5))
                line.line(to: NSPoint(x: tr.maxX, y: tr.minY + 0.5))
                line.lineWidth = 1; line.stroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: tr.maxX - 0.5, y: tr.minY))
                line.line(to: NSPoint(x: tr.maxX - 0.5, y: tr.maxY))
                line.lineWidth = 1; line.stroke()
                // Inner shadow
                vdark.setStroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: tr.minX + 1, y: tr.maxY - 1.5))
                line.line(to: NSPoint(x: tr.maxX - 1, y: tr.maxY - 1.5))
                line.lineWidth = 1; line.stroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: tr.minX + 1.5, y: tr.minY + 1))
                line.line(to: NSPoint(x: tr.minX + 1.5, y: tr.maxY - 1))
                line.lineWidth = 1; line.stroke()
            }
        }

        // Start button (themed: XP uses green gradient + rounded, classic uses gray bevel)
        if hasStartButton && !startButtonFrame.isEmpty {
            let iconSize = theme.dock.iconSize * scale
            let pressOffset: CGFloat = startButtonDown ? 1 : 0
            let isXPStyle = theme.isXPStartMenu

            if let u = aquaUnit {
                XPAqua.drawStart(in: startButtonFrame, open: startButtonDown, hover: startButtonHovered, unit: u)
            } else if isXPStyle {
                // XP Luna start button
                let btnRect = startButtonFrame
                let btnH = btnRect.height

                // Draw background: bitmap sprite sheet or fallback gradient
                if let imgs = startButtonImages {
                    let stateImage: NSImage
                    if startButtonDown {
                        stateImage = imgs.pressed
                    } else if startButtonHovered {
                        stateImage = imgs.hover
                    } else {
                        stateImage = imgs.normal
                    }
                    stateImage.draw(in: btnRect,
                                    from: NSRect(origin: .zero, size: stateImage.size),
                                    operation: .sourceOver, fraction: 1.0,
                                    respectFlipped: true,
                                    hints: [.interpolation: NSImageInterpolation.high.rawValue])
                    if RetroFrameTheme.isLonghorn {
                        Self.drawSlateFlag(in: btnRect, hover: startButtonHovered && !startButtonDown, pressed: startButtonDown)
                    }
                } else {
                    // Authentic XP Luna green start button: glossy, rounded pill, hover-lift.
                    var gTop = theme.dock.startButtonGradientTop.map { NSColor.fromHex($0) }
                        ?? NSColor(red: 0.38, green: 0.76, blue: 0.25, alpha: 1.0)
                    var gBot = theme.dock.startButtonGradientBottom.map { NSColor.fromHex($0) }
                        ?? NSColor(red: 0.17, green: 0.49, blue: 0.09, alpha: 1.0)
                    if startButtonHovered && !startButtonDown {
                        gTop = gTop.blended(withFraction: 0.18, of: .white) ?? gTop
                        gBot = gBot.blended(withFraction: 0.10, of: .white) ?? gBot
                    }
                    let top = startButtonDown ? gBot : gTop
                    let bottom = startButtonDown ? gTop : gBot
                    let btnPath = NSBezierPath(roundedRect: btnRect, xRadius: 6, yRadius: 6)
                    NSGradient(starting: bottom, ending: top)?.draw(in: btnPath, angle: 90)
                    // glossy white highlight over the top ~half
                    NSGraphicsContext.current?.saveGraphicsState(); btnPath.addClip()
                    let gloss = NSRect(x: btnRect.minX, y: btnRect.midY,
                                       width: btnRect.width, height: btnRect.height * 0.5)
                    NSGradient(starting: NSColor.white.withAlphaComponent(0),
                               ending: NSColor.white.withAlphaComponent(startButtonDown ? 0.12 : 0.42))?
                        .draw(in: gloss, angle: 90)
                    NSGraphicsContext.current?.restoreGraphicsState()
                    // light inner edge + dark outline for the beveled look
                    NSColor.white.withAlphaComponent(0.5).setStroke()
                    NSBezierPath(roundedRect: btnRect.insetBy(dx: 0.75, dy: 0.75), xRadius: 5, yRadius: 5).stroke()
                    NSColor(red: 0.12, green: 0.34, blue: 0.06, alpha: 0.85).setStroke()
                    btnPath.stroke()
                }

                // The bitmap sprite already bakes in the flag + "start"; only the programmatic
                // green fallback needs the flag/label overlay below.
                if startButtonImages == nil {
                // Windows flag icon — large, proportional to button height
                let iconSz = max(20, btnH * 0.52)
                if let icon = startButtonIcon {
                    let iconRect = NSRect(
                        x: btnRect.minX + 8 + pressOffset,
                        y: btnRect.midY - iconSz / 2 - pressOffset,
                        width: iconSz, height: iconSz)
                    icon.draw(in: iconRect)
                }

                // "start" label — white bold italic with shadow
                let label = theme.dock.startButtonLabel ?? "start"
                let fontSize = max(15, btnH * 0.46)
                let boldFont = NSFont.boldSystemFont(ofSize: fontSize)
                let italicFont = NSFont(descriptor: boldFont.fontDescriptor.withSymbolicTraits(.italic),
                                        size: fontSize) ?? boldFont
                let shadow = NSShadow()
                shadow.shadowColor = NSColor(white: 0, alpha: 0.5)
                shadow.shadowOffset = NSSize(width: 1, height: -1)
                shadow.shadowBlurRadius = 1
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: italicFont,
                    .foregroundColor: NSColor.white,
                    .shadow: shadow,
                ]
                let labelSize = (label as NSString).size(withAttributes: attrs)
                let labelX = btnRect.minX + 8 + iconSz + 3 + pressOffset
                let labelY = btnRect.midY - labelSize.height / 2 - pressOffset
                (label as NSString).draw(at: NSPoint(x: labelX, y: labelY), withAttributes: attrs)
                }   // end programmatic-fallback flag + label
            } else {
                let btnStyle = theme.dock.startButtonStyle ?? "raised"

                if btnStyle == "sunken" {
                    // OS/2 WarpCenter: bitmap-based start button
                    // The sprite sheet contains the complete button graphic
                    // (sunken tray + OS/2 WARP text, all baked in)
                    if let imgs = startButtonImages {
                        let stateImage: NSImage
                        if startButtonDown {
                            stateImage = imgs.pressed
                        } else if startButtonHovered {
                            stateImage = imgs.hover
                        } else {
                            stateImage = imgs.normal
                        }
                        stateImage.draw(in: startButtonFrame,
                                        from: NSRect(origin: .zero, size: stateImage.size),
                                        operation: .sourceOver, fraction: 1.0,
                                        respectFlipped: true,
                                        hints: [.interpolation: NSImageInterpolation.high.rawValue])
                    } else {
                        // Fallback: procedural sunken tray
                        let r = startButtonFrame
                        let bg: NSColor = startButtonDown
                            ? NSColor(calibratedWhite: 0.72, alpha: 1)
                            : NSColor(calibratedWhite: 0.753, alpha: 1)
                        bg.setFill()
                        NSBezierPath(rect: r).fill()

                        let dark = NSColor(calibratedWhite: 0.502, alpha: 1)
                        let vdark = NSColor(calibratedWhite: 0.25, alpha: 1)
                        let light = NSColor.white
                        dark.setStroke()
                        var line = NSBezierPath()
                        line.move(to: NSPoint(x: r.minX, y: r.maxY - 0.5))
                        line.line(to: NSPoint(x: r.maxX, y: r.maxY - 0.5))
                        line.lineWidth = 1; line.stroke()
                        line = NSBezierPath()
                        line.move(to: NSPoint(x: r.minX + 0.5, y: r.minY))
                        line.line(to: NSPoint(x: r.minX + 0.5, y: r.maxY))
                        line.lineWidth = 1; line.stroke()
                        light.setStroke()
                        line = NSBezierPath()
                        line.move(to: NSPoint(x: r.minX, y: r.minY + 0.5))
                        line.line(to: NSPoint(x: r.maxX, y: r.minY + 0.5))
                        line.lineWidth = 1; line.stroke()
                        line = NSBezierPath()
                        line.move(to: NSPoint(x: r.maxX - 0.5, y: r.minY))
                        line.line(to: NSPoint(x: r.maxX - 0.5, y: r.maxY))
                        line.lineWidth = 1; line.stroke()
                        vdark.setStroke()
                        line = NSBezierPath()
                        line.move(to: NSPoint(x: r.minX + 1, y: r.maxY - 1.5))
                        line.line(to: NSPoint(x: r.maxX - 1, y: r.maxY - 1.5))
                        line.lineWidth = 1; line.stroke()
                        line = NSBezierPath()
                        line.move(to: NSPoint(x: r.minX + 1.5, y: r.minY + 1))
                        line.line(to: NSPoint(x: r.minX + 1.5, y: r.maxY - 1))
                        line.lineWidth = 1; line.stroke()
                    }
                } else if btnStyle == "flat" {
                    // Flat: no bevel, just background
                    (Win98Scheme.activeFaceColor() ?? NSColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1)).setFill()
                    NSBezierPath(rect: startButtonFrame).fill()
                } else {
                    // Windows 95 to 2000
                    (Win98Scheme.activeFaceColor() ?? NSColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1)).setFill()
                    startButtonFrame.fill()
                    Win98Bevel.button(startButtonFrame, pressed: startButtonDown)
                    if startButtonDown, let u = win9xUnit, !Win9xText.tahoma { drawFocusDots(in: startButtonFrame, unit: u) }
                }

                // Only draw procedural icon+label when NOT using bitmap sprite sheet
                if !(btnStyle == "sunken" && startButtonImages != nil) {
                    let isSunkenBtn = btnStyle == "sunken"
                    let u = win9xUnit
                    let iconSz = u.map { 16 * $0 } ?? max(18, iconSize * (isSunkenBtn ? 0.60 : 0.78))
                    let iconPad: CGFloat = u.map { 4 * $0 } ?? (isSunkenBtn ? 3 : 5)
                    let iconGap: CGFloat = u.map { 2 * $0 } ?? (isSunkenBtn ? 2 : 3)
                    if let icon = startButtonIcon {
                        let label = theme.dock.startButtonLabel ?? "Start"
                        let iconX: CGFloat
                        if label.isEmpty {
                            iconX = startButtonFrame.midX - iconSz / 2 + pressOffset
                        } else {
                            iconX = startButtonFrame.minX + iconPad + pressOffset
                        }
                        let iconRect = NSRect(
                            x: iconX,
                            y: startButtonFrame.midY - iconSz / 2 - pressOffset,
                            width: iconSz, height: iconSz)
                        icon.draw(in: iconRect)
                    }

                    let label = theme.dock.startButtonLabel ?? "Start"
                    if !label.isEmpty, let u {
                        let scale = window?.backingScaleFactor ?? 2
                        Win9xText.draw(label, bold: true, x: startButtonFrame.minX + iconPad + iconSz + iconGap + pressOffset,
                                       baselineY: startButtonFrame.maxY - 15 * u - pressOffset,
                                       pixel: Win9xText.pixel(u, scale: scale), scale: scale)
                    } else if !label.isEmpty {
                        let font = NSFont.boldSystemFont(ofSize: max(13, iconSize * 0.55))
                        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
                        let labelSize = (label as NSString).size(withAttributes: attrs)
                        let labelX = startButtonFrame.minX + iconPad + iconSz + iconGap + pressOffset
                        let labelY = startButtonFrame.midY - labelSize.height / 2 - pressOffset
                        (label as NSString).draw(at: NSPoint(x: labelX, y: labelY), withAttributes: attrs)
                    }
                }
            }
        }

        // Clock / System tray
        if hasClock && !clockFrame.isEmpty {
            let isWin7Tray = RetroFrameTheme.key() == "win7"
            let isXPClock = theme.isXPStartMenu && !isWin7Tray

            if let u = aquaUnit {
                drawAquaTray(unit: u)
            } else if isWin7Tray {
                drawWin7Systray(clockFrame: clockFrame, scale: scale, theme: theme)
                drawWin7PeekStrip()
            } else if isXPClock {
                // XP Luna system tray: lighter blue gradient background; Longhorn's Slate: a darker graphite.
                let slate = RetroFrameTheme.isLonghorn
                let trayGradTop = slate ? NSColor.fromHex("#6A6D6D") : NSColor(red: 0.16, green: 0.48, blue: 0.87, alpha: 1.0)
                let trayGradBottom = slate ? NSColor.fromHex("#3A3D3D") : NSColor(red: 0.08, green: 0.33, blue: 0.73, alpha: 1.0)
                let trayPath = NSBezierPath(rect: clockFrame)
                let luna = LunaPalette.current   // Olive Green or Silver
                if let luna { luna.tray.draw(in: clockFrame, flipped: false) }
                else if let grad = NSGradient(starting: trayGradBottom, ending: trayGradTop) {
                    grad.draw(in: trayPath, angle: 90)
                }
                // Left border: subtle darker line to separate from taskbar
                (slate ? NSColor.fromHex("#1C1F1F") : luna.map { .fromRGB($0.trayEdge) } ?? NSColor(red: 0.06, green: 0.20, blue: 0.60, alpha: 1.0)).setStroke()
                var sepLine = NSBezierPath()
                sepLine.move(to: NSPoint(x: clockFrame.minX, y: clockFrame.minY + 2))
                sepLine.line(to: NSPoint(x: clockFrame.minX, y: clockFrame.maxY - 2))
                sepLine.lineWidth = 1
                sepLine.stroke()
                // Highlight line right of separator
                (slate ? NSColor.fromHex("#888B8B") : luna.map { .fromRGB($0.trayLight) } ?? NSColor(red: 0.30, green: 0.55, blue: 0.90, alpha: 1.0)).setStroke()
                sepLine = NSBezierPath()
                sepLine.move(to: NSPoint(x: clockFrame.minX + 1, y: clockFrame.minY + 2))
                sepLine.line(to: NSPoint(x: clockFrame.minX + 1, y: clockFrame.maxY - 2))
                sepLine.lineWidth = 1
                sepLine.stroke()

                let clockFontSize = max(11, theme.dock.iconSize * scale * 0.45)
                let font = NSFont.monospacedDigitSystemFont(ofSize: clockFontSize, weight: .regular)
                let shadow = NSShadow()
                shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
                shadow.shadowOffset = NSSize(width: 1, height: -1)
                shadow.shadowBlurRadius = 0
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: NSColor.white,
                    .shadow: shadow,
                ]
                if let luna { attrs = [.font: font, .foregroundColor: NSColor.fromRGB(luna.trayText)] }
                let timeSize = (clockString as NSString).size(withAttributes: attrs)
                let tx = clockFrame.maxX - timeSize.width - 10
                let ty = clockFrame.midY - timeSize.height / 2
                (clockString as NSString).draw(at: NSPoint(x: tx, y: ty), withAttributes: attrs)

                // XP notification-area "show hidden icons" chevron. On real Windows XP
                // Luna, the round "«" button straddles the notification area's left-edge
                // separator — half overlapping the tray, half in the taskbar — and is
                // vertically centred. We draw it centred ON the separator at
                // clockFrame.minX (the divider drawn above), vertically centred.
                if let arrow = NSImage(contentsOf: ThemeManager.shared.activeTheme!.iconsDirectory.appendingPathComponent("systray-arrow.png")) {
                    let aspect = arrow.size.width > 0 ? arrow.size.width / arrow.size.height : 1
                    let ah = max(14, theme.dock.iconSize * scale * 0.55)
                    let aw = ah * aspect
                    let arrowRect = NSRect(x: clockFrame.minX - aw / 2,
                                           y: clockFrame.midY - ah / 2, width: aw, height: ah)
                    if let more = TrayArt.current.flatMap(TrayArt.more) {   // luna.mst's own button, 19 × 20
                        drawTrayArt(more, in: NSRect(x: (clockFrame.minX - more.size.width / 2).rounded(), y: (clockFrame.midY - more.size.height / 2).rounded(),
                                                     width: more.size.width, height: more.size.height))
                    } else if let luna { luna.drawChevron(in: NSRect(x: clockFrame.minX - ah / 2, y: arrowRect.minY, width: ah, height: ah)) }
                    else { arrow.draw(in: arrowRect, from: .zero, operation: .sourceOver, fraction: 1.0) }
                }
            } else {
                let isSunkenClock = theme.dock.startButtonStyle == "sunken"

                if isSunkenClock {
                    // OS/2 WarpCenter: clock in sunken tray (eingedrückte Mulde)
                    let cr = clockFrame
                    NSColor(calibratedWhite: 0.753, alpha: 1).setFill()
                    NSBezierPath(rect: cr).fill()

                    let dark = NSColor(calibratedWhite: 0.502, alpha: 1)
                    let vdark = NSColor(calibratedWhite: 0.25, alpha: 1)
                    let light = NSColor.white

                    dark.setStroke()
                    var line = NSBezierPath()
                    line.move(to: NSPoint(x: cr.minX, y: cr.maxY - 0.5))
                    line.line(to: NSPoint(x: cr.maxX, y: cr.maxY - 0.5))
                    line.lineWidth = 1; line.stroke()
                    line = NSBezierPath()
                    line.move(to: NSPoint(x: cr.minX + 0.5, y: cr.minY))
                    line.line(to: NSPoint(x: cr.minX + 0.5, y: cr.maxY))
                    line.lineWidth = 1; line.stroke()

                    light.setStroke()
                    line = NSBezierPath()
                    line.move(to: NSPoint(x: cr.minX, y: cr.minY + 0.5))
                    line.line(to: NSPoint(x: cr.maxX, y: cr.minY + 0.5))
                    line.lineWidth = 1; line.stroke()
                    line = NSBezierPath()
                    line.move(to: NSPoint(x: cr.maxX - 0.5, y: cr.minY))
                    line.line(to: NSPoint(x: cr.maxX - 0.5, y: cr.maxY))
                    line.lineWidth = 1; line.stroke()

                    vdark.setStroke()
                    line = NSBezierPath()
                    line.move(to: NSPoint(x: cr.minX + 1, y: cr.maxY - 1.5))
                    line.line(to: NSPoint(x: cr.maxX - 1, y: cr.maxY - 1.5))
                    line.lineWidth = 1; line.stroke()
                    line = NSBezierPath()
                    line.move(to: NSPoint(x: cr.minX + 1.5, y: cr.minY + 1))
                    line.line(to: NSPoint(x: cr.minX + 1.5, y: cr.maxY - 1))
                    line.lineWidth = 1; line.stroke()
                } else {
                    // Classic Win98 style: gray sunken bevel
                    let bw: CGFloat = win9xUnit != nil ? 1 : theme.dock.bevelWidth > 0 ? theme.dock.bevelWidth : 2

                    // The theme's own face colour, not a fixed grey: Windows Me's taskbar is
                    // #D6CFC6, so a hardcoded #BFBFBF made the systray read as a foreign panel
                    // dropped into the bar.
                    (Win98Scheme.activeFaceColor() ?? theme.parsedBackgroundColor.withAlphaComponent(1))
                        .setFill()
                    NSBezierPath(rect: clockFrame).fill()

                    NSColor(white: 0.5, alpha: 1).setStroke()
                    var bevelLine = NSBezierPath()
                    bevelLine.move(to: NSPoint(x: clockFrame.minX, y: clockFrame.maxY - bw / 2))
                    bevelLine.line(to: NSPoint(x: clockFrame.maxX, y: clockFrame.maxY - bw / 2))
                    bevelLine.lineWidth = bw
                    bevelLine.stroke()
                    bevelLine = NSBezierPath()
                    bevelLine.move(to: NSPoint(x: clockFrame.minX + bw / 2, y: clockFrame.minY))
                    bevelLine.line(to: NSPoint(x: clockFrame.minX + bw / 2, y: clockFrame.maxY))
                    bevelLine.lineWidth = bw
                    bevelLine.stroke()

                    NSColor.white.setStroke()
                    bevelLine = NSBezierPath()
                    bevelLine.move(to: NSPoint(x: clockFrame.minX, y: clockFrame.minY + bw / 2))
                    bevelLine.line(to: NSPoint(x: clockFrame.maxX, y: clockFrame.minY + bw / 2))
                    bevelLine.lineWidth = bw
                    bevelLine.stroke()
                    bevelLine = NSBezierPath()
                    bevelLine.move(to: NSPoint(x: clockFrame.maxX - bw / 2, y: clockFrame.minY))
                    bevelLine.line(to: NSPoint(x: clockFrame.maxX - bw / 2, y: clockFrame.maxY))
                    bevelLine.lineWidth = bw
                    bevelLine.stroke()
                }

                if let u = win9xUnit {
                    // The clock's baseline is one row lower than the labels' (Bevel95, "Text").
                    let bs = window?.backingScaleFactor ?? 2, px = Win9xText.pixel(u, scale: bs)
                    let tw = CGFloat(Win9xText.width(clockString)) * px
                    Win9xText.draw(clockString, x: clockFrame.maxX - tw - 8, baselineY: clockFrame.midY - 5 * u,
                                   pixel: px, scale: bs)
                } else {
                let clockFontSize = theme.dock.clockFontSize ?? max(11, theme.dock.iconSize * scale * 0.45)
                let font = NSFont.monospacedDigitSystemFont(ofSize: clockFontSize, weight: .regular)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
                let timeSize = (clockString as NSString).size(withAttributes: attrs)
                let tx = clockFrame.maxX - timeSize.width - 8
                let ty = clockFrame.midY - timeSize.height / 2
                (clockString as NSString).draw(at: NSPoint(x: tx, y: ty), withAttributes: attrs)
                }
            }
        }

        // Disk free space tray (OS/2 WarpCenter style)
        // Renders as: [label]  [VALUE]  [unit] with VALUE on navy-blue highlight
        if hasDiskFree && !diskFreeFrame.isEmpty {
            let dr = diskFreeFrame

            // Sunken tray background + 3D borders
            NSColor(calibratedWhite: 0.788, alpha: 1).setFill()  // #C9C9C9
            NSBezierPath(rect: dr).fill()

            let dark = NSColor(calibratedWhite: 0.502, alpha: 1)
            let vdark = NSColor(calibratedWhite: 0.25, alpha: 1)
            let light = NSColor.white

            dark.setStroke()
            var line = NSBezierPath()
            line.move(to: NSPoint(x: dr.minX, y: dr.maxY - 0.5))
            line.line(to: NSPoint(x: dr.maxX, y: dr.maxY - 0.5))
            line.lineWidth = 1; line.stroke()
            line = NSBezierPath()
            line.move(to: NSPoint(x: dr.minX + 0.5, y: dr.minY))
            line.line(to: NSPoint(x: dr.minX + 0.5, y: dr.maxY))
            line.lineWidth = 1; line.stroke()

            light.setStroke()
            line = NSBezierPath()
            line.move(to: NSPoint(x: dr.minX, y: dr.minY + 0.5))
            line.line(to: NSPoint(x: dr.maxX, y: dr.minY + 0.5))
            line.lineWidth = 1; line.stroke()
            line = NSBezierPath()
            line.move(to: NSPoint(x: dr.maxX - 0.5, y: dr.minY))
            line.line(to: NSPoint(x: dr.maxX - 0.5, y: dr.maxY))
            line.lineWidth = 1; line.stroke()

            vdark.setStroke()
            line = NSBezierPath()
            line.move(to: NSPoint(x: dr.minX + 1, y: dr.maxY - 1.5))
            line.line(to: NSPoint(x: dr.maxX - 1, y: dr.maxY - 1.5))
            line.lineWidth = 1; line.stroke()
            line = NSBezierPath()
            line.move(to: NSPoint(x: dr.minX + 1.5, y: dr.minY + 1))
            line.line(to: NSPoint(x: dr.minX + 1.5, y: dr.maxY - 1))
            line.lineWidth = 1; line.stroke()

            // Draw 3-segment disk free display: label | highlighted value | unit
            let fontSize = theme.dock.clockFontSize ?? max(11, theme.dock.iconSize * scale * 0.45)
            let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
            let boldFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
            let blackAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            let whiteAttrs: [NSAttributedString.Key: Any] = [.font: boldFont, .foregroundColor: NSColor.white]

            let labelSize = (diskFreeLabel as NSString).size(withAttributes: blackAttrs)
            let valueSize = (diskFreeValue as NSString).size(withAttributes: whiteAttrs)
            let unitSize = (diskFreeUnit as NSString).size(withAttributes: blackAttrs)

            let textY = dr.midY - labelSize.height / 2
            var curX = dr.minX + 8

            // Label (e.g. "(APFS)")
            (diskFreeLabel as NSString).draw(at: NSPoint(x: curX, y: textY), withAttributes: blackAttrs)
            curX += labelSize.width + 6

            // Navy-blue highlighted value box (e.g. "150")
            let valueBoxRect = NSRect(x: curX - 4, y: dr.midY - valueSize.height / 2 - 1,
                                      width: valueSize.width + 8, height: valueSize.height + 2)
            NSColor(red: 0, green: 0, blue: 0.502, alpha: 1).setFill()  // #000080 navy blue
            NSBezierPath(rect: valueBoxRect).fill()
            (diskFreeValue as NSString).draw(at: NSPoint(x: curX, y: dr.midY - valueSize.height / 2),
                                              withAttributes: whiteAttrs)
            curX += valueSize.width + 8 + 6

            // Unit (e.g. "GB Free")
            (diskFreeUnit as NSString).draw(at: NSPoint(x: curX, y: textY), withAttributes: blackAttrs)
        }

        let trayArt = TrayArt.current   // 64a W08a: Windows' own pictures for 95 to 2000
        if !clockFrame.isEmpty, RetroFrameTheme.key() != "win7" {
            let status = MenuHardwareStatus.current
            if !trayNetworkFrame.isEmpty {
                if let trayArt, let art = TrayArt.network(trayArt, status) {
                    drawTrayArt(art, in: trayNetworkFrame)
                } else {
                    let image = theme.isXPStartMenu && status.usesWiFi
                        ? status.wirelessTrayImage : (startMenuIcon("network.png") ?? startMenuIcon("lh_network.png"))
                    if let image {
                        image.draw(in: trayNetworkFrame, from: .zero, operation: .sourceOver, fraction: 1)
                    } else {
                        drawTrayPixels(StripArt.network, in: trayNetworkFrame)
                    }
                    if status.route == nil { Self.drawMutedMarker(in: trayNetworkFrame) }
                }
            }
            if !trayBatteryFrame.isEmpty, let fraction = status.battery {
                if let trayArt, let art = TrayArt.battery(trayArt, fraction: fraction, charging: status.charging) {
                    drawTrayArt(art, in: trayBatteryFrame)
                } else {
                    drawTrayPixels(StripArt.battery(fraction: fraction, charging: status.charging), in: trayBatteryFrame)
                }
            }
        }

        // Tray speaker, for the Windows themes that are not Win7 (which draws its own pair).
        if !traySpeakerFrame.isEmpty {
            if let trayArt, let art = TrayArt.speaker(trayArt, level: SystemVolume.level, muted: SystemVolume.isMuted) {
                drawTrayArt(art, in: traySpeakerFrame)   // the mute picture carries its own red sign
            } else if let img = startMenuIcon("volume.png") {
                // Nearest-neighbour only where the theme asks for it. The speaker used to be
                // hardcoded to it, so on XP a 32px icon scaled to ~21pt lost whole rows of
                // pixels and looked ragged beside the smoothly drawn messenger badge.
                let pixelated = ThemeManager.shared.activeTheme?.config.isPixelated ?? true
                // Always at full strength. Muting used to draw this same artwork at 40%, which
                // is fine for a colourful icon and useless for this one: the speaker is mid-grey
                // and so is the taskbar under it, so "muted" read as "the icon is broken".
                img.draw(in: traySpeakerFrame, from: .zero, operation: .sourceOver,
                         fraction: 1.0,
                         respectFlipped: true,
                         hints: pixelated ? [.interpolation: NSImageInterpolation.none]
                                          : [.interpolation: NSImageInterpolation.high])
                if SystemVolume.isMuted { Self.drawMutedMarker(in: traySpeakerFrame) }
            } else if let img = NSImage(systemSymbolName:
                        SystemVolume.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        accessibilityDescription: "Volume") {
                let cfg = NSImage.SymbolConfiguration(pointSize: traySpeakerFrame.height * 0.85,
                                                      weight: .regular)
                img.withSymbolConfiguration(cfg)?.draw(in: traySpeakerFrame, from: .zero,
                                                       operation: .sourceOver, fraction: 1)
            }
        }

        // The messenger in the tray, for Windows 95/98/Me and XP. Windows 7 draws its own
        // network and volume glyphs in drawWin7Systray, so it gets none.
        if !trayIconFrame.isEmpty, RetroFrameTheme.key() != "win7",
           let img = trayMessengerIcon() {
            img.size = trayIconFrame.size
            img.draw(in: trayIconFrame, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        if !trayDiskFrame.isEmpty { drawTrayPixels(StripArt.ideDisk(lit: P120.shared.disk.lit), in: trayDiskFrame) }
        if trayDiskFocused, !trayDiskFrame.isEmpty { drawFocusDots(in: trayDiskFrame.insetBy(dx: -4, dy: -4), unit: 1) }

    }

    // MARK: - Control Strip Drawing

    /// Draws the Mac OS 9 Control Strip: a narrow platinum-gray horizontal bar
    /// Load left.png and right.png end cap images from the active theme bundle.
    private func loadControlStripCaps() {
        guard controlStripLeftCap == nil || controlStripRightCap == nil,
              let theme = ThemeManager.shared.activeTheme else { return }
        let iconsDir = theme.iconsDirectory
        let leftURL = iconsDir.appendingPathComponent("controlstrip-left.png")
        let rightURL = iconsDir.appendingPathComponent("controlstrip-right.png")
        controlStripLeftCap = NSImage(contentsOf: leftURL)
        controlStripRightCap = NSImage(contentsOf: rightURL)
    }

    /// Scale factor for left Control Strip PNG cap (bar height / PNG height).
    private var controlStripLeftCapScale: CGFloat {
        let origH: CGFloat = controlStripLeftCap?.size.height ?? 52
        return dockBarRect.height / origH
    }

    /// Scale factor for right Control Strip PNG cap (bar height / PNG height).
    private var controlStripRightCapScale: CGFloat {
        let origH: CGFloat = controlStripRightCap?.size.height ?? 52
        return dockBarRect.height / origH
    }

    /// Kept for border proportion calculations (based on left cap which defines the border style).
    var controlStripCapScale: CGFloat { controlStripLeftCapScale }

    /// Scaled width for the left end cap PNG.
    var controlStripLeftCapWidth: CGFloat {
        let origW: CGFloat = controlStripLeftCap?.size.width ?? 32
        return origW * controlStripLeftCapScale
    }

    /// Scaled width for the right end cap PNG (scaled proportionally to its own height).
    var controlStripRightCapWidth: CGFloat {
        let origW: CGFloat = controlStripRightCap?.size.width ?? 34
        return origW * controlStripRightCapScale
    }

    /// Control Strip docked to the right screen edge → mirror the chrome so the grip handle sits
    /// on the inner (left) side pointing toward the screen centre, like the historical strip.
    var controlStripRight: Bool { isControlStrip && AppSettings.shared.controlStripSide == "right" }
    /// Width of the cap at the PHYSICAL left end — this is the collapse/grip handle you click:
    /// the grip when right-docked, the collapse tab when left-docked.
    var controlStripLeadingCapWidth: CGFloat { controlStripRight ? controlStripRightCapWidth : controlStripLeftCapWidth }
    /// Full expanded strip width (ignores the collapsed state) — used to anchor the strip's inner
    /// edge so collapsing retracts the modules while the handle stays put.
    var controlStripFullWidth: CGFloat {
        loadControlStripCaps()
        let scale = CGFloat(AppSettings.shared.dockIconScale)
        let iconSize = (ThemeManager.shared.activeTheme?.config.dock.iconSize ?? 28) * scale
        let grooveWidth: CGFloat = 2, arrowWidth: CGFloat = 14, scrollCellW: CGFloat = 12
        let totalCount = CGFloat(AppManager.shared.apps.count) + CGFloat(runningAppsNotInDock().count)
        let modulesWidth = totalCount * (iconSize + arrowWidth) + max(0, totalCount - 1) * grooveWidth
        return controlStripLeftCapWidth + scrollCellW + grooveWidth + modulesWidth + grooveWidth + scrollCellW + controlStripRightCapWidth
    }


    /// Mac OS 9 Control Strip — uses PNG end caps, ▶ arrows per module, grooves.
    private func drawControlStrip(ctx: CGContext, theme: DockThemeConfig, barRect: NSRect, bgAlpha: CGFloat) {
        loadControlStripCaps()
        let r = barRect
        let leftCapW = controlStripLeftCapWidth
        let rightCapW = controlStripRightCapWidth
        let arrowWidth: CGFloat = 14   // ▶ arrow space per module
        let grooveWidth: CGFloat = 2

        // -- Colors (measured from PNG pixel values)
        let platinum = NSColor(calibratedWhite: 0.733, alpha: bgAlpha)       // #BBBBBB — main content fill
        let grooveDark = NSColor(calibratedWhite: 0.55, alpha: bgAlpha)
        let grooveLight = NSColor(calibratedWhite: 0.92, alpha: bgAlpha)
        let arrowColor = NSColor(calibratedWhite: 0.20, alpha: bgAlpha)
        let borderColor = NSColor(calibratedWhite: 0.149, alpha: bgAlpha)    // #262626 — dark border
        let bevelLight = NSColor(calibratedWhite: 1.0, alpha: bgAlpha)       // #FFFFFF — top highlight
        let bevelShadow = NSColor(calibratedWhite: 0.502, alpha: bgAlpha)    // #808080 — bottom shadow

        // Proportional border sizes (PNG is 52px tall: 2+4+content+4+2)
        let scale = controlStripCapScale  // barRect.height / originalPNGHeight
        let darkBorderH  = round(2 * scale)   // 2px dark edge
        let highlightH   = round(4 * scale)   // 4px white bevel (top)
        let shadowH       = round(4 * scale)   // 4px gray shadow (bottom)

        // Side-aware caps: right-docked mirrors the chrome so the grip handle is on the inner
        // (physical-left) side pointing toward the screen centre, and the collapse tab (the plain
        // end cap) sits at the anchored screen edge — physical-right when right-docked. You click
        // the collapse tab at that edge to collapse, and the strip retracts toward it (like the
        // left-docked strip mirrored).
        let right = controlStripRight
        let leadingCapW  = right ? rightCapW : leftCapW
        let trailingCapW = right ? leftCapW : rightCapW
        func drawCap(_ img: NSImage?, at rect: NSRect, flip: Bool) {
            guard let img = img else { return }
            ctx.saveGState()
            ctx.interpolationQuality = .none  // nearest-neighbor for pixel art
            if flip { ctx.translateBy(x: rect.minX + rect.maxX, y: 0); ctx.scaleBy(x: -1, y: 1) }
            img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: bgAlpha)
            ctx.restoreGState()
        }
        // Collapse tab (controlStripLeftCap graphic) at the anchored screen edge.
        let tabRect = right
            ? NSRect(x: r.maxX - leftCapW, y: r.minY, width: leftCapW, height: r.height)
            : NSRect(x: r.minX, y: r.minY, width: leftCapW, height: r.height)

        // Collapsed → only the collapse tab shows, tucked at the anchored edge.
        if controlStripCollapsed {
            drawCap(controlStripLeftCap, at: tabRect, flip: right)
            return
        }

        // 1. Leading cap (physical left) — grip (points inward) when right-docked, collapse tab when left.
        drawCap(right ? controlStripRightCap : controlStripLeftCap,
                at: NSRect(x: r.minX, y: r.minY, width: leadingCapW, height: r.height), flip: right)

        // 2. Middle section background — matches PNG border structure exactly
        let midX = r.minX + leadingCapW
        let midW = r.width - leadingCapW - trailingCapW
        if midW > 0 {
            // a) Dark border — top 2px
            borderColor.setFill()
            NSBezierPath(rect: NSRect(x: midX, y: r.maxY - darkBorderH,
                                      width: midW, height: darkBorderH)).fill()
            // b) White highlight bevel — 4px below top border
            bevelLight.setFill()
            NSBezierPath(rect: NSRect(x: midX, y: r.maxY - darkBorderH - highlightH,
                                      width: midW, height: highlightH)).fill()

            // c) Platinum content fill
            let contentY = r.minY + darkBorderH + shadowH
            let contentH = r.height - darkBorderH * 2 - highlightH - shadowH
            platinum.setFill()
            NSBezierPath(rect: NSRect(x: midX, y: contentY,
                                      width: midW, height: contentH)).fill()

            // d) Gray shadow — 4px above bottom border
            bevelShadow.setFill()
            NSBezierPath(rect: NSRect(x: midX, y: r.minY + darkBorderH,
                                      width: midW, height: shadowH)).fill()
            // e) Dark border — bottom 2px
            borderColor.setFill()
            NSBezierPath(rect: NSRect(x: midX, y: r.minY,
                                      width: midW, height: darkBorderH)).fill()
        }

        // 2b. Scroll-arrow chevrons ◀ ▶ + grooves at the strip ends (authentic Control Strip)
        let scrollCellW: CGFloat = 12
        let gTop = r.minY + darkBorderH + shadowH
        let gBot = r.maxY - darkBorderH - highlightH
        func chevron(cx: CGFloat, left: Bool) {
            let triH: CGFloat = 8, triW: CGFloat = 5, cy = r.midY
            let p = NSBezierPath()
            if left {
                p.move(to: NSPoint(x: cx + triW / 2, y: cy - triH / 2))
                p.line(to: NSPoint(x: cx - triW / 2, y: cy))
                p.line(to: NSPoint(x: cx + triW / 2, y: cy + triH / 2))
            } else {
                p.move(to: NSPoint(x: cx - triW / 2, y: cy - triH / 2))
                p.line(to: NSPoint(x: cx + triW / 2, y: cy))
                p.line(to: NSPoint(x: cx - triW / 2, y: cy + triH / 2))
            }
            p.close(); arrowColor.setFill(); p.fill()
        }
        if midW > 0 {
            chevron(cx: r.minX + leadingCapW + scrollCellW / 2, left: true)
            drawGroove(at: r.minX + leadingCapW + scrollCellW, top: gTop, bottom: gBot,
                       dark: grooveDark, light: grooveLight)
            chevron(cx: r.maxX - trailingCapW - scrollCellW / 2, left: false)
            drawGroove(at: r.maxX - trailingCapW - scrollCellW - grooveWidth, top: gTop, bottom: gBot,
                       dark: grooveDark, light: grooveLight)
        }

        // 3. Trailing cap (physical right) = plain end cap at the anchored screen edge.
        drawCap(right ? controlStripLeftCap : controlStripRightCap,
                at: NSRect(x: r.maxX - trailingCapW, y: r.minY, width: trailingCapW, height: r.height), flip: right)

        // 4. Arrows ▶ and grooves between icon modules
        for (i, item) in itemViews.enumerated() {
            let iconRight = item.frame.maxX
            // ▶ arrow — larger, matching original proportions
            let arrowX = iconRight + 3
            let arrowCY = item.frame.midY
            let triH: CGFloat = 8
            let triW: CGFloat = 6
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: arrowX, y: arrowCY - triH / 2))
            tri.line(to: NSPoint(x: arrowX + triW, y: arrowCY))
            tri.line(to: NSPoint(x: arrowX, y: arrowCY + triH / 2))
            tri.close()
            arrowColor.setFill()
            tri.fill()

            // Groove between modules (not after the last one)
            if i < itemViews.count - 1 {
                let gx = iconRight + arrowWidth
                let grooveTop = r.minY + darkBorderH + shadowH
                let grooveBot = r.maxY - darkBorderH - highlightH
                drawGroove(at: gx, top: grooveTop, bottom: grooveBot,
                           dark: grooveDark, light: grooveLight)
            }
        }
    }

    /// Callback for Control Strip collapse/expand animation (set by DockController).
    var onControlStripToggle: ((_ collapsed: Bool) -> Void)?

    /// Handle click on Control Strip left cap (collapse/expand toggle).
    func handleControlStripCollapseClick(at localPoint: NSPoint) -> Bool {
        guard isControlStrip else { return false }
        // Either end cap toggles collapse — the grip on the inner side OR the tab at the screen
        // edge — so a click on either end works whichever way the strip is mirrored/docked.
        let leadingW  = controlStripLeadingCapWidth
        let trailingW = controlStripRight ? controlStripLeftCapWidth : controlStripRightCapWidth
        let leadingRect  = NSRect(x: 0, y: 0, width: leadingW, height: bounds.height)
        let trailingRect = NSRect(x: bounds.width - trailingW, y: 0, width: trailingW, height: bounds.height)
        let hit = leadingRect.contains(localPoint) || trailingRect.contains(localPoint)
        if hit {
            controlStripCollapsed.toggle()
            onControlStripToggle?(controlStripCollapsed)
            return true
        }
        return false
    }

    /// Helper: draw a 2px groove (dark + light line) at the given x position.
    private func drawGroove(at x: CGFloat, top: CGFloat, bottom: CGFloat,
                            dark: NSColor, light: NSColor) {
        dark.setStroke()
        var line = NSBezierPath()
        line.move(to: NSPoint(x: x, y: top))
        line.line(to: NSPoint(x: x, y: bottom))
        line.lineWidth = 1
        line.stroke()
        light.setStroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: x + 1, y: top))
        line.line(to: NSPoint(x: x + 1, y: bottom))
        line.lineWidth = 1
        line.stroke()
    }

    // MARK: - Hit testing (pass through clicks outside items)

    /// On the Start button as drawn: Vista's orb is round and stands over the bar.
    private func onStart(_ p: NSPoint) -> Bool {
        guard hasStartButton, startButtonFrame.contains(p) else { return false }
        return vistaUnit == nil || VistaTaskbar.onOrb(p, startButtonFrame)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if vistaUnit != nil, !listens(at: local) { return nil }
        // Control Strip: left cap is clickable (collapse/expand)
        if isControlStrip {
            let leftCapW = controlStripLeftCapWidth
            let capRect = NSRect(x: 0, y: 0, width: leftCapW, height: bounds.height)
            if capRect.contains(local) { return self }
            // When collapsed, the entire strip IS the left cap
            if controlStripCollapsed { return nil }
        }
        if onStart(local) {
            return self
        }
        // ICQ tray icon
        if !trayIconFrame.isEmpty && trayIconFrame.insetBy(dx: -4, dy: -4).contains(local) {
            return self
        }
        // Clock / systray strip (right edge): clicks here open the clock widget — must reach
        // DockView, not the app-button subviews that can overlap into this area.
        if !clockFrame.isEmpty {
            let strip = NSRect(x: clockFrame.minX, y: 0,
                               width: max(clockFrame.width, bounds.maxX - clockFrame.minX),
                               height: bounds.height)
            if strip.contains(local) { return self }
        }
        // Check items using their visual (rendered) bounds, not the original frame.
        // When magnification is active, icons are repositioned via layer transforms.
        for item in itemViews {
            guard let layer = item.layer else {
                if item.frame.contains(local) { return item }
                continue
            }
            // presentationLayer reflects the on-screen position (including animations)
            let effectiveLayer = layer.presentation() ?? layer
            let renderFrame = effectiveLayer.frame
            if renderFrame.contains(local) {
                return item
            }
        }
        // Win98/XP taskbar buttons (not in itemViews, no magnification → plain frame test).
        for btn in taskButtonViews + [overflowButton].compactMap({ $0 }) where btn.frame.contains(local) {
            return btn
        }
        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if !trayDiskFrame.isEmpty, trayDiskFrame.insetBy(dx: -3, dy: -4).contains(local) { showDiskMenu(); return }
        // If the right-click is on a dock item, let the item's own menu handle it.
        // Use the VISUAL (magnified/presentation) frame so a right-click on an
        // enlarged icon still hits it, matching hitTest(_:).
        let onItem = itemViews.contains { item in
            let f = (item.layer?.presentation() ?? item.layer)?.frame ?? item.frame
            return f.contains(local)
        }
        if onItem {
            super.rightMouseDown(with: event)
            return
        }
        onDockContextMenu?(local)
    }

    /// VoiceOver: the parts the taskbar paints itself, next to the item views it hosts.
    /// Held until the next question: the accessibility server keeps no reference of its own.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        var parts: [AccessibleHotspot] = []
        if hasStartButton, !startButtonFrame.isEmpty {
            let name = ThemeManager.shared.activeTheme?.config.dock.startButtonLabel ?? "Start"
            parts.append(AccessibleHotspot.make(in: self, label: name.capitalized, rect: startButtonFrame) { [weak self] in self?.toggleStartMenu() })
        }
        if !clockFrame.isEmpty {
            parts.append(AccessibleHotspot.make(in: self, label: "Clock, \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short))",
                                           rect: clockButtonFrame) { ClockWidgetController.shared.toggle() })
        }
        if !clockFrame.isEmpty, !trayNetworkFrame.isEmpty {
            parts.append(AccessibleHotspot.make(in: self, label: MenuHardwareStatus.current.networkLabel, rect: trayNetworkFrame) { [weak self] in
                self?.openSettingsPane("com.apple.Network-Settings.extension")
            })
        }
        if !clockFrame.isEmpty, !trayBatteryFrame.isEmpty {
            parts.append(AccessibleHotspot.make(in: self, label: MenuHardwareStatus.current.batteryLabel, rect: trayBatteryFrame) { [weak self] in
                self?.openSettingsPane("com.apple.Battery-Settings.extension")
            })
        }
        if !traySpeakerFrame.isEmpty {
            parts.append(AccessibleHotspot.make(in: self, label: "Volume", rect: traySpeakerFrame) { [weak self] in
                guard let self else { return }
                VolumePopup.shared.onChange = { [weak self] in self?.needsDisplay = true }
                VolumePopup.shared.toggle(anchor: self.window?.convertToScreen(self.convert(self.traySpeakerFrame, to: nil)) ?? self.traySpeakerFrame)
            })
        }
        if !trayDiskFrame.isEmpty {
            parts.append(AccessibleHotspot.make(in: self, label: "IDE Hard Disk, 1.08 GB", rect: trayDiskFrame) { [weak self] in self?.showDiskMenu() })
        }
        if RetroFrameTheme.key() != "win7", !trayIconFrame.isEmpty {
            parts.append(AccessibleHotspot.make(in: self, label: "Messages", rect: trayIconFrame) { AppLauncher.launchOrActivate(bundleID: "com.apple.MobileSMS") })
        }
        if RetroFrameTheme.key() == "win7" {
            if !win7NetFrame.isEmpty { parts.append(AccessibleHotspot.make(in: self, label: MenuHardwareStatus.current.networkLabel, rect: win7NetFrame) { [weak self] in self?.openSettingsPane("com.apple.Network-Settings.extension") }) }
            if !win7VolFrame.isEmpty { parts.append(AccessibleHotspot.make(in: self, label: "Volume", rect: win7VolFrame) { [weak self] in self?.openSettingsPane("com.apple.Sound-Settings.extension") }) }
        }
        for t in aquaTray {
            parts.append(AccessibleHotspot.make(in: self, label: aquaTrayLabel(t.role), rect: t.frame) { [weak self] in self?.openAquaTray(t.role) })
        }
        axParts = parts
        return (super.accessibilityChildren() ?? []) + parts
    }

    func toggleStartMenu() {
        if let panel = startMenuPanel, panel.isVisible {
            panel.dismiss()
            startButtonPressed = false
            needsDisplay = true
        } else {
            startButtonPressed = true
            needsDisplay = true
            showStartMenu()
            startButtonPressed = false
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if !trayDiskFrame.isEmpty, trayDiskFrame.insetBy(dx: -3, dy: -4).contains(local) {
            if event.modifierFlags.contains(.control) { showDiskMenu() }
            else if event.clickCount >= 2 { P120Windows.openSettings() }
            else {
                trayDiskFocused = true; window?.makeFirstResponder(self)
                // Another window taking the keyboard takes the focus frame with it.
                if diskKeyObserver == nil, let window {
                    diskKeyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                        self?.trayDiskFocused = false
                    }
                }
            }
            return
        }
        trayDiskFocused = false

        if !peekFrame.isEmpty, peekFrame.contains(local) {
            AeroPeek.shared.click()
            return
        }

        // Control Strip: left cap click → collapse/expand
        if handleControlStripCollapseClick(at: local) { return }
        if handleAmiDockBarClick(at: local) { return }

        if let role = aquaTrayRole(at: local) { openAquaTray(role); return }

        if !clockFrame.isEmpty, trayNetworkFrame.contains(local) {
            openSettingsPane("com.apple.Network-Settings.extension")
            return
        }
        if !clockFrame.isEmpty, trayBatteryFrame.contains(local) {
            openSettingsPane("com.apple.Battery-Settings.extension")
            return
        }

        // Tray speaker. Single click opens the little slider, double click opens the mixer —
        // which is what Windows did, and not the "click to mute" people remember.
        if !traySpeakerFrame.isEmpty, traySpeakerFrame.insetBy(dx: -4, dy: -4).contains(local) {
            if event.clickCount >= 2 {
                VolumePopup.shared.close()
                openSettingsPane("com.apple.Sound-Settings.extension")
            } else {
                // The tray speaker draws from the live mute state, so it has to be told when
                // the popup changes it.
                VolumePopup.shared.onChange = { [weak self] in self?.needsDisplay = true }
                VolumePopup.shared.toggle(
                    anchor: window?.convertToScreen(convert(traySpeakerFrame, to: nil)) ?? traySpeakerFrame)
            }
            return
        }

        // ICQ tray icon → open iMessages (Win98/XP only; Win7 uses the network/volume glyphs below).
        if RetroFrameTheme.key() != "win7",
           !trayIconFrame.isEmpty && trayIconFrame.insetBy(dx: -4, dy: -4).contains(local) {
            AppLauncher.launchOrActivate(bundleID: "com.apple.MobileSMS")
            return
        }

        // Win7 systray glyphs: WLAN → Network settings, speaker → Sound settings.
        if RetroFrameTheme.key() == "win7" {
            if !win7NetFrame.isEmpty && win7NetFrame.insetBy(dx: -4, dy: -4).contains(local) {
                openSettingsPane("com.apple.Network-Settings.extension"); return
            }
            if !win7VolFrame.isEmpty && win7VolFrame.insetBy(dx: -4, dy: -4).contains(local) {
                openSettingsPane("com.apple.Sound-Settings.extension"); return
            }
        }

        let clockHit = ["win98", "winxp", "win7", "xpaqua", "xpbeos"].contains(RetroFrameTheme.key())
            ? clockButtonFrame
            : NSRect(x: clockFrame.minX, y: 0, width: bounds.maxX - clockFrame.minX, height: bounds.height)
        if !clockFrame.isEmpty, clockHit.contains(local) {
            ClockWidgetController.shared.toggle()
            return
        }

        if onStart(local) {
            toggleStartMenu()   // shown, or dismissed when it is
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: - Drag & Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    /// What a drag brings to the Windows taskbar.
    private enum TaskbarDrag { case program(String), files([URL]) }
    private enum TaskbarDrop { case pin(slot: Int), open(DockItemView), nothing }

    /// Quick Launch is a place of its own on the bar; everything right of it is windows.
    private var hasQuickLaunchZone: Bool {
        isWindowsTaskbar && !isVertical && !isControlStrip && ThemeManager.shared.activeTheme?.config.isSuperbar != true
    }

    private func taskbarDrag(_ sender: NSDraggingInfo) -> TaskbarDrag? {
        let board = sender.draggingPasteboard
        if let id = draggedDockItem(sender) ?? board.string(forType: .retromacProgram) { return .program(id) }
        guard let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              let first = urls.first else { return nil }
        if first.pathExtension.lowercased() == "app" { return Bundle(url: first)?.bundleIdentifier.map { .program($0) } }
        return .files(urls)
    }

    private func quickLaunchViews(without id: String?) -> [DockItemView] {
        let pins = Set(AppManager.shared.apps.map(\.bundleID))
        return itemViews.filter { pins.contains($0.bundleID) && $0.bundleID != id }
    }

    /// Where letting go at `p` leads. A program goes between the pins, nowhere else on the bar. A
    /// file belongs to the program it is held over, and is kept itself only in the free place
    /// behind them: the icons are 16 pixels wide here, and beside one is too easily hit.
    private func taskbarDrop(_ drag: TaskbarDrag, at p: NSPoint) -> TaskbarDrop {
        guard quickLaunchFrame.contains(p) else { return .nothing }
        switch drag {
        case .program(let id):
            return .pin(slot: Self.slot(forDrop: p.x, centres: quickLaunchViews(without: id).map(\.frame.midX), descending: false))
        case .files(let urls):
            let half = win9xUnit.map { 23 * $0 / 2 } ?? (itemViews.first?.frame.width ?? 0) / 2 + 2
            guard let view = itemViews.first(where: { abs($0.frame.midX - p.x) <= half }) else {
                return .pin(slot: quickLaunchViews(without: nil).count)
            }
            guard !view.bundleID.hasPrefix("__"),
                  let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: view.bundleID),
                  urls.allSatisfy({ Self.app(app, opens: $0) }) else { return .nothing }
            return .open(view)
        }
    }

    private func showTaskbarDrag(_ drag: TaskbarDrag, at p: NSPoint) -> TaskbarDrop {
        var pinned: String?
        if case .program(let id) = drag, AppManager.shared.apps.contains(where: { $0.bundleID == id }) { pinned = id }
        if ThemeManager.shared.activeTheme?.config.showQuickLaunch == true, !SidebarController.shared.holdsQuickLaunch {
            quickLaunchLit = true
            if pinned == nil, !quickLaunchRoom { quickLaunchRoom = true; rebuildItems() }
        }
        let drop = taskbarDrop(drag, at: p)
        dropMarker = nil
        showDropTarget(nil)
        switch drop {
        case .pin(let slot):
            var moving: String?
            if case .program(let id) = drag { moving = id }
            dropMarker = marker(forSlot: slot, in: quickLaunchViews(without: moving)) ?? quickLaunchFrame.minX + 3
        case .open(let view): showDropTarget(view)
        case .nothing: break
        }
        needsDisplay = true
        return drop
    }

    private func endTaskbarDrag() {
        dropMarker = nil
        showDropTarget(nil)
        quickLaunchLit = false
        if quickLaunchRoom { quickLaunchRoom = false; rebuildItems() }
        needsDisplay = true
    }

    private func finishTaskbarDrag(_ drag: TaskbarDrag, at p: NSPoint) -> Bool {
        let drop = taskbarDrop(drag, at: p)
        endTaskbarDrag()
        switch (drop, drag) {
        case (.pin(let slot), .program(let id)):
            AppManager.shared.addApp(bundleID: id, atSlot: slot) { _ in true }
        case (.pin(let slot), .files(let urls)):
            AppManager.shared.addFolder(path: urls[0].path, atSlot: slot) { _ in true }
        case (.open(let view), .files(let urls)):
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: view.bundleID) else { return false }
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        default: return false
        }
        return true
    }

    /// A program's shortcut on RetroMac's desktop, which moves under the pointer without a drag
    /// session of its own: over the taskbar it is offered to Quick Launch. True while it is there.
    func offerProgram(_ id: String, at screen: NSPoint) -> Bool {
        guard hasQuickLaunchZone, let window else { return false }
        let p = convert(window.convertPoint(fromScreen: screen), from: nil)
        guard dockBarRect.contains(p) else { if quickLaunchLit { endTaskbarDrag() }; return false }
        _ = showTaskbarDrag(.program(id), at: p)
        return true
    }
    /// It was let go there. True when it was over the taskbar, pinned or not: the icon goes back.
    func dropProgram(_ id: String, at screen: NSPoint) -> Bool {
        guard offerProgram(id, at: screen), let window else { return false }
        _ = finishTaskbarDrag(.program(id), at: convert(window.convertPoint(fromScreen: screen), from: nil))
        return true
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasQuickLaunchZone {
            guard let drag = taskbarDrag(sender) else { return [] }
            if case .nothing = showTaskbarDrag(drag, at: convert(sender.draggingLocation, from: nil)) { return [] }
            return draggedDockItem(sender) != nil ? .move : .copy
        }
        let internalDrag = draggedDockItem(sender) != nil
        guard internalDrag || hasAppURL(sender) else { return [] }
        let loc = convert(sender.draggingLocation, from: nil)
        if !internalDrag, let place = placeDrop(sender, at: loc) {
            dropMarker = nil
            needsDisplay = true
            showDropTarget(place.view)
            springing = nil
            return place.folder.map { Self.copies(place.urls, into: $0) ? .copy : .move } ?? .delete
        }
        if !internalDrag, let drop = fileDrop(sender, at: loc) {
            // Held over an app: no gap, the app is the target, or nothing is when it cannot open it.
            dropMarker = nil
            needsDisplay = true
            showDropTarget(drop.opens ? drop.view : nil)
            if drop.opens { springToExpose(drop.view) } else { springing = nil }
            return drop.opens ? .copy : []
        }
        showDropTarget(nil)
        springing = nil
        let target = dropTarget(sender, at: loc)
        dropMarker = marker(forSlot: target.slot, in: target.views)
        needsDisplay = true
        return internalDrag ? .move : .copy
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        if quickLaunchLit { endTaskbarDrag() }   // refused or broken off over the bar
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if quickLaunchLit { endTaskbarDrag(); return }
        dropMarker = nil
        showDropTarget(nil)
        springing = nil
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let loc = convert(sender.draggingLocation, from: nil)
        if hasQuickLaunchZone { return taskbarDrag(sender).map { finishTaskbarDrag($0, at: loc) } ?? false }
        let target = dropTarget(sender, at: loc)
        dropMarker = nil
        showDropTarget(nil)
        springing = nil
        needsDisplay = true

        // A pinned icon dragged along the dock: it moves to where it was let go, within its
        // own group (the apps, or the folder stacks beside the trash).
        if let moved = draggedDockItem(sender) {
            AppManager.shared.move(bundleID: moved, toSlot: target.slot, inRow: target.inRow)
            return true
        }

        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL], let url = urls.first else { return false }

        // Let go over the Trash or a folder: the files go there, and nothing is pinned.
        if let place = placeDrop(sender, at: loc) {
            if let folder = place.folder {
                if Self.copies(place.urls, into: folder) { FileOps.shared.copy(place.urls, to: folder) }
                else { FileOps.shared.move(place.urls, to: folder) }
            } else {
                NSWorkspace.shared.recycle(place.urls) { _, error in if error != nil { DispatchQueue.main.async { NSSound.beep() } } }
            }
            return true
        }

        // Let go over an app: the files open in it, and nothing is pinned.
        if let drop = fileDrop(sender, at: loc) {
            guard drop.opens, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: drop.view.bundleID) else { return false }
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return true
        }

        if url.pathExtension.lowercased() != "app" {
            // A folder or a document: a reference pinned where it was dropped among the folders,
            // the original left where it is.
            AppManager.shared.addFolder(path: url.path, atSlot: target.slot, inRow: target.inRow)
            return true
        }

        // An app: pinned where it was dropped, not at the end of the row.
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return false }
        AppManager.shared.addApp(bundleID: bundleID, atSlot: target.slot, inRow: target.inRow)
        return true
    }

    /// The pinned item a drag inside the dock carries, if it is one.
    private func draggedDockItem(_ sender: NSDraggingInfo) -> String? {
        guard sender.draggingSource is DockItemView else { return nil }
        return sender.draggingPasteboard.string(forType: .retromacDockItem)
    }

    /// Whether the layout shows folder stacks apart from the apps, beside the trash.
    private var stacksApart: Bool { hasTrash && !isControlStrip && !isWindowsTaskbar }

    /// Where a drag would land: the group it belongs to (a folder among the folders where they
    /// sit apart, anything else among the apps), the icons of that group on screen without the
    /// one being dragged, and the slot among them — counted from the icons' real positions, so
    /// Dashboard, a start button or the gap before the stacks cannot shift it, and the list the
    /// slot refers to is the one without the dragged item.
    private func dropTarget(_ sender: NSDraggingInfo, at loc: NSPoint)
        -> (slot: Int, views: [DockItemView], inRow: (DockApp) -> Bool) {
        var dragged = draggedDockItem(sender)
        let folder: Bool
        if let dragged {
            folder = AppManager.shared.apps.first { $0.bundleID == dragged }?.isFolder ?? false
        } else if let url = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                                    options: [.urlReadingFileURLsOnly: true])?.first as? URL {
            // Folders and documents sit with the stacks, as Mac OS X kept them right of the line.
            folder = url.pathExtension.lowercased() != "app"
            dragged = folder ? "__folder__\(url.path)" : Bundle(url: url)?.bundleIdentifier   // pinned already: it moves
        } else {
            folder = false
        }
        let apart = stacksApart
        let inRow: (DockApp) -> Bool = { app in !apart || app.isFolder == folder }
        let members = Set(AppManager.shared.apps.filter(inRow).map(\.bundleID))
        let views = itemViews.filter { members.contains($0.bundleID) && $0.bundleID != dragged }
        let slot = isVertical
            ? Self.slot(forDrop: loc.y, centres: views.map { $0.frame.midY }, descending: true)
            : Self.slot(forDrop: loc.x, centres: views.map { $0.frame.midX }, descending: false)
        return (slot, views, inRow)
    }

    /// How many of the group's icons come before the drop point: those left of it across a
    /// horizontal dock, those above it down a vertical one (y grows upwards).
    static func slot(forDrop p: CGFloat, centres: [CGFloat], descending: Bool) -> Int {
        descending ? centres.filter { $0 > p }.count : centres.filter { $0 < p }.count
    }

    /// The insertion line for a slot: halfway into the gap before the icon at that slot, or
    /// just past the last one.
    private func marker(forSlot slot: Int, in views: [DockItemView]) -> CGFloat? {
        let spacing = (ThemeManager.shared.activeTheme?.config.dock.spacing ?? 4) * CGFloat(AppSettings.shared.dockIconScale)
        let sorted = isVertical ? views.sorted { $0.frame.midY > $1.frame.midY } : views.sorted { $0.frame.midX < $1.frame.midX }
        guard !sorted.isEmpty else { return nil }
        if isVertical {
            return slot < sorted.count ? sorted[slot].frame.maxY + spacing / 2 : sorted[sorted.count - 1].frame.minY - spacing / 2
        }
        return slot < sorted.count ? sorted[slot].frame.minX - spacing / 2 : sorted[sorted.count - 1].frame.maxX + spacing / 2
    }

    private func hasAppURL(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ])
    }

    /// Files (not an app) held over the middle of an app's icon (Audit 45, point 4): that app is
    /// the target, and `opens` says whether it takes every one of them. nil anywhere else, where
    /// the drop pins a reference between the icons. The outer fifth of an icon counts as between.
    private func fileDrop(_ sender: NSDraggingInfo, at loc: NSPoint) -> (view: DockItemView, opens: Bool)? {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty, !urls.contains(where: { $0.pathExtension.lowercased() == "app" }),
              let view = itemViews.first(where: {
                  $0.frame.insetBy(dx: isVertical ? 0 : $0.frame.width / 5, dy: isVertical ? $0.frame.height / 5 : 0).contains(loc)
              }),
              !view.bundleID.hasPrefix("__"),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: view.bundleID)
        else { return nil }
        return (view, urls.allSatisfy { Self.app(app, opens: $0) })
    }

    /// Files held over the middle of the Trash or a folder stack, as in the Mac's Dock (found missing
    /// beside CopyCat): `folder` is where they go, nil for the Trash. Before, the drop pinned them.
    private func placeDrop(_ sender: NSDraggingInfo, at loc: NSPoint) -> (view: DockItemView, folder: URL?, urls: [URL])? {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty,
              let view = itemViews.first(where: {
                  $0.frame.insetBy(dx: isVertical ? 0 : $0.frame.width / 5, dy: isVertical ? $0.frame.height / 5 : 0).contains(loc)
              })
        else { return nil }
        if view.bundleID == "__trash__" { return (view, nil, urls) }
        guard view.bundleID.hasPrefix("__folder__") else { return nil }
        let folder = URL(fileURLWithPath: String(view.bundleID.dropFirst("__folder__".count)), isDirectory: true)
        // The folder itself, or one already in it, has nowhere to go.
        guard !urls.contains(where: { $0.standardizedFileURL == folder.standardizedFileURL
                                      || $0.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL })
        else { return nil }
        return (view, folder, urls)
    }

    /// The Finder's rule: moved on the folder's own volume, copied across; Option copies, Command moves.
    static func copies(_ urls: [URL], into folder: URL) -> Bool {
        let flags = NSEvent.modifierFlags
        if flags.contains(.option) { return true }
        if flags.contains(.command) { return false }
        return !urls.allSatisfy { ExplorerWebView.sameVolume($0, folder) }
    }

    /// Where `bundleID`'s tile lies on screen, as it is drawn now.
    func tileScreenRect(_ bundleID: String) -> NSRect? {
        guard let view = itemViews.first(where: { $0.bundleID == bundleID }), let win = view.window else { return nil }
        return win.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// Whether Launch Services lists the app among those that open the file.
    static func app(_ app: URL, opens file: URL) -> Bool {
        NSWorkspace.shared.urlsForApplications(toOpen: file).contains { $0.standardizedFileURL == app.standardizedFileURL }
    }

    private weak var dropTargetView: DockItemView?
    private func showDropTarget(_ view: DockItemView?) {
        guard view !== dropTargetView else { return }
        dropTargetView?.setDropTarget(false)
        view?.setDropTarget(true)
        dropTargetView = view
    }

    /// 10.6: files held on a running app's icon for a second open Exposé for its windows, and the
    /// drag goes on into one of them.
    private var springing: (view: DockItemView, since: CFTimeInterval)?
    private func springToExpose(_ view: DockItemView) {
        guard MacDockGeneration.current == .snowLeopard,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: view.bundleID).first?.processIdentifier
        else { springing = nil; return }
        let now = CACurrentMediaTime()
        guard let s = springing, s.view === view else { springing = (view, now); return }
        guard now - s.since >= 1, !ExposeController.shared.isOpen else { return }
        ExposeController.shared.show(.application(pid))
        springing = (view, .infinity)   // once per stay on the icon
    }

    // MARK: - Magnification

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        setupMagnificationTracking()
    }

    private var needsStartButtonTracking: Bool {
        hasStartButton && startButtonImages != nil
    }

    private func setupMagnificationTracking() {
        if let ta = magnificationTrackingArea { removeTrackingArea(ta) }
        magnificationTrackingArea = nil
        // Windows 7's Show Desktop strip needs the pointer too (Aero Peek).
        let peekStrip = RetroFrameTheme.isSeven && !isVertical
        guard hasMagnification || needsStartButtonTracking || peekStrip else { return }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self, userInfo: nil
        )
        addTrackingArea(ta)
        magnificationTrackingArea = ta
    }

    // Diagnostics (RETROMAC_DOCK_STATS=1): how evenly the magnification is fed. Intervals
    // between mouse moves reaching this view, and how long each move and each draw takes.
    private static let dockStats: Bool = {
        guard ProcessInfo.processInfo.environment["RETROMAC_DOCK_STATS"] != nil else { return false }
        setvbuf(stdout, nil, _IOLBF, 0) // the lines must reach a log file while it runs
        return true
    }()
    private var statLastMove: CFTimeInterval = 0
    private var statMoves = 0, statGaps = 0, statMaxGap: CFTimeInterval = 0, statMoveTime: CFTimeInterval = 0
    private var statDraws = 0, statDrawTime: CFTimeInterval = 0, statMaxDraw: CFTimeInterval = 0
    private var statSince: CFTimeInterval = CACurrentMediaTime()
    private func statFlush() {
        let now = CACurrentMediaTime()
        guard now - statSince >= 2 else { return }
        print(String(format: "[DockStats] %.0fs: moves=%d gaps>20ms=%d maxGap=%.0fms moveAvg=%.2fms draws=%d drawAvg=%.2fms drawMax=%.1fms",
                     now - statSince, statMoves, statGaps, statMaxGap * 1000,
                     statMoves > 0 ? statMoveTime / Double(statMoves) * 1000 : 0,
                     statDraws, statDraws > 0 ? statDrawTime / Double(statDraws) * 1000 : 0, statMaxDraw * 1000))
        statMoves = 0; statGaps = 0; statMaxGap = 0; statMoveTime = 0; statDraws = 0; statDrawTime = 0; statMaxDraw = 0
        statSince = now
    }

    /// Debug logging: the first move after a quiet spell, with what AppKit thinks of the window,
    /// to see why the dock sometimes does not react to a pointer coming down from the menu bar.
    private var lastMoveLog: CFTimeInterval = 0
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if AppSettings.shared.debugLogging { print("[DockMouse] entered key=\(window?.isKeyWindow ?? false) onActiveSpace=\(window?.isOnActiveSpace ?? false) appActive=\(NSApp.isActive) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")") }
    }

    /// QA (RETROMAC_HOVER_DOCK): a move to item `i`'s centre, so magnification and the label show
    /// as under a resting pointer. Nothing moves the real pointer.
    func hoverForScreenshot(item i: Int) {
        guard itemViews.indices.contains(i), let window else { return }
        let p = convert(NSPoint(x: itemViews[i].frame.midX, y: itemViews[i].frame.midY), to: nil)
        guard let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        mouseMoved(with: e)
    }

    override func mouseMoved(with event: NSEvent) {
        if AppSettings.shared.debugLogging, CACurrentMediaTime() - lastMoveLog > 2 {
            lastMoveLog = CACurrentMediaTime()
            print("[DockMouse] moved onActiveSpace=\(window?.isOnActiveSpace ?? false) visible=\(window?.isVisible ?? false) level=\(window?.level.rawValue ?? -1)")
        }
        if Self.dockStats {
            let now = CACurrentMediaTime()
            if statLastMove > 0 { let gap = now - statLastMove; if gap > 0.02 { statGaps += 1 }; statMaxGap = max(statMaxGap, gap) }
            statLastMove = now
            statMoves += 1
            defer { statMoveTime += CACurrentMediaTime() - now; statFlush() }
            mouseMovedBody(with: event)
            return
        }
        mouseMovedBody(with: event)
    }

    private func mouseMovedBody(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        updatePassThrough()

        let overPeek = !peekFrame.isEmpty && peekFrame.contains(local)
        if overPeek != peekHovered {
            peekHovered = overPeek
            AeroPeek.shared.hover(overPeek)
            setNeedsDisplay(peekFrame)
        }

        // Track start button hover state
        if needsStartButtonTracking {
            let hovered = onStart(local)
            if hovered != startButtonHovered {
                startButtonHovered = hovered
                if vistaUnit != nil { setNeedsDisplay(startButtonFrame.insetBy(dx: -2, dy: -2)) } else { needsDisplay = true }
            }
        }

        if hasMagnification {
            if isWithinMagnificationRegion(local) {
                magTargetPoint = local
                if magPhase >= 1 {
                    applyMagnification(at: local)   // steady state: follow the pointer directly
                } else {
                    if magPhase == 0 { magRestFrames = itemViews.map { $0.frame } }  // capture true rest
                    setMagTarget(1)
                    startMagTimer()                 // ramp the magnification in
                }
            } else if magPhaseTarget > 0 {
                // Cursor moved into the empty magnification-overflow margin (transparent, no
                // icons there) — ease back to rest so the dock doesn't "react" far outside its
                // visible bar and so anything sitting beside the dock stays clickable. Taken once
                // when the direction turns: every further move in the margin used to take the
                // already shrunken row as a new start while the clock ran on.
                magExitFrames = itemViews.map { $0.frame }
                magExitBar = magnifiedDockBarRect ?? dockBarRect
                setMagTarget(0)
                startMagTimer()
            }
        }
    }

    private var isMagnifying: Bool { magPhase > 0 || magPhaseTarget > 0 }

    /// Where the pointer starts or keeps the magnification (Nachaudit 27). From rest only on the
    /// visible bar or a resting icon: the window's room for grown icons and labels is transparent,
    /// and a window beside the dock must keep the pointer there. While magnified, the grown bar
    /// and the icons as they stand now, up to the nearest icon's reach along the dock, so the
    /// gaps between tall icons hold it but the empty corners past the ends do not.
    private func isWithinMagnificationRegion(_ p: NSPoint) -> Bool {
        let active = isMagnifying
        let bar = active ? (magnifiedDockBarRect ?? dockBarRect) : dockBarRect
        // From rest a 3D shelf counts only where it is drawn, not its gaps or slanted ends.
        if (active ? bar.contains(p) : onDrawnBar(p, bar)) || itemViews.contains(where: { $0.frame.contains(p) }) { return true }
        guard active else { return false }
        if isVertical {
            guard p.y >= bar.minY, p.y <= bar.maxY,
                  let near = itemViews.min(by: { abs($0.frame.midY - p.y) < abs($1.frame.midY - p.y) }) else { return false }
            return dockPosition == "right" ? p.x >= near.frame.minX : p.x <= near.frame.maxX
        }
        guard p.x >= bar.minX, p.x <= bar.maxX,
              let near = itemViews.min(by: { abs($0.frame.midX - p.x) < abs($1.frame.midX - p.x) }) else { return false }
        return p.y <= near.frame.maxY
    }

    /// The grown bar's extent along a bottom dock: where a pointer pushed past the screen edge
    /// still counts as over the dock.
    private var magnifiedSpan: ClosedRange<CGFloat> {
        let bar = magnifiedDockBarRect ?? dockBarRect
        return bar.minX...bar.maxX
    }

    override func mouseExited(with event: NSEvent) {
        if peekHovered {
            peekHovered = false
            AeroPeek.shared.hover(false)
            setNeedsDisplay(peekFrame)
        }
        if AppSettings.shared.debugLogging {
            let p = convert(event.locationInWindow, from: nil)
            let under = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
            let owner = NSApp.windows.first { $0.windowNumber == under }
            print("[DockMouse] exited at \(Int(p.x)),\(Int(p.y)) in \(Int(bounds.width))x\(Int(bounds.height)) under=\(under) ours=\(owner.map { String(describing: type(of: $0)) + " " + $0.title } ?? "no") magPhase=\(magPhase)")
        }
        if startButtonHovered {
            startButtonHovered = false
            needsDisplay = true
        }
        guard hasMagnification else { return }

        // Bottom dock: the screen's bottom edge is a natural barrier. Sliding the
        // cursor all the way down can momentarily push it out of the tracking rect,
        // which would drop the magnifier and cause a flicker. Keep the effect alive
        // on a downward exit (cursor still horizontally over the dock); only reset on
        // a REAL exit — upward past the popped icons, or out either side.
        //
        // Only while the pointer is still on the dock's screen, though: with a second display
        // below the main one there is no edge down there, the pointer goes on to the other
        // screen, and the dock stayed magnified until the pointer came back.
        // Only a magnification already running is held there: from rest the edge starts nothing.
        if !isVertical, isMagnifying {
            let local = convert(event.locationInWindow, from: nil)
            let withinX = magnifiedSpan.contains(local.x)
            let downwardExit = local.y <= dockBarRect.maxY
            let onDockScreen = window?.screen.map { $0.frame.contains(NSEvent.mouseLocation) } ?? true
            if withinX && downwardExit && onDockScreen {
                magTargetPoint = NSPoint(x: local.x, y: dockBarRect.midY)
                if magPhase >= 1 { applyMagnification(at: magTargetPoint) }
                else { setMagTarget(1); startMagTimer() }
                watchBelowDock()
                return
            }
        }
        guard isMagnifying else { return }
        endMagnificationOnExit()
    }

    /// Ease the magnification back out by interpolating the captured magnified frames toward
    /// the true rest frames, so it lands EXACTLY on the rest layout (no settle jump).
    private func endMagnificationOnExit() {
        belowDockWatch?.invalidate(); belowDockWatch = nil
        guard magPhaseTarget > 0 else { return }   // already easing out: its start stands
        magExitFrames = itemViews.map { $0.frame }
        magExitBar = magnifiedDockBarRect ?? dockBarRect
        setMagTarget(0)
        startMagTimer()
    }

    /// After a downward exit the view hears nothing more of the pointer. Below a dock that
    /// floats above the edge it can still go on — sideways, back up past the icons, or onto
    /// a display below — so it is looked for a few times a second until it comes back into
    /// the dock (tracking takes over) or has really gone (the magnification ends).
    private var belowDockWatch: Timer?
    private func watchBelowDock() {
        guard belowDockWatch == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let win = self.window else { self?.belowDockWatch?.invalidate(); self?.belowDockWatch = nil; return }
            let mouse = NSEvent.mouseLocation
            let local = self.convert(win.convertPoint(fromScreen: mouse), from: nil)
            if self.bounds.contains(local) {   // back in the dock: its own tracking follows it again
                self.belowDockWatch?.invalidate(); self.belowDockWatch = nil
                return
            }
            let onScreen = win.screen?.frame.contains(mouse) ?? true
            let stillBelow = self.magnifiedSpan.contains(local.x) && local.y <= self.dockBarRect.maxY
            if !onScreen || !stillBelow { self.endMagnificationOnExit() }
        }
        RunLoop.main.add(t, forMode: .common)
        belowDockWatch = t
    }

    /// The magnified row for `point`, then any slide still running and the dividers on top.
    private func applyMagnification(at point: NSPoint) {
        layoutMagnification(at: point)
        blendSlide()
        placeSeparators()
    }

    /// The horizontal dock's magnified row: each icon's scale (a raised-cosine bell three icons
    /// wide, eased in by `phase`) and where it starts, centred on where the row rests and kept
    /// inside the padding. The gap before each group stays a gap. Pure, so a test can sweep the
    /// pointer across it (as CopyCat tests its own).
    static func magnifiedRow(restX: [CGFloat], gaps: [CGFloat], pointX: CGFloat, baseSize: CGFloat, spacing: CGFloat,
                             maxScale: CGFloat, phase: CGFloat, padding: CGFloat, width: CGFloat)
        -> (scales: [CGFloat], starts: [CGFloat], center: CGFloat, total: CGFloat) {
        let range = baseSize * 3.0
        var scales = restX.map { cx -> CGFloat in
            let dist = abs(pointX - cx)
            return dist < range ? 1.0 + (maxScale - 1.0) * ((1.0 + cos(CGFloat.pi * dist / range)) / 2.0) : 1.0
        }
        if phase < 1.0 { scales = scales.map { 1.0 + ($0 - 1.0) * phase } }
        let total = scales.reduce(0) { $0 + baseSize * $1 } + CGFloat(max(0, restX.count - 1)) * spacing + gaps.reduce(0, +)
        let center = ((restX.first ?? width / 2) - baseSize / 2 + (restX.last ?? width / 2) + baseSize / 2) / 2
        var x = center - total / 2
        if x < padding { x = padding }
        if x + total > width - padding { x = max(padding, width - padding - total) }
        var starts: [CGFloat] = []
        for i in scales.indices { x += gaps[i]; starts.append(x); x += baseSize * scales[i] + spacing }
        return (scales, starts, center, total)
    }

    private func layoutMagnification(at point: NSPoint) {
        guard let theme = ThemeManager.shared.activeTheme?.config,
              theme.hasMagnification, !itemViews.isEmpty else { return }

        let maxScale = theme.magnificationMaxScale
        let effectiveScale = CGFloat(AppSettings.shared.dockIconScale) * dynamicScale
        let baseSize = theme.dock.iconSize * effectiveScale
        let spacing = theme.dock.spacing * effectiveScale
        let padding = theme.dock.padding * effectiveScale
        let range = baseSize * 3.0  // effect radius
        let barRect = dockBarRect

        // ── Vertical dock magnification ─────────────────────────────────────
        // The bottom dock turned on its side: the grown column stays centred where it rests,
        // neighbours spread apart so they never overlap, each growing from the screen edge
        // inward. calculateDockSize reserves enough length headroom that this rarely
        // clamps. The bar grows in LENGTH only (fixed thickness) to wrap the icons.
        if isVertical {
            let count = itemViews.count
            // Use the REST centres captured at layout time, NOT the live frames (which
            // the frame-based magnifier mutates — reading them would compound spacing).
            let originalCentersY = (restCentersY.count == count) ? restCentersY : itemViews.map { $0.frame.midY }
            var scales: [CGFloat] = []
            for cYrest in originalCentersY {
                let dist = abs(point.y - cYrest)
                if dist < range {
                    let t = dist / range
                    scales.append(1.0 + (maxScale - 1.0) * ((1.0 + cos(CGFloat.pi * t)) / 2.0))
                } else {
                    scales.append(1.0)
                }
            }
            // Ease in/out: interpolate each icon from rest (1) toward its full scale by phase.
            if magPhase < 1.0 { scales = scales.map { 1.0 + ($0 - 1.0) * magPhase } }
            // Magnified heights are based on the REST icon size (baseSize), not the
            // current (possibly already-magnified) frame height — avoids compounding.
            let magHeights = scales.map { $0 * baseSize }
            // The gap before each group stays a gap while the icons grow, and its divider
            // moves with it.
            let tiles = restTiles.count == count ? restTiles : []
            let gaps = tiles.isEmpty ? [CGFloat](repeating: 0, count: count) : tiles.map(\.gapBefore)
            var posFromTop = [CGFloat](repeating: 0, count: count)
            var cum: CGFloat = 0
            for i in 0..<count { cum += gaps[i]; posFromTop[i] = cum + magHeights[i] / 2; cum += magHeights[i] + spacing }
            let totalMag = max(1, cum - spacing)

            let origTop = (originalCentersY.first ?? 0) + baseSize / 2
            let origBottom = (originalCentersY.last ?? 0) - baseSize / 2
            // Centred on where the column rests, as the bottom dock is: it had been pinned to
            // the pointer, so the whole column slid along as the pointer moved (Maik, Dec 2026).
            var newTop = (origTop + origBottom) / 2 + totalMag / 2
            if newTop > bounds.height - padding { newTop = bounds.height - padding }
            if newTop - totalMag < padding { newTop = max(bounds.height - padding, padding + totalMag) }

            let popDir: CGFloat = (dockPosition == "right") ? -1 : 1  // interior direction
            // Resize each icon's FRAME (rather than a layer transform). A transform
            // pushes the icon outside its own frame, and CoreAnimation clips that
            // overhang asymmetrically (leftward overhang clipped → right dock popped
            // less). Setting the real frame keeps the content inside it, so both sides
            // protrude identically. All vertical icons rest centred on barRect.midX.
            let restCenterX = barRect.midX
            for (i, item) in itemViews.enumerated() {
                let magW = scales[i] * baseSize
                // Grown from the screen edge inward, as the bottom dock's icons grow up off its floor.
                let cx = restCenterX + popDir * (scales[i] - 1.0) * baseSize / 2
                let cy = newTop - posFromTop[i]
                item.layer?.setAffineTransform(.identity)
                item.layer?.zPosition = scales[i]
                item.frame = NSRect(x: cx - magW / 2, y: cy - magW / 2, width: magW, height: magW)
                if i < tiles.count, tiles[i].separator == .transients { separatorY = cy + magW / 2 + (spacing + gaps[i]) / 2 }
            }
            let expandedTop = min(bounds.height, max(barRect.maxY, newTop + padding))
            let expandedBottom = max(0, min(barRect.minY, newTop - totalMag - padding))
            magnifiedDockBarRect = NSRect(x: barRect.minX, y: expandedBottom,
                                          width: barRect.width, height: expandedTop - expandedBottom)
            needsDisplay = true
            return
        }

        // Rest geometry captured at layout time — NEVER read live frames here, or the
        // frame-based magnification compounds on every mouse move. (Layer-transform
        // magnification proved unreliable — it expanded the bar but didn't render the
        // icon scale — so the horizontal dock now resizes frames, like the vertical one.)
        let count = itemViews.count
        let restX = (restCentersX.count == count) ? restCentersX : itemViews.map { $0.frame.midX }

        let tiles = restTiles.count == count ? restTiles : []
        let gaps = tiles.isEmpty ? [CGFloat](repeating: 0, count: count) : tiles.map(\.gapBefore)
        let row = Self.magnifiedRow(restX: restX, gaps: gaps, pointX: point.x, baseSize: baseSize, spacing: spacing,
                                    maxScale: maxScale, phase: magPhase, padding: padding, width: bounds.width)
        let scales = row.scales
        let magnifiedWidths = scales.map { baseSize * $0 }
        let originalCenter = row.center, totalMagnified = row.total

        var maxIdx = 0
        for i in 0..<scales.count where scales[i] > scales[maxIdx] { maxIdx = i }
        var labelX: CGFloat = 0, labelTopY: CGFloat = 0
        // 3D shelf is drawn only in the lower part of the bar (shelfFraction); place icons with their
        // CENTRE on the shelf top so they stick out ~halfway above it (matches the real
        // Snow Leopard dock).
        let is3DShelf = ThemeManager.shared.activeTheme?.config.has3DShelf ?? false
        let frosted = ThemeManager.shared.activeTheme?.config.hasFrostedShelf ?? false
        let floorY = is3DShelf
            ? barRect.minY + barRect.height * Self.shelfFraction(frosted: frosted) - baseSize * (0.5 + Self.shelfIconDrop(frosted: frosted))
            : barRect.minY + (barRect.height - baseSize) / 2 + (MacLuna.isOn || MacBeOS.isOn ? baseSize / 20 : 0)   // as labelLift; rest baseline; icons grow upward from here

        // 4. Resize each icon's FRAME (reliable scaling — the icon image fills the frame).
        for (i, item) in itemViews.enumerated() {
            let magW = magnifiedWidths[i]
            let magH = baseSize * scales[i]
            let x = row.starts[i]
            if i < tiles.count {
                if tiles[i].separator == .transients { separatorX = x - (gaps[i] + spacing) / 2 }
                if tiles[i].separator == .rightGroup { trashSeparatorX = x - (gaps[i] + spacing) / 2 }
            }
            item.resetMagnification()
            item.frame = NSRect(x: x, y: floorY, width: magW, height: magH)
            item.layer?.zPosition = scales[i]
            if i == maxIdx { labelX = x + magW / 2; labelTopY = floorY + magH }
        }

        // Aqua app-name label above the most-magnified icon.
        if ThemeManager.shared.activeTheme?.config.dock.showLabels == true,
           !itemViews.isEmpty, scales[maxIdx] > 1.08 {
            showHoverLabel(text: nameFor(itemViews[maxIdx].bundleID), centerX: labelX, aboveY: labelTopY)
        } else {
            hoverLabel?.isHidden = true; outlinedLabel?.isHidden = true
        }

        // 4. Expand the dock bar background to contain magnified icons. Reserve the Futurama end
        // caps too: they are ~90pt wide, so expanding by only `padding` let the gauge/grille cap
        // overpaint the end icons when the row spread. Growing by cap width keeps the caps clear.
        let expandCaps = futuramaCapWidths()
        let magLeft = originalCenter - totalMagnified / 2 - padding - expandCaps.left
        let magRight = originalCenter + totalMagnified / 2 + padding + expandCaps.right
        let expandedLeft = min(barRect.minX, magLeft)
        let expandedRight = max(barRect.maxX, magRight)
        magnifiedDockBarRect = NSRect(
            x: expandedLeft, y: barRect.minY,
            width: expandedRight - expandedLeft, height: barRect.height
        )
        needsDisplay = true
    }

    // MARK: - Aqua hover name label

    private var hoverLabel: NSTextField?

    /// Names for the hover label, kept per bundle id: the lookup for an unpinned running app is
    /// two LaunchServices round trips, and this runs on every mouse move while magnifying.
    /// Cleared whenever the tiles are rebuilt, which is when the set of apps changes.
    private var hoverNames: [String: String] = [:]

    /// How far the icons sit above the bar's middle so their names fit below (AmiDock).
    private func labelLift(_ theme: DockThemeConfig, scale: CGFloat) -> CGFloat {
        // Mac OS X · Luna: 3 pt up, to leave the triangles their room under the pictures.
        theme.isVertical ? 0 : theme.dock.labelsBelow == true ? 6 * scale : MacLuna.isOn || MacBeOS.isOn ? 3 * scale : 0
    }

    /// The width one name may take: its tile and the gap to the next, less a point each side.
    private func labelRoom(_ theme: DockThemeConfig, scale: CGFloat) -> CGFloat {
        (theme.dock.iconSize + theme.dock.spacing) * scale - 2
    }

    /// AmiDock, after WBPattern.png: each icon's name below it in white with a black outline,
    /// and the narrow strip at the right end with the dock's depth gadget.
    private func drawAmiDockExtras(_ theme: DockThemeConfig) {
        let scale = CGFloat(AppSettings.shared.dockIconScale) * dynamicScale
        let font = RetroFonts.dejaVu(9.5 * scale, bold: true)
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        let room = labelRoom(theme, scale: scale)
        for v in itemViews where !v.isHidden {
            var name = theme.dock.labelNames?[v.bundleID] ?? nameFor(v.bundleID)
            // A name wider than its place is cut, as the AmiDock cut it, rather than run into the next.
            while name.count > 1, (name as NSString).size(withAttributes: [.font: font]).width > room { name.removeLast() }
            let outline: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            let face: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let s = (name as NSString).size(withAttributes: face)
            let o = NSPoint(x: (v.frame.midX - s.width / 2).rounded(), y: v.frame.minY - s.height + 1)
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)] as [(CGFloat, CGFloat)] {
                (name as NSString).draw(at: NSPoint(x: o.x + dx, y: o.y + dy), withAttributes: outline)
            }
            (name as NSString).draw(at: o, withAttributes: face)
        }
        // The strip: a hairline apart from the icons, the gadget at its foot (a box with a
        // chevron, the dock's own depth arrangement on AmigaOS 4).
        let strip = amiDockBarRect(scale: scale)
        AmigaChrome.rgb(0x8C8D90).setFill(); NSRect(x: strip.minX, y: strip.minY, width: 1, height: strip.height).fill()
        NSColor.white.setFill(); NSRect(x: strip.minX + 1, y: strip.minY, width: 1, height: strip.height).fill()
        let g = NSRect(x: strip.minX + 2 * scale, y: strip.minY + 2 * scale, width: 9 * scale, height: 9 * scale)
        AmigaChrome.rgb(0xD6D7D7).setFill(); g.fill()
        AmigaChrome.rgb(0x424242).setStroke()
        let box = NSBezierPath(rect: g.insetBy(dx: 0.5, dy: 0.5)); box.lineWidth = 1; box.stroke()
        let chev = NSBezierPath()
        chev.move(to: NSPoint(x: g.minX + 2.5 * scale, y: g.midY + 1.5 * scale)); chev.line(to: NSPoint(x: g.midX, y: g.midY - 1 * scale))
        chev.line(to: NSPoint(x: g.maxX - 2.5 * scale, y: g.midY + 1.5 * scale))
        chev.move(to: NSPoint(x: g.minX + 2.5 * scale, y: g.minY + 2 * scale)); chev.line(to: NSPoint(x: g.maxX - 2.5 * scale, y: g.minY + 2 * scale))
        chev.lineWidth = 1; chev.stroke()
    }

    /// The AmiDock's dockbar: the narrow strip at the dock's right end.
    private func amiDockBarRect(scale: CGFloat) -> NSRect {
        let bar = currentBarRect
        return NSRect(x: bar.maxX - 13 * scale, y: bar.minY + 1, width: 12 * scale, height: bar.height - 2)
    }

    /// A click on the dockbar opens its little menu, where AmigaOS 4 kept the dock's settings.
    private func handleAmiDockBarClick(at p: NSPoint) -> Bool {
        guard let theme = ThemeManager.shared.activeTheme?.config, theme.dock.labelsBelow == true, !theme.isVertical,
              let win = window else { return false }
        let strip = amiDockBarRect(scale: CGFloat(AppSettings.shared.dockIconScale) * dynamicScale).insetBy(dx: -1, dy: -1)
        guard strip.contains(p) else { return false }
        let s = AppSettings.shared
        func size(_ title: String, _ v: Float) -> PlatinumMenuItem { .action(title, ticked: abs(s.dockIconScale - v) < 0.05) { s.dockIconScale = v } }
        let items: [PlatinumMenuItem] = [
            .submenu("Icon size", [size("Small", 0.8), size("Normal", 1.0), size("Large", 1.25)]),
            .action("Hide automatically", ticked: s.dockAutoHide) { s.dockAutoHide.toggle() },
            .separator(),
            .action("AmiDock prefs\u{2026}") {
                LookSession.shared.open(page: .dock)
                NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil)
            },
        ]
        PlatinumMenuController.shared.show(items, below: win.convertToScreen(convert(strip, to: nil)), look: .amiga)
        return true
    }

    /// A window tile's name, as the Mac OS X Dock wrote a long one: its start and its end with
    /// an ellipsis between, so a web page's whole title does not run across the screen.
    static func shortened(_ title: String, to limit: Int = 40) -> String {
        guard title.count > limit else { return title }
        let head = (limit - 1) / 2 + (limit - 1) % 2, tail = (limit - 1) / 2
        return title.prefix(head).trimmingCharacters(in: .whitespaces) + "…" + title.suffix(tail).trimmingCharacters(in: .whitespaces)
    }

    private func nameFor(_ bundleID: String) -> String {
        if let cached = hoverNames[bundleID] { return cached }
        let name: String
        if bundleID == "__trash__" { name = "Trash" }
        else if bundleID == "__urllauncher__" { name = MacLuna.isOn ? "Documents" : "Link" }
        else if bundleID == TVBrowserWindow.dockTileID { name = AppDelegate.shared?.tvBrowser.taskTitle ?? "TV" }
        else if bundleID == "__dashboard__" { name = "Dashboard" }
        else if bundleID.hasPrefix("__window_") { name = Self.shortened(Self.windowTileEntry(bundleID)?.title ?? "") }
        else if bundleID == "__showdesktop__" { name = "Show Desktop" }
        else if bundleID == "__flip3d__" { name = "Switch between windows" }
        else if let d = AmigaDockies.name(of: bundleID) { name = AmigaDockies.names[d] ?? d }
        else if let s = AmigaSubdock.name(of: bundleID) { name = s }
        else if let n = ExplorerController.name(for: bundleID) { name = n }
        else if let app = AppManager.shared.apps.first(where: { $0.bundleID == bundleID }) { name = app.displayName }
        else if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { name = app.localizedName ?? bundleID }
        else { name = bundleID }
        hoverNames[bundleID] = name
        return name
    }

    private func showHoverLabel(text: String, centerX: CGFloat, aboveY: CGFloat) {
        // Mac OS X 10.0 wrote the name straight on the desktop, white with a black outline;
        // 10.6 put it on a dark rounded plate.
        if ThemeManager.shared.activeTheme?.config.dock.labelStyle == "outlined" {
            hoverLabel?.isHidden = true
            let v: OutlinedDockLabel
            if let o = outlinedLabel { v = o } else { v = OutlinedDockLabel(frame: .zero); v.wantsLayer = true; v.layer?.zPosition = 10_000; outlinedLabel = v }
            v.text = text
            let size = v.fittingSize
            let cx = max(size.width / 2 + 2, min(centerX, bounds.width - size.width / 2 - 2))
            let y = min(aboveY + 6, bounds.height - size.height)   // a little air above the icon, as 10.0 left
            v.frame = NSRect(x: (cx - size.width / 2).rounded(), y: y.rounded(), width: size.width, height: size.height)
            if v.superview == nil { addSubview(v) } else { addSubview(v, positioned: .above, relativeTo: nil) }
            v.isHidden = false
            return
        }
        outlinedLabel?.isHidden = true
        let lbl: NSTextField
        if let l = hoverLabel { lbl = l } else {
            let l = NSTextField(labelWithString: "")
            l.textColor = .white
            l.alignment = .center
            l.drawsBackground = false
            l.isBezeled = false; l.isEditable = false; l.isSelectable = false
            l.wantsLayer = true
            l.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor
            l.layer?.cornerRadius = 5
            l.layer?.zPosition = 10_000   // above the magnified icons (which raise zPosition)
            hoverLabel = l; lbl = l
        }
        lbl.font = RetroFonts.mac(12) ?? NSFont(name: "Lucida Grande", size: 12) ?? .systemFont(ofSize: 12)
        lbl.stringValue = text
        let tw = ceil((text as NSString).size(withAttributes: [.font: lbl.font as Any]).width)
        let w = tw + 16, h: CGFloat = 18
        let cx = max(w / 2 + 2, min(centerX, bounds.width - w / 2 - 2))
        let y = min(aboveY + 6, bounds.height - h)
        lbl.frame = NSRect(x: cx - w / 2, y: y, width: w, height: h)
        if lbl.superview == nil { addSubview(lbl) } else { addSubview(lbl, positioned: .above, relativeTo: nil) }
        lbl.isHidden = false
    }

    /// The outlined name label (`labelStyle: "outlined"`), made on first use.
    private var outlinedLabel: OutlinedDockLabel?

    // MARK: - Eased magnification driver

    private func startMagTimer() {
        guard magTimer == nil else { return }
        magTimer = FrameTicker(view: self) { [weak self] in self == nil ? $0.stop() : self?.magTick() }
    }

    private func stopMagTimer() {
        magTimer?.stop()
        magTimer = nil
    }

    /// Set the magnification target; restart the timed ramp from the current phase so the
    /// ease finishes cleanly (no exponential tail/creep).
    private func setMagTarget(_ target: CGFloat) {
        guard target != magPhaseTarget else { return }
        magPhaseTarget = target
        magRampStart = CACurrentMediaTime()
        magRampFromPhase = magPhase
    }

    /// Duration-based ease-out so the phase REACHES the target in a fixed time and flattens
    /// at the end (the icons settle without a late "nudge"). Bar + icons use the same phase.
    private func magTick() {
        // With Reduce Motion the magnification follows at once, with no ease of its own.
        let duration: CFTimeInterval = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.001 : 0.18
        let t = min(1.0, max(0.0, (CACurrentMediaTime() - magRampStart) / duration))
        let u = 1.0 - t
        let e = CGFloat(1.0 - u * u * u)   // cubic ease-out: very gentle finish, exact at t=1

        // Ramp OUT: interpolate the captured magnified frames → the true rest frames (and the
        // bar with them) so it lands EXACTLY on the rest layout — no settle wobble.
        if magPhaseTarget < 0.5 {
            // From the phase it turned at, so a quick return starts from the size on screen.
            magPhase = magRampFromPhase * (1.0 - e)
            if magExitFrames.count == itemViews.count, magRestFrames.count == itemViews.count {
                for (i, item) in itemViews.enumerated() {
                    item.frame = Self.lerpRect(magExitFrames[i], magRestFrames[i], e)
                }
                magnifiedDockBarRect = Self.lerpRect(magExitBar, dockBarRect, e)
                blendSlide()
                placeSeparators()
                needsDisplay = true
            }
            if t >= 1.0 {
                stopMagTimer()
                resetMagnification()   // endpoint == the interpolation target, so no jump
            }
            return
        }

        // Ramp IN: phase-scaled magnification (bar + icons from the same phase).
        magPhase = magRampFromPhase + (magPhaseTarget - magRampFromPhase) * e
        if t >= 1.0 {
            magPhase = 1.0
            applyMagnification(at: magTargetPoint)   // steady; mouseMoved drives follow
            stopMagTimer()
            return
        }
        applyMagnification(at: magTargetPoint)
    }

    private static func lerpRect(_ a: NSRect, _ b: NSRect, _ f: CGFloat) -> NSRect {
        NSRect(x: a.minX + (b.minX - a.minX) * f,
               y: a.minY + (b.minY - a.minY) * f,
               width: a.width + (b.width - a.width) * f,
               height: a.height + (b.height - a.height) * f)
    }

    /// The row changed under a pointer resting on the dock (a window tile clicked away): the
    /// magnification is laid out for the row as it is now, not left at the old width until
    /// the pointer moves off.
    private func remagnifyInPlace() {
        guard hasMagnification, magPhase > 0, let win = window else { return }
        magnifiedDockBarRect = nil
        magRestFrames = itemViews.map { $0.frame }   // the new row's rest, for the ease out later
        let local = convert(win.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        // The same places that start a magnification hold it, not the window's transparent room.
        if isWithinMagnificationRegion(local) { magTargetPoint = local; applyMagnification(at: local) } else { endMagnificationOnExit() }
        needsDisplay = true
    }

    /// The icons and the bar in screen points, to slide from once the window has resized.
    private func screenFrames() -> (items: [String: NSRect], bar: NSRect)? {
        guard let win = window else { return nil }
        func screen(_ r: NSRect) -> NSRect { win.convertToScreen(convert(r, to: nil)) }
        return (Dictionary(itemViews.map { ($0.bundleID, screen($0.frame)) }, uniquingKeysWith: { a, _ in a }), screen(currentBarRect))
    }

    /// A window tile came or went: the other icons slide over from where they stood, a new
    /// tile grows out of the dock's edge at its spot and the bar follows, as Mac OS X's Dock
    /// closed and opened the gap, instead of the row jumping. The slide sits on top of whatever
    /// lays the row out meanwhile, so it goes on while the magnification follows the pointer.
    private var slide: (views: [DockItemView], from: [NSRect], fromBar: NSRect, rest: [NSRect], start: CFTimeInterval)?
    private var slideTimer: FrameTicker?
    /// Where the row's layout puts each sliding icon, before the slide pulls it back.
    private var slideLayout: [ObjectIdentifier: NSRect] = [:]
    private func slide(from before: (items: [String: NSRect], bar: NSRect)?) {
        slide = nil
        guard let before, let win = window, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        func local(_ r: NSRect) -> NSRect { convert(win.convertFromScreen(r), from: nil) }
        let views = itemViews
        let from = views.map { v -> NSRect in
            if let r = before.items[v.bundleID] { return local(r) }
            let t = v.frame   // new: from the edge the dock stands on
            switch (isVertical, dockPosition) {
            case (true, "right"): return NSRect(x: t.maxX, y: t.midY, width: 0, height: 0)
            case (true, _): return NSRect(x: t.minX, y: t.midY, width: 0, height: 0)
            default: return NSRect(x: t.midX, y: t.minY, width: 0, height: 0)
            }
        }
        let rest = magPhase > 0 && magRestFrames.count == views.count ? magRestFrames : views.map(\.frame)
        slide = (views, from, local(before.bar), rest, CACurrentMediaTime())
        blendSlide()   // the first frame before anything is drawn at the new places
        placeSeparators()
        guard slideTimer == nil else { return }
        slideTimer = FrameTicker(view: self) { [weak self] timer in
            guard let self, let s = self.slide else { timer.stop(); self?.slideTimer = nil; return }
            // A running magnification ramp lays the row out and blends on its own ticks.
            guard self.magTimer == nil else { return }
            if self.magPhase > 0 { self.applyMagnification(at: self.magTargetPoint) } else {
                if self.itemViews == s.views { for (v, r) in zip(s.views, s.rest) { v.frame = r } }
                self.magnifiedDockBarRect = nil
                self.blendSlide()
                self.placeSeparators()
            }
        }
    }

    /// Right after the row was laid out: pulls it back toward where it stood when the row
    /// changed, the less the further the slide has gone (the magnification's ease-out, 0.25 s).
    private func blendSlide() {
        guard let s = slide else { return }
        let p = min(1, (CACurrentMediaTime() - s.start) / 0.25)
        guard itemViews == s.views, p < 1 else { slide = nil; slideLayout = [:]; return }   // done, or rebuilt meanwhile
        let u = 1 - p, e = CGFloat(1 - u * u * u)
        for (i, v) in s.views.enumerated() {
            slideLayout[ObjectIdentifier(v)] = v.frame
            v.frame = Self.lerpRect(s.from[i], v.frame, e)
        }
        magnifiedDockBarRect = Self.lerpRect(s.fromBar, magnifiedDockBarRect ?? dockBarRect, e)
        needsDisplay = true
    }

    /// Each divider halfway between the two icons it stands between, as they stand now: through
    /// a magnification, its ease back and a slide alike, so none is left behind.
    private func placeSeparators() {
        guard !isWindowsTaskbar, !isControlStrip, restTiles.count == itemViews.count, itemViews.count > 1 else { return }
        for i in 1..<itemViews.count {
            guard let sep = restTiles[i].separator else { continue }
            let a = itemViews[i - 1].frame, b = itemViews[i].frame
            if isVertical {
                let y = (a.minY + b.maxY) / 2
                if sep == .transients { separatorY = y } else { trashSeparatorY = y }
            } else {
                let x = (a.maxX + b.minX) / 2
                if sep == .transients { separatorX = x } else { trashSeparatorX = x }
            }
        }
    }

    private func resetMagnification() {
        hoverLabel?.isHidden = true; outlinedLabel?.isHidden = true
        for item in itemViews {
            item.resetMagnification()
        }
        magnifiedDockBarRect = nil
        // Both axes now resize icon FRAMES during magnification, so restore the
        // resting layout when the pointer leaves.
        relayoutItems()
        needsDisplay = true
    }

    // MARK: - Start Button

    /// Longhorn's flag, drawn at screen resolution over start_slate.png (imageres 1156 with its flag
    /// taken out): 1156's flag is 13 pixels, three times blown up it was a blur. Panes and colours are
    /// measured off 1156 in its 74 × 23 pixels (y down): each pane a quad with its light stripe; hover
    /// lightens it 18 % towards white and pressed darkens it to 75 %, as 1157 and 1158 do.
    static func drawSlateFlag(in r: NSRect, hover: Bool, pressed: Bool) {
        let sx = r.width / 74, sy = r.height / 23
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.minX + x * sx, y: r.maxY - y * sy) }
        func tone(_ hex: String) -> NSColor {
            let c = NSColor.fromHex(hex)
            return pressed ? (c.shadow(withLevel: 0.25) ?? c) : hover ? (c.blended(withFraction: 0.18, of: .white) ?? c) : c
        }
        // corners TL, TR, BR, BL; colours left, stripe, right; where the stripe sits
        let panes: [([(CGFloat, CGFloat)], [String], CGFloat)] = [
            ([(32.0, 4.4), (37.2, 4.2), (37.0, 9.0), (31.3, 9.1)], ["FA8424", "FDAB4C", "D94E14"], 0.45),   // red
            ([(38.1, 6.4), (43.1, 6.6), (42.6, 11.0), (37.7, 10.9)], ["6A9A0A", "A3FA0A", "7FB625"], 0.70), // green
            ([(31.0, 10.3), (36.1, 10.4), (35.5, 15.0), (29.8, 15.0)], ["5C86FE", "A3BAFE", "3D56E1"], 0.55), // blue
            ([(37.0, 12.4), (42.0, 12.5), (41.1, 16.8), (36.2, 16.7)], ["D9AB08", "FEE212", "D6BC12"], 0.60), // yellow
        ]
        let paths = panes.map { q, _, _ -> NSBezierPath in
            let path = NSBezierPath()
            path.move(to: pt(q[0].0, q[0].1))
            for p in q.dropFirst() { path.line(to: pt(p.0, p.1)) }
            path.close()
            return path
        }
        // 1156's dark rim below and right of each pane: a solid fill casts it (a gradient's clip would cut it off)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowOffset = NSSize(width: 0.4 * sx, height: -0.6 * sy)
        shadow.shadowBlurRadius = 0.9 * sy
        shadow.set()
        for (path, pane) in zip(paths, panes) { tone(pane.1[1]).setFill(); path.fill() }
        NSGraphicsContext.restoreGraphicsState()
        for (path, pane) in zip(paths, panes) {
            NSGradient(colors: pane.1.map(tone), atLocations: [0, pane.2, 1], colorSpace: .sRGB)?.draw(in: path, angle: 0)
        }
    }

    private func loadStartButtonIcon() {
        guard startButtonIcon == nil,
              let url = ThemeManager.shared.activeTheme?.startButtonIconURL() else { return }
        startButtonIcon = NSImage(contentsOf: url)
    }

    private func loadStartButtonImages() {
        guard startButtonImages == nil,
              let url = ThemeManager.shared.activeTheme?.startButtonImageURL(),
              let sheet = NSImage(contentsOf: url) else { return }

        // Sprite sheet has 3 states stacked vertically: normal, hover, pressed
        let sheetSize = sheet.size
        let sliceHeight = sheetSize.height / 3.0
        let sliceSize = NSSize(width: sheetSize.width, height: sliceHeight)

        func slice(at index: Int) -> NSImage {
            let img = NSImage(size: sliceSize)
            img.lockFocus()
            // In image coordinates, y=0 is bottom. State 0 (normal) is top of sheet.
            let srcY = sheetSize.height - sliceHeight * CGFloat(index + 1)
            sheet.draw(in: NSRect(origin: .zero, size: sliceSize),
                       from: NSRect(x: 0, y: srcY, width: sheetSize.width, height: sliceHeight),
                       operation: .copy, fraction: 1.0)
            img.unlockFocus()
            return img
        }

        startButtonImages = (normal: slice(at: 0), hover: slice(at: 1), pressed: slice(at: 2))
    }

    /// Open a System Settings pane by its extension id (e.g. Network / Sound).
    private func openSettingsPane(_ id: String) {
        if let url = URL(string: "x-apple.systempreferences:\(id)") { NSWorkspace.shared.open(url) }
    }

    /// Tint an SF Symbol to a flat colour (SF Symbols draw as templates that `draw(in:)` won't tint).
    private func tintedSymbol(_ name: String, color: NSColor, pointSize: CGFloat, value: Double? = nil) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        let artwork = value.flatMap { NSImage(systemSymbolName: name, variableValue: $0, accessibilityDescription: nil) }
            ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
        guard let base = artwork?.withSymbolConfiguration(cfg) else { return nil }
        let img = NSImage(size: base.size)
        img.lockFocus()
        base.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        NSRect(origin: .zero, size: base.size).fill(using: .sourceAtop)
        img.unlockFocus()
        return img
    }

    /// Windows 7 Aero notification area: flat glass tray with a "show hidden icons" up-chevron,
    /// small network + volume glyphs, and a two-line time/date clock in dark ink.
    /// The Show Desktop strip: a groove on its left, glass that lights up under the pointer.
    private func drawWin7PeekStrip() {
        guard !peekFrame.isEmpty else { return }
        let r = peekFrame
        NSColor(white: 0, alpha: 0.35).setFill()
        NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
        NSColor(white: 1, alpha: 0.35).setFill()
        NSRect(x: r.minX + 1, y: r.minY, width: 1, height: r.height).fill()
        let glass = NSGradient(starting: NSColor(white: 1, alpha: peekHovered ? 0.45 : 0.18),
                               ending: NSColor(white: 1, alpha: peekHovered ? 0.15 : 0.04))
        glass?.draw(in: NSRect(x: r.minX + 2, y: r.minY + 1, width: r.width - 3, height: r.height - 2), angle: 90)
        NSColor(white: 1, alpha: peekHovered ? 0.7 : 0.3).setStroke()
        NSBezierPath(rect: NSRect(x: r.minX + 2.5, y: r.minY + 1.5, width: r.width - 4, height: r.height - 3)).stroke()
    }

    /// The disk's menu above its cell, in the classic menu (H10).
    private func showDiskMenu() {
        let panel = StartMenuPanel()
        panel.title = "IDE Hard Disk"
        overflowPanel = panel
        var anchor = trayDiskFrame
        anchor.size.height = max(anchor.height, dockBarRect.maxY - anchor.minY)
        panel.showTaskOverflow(items: P120Windows.shared.menu, anchor: anchor, in: self)
    }

    #if DEBUG
    func showDiskMenuForQA() { if !trayDiskFrame.isEmpty { showDiskMenu() } }
    #endif

    private func updateTrayDiskTip() {
        if let tag = trayDiskTip { removeToolTip(tag); trayDiskTip = nil }
        if !trayDiskFrame.isEmpty { trayDiskTip = addToolTip(trayDiskFrame, owner: trayDiskTipText, userData: nil) }
        aquaTips.forEach { removeToolTip($0.tag) }
        aquaTips = aquaUnit == nil ? [] : (aquaTray.map { ($0.frame, aquaTrayLabel($0.role)) }
            + [(clockButtonFrame, DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .none))]).map { frame, text in
                let text = text as NSString
                return (addToolTip(frame, owner: text, userData: nil), text)
            }
    }

    /// Vista's and 7's notification area from their own pictures: aero.msstyles' chevron, then the
    /// network, the speaker and the battery at 16 px, on whole pixels.
    private func drawAeroTray(_ profile: String, more: NSImage, clockFrame: NSRect) {
        let status = MenuHardwareStatus.current
        let u = vistaUnit ?? 1, gap = 6 * u
        func place(_ img: NSImage, at x: CGFloat) -> NSRect {
            let size = NSSize(width: img.size.width * u, height: img.size.height * u)
            if u != 1 {   // Vista's bar at another size: the picture grows with it, on device pixels
                let r = VistaTaskbar.snap(NSRect(x: x, y: clockFrame.midY - size.height / 2, width: size.width, height: size.height), scale: window?.backingScaleFactor ?? 2)
                img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
                return r
            }
            let r = NSRect(x: x.rounded(), y: (clockFrame.midY - size.height / 2).rounded(), width: size.width, height: size.height)
            drawTrayArt(img, in: r)
            return r
        }
        var x = place(more, at: clockFrame.minX + 4 * u).maxX + gap
        win7NetFrame = .zero; win7VolFrame = .zero; trayBatteryFrame = .zero
        if let net = TrayArt.network(profile, status) { win7NetFrame = place(net, at: x); x = win7NetFrame.maxX + gap }
        if let vol = TrayArt.speaker(profile, level: status.volume, muted: status.muted) { win7VolFrame = place(vol, at: x); x = win7VolFrame.maxX + gap }
        if let f = status.battery, let bat = TrayArt.battery(profile, fraction: f, charging: status.charging) { trayBatteryFrame = place(bat, at: x) }
    }

    /// Vista's tray: the arrow, its 16 px pictures 6 apart and the one-line clock 8 from the edge.
    private func vistaTrayWidth(_ u: CGFloat) -> CGFloat {
        let pictures: CGFloat = MenuHardwareStatus.current.battery == nil ? 2 : 3
        let time = (clockString as NSString).size(withAttributes: [.font: VistaTaskbar.font(VistaTaskbar.font * u)]).width
        return (4 + 16 + 6 + pictures * (VistaTaskbar.icon + 6) + 4 + 8) * u + ceil(time)
    }

    private func drawTrayArt(_ image: NSImage, in rect: NSRect) {
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.none])
    }

    private func drawTrayPixels(_ rows: [String], in rect: NSRect) {
        StripArt.image(rows).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.none])
    }

    private func drawWin7Systray(clockFrame: NSRect, scale: CGFloat, theme: DockThemeConfig) {
        let vista = RetroFrameTheme.isVista   // black glass: the time on one line
        let ink = NSColor.white   // 7 too: light glyphs and clock on its blue glass (Lastenheft 38, W06)
        NSColor(white: 1, alpha: 0.30).setStroke()
        let sep = NSBezierPath()
        sep.move(to: NSPoint(x: clockFrame.minX + 0.5, y: clockFrame.minY + 5))
        sep.line(to: NSPoint(x: clockFrame.minX + 0.5, y: clockFrame.maxY - 5))
        sep.lineWidth = 1; sep.stroke()

        let cy = clockFrame.midY
        if let profile = TrayArt.current, let more = TrayArt.more(profile) {   // 64a W08a: the originals
            drawAeroTray(profile, more: more, clockFrame: clockFrame)
        } else {
        var x = clockFrame.minX + 9
        // "Show hidden icons" up-chevron
        let chev = NSBezierPath()
        chev.move(to: NSPoint(x: x, y: cy - 2.5)); chev.line(to: NSPoint(x: x + 4, y: cy + 2.5)); chev.line(to: NSPoint(x: x + 8, y: cy - 2.5))
        chev.lineWidth = 1.6; chev.lineCapStyle = .round; chev.lineJoinStyle = .round; ink.setStroke(); chev.stroke()
        x += 8 + 9
        // Network + volume glyphs (clickable → Network / Sound settings)
        win7NetFrame = .zero; win7VolFrame = .zero
        let status = MenuHardwareStatus.current
        let wireless = status.usesWiFi
        let network = status.route == nil ? "network.slash" : (wireless ? "cellularbars" : "display")
        var symbols = [network, status.speakerGlyph]
        trayBatteryFrame = .zero
        if status.battery != nil { symbols.append(status.batteryGlyph) }
        for (idx, name) in symbols.enumerated() {
            if let g = tintedSymbol(name, color: ink, pointSize: 12, value: idx == 0 && wireless ? status.wifiStrength : nil) {
                let r = NSRect(x: x, y: cy - g.size.height / 2, width: g.size.width, height: g.size.height)
                g.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
                switch idx {
                case 0: win7NetFrame = r
                case 1: win7VolFrame = r
                default: trayBatteryFrame = r
                }
                x += g.size.width + 6
            }
        }
        }
        if vista {
            let u = vistaUnit ?? 1
            let f = VistaTaskbar.font(VistaTaskbar.font * u)
            var a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: ink]
            a[.shadow] = AeroLook.current.map { _ in AeroLook.trayShadow }
            let sz = (clockString as NSString).size(withAttributes: a)
            (clockString as NSString).draw(at: NSPoint(x: clockFrame.maxX - 8 * u - sz.width, y: cy - sz.height / 2), withAttributes: a)
            return
        }
        // Two-line time / date clock, right-aligned, the date in the Mac's own order (05.06.2012 in German).
        let df = DateFormatter(); df.dateFormat = DateFormatter.dateFormat(fromTemplate: "ddMMyyyy", options: 0, locale: .current) ?? "M/d/yyyy"
        let dateStr = df.string(from: Date())
        let timeFont = NSFont.systemFont(ofSize: max(10, theme.dock.iconSize * scale * 0.34))
        let dateFont = NSFont.systemFont(ofSize: max(9, theme.dock.iconSize * scale * 0.30))
        var tAttr: [NSAttributedString.Key: Any] = [.font: timeFont, .foregroundColor: ink]
        var dAttr: [NSAttributedString.Key: Any] = [.font: dateFont, .foregroundColor: ink]
        if AeroLook.current != nil { tAttr[.shadow] = AeroLook.trayShadow; dAttr[.shadow] = AeroLook.trayShadow }
        let tW = (clockString as NSString).size(withAttributes: tAttr).width
        let dW = (dateStr as NSString).size(withAttributes: dAttr).width
        let rx = clockFrame.maxX - 8
        (clockString as NSString).draw(at: NSPoint(x: rx - tW, y: cy + 0.5), withAttributes: tAttr)
        (dateStr as NSString).draw(at: NSPoint(x: rx - dW, y: cy - dateFont.pointSize - 1.5), withAttributes: dAttr)
    }

    private func showStartMenu() {
        let theme = ThemeManager.shared.activeTheme
        let isXP = theme?.config.isXPStartMenu == true

        if RetroFrameTheme.key() == "win7" {
            showWin7StartMenu()          // Win7 is also isXPStartMenu — check it first
        } else if isXP {
            showXPStartMenu()
        } else {
            // Defer to the next runloop tick so the opening click fully completes before
            // the panel's dismiss monitors are installed (fixes OS/2 needing two clicks).
            DispatchQueue.main.async { [weak self] in
                self?.showClassicStartMenu()
                self?.needsDisplay = true   // only now is the menu up, and Start drawn pressed
            }
        }
    }

    private func showXPStartMenu() {
        typealias MI = StartMenuPanel.MenuItem

        // Left column: pinned apps from dock (max 6, like original XP)
        let xpIconSize: CGFloat = 32
        var leftItems: [MI] = []
        for app in AppManager.shared.apps.prefix(6) {
            let bid = app.bundleID
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let name = ExplorerController.name(for: bid) ?? FileManager.default.displayName(atPath: appURL.path)
                    .replacingOccurrences(of: ".app", with: "")
                let icon = ThemeManager.shared.icon(for: bid, size: xpIconSize)
                leftItems.append(MI(title: name, icon: icon, action: {
                    AppLauncher.launchOrActivate(bundleID: bid)
                }, bundleID: bid))
            }
        }

        // Ferramp (Winamp clone) — pinned in XP start menu (if enabled in theme settings)
        if AppSettings.shared.winampEnabled {
            if !leftItems.isEmpty {
                leftItems.append(MI(separator: true))
            }
            let reampXPIcon: NSImage? = {
                guard let themeBundle = ThemeManager.shared.activeTheme else { return nil }
                guard let url = themeBundle.iconResource("reamp.png"), let img = NSImage(contentsOf: url) else { return nil }
                img.size = NSSize(width: xpIconSize, height: xpIconSize)
                return img
            }()
            leftItems.append(MI(title: "Ferramp", icon: reampXPIcon, action: {
                Ferramp.openOrOffer()
            }))
        }

        // (The real XP Start menu lists pinned/frequent programs only — running apps live on
        // the taskbar, not here, so they are intentionally NOT injected into the left column.)

        // Right column: system locations with authentic XP icons
        let xpIcon = { (filename: String) -> NSImage? in
            guard let themeBundle = ThemeManager.shared.activeTheme else { return nil }
            return themeBundle.iconResource(filename).flatMap { XPAqua.icon(contentsOf: $0) }
        }

        var rightItems: [MI] = [
            MI(title: "My Documents", icon: xpIcon("xp_documents.png"), action: {
                DesktopLauncher.openFolder(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
            }, isBold: true),
            MI(title: "My Recent Documents", icon: xpIcon("xp_recent.png"), action: {
                DockView.openRecentDocuments()
            }),
            MI(title: "My Pictures", icon: xpIcon("xp_pictures.png"), action: {
                DesktopLauncher.openFolder(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures"))
            }),
            MI(title: "My Music", icon: xpIcon("xp_music.png"), submenuItems: Self.musicStreams(icon: xpIcon("xp_music.png"))),
            MI(title: "My Computer", icon: xpIcon("xp_mycomputer.png"), action: {
                DesktopLauncher.openFolder(URL(fileURLWithPath: "/"))
            }, isBold: true),
            MI(separator: true),
            MI(title: "Control Panel", icon: xpIcon("xp_controlpanel.png"), action: {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)
            }),
            MI(title: "RetroMac Settings", icon: xpIcon("xp_controlpanel.png"), action: {
                NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil)
            }),
            MI(separator: true),
            MI(title: "Search", icon: xpIcon("xp_search.png"), action: {
                SpotlightMenuController.shared.show()   // RetroMac's search field (Tiger's look; XP's dog is not built)
            }),
            MI(title: "Help and Support", icon: xpIcon("xp_help.png"), action: {
                if let url = URL(string: "https://support.microsoft.com/windows") { NSWorkspace.shared.open(url) }
            }),
            MI(title: "Run…", icon: xpIcon("xp_run.png"), action: { RunDialogController.shared.show() }),
        ]
        if RetroFrameTheme.isLonghorn {
            leftItems = Self.longhornPinned(leftItems)
            rightItems = Self.longhornPlaces(xpIcon)
        }
        if XPBeOS.isOn { rightItems = Self.beColumn(rightItems, icon: xpIcon) }
        else if XPAqua.isOn { (leftItems, rightItems) = Self.aquaColumns(programs: leftItems, places: rightItems, icon: xpIcon) }
        else if TaskManagerController.wanted,   // XP's Task Manager, under its Control Panel entries
           let at = rightItems.firstIndex(where: { $0.title == "RetroMac Settings" }) {
            rightItems.insert(MI(title: "Task Manager", icon: xpIcon("xp_taskmgr.png"), action: {
                TaskManagerController.shared.show()   // also Ctrl+Option+Delete
            }), at: at + 1)
        }

        let data = StartMenuPanel.XPMenuData(
            leftItems: leftItems,
            rightItems: rightItems,
            allProgramsItems: startMenuProgramItems(),
            allProgramsAction: {
                // Fallback only: with a Programs list present, the row opens the flyout instead.
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
            },
            logOffAction: { SessionCommand.logOff.runFromStartMenu(xp: !RetroFrameTheme.isLonghorn) },
            shutDownAction: { SessionCommand.shutDown.runFromStartMenu(xp: !RetroFrameTheme.isLonghorn) },
            userName: NSFullUserName(),
            logOffIcon: xpIcon(RetroFrameTheme.isLonghorn ? "lh_logoff.png" : "xp_logoff.png"),
            shutDownIcon: xpIcon(RetroFrameTheme.isLonghorn ? "lh_shutdown.png" : "xp_shutdown.png")
        )

        let panel = StartMenuPanel()
        startMenuPanel = panel
        panel.onClose = { [weak self] in self?.needsDisplay = true }
        // Longhorn's menu stands right on the taskbar (Maik's 4051 screenshot), XP's 2 pt above.
        let pt = NSPoint(x: startButtonFrame.minX, y: startButtonFrame.maxY + (RetroFrameTheme.isLonghorn ? 0 : 2))
        if XPAqua.isOn {
            panel.showXPAqua(data: data, at: NSPoint(x: startButtonFrame.minX, y: startButtonFrame.maxY), in: self, startButtonRect: startButtonFrame)
            return
        }
        panel.showXP(data: data, at: pt, in: self, startButtonRect: startButtonFrame)
    }

    /// Windows XP · Aqua's columns (Icons/Start.png): the programs, then RetroMac's own three; the
    /// places, then the Mac's settings. Every row of XP's menu is there, in the theme's order.
    private static func aquaColumns(programs: [StartMenuPanel.MenuItem], places: [StartMenuPanel.MenuItem],
                                    icon: (String) -> NSImage?) -> (left: [StartMenuPanel.MenuItem], right: [StartMenuPanel.MenuItem]) {
        typealias MI = StartMenuPanel.MenuItem
        func xp(_ title: String, as name: String? = nil) -> [MI] {
            places.filter { $0.title == title }.map { p in
                MI(title: name ?? p.title, icon: p.icon, action: p.action, submenuItems: p.submenuItems)
            }
        }
        let rule = [MI(separator: true)]
        let left = programs + (programs.isEmpty ? [] : rule) + xp("RetroMac Settings")
            + [MI(title: "Task Manager", icon: icon("task-manager.png"), action: { TaskManagerController.shared.show() })] + xp("Help and Support")
        let right = xp("My Computer") + xp("My Documents") + xp("My Recent Documents") + xp("My Pictures") + xp("My Music")
            + [MI(title: "Shared Documents", icon: icon("shared.png"), action: { DesktopLauncher.openFolder(URL(fileURLWithPath: "/Users/Shared")) })]
            + rule + xp("Control Panel")
            + [MI(title: "Printers and Faxes", icon: icon("retro-printer.png"), action: { XPAqua.openPane("com.apple.Print-Scan-Settings.extension") }),
               MI(title: "Network", icon: icon("network.png"), action: { XPAqua.openPane("com.apple.Network-Settings.extension") })]
            + rule + xp("Search", as: "Search…") + xp("Run…")
        return (left, right)
    }

    /// Windows XP · BeOS' grey column: XP's places and commands under one rule, in XP's order.
    private static func beColumn(_ xp: [StartMenuPanel.MenuItem], icon: (String) -> NSImage?) -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        var rows: [MI] = xp.filter { !$0.isSeparator }.map { p in
            MI(title: p.title, icon: p.title == "RetroMac Settings" ? icon("settings.png") : p.icon, action: p.action, submenuItems: p.submenuItems)
        }
        if let at = rows.firstIndex(where: { $0.title == "RetroMac Settings" }) {
            rows.insert(MI(title: "Task Manager", icon: icon("task-manager.png"), action: { TaskManagerController.shared.show() }), at: at + 1)
        }
        if let at = rows.firstIndex(where: { $0.title == "Control Panel" }) { rows.insert(MI(separator: true), at: at) }
        return rows
    }

    /// My Music in the Start menus: the TV bookmarks, each opening its stream in the stream window,
    /// and the Music folder itself after them.
    static func musicStreams(icon: NSImage?) -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        var items = AppSettings.shared.tvBookmarks.map { b -> MI in
            let id = b.id.uuidString
            return MI(title: b.name, icon: icon, action: { NotificationCenter.default.post(name: .init("openTVBookmark"), object: id) })
        }
        if !items.isEmpty { items.append(MI(separator: true)) }
        items.append(MI(title: "Open Music Folder", icon: icon, action: {
            DesktopLauncher.openFolder(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music"))
        }))
        return items
    }

    /// Longhorn 4051's left column: Internet and E-mail on top with the role in bold over the
    /// real program (the default browser and mail app), a rule, then the pinned apps.
    private static func longhornPinned(_ pinned: [StartMenuPanel.MenuItem]) -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        func role(_ title: String, _ scheme: String) -> MI? {
            guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: scheme)!),
                  let bid = Bundle(url: app)?.bundleIdentifier else { return nil }
            var item = MI(title: title, icon: ThemeManager.shared.icon(for: bid, size: 32),
                          action: { AppLauncher.launchOrActivate(bundleID: bid) }, isBold: true, bundleID: bid)
            item.subtitle = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            return item
        }
        let top = [role("Internet", "https://"), role("E-mail", "mailto:")].compactMap { $0 }
        let ids = Set(top.compactMap(\.bundleID))
        let rest = pinned.filter { $0.isSeparator || !ids.contains($0.bundleID ?? "") }
        return top + (top.isEmpty || rest.isEmpty ? [] : [MI(separator: true)]) + rest
    }

    /// Longhorn 4051's right column, as its Start menu listed it, each on a real Mac target.
    private static func longhornPlaces(_ icon: (String) -> NSImage?) -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        let home = FileManager.default.homeDirectoryForCurrentUser
        func folder(_ u: URL) -> () -> Void { { DesktopLauncher.openFolder(u) } }
        func pane(_ id: String) -> () -> Void { { if let u = URL(string: "x-apple.systempreferences:" + id) { NSWorkspace.shared.open(u) } } }
        func app(_ path: String) -> () -> Void { { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init()) } }
        var items = [
            MI(title: "Documents", icon: icon("lh_documents.png"), action: folder(home.appendingPathComponent("Documents")), isBold: true),
            MI(title: "My Documents", icon: icon("lh_documents.png"), action: folder(home), isBold: true),
            MI(title: "Recent Items", icon: icon("lh_recent.png"), action: { DockView.openRecentDocuments() }, isBold: true),
            MI(title: "Photos and Videos", icon: icon("lh_photos.png"), action: folder(home.appendingPathComponent("Pictures")), isBold: true),
            MI(title: "Contacts", icon: icon("lh_contacts.png"), action: app("/System/Applications/Contacts.app"), isBold: true),
            MI(title: "Games", icon: icon("lh_games.png"), action: { GameLibraryWindowController.shared.show(tab: .games) }, isBold: true),
            MI(title: "Music", icon: icon("lh_music.png"), submenuItems: Self.musicStreams(icon: icon("lh_music.png")), isBold: true),
            MI(title: "Computer", icon: icon("lh_computer.png"), action: folder(URL(fileURLWithPath: "/")), isBold: true),
            MI(separator: true),
            MI(title: "Control Panel", icon: icon("lh_controlpanel.png"), action: pane("")),
            MI(title: "Set Program Access and Defaults", icon: icon("lh_programaccess.png"), action: pane("com.apple.Desktop-Settings.extension")),
            MI(title: "Printers and Faxes", icon: icon("lh_printers.png"), action: pane("com.apple.Print-Scan-Settings.extension")),
            MI(title: "Hardware and Devices", icon: icon("lh_hardware.png"), action: app("/System/Applications/Utilities/System Information.app")),
            MI(separator: true),
            MI(title: "Help and Support", icon: icon("lh_help.png"), action: { if let u = URL(string: "https://support.apple.com") { NSWorkspace.shared.open(u) } }),
            MI(title: "Search", icon: icon("lh_search.png"), action: { SpotlightMenuController.shared.show() }),
            MI(title: "Run…", icon: icon("lh_run.png"), action: { RunDialogController.shared.show() }),
        ]
        // The Sidebar can be closed from its own menu; here it comes back.
        if SidebarController.shared.isAvailable {
            items.insert(MI(title: SidebarController.shared.isShown ? "Close Sidebar" : "Sidebar", icon: icon("lh_folder.png"),
                            action: { SidebarController.shared.toggle() }), at: 13)
        }
        return items
    }

    /// Windows 7 Aero two-column menu: pinned programs (left, with icons) + text-only places
    /// (right), avatar from the macOS account picture, All Programs, search, and Shut down.
    private func showWin7StartMenu() {
        typealias MI = StartMenuPanel.MenuItem
        let home = FileManager.default.homeDirectoryForCurrentUser

        func program(_ bid: String) -> MI? {
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { return nil }
            let name = ExplorerController.name(for: bid) ?? FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
            let icon = ThemeManager.shared.icon(for: bid, size: 32)
            return MI(title: name, icon: icon, action: { AppLauncher.launchOrActivate(bundleID: bid) }, bundleID: bid)
        }
        let dockPins = AppManager.shared.apps.filter { !$0.isFolder }.map(\.bundleID)
        var leftItems: [MI]
        if let startPins = ThemeManager.shared.activeTheme?.config.dock.startMenuPins {
            // Windows 7 (Lastenheft 38, W04): the pins, a line, then the programs the Mac opened
            // last, ten in all; none while it knows none (Lastenheft 41.7: no stand-ins passed off as use).
            let own = Bundle.main.bundleIdentifier
            var recent = AppleMenuController.sharedList("RecentApplications").compactMap { Bundle(path: $0.path)?.bundleIdentifier }
            if recent.isEmpty { recent = Win7StartMenu.lastUsedApps() }
            recent.removeAll { $0 == own || $0.hasPrefix("com.retromac.") }
            let installed = { (ids: [String]) in ids.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } }
            let col = Win7StartMenu.leftColumn(pins: installed(startPins), recent: installed(recent), limit: RetroFrameTheme.isVista ? VistaStartMenu.rows : 10)
            leftItems = col.pins.compactMap(program)
            if !col.frequent.isEmpty {
                if !leftItems.isEmpty { leftItems.append(MI(separator: true)) }
                leftItems += col.frequent.compactMap(program)
            }
        } else {
            leftItems = dockPins.prefix(10).compactMap(program)
        }

        // Right: places (text only — Win7's right column has no icons).
        func open(_ url: URL) -> () -> Void { { DesktopLauncher.openFolder(url) } }
        func settings(_ s: String) -> () -> Void { { if let u = URL(string: s) { NSWorkspace.shared.open(u) } } }
        var rightItems: [MI] = [
            MI(title: "Documents", action: open(home.appendingPathComponent("Documents"))),
            MI(title: "Pictures",  action: open(home.appendingPathComponent("Pictures"))),
            // Music as 7's "Display as a menu": the streams, then the folder (musicStreams).
            MI(title: "Music",     action: open(home.appendingPathComponent("Music")),
               submenuItems: Self.musicStreams(icon: ThemeManager.shared.icon(for: "com.apple.Music", size: 16))),
            MI(title: "Computer",  action: open(URL(fileURLWithPath: "/")), isBold: true),
            MI(title: "Control Panel", action: settings("x-apple.systempreferences:")),
            MI(title: "Devices and Printers", action: settings("x-apple.systempreferences:com.apple.preference.printfax")),
            MI(title: "Default Programs", action: { NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil) }),
            MI(title: "Help and Support", action: { if let u = URL(string: "https://support.microsoft.com/windows") { NSWorkspace.shared.open(u) } }),
        ]
        if RetroFrameTheme.isVista { rightItems = vistaPlaces() }

        let data = StartMenuPanel.XPMenuData(
            leftItems: leftItems,
            rightItems: rightItems,
            allProgramsItems: startMenuProgramItems(),
            allProgramsAction: open(URL(fileURLWithPath: "/Applications")),
            logOffAction: nil,
            shutDownAction: nil,   // the menu runs its SessionCommand
            userName: NSFullUserName(),
            logOffIcon: nil,
            shutDownIcon: nil,
            shutDownOptions: win7ShutDownOptions(),
            vista: vistaUnit.map { .init(unit: $0, orb: startButtonImages?.pressed) }
        )

        let panel = StartMenuPanel()
        startMenuPanel = panel
        panel.onClose = { [weak self] in self?.needsDisplay = true }
        // Vista's stands on the bar at the screen's edge and the orb over its foot (document 77, V05).
        let pt = vistaUnit != nil ? NSPoint(x: dockBarRect.minX, y: dockBarRect.maxY) : NSPoint(x: startButtonFrame.minX, y: startButtonFrame.maxY + 2)
        panel.showWin7(data: data, at: pt, in: self, startButtonRect: startButtonFrame)
    }

    private static let aeroGames = ["Minesweeper", "Solitaire", "3D Pinball"]

    /// RetroMac's programs, which a new Vista or 7 profile's desktop does not show (documents 77 and 78).
    private func aeroAccessories() -> StartMenuPanel.MenuItem {
        let elsewhere = ["Computer", "Documents", "Recycle Bin", "All Programs"] + Self.aeroGames
        return .init(title: "Accessories", icon: startMenuIcon("menu-programs.png") ?? startMenuIcon("vista_programs.png"),
                     submenuItems: (ThemeManager.shared.activeTheme?.baseConfig.desktopIcons ?? []).filter { !elsewhere.contains($0.name) }
                        .map { e in .init(title: e.name, icon: startMenuIcon(e.icon), action: { DesktopLauncher.launch(e) }) })
    }

    /// The theme's games, as its desktop had them.
    private func aeroGameItems() -> [StartMenuPanel.MenuItem] {
        (ThemeManager.shared.activeTheme?.baseConfig.desktopIcons ?? []).filter { Self.aeroGames.contains($0.name) }
            .map { e in .init(title: e.name, icon: startMenuIcon(e.icon), action: { DesktopLauncher.launch(e) }) }
    }

    /// Vista's right column in its own order. Each has a picture for the account's frame; the
    /// list itself shows names only.
    private func vistaPlaces() -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        let home = FileManager.default.homeDirectoryForCurrentUser
        func folder(_ u: URL) -> () -> Void { { DesktopLauncher.openFolder(u) } }
        func open(_ s: String) -> () -> Void { { if let u = URL(string: s) { NSWorkspace.shared.open(u) } } }
        func icon(_ name: String) -> NSImage? { startMenuIcon("vista_\(name).png") }
        let games = aeroGameItems() + [MI(title: "Game Library", icon: startMenuIcon("vista_programs.png"), action: { GameLibraryWindowController.shared.show(tab: .games) })]
        let documents = AppleMenuController.sharedList("RecentDocuments").prefix(15).map { d in
            MI(title: d.title, icon: NSWorkspace.shared.icon(forFile: d.path), action: { NSWorkspace.shared.open(URL(fileURLWithPath: d.path)) })
        }
        // The Mac's list is not always readable: then the last 30 days' files in a window.
        let recent = documents.isEmpty ? MI(title: "Recent Items", icon: icon("documents"), action: { DockView.openRecentDocuments() })
            : MI(title: "Recent Items", icon: icon("documents"), submenuItems: Array(documents))
        var items = [
            MI(title: NSFullUserName(), action: folder(home)),   // keeps the account picture
            MI(title: "Documents", icon: icon("documents"), action: folder(home.appendingPathComponent("Documents"))),
            MI(title: "Pictures", icon: icon("photos"), action: folder(home.appendingPathComponent("Pictures"))),
            MI(title: "Music", icon: icon("music"), submenuItems: Self.musicStreams(icon: icon("music"))),
            MI(title: "Games", icon: startMenuIcon("win7_solitaire.png"), submenuItems: games),
            recent,
            MI(title: "Computer", icon: icon("computer"), action: folder(URL(fileURLWithPath: "/"))),
            MI(title: "Network", icon: icon("explorer"), action: { ExplorerController.show(ExplorerListing.place("network")) }),
            MI(title: "Control Panel", icon: icon("controlpanel"), action: open("x-apple.systempreferences:")),
            MI(title: "Default Programs", icon: icon("programs"), action: { NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil) }),
            MI(title: "Help and Support", icon: icon("generic"), action: open("https://support.microsoft.com/windows")),
        ]
        if SidebarController.shared.isAvailable {
            items.insert(MI(title: "Windows Sidebar", icon: icon("clock"), action: { SidebarController.shared.toggle() }), at: items.count - 1)
        }
        return items
    }

    /// The arrow beside Windows 7's Shut down and Vista's lock: the other ways out, the session
    /// first, then the power. Vista's orange button sleeps, so its list ends with Shut down.
    private func win7ShutDownOptions() -> [StartMenuPanel.MenuItem] {
        let power: [SessionCommand] = RetroFrameTheme.isVista ? [.restart, .sleep, .shutDown] : [.restart, .sleep]
        return [SessionCommand.switchUser, .logOff, .lock].map(\.menuItem) + [.init(separator: true)] + power.map(\.menuItem)
    }

    /// The Programs list — every dock app, then whatever else is running, then Ferramp.
    /// Shared by all three Start menus: the classic Programs submenu and the XP and
    /// Windows 7 "All Programs" flyouts show the same list.
    /// Windows NT 4.0's program groups, each pointing at the Mac's own tool for the job:
    /// RetroMac has no NT, so Disk Administrator is Disk Utility and Event Viewer the Console.
    private func ntProgramGroups() -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        func app(_ title: String, _ bid: String, _ icon: String) -> MI? {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { return nil }
            return MI(title: title, icon: startMenuIcon(icon) ?? ThemeManager.shared.icon(for: bid, size: 20),
                      action: { NSWorkspace.shared.openApplication(at: url, configuration: .init()) })
        }
        func widget(_ title: String, _ type: String, _ icon: String) -> MI {
            MI(title: title, icon: startMenuIcon(icon), action: {
                DesktopLauncher.launch(DockThemeConfig.DesktopIconEntry(name: title, icon: icon, type: type))
            })
        }
        func web(_ title: String, _ url: String, _ w: String, _ h: String, _ icon: String) -> MI {
            MI(title: title, icon: startMenuIcon(icon), action: {
                var e = DockThemeConfig.DesktopIconEntry(name: title, icon: icon, type: "webapp")
                e.url = url; e.args = [w, h]
                DesktopLauncher.launch(e)
            })
        }
        func pane(_ title: String, _ url: String, _ icon: String) -> MI {
            MI(title: title, icon: startMenuIcon(icon), action: { if let u = URL(string: url) { NSWorkspace.shared.open(u) } })
        }
        let group = startMenuIcon("menu-programs.png")   // NT drew every program group alike
        let games: [MI] = [web("Minesweeper", "https://98.js.org/programs/minesweeper/index.html", "360", "460", "mines.png"),
                           web("Solitaire", "https://98.js.org/programs/js-solitaire/index.html", "800", "600", "solitaire.png")]
        let multimedia: [MI] = [app("CD Player", "com.apple.Music", "music.png"),
                                app("Media Player", "com.apple.QuickTimePlayerX", "menu-multimedia.png"),
                                app("Sound Recorder", "com.apple.VoiceMemos", "menu-multimedia.png"),
                                pane("Volume Control", "x-apple.systempreferences:com.apple.Sound-Settings.extension", "volume.png")].compactMap { $0 }
        let accessories: [MI] = [MI(title: "Games", icon: group, submenuItems: games),
                                 MI(title: "Multimedia", icon: group, submenuItems: multimedia),
                                 widget("Calculator", "calculator", "calculator.png"), widget("Clock", "clock", "clock.png"),
                                 app("Imaging", "com.apple.Preview", "preview.png"),
                                 widget("Notepad", "notepad", "notepadclassic.png"),
                                 web("Paint", "https://98.js.org/programs/jspaint/index.html", "920", "640", "paint98.png"),
                                 app("WordPad", "com.apple.TextEdit", "textedit.png")].compactMap { $0 }
        let admin: [MI] = [app("Backup", "com.apple.backup.launcher", "settings.png"),
                           app("Command Prompt", "com.apple.Terminal", "terminal.png"),
                           app("Disk Administrator", "com.apple.DiskUtility", "computer.png"),
                           app("Event Viewer", "com.apple.Console", "files.png"),
                           app("Performance Monitor", "com.apple.ActivityMonitor", "activitymonitor.png"),
                           pane("User Manager", "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension", "settings.png"),
                           app("Windows NT Diagnostics", "com.apple.SystemProfiler", "computer.png")].compactMap { $0 }
        // What the Mac opens at login, as NT's Startup group held what Windows started.
        var startup: [MI] = LoginItems.items().map { item in
            let icon = NSWorkspace.shared.icon(forFile: item.path); icon.size = NSSize(width: 16, height: 16)
            return MI(title: item.name, icon: icon, action: { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) })
        }
        if startup.isEmpty { startup = [MI(title: "(empty)")] }
        return [MI(title: "Accessories", icon: group, submenuItems: accessories),
                MI(title: "Administrative Tools (Common)", icon: group, submenuItems: admin),
                MI(title: "Startup", icon: group, submenuItems: startup),
                app("Command Prompt", "com.apple.Terminal", "terminal.png"),
                app("Windows NT Explorer", ExplorerController.finderBundleID, "programsfolder.png")].compactMap { $0 }
    }

    /// "All Programs": every app on the Mac in folders by kind, then the rest (AllPrograms).
    private func allProgramsItem() -> StartMenuPanel.MenuItem {
        typealias MI = StartMenuPanel.MenuItem
        let apps = AllPrograms.apps()
        func row(_ a: AllPrograms.App) -> MI {
            MI(title: a.name, icon: ThemeManager.shared.icon(for: a.bundleID, size: 20),
               action: { AppLauncher.launchOrActivate(bundleID: a.bundleID) }, bundleID: a.bundleID)
        }
        let folderIcon = startMenuIcon("menu-programs.png") ?? startMenuIcon("generic.png")
        var items: [MI] = AllPrograms.Folder.allCases.compactMap { folder in
            let inside = apps.filter { $0.folder == folder }
            return inside.isEmpty ? nil : MI(title: folder.rawValue, icon: folderIcon, submenuItems: inside.map(row))
        }
        items += apps.filter { $0.folder == nil }.map(row)
        return MI(title: "All Programs", icon: folderIcon, submenuItems: items)
    }

    private func startMenuProgramItems() -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        // A folder of its own in front of the list; everything below it stays as it was.
        var programItems: [MI] = [allProgramsItem()]
        if RetroFrameTheme.isVista || RetroFrameTheme.isSeven { programItems.append(aeroAccessories()) }
        // Vista has its games in the right column.
        if RetroFrameTheme.isSeven { programItems.append(MI(title: "Games", icon: startMenuIcon("menu-programs.png"), submenuItems: aeroGameItems())) }
        programItems.append(MI(separator: true))
        for app in AppManager.shared.apps {
            let bid = app.bundleID
            // Use the THEME-mapped icon (same as the dock), not the raw macOS app icon,
            // so the list matches whichever Windows the theme is.
            let icon = ThemeManager.shared.icon(for: bid, size: 20)
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let name = ExplorerController.name(for: bid) ?? FileManager.default.displayName(atPath: appURL.path)
                    .replacingOccurrences(of: ".app", with: "")
                programItems.append(MI(title: name, icon: icon, action: {
                    AppLauncher.launchOrActivate(bundleID: bid)
                }, bundleID: bid))
            } else {
                programItems.append(MI(title: bid, icon: icon, action: {
                    AppLauncher.launchOrActivate(bundleID: bid)
                }, bundleID: bid))
            }
        }
        let transient = runningAppsNotInDock()
        if !transient.isEmpty {
            programItems.append(MI(separator: true))
            for bid in transient {
                let icon = ThemeManager.shared.icon(for: bid, size: 20)
                if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                    let name = FileManager.default.displayName(atPath: appURL.path)
                        .replacingOccurrences(of: ".app", with: "")
                    programItems.append(MI(title: name, icon: icon, action: {
                        AppLauncher.launchOrActivate(bundleID: bid)
                    }, bundleID: bid))
                } else {
                    programItems.append(MI(title: bid, icon: icon, action: {
                        AppLauncher.launchOrActivate(bundleID: bid)
                    }, bundleID: bid))
                }
            }
        }

        // SETI@home Classic, where the Windows client ran (95 to XP).
        if ["win98", "winxp", "xpaqua", "xpbeos"].contains(RetroFrameTheme.key()), ThemeManager.shared.activeTheme?.config.dock.startMenuProfile != "gaming1999" {
            programItems.append(MI(separator: true))
            programItems.append(MI(title: "SETI@home", icon: startMenuIcon("seti.png") ?? SETIController.telescopeImage(), action: {
                SETIController.shared.showWindow()
            }))
        }

        // Ferramp (Winamp clone) — shown if enabled in theme settings
        if AppSettings.shared.winampEnabled {
            let reampIcon = startMenuIcon("reamp.png")
            let reampItem = MI(title: "Ferramp", icon: reampIcon, action: {
                Ferramp.openOrOffer()
            })
            programItems.append(MI(separator: true))
            programItems.append(reampItem)
        }
        return programItems
    }

    /// The Gaming PC's programs, as its desktop lists them: the games, the tools and the folder its
    /// owner made for the two diagnostics, then the Mac's own in a folder. They open what the desktop's do.
    private func gamingProgramItems() -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        let folder = startMenuIcon("menu-programs.png")
        let links = (ThemeManager.shared.activeTheme?.config.desktopIcons ?? []).filter(DesktopIconsController.isShortcut)
        func row(_ e: DockThemeConfig.DesktopIconEntry) -> MI {
            MI(title: e.name, icon: startMenuIcon(e.icon), action: { DesktopLauncher.launch(e) })
        }
        let dummies = [("3dfx Voodoo2", "3dfx.png"), ("DirectX Diagnostic Tool", "dxdiag.png")]
            .map { row(DockThemeConfig.DesktopIconEntry(name: $0.0, icon: $0.1, type: "shortcut")) }
        return [MI(title: "Games", icon: folder, submenuItems: links.filter { $0.gridX == 1 }.map(row)),
                MI(title: "Diagnostics", icon: folder, submenuItems: links.filter { $0.type == "sandra" }.map(row) + dummies),
                MI(title: "Programs on This Mac", icon: folder, submenuItems: startMenuProgramItems()),
                MI(separator: true)] + links.filter { $0.gridX == 2 && $0.type != "sandra" }.map(row)
    }

    private func showClassicStartMenu() {
        typealias MI = StartMenuPanel.MenuItem

        // Win98 start-menu icon loader (mirrors the XP `xpIcon` pattern): loads a
        // 16px glyph from the active theme's icons directory.
        let win98Icon = { (filename: String) -> NSImage? in
            self.startMenuIcon(filename)
        }

        let config = ThemeManager.shared.activeTheme?.config
        let profile = config?.dock.startMenuProfile
        let programItems = profile == "gaming1999" ? gamingProgramItems() : profile == "nt4" ? ntProgramGroups() + startMenuProgramItems() : startMenuProgramItems()

        // Favorites submenu items
        var favItems: [MI] = []
        for bookmark in AppSettings.shared.tvBookmarks {
            let idString = bookmark.id.uuidString
            let icon = startMenuIcon("menu-internet.png")
            favItems.append(MI(title: bookmark.name, icon: icon, action: {
                // Start-menu streams open the immersive Tube Mode (the windowed TV
                // stays reachable via the TV desktop widget).
                NotificationCenter.default.post(name: .init("openTVBookmarkTube"), object: idString)
            }))
        }
        if favItems.isEmpty {
            favItems.append(MI(title: "(empty)"))
        }

        // Documents submenu items
        var docItems: [MI] = []
        let recentDocs = NSDocumentController.shared.recentDocumentURLs
        for docURL in recentDocs.prefix(10) {
            let icon = NSWorkspace.shared.icon(forFile: docURL.path)
            icon.size = NSSize(width: 20, height: 20)
            let url = docURL
            docItems.append(MI(title: docURL.lastPathComponent, icon: icon, action: {
                NSWorkspace.shared.open(url)
            }))
        }
        if docItems.isEmpty {
            docItems.append(MI(title: "(empty)"))
        }
        // My Music at the head of Documents, with the streams in it, as 98 and Me kept it in My Documents.
        docItems.insert(contentsOf: [MI(title: "My Music", icon: win98Icon("menu-documents.png"), submenuItems: Self.musicStreams(icon: win98Icon("menu-internet.png"))),
                                     MI(separator: true)], at: 0)

        // Settings submenu items
        let settingsSubItems: [MI] = [
            MI(title: "RetroMac Settings…", icon: win98Icon("menu-settings.png"), action: {
                NSApp.sendAction(Selector(("openSettings")), to: nil, from: nil)
            }),
            MI(title: "Control Panel", icon: win98Icon("menu-controlpanel.png") ?? win98Icon("menu-sysguard.png"), action: {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)
            }),
        ]

        // Build top-level items. Windows Update, Favorites and Log Off all arrived with IE4/Win98 (or
        // networked profiles) — the default Windows 95 Start menu had none of them, so they are
        // omitted for Win95 (which shows Programs, Documents, Settings, Find, Help, Run, Shut Down).
        let isWin95 = profile == "win95" || profile == "nt4"   // NT 4.0's Start menu was 95's
        var items: [MI] = []
        if !isWin95 {
            items.append(MI(title: "Windows Update", icon: win98Icon("menu-windows-update.png"), action: {
                NSApp.sendAction(Selector(("windowsUpdate")), to: nil, from: nil)
            }))
            items.append(MI(separator: true))
        }
        items.append(MI(title: "Programs", icon: win98Icon("menu-programs.png"), submenuItems: programItems))
        if !isWin95 && profile != "win2000" {   // 2000 Professional's default menu had no Favorites
            items.append(MI(title: "Favorites", icon: win98Icon("menu-favorites.png"), submenuItems: favItems))
        }
        items.append(MI(title: "Documents", icon: win98Icon("menu-documents.png"), submenuItems: docItems))
        items.append(MI(title: "Settings", icon: win98Icon("menu-settings.png"), submenuItems: settingsSubItems))
        let openFinder = {
            if let finderURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder") {
                NSWorkspace.shared.open(finderURL)
            }
        }
        if profile == "nt4" {   // NT's Find was a submenu; Computer… searched the network
            items.append(MI(title: "Find", icon: win98Icon("menu-find.png"), submenuItems: [
                MI(title: "Files or Folders…", icon: win98Icon("menu-find.png"), action: openFinder),
                MI(title: "Computer…", icon: win98Icon("menu-computer.png"), action: {
                    DesktopLauncher.launch(DockThemeConfig.DesktopIconEntry(name: "Network", icon: "", type: "network"))
                })]))
        } else if profile == "win2000" {   // 2000 renamed Find to Search
            items.append(MI(title: "Search", icon: win98Icon("menu-find.png"), submenuItems: [
                MI(title: "For Files or Folders…", icon: win98Icon("menu-find.png"), action: openFinder),
                MI(title: "On the Internet…", icon: win98Icon("menu-internet.png"), action: {
                    NSWorkspace.shared.open(URL(string: "https://www.bing.com")!)
                }),
                MI(title: "For People…", icon: win98Icon("menu-find.png"), action: {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.AddressBook") { NSWorkspace.shared.open(url) }
                })]))
        } else {
            items.append(MI(title: "Find…", icon: win98Icon("menu-find.png"), action: openFinder))
        }
        items.append(MI(title: "Help", icon: win98Icon("menu-help.png"), action: {
            NSApp.sendAction(Selector(("showAbout")), to: nil, from: nil)
        }))
        items.append(MI(title: "Run…", icon: win98Icon("menu-run.png"), action: { RunDialogController.shared.show() }))
        items.append(MI(separator: true))
        if !isWin95 && profile != "win2000" {   // Log Off appeared in 2000's menu only on a domain
            items.append(MI(title: "Log Off \(NSFullUserName())…", icon: win98Icon("menu-logoff.png"), action: { SessionCommand.logOff.runFromStartMenu(xp: false) }))
        }
        items.append(MI(title: "Shut Down…", icon: win98Icon("menu-shutdown.png"), action: { SessionCommand.shutDown.runFromStartMenu(xp: false) }))

        let bannerText = config?.dock.startMenuBanner ?? config?.name ?? "Windows 98"
        let panel = StartMenuPanel()
        startMenuPanel = panel
        panel.onClose = { [weak self] in self?.needsDisplay = true }
        let pt = NSPoint(x: startButtonFrame.minX, y: startButtonFrame.maxY + 2)
        panel.show(items: items, bannerText: bannerText, at: pt, in: self, startButtonRect: startButtonFrame)
    }

    /// Opens a Finder window showing recently modified files (macOS "Recents"-style)
    /// by writing a temporary smart-folder saved search and opening it.
    static func openRecentDocuments() {
        let query = "(kMDItemContentModificationDate >= $time.now(-2592000)) && (kMDItemContentType != public.folder)"
        let plist: [String: Any] = [
            "RawQuery": query,
            "RawQueryDict": [
                "RawQuery": query,
                "SearchScopes": ["kMDQueryScopeComputer"]
            ],
            "SearchCriteria": [:] as [String: Any]
        ]
        let dir = FileManager.default.temporaryDirectory
        let url = dir.appendingPathComponent("RetroMac-Recents.savedSearch")
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: url)
            NSWorkspace.shared.open(url)
        } catch {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
        }
    }

    /// The tray messenger the user chose, falling back to whichever one the theme actually has.
    ///
    /// The file used to be called `icq.png` in every theme while three of them held the MSN logo,
    /// which is why the code says ICQ and the taskbar said MSN. They are named for what they are
    /// now, and a theme that ships only one still works.
    static func trayMessengerIconName() -> String {
        AppSettings.shared.trayMessenger == "icq" ? "icq.png" : "msn.png"
    }

    private func trayMessengerIcon() -> NSImage? {
        startMenuIcon(Self.trayMessengerIconName())
            ?? startMenuIcon("icq.png")
            ?? startMenuIcon("msn.png")
    }

    /// The prohibition sign over a muted tray speaker, drawn rather than faded.
    ///
    /// Red is the one colour nothing else on a Windows taskbar uses, which is why it still reads
    /// at fourteen points where dimming a grey icon on a grey bar does not. Rendered at every
    /// tray size the dock can produce before this shape was settled on.
    ///
    /// Deliberately left antialiased even in the pixel-art themes: this is a vector mark laid
    /// over the artwork, not part of it, and a jagged circle at 14 points reads as damage.
    static func drawMutedMarker(in rect: NSRect) {
        guard let ctx = NSGraphicsContext.current else { return }
        ctx.saveGraphicsState()
        ctx.shouldAntialias = true
        let r = rect.insetBy(dx: rect.width * 0.02, dy: rect.width * 0.02)
        let lw = max(1.5, rect.width / 8)
        NSColor(srgbRed: 0.80, green: 0, blue: 0, alpha: 1).setStroke()
        let ring = NSBezierPath(ovalIn: r.insetBy(dx: lw / 2, dy: lw / 2))
        ring.lineWidth = lw
        ring.stroke()
        let d = r.width * 0.20
        let bar = NSBezierPath()
        bar.move(to: NSPoint(x: r.minX + d, y: r.maxY - d))
        bar.line(to: NSPoint(x: r.maxX - d, y: r.minY + d))
        bar.lineWidth = lw
        bar.stroke()
        ctx.restoreGraphicsState()
    }

    private func startMenuIcon(_ name: String) -> NSImage? {
        // Mirror the XP `xpIcon` loader exactly: load straight from the active theme's
        // icons directory and return the image AS-IS. Do NOT mutate `img.size` here —
        // the start-menu views draw into their own fixed icon rects via `draw(in:)`, and
        // pre-shrinking the image to 16×16 (while the views ask for 20px) was the source
        // of the "Win98 menu icons missing" report. Returning the unmodified image makes
        // the classic Win98 path identical to the working XP path.
        guard let theme = ThemeManager.shared.activeTheme, let iconURL = theme.iconResource(name) else { return nil }
        return XPAqua.icon(contentsOf: iconURL)
    }

    // MARK: - Clock

    private func startClockTimer() {
        guard clockTimer == nil else { return }
        let clockFmt = ThemeManager.shared.activeTheme?.config.dock.clockFormat
        let hasSeconds = clockFmt?.contains("ss") == true
        let interval: TimeInterval = hasSeconds ? 1 : 30
        clockTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.updateClockString()
            self?.needsDisplay = true
        }
    }

    private func updateClockString() {
        let fmt = DateFormatter()
        let base = ThemeManager.shared.activeTheme?.config.dock.clockFormat ?? "h:mm a"
        fmt.dateFormat = AppSettings.applyClockFormat(base)
        clockString = fmt.string(from: Date())
    }

    private func updateDiskFreeString() {
        guard hasDiskFree else {
            diskFreeLabel = ""; diskFreeValue = ""; diskFreeUnit = ""
            return
        }
        let url = URL(fileURLWithPath: "/")
        // Get filesystem type (APFS, HFS+, etc.)
        var statBuf = statfs()
        let fsType: String
        if statfs("/", &statBuf) == 0 {
            fsType = withUnsafePointer(to: &statBuf.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) {
                    String(cString: $0).uppercased()
                }
            }
        } else {
            fsType = "APFS"
        }
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let freeBytes = values.volumeAvailableCapacityForImportantUsage {
            let gb = Double(freeBytes) / 1_000_000_000
            diskFreeLabel = "(\(fsType))"
            if gb >= 100 {
                diskFreeValue = "\(Int(gb))"
            } else {
                diskFreeValue = String(format: "%.1f", gb)
            }
            diskFreeUnit = "GB Free"
        } else {
            diskFreeLabel = ""; diskFreeValue = ""; diskFreeUnit = ""
        }
    }
}


/// A dock name label as Mac OS X 10.0 drew it: white Lucida Grande Bold with a black outline
/// and a soft shadow, straight on whatever is behind — no plate.
final class OutlinedDockLabel: NSView {
    var text = "" { didSet { if text != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } } }
    private static var font: NSFont { NSFont(name: "LucidaGrande-Bold", size: 18) ?? .boldSystemFont(ofSize: 18) }
    private static let shadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.9)
        s.shadowOffset = NSSize(width: 0, height: -1)
        s.shadowBlurRadius = 2.5
        return s
    }()
    override var fittingSize: NSSize {
        let s = (text as NSString).size(withAttributes: [.font: Self.font])
        return NSSize(width: ceil(s.width) + 10, height: ceil(s.height) + 6)
    }
    override func draw(_ dirtyRect: NSRect) {
        let at = NSPoint(x: 5, y: 3)
        // The outline (a stroke only) with the shadow, then the white letters over it.
        (text as NSString).draw(at: at, withAttributes: [.font: Self.font, .strokeColor: NSColor.black, .strokeWidth: 7, .shadow: Self.shadow])
        (text as NSString).draw(at: at, withAttributes: [.font: Self.font, .foregroundColor: NSColor.white])
    }
}
