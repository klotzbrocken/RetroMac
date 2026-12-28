import AppKit

/// Start menu popup supporting classic Win98 style and XP Luna Blue style.
final class StartMenuPanel: NSPanel {
    private var menuContentView: NSView?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private weak var dockWindow: NSWindow?
    /// Screen-space rect of the start button — clicks here are passed through (DockView handles toggle)
    private var startButtonScreenRect: NSRect = .zero

    struct MenuItem {
        let title: String
        let icon: NSImage?
        let action: (() -> Void)?
        let submenuItems: [MenuItem]?
        let isSeparator: Bool
        let isBold: Bool
        /// App bundle id, when this entry represents a launchable app — enables the
        /// right-click "Set Custom Icon…" context menu (persisted via ThemeManager).
        let bundleID: String?
        /// A second line under the title (Longhorn's "Internet" over the browser's name).
        var subtitle: String? = nil
        /// Windows' menu check at the row's right end (the window in front, in the taskbar's » list).
        var isChecked = false
        /// Windows XP · Aqua: a shortcut or a window's state at the row's right end.
        var detail: String?
        /// Greyed and not chosen: what the Mac cannot do (Windows 7's Switch user and Lock).
        var isEnabled = true
        /// Why it is greyed: its tooltip, and what VoiceOver adds to the name.
        var note: String?
        var spoken: String { isEnabled ? title + (detail.map { ", " + $0 } ?? "") : "\(title), \(L("not available"))" + (note.map { ". " + $0 } ?? "") }

        init(title: String, icon: NSImage? = nil, action: (() -> Void)? = nil, submenuItems: [MenuItem]? = nil, isBold: Bool = false, bundleID: String? = nil) {
            self.title = title
            self.icon = icon
            self.action = action
            self.submenuItems = submenuItems
            self.isSeparator = false
            self.isBold = isBold
            self.bundleID = bundleID
        }

        init(separator: Bool) {
            self.title = ""
            self.icon = nil
            self.action = nil
            self.submenuItems = nil
            self.isSeparator = true
            self.isBold = false
            self.bundleID = nil
        }
    }

    /// A menu view that can hang a flyout off one of its rows. The panel needs this to keep
    /// itself open while the pointer is inside that flyout, and to take it down with itself.
    protocol SubmenuHost: AnyObject {
        var submenuPanel: StartMenuPanel? { get }
        func dismissSubmenu()
    }

    /// XP-style start menu uses separate left/right column items
    struct XPMenuData {
        let leftItems: [MenuItem]    // pinned apps (white panel)
        let rightItems: [MenuItem]   // system folders (blue panel)
        /// The Programs flyout. When set, "All Programs" opens it instead of running
        /// `allProgramsAction` — the same list the classic Start menu hangs off Programs.
        var allProgramsItems: [MenuItem]? = nil
        let allProgramsAction: (() -> Void)?
        let logOffAction: (() -> Void)?
        let shutDownAction: (() -> Void)?
        let userName: String
        let logOffIcon: NSImage?
        let shutDownIcon: NSImage?
        /// Windows 7 and Vista: what the arrow beside Shut down offers (Switch user, Log off, ...).
        var shutDownOptions: [MenuItem]? = nil
        /// Vista: the taskbar's factor and its orb, which stands over the menu's foot.
        struct Vista { let unit: CGFloat, orb: NSImage? }
        var vista: Vista? = nil
    }

    // MARK: - macOS account picture (for the XP start-menu avatar)

    private static var cachedUserPicture: NSImage?? = nil
    private static var loadingUserPicture = false
    /// The account picture, nil (the default picture) until it has loaded: the first call reads it
    /// once off the main thread, since dscl is a process, and the open menus redraw when it is there (audit 68).
    static func macUserPicture() -> NSImage? {
        if let cached = cachedUserPicture { return cached }
        guard !loadingUserPicture else { return nil }
        loadingUserPicture = true
        DispatchQueue.global(qos: .userInitiated).async {
            let img = loadMacUserPicture()
            DispatchQueue.main.async {
                cachedUserPicture = .some(img)
                guard img != nil else { return }
                func redraw(_ v: NSView) { v.needsDisplay = true; v.subviews.forEach(redraw) }
                NSApp.windows.compactMap { ($0 as? StartMenuPanel)?.contentView }.forEach(redraw)
            }
        }
        return nil
    }
    private static func dsclRead(_ key: String) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/dscl")
        p.arguments = [".", "-read", "/Users/\(NSUserName())", key]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
    private static func loadMacUserPicture() -> NSImage? {
        // Custom photo set in System Settings is stored as a hex JPEGPhoto attribute.
        let jpeg = dsclRead("JPEGPhoto")
        if jpeg.contains("JPEGPhoto") {
            let hex = jpeg.replacingOccurrences(of: "JPEGPhoto:", with: "")
                .components(separatedBy: .whitespacesAndNewlines).joined()
            if hex.count > 64 {
                var bytes = [UInt8](); bytes.reserveCapacity(hex.count / 2)
                var idx = hex.startIndex
                while let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex), next <= hex.endIndex {
                    if let b = UInt8(hex[idx..<next], radix: 16) { bytes.append(b) }
                    idx = next
                }
                if let img = NSImage(data: Data(bytes)) { return img }
            }
        }
        // Otherwise the Picture attribute points to an image file on disk.
        let pic = dsclRead("Picture")
        if let line = pic.components(separatedBy: "\n").first(where: { $0.contains("/") }) {
            let path = line.replacingOccurrences(of: "Picture:", with: "").trimmingCharacters(in: .whitespaces)
            if let img = NSImage(contentsOfFile: path) { return img }
        }
        return nil
    }

    /// The menu view itself, which a list taller than the screen holds in a scroll view.
    var hostView: NSView? { menuContentView ?? flyoutView ?? contentView }
    /// A flyout's view where it scrolls; `menuContentView` is the root's alone, it holds the keys.
    var flyoutView: NSView?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // The classic Start menu appears instantly — no fade/scale. Without this, AppKit gives a
        // borderless panel a default appear animation, which combined with the alpha-derived drop
        // shadow makes the menu visibly "shimmer"/settle for a frame after it opens.
        animationBehavior = .none
        // Above everything, always — including while Live Wallpaper Plus has lowered the dock.
        //
        // It was briefly lowered into that band too, so the one shader pass would cover it. That
        // put it UNDER the application windows, and a start menu is not a backdrop: it opens over
        // the middle of the screen, so any window covering that area hid it and swallowed the
        // click. An unshaded menu is a cosmetic seam; an unclickable one is a broken menu, and
        // the whole point of this mode is that the desktop stays workable.
        level = .themeMenu
        collectionBehavior = [.canJoinAllSpaces, .stationary]
        // VoiceOver names the window by this; flyouts rename themselves after their row.
        title = "Start"
    }

    // MARK: - Classic Win98 Style

    /// The taskbar's » list (Audit 30): one row per window without a button, in the classic
    /// menu style, its bottom right corner on the top right of `anchor` (parentView coordinates).
    /// Taller than the screen, it scrolls; the arrow keys keep the selection in view.
    func showTaskOverflow(items: [MenuItem], anchor: NSRect, in parentView: NSView, light: Bool = false) {
        if XPAqua.isOn { showAqua(items: items, anchor: anchor, in: parentView); return }
        guard let window = parentView.window else { return }
        keyName = "taskOverflow"
        var width: CGFloat = 0
        for it in items { width = max(width, 28 + classicLabelWidth(it.title) + 25) }
        width = min(360, ceil(width))
        let row: CGFloat = light ? 24 : 22   // Vista's is the light list its other menus use
        let content = SubmenuContentView(items: items, itemHeight: row, menuWidth: width, bevelWidth: light ? 1 : 2, iconSize: 16, style: light ? .xp : .classic)
        content.onDismiss = { [weak self] in self?.dismiss() }
        let full = NSSize(width: width + 4, height: (light ? 4 : 6) + CGFloat(items.count) * row).scaled(content.menuScale)
        content.frame = NSRect(origin: .zero, size: full)
        self.menuContentView = content

        let screenAnchor = window.convertToScreen(parentView.convert(anchor, to: nil))
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: full.width, height: min(full.height, max(0, visible.maxY - screenAnchor.maxY - 4)))
        if size.height < full.height {
            let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
            scroll.hasVerticalScroller = false   // the classic menu has no scroll bar; the wheel and the arrow keys scroll it
            scroll.drawsBackground = false
            scroll.documentView = content
            content.scroll(NSPoint(x: 0, y: content.bounds.maxY))   // from the top
            self.contentView = scroll
        } else {
            self.contentView = content
        }
        let x = min(max(screenAnchor.maxX - size.width, visible.minX), visible.maxX - size.width)
        let origin = window.convertPoint(fromScreen: NSPoint(x: x, y: screenAnchor.maxY))
        positionAndShow(size: size, at: parentView.convert(origin, from: nil), in: parentView, startButtonRect: anchor)
    }

    /// Windows XP · Aqua: a white menu of the taskbar, its bottom right corner on the top right of
    /// `anchor` (parentView coordinates); taller than the screen, it scrolls.
    func showAqua(items: [MenuItem], anchor: NSRect, in parentView: NSView) {
        guard let window = parentView.window else { return }
        keyName = "taskOverflow"
        let (content, full) = SubmenuContentView.aqua(items)
        content.onDismiss = { [weak self] in self?.dismiss() }
        menuContentView = content
        let at = window.convertToScreen(parentView.convert(anchor, to: nil))
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: full.width, height: min(full.height, max(60, visible.maxY - at.maxY - 4)))
        contentView = content.scrolling(in: size)
        let x = min(max(at.maxX - size.width + 6, visible.minX), visible.maxX - size.width)
        let origin = window.convertPoint(fromScreen: NSPoint(x: x, y: at.maxY))
        positionAndShow(size: size, at: parentView.convert(origin, from: nil), in: parentView, startButtonRect: anchor)
    }

    /// Windows XP · Aqua's two columns, flush on the taskbar.
    func showXPAqua(data: XPMenuData, at point: NSPoint, in parentView: NSView, startButtonRect: NSRect) {
        let visible = (parentView.window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let foot = parentView.window?.convertPoint(toScreen: parentView.convert(point, to: nil)).y ?? 0
        let kind = XPBeOS.isOn ? XPBeOSStartMenuView.self : XPAquaStartMenuView.self
        let content = kind.init(data: data, maxWidth: visible.width - 20, maxHeight: max(260, visible.maxY - foot - 4))
        content.onDismiss = { [weak self] in self?.dismiss() }
        menuContentView = content
        let size = NSSize(width: content.frame.width, height: min(content.frame.height, max(120, visible.maxY - foot - 4)))
        if size.height < content.frame.height {
            let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
            scroll.drawsBackground = false
            scroll.documentView = content
            contentView = scroll
            content.scroll(NSPoint(x: 0, y: content.frame.height))   // the foot and All Programs first
        } else { contentView = content }
        positionAndShow(size: size, at: point, in: parentView, startButtonRect: startButtonRect)
    }

    /// A right-click menu in the classic style (the free taskbar's, 64a W07), its bottom left at
    /// `point` in parentView's coordinates, moved in to stay on the screen.
    func showContext(items: [MenuItem], at point: NSPoint, in parentView: NSView) {
        guard let window = parentView.window else { return }
        keyName = "context"
        var width: CGFloat = 0, height: CGFloat = 6
        for it in items { height += it.isSeparator ? 9 : 22 }
        for it in items where !it.isSeparator { width = max(width, 28 + classicLabelWidth(it.title) + 25) }
        width = min(360, ceil(width))
        let content = SubmenuContentView(items: items, itemHeight: 22, menuWidth: width, bevelWidth: 2, iconSize: 16)
        content.onDismiss = { [weak self] in self?.dismiss() }
        let size = NSSize(width: width + 4, height: height).scaled(content.menuScale)
        content.frame = NSRect(origin: .zero, size: size)
        menuContentView = content
        contentView = content
        let screenPoint = window.convertPoint(toScreen: parentView.convert(point, to: nil))
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(screenPoint.x, visible.minX), visible.maxX - size.width)
        let origin = window.convertPoint(fromScreen: NSPoint(x: x, y: screenPoint.y))
        positionAndShow(size: size, at: parentView.convert(origin, from: nil), in: parentView)
    }

    func show(items: [MenuItem], bannerText: String, at point: NSPoint, in parentView: NSView, startButtonRect: NSRect = .zero) {
        let content = ClassicStartMenuContentView(items: items, bannerText: bannerText)
        content.onDismiss = { [weak self] in self?.dismiss() }
        self.menuContentView = content

        let size = content.fittingSize.scaled(content.menuScale)
        content.frame = NSRect(origin: .zero, size: size)
        self.contentView = content

        positionAndShow(size: size, at: point, in: parentView, startButtonRect: startButtonRect)
    }

    // MARK: - XP Luna Blue Style

    func showXP(data: XPMenuData, at point: NSPoint, in parentView: NSView, startButtonRect: NSRect = .zero) {
        let content = XPStartMenuContentView(data: data)
        content.onDismiss = { [weak self] in self?.dismiss() }
        self.menuContentView = content

        let size = content.fittingSize
        content.frame = NSRect(origin: .zero, size: size)
        self.contentView = content

        positionAndShow(size: size, at: point, in: parentView, startButtonRect: startButtonRect)
    }

    /// Windows 7 Aero two-column menu (frosted glass behind translucent content).
    func showWin7(data: XPMenuData, at point: NSPoint, in parentView: NSView, startButtonRect: NSRect = .zero) {
        let visible = (parentView.window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let foot = parentView.window?.convertPoint(toScreen: parentView.convert(point, to: nil)).y ?? 0
        let content = Win7StartMenuContentView(data: data, room: visible.maxY - foot)
        content.onDismiss = { [weak self] in self?.dismiss() }
        // Typing goes into the search box while the menu is open, as on Vista and 7.
        StartMenuTyping.shared.attach(onText: { [weak content] in content?.type($0) },
                                      onDelete: { [weak content] in content?.deleteBackward() })
        typingAttached = true
        self.menuContentView = content

        let size = content.fittingSize
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let blur = AeroGlassView(frame: container.bounds)
        blur.maskImage = Win7StartMenuContentView.bodyMask(size: size, overhang: content.overhang)   // only the body, not the avatar overhang
        container.addSubview(blur)
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        self.contentView = container

        positionAndShow(size: size, at: point, in: parentView, startButtonRect: startButtonRect)
    }

    private func positionAndShow(size: NSSize, at point: NSPoint, in parentView: NSView, startButtonRect: NSRect = .zero) {
        guard let parentWindow = parentView.window else { return }
        self.dockWindow = parentWindow
        // Convert start button rect to screen coordinates
        if !startButtonRect.isEmpty {
            let winRect = parentView.convert(startButtonRect, to: nil)
            self.startButtonScreenRect = parentWindow.convertToScreen(winRect)
        } else {
            self.startButtonScreenRect = .zero
        }
        let screenPoint = parentWindow.convertPoint(toScreen: parentView.convert(point, to: nil))
        let panelOrigin = NSPoint(x: screenPoint.x, y: screenPoint.y)
        setFrame(NSRect(origin: panelOrigin, size: size), display: true)
        // Draw the content synchronously before the window server samples its alpha for the drop
        // shadow, then recompute the shadow once more after it is on screen — otherwise the shadow
        // is built from the not-yet-drawn content and visibly re-settles ("wabert") a frame later.
        contentView?.displayIfNeeded()
        orderFrontRegardless()
        invalidateShadow()

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self else { return }
            // Don't dismiss if clicking the start button (DockView toggle handles it)
            if !self.startButtonScreenRect.isEmpty {
                let loc = NSEvent.mouseLocation
                if self.startButtonScreenRect.contains(loc) { return }
            }
            self.dismiss()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self else { return event }
            if event.window == self { return event }
            // Allow clicks on submenu panels (Favorites, Programs, etc.) at any depth.
            var host = self.menuContentView as? StartMenuPanel.SubmenuHost
            while let sub = host?.submenuPanel {
                if event.window == sub { return event }
                host = sub.hostView as? StartMenuPanel.SubmenuHost
            }
            // Click on dock window: only pass through if on start button (DockView toggles)
            if event.window == self.dockWindow {
                if !self.startButtonScreenRect.isEmpty {
                    let loc = NSEvent.mouseLocation
                    if self.startButtonScreenRect.contains(loc) {
                        return event
                    }
                }
            }
            self.dismiss()
            return event
        }
        // The arrow keys, Return and Esc while it is open: the menu, and the flyout hanging off it.
        MenuKeyboard.attach(keyName, levels: { [weak self] in self?.keyLevels ?? [] }, close: { [weak self] level in
            guard let self else { return }
            // Escape in Vista's and 7's menu closes what hangs off it first.
            if level == 0, self.menuContentView is Win7StartMenuContentView || XPAqua.isOn, let open = self.hostChain.last(where: { $0.submenuPanel != nil }) {
                open.dismissSubmenu(); return
            }
            if level == 0 { self.dismiss() } else if level - 1 < self.hostChain.count { self.hostChain[level - 1].dismissSubmenu() }
        })
    }

    private var keyLevels: [KeyMenuLevel] {
        guard isVisible, let root = menuContentView as? KeyMenuLevel else { return [] }
        return [root] + hostChain.compactMap { $0.submenuPanel?.hostView as? KeyMenuLevel }
    }

    /// The menu and each open flyout below it that can open one of its own, top down.
    private var hostChain: [StartMenuPanel.SubmenuHost] {
        var chain: [StartMenuPanel.SubmenuHost] = []
        var host = menuContentView as? StartMenuPanel.SubmenuHost
        while let h = host {
            chain.append(h)
            host = h.submenuPanel?.hostView as? StartMenuPanel.SubmenuHost
        }
        return chain
    }

    /// Told when the menu goes away, however it was closed, so the Start button can pop back up.
    var onClose: (() -> Void)?

    private var typingAttached = false
    /// Which menu the keyboard drives: the Start menu, or the taskbar's » list.
    private var keyName = "start"

    func dismiss() {
        if typingAttached { StartMenuTyping.shared.detach(); typingAttached = false }
        (hostView as? StartMenuPanel.SubmenuHost)?.dismissSubmenu()   // every level below
        orderOut(nil)
        if let monitor = globalMonitor { NSEvent.removeMonitor(monitor); globalMonitor = nil }
        if let monitor = localMonitor { NSEvent.removeMonitor(monitor); localMonitor = nil }
        if menuContentView != nil { MenuKeyboard.detach(keyName) }   // a flyout has no content of its own here
        onClose?()
    }
}

// MARK: - Programs flyout (XP / Windows 7)

/// Build and place Windows XP's All Programs list.
///
/// XP does not hang this off the side of the menu: the list is superimposed on the Start menu as
/// a third column in a second layer, its bottom sitting on the All Programs row and its left edge
/// at the right edge of the left column — so it covers the "My Documents" pane while it is open.
/// That is the original behaviour, not a placement accident. (Windows XP Pro: The Missing Manual,
/// "Start → All Programs".) `bottomLeft` is that corner, in the caller's coordinates.
///
/// The list is capped to what fits on the screen: a Mac with forty apps in the dock would
/// otherwise produce a panel taller than the display, and this menu has no scrolling. Whatever is
/// cut off is reachable through the last row.
private func makeProgramsFlyout(items: [StartMenuPanel.MenuItem],
                                style: SubmenuContentView.Style,
                                bottomLeft: NSPoint,
                                in view: NSView,
                                topAligned: Bool = false,
                                title: String = "All Programs",
                                onDismiss: (() -> Void)?) -> StartMenuPanel? {
    guard !items.isEmpty, let window = view.window else { return nil }
    let itemHeight: CGFloat = Win9xText.isActive ? 22 : 24
    let iconSize: CGFloat = 16

    let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    var shown = items
    let maxRows = max(6, Int((visible.height / Win9xText.menuScale - 60) / itemHeight) - 1)
    if shown.count > maxRows {
        shown = Array(shown.prefix(maxRows - 1))
        shown.append(StartMenuPanel.MenuItem(title: "More Programs…", action: {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
        }))
    }

    var contentW: CGFloat = 0
    for it in shown where !it.isSeparator {
        let tw = classicLabelWidth(it.title)
        contentW = max(contentW, Win9xText.isActive ? 28 + tw + 25 : 6 + iconSize + 8 + tw + 16)
    }
    let width = min(360, max(170, ceil(contentW)))
    var height: CGFloat = 4
    for it in shown { height += it.isSeparator ? 9 : itemHeight }

    let content = SubmenuContentView(items: shown, itemHeight: itemHeight, menuWidth: width,
                                     bevelWidth: 1, iconSize: iconSize, style: style)
    content.onDismiss = onDismiss
    let size = NSSize(width: width, height: height).scaled(content.menuScale)
    content.frame = NSRect(origin: .zero, size: size)
    let panel = StartMenuPanel()
    panel.title = title
    panel.contentView = content

    // The corner the caller nominated: over the menu, sitting on the All Programs row.
    let corner = window.convertPoint(toScreen: view.convert(bottomLeft, to: nil))
    var x = corner.x
    var y = topAligned ? corner.y - size.height : corner.y   // topAligned: the point is its top-left
    // Only when it would run off the screen does it move; it never flips to the other side,
    // because on this menu the other side is the desktop.
    x = min(max(x, visible.minX), visible.maxX - size.width)
    y = min(max(y, visible.minY), visible.maxY - size.height)
    panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
    panel.orderFrontRegardless()
    return panel
}

// MARK: - XP Luna Blue Start Menu

final class XPStartMenuContentView: NSView, StartMenuPanel.SubmenuHost {
    private let data: StartMenuPanel.XPMenuData
    var onDismiss: (() -> Void)?

    // Layout constants
    private let menuWidth: CGFloat = 440
    private let headerHeight: CGFloat = 54
    private let footerHeight: CGFloat = 36
    private let leftColumnWidth: CGFloat = 212
    private let itemHeight: CGFloat = 34
    private let largeItemHeight: CGFloat = 40
    private let iconSizeLarge: CGFloat = 32
    private let iconSizeSmall: CGFloat = 24   // harmonized: all right-column icons same size
    private let borderWidth: CGFloat = 2
    private let separatorHeight: CGFloat = 8

    // Colors: Luna blue, or Longhorn 4051's Slate (measured off its Start menu: graphite header
    // lighter towards the bottom, the amber rule, a cream right column, graphite footer).
    private let slate = RetroFrameTheme.isLonghorn
    private let luna = LunaPalette.current   // XP in Olive Green or Silver
    private var headerBlueTop: NSColor { slate ? NSColor.fromHex("#4F5759") : NSColor(red: 0.21, green: 0.46, blue: 0.86, alpha: 1.0) }
    private var headerBlueBottom: NSColor { slate ? NSColor.fromHex("#7F8486") : NSColor(red: 0.05, green: 0.22, blue: 0.66, alpha: 1.0) }
    private let leftPanelBg = NSColor.white
    private var rightPanelBg: NSColor { slate ? NSColor.fromHex("#FEF9E5") : luna.map { .fromRGB($0.places) } ?? NSColor(red: 0.82, green: 0.87, blue: 0.96, alpha: 1.0) }
    private var borderBlue: NSColor { slate ? NSColor.fromHex("#383E40") : luna.map { .fromRGB($0.menuBorder) } ?? NSColor(red: 0.04, green: 0.16, blue: 0.57, alpha: 1.0) }
    private let hoverBlue = NSColor(red: 0.24, green: 0.38, blue: 0.82, alpha: 1.0)
    /// Slate highlights in its amber with black text (4051's Display Properties), Luna in a blue wash.
    private func hoverFill(_ alpha: CGFloat) -> NSColor { slate ? NSColor.fromHex("#EFB27B") : luna.map { .fromRGB($0.selection) } ?? hoverBlue.withAlphaComponent(alpha) }
    private func hoverText(_ luna: NSColor) -> NSColor { slate ? .black : self.luna.map { .fromRGB($0.selectionText) } ?? luna }
    private var footerTop: NSColor { slate ? NSColor.fromHex("#7A7F82") : NSColor(red: 0.16, green: 0.38, blue: 0.85, alpha: 1.0) }
    private var footerBottom: NSColor { slate ? NSColor.fromHex("#515659") : NSColor(red: 0.15, green: 0.33, blue: 0.77, alpha: 1.0) }

    private var hoveredSection: HoverSection? = nil
    private var trackingArea: NSTrackingArea?
    private(set) var submenuPanel: StartMenuPanel?
    /// `submenuPanel` is All Programs, not a folder of the right column.
    private var programsOpen = false
    /// All Programs opening, or closing, once the pointer has rested (XP's MenuShowDelay).
    private var pending: DispatchWorkItem?
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }   // replaced in tests

    private enum HoverSection: Equatable {
        case left(Int)
        case right(Int)
        case allPrograms
        case logOff
        case shutDown
    }

    init(data: StartMenuPanel.XPMenuData) {
        self.data = data
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var fittingSize: NSSize {
        let leftCount = data.leftItems.count
        let rightCount = data.rightItems.count
        let maxItems = max(leftCount, rightCount)

        // Calculate left column height
        var leftHeight: CGFloat = 0
        for item in data.leftItems {
            leftHeight += item.isSeparator ? separatorHeight : largeItemHeight
        }
        leftHeight += largeItemHeight // "All Programs" row

        // Calculate right column height
        var rightHeight: CGFloat = 0
        for item in data.rightItems {
            rightHeight += item.isSeparator ? separatorHeight : itemHeight
        }

        let contentHeight = max(leftHeight, rightHeight)
        let totalHeight = headerHeight + contentHeight + footerHeight + borderWidth * 2
        return NSSize(width: menuWidth, height: totalHeight)
    }

    private var contentHeight: CGFloat {
        var leftHeight: CGFloat = 0
        for item in data.leftItems {
            leftHeight += item.isSeparator ? separatorHeight : largeItemHeight
        }
        leftHeight += largeItemHeight // "All Programs" row

        var rightHeight: CGFloat = 0
        for item in data.rightItems {
            rightHeight += item.isSeparator ? separatorHeight : itemHeight
        }

        return max(leftHeight, rightHeight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self, userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let section = hitSection(at: local)
        if section != hoveredSection {
            hoveredSection = section
            needsDisplay = true
            followPointer(to: section)
        }
    }

    /// As in XP, All Programs opens under a resting pointer and closes when it rests on another
    /// row; a click opens it at once. The right column's folders open on a click alone.
    private func followPointer(to section: HoverSection?) {
        pending?.cancel()
        guard let section, (section == .allPrograms) != programsOpen else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if section == .allPrograms {
                if let items = data.allProgramsItems, !items.isEmpty { showProgramsFlyout(items) }
            } else if let list = submenuPanel, list.frame.contains(pointer()) {   // the list lies over some rows
                hoveredSection = .allPrograms; needsDisplay = true
            } else { dismissSubmenu() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + XPAquaStartMenuView.menuShowDelay, execute: work)
    }

    override func mouseExited(with event: NSEvent) {
        pending?.cancel()
        hoveredSection = programsOpen ? .allPrograms : nil   // the pointer went into the list
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let section = hitSection(at: local) else { return }
        choose(section)
    }

    private func choose(_ section: HoverSection) {
        switch section {
        case .left(let idx):
            let item = data.leftItems[idx]
            guard !item.isSeparator else { return }
            item.action?()
            onDismiss?()
        case .right(let idx):
            let item = data.rightItems[idx]
            guard !item.isSeparator else { return }
            // A folder of the right column (My Music's streams): its list beside the row, the menu stays.
            if let sub = item.submenuItems, !sub.isEmpty {
                if submenuPanel != nil { dismissSubmenu(); return }
                let row = rightRowRect(idx)
                submenuPanel = makeProgramsFlyout(items: sub, style: .xp, bottomLeft: NSPoint(x: row.maxX, y: row.minY),
                                                  in: self, onDismiss: { [weak self] in self?.onDismiss?() })
                return
            }
            item.action?()
            onDismiss?()
        case .allPrograms:
            // Don't dismiss: the flyout is part of this menu, not a way out of it.
            if let items = data.allProgramsItems, !items.isEmpty {
                showProgramsFlyout(items)
            } else {
                data.allProgramsAction?()
            }
        case .logOff:
            data.logOffAction?()
            onDismiss?()
        case .shutDown:
            data.shutDownAction?()
            onDismiss?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let section = hitSection(at: local) else { return }
        let item: StartMenuPanel.MenuItem?
        switch section {
        case .left(let idx):  item = data.leftItems[idx]
        case .right(let idx): item = data.rightItems[idx]
        default:              item = nil
        }
        guard let it = item, let bid = it.bundleID else { return }
        CustomIconPicker.present(for: bid, in: self, at: local) { [weak self] in self?.onDismiss?() }
    }

    func dismissSubmenu() {
        pending?.cancel()
        submenuPanel?.dismiss()
        submenuPanel = nil
        programsOpen = false
    }

    /// The footer's two buttons, packed at the right: Turn Off Computer at the edge and Log Off
    /// beside it, in XP (Maik's screenshot of the original) as in Longhorn 4051.
    /// The footer icons: 24 in XP, as in the original; Longhorn's are 16.
    private var footerIconSize: CGFloat { slate ? 16 : 24 }

    func footerButtons() -> (logOff: NSRect, shutDown: NSRect) {
        let bw = borderWidth, h = footerHeight, gap: CGFloat = slate ? 4 : 8
        let font = NSFont.systemFont(ofSize: 11)
        func width(_ s: String) -> CGFloat { footerIconSize + 4 + (s as NSString).size(withAttributes: [.font: font]).width + 12 }
        let off = NSRect(x: bounds.width - bw - 6 - width("Turn Off Computer"), y: bw, width: width("Turn Off Computer"), height: h)
        return (NSRect(x: off.minX - gap - width("Log Off"), y: bw, width: width("Log Off"), height: h), off)
    }

    /// VoiceOver gets every row of both columns, All Programs and the two footer buttons as
    /// menu items, laid out the way `hitSection` walks them; pressing one is a click on it.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        let bw = borderWidth
        let contentTop = bw + footerHeight + contentHeight
        var parts: [AccessibleHotspot] = []
        func add(_ label: String, _ rect: NSRect, _ section: HoverSection) {
            parts.append(AccessibleHotspot.make(in: self, label: label, rect: rect, role: .menuItem) { [weak self] in self?.choose(section) })
        }
        var y = contentTop
        for (i, item) in data.leftItems.enumerated() {
            let h = item.isSeparator ? separatorHeight : largeItemHeight
            y -= h
            if !item.isSeparator { add(item.title, NSRect(x: bw, y: y, width: leftColumnWidth, height: h), .left(i)) }
        }
        add("All Programs", allProgramsRect(), .allPrograms)
        y = contentTop
        for (i, item) in data.rightItems.enumerated() {
            let h = item.isSeparator ? separatorHeight : itemHeight
            y -= h
            if !item.isSeparator { add(item.title, NSRect(x: bw + leftColumnWidth, y: y, width: bounds.width - bw * 2 - leftColumnWidth, height: h), .right(i)) }
        }
        let buttons = footerButtons()
        add("Log Off", buttons.logOff, .logOff)
        add("Turn Off Computer", buttons.shutDown, .shutDown)
        axParts = parts
        return parts
    }

    private func showProgramsFlyout(_ items: [StartMenuPanel.MenuItem]) {
        pending?.cancel()
        guard !programsOpen else { return }   // a click after the pointer has opened it leaves it open
        dismissSubmenu()
        // Third column: left edge where the left column ends, bottom on the All Programs row.
        let row = allProgramsRect()
        submenuPanel = makeProgramsFlyout(items: items, style: .xp,
                                          bottomLeft: NSPoint(x: row.maxX, y: row.minY),
                                          in: self, onDismiss: { [weak self] in self?.onDismiss?() })
        programsOpen = submenuPanel != nil
    }

    /// Row `idx` of the right column, walked as the drawing walks it.
    private func rightRowRect(_ idx: Int) -> NSRect {
        var y = borderWidth + footerHeight + contentHeight
        for (i, item) in data.rightItems.enumerated() {
            let h = item.isSeparator ? separatorHeight : itemHeight
            y -= h
            if i == idx { return NSRect(x: borderWidth + leftColumnWidth, y: y, width: bounds.width - borderWidth * 2 - leftColumnWidth, height: h) }
        }
        return .zero
    }

    /// The "All Programs" row, walked the same way `hitSection` walks it so the flyout is
    /// anchored to the row the user actually clicked.
    func allProgramsRect() -> NSRect {
        var y = borderWidth + footerHeight + contentHeight
        for item in data.leftItems { y -= item.isSeparator ? separatorHeight : largeItemHeight }
        return NSRect(x: borderWidth, y: y - largeItemHeight,
                      width: leftColumnWidth, height: largeItemHeight)
    }

    private func hitSection(at point: NSPoint) -> HoverSection? {
        let bw = borderWidth
        let cHeight = contentHeight

        // Footer area: Log Off and Turn Off Computer, nothing between them on Longhorn
        let footerTop = bw + footerHeight
        if point.y >= bw && point.y < footerTop {
            let buttons = footerButtons()
            return buttons.logOff.contains(point) ? .logOff : buttons.shutDown.contains(point) ? .shutDown : nil
        }

        // Content area
        let contentBottom = footerTop
        let contentTop = contentBottom + cHeight

        if point.y >= contentBottom && point.y < contentTop {
            let leftEnd = bw + leftColumnWidth
            let rightStart = leftEnd

            if point.x >= bw && point.x < leftEnd {
                // Left column
                var y = contentTop
                for (i, item) in data.leftItems.enumerated() {
                    let h = item.isSeparator ? separatorHeight : largeItemHeight
                    y -= h
                    if point.y >= y && point.y < y + h {
                        return .left(i)
                    }
                }
                // "All Programs" row at bottom
                let allProgY = y - largeItemHeight
                if point.y >= allProgY && point.y < y {
                    return .allPrograms
                }
            } else if point.x >= rightStart && point.x < bounds.width - bw {
                // Right column
                var y = contentTop
                for (i, item) in data.rightItems.enumerated() {
                    let h = item.isSeparator ? separatorHeight : itemHeight
                    y -= h
                    if point.y >= y && point.y < y + h {
                        return .right(i)
                    }
                }
            }
        }

        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        let bw = borderWidth
        let cHeight = contentHeight

        // 1. Blue border around entire menu
        borderBlue.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()

        let innerRect = bounds.insetBy(dx: bw, dy: bw)

        // 2. Header — blue gradient with user name
        let headerRect = NSRect(
            x: bw, y: bounds.height - bw - headerHeight,
            width: innerRect.width, height: headerHeight
        )
        let headerPath = NSBezierPath()
        let topRadius: CGFloat = 3
        headerPath.move(to: NSPoint(x: headerRect.minX, y: headerRect.minY))
        headerPath.line(to: NSPoint(x: headerRect.minX, y: headerRect.maxY - topRadius))
        headerPath.curve(to: NSPoint(x: headerRect.minX + topRadius, y: headerRect.maxY),
                         controlPoint1: NSPoint(x: headerRect.minX, y: headerRect.maxY),
                         controlPoint2: NSPoint(x: headerRect.minX, y: headerRect.maxY))
        headerPath.line(to: NSPoint(x: headerRect.maxX - topRadius, y: headerRect.maxY))
        headerPath.curve(to: NSPoint(x: headerRect.maxX, y: headerRect.maxY - topRadius),
                         controlPoint1: NSPoint(x: headerRect.maxX, y: headerRect.maxY),
                         controlPoint2: NSPoint(x: headerRect.maxX, y: headerRect.maxY))
        headerPath.line(to: NSPoint(x: headerRect.maxX, y: headerRect.minY))
        headerPath.close()

        let headerGrad = NSGradient(
            starting: headerBlueBottom,
            ending: headerBlueTop
        )
        if let luna {
            NSGraphicsContext.saveGraphicsState(); headerPath.addClip()
            luna.header.draw(in: headerRect, flipped: false)
            NSGraphicsContext.restoreGraphicsState()
        } else { headerGrad?.draw(in: headerPath, angle: 90) }

        // User avatar (white circle with person icon)
        let avatarSize: CGFloat = 36
        let avatarX = headerRect.minX + 10
        let avatarY = headerRect.midY - avatarSize / 2
        let avatarRect = NSRect(x: avatarX, y: avatarY, width: avatarSize, height: avatarSize)

        // Draw avatar frame (white border with slight shadow)
        NSColor.white.setStroke()
        let avatarFrame = NSBezierPath(roundedRect: avatarRect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
        avatarFrame.lineWidth = 2
        avatarFrame.stroke()

        // Real macOS account picture, clipped to the rounded avatar frame; falls back to the
        // generic person glyph when no account picture is available.
        if let photo = StartMenuPanel.macUserPicture() {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: avatarRect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).addClip()
            photo.draw(in: avatarRect.insetBy(dx: 1, dy: 1), from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
        } else if let personImg = NSImage(systemSymbolName: "person.fill", accessibilityDescription: "User") {
            let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
            if let configured = personImg.withSymbolConfiguration(config) {
                let imgSize: CGFloat = 24
                let imgRect = NSRect(
                    x: avatarRect.midX - imgSize / 2,
                    y: avatarRect.midY - imgSize / 2,
                    width: imgSize, height: imgSize
                )
                NSColor.white.set()
                configured.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }
        }

        // User name text
        let userNameX = avatarRect.maxX + 8
        let userFont = NSFont.boldSystemFont(ofSize: 13)
        var userAttrs: [NSAttributedString.Key: Any] = [
            .font: userFont,
            .foregroundColor: NSColor.white,
        ]
        if let luna {   // white on a light header: the scheme's own dark shadow carries it
            let s = NSShadow(); s.shadowColor = .fromRGB(luna.headerShadow); s.shadowOffset = NSSize(width: 1, height: -1); s.shadowBlurRadius = 2
            userAttrs[.shadow] = s
        }
        let userTextSize = (data.userName as NSString).size(withAttributes: userAttrs)
        let userTextY = headerRect.midY - userTextSize.height / 2
        (data.userName as NSString).draw(
            at: NSPoint(x: userNameX, y: userTextY),
            withAttributes: userAttrs
        )

        // 3. Content area
        let contentTop = headerRect.minY
        let contentBottom = bw + footerHeight

        // Left panel (white)
        let leftRect = NSRect(
            x: bw, y: contentBottom,
            width: leftColumnWidth, height: contentTop - contentBottom
        )
        leftPanelBg.setFill()
        NSBezierPath(rect: leftRect).fill()

        // Right panel (light blue)
        let rightRect = NSRect(
            x: bw + leftColumnWidth, y: contentBottom,
            width: innerRect.width - leftColumnWidth, height: contentTop - contentBottom
        )
        rightPanelBg.setFill()
        NSBezierPath(rect: rightRect).fill()

        // Iconic XP amber separator bands: under the header and above the footer.
        let amberTop = NSColor(srgbRed: 0.97, green: 0.69, blue: 0.33, alpha: 1)
        let amberBot = NSColor(srgbRed: 0.85, green: 0.45, blue: 0.13, alpha: 1)
        func amberBand(_ y: CGFloat) {
            NSGradient(starting: amberBot, ending: amberTop)?
                .draw(in: NSRect(x: bw, y: y, width: innerRect.width, height: 2), angle: 90)
        }
        if luna?.amber != false { amberBand(contentTop - 2) }
        if !slate, luna?.amber != false { amberBand(contentBottom) }   // Slate has the amber rule under the header only

        // Subtle separator line between columns
        let sepLineColor = slate ? NSColor.fromHex("#DED6C2") : luna.map { .fromRGB($0.separator) } ?? NSColor(red: 0.75, green: 0.80, blue: 0.90, alpha: 1.0)
        sepLineColor.setStroke()
        let colSep = NSBezierPath()
        colSep.move(to: NSPoint(x: leftRect.maxX, y: contentBottom))
        colSep.line(to: NSPoint(x: leftRect.maxX, y: contentTop))
        colSep.lineWidth = 1
        colSep.stroke()

        // 4. Draw left column items
        var yLeft = contentTop
        for (i, item) in data.leftItems.enumerated() {
            if item.isSeparator {
                yLeft -= separatorHeight
                // Draw separator line
                let sepY = yLeft + separatorHeight / 2
                NSColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1.0).setStroke()
                let sepLine = NSBezierPath()
                sepLine.move(to: NSPoint(x: leftRect.minX + 8, y: sepY))
                sepLine.line(to: NSPoint(x: leftRect.maxX - 8, y: sepY))
                sepLine.lineWidth = 1
                sepLine.stroke()
                continue
            }

            let itemRect = NSRect(x: leftRect.minX, y: yLeft - largeItemHeight, width: leftRect.width, height: largeItemHeight)
            yLeft -= largeItemHeight

            // Hover highlight
            if hoveredSection == .left(i) {
                hoverFill(0.15).setFill()
                NSBezierPath(rect: itemRect).fill()
            }

            // Icon
            let iconX = itemRect.minX + 8
            let icoSize = iconSizeLarge
            let iconY = itemRect.midY - icoSize / 2
            if let icon = item.icon {
                icon.draw(in: NSRect(x: iconX, y: iconY, width: icoSize, height: icoSize))
            }

            // Text
            let textX = iconX + icoSize + 8
            let font = item.isBold ? NSFont.boldSystemFont(ofSize: 11) : NSFont.systemFont(ofSize: 11)
            let textColor: NSColor = hoveredSection == .left(i) ? hoverText(hoverBlue) : .black
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            let textSize = (item.title as NSString).size(withAttributes: attrs)
            if let sub = item.subtitle {
                // "Internet" over "Internet Explorer": the role in bold, the program under it.
                let subAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.3, alpha: 1)]
                (item.title as NSString).draw(at: NSPoint(x: textX, y: itemRect.midY), withAttributes: attrs)
                (sub as NSString).draw(at: NSPoint(x: textX, y: itemRect.midY - textSize.height + 1), withAttributes: subAttrs)
            } else {
                (item.title as NSString).draw(at: NSPoint(x: textX, y: itemRect.midY - textSize.height / 2), withAttributes: attrs)
            }
        }

        // "All Programs" row
        let allProgRect = NSRect(x: leftRect.minX, y: yLeft - largeItemHeight, width: leftRect.width, height: largeItemHeight)
        yLeft -= largeItemHeight

        // Separator above "All Programs"
        let allProgSepY = allProgRect.maxY
        NSColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1.0).setStroke()
        let allProgSep = NSBezierPath()
        allProgSep.move(to: NSPoint(x: leftRect.minX + 8, y: allProgSepY))
        allProgSep.line(to: NSPoint(x: leftRect.maxX - 8, y: allProgSepY))
        allProgSep.lineWidth = 1
        allProgSep.stroke()

        if hoveredSection == .allPrograms {
            hoverFill(0.15).setFill()
            NSBezierPath(rect: allProgRect).fill()
        }

        let allProgFont = NSFont.boldSystemFont(ofSize: 11)
        let allProgColor: NSColor = hoveredSection == .allPrograms ? hoverText(hoverBlue) : .black
        let allProgAttrs: [NSAttributedString.Key: Any] = [.font: allProgFont, .foregroundColor: allProgColor]
        let allProgText = "All Programs"
        let allProgSize = (allProgText as NSString).size(withAttributes: allProgAttrs)
        let allProgTextY = allProgRect.midY - allProgSize.height / 2
        (allProgText as NSString).draw(
            at: NSPoint(x: allProgRect.maxX - allProgSize.width - 28, y: allProgTextY),
            withAttributes: allProgAttrs
        )
        // Green play triangle arrow (XP authentic)
        let arrowSize: CGFloat = 10
        let arrowX = allProgRect.maxX - 18
        let arrowY = allProgRect.midY
        let arrowPath = NSBezierPath()
        arrowPath.move(to: NSPoint(x: arrowX, y: arrowY + arrowSize / 2))
        arrowPath.line(to: NSPoint(x: arrowX + arrowSize * 0.75, y: arrowY))
        arrowPath.line(to: NSPoint(x: arrowX, y: arrowY - arrowSize / 2))
        arrowPath.close()
        NSColor(red: 0.18, green: 0.60, blue: 0.18, alpha: 1.0).setFill()
        arrowPath.fill()

        // 5. Draw right column items
        var yRight = contentTop
        for (i, item) in data.rightItems.enumerated() {
            if item.isSeparator {
                yRight -= separatorHeight
                let sepY = yRight + separatorHeight / 2
                (slate ? NSColor.fromHex("#F0D096") : luna.map { .fromRGB($0.separator) } ?? NSColor(red: 0.68, green: 0.75, blue: 0.88, alpha: 1.0)).setStroke()
                let sepLine = NSBezierPath()
                sepLine.move(to: NSPoint(x: rightRect.minX + 8, y: sepY))
                sepLine.line(to: NSPoint(x: rightRect.maxX - 8, y: sepY))
                sepLine.lineWidth = 1
                sepLine.stroke()
                continue
            }

            let itemRect = NSRect(x: rightRect.minX, y: yRight - itemHeight, width: rightRect.width, height: itemHeight)
            yRight -= itemHeight

            // Hover highlight
            if hoveredSection == .right(i) {
                hoverFill(0.2).setFill()
                NSBezierPath(rect: itemRect).fill()
            }

            // Icon — uniform size for all right column items
            let iconX = itemRect.minX + 8
            let icoSize = iconSizeSmall
            let iconY = itemRect.midY - icoSize / 2
            if let icon = item.icon {
                icon.draw(in: NSRect(x: iconX, y: iconY, width: icoSize, height: icoSize))
            }

            // Text
            let textX = iconX + iconSizeSmall + 8
            let font = item.isBold ? NSFont.boldSystemFont(ofSize: 11) : NSFont.systemFont(ofSize: 11)
            let textColor: NSColor = hoveredSection == .right(i) ? hoverText(.white) : luna.map { .fromRGB($0.placesText) } ?? .black
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            let textSize = (item.title as NSString).size(withAttributes: attrs)
            let textY = itemRect.midY - textSize.height / 2
            (item.title as NSString).draw(at: NSPoint(x: textX, y: textY), withAttributes: attrs)
            if item.submenuItems?.isEmpty == false {   // a folder: the small black arrow at the right
                textColor.setFill()
                let ax = itemRect.maxX - 10, ay = itemRect.midY
                let tri = NSBezierPath(); tri.move(to: NSPoint(x: ax, y: ay - 4)); tri.line(to: NSPoint(x: ax + 4, y: ay)); tri.line(to: NSPoint(x: ax, y: ay + 4)); tri.close(); tri.fill()
            }
        }

        // 6. Footer — blue gradient with Log Off / Turn Off Computer
        let footerRect = NSRect(
            x: bw, y: bw,
            width: innerRect.width, height: footerHeight
        )
        let footerPath = NSBezierPath()
        let btmRadius: CGFloat = 3
        footerPath.move(to: NSPoint(x: footerRect.minX + btmRadius, y: footerRect.maxY))
        footerPath.line(to: NSPoint(x: footerRect.maxX - btmRadius, y: footerRect.maxY))
        footerPath.line(to: NSPoint(x: footerRect.maxX, y: footerRect.maxY))
        footerPath.line(to: NSPoint(x: footerRect.maxX, y: footerRect.minY + btmRadius))
        footerPath.curve(to: NSPoint(x: footerRect.maxX - btmRadius, y: footerRect.minY),
                         controlPoint1: NSPoint(x: footerRect.maxX, y: footerRect.minY),
                         controlPoint2: NSPoint(x: footerRect.maxX, y: footerRect.minY))
        footerPath.line(to: NSPoint(x: footerRect.minX + btmRadius, y: footerRect.minY))
        footerPath.curve(to: NSPoint(x: footerRect.minX, y: footerRect.minY + btmRadius),
                         controlPoint1: NSPoint(x: footerRect.minX, y: footerRect.minY),
                         controlPoint2: NSPoint(x: footerRect.minX, y: footerRect.minY))
        footerPath.line(to: NSPoint(x: footerRect.minX, y: footerRect.maxY))
        footerPath.close()

        let footerGrad = NSGradient(starting: footerBottom, ending: footerTop)
        if let luna {
            NSGraphicsContext.saveGraphicsState(); footerPath.addClip()
            luna.footer.draw(in: footerRect, flipped: false)
            NSGraphicsContext.restoreGraphicsState()
        } else { footerGrad?.draw(in: footerPath, angle: 90) }

        // Top separator line on footer
        (slate ? NSColor.fromHex("#383E40") : luna.map { .fromRGB($0.menuBorder) } ?? NSColor(red: 0.08, green: 0.22, blue: 0.64, alpha: 1.0)).setStroke()
        let footerSepLine = NSBezierPath()
        footerSepLine.move(to: NSPoint(x: footerRect.minX, y: footerRect.maxY))
        footerSepLine.line(to: NSPoint(x: footerRect.maxX, y: footerRect.maxY))
        footerSepLine.lineWidth = 1
        footerSepLine.stroke()

        // Log Off button
        let btnFont = NSFont.systemFont(ofSize: 11)
        let btnY = footerRect.midY

        let logOffText = "Log Off"
        let logOffAttrs: [NSAttributedString.Key: Any] = [
            .font: btnFont,
            .foregroundColor: luna.map { .fromRGB($0.footerText) } ?? NSColor.white,
        ]
        let logOffSize = (logOffText as NSString).size(withAttributes: logOffAttrs)

        // Log Off icon
        let logOffIconSize = footerIconSize
        let logOffTotalWidth = logOffIconSize + 4 + logOffSize.width
        let buttons = footerButtons()
        let logOffStartX = buttons.logOff.midX - logOffTotalWidth / 2

        if hoveredSection == .logOff {
            let hoverRect = buttons.logOff
            NSColor.white.withAlphaComponent(0.1).setFill()
            NSBezierPath(rect: hoverRect).fill()
        }

        // Draw log off icon — authentic XP icon
        let logOffIconRect = NSRect(x: logOffStartX, y: btnY - logOffIconSize / 2,
                                     width: logOffIconSize, height: logOffIconSize)
        if let logOffImg = data.logOffIcon {
            logOffImg.draw(in: logOffIconRect)
        } else if let logOffImg = NSImage(systemSymbolName: "rectangle.portrait.and.arrow.right", accessibilityDescription: "Log Off") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            if let configured = logOffImg.withSymbolConfiguration(config) {
                configured.draw(in: logOffIconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }
        }
        (logOffText as NSString).draw(
            at: NSPoint(x: logOffStartX + logOffIconSize + 4, y: btnY - logOffSize.height / 2),
            withAttributes: logOffAttrs
        )

        // Turn Off Computer button
        let shutDownText = "Turn Off Computer"
        let shutDownAttrs = logOffAttrs
        let shutDownSize = (shutDownText as NSString).size(withAttributes: shutDownAttrs)

        let shutDownIconSize = footerIconSize
        let shutDownTotalWidth = shutDownIconSize + 4 + shutDownSize.width
        let shutDownStartX = buttons.shutDown.midX - shutDownTotalWidth / 2

        if hoveredSection == .shutDown {
            let hoverRect = buttons.shutDown
            NSColor.white.withAlphaComponent(0.1).setFill()
            NSBezierPath(rect: hoverRect).fill()
        }

        // Draw shut down icon — authentic XP icon
        let shutDownIconRect = NSRect(x: shutDownStartX, y: btnY - shutDownIconSize / 2,
                                       width: shutDownIconSize, height: shutDownIconSize)
        if let shutDownImg = data.shutDownIcon {
            shutDownImg.draw(in: shutDownIconRect)
        } else {
            // Fallback: red circle with power symbol
            NSColor(red: 0.90, green: 0.20, blue: 0.15, alpha: 1.0).setFill()
            NSBezierPath(ovalIn: shutDownIconRect.insetBy(dx: 1, dy: 1)).fill()
            if let shutDownImg = NSImage(systemSymbolName: "power", accessibilityDescription: "Turn Off") {
                let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
                if let configured = shutDownImg.withSymbolConfiguration(config) {
                    configured.draw(in: shutDownIconRect.insetBy(dx: 2, dy: 2), from: .zero, operation: .sourceOver, fraction: 1.0)
                }
            }
        }
        (shutDownText as NSString).draw(
            at: NSPoint(x: shutDownStartX + shutDownIconSize + 4, y: btnY - shutDownSize.height / 2),
            withAttributes: shutDownAttrs
        )
    }
}

// MARK: - Windows 7 Aero Start Menu

/// Authentic Win7 two-column Aero menu: white program list (left) + frosted-glass places
/// column (right) with the account picture, "All Programs", a search field, and a single
/// "Shut down" split-button. Reuses `XPMenuData` (leftItems = programs w/ icons, rightItems =
/// places, title only). Frosted glass comes from an NSVisualEffectView placed behind this view
/// by `StartMenuPanel.showWin7`; the right column is painted translucent so the blur shows.
/// Windows 7's Start menu, its pure parts (Lastenheft 38, W04): the left column's pins and
/// recently used programs, All Programs' folders opened in place, and Shut down beside its arrow.
enum Win7StartMenu {
    /// The programs used last by Spotlight's own record (kMDItemLastUsedDate), newest first: macOS's
    /// Recent Items list is often unreadable for RetroMac, and this is measured use too.
    /// shortcut: a synchronous query on opening the menu (tens of ms), make it async if it lags.
    static func lastUsedApps(limit: Int = 20) -> [String] {
        let roots = ["/Applications/", "/System/Applications/", NSHomeDirectory() + "/Applications/"]
        guard let q = MDQueryCreate(kCFAllocatorDefault, "kMDItemContentType == 'com.apple.application-bundle' && kMDItemLastUsedDate >= $time.today(-60)" as CFString,
                                    nil, nil) else { return [] }
        MDQuerySetSearchScope(q, roots as CFArray, 0)
        guard MDQueryExecute(q, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        var found: [(path: String, used: Date)] = []
        for i in 0..<MDQueryGetResultCount(q) {
            guard let raw = MDQueryGetResultAtIndex(q, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  let used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date,
                  path.components(separatedBy: ".app/").count == 1 else { continue }   // not a helper inside an app
            found.append((path, used))
        }
        return found.sorted { $0.used > $1.used }.prefix(limit).compactMap { Bundle(path: $0.path)?.bundleIdentifier }
    }

    /// The pins first, then the recently used programs that are not pinned, together at most `limit`.
    static func leftColumn(pins: [String], recent: [String], limit: Int = 10) -> (pins: [String], frequent: [String]) {
        var p: [String] = []
        for id in pins where !p.contains(id) && p.count < limit { p.append(id) }
        var f: [String] = []
        for id in recent where !p.contains(id) && !f.contains(id) && p.count + f.count < limit { f.append(id) }
        return (p, f)
    }

    /// All Programs as Windows 7 showed it in the menu itself: a folder's entries under it,
    /// indented, once it is open. `key` names a folder by its path of titles.
    static func flatten(_ items: [StartMenuPanel.MenuItem], expanded: Set<String>, depth: Int = 0,
                        parent: String = "") -> [(item: StartMenuPanel.MenuItem, depth: Int, key: String)] {
        var out: [(item: StartMenuPanel.MenuItem, depth: Int, key: String)] = []
        for it in items where !it.isSeparator {
            let key = parent + "/" + it.title
            out.append((it, depth, key))
            if let sub = it.submenuItems, !sub.isEmpty, expanded.contains(key) {
                out += flatten(sub, expanded: expanded, depth: depth + 1, parent: key)
            }
        }
        return out
    }

    /// Shut down and, 1 to its right, the 22-wide arrow that only opens the options (7-Start.png).
    static func shutDownRects(button: NSRect) -> (button: NSRect, arrow: NSRect) {
        (button, NSRect(x: button.maxX + 1, y: button.minY, width: 22, height: button.height))
    }
}

#if DEBUG
extension StartMenuPanel {
    /// The Aero menu's view alone, for tests: no panel on the screen and no keys held. `type` is the keyboard's way in.
    static func aeroViewForTesting(_ data: XPMenuData, room: CGFloat, onDismiss: @escaping () -> Void) -> (view: NSView, type: (String) -> Void) {
        let v = Win7StartMenuContentView(data: data, room: room)
        v.onDismiss = onDismiss
        v.frame = NSRect(origin: .zero, size: v.fittingSize)
        return (v, { v.type($0) })
    }
}
#endif

/// Vista's Start menu (document 77, V05), in points: the body 406 x 514 with eleven programs, the
/// light list 251 wide from 8, the right column 139 from 261, search and the buttons 13 over the bar.
enum VistaStartMenu {
    static let width: CGFloat = 406, body: CGFloat = 514, overhang: CGFloat = 24
    static let rows = 11, row: CGFloat = 38, compact: CGFloat = 19, separator: CGFloat = 5
    static let allPrograms: CGFloat = 29, search: CGFloat = 25, foot: CGFloat = 13, searchGap: CGFloat = 10
    static let listX: CGFloat = 8, listWidth: CGFloat = 251, placesX: CGFloat = 261, placesWidth: CGFloat = 139
    static let place: CGFloat = 35, minPlace: CGFloat = 22
    static let power = NSSize(width: 52, height: 25), arrow: CGFloat = 22

    /// Where things stand for a bar at `unit` with `room` points over it: the foot keeps 3 clear of
    /// the orb, and a low screen takes rows from the list, never the search or the buttons.
    static func measure(unit: CGFloat, room: CGFloat) -> (rows: Int, foot: CGFloat, gap: CGFloat, body: CGFloat) {
        let foot = max(Self.foot, VistaTaskbar.overhang * unit + VistaTaskbar.orbAir)
        let gap = max(4, searchGap - (foot - Self.foot))
        // What is not the list: glass 8, panel edge 3, the line, All Programs, 2, the gap, search.
        let rest = 8 + 3 + separator + 1 + allPrograms + 2 + gap + search + foot
        let fit = Int((room - overhang - 4 - rest) / row)
        let rows = min(Self.rows, max(2, fit))
        return (rows, foot, gap, rest + CGFloat(rows) * row)
    }
}

private final class Win7StartMenuContentView: NSView, StartMenuPanel.SubmenuHost {
    private let data: StartMenuPanel.XPMenuData
    var onDismiss: (() -> Void)?

    /// Vista's own measures; nil is Windows 7.
    private let vista: (rows: Int, foot: CGFloat, gap: CGFloat, body: CGFloat)?
    /// The left list, shortened where a low screen has no room for all of Vista's rows.
    private let startList: [StartMenuPanel.MenuItem]
    /// What the main button does: Vista's sleeps, 7's shuts down.
    private var mainCommand: SessionCommand { vista != nil ? .sleep : .shutDown }
    private var menuWidth: CGFloat { vista != nil ? VistaStartMenu.width : 420 }
    private let leftColW: CGFloat = 244
    private let topPad: CGFloat = 12
    private let progH: CGFloat = 38
    /// All Programs and search results: Windows 7's small rows with 16 icons.
    private var compactH: CGFloat { vista != nil ? VistaStartMenu.compact : 24 }
    private var sepH: CGFloat { vista != nil ? VistaStartMenu.separator : 9 }
    private let arrowW: CGFloat = 22
    private let placeH: CGFloat = 26
    private let avatarSize: CGFloat = 48
    private let nameH: CGFloat = 18
    private let searchH: CGFloat = 32
    private let allProgH: CGFloat = 30
    private let shutH: CGFloat = 28
    private var radius: CGFloat { Self.radiusConst }
    var overhang: CGFloat { vista != nil ? VistaStartMenu.overhang : Self.overhangConst }   // account picture sticks out above the top edge
    private let frameGutter: CGFloat = 8                    // dark glass border around the inset white panel
    private var rightColW: CGFloat { menuWidth - leftColW }

    fileprivate enum Hover: Equatable { case left(Int), arrow(Int), right(Int), jump(Int), allPrograms, search, clearSearch, shutDown, lock, shutDownArrow }
    private var hovered: Hover?
    private var tracking: NSTrackingArea?

    private struct Row {
        var item: StartMenuPanel.MenuItem
        var depth = 0
        var key = ""
        var header = false
        var selectable: Bool { !item.isSeparator && !header }
    }

    /// The recent documents of each program in the left column, read once when the menu opens:
    /// those with some get the arrow that shows them in the right column.
    private let jumpDocs: [Int: [(title: String, path: String)]]
    /// The left row whose documents the right column shows.
    private var jumpFor: Int? { didSet { if jumpFor != oldValue { needsDisplay = true } } }

    init(data: StartMenuPanel.XPMenuData, room: CGFloat) {
        self.data = data
        vista = data.vista.map { VistaStartMenu.measure(unit: $0.unit, room: room) }
        var list = data.leftItems
        if let vista {   // the rows that fit; a line left at the end goes too
            var n = 0
            list = list.filter { it in if !it.isSeparator { n += 1 }; return n <= vista.rows }
            while list.last?.isSeparator == true { list.removeLast() }
        }
        startList = list
        var docs: [Int: [(title: String, path: String)]] = [:]
        // Vista's programs have no lists of their own: documents come from Recent Items and the search.
        for (i, it) in (data.vista == nil ? data.leftItems : []).enumerated() {
            if let bid = it.bundleID {
                let d = JumpList.recentDocuments(bundleID: bid)
                if !d.isEmpty { docs[i] = d }
            }
        }
        jumpDocs = docs
        super.init(frame: .zero)
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        mdQuery?.stop()
        if let mdObserver { NotificationCenter.default.removeObserver(mdObserver) }
    }

    /// Windows 7 has no All Programs flyout. Clicking the row swaps the left pane for the
    /// program list in place and turns the row into "Back"; the list scrolls inside the pane
    /// and its folders open where they are.
    private var showingAllPrograms = false
    private var expanded: Set<String> = []
    /// The first row shown of a list longer than the pane.
    private var scroll = 0

    /// What has been typed into the search box; the left pane shows what matches it.
    private(set) var query = ""
    private var results: [StartMenuPanel.MenuItem] = []
    private var docResults: [StartMenuPanel.MenuItem] = []
    private var mdQuery: NSMetadataQuery?
    private var mdObserver: NSObjectProtocol?
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var compact: Bool { showingAllPrograms || searching }

    func type(_ text: String) { setQuery(query + text) }
    func deleteBackward() { if !query.isEmpty { setQuery(String(query.dropLast())) } }

    private func setQuery(_ q: String) {
        query = q
        scroll = 0
        jumpFor = nil
        let t = q.trimmingCharacters(in: .whitespaces)
        results = t.isEmpty ? [] : StartMenuSearch.results(for: q, limit: 30)
        searchDocuments(t)
        // Return opens the first match, as on Windows 7.
        hovered = rows.firstIndex { $0.selectable && $0.item.action != nil }.map { .left($0) }
        needsDisplay = true
    }

    /// Documents whose name holds the query, from Spotlight, in their own group under the programs.
    private func searchDocuments(_ q: String) {
        mdQuery?.stop()
        if let mdObserver { NotificationCenter.default.removeObserver(mdObserver) }
        mdQuery = nil; mdObserver = nil
        docResults = []
        guard q.count >= 2 else { return }
        let mq = NSMetadataQuery()
        mq.predicate = NSPredicate(format: "%K CONTAINS[cd] %@ AND %K != %@", NSMetadataItemDisplayNameKey, q,
                                   NSMetadataItemContentTypeKey, "com.apple.application-bundle")
        mq.searchScopes = [NSMetadataQueryUserHomeScope]
        mdObserver = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: mq, queue: .main) { [weak self, weak mq] _ in
            guard let self, let mq, mq === self.mdQuery else { return }
            mq.disableUpdates()
            let paths = (0..<min(mq.resultCount, 6)).compactMap { (mq.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String }
            mq.stop()
            self.docResults = paths.map { path in
                let icon = NSWorkspace.shared.icon(forFile: path)
                return StartMenuPanel.MenuItem(title: FileManager.default.displayName(atPath: path), icon: icon,
                                               action: { NSWorkspace.shared.open(URL(fileURLWithPath: path)) })
            }
            self.needsDisplay = true
        }
        mdQuery = mq
        mq.start()
    }

    private var rows: [Row] {
        if searching {
            var out = results.map { Row(item: $0) }
            if !docResults.isEmpty {
                out.insert(Row(item: .init(title: "Programs"), header: true), at: 0)
                out.append(Row(item: .init(title: "Documents"), header: true))
                out += docResults.map { Row(item: $0) }
            }
            return out
        }
        if showingAllPrograms {
            return Win7StartMenu.flatten(data.allProgramsItems ?? [], expanded: expanded).map { Row(item: $0.item, depth: $0.depth, key: $0.key) }
        }
        return startList.map { Row(item: $0) }
    }

    private func height(of r: Row) -> CGFloat { r.item.isSeparator ? sepH : compact ? compactH : progH }

    /// The pane keeps the height it opened with, like the real one: the start list's.
    private var listHeight: CGFloat {
        if let vista { return VistaStartMenu.separator + CGFloat(vista.rows) * progH }
        return max(4 * progH, data.leftItems.map { $0.isSeparator ? sepH : progH }.reduce(0, +))
    }
    private var visibleCount: Int { max(1, Int(listHeight / compactH)) }

    private var places: [StartMenuPanel.MenuItem] { data.rightItems.filter { !$0.isSeparator } }

    private var bodyHeight: CGFloat {
        if let vista { return vista.body }
        let left = topPad + listHeight + 8 + 1 + allProgH + 8 + searchH + 10
        let right = topPad + avatarSize * 0.55 + 6 + nameH + 10 + CGFloat(places.count) * placeH + 12 + shutH + 10
        return ceil(max(left, right))
    }
    // Total view = the menu body + the top overhang strip the avatar sticks out into.
    override var fittingSize: NSSize { NSSize(width: menuWidth, height: bodyHeight + overhang) }

    static let overhangConst: CGFloat = 26   // the picture and its 5-point glass frame
    static let radiusConst: CGFloat = 8
    /// Blur mask covering only the rounded menu body — the top `overhang` strip (where the account
    /// picture sticks out over the desktop) stays clear.
    static func bodyMask(size: NSSize, overhang: CGFloat) -> NSImage {
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: size.width, height: size.height - overhang),
                     xRadius: radiusConst, yRadius: radiusConst).fill()
        img.unlockFocus()
        return img
    }

    private struct Layout {
        var body = NSRect.zero, white = NSRect.zero, list = NSRect.zero
        var rows: [(index: Int, rect: NSRect)] = []
        var places: [NSRect] = []
        var jump = NSRect.zero
        var jumpRows: [NSRect] = []
        var avatar = NSRect.zero, name = NSRect.zero
        var allPrograms = NSRect.zero, search = NSRect.zero, shutDown = NSRect.zero, lock = NSRect.zero, shutDownArrow = NSRect.zero
    }
    private func vistaRects(_ v: (rows: Int, foot: CGFloat, gap: CGFloat, body: CGFloat)) -> Layout {
        typealias V = VistaStartMenu
        var L = Layout()
        L.body = NSRect(x: 0, y: 0, width: menuWidth, height: v.body)
        L.search = NSRect(x: V.listX, y: v.foot, width: V.listWidth, height: V.search)
        L.white = NSRect(x: V.listX, y: L.search.maxY + v.gap, width: V.listWidth, height: v.body - 8 - L.search.maxY - v.gap)
        L.allPrograms = NSRect(x: L.white.minX, y: L.white.minY + 2, width: L.white.width, height: V.allPrograms)
        L.list = NSRect(x: L.white.minX, y: L.allPrograms.maxY + 1, width: L.white.width, height: listHeight)
        let all = rows
        var y = L.list.maxY
        for i in compact ? scroll..<min(all.count, scroll + visibleCount) : 0..<all.count {
            let h = height(of: all[i])
            L.rows.append((i, NSRect(x: L.white.minX, y: y - h, width: L.white.width, height: h)))
            y -= h
        }
        L.avatar = NSRect(x: V.placesX + (V.placesWidth - avatarSize) / 2, y: v.body + V.overhang - 5 - avatarSize, width: avatarSize, height: avatarSize)
        // The buttons end level with the search: sleep, lock, the arrow.
        let w = V.power.width * 2 + V.arrow + 2
        L.shutDown = NSRect(x: V.placesX + (V.placesWidth - w) / 2, y: v.foot, width: V.power.width, height: V.power.height)
        L.lock = L.shutDown.offsetBy(dx: V.power.width + 1, dy: 0)
        L.shutDownArrow = NSRect(x: L.lock.maxX + 1, y: v.foot, width: V.arrow, height: V.power.height)
        let top = L.avatar.minY - 9, free = top - L.shutDown.maxY - 8
        let h = min(V.place, max(V.minPlace, free / CGFloat(max(1, places.count))))
        for i in places.indices where CGFloat(i + 1) * h <= free + 0.5 {   // the last places go first
            L.places.append(NSRect(x: V.placesX, y: top - CGFloat(i + 1) * h, width: V.placesWidth, height: h))
        }
        return L
    }

    private func computeRects() -> Layout {
        if let vista { return vistaRects(vista) }
        var L = Layout()
        // The menu body sits below the transparent overhang strip; the avatar straddles its top edge.
        let body = NSRect(x: bounds.minX, y: bounds.minY, width: menuWidth, height: bounds.height - overhang)
        L.body = body
        // White program panel, inset by the glass gutter (right edge meets the column divider).
        let white = NSRect(x: body.minX + frameGutter, y: body.minY + frameGutter,
                           width: leftColW - frameGutter, height: body.height - frameGutter * 2)
        L.white = white
        L.search = NSRect(x: white.minX + 8, y: white.minY + 8, width: white.width - 16, height: searchH)
        L.allPrograms = NSRect(x: white.minX, y: L.search.maxY + 8, width: white.width, height: allProgH)
        L.list = NSRect(x: white.minX, y: L.allPrograms.maxY + 1, width: white.width, height: white.maxY - 6 - L.allPrograms.maxY - 1)
        let all = rows
        let range = compact ? scroll..<min(all.count, scroll + visibleCount) : 0..<all.count
        var y = white.maxY - 6
        for i in range {
            let h = height(of: all[i])
            L.rows.append((i, NSRect(x: white.minX, y: y - h, width: white.width, height: h)))
            y -= h
        }
        // Avatar centered over the right (dark) column, centered on the body's top edge (~40% above).
        let avX = body.minX + leftColW + (rightColW - avatarSize) / 2
        let avY = body.maxY - avatarSize * 0.6
        L.avatar = NSRect(x: avX, y: avY, width: avatarSize, height: avatarSize)
        L.name = NSRect(x: body.minX + leftColW, y: avY - nameH - 2, width: rightColW, height: nameH)
        var ry = L.name.minY - 10
        for _ in places { L.places.append(NSRect(x: body.minX + leftColW, y: ry - placeH, width: rightColW, height: placeH)); ry -= placeH }
        let font = font(12, false)
        let buttonW = max(80, ("Shut down" as NSString).size(withAttributes: [.font: font]).width + 22)
        let sd = Win7StartMenu.shutDownRects(button: NSRect(x: body.minX + leftColW + 12, y: body.minY + 8, width: buttonW, height: shutH))
        L.shutDown = sd.button
        L.shutDownArrow = sd.arrow
        // A program's documents take the right column's place, from under the picture to above Shut down.
        L.jump = NSRect(x: body.minX + leftColW + 4, y: L.shutDown.maxY + 8,
                        width: rightColW - 4 - frameGutter, height: white.maxY - 4 - (L.shutDown.maxY + 8))
        var jy = L.jump.maxY - 30
        for _ in jumpDocs[jumpFor ?? -1] ?? [] where jy - compactH >= L.jump.minY {
            L.jumpRows.append(NSRect(x: L.jump.minX, y: jy - compactH, width: L.jump.width, height: compactH)); jy -= compactH
        }
        return L
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(t); tracking = t
        removeAllToolTips()
        guard vista != nil else { return }
        let L = computeRects()
        addToolTip(L.shutDown, text: mainCommand.spoken)
        addToolTip(L.lock, text: SessionCommand.lock.spoken)
        addToolTip(L.shutDownArrow, text: "Power options")
    }
    override func mouseMoved(with event: NSEvent) {
        let h = sectionAt(convert(event.locationInWindow, from: nil))
        // On the arrow the program's documents come; on another program they go.
        if case .arrow(let i)? = h { jumpFor = i }
        if case .left(let i)? = h, jumpFor != nil, i != jumpFor { jumpFor = nil }
        if h != hovered {
            hovered = h; needsDisplay = true
            // A place shown as a menu (Music with the streams) opens under the pointer, as 7's did.
            if case .right(let i)? = h, places[i].submenuItems?.isEmpty == false { openPlaceMenu(i) }
            else if h != nil, h != .shutDownArrow, submenuPanel != nil, flyoutFor != nil { dismissSubmenu() }
        }
    }
    /// The place whose menu is open (nil: none, or the Shut down options).
    private var flyoutFor: Int?
    private func openPlaceMenu(_ i: Int) {
        if flyoutFor == i, submenuPanel != nil { return }
        dismissSubmenu()
        let r = computeRects().places[i]
        submenuPanel = makeProgramsFlyout(items: places[i].submenuItems ?? [], style: .xp, bottomLeft: NSPoint(x: r.maxX - 4, y: r.maxY),
                                          in: self, topAligned: true, title: places[i].title, onDismiss: { [weak self] in self?.onDismiss?() })
        flyoutFor = submenuPanel == nil ? nil : i
    }
    override func mouseExited(with event: NSEvent) { hovered = nil; needsDisplay = true }

    override func scrollWheel(with event: NSEvent) {
        guard compact else { return }
        let lines = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / compactH : event.scrollingDeltaY
        guard abs(lines) >= 0.5 else { return }
        scrollTo(scroll - Int(lines.rounded()))
    }

    private func scrollTo(_ first: Int) {
        let maxFirst = max(0, rows.count - visibleCount)
        let s = min(max(0, first), maxFirst)
        if s != scroll { scroll = s; needsDisplay = true }
    }

    private func sectionAt(_ p: NSPoint) -> Hover? {
        let L = computeRects()
        for (i, r) in L.rows where r.contains(p) {
            guard rows[i].selectable else { return nil }
            if !compact, jumpDocs[i] != nil, p.x >= r.maxX - arrowW - 2 { return .arrow(i) }
            return .left(i)
        }
        if jumpFor != nil {
            for (i, r) in L.jumpRows.enumerated() where r.contains(p) { return .jump(i) }
        } else {
            for (i, r) in L.places.enumerated() where r.contains(p) { return .right(i) }
        }
        if L.allPrograms.contains(p) { return .allPrograms }
        if L.search.contains(p) { return !query.isEmpty && p.x >= L.search.maxX - 26 ? .clearSearch : .search }
        if L.lock.contains(p) { return .lock }
        if L.shutDownArrow.contains(p) { return .shutDownArrow }
        if L.shutDown.contains(p) { return .shutDown }
        return nil
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let orb = orbRect, VistaTaskbar.onOrb(p, orb) { onDismiss?(); return }   // the orb closes what it opened
        guard let h = sectionAt(p) else { return }
        choose(h)
    }
    /// The taskbar's orb in this view: the menu lies over the bar's window and shows its upper part.
    private var orbRect: NSRect? {
        guard let u = data.vista?.unit, VistaTaskbar.overhangs else { return nil }
        return NSRect(x: VistaTaskbar.orbLeft * u, y: -VistaTaskbar.bar * u, width: VistaTaskbar.orb * u, height: VistaTaskbar.orb * u)
    }

    /// VoiceOver gets the program list (or All Programs, when it is showing), the places,
    /// All Programs/Back, the search field and Shut down as menu items from `computeRects`.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        let L = computeRects()
        var parts: [AccessibleHotspot] = []
        func add(_ label: String, _ rect: NSRect, _ h: Hover) {
            parts.append(AccessibleHotspot.make(in: self, label: label, rect: rect, role: .menuItem) { [weak self] in self?.choose(h) })
        }
        let all = rows
        for (i, r) in L.rows where all[i].selectable {
            add(all[i].item.title, r, .left(i))
            if !compact, jumpDocs[i] != nil {
                add("\(all[i].item.title) recent items", NSRect(x: r.maxX - arrowW, y: r.minY, width: arrowW, height: r.height), .arrow(i))
            }
        }
        if let j = jumpFor, let docs = jumpDocs[j] {
            for (i, r) in L.jumpRows.enumerated() { add(docs[i].title, r, .jump(i)) }
        } else {
            for (i, r) in L.places.enumerated() { add(places[i].title, r, .right(i)) }
        }
        add(showingAllPrograms ? "Back" : "All Programs", L.allPrograms, .allPrograms)
        if !query.isEmpty { add("Clear search", NSRect(x: L.search.maxX - 26, y: L.search.minY, width: 26, height: L.search.height), .clearSearch) }
        if vista != nil {
            add(query.isEmpty ? "Start Search" : "Search: \(query)", L.search, .search)
            add(mainCommand.spoken, L.shutDown, .shutDown)
            add(SessionCommand.lock.spoken, L.lock, .lock)
            add("Power options", L.shutDownArrow, .shutDownArrow)
        } else {
            add(query.isEmpty ? "Search programs and files" : "Search: \(query)", L.search, .search)
            add("Shut down", L.shutDown, .shutDown)
            add("Shut down options", L.shutDownArrow, .shutDownArrow)
        }
        axParts = parts
        return parts
    }

    private func choose(_ h: Hover) {
        switch h {
        case .left(let i):
            let row = rows[i]
            guard row.selectable else { return }
            // A folder of All Programs opens and closes where it is.
            if let sub = row.item.submenuItems, !sub.isEmpty {
                if expanded.contains(row.key) { expanded.remove(row.key) } else { expanded.insert(row.key) }
                scrollTo(scroll)
                needsDisplay = true
                return
            }
            guard let action = row.item.action, row.item.isEnabled else { return }   // "No items match your search."
            action(); onDismiss?()
        case .arrow(let i):
            jumpFor = jumpFor == i ? nil : i
        case .jump(let i):
            guard let j = jumpFor, let docs = jumpDocs[j], i < docs.count else { return }
            let url = URL(fileURLWithPath: docs[i].path)
            if let bid = data.leftItems[j].bundleID, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(url)
            }
            onDismiss?()
        case .right(let i):
            if places[i].submenuItems?.isEmpty == false {
                if flyoutFor == i, submenuPanel != nil { dismissSubmenu() } else { openPlaceMenu(i) }
                return
            }
            places[i].action?(); onDismiss?()
        case .allPrograms:
            // Navigate in place; never dismiss — Back has to stay reachable.
            if let items = data.allProgramsItems, !items.isEmpty {
                showingAllPrograms.toggle()
                expanded = []; scroll = 0; jumpFor = nil
                hovered = vista != nil ? .allPrograms : nil
                needsDisplay = true
            } else {
                data.allProgramsAction?()
            }
        case .search: break   // the box takes what is typed; only its × clears it
        case .clearSearch: setQuery("")
        // One command for the mouse, the keyboard and VoiceOver; after the menu is gone, since it may ask.
        case .shutDown: run(mainCommand)
        case .lock: run(.lock)
        case .shutDownArrow:
            // Only the options open here; none of them runs before it is chosen.
            if submenuPanel != nil, flyoutFor == nil { dismissSubmenu(); return }
            dismissSubmenu()
            let r = computeRects().shutDownArrow
            submenuPanel = makeProgramsFlyout(items: data.shutDownOptions ?? [], style: .xp, bottomLeft: NSPoint(x: r.maxX, y: r.minY),
                                              in: self, title: vista != nil ? "Power options" : "Shut down options", onDismiss: { [weak self] in self?.onDismiss?() })
        }
    }
    /// What this Mac cannot do stays where it is, with its reason; nothing else runs for it.
    private func run(_ command: SessionCommand) {
        if command.unavailable != nil { MenuKeyboard.announce(command.spoken); return }
        onDismiss?()
        DispatchQueue.main.async { command.run() }
    }
    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard case let .left(i)? = sectionAt(p), let bid = rows[i].item.bundleID else { return }
        CustomIconPicker.present(for: bid, in: self, at: p) { [weak self] in self?.onDismiss?() }
    }

    private(set) var submenuPanel: StartMenuPanel?
    func dismissSubmenu() {
        submenuPanel?.dismiss()
        submenuPanel = nil
        flyoutFor = nil
    }

    private func font(_ sz: CGFloat, _ bold: Bool) -> NSFont {
        if vista != nil { return VistaTaskbar.font(sz, bold: bold) }
        return NSFont(name: bold ? "Segoe UI Bold" : "Segoe UI", size: sz)
            ?? NSFont(name: bold ? "Tahoma Bold" : "Tahoma", size: sz)
            ?? NSFont.systemFont(ofSize: sz, weight: bold ? .semibold : .regular)
    }
    private func text(_ s: String, _ p: NSPoint, _ f: NSFont, _ c: NSColor) {
        (s as NSString).draw(at: p, withAttributes: [.font: f, .foregroundColor: c])
    }
    private func text(_ s: String, in r: NSRect, _ f: NSFont, _ c: NSColor) {
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        (s as NSString).draw(in: r, withAttributes: [.font: f, .foregroundColor: c, .paragraphStyle: para])
    }

    override func draw(_ dirtyRect: NSRect) {
        let L = computeRects()
        let body = L.body, white = L.white
        func rr(_ r: NSRect, _ rad: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad) }
        let darkText = NSColor(white: 0.1, alpha: 1)
        let hoverFill = NSColor(srgbRed: 0.82, green: 0.90, blue: 0.99, alpha: 1)
        let hoverEdge = NSColor(srgbRed: 0.55, green: 0.75, blue: 0.95, alpha: 1)
        func highlight(_ r: NSRect) {
            hoverFill.setFill(); rr(r, 3).fill()
            hoverEdge.setStroke(); let hp = rr(r, 3); hp.lineWidth = 1; hp.stroke()
        }

        // Outer glow, then clip to the menu body (the top overhang strip stays clear for the avatar).
        NSColor(white: 1, alpha: 0.35).setStroke()
        let glow = rr(body.insetBy(dx: -1, dy: -1), radius + 1); glow.lineWidth = 1.5; glow.stroke()
        NSGraphicsContext.current?.saveGraphicsState()
        rr(body, radius).addClip()

        // Dark translucent glass = the whole body (frosted by the blur behind); this is the frame.
        let look = AeroLook.current, ink = look?.menuInk ?? .white
        if let look { look.drawMenu(in: body) } else { NSColor(srgbRed: 0.14, green: 0.17, blue: 0.22, alpha: 0.80).setFill(); body.fill() }
        NSColor(white: 1, alpha: 0.12).setFill(); NSRect(x: body.minX, y: body.maxY - 1.5, width: body.width, height: 1.5).fill()
        // Inset white program panel (glass gutter shows around its left/top/bottom).
        NSColor.white.setFill(); rr(white, 3).fill()

        // Left: the start list (pins, a line, recent programs), All Programs or the search results.
        let all = rows
        for (i, r) in L.rows {
            let row = all[i]
            if row.item.isSeparator {
                NSColor(white: 0.85, alpha: 1).setFill()
                NSRect(x: r.minX + 6, y: r.midY, width: r.width - 12, height: 1).fill()
                continue
            }
            if row.header {
                let f = font(12, true)
                text(row.item.title, NSPoint(x: r.minX + 10, y: r.midY - 8), f, NSColor(srgbRed: 0.12, green: 0.22, blue: 0.36, alpha: 1))
                let w = (row.item.title as NSString).size(withAttributes: [.font: f]).width
                NSColor(white: 0.85, alpha: 1).setFill()
                NSRect(x: r.minX + 18 + w, y: r.midY, width: max(0, r.width - 26 - w), height: 1).fill()
                continue
            }
            let hasArrow = !compact && jumpDocs[i] != nil
            if hovered == .left(i) || jumpFor == i { highlight(r.insetBy(dx: 2, dy: 1)) }
            if hasArrow {
                // The arrow's own box: lit under the pointer and while its documents are shown.
                let a = NSRect(x: r.maxX - arrowW - 2, y: r.minY + 1, width: arrowW, height: r.height - 2)
                if hovered == .arrow(i) || jumpFor == i { highlight(a.insetBy(dx: 1, dy: 1)) }
                let t = NSBezierPath()
                t.move(to: NSPoint(x: a.midX - 2, y: a.midY - 4)); t.line(to: NSPoint(x: a.midX + 2, y: a.midY))
                t.line(to: NSPoint(x: a.midX - 2, y: a.midY + 4)); t.close()
                NSColor(white: 0.3, alpha: 1).setFill(); t.fill()
            }
            let indent = CGFloat(row.depth) * 16
            let iconSide: CGFloat = compact ? 16 : vista != nil ? 32 : 26
            let iconX = r.minX + (compact ? 8 : 8) + indent
            if let icon = row.item.icon { icon.draw(in: NSRect(x: iconX, y: r.midY - iconSide / 2, width: iconSide, height: iconSide)) }
            let tx = iconX + iconSide + (compact ? 8 : 8)
            let color = row.item.isEnabled ? darkText : NSColor(white: 0.55, alpha: 1)
            text(row.item.title, in: NSRect(x: tx, y: r.midY - 8, width: r.maxX - tx - (hasArrow ? arrowW + 4 : 8), height: 17),
                 font(12, row.item.isBold), color)
        }
        // A list longer than the pane: Windows 7's thin scroll bar along its right edge.
        if compact, all.count > visibleCount {
            let track = NSRect(x: L.list.maxX - 7, y: L.list.minY + 2, width: 5, height: L.list.height - 4)
            NSColor(white: 0.93, alpha: 1).setFill(); rr(track, 2.5).fill()
            let frac = CGFloat(visibleCount) / CGFloat(all.count)
            let thumbH = max(16, track.height * frac)
            let top = track.maxY - (track.height - thumbH) * CGFloat(scroll) / CGFloat(max(1, all.count - visibleCount))
            NSColor(white: 0.66, alpha: 1).setFill(); rr(NSRect(x: track.minX, y: top - thumbH, width: track.width, height: thumbH), 2.5).fill()
        }
        if vista != nil {   // Vista's foot of the list, a shade darker
            NSColor.fromHex("#F3F7FA").setFill()
            NSRect(x: white.minX + 1, y: white.minY + 1, width: white.width - 2, height: L.allPrograms.maxY - white.minY - 1).fill()
        }
        // All Programs + separator
        NSColor(white: 0.82, alpha: 1).setFill(); NSRect(x: white.minX + 6, y: L.allPrograms.maxY, width: white.width - 12, height: 1).fill()
        if hovered == .allPrograms { if vista != nil { highlight(L.allPrograms.insetBy(dx: 2, dy: 1)) } else { hoverFill.setFill(); rr(L.allPrograms.insetBy(dx: 2, dy: 1), 3).fill() } }
        // The triangle points into the list on the way in and back out on the way home, and the
        // label changes with it: in Windows 7 this row IS the navigation.
        let ar = NSBezierPath()
        if showingAllPrograms {
            ar.move(to: NSPoint(x: white.minX + 16, y: L.allPrograms.midY - 5))
            ar.line(to: NSPoint(x: white.minX + 8, y: L.allPrograms.midY))
            ar.line(to: NSPoint(x: white.minX + 16, y: L.allPrograms.midY + 5))
        } else {
            ar.move(to: NSPoint(x: white.minX + 8, y: L.allPrograms.midY - 5))
            ar.line(to: NSPoint(x: white.minX + 16, y: L.allPrograms.midY))
            ar.line(to: NSPoint(x: white.minX + 8, y: L.allPrograms.midY + 5))
        }
        ar.close()
        (vista != nil ? darkText : NSColor(srgbRed: 0.30, green: 0.60, blue: 0.20, alpha: 1)).setFill(); ar.fill()
        text(showingAllPrograms ? "Back" : "All Programs",
             NSPoint(x: white.minX + 24, y: L.allPrograms.midY - 8), font(12, true), darkText)

        // Search field
        let sp = rr(L.search, 3)
        NSColor.white.setFill(); sp.fill()
        NSColor(white: 0.55, alpha: 1).setStroke(); sp.lineWidth = 1; sp.stroke()
        if query.isEmpty {
            let f = vista != nil ? NSFontManager.shared.convert(font(12, false), toHaveTrait: .italicFontMask) : font(11, false)
            text(vista != nil ? "Start Search" : "Search programs and files", NSPoint(x: L.search.minX + 8, y: L.search.midY - 7), f, NSColor(white: 0.5, alpha: 1))
            NSColor(srgbRed: 0.20, green: 0.45, blue: 0.75, alpha: 1).setStroke()
            let mp = NSBezierPath(ovalIn: NSRect(x: L.search.maxX - 19, y: L.search.midY - 5, width: 9, height: 9)); mp.lineWidth = 1.5
            if vista != nil { mp.move(to: NSPoint(x: L.search.maxX - 17.5, y: L.search.midY - 3.5)); mp.line(to: NSPoint(x: L.search.maxX - 21.5, y: L.search.midY - 7.5)) }
            mp.stroke()
        } else {
            // The typed text with a caret, and the × that clears it in place of the magnifier.
            let f = font(11, false)
            let shown = (query as NSString).size(withAttributes: [.font: f]).width > L.search.width - 34
                ? "…" + String(query.suffix(28)) : query
            text(shown, NSPoint(x: L.search.minX + 8, y: L.search.midY - 7), f, darkText)
            let cx = L.search.minX + 8 + (shown as NSString).size(withAttributes: [.font: f]).width + 1
            darkText.setFill(); NSRect(x: cx, y: L.search.midY - 7, width: 1, height: 14).fill()
            let x = NSBezierPath(); x.lineWidth = 1.5
            x.move(to: NSPoint(x: L.search.maxX - 18, y: L.search.midY - 4)); x.line(to: NSPoint(x: L.search.maxX - 10, y: L.search.midY + 4))
            x.move(to: NSPoint(x: L.search.maxX - 18, y: L.search.midY + 4)); x.line(to: NSPoint(x: L.search.maxX - 10, y: L.search.midY - 4))
            NSColor(white: 0.35, alpha: 1).setStroke(); x.stroke()
        }

        if let j = jumpFor, let docs = jumpDocs[j] {
            // A program's recent documents where the places were: a light panel, "Recent" over them.
            NSColor(white: 0.97, alpha: 1).setFill(); rr(L.jump, 3).fill()
            let f = font(12, true)
            text("Recent", NSPoint(x: L.jump.minX + 10, y: L.jump.maxY - 22), f, NSColor(srgbRed: 0.12, green: 0.22, blue: 0.36, alpha: 1))
            let w = ("Recent" as NSString).size(withAttributes: [.font: f]).width
            NSColor(white: 0.82, alpha: 1).setFill()
            NSRect(x: L.jump.minX + 18 + w, y: L.jump.maxY - 14, width: max(0, L.jump.width - 26 - w), height: 1).fill()
            for (i, r) in L.jumpRows.enumerated() {
                if hovered == .jump(i) { highlight(r.insetBy(dx: 3, dy: 1)) }
                NSWorkspace.shared.icon(forFile: docs[i].path).draw(in: NSRect(x: r.minX + 8, y: r.midY - 8, width: 16, height: 16))
                text(docs[i].title, in: NSRect(x: r.minX + 30, y: r.midY - 8, width: r.width - 38, height: 17), font(12, false), darkText)
            }
        } else {
            // Right: user name + places (text only, white; hover = translucent white pill)
            let nm = data.userName
            if vista == nil {   // Vista's is the first of the places
                let nmW = (nm as NSString).size(withAttributes: [.font: font(13, false)]).width
                text(nm, NSPoint(x: body.minX + leftColW + (rightColW - nmW) / 2, y: L.name.minY), font(13, false), ink)
            }
            for (i, r) in L.places.enumerated() {
                if hovered == .right(i) {
                    NSColor(white: 1, alpha: 0.16).setFill(); rr(r.insetBy(dx: 6, dy: 1), 3).fill()
                    NSColor(white: 1, alpha: 0.30).setStroke(); let hp = rr(r.insetBy(dx: 6, dy: 1), 3); hp.lineWidth = 1; hp.stroke()
                }
                if vista != nil { text(places[i].title, in: NSRect(x: r.minX + 12, y: r.midY - 8, width: r.width - 34, height: 17), font(12, false), ink) }
                else { text(places[i].title, NSPoint(x: r.minX + 16, y: r.midY - 8), font(12, places[i].isBold), ink) }
                if places[i].submenuItems?.isEmpty == false {   // shown as a menu: 7's small arrow at the right
                    let a = NSBezierPath(); a.move(to: NSPoint(x: r.maxX - 20, y: r.midY + 4))
                    a.line(to: NSPoint(x: r.maxX - 16, y: r.midY)); a.line(to: NSPoint(x: r.maxX - 20, y: r.midY - 4)); a.close()
                    ink.setFill(); a.fill()
                }
                if vista != nil {   // Vista's two lines: after the folders, and after the machine
                    if ["Games", "Network"].contains(places[i].title) {
                        NSColor(white: 0, alpha: 0.35).setFill(); NSRect(x: r.minX + 8, y: r.minY, width: r.width - 16, height: 1).fill()
                        NSColor(white: 1, alpha: 0.18).setFill(); NSRect(x: r.minX + 8, y: r.minY - 1, width: r.width - 16, height: 1).fill()
                    }
                } else if i < places.count - 1 { NSColor(white: 1, alpha: 0.08).setFill(); NSRect(x: r.minX + 12, y: r.minY, width: rightColW - 24, height: 1).fill() }
            }
        }

        // Shut down and its arrow, two buttons; Vista has a round-cornered orange power button and an arrow instead.
        let sd = L.shutDown, ab = L.shutDownArrow
        let arrowLit = hovered == .shutDownArrow || (submenuPanel != nil && flyoutFor == nil)
        if vista != nil {
            func glassy(_ r: NSRect, _ top: NSColor, _ foot: NSColor, dim: Bool = false) {
                let p = rr(r.insetBy(dx: 0.5, dy: 0.5), 3)
                NSGradient(starting: top, ending: foot)?.draw(in: p, angle: -90)
                NSGraphicsContext.current?.saveGraphicsState(); p.addClip()
                NSColor(white: 1, alpha: dim ? 0.08 : 0.22).setFill(); NSRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2).fill()
                NSGraphicsContext.current?.restoreGraphicsState()
                NSColor(white: 0, alpha: 0.65).setStroke(); p.lineWidth = 1; p.stroke()
                NSColor(white: 1, alpha: dim ? 0.12 : 0.3).setStroke(); let q = rr(r.insetBy(dx: 1.5, dy: 1.5), 2); q.lineWidth = 1; q.stroke()
            }
            func symbol(_ name: String, in r: NSRect, alpha: CGFloat) {
                guard let g = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 12, weight: .bold)) else { return }
                let t = NSImage(size: g.size, flipped: false) { r in g.draw(in: r); NSColor.white.set(); r.fill(using: .sourceAtop); return true }
                t.draw(in: NSRect(x: r.midX - g.size.width / 2, y: r.midY - g.size.height / 2, width: g.size.width, height: g.size.height),
                       from: .zero, operation: .sourceOver, fraction: alpha)
            }
            let grey = (top: NSColor(white: 0.55, alpha: 0.35), foot: NSColor(white: 0.1, alpha: 0.45))
            let sleeps = mainCommand.unavailable == nil
            let lit = hovered == .shutDown
            if sleeps { glassy(sd, .fromHex(lit ? "#FFB35C" : "#F0913A"), .fromHex(lit ? "#D9520F" : "#B83E06")) }
            else { glassy(sd, grey.top, grey.foot, dim: true) }
            symbol("power", in: sd, alpha: sleeps ? 1 : 0.4)
            // Focus shows on a button that cannot be used as well: its reason is read there.
            let canLock = SessionCommand.lock.unavailable == nil
            glassy(L.lock, grey.top, grey.foot, dim: !canLock)
            symbol("lock.fill", in: L.lock, alpha: canLock ? 1 : 0.4)
            glassy(ab, arrowLit ? NSColor(white: 0.85, alpha: 0.55) : NSColor(white: 0.6, alpha: 0.4), arrowLit ? NSColor(white: 0.4, alpha: 0.55) : grey.foot)
            for (h, r) in [(Hover.shutDown, sd), (.lock, L.lock), (.shutDownArrow, ab)] where hovered == h {
                NSColor(white: 1, alpha: 0.8).setStroke(); let p = rr(r.insetBy(dx: 1.5, dy: 1.5), 2); p.lineWidth = 1; p.stroke()
            }
        } else {
            // Aero glass as measured on 7's own button: a gloss fading to the middle, a dip under it,
            // a light line at the foot, a white rim inside a dark one.
            func glassButton(_ r: NSRect, lit: Bool) {
                let face = rr(r, 3), k: CGFloat = lit ? 1.5 : 1
                NSGraphicsContext.current?.saveGraphicsState(); face.addClip()
                NSGradient(colorsAndLocations: (NSColor(white: 1, alpha: 0.42 * k), 0), (NSColor(white: 1, alpha: 0.14 * k), 1))!
                    .draw(in: NSRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2), angle: -90)
                NSGradient(colorsAndLocations: (NSColor(white: 0, alpha: 0.10), 0), (NSColor(white: 0, alpha: 0), 0.7),
                           (NSColor(white: 1, alpha: lit ? 0.22 : 0.06), 0.85), (NSColor(white: 1, alpha: lit ? 0.45 : 0.32), 1))!
                    .draw(in: NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2), angle: -90)
                NSGraphicsContext.current?.restoreGraphicsState()
                NSColor(srgbRed: 0.08, green: 0.14, blue: 0.22, alpha: 0.6).setStroke(); let p = rr(r.insetBy(dx: 0.5, dy: 0.5), 3); p.lineWidth = 1; p.stroke()
                NSColor(white: 1, alpha: 0.45).setStroke(); let q = rr(r.insetBy(dx: 1.5, dy: 1.5), 2); q.lineWidth = 1; q.stroke()
            }
            glassButton(sd, lit: hovered == .shutDown)
            glassButton(ab, lit: arrowLit)
            let f = font(12, false)
            let w = ("Shut down" as NSString).size(withAttributes: [.font: f]).width
            text("Shut down", NSPoint(x: sd.midX - w / 2, y: sd.midY - 8), f, ink)
        }
        let sar = NSBezierPath()
        sar.move(to: NSPoint(x: ab.midX - 2, y: ab.midY - 4))
        sar.line(to: NSPoint(x: ab.midX + 2, y: ab.midY))
        sar.line(to: NSPoint(x: ab.midX - 2, y: ab.midY + 4)); sar.close()
        if vista == nil { NSColor(white: 0, alpha: 0.55).setStroke(); sar.lineWidth = 1; sar.stroke() }
        NSColor.white.setFill(); sar.fill()

        NSGraphicsContext.current?.restoreGraphicsState()

        // The menu's window lies over the bar's: the orb stands before it all the same.
        if let orb = data.vista?.orb, let r = orbRect {
            orb.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        }
        // Avatar LAST, outside the body clip so it straddles (sticks out above) the top edge.
        let av = L.avatar
        // Vista: what the pointer is on takes the account picture's place, bare.
        if vista != nil, case .right(let i)? = hovered, places.indices.contains(i), let icon = places[i].icon {
            icon.draw(in: av.insetBy(dx: -4, dy: -4), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            return
        }
        // 7's glass frame, domed: white gloss on top, clear sides, a cyan glow at the foot, a dark rim outside and in.
        let frame = av.insetBy(dx: -5, dy: -5)
        NSGradient(colorsAndLocations: (NSColor(srgbRed: 0.62, green: 0.90, blue: 1, alpha: 0.85), 0),
                   (NSColor(srgbRed: 0.75, green: 0.88, blue: 0.95, alpha: 0.35), 0.12),
                   (NSColor(white: 1, alpha: 0.28), 0.55), (NSColor(white: 1, alpha: 0.75), 0.88), (NSColor(white: 1, alpha: 0.95), 1))!
            .draw(in: rr(frame, 7), angle: 90)
        NSColor(srgbRed: 0.12, green: 0.22, blue: 0.33, alpha: 0.8).setStroke()
        let fo = rr(frame.insetBy(dx: 0.5, dy: 0.5), 7); fo.lineWidth = 1; fo.stroke()
        NSColor(white: 1, alpha: 0.7).setStroke()
        let fi = rr(frame.insetBy(dx: 1.5, dy: 1.5), 6); fi.lineWidth = 1; fi.stroke()
        let avPath = rr(av, 2)
        NSGraphicsContext.current?.saveGraphicsState(); avPath.addClip()
        if let pic = StartMenuPanel.macUserPicture() {
            pic.draw(in: av, from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            NSColor(srgbRed: 0.95, green: 0.6, blue: 0.2, alpha: 1).setFill(); av.fill()
            if let sym = NSImage(systemSymbolName: "person.fill", accessibilityDescription: nil) {
                sym.draw(in: av.insetBy(dx: 10, dy: 10), from: .zero, operation: .sourceOver, fraction: 0.9)
            }
        }
        NSGraphicsContext.current?.restoreGraphicsState()
        NSColor(white: 0, alpha: 0.45).setStroke(); avPath.lineWidth = 1; avPath.stroke()
    }

    // MARK: Keyboard (`MenuKeyNavigator`)

    /// Top to bottom: the list (each program with documents followed by its arrow), All Programs,
    /// the search box, the places or the shown documents, Shut down and its arrow.
    fileprivate var keySections: [(Hover, String)] {
        var out: [(Hover, String)] = []
        for (i, r) in rows.enumerated() where r.selectable {
            out.append((.left(i), r.item.title))
            if !compact, jumpDocs[i] != nil { out.append((.arrow(i), "\(r.item.title) recent items")) }
        }
        out += [(.allPrograms, showingAllPrograms ? "Back" : "All Programs"),
                (.search, vista != nil ? "Start Search" : "Search programs and files")]
        if !query.isEmpty { out.append((.clearSearch, "Clear search")) }
        if let j = jumpFor, let docs = jumpDocs[j] {
            out += computeRects().jumpRows.indices.map { (.jump($0), docs[$0].title) }
        } else {
            out += computeRects().places.indices.map { (.right($0), places[$0].submenuItems?.isEmpty == false ? places[$0].title + " menu" : places[$0].title) }
        }
        out += vista != nil ? [(.shutDown, mainCommand.spoken), (.lock, SessionCommand.lock.spoken), (.shutDownArrow, "Power options")]
            : [(.shutDown, "Shut down"), (.shutDownArrow, "Shut down options")]
        return out
    }
    fileprivate func keyHighlight(_ h: Hover) {
        dismissSubmenu()
        if case .left(let i) = h, compact {
            if i < scroll { scrollTo(i) } else if i >= scroll + visibleCount { scrollTo(i - visibleCount + 1) }
        }
        if case .left(let i) = h, jumpFor != nil, i != jumpFor { jumpFor = nil }
        hovered = h; needsDisplay = true
    }
    fileprivate var currentHover: Hover? { hovered }
    fileprivate func keyChoose(_ h: Hover) {
        choose(h)
        // All Programs swaps the list in place: the keyboard carries on at its first entry.
        if h == .allPrograms, vista != nil, !showingAllPrograms { return }   // Back: on All Programs again
        if h == .allPrograms, data.allProgramsItems?.isEmpty == false, let first = rows.firstIndex(where: \.selectable) {
            hovered = .left(first); needsDisplay = true
        }
    }
}

/// A classic menu label's width: Windows' bitmap text where the Win9x look is on, else Tahoma 12.
private func classicLabelWidth(_ title: String) -> CGFloat {
    if Win9xText.isActive { return CGFloat(Win9xText.width(title)) }
    return (title as NSString).size(withAttributes: [.font: NSFont(name: "Tahoma", size: 12) ?? NSFont.systemFont(ofSize: 12)]).width
}

private extension NSSize {
    func scaled(_ k: CGFloat) -> NSSize { NSSize(width: width * k, height: height * k) }
}

// MARK: - Classic Win98-Style Content View

private final class ClassicStartMenuContentView: NSView, StartMenuPanel.SubmenuHost {
    private let items: [StartMenuPanel.MenuItem]
    private let bannerText: String
    private let bannerWidth: CGFloat = 24
    /// Taller top-level rows for the large (32px) icons: Windows' 32 where its pixels are drawn 1:1.
    private var itemHeight: CGFloat { Win9xText.isActive ? 32 : 34 }
    private let iconSize: CGFloat = 32           // Win95: first-level icons are large; submenus use 16
    /// The icon as drawn in its 32 slot. Windows 95, NT 4.0, 98, Me and 2000 draw it 24 across, with air
    /// above and below, the label where it is (measured off Maik's Me screenshot, 4 December 2026).
    private var drawnIconSize: CGFloat {
        let id = ThemeManager.shared.activeTheme?.config.id ?? ""
        return ["windows95", "windows-nt4-workstation", "windows98", "gaming-pc-1999", "windowsme", "windows2000"].contains { id.hasSuffix(".\($0)") } ? 24 : iconSize
    }
    private let separatorHeight: CGFloat = 9
    private let bevelWidth: CGFloat = 2
    /// Space between a first-level item's icon and its label. Measured off the original, where
    /// the gap is about a third of the icon's width rather than the quarter this used to leave.
    /// Submenus keep their own tighter spacing: their icons are half the size.
    private var iconTextGap: CGFloat { Win9xText.isActive ? 6 : 12 }
    /// First-level menu width. Snug against its (short) titles, then widened to the proportions
    /// of the real Me menu, which carries noticeably more empty space right of its labels.
    private var menuWidth: CGFloat {
        if Win9xText.isActive {   // Bevel95: 44 to the label, the longest label, 31 after it
            return 44 + (items.filter { !$0.isSeparator }.map { classicLabelWidth($0.title) }.max() ?? 0) + 31
        }
        var w: CGFloat = 0
        for item in items where !item.isSeparator {
            let tw = classicLabelWidth(item.title)
            let arrow: CGFloat = (item.submenuItems?.isEmpty == false) ? 24 : 12
            w = max(w, 6 + iconSize + iconTextGap + tw + arrow + 8)
        }
        return max(150, ceil(w * 1.15))
    }
    private var hoveredIndex: Int? = nil
    private var trackingArea: NSTrackingArea?
    /// The currently visible submenu panel (exposed for parent event monitor)
    private(set) var submenuPanel: StartMenuPanel?

    var onDismiss: (() -> Void)?

    init(items: [StartMenuPanel.MenuItem], bannerText: String) {
        self.items = items
        self.bannerText = bannerText
        self.menuScale = Win9xText.menuScale
        super.init(frame: .zero)
        wantsLayer = true
    }

    /// The taskbar size, applied as a bounds scale: everything inside keeps Windows' pixel
    /// measures, the window on screen grows with the taskbar (Original, Standard, Large).
    let menuScale: CGFloat
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if menuScale != 1 { setBoundsSize(NSSize(width: newSize.width / menuScale, height: newSize.height / menuScale)) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var fittingSize: NSSize {
        var h: CGFloat = bevelWidth * 2 + 2
        for item in items {
            h += item.isSeparator ? separatorHeight : itemHeight
        }
        return NSSize(width: bannerWidth + menuWidth + bevelWidth * 2, height: h)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self, userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let idx = itemIndex(at: local)
        if idx != hoveredIndex {
            hoveredIndex = idx
            needsDisplay = true

            dismissSubmenu()
            if let idx = idx, !items[idx].isSeparator,
               let subItems = items[idx].submenuItems, !subItems.isEmpty {
                showSubmenu(for: idx, subItems: subItems)
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let idx = itemIndex(at: local), !items[idx].isSeparator else { return }
        let item = items[idx]
        if item.submenuItems != nil && !(item.submenuItems?.isEmpty ?? true) {
            return
        }
        if programDrag.press(item, at: event) { return }
        item.action?()
        onDismiss?()
    }
    private let programDrag = ProgramDrag()
    override func mouseDragged(with event: NSEvent) { programDrag.dragged(event, from: self) { [weak self] in self?.onDismiss?() } }
    override func mouseUp(with event: NSEvent) {
        let on = itemIndex(at: convert(event.locationInWindow, from: nil)).map { items[$0].bundleID }
        if let item = programDrag.release(over: on ?? nil) { item.action?(); onDismiss?() }
    }

    /// VoiceOver gets each row as a menu item. Pressing one with a submenu opens it, as
    /// hovering does for the mouse; any other row runs like a click.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        axParts = items.indices.filter { !items[$0].isSeparator }.map { i in
            AccessibleHotspot.make(in: self, label: items[i].title, rect: rectForItem(at: i), role: .menuItem) { [weak self] in
                guard let self else { return }
                if let sub = self.items[i].submenuItems, !sub.isEmpty {
                    self.hoveredIndex = i
                    self.needsDisplay = true
                    self.dismissSubmenu()
                    self.showSubmenu(for: i, subItems: sub)
                } else {
                    self.items[i].action?()
                    self.onDismiss?()
                }
            }
        }
        return axParts
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let idx = itemIndex(at: local), !items[idx].isSeparator,
              let bid = items[idx].bundleID else { return }
        CustomIconPicker.present(for: bid, in: self, at: local) { [weak self] in self?.onDismiss?() }
    }

    func dismissSubmenu() {
        submenuPanel?.dismiss()
        submenuPanel = nil
    }

    private func showSubmenu(for index: Int, subItems: [StartMenuPanel.MenuItem]) {
        // Submenus use small (taskbar-size) icons and shorter rows, with a width that fits their
        // (longer) titles — so a submenu ends up WIDER than the narrow first-level menu.
        let subItemHeight: CGFloat = 22
        let subIconSize: CGFloat = 16
        var contentW: CGFloat = 0
        for it in subItems where !it.isSeparator {
            let tw = classicLabelWidth(it.title)
            let arrow: CGFloat = (it.submenuItems?.isEmpty == false) ? 24 : 12
            contentW = max(contentW, Win9xText.isActive ? 28 + tw + 25 : 6 + subIconSize + 8 + tw + arrow + 8)
        }
        let subMenuWidth = Win9xText.isActive ? ceil(contentW) : max(150, ceil(contentW))
        var height: CGFloat = bevelWidth * 2 + 2
        for it in subItems { height += it.isSeparator ? separatorHeight : subItemHeight }
        let subContent = SubmenuContentView(items: subItems, itemHeight: subItemHeight,
                                            menuWidth: subMenuWidth, bevelWidth: bevelWidth, iconSize: subIconSize)
        let size = NSSize(width: subMenuWidth + bevelWidth * 2, height: height).scaled(subContent.menuScale)
        subContent.onDismiss = { [weak self] in self?.onDismiss?() }
        subContent.frame = NSRect(origin: .zero, size: size)
        let panel = StartMenuPanel()
        panel.title = items[index].title
        panel.contentView = subContent

        guard let window = self.window else { return }
        let itemRect = rectForItem(at: index)
        // Align the submenu's top with the parent item's top, opening to the right.
        let itemTopRight = window.convertPoint(toScreen: convert(NSPoint(x: bounds.maxX, y: itemRect.maxY), to: nil))
        var originX = itemTopRight.x - 2
        var originY = itemTopRight.y - size.height
        if let vf = (window.screen ?? NSScreen.main)?.visibleFrame {
            // Flip to the LEFT of the parent menu if opening right would overflow the screen edge.
            if originX + size.width > vf.maxX {
                let leftEdge = window.convertPoint(toScreen: convert(NSPoint(x: bounds.minX + bevelWidth, y: 0), to: nil))
                originX = leftEdge.x - size.width + 2
            }
            originX = min(max(originX, vf.minX), vf.maxX - size.width)
            originY = min(max(originY, vf.minY), vf.maxY - size.height)   // keep fully on screen
        }
        panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: size), display: true)
        panel.orderFrontRegardless()
        submenuPanel = panel
    }

    private func itemIndex(at point: NSPoint) -> Int? {
        let contentX = bevelWidth + bannerWidth
        let contentWidth = menuWidth
        guard point.x >= contentX && point.x <= contentX + contentWidth else { return nil }

        var y = bounds.height - bevelWidth - 1
        for (i, item) in items.enumerated() {
            let h = item.isSeparator ? separatorHeight : itemHeight
            y -= h
            if point.y >= y && point.y < y + h {
                return i
            }
        }
        return nil
    }

    private func rectForItem(at index: Int) -> NSRect {
        let contentX = bevelWidth + bannerWidth
        var y = bounds.height - bevelWidth - 1
        for (i, item) in items.enumerated() {
            let h = item.isSeparator ? separatorHeight : itemHeight
            y -= h
            if i == index {
                return NSRect(x: contentX, y: y, width: menuWidth, height: h)
            }
        }
        return .zero
    }

    override func draw(_ dirtyRect: NSRect) {
        let gray = Win98Scheme.activeFaceColor() ?? NSColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1)

        gray.setFill()
        NSBezierPath(rect: bounds).fill()

        let bw = bevelWidth
        NSColor.white.setStroke()
        var line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX + bw / 2, y: bounds.minY))
        line.line(to: NSPoint(x: bounds.minX + bw / 2, y: bounds.maxY))
        line.lineWidth = bw; line.stroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX, y: bounds.maxY - bw / 2))
        line.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY - bw / 2))
        line.lineWidth = bw; line.stroke()

        NSColor(white: 0.5, alpha: 1).setStroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.maxX - bw / 2, y: bounds.minY))
        line.line(to: NSPoint(x: bounds.maxX - bw / 2, y: bounds.maxY))
        line.lineWidth = bw; line.stroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX, y: bounds.minY + bw / 2))
        line.line(to: NSPoint(x: bounds.maxX, y: bounds.minY + bw / 2))
        line.lineWidth = bw; line.stroke()

        let bannerRect = NSRect(x: bw, y: bw + 1, width: bannerWidth, height: bounds.height - bw * 2 - 2)
        let isMe = bannerText.lowercased().contains("windows me")
        let isWin95 = bannerText.lowercased().contains("windows 95")
        let isNT = bannerText.lowercased().replacingOccurrences(of: " ", with: "").contains("windowsnt")
        let is2000 = bannerText.lowercased().replacingOccurrences(of: "|", with: "").contains("windows 2000")
        if is2000 {
            // 2000 Professional: pure blue at the bottom darkening to black, the top fifth black.
            // Stops measured off a Start menu of 2000 Professional.
            func c(_ b: CGFloat) -> NSColor { NSColor(srgbRed: 0, green: 0, blue: b / 255, alpha: 1) }
            NSGradient(colorsAndLocations: (c(255), 0.0), (c(178), 0.25), (c(132), 0.47), (c(74), 0.74), (.black, 0.82), (.black, 1.0))?
                .draw(in: bannerRect, angle: 90)
        } else if isNT {
            // NT 4.0: pure blue at the bottom fading to black, the top tenth black. Stops measured
            // off a Start menu of NT 4.0 Workstation (the original dithers what this draws smooth).
            func c(_ b: CGFloat) -> NSColor { NSColor(srgbRed: 4 / 255, green: 2 / 255, blue: b / 255, alpha: 1) }
            NSGradient(colorsAndLocations: (c(252), 0.0), (c(119), 0.45), (c(51), 0.8), (.black, 0.92), (.black, 1.0))?
                .draw(in: bannerRect, angle: 90)
        } else if isWin95 {
            // Windows 95 side banner: a grey gradient (darker grey at the bottom → lighter up), NOT
            // the Win98 blue. "Windows 95" is drawn white over it (via the shared text path below).
            NSGradient(starting: NSColor(white: 0.40, alpha: 1), ending: NSColor(white: 0.62, alpha: 1))?
                .draw(in: bannerRect, angle: 90)
        } else if isMe {
            // Windows Me banner: a vivid royal-blue → navy → black gradient running UP the strip, with
            // a big white "Windows" + italic "Me" over the blue at the bottom and a small "Millennium
            // Edition" fading into the black above. Colour stops sampled from the original screenshot
            // (bottom → top): #2410CE → #1B0E9C → #110667 → #0C0833 → black, black holding the top ~30%.
            let grad = NSGradient(colorsAndLocations:
                (NSColor(srgbRed: 0.141, green: 0.063, blue: 0.808, alpha: 1), 0.0),
                (NSColor(srgbRed: 0.106, green: 0.055, blue: 0.612, alpha: 1), 0.25),
                (NSColor(srgbRed: 0.067, green: 0.024, blue: 0.404, alpha: 1), 0.42),
                (NSColor(srgbRed: 0.047, green: 0.031, blue: 0.200, alpha: 1), 0.56),
                (NSColor.black, 0.72),
                (NSColor.black, 1.0))
            grad?.draw(in: bannerRect, angle: 90)   // first colour at the bottom
        } else {
            // Win98: the active Plus! scheme's title colours, or the original's solid navy #00007B
            // with the logo's bright blue field behind "Windows98" (drawn with the text below).
            if let (bannerBottom, bannerTop) = Win98Scheme.activeTitleColors() {
                NSGradient(starting: bannerBottom, ending: bannerTop)?.draw(in: bannerRect, angle: 90)
            } else {
                NSColor(red: 0, green: 0, blue: 0.482, alpha: 1).setFill()
                bannerRect.fill()
            }
        }

        if !bannerText.isEmpty {
            let ctx = NSGraphicsContext.current!.cgContext
            if isMe {
                // "Windows" (bold sans) + "Me" (connected brush script, as in the original logotype),
                // then "Millennium Edition" (small sans) further up. The Me logo "Me" is a brush script:
                // prefer Brush Script MT, fall back to the always-present Snell Roundhand (never plain
                // bold) so it stays a script on Macs without Office.
                let big: CGFloat = 17
                let bold = NSFont(name: "Tahoma-Bold", size: big) ?? NSFont.boldSystemFont(ofSize: big)
                // Not bold: the logotype's "Me" is a light brush script, and the Snell fallback
                // was reaching for its Bold cut, which read as a heavy slab beside "Windows".
                let script = NSFont(name: "BrushScriptMT", size: big + 6)
                    ?? NSFont(name: "SnellRoundhand", size: big + 5)
                    ?? NSFontManager.shared.convert(NSFont(name: "Tahoma", size: big)
                        ?? NSFont.systemFont(ofSize: big), toHaveTrait: .italicFontMask)
                let main = NSMutableAttributedString()
                main.append(NSAttributedString(string: "Windows ", attributes: [.font: bold, .foregroundColor: NSColor.white]))
                main.append(NSAttributedString(string: "Me", attributes: [.font: script, .foregroundColor: NSColor.white, .baselineOffset: -3]))
                // Same size as "Windows": in the original the two read as one lockup, not a
                // heading with a caption under it.
                let sub = NSAttributedString(string: "Millennium Edition",
                    attributes: [.font: NSFont(name: "Tahoma", size: big) ?? NSFont.systemFont(ofSize: big),
                                 .foregroundColor: NSColor.white])
                func drawRot(_ s: NSAttributedString, up: CGFloat) {
                    ctx.saveGState()
                    let h = s.size().height
                    ctx.translateBy(x: bannerRect.minX + (bannerRect.width + h) / 2, y: bannerRect.minY + 5 + up)
                    ctx.rotate(by: CGFloat.pi / 2)
                    s.draw(at: .zero)
                    ctx.restoreGState()
                }
                drawRot(main, up: 0)
                drawRot(sub, up: main.size().width + 12)
            } else {
                ctx.saveGState()
                // Original banner reads "Windows" (bold) + "98" (regular) with NO space.
                let size: CGFloat = 16
                let boldFont = NSFont(name: "Tahoma-Bold", size: size) ?? NSFont.boldSystemFont(ofSize: size)
                let regFont  = NSFont(name: "Tahoma", size: size) ?? NSFont.systemFont(ofSize: size)
                let bannerTextColor = Win98Scheme.activeTitleTextColor() ?? NSColor.white
                let schemed = Win98Scheme.activeTitleColors() != nil
                // Windows 98's logo: "Windows" white, "98" silver, on a blue field that is brightest
                // across the middle of the word (measured off Maik's 98 screenshot, 4 December 2026).
                let isPlain98 = !schemed && !isNT && !is2000 && !isWin95 && bannerText.lowercased().contains("98")
                // "|" splits bold from regular, alternating: "Windows NT|Workstation", "Windows |2000| Professional".
                let parts = bannerText.contains("|")
                    ? bannerText.split(separator: "|").map(String.init)
                    : bannerText.split(separator: " ", maxSplits: 1).map(String.init)
                let text = NSMutableAttributedString()
                for (i, part) in parts.enumerated() {
                    let color = isPlain98 && !i.isMultiple(of: 2) ? NSColor(white: 0.75, alpha: 1) : bannerTextColor
                    text.append(NSAttributedString(string: part,
                                                   attributes: [.font: i.isMultiple(of: 2) ? boldFont : regFont, .foregroundColor: color]))
                }
                let textSize = text.size()
                if isPlain98 {
                    // Behind "Windows" only, fading into the navy at its "s": "98" stands on the navy.
                    let wordWidth = NSAttributedString(string: parts.first ?? "", attributes: [.font: boldFont]).size().width
                    let field = NSRect(x: bannerRect.minX, y: bannerRect.minY, width: bannerRect.width,
                                       height: min(bannerRect.height, 6 + wordWidth + 2))
                    NSGradient(colorsAndLocations:
                        (NSColor(red: 0, green: 0, blue: 0.70, alpha: 1), 0.0),
                        (NSColor(red: 0, green: 0, blue: 1.00, alpha: 1), 0.3),
                        (NSColor(red: 0, green: 0, blue: 1.00, alpha: 1), 0.6),
                        (NSColor(red: 0, green: 0, blue: 0.482, alpha: 1), 1.0))?.draw(in: field, angle: 90)
                }
                ctx.translateBy(x: bannerRect.minX + (bannerRect.width + textSize.height) / 2, y: bannerRect.minY + 6)
                ctx.rotate(by: CGFloat.pi / 2)
                text.draw(at: .zero)
                ctx.restoreGState()
            }
        }

        let contentX = bw + bannerWidth
        var y = bounds.height - bw - 1
        for (i, item) in items.enumerated() {
            if item.isSeparator {
                y -= separatorHeight
                let lineY = y + separatorHeight / 2
                NSColor(white: 0.5, alpha: 1).setStroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: contentX + 2, y: lineY + 0.5))
                line.line(to: NSPoint(x: contentX + menuWidth - 2, y: lineY + 0.5))
                line.lineWidth = 1; line.stroke()
                NSColor.white.setStroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: contentX + 2, y: lineY - 0.5))
                line.line(to: NSPoint(x: contentX + menuWidth - 2, y: lineY - 0.5))
                line.lineWidth = 1; line.stroke()
                continue
            }

            let itemRect = NSRect(x: contentX, y: y - itemHeight, width: menuWidth, height: itemHeight)
            y -= itemHeight

            if hoveredIndex == i {
                NSColor(red: 0.0, green: 0.0, blue: 0.50, alpha: 1.0).setFill()
                NSBezierPath(rect: itemRect).fill()
            }

            let textColor: NSColor = hoveredIndex == i ? .white : .black
            let iconX = itemRect.minX + 6
            let iconY = itemRect.midY - drawnIconSize / 2

            if let icon = item.icon {
                icon.draw(in: NSRect(x: iconX, y: iconY, width: drawnIconSize, height: drawnIconSize))
            }

            let textX = iconX + iconSize + iconTextGap
            if Win9xText.isActive {
                Win9xText.drawMenuLabel(item.title, bold: item.isBold, color: textColor, x: textX, in: itemRect,
                                        scale: (window?.backingScaleFactor ?? 2) * menuScale)
            } else {
            let font = NSFont(name: "Tahoma", size: 12) ?? NSFont.systemFont(ofSize: 12)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            let textSize = (item.title as NSString).size(withAttributes: attrs)
            let textY = itemRect.midY - textSize.height / 2
            (item.title as NSString).draw(at: NSPoint(x: textX, y: textY), withAttributes: attrs)
            }

            if item.submenuItems != nil && !(item.submenuItems?.isEmpty ?? true) {
                let arrowFont = NSFont.systemFont(ofSize: 10)
                let arrowAttrs: [NSAttributedString.Key: Any] = [.font: arrowFont, .foregroundColor: textColor]
                let arrowStr = "▸"
                let arrowSize = (arrowStr as NSString).size(withAttributes: arrowAttrs)
                (arrowStr as NSString).draw(
                    at: NSPoint(x: itemRect.maxX - arrowSize.width - 8,
                                y: itemRect.midY - arrowSize.height / 2),
                    withAttributes: arrowAttrs
                )
            }
        }
    }
}

/// A Start menu row that stands for a program runs when the button comes up over it, not when it
/// goes down, so that the row can be dragged to Quick Launch instead.
final class ProgramDrag: NSObject, NSDraggingSource {
    private var pressed: (item: StartMenuPanel.MenuItem, at: NSPoint)?
    private var onEnd: (() -> Void)?

    /// False for a row that is no program: it runs at once, as before.
    func press(_ item: StartMenuPanel.MenuItem, at event: NSEvent) -> Bool {
        pressed = item.bundleID == nil ? nil : (item, event.locationInWindow)
        return pressed != nil
    }

    func release(over bundleID: String?) -> StartMenuPanel.MenuItem? {
        defer { pressed = nil }
        return pressed?.item.bundleID == bundleID ? pressed?.item : nil
    }

    /// `onEnd` closes the menu once the drag is over: while it runs, the row is its source.
    func dragged(_ event: NSEvent, from view: NSView, onEnd: @escaping () -> Void) {
        guard let p = pressed, let id = p.item.bundleID,
              hypot(event.locationInWindow.x - p.at.x, event.locationInWindow.y - p.at.y) > 5 else { return }
        pressed = nil
        self.onEnd = onEnd
        let data = NSPasteboardItem()
        data.setString(id, forType: .retromacProgram)
        let drag = NSDraggingItem(pasteboardWriter: data)
        let at = view.convert(event.locationInWindow, from: nil)
        drag.setDraggingFrame(NSRect(x: at.x - 16, y: at.y - 16, width: 32, height: 32), contents: p.item.icon)
        view.beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onEnd?(); onEnd = nil
    }
}

// MARK: - Submenu Content View (no blue banner)

final class SubmenuContentView: NSView {
    /// Which era's flyout to draw. The Win9x bevel would look like a visitor from another
    /// operating system hanging off an XP Luna menu. (Windows 7 needs no case here: its
    /// All Programs list replaces the left pane instead of opening a flyout.)
    enum Style { case classic, xp, aqua }

    private let items: [StartMenuPanel.MenuItem]
    private let itemHeight: CGFloat
    private let menuWidth: CGFloat
    private let bevelWidth: CGFloat
    private let iconSize: CGFloat
    private let style: Style
    private var hoveredIndex: Int? = nil
    private var trackingArea: NSTrackingArea?

    var onDismiss: (() -> Void)?

    /// A folder inside this flyout (All Programs ▸ Office, Accessories ▸ Games) opens its own,
    /// beside this one.
    private(set) var submenuPanel: StartMenuPanel?
    private var openIndex: Int?

    func dismissSubmenu() {
        submenuPanel?.dismiss()
        submenuPanel = nil
        openIndex = nil
    }

    fileprivate func openSubmenu(_ i: Int) {
        guard openIndex != i else { return }
        dismissSubmenu()
        guard let sub = items[i].submenuItems, !sub.isEmpty, let window else { return }
        if style == .aqua {
            submenuPanel = Self.aquaFlyout(sub, title: items[i].title, row: rowRect(i), in: self, onDismiss: onDismiss)
            openIndex = i
            return
        }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // No scrolling in these menus: a list taller than the screen ends in "More…".
        var shown = sub
        let maxRows = max(6, Int((visible.height / Win9xText.menuScale - 40) / itemHeight) - 1)
        if shown.count > maxRows {
            shown = Array(shown.prefix(maxRows - 1))
            shown.append(StartMenuPanel.MenuItem(title: "More\u{2026}", action: {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
            }))
        }
        var contentW: CGFloat = 0
        for it in shown where !it.isSeparator {
            let tw = classicLabelWidth(it.title)
            contentW = max(contentW, Win9xText.isActive && style == .classic ? 28 + tw + 25
                           : 6 + iconSize + 8 + tw + (it.submenuItems?.isEmpty == false ? 24 : 12) + 8)
        }
        let width = Win9xText.isActive && style == .classic ? min(360, ceil(contentW)) : min(360, max(150, ceil(contentW)))
        var height = bevelWidth * 2 + 2
        for it in shown { height += it.isSeparator ? 9 : itemHeight }
        let content = SubmenuContentView(items: shown, itemHeight: itemHeight, menuWidth: width,
                                         bevelWidth: bevelWidth, iconSize: iconSize, style: style)
        let size = NSSize(width: width + bevelWidth * 2, height: height).scaled(content.menuScale)
        content.onDismiss = onDismiss
        content.frame = NSRect(origin: .zero, size: size)
        let panel = StartMenuPanel()
        panel.title = items[i].title
        panel.contentView = content
        // Beside this flyout, its top level with the folder's row; to the left when the right
        // has no room, and never off the screen.
        let row = rowRect(i)
        let topRight = window.convertPoint(toScreen: convert(NSPoint(x: bounds.maxX, y: row.maxY), to: nil))
        var x = topRight.x - 2, y = topRight.y - size.height + bevelWidth + 1
        if x + size.width > visible.maxX {
            x = window.convertPoint(toScreen: convert(NSPoint(x: bounds.minX, y: 0), to: nil)).x - size.width + 2
        }
        x = min(max(x, visible.minX), visible.maxX - size.width)
        y = min(max(y, visible.minY), visible.maxY - size.height)
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        panel.orderFrontRegardless()
        submenuPanel = panel
        openIndex = i
    }

    // MARK: Windows XP · Aqua

    private static var aquaRow: CGFloat { XPBeOS.isOn ? 26 : 22 }
    private static var aquaIcon: CGFloat { XPBeOS.isOn ? 18 : 16 }
    private static let aquaLeft: CGFloat = 22

    /// A white menu of `items` at its full size: 22 a row, wide enough for the longest up to 420.
    static func aqua(_ items: [StartMenuPanel.MenuItem], minWidth: CGFloat = 150) -> (view: SubmenuContentView, size: NSSize) {
        func wide(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: XPAqua.font()]).width }
        var w = minWidth
        for it in items where !it.isSeparator {
            w = max(w, aquaLeft + aquaIcon + 8 + wide(it.title) + (it.detail.map { 24 + wide($0) } ?? 0) + (it.submenuItems?.isEmpty == false ? 24 : 0) + 18)
        }
        w = min(420, ceil(w))
        let v = SubmenuContentView(items: items, itemHeight: aquaRow, menuWidth: w, bevelWidth: 4, iconSize: aquaIcon, style: .aqua)
        let size = NSSize(width: w, height: items.reduce(10) { $0 + ($1.isSeparator ? 9 : aquaRow) })
        v.frame = NSRect(origin: .zero, size: size)
        return (v, size)
    }

    /// The view itself, or in a scroll view, from the top, where it has less room.
    func scrolling(in size: NSSize) -> NSView {
        guard size.height < frame.height else { return self }
        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
        scroll.drawsBackground = false
        scroll.documentView = self
        self.scroll(NSPoint(x: 0, y: bounds.maxY))
        return scroll
    }

    /// Beside its row without a gap, at the left where the right has no room; level with the row,
    /// moved up as far as it must to end on the menu's own foot. `over`: All Programs lies on the
    /// right column as in XP (see `makeProgramsFlyout`), so no row is between it and the pointer.
    static func aquaFlyout(_ items: [StartMenuPanel.MenuItem], title: String, row: NSRect, in view: NSView, over: Bool = false, onDismiss: (() -> Void)?) -> StartMenuPanel? {
        guard !items.isEmpty, let window = view.window else { return nil }
        let (content, full) = aqua(items, minWidth: 214)
        content.onDismiss = onDismiss
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let at = window.convertToScreen(view.convert(row, to: nil))
        let frame = aquaPlace(size: full, row: at, menu: over ? at : window.frame, screen: visible)
        let panel = StartMenuPanel()
        panel.title = title
        panel.flyoutView = content
        panel.contentView = content.scrolling(in: frame.size)
        panel.setFrame(frame, display: true)
        if NSClassFromString("XCTestCase") == nil { panel.orderFrontRegardless() }
        return panel
    }

    static func aquaPlace(size: NSSize, row: NSRect, menu: NSRect, screen: NSRect) -> NSRect {
        let foot = max(screen.minY, min(menu.minY, row.minY))
        let h = min(size.height, screen.maxY - foot)
        var x = menu.maxX - 1
        if x + size.width > screen.maxX, menu.minX - size.width >= screen.minX { x = menu.minX - size.width + 1 }
        x = min(max(x, screen.minX), screen.maxX - size.width)
        return NSRect(x: x, y: min(max(row.maxY + 5 - h, foot), screen.maxY - h), width: size.width, height: h)
    }

    private func drawAqua() {
        if XPBeOS.isOn { BeLook.drawFrame(bounds, flipped: false) } else {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            NSColor(white: 1, alpha: 0.97).setFill(); path.fill()
            NSColor.fromHex("#757E8E").setStroke(); path.lineWidth = 1; path.stroke()
        }
        for (i, item) in items.enumerated() {
            let r = rowRect(i)
            if item.isSeparator {
                if XPBeOS.isOn { BeLook.rule(NSRect(x: 8, y: r.midY.rounded(), width: bounds.width - 16, height: 2)); continue }
                NSColor.fromHex("#B9BEC5").setFill(); NSRect(x: 11, y: r.midY.rounded(), width: bounds.width - 22, height: 1).fill()
                continue
            }
            let on = hoveredIndex == i && item.isEnabled
            if on { XPAqua.drawSelection(in: NSRect(x: 1, y: r.minY, width: bounds.width - 2, height: r.height)) }
            let color: NSColor = on ? .white : item.isEnabled ? XPAqua.ink : XPAqua.ink.withAlphaComponent(0.45)
            if item.isChecked {
                let p = NSBezierPath(), y = r.midY
                p.move(to: NSPoint(x: 8, y: y)); p.line(to: NSPoint(x: 11, y: y - 4)); p.line(to: NSPoint(x: 16, y: y + 5))
                p.lineWidth = 1.8; color.setStroke(); p.stroke()
            }
            let icon = NSRect(x: Self.aquaLeft, y: r.midY - iconSize / 2, width: iconSize, height: iconSize)
            item.icon?.draw(in: icon, from: .zero, operation: .sourceOver, fraction: item.isEnabled ? 1 : 0.5)
            let attrs: [NSAttributedString.Key: Any] = [.font: XPAqua.font(), .foregroundColor: color]
            var right = bounds.width - 12
            if item.submenuItems?.isEmpty == false { XPAqua.drawArrow(at: NSPoint(x: right - 5, y: r.midY), color: color); right -= 18 }
            if let d = item.detail {
                let w = (d as NSString).size(withAttributes: attrs).width
                (d as NSString).draw(at: NSPoint(x: right - w, y: r.midY - 8), withAttributes: attrs); right -= w + 12
            }
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            // Without any picture in the list the words begin where the pictures would.
            let x = items.contains { $0.icon != nil } ? icon.maxX + 8 : icon.minX
            (item.title as NSString).draw(in: NSRect(x: x, y: r.midY - 8, width: right - x, height: 16), withAttributes: attrs.merging([.paragraphStyle: p]) { $1 })
        }
    }

    /// Row `i` in this view's coordinates.
    private func rowRect(_ i: Int) -> NSRect {
        var y = bounds.height - bevelWidth - 1
        for (j, item) in items.enumerated() {
            let h = item.isSeparator ? 9.0 : itemHeight
            y -= h
            if j == i { return NSRect(x: bevelWidth, y: y, width: bounds.width - bevelWidth * 2, height: h) }
        }
        return .zero
    }

    init(items: [StartMenuPanel.MenuItem], itemHeight: CGFloat, menuWidth: CGFloat,
         bevelWidth: CGFloat, iconSize: CGFloat, style: Style = .classic) {
        self.items = items
        self.itemHeight = itemHeight
        self.menuWidth = menuWidth
        self.bevelWidth = bevelWidth
        self.iconSize = iconSize
        self.style = style
        self.menuScale = style == .classic ? Win9xText.menuScale : 1
        super.init(frame: .zero)
        wantsLayer = true
    }

    /// The taskbar size, applied as a bounds scale: everything inside keeps Windows' pixel
    /// measures, the window on screen grows with the taskbar (Original, Standard, Large).
    let menuScale: CGFloat
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if menuScale != 1 { setBoundsSize(NSSize(width: newSize.width / menuScale, height: newSize.height / menuScale)) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
            owner: self, userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let idx = itemIndex(at: local)
        if idx != hoveredIndex {
            hoveredIndex = idx
            needsDisplay = true
            // A folder opens its flyout on hover, any other row closes the one that is open.
            if let idx, !items[idx].isSeparator {
                if items[idx].submenuItems?.isEmpty == false { openSubmenu(idx) } else { dismissSubmenu() }
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        // The highlight stays on a folder whose flyout is open: the pointer went into it.
        hoveredIndex = openIndex
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let idx = itemIndex(at: local), !items[idx].isSeparator, items[idx].isEnabled else { return }
        if items[idx].submenuItems?.isEmpty == false { openSubmenu(idx); return }   // a folder opens, it does not close the menu
        if programDrag.press(items[idx], at: event) { return }
        items[idx].action?()
        onDismiss?()
    }
    private func tip(_ i: Int) -> String? { items.indices.contains(i) ? items[i].note : nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeAllToolTips()
        for (i, it) in items.enumerated() where it.note != nil { addToolTip(rowRect(i), text: tip(i)!) }
    }
    private let programDrag = ProgramDrag()
    override func mouseDragged(with event: NSEvent) { programDrag.dragged(event, from: self) { [weak self] in self?.onDismiss?() } }
    override func mouseUp(with event: NSEvent) {
        let on = itemIndex(at: convert(event.locationInWindow, from: nil)).map { items[$0].bundleID }
        if let item = programDrag.release(over: on ?? nil) { item.action?(); onDismiss?() }
    }

    /// VoiceOver gets each row as a menu item; pressing it runs it like a click.
    private var axParts: [AccessibleHotspot] = []
    /// A group, so VoiceOver asks it for the controls it paints: a view with no subviews that
    /// is no element of its own was skipped, and the window read "content is empty".
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityChildren() -> [Any]? {
        var parts: [AccessibleHotspot] = []
        var y = bounds.height - bevelWidth - 1
        for item in items {
            let h = item.isSeparator ? 9.0 : itemHeight
            y -= h
            guard !item.isSeparator else { continue }
            parts.append(AccessibleHotspot.make(in: self, label: item.isChecked ? "\(item.spoken) ✓" : item.spoken, rect: NSRect(x: bevelWidth, y: y, width: bounds.width - bevelWidth * 2, height: h),
                                           role: .menuItem) { [weak self] in
                                               guard item.isEnabled else { return }
                                               item.action?(); self?.onDismiss?() })
        }
        axParts = parts
        return parts
    }

    override func rightMouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        guard let idx = itemIndex(at: local), !items[idx].isSeparator,
              let bid = items[idx].bundleID else { return }
        CustomIconPicker.present(for: bid, in: self, at: local) { [weak self] in self?.onDismiss?() }
    }

    private func itemIndex(at point: NSPoint) -> Int? {
        guard point.x >= bevelWidth && point.x <= bounds.width - bevelWidth else { return nil }
        var y = bounds.height - bevelWidth - 1
        for (i, item) in items.enumerated() {
            let h = item.isSeparator ? 9.0 : itemHeight
            y -= h
            if point.y >= y && point.y < y + h {
                return i
            }
        }
        return nil
    }

    /// XP and Windows 7 flyouts: a plain white list with a thin border and a coloured
    /// selection bar, in each era's own blue.
    private func drawModern() {
        // Longhorn's Slate: a graphite edge and its amber selection with black text.
        let slate = RetroFrameTheme.isLonghorn, luna = LunaPalette.current, vista = RetroFrameTheme.isVista
        let border = slate ? NSColor.fromHex("#383E40") : luna.map { .fromRGB($0.menuBorder) } ?? NSColor(red: 0.51, green: 0.58, blue: 0.71, alpha: 1)
        let selection = slate ? NSColor.fromHex("#EFB27B") : vista ? NSColor.fromHex("#D6EAFB") : luna.map { .fromRGB($0.selection) } ?? NSColor(red: 0.19, green: 0.42, blue: 0.77, alpha: 1)
        let selectedText = slate || vista ? NSColor.black : luna.map { .fromRGB($0.selectionText) } ?? NSColor.white
        let plain = NSFont(name: "Tahoma", size: 12) ?? NSFont.systemFont(ofSize: 12)
        let bold = NSFont(name: "Tahoma-Bold", size: 12) ?? NSFont.boldSystemFont(ofSize: 12)

        let body = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(rect: body)
        NSColor.white.setFill(); path.fill()
        border.setStroke(); path.lineWidth = 1; path.stroke()

        var y = bounds.height - bevelWidth - 1
        for (i, item) in items.enumerated() {
            if item.isSeparator {
                y -= 9
                NSColor(white: 0.85, alpha: 1).setStroke()
                let line = NSBezierPath()
                line.move(to: NSPoint(x: 8, y: y + 4.5))
                line.line(to: NSPoint(x: bounds.width - 8, y: y + 4.5))
                line.lineWidth = 1; line.stroke()
                continue
            }
            let r = NSRect(x: 2, y: y - itemHeight, width: bounds.width - 4, height: itemHeight)
            y -= itemHeight
            if hoveredIndex == i && item.isEnabled {
                selection.setFill()
                NSBezierPath(rect: r).fill()
            }
            if let icon = item.icon {
                icon.draw(in: NSRect(x: r.minX + 6, y: r.midY - iconSize / 2,
                                     width: iconSize, height: iconSize))
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: item.isChecked ? bold : plain,   // the window in front, in Vista's lists
                .foregroundColor: !item.isEnabled ? NSColor(white: 0.55, alpha: 1) : hoveredIndex == i ? selectedText : NSColor.black]
            let size = (item.title as NSString).size(withAttributes: attrs)
            (item.title as NSString).draw(at: NSPoint(x: r.minX + 6 + iconSize + 8,
                                                     y: r.midY - size.height / 2),
                                          withAttributes: attrs)
            if item.submenuItems?.isEmpty == false {   // a folder: XP's black arrow at the right
                let arrowAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10),
                                                                 .foregroundColor: hoveredIndex == i ? selectedText : NSColor.black]
                let arrow = "\u{25B8}" as NSString
                let asz = arrow.size(withAttributes: arrowAttrs)
                arrow.draw(at: NSPoint(x: r.maxX - asz.width - 8, y: r.midY - asz.height / 2), withAttributes: arrowAttrs)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if style == .aqua { drawAqua(); return }
        if style != .classic { drawModern(); return }
        let gray = Win98Scheme.activeFaceColor() ?? NSColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1)
        let bw = bevelWidth

        gray.setFill()
        NSBezierPath(rect: bounds).fill()

        NSColor.white.setStroke()
        var line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX + bw / 2, y: bounds.minY))
        line.line(to: NSPoint(x: bounds.minX + bw / 2, y: bounds.maxY))
        line.lineWidth = bw; line.stroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX, y: bounds.maxY - bw / 2))
        line.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY - bw / 2))
        line.lineWidth = bw; line.stroke()

        NSColor(white: 0.5, alpha: 1).setStroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.maxX - bw / 2, y: bounds.minY))
        line.line(to: NSPoint(x: bounds.maxX - bw / 2, y: bounds.maxY))
        line.lineWidth = bw; line.stroke()
        line = NSBezierPath()
        line.move(to: NSPoint(x: bounds.minX, y: bounds.minY + bw / 2))
        line.line(to: NSPoint(x: bounds.maxX, y: bounds.minY + bw / 2))
        line.lineWidth = bw; line.stroke()

        var y = bounds.height - bw - 1
        for (i, item) in items.enumerated() {
            if item.isSeparator {
                y -= 9
                let lineY = y + 4.5
                NSColor(white: 0.5, alpha: 1).setStroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: bw + 2, y: lineY + 0.5))
                line.line(to: NSPoint(x: bounds.width - bw - 2, y: lineY + 0.5))
                line.lineWidth = 1; line.stroke()
                NSColor.white.setStroke()
                line = NSBezierPath()
                line.move(to: NSPoint(x: bw + 2, y: lineY - 0.5))
                line.line(to: NSPoint(x: bounds.width - bw - 2, y: lineY - 0.5))
                line.lineWidth = 1; line.stroke()
                continue
            }

            let itemRect = NSRect(x: bw, y: y - itemHeight, width: bounds.width - bw * 2, height: itemHeight)
            y -= itemHeight

            if hoveredIndex == i {
                NSColor(red: 0.0, green: 0.0, blue: 0.50, alpha: 1.0).setFill()
                NSBezierPath(rect: itemRect).fill()
            }

            let textColor: NSColor = hoveredIndex == i ? .white : .black
            let iconX = itemRect.minX + 6
            let iconY = itemRect.midY - iconSize / 2

            if let icon = item.icon {
                icon.draw(in: NSRect(x: iconX, y: iconY, width: iconSize, height: iconSize))
            }

            let textX = iconX + iconSize + (Win9xText.isActive ? 6 : 8)
            if Win9xText.isActive {
                Win9xText.drawMenuLabel(item.title, bold: item.isBold, color: textColor, x: textX, in: itemRect,
                                        scale: (window?.backingScaleFactor ?? 2) * menuScale)
            } else {
            let font = NSFont(name: "Tahoma", size: 12) ?? NSFont.systemFont(ofSize: 12)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
            let textSize = (item.title as NSString).size(withAttributes: attrs)
            let textY = itemRect.midY - textSize.height / 2
            (item.title as NSString).draw(at: NSPoint(x: textX, y: textY), withAttributes: attrs)
            }

            if item.submenuItems?.isEmpty == false {
                let arrowAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: textColor]
                let arrow = "▸" as NSString
                let asz = arrow.size(withAttributes: arrowAttrs)
                arrow.draw(at: NSPoint(x: itemRect.maxX - asz.width - 8, y: itemRect.midY - asz.height / 2), withAttributes: arrowAttrs)
            }
            if item.isChecked {   // Windows' 7 by 7 menu check, one Windows pixel per point
                textColor.setFill()
                let rows: [[Int]] = [[6], [5, 6], [0, 4, 5, 6], [0, 1, 3, 4, 5], [0, 1, 2, 3, 4], [1, 2, 3], [2]]
                let x0 = itemRect.maxX - 16, top = itemRect.midY + 4
                for (r, cols) in rows.enumerated() {
                    for c in cols { NSRect(x: x0 + CGFloat(c), y: top - CGFloat(r + 1), width: 1, height: 1).fill() }
                }
            }
        }
    }
}

// MARK: - Keyboard (`MenuKeyNavigator`)

extension ClassicStartMenuContentView: KeyMenuLevel {
    var keyRows: [KeyMenuRow] {
        items.map { KeyMenuRow(label: $0.title, selectable: !$0.isSeparator, submenu: $0.submenuItems?.isEmpty == false) }
    }
    var keyHighlight: Int? { hoveredIndex }
    func setKeyHighlight(_ i: Int) {
        dismissSubmenu()
        hoveredIndex = i; needsDisplay = true
    }
    func activateKeyRow(_ i: Int) {
        if let sub = items[i].submenuItems, !sub.isEmpty {
            if submenuPanel == nil { showSubmenu(for: i, subItems: sub) }
        } else {
            items[i].action?()
            onDismiss?()
        }
    }
}

extension SubmenuContentView: StartMenuPanel.SubmenuHost {}

extension SubmenuContentView: KeyMenuLevel {
    var keyRows: [KeyMenuRow] {
        items.map { KeyMenuRow(label: $0.title, selectable: !$0.isSeparator && $0.isEnabled, submenu: $0.submenuItems?.isEmpty == false) }
    }
    var keyHighlight: Int? { hoveredIndex }
    func setKeyHighlight(_ i: Int) { dismissSubmenu(); hoveredIndex = i; needsDisplay = true; scrollToVisible(rowRect(i)) }
    func activateKeyRow(_ i: Int) {
        guard items[i].isEnabled else { return }
        if items[i].submenuItems?.isEmpty == false { openSubmenu(i); return }
        items[i].action?()
        onDismiss?()
    }
}

extension XPStartMenuContentView: KeyMenuLevel {
    /// Both columns, top to bottom, then the footer: the order VoiceOver reads them in.
    private var keySections: [(HoverSection, String)] {
        data.leftItems.indices.filter { !data.leftItems[$0].isSeparator }.map { (.left($0), data.leftItems[$0].title) }
            + [(.allPrograms, "All Programs")]
            + data.rightItems.indices.filter { !data.rightItems[$0].isSeparator }.map { (.right($0), data.rightItems[$0].title) }
            + [(.logOff, "Log Off"), (.shutDown, "Turn Off Computer")]
    }
    var keyRows: [KeyMenuRow] {
        let flyout = data.allProgramsItems?.isEmpty == false
        return keySections.map { KeyMenuRow(label: $0.1, submenu: $0.0 == .allPrograms && flyout) }
    }
    var keyHighlight: Int? { hoveredSection.flatMap { h in keySections.firstIndex { $0.0 == h } } }
    func setKeyHighlight(_ i: Int) {
        dismissSubmenu()
        hoveredSection = keySections[i].0; needsDisplay = true
    }
    func activateKeyRow(_ i: Int) {
        let section = keySections[i].0
        if section == .allPrograms, submenuPanel != nil { return }   // open already; choosing it again would close it
        choose(section)
    }
}

extension Win7StartMenuContentView: KeyMenuLevel {
    var keyRows: [KeyMenuRow] { keySections.map { KeyMenuRow(label: $0.1, submenu: $0.0 == .shutDownArrow) } }
    var keyHighlight: Int? { currentHover.flatMap { h in keySections.firstIndex { $0.0 == h } } }
    func setKeyHighlight(_ i: Int) { keyHighlight(keySections[i].0) }
    func activateKeyRow(_ i: Int) { keyChoose(keySections[i].0) }
}

extension NSWindow.Level {
    /// A theme's own menus and pop-ups: above every app window, the theme's menu bar (25) and its
    /// panels, and just under the shader overlay (28), so the shader covers them like everything
    /// else. At the system's popUpMenu level (101) they sat on top of the shader, unfiltered.
    static let themeMenu = NSWindow.Level(rawValue: 27)
}
