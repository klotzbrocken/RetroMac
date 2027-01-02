import SwiftUI
import UniformTypeIdentifiers

/// The five parts of "Complete the look". Every control here works on the draft; what happens at
/// once (files, installing, icons now) is a button that says so.
extension LookTab {
    // MARK: - Names and summaries

    func title(_ p: LookSession.Page) -> String {
        switch p {
        case .overview: return L("Complete the look")
        case .desktop: return L("Desktop")
        case .dock: return L(cfg.hasStartButton ? "Taskbar & Start menu" : "Dock & taskbar")
        case .windows: return L("Windows & appearance")
        case .startup: return L("Startup sequence")
        case .extras: return L("Theme extras")
        }
    }
    func icon(_ p: LookSession.Page) -> String {
        switch p {
        case .overview: return "sparkles"
        case .desktop: return "menubar.dock.rectangle"
        case .dock: return "dock.rectangle"
        case .windows: return "macwindow"
        case .startup: return "power"
        case .extras: return "star"
        }
    }
    /// What the draft has there, in a few words.
    func summary(_ p: LookSession.Page) -> String {
        let d = session.draft
        var out: [String] = []
        switch p {
        case .overview: break
        case .desktop:
            out = [L(d.source == .finder ? "My Mac\u{2019}s icons" : d.source == nil ? "Theme and Mac icons" : "Theme icons"), wallpaperName]
        case .dock:
            if !session.on { out.append(L("Off")) }
            if LookMiniature.hasBarSize(cfg) { out.append(sizeName) }
            out.append(String(format: L("%d pinned"), session.all.pins.count))
        case .windows:
            if let s = d.style { out.append(s.summary) }
            if let m = d.mode { out.append(L(m.name)) }
            if cfg.name == "Windows 98" { out.append(Win98Scheme.pickerOptions.first { $0.id == session[\.win98Scheme] }?.display ?? "Windows 98") }
            if session[\.themeWindowBorders] { out.append(L("Window borders")) }
            if overlay != nil, session[\.themeTitleBars] { out.append(L(overlay?.isBar == true ? "Title bars" : "Traffic lights")) }
            if out.isEmpty { out.append(L("The Mac\u{2019}s own windows")) }
        case .startup: out = [LookBootPlayer.title(cfg, bootMode)]
        case .extras:
            let games = offers.filter(\.isGame).count, apps = offers.count - games
            if hasOwnExtras { out.append(L("Options")) }
            if apps > 0 { out.append(String(format: L(apps == 1 ? "%d app" : "%d apps"), apps)) }
            if games > 0 { out.append(String(format: L(games == 1 ? "%d game" : "%d games"), games)) }
            out.append(L("Shader")); out.append(L("Screensaver"))
        }
        return out.joined(separator: " \u{00B7} ")
    }

    /// A row's note, or that its value was changed somewhere else meanwhile.
    private func hint(_ field: String, _ text: String? = nil) -> String? {
        session.conflict(field) ? "Changed elsewhere: please check" : text
    }
    private func sw(_ path: ReferenceWritableKeyPath<AppSettings, Bool>) -> some View {
        Toggle("", isOn: option(path)).toggleStyle(.switch).tint(.rmAccent)
    }

    // MARK: - Desktop

    @ViewBuilder var desktopPage: some View {
        RMCard(title: "Source & objects", subtitle: String(format: L("For %@."), themeName), bodyPadding: 0) {
            VStack(spacing: 0) {
                let list = objects, hidden = session.draft.removed.count, shows = session.draft.source != .finder && !list.isEmpty
                RMRow(label: "Desktop icons", hint: hint("source", sourceNote), isLast: !shows) {
                    Picker("", selection: $session.draft.source) {
                        Text(L("Theme icons")).tag(AppSettings.DesktopSource?.some(.widgets))
                        Text(L("My Mac\u{2019}s icons")).tag(AppSettings.DesktopSource?.some(.finder))
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if shows {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.offset) { _, w in check(w) }
                    }
                    .padding(.horizontal, RMSpacing.card).padding(.vertical, 6)
                    if hidden > 0 {
                        RMRow(label: "Restore hidden icons", hint: String(format: L("%d hidden on %@."), hidden, themeName), isLast: true) {
                            Button("Restore all") { session.draft.removed = [] }.buttonStyle(RMDefaultButtonStyle())
                        }
                    }
                }
            }
        }
        RMCard(title: "Shared desktop options", subtitle: "All themes.", bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Show theme widgets", hint: hint("themeWidgets", "Clock, CPU monitor and the other gadgets a theme brings along.")) { sw(\.themeIncludeWidgets) }
                RMRow(label: "Desktop clock", hint: hint("clock"), isLast: true) {
                    Toggle("", isOn: $session.all.clock).toggleStyle(.switch).tint(.rmAccent).disabled(!session[\.themeIncludeWidgets])
                }
            }
        }
        RMCard(title: "Background", subtitle: String(format: L("For %@."), themeName), bodyPadding: 0) {
            VStack(spacing: 0) {
                backgrounds.padding(RMSpacing.card)
                Rectangle().fill(Color.rmDivider).frame(height: 1).padding(.horizontal, RMSpacing.card)
                if cfg.hasWindowsDesktop, session.draft.wallpaper != .keep {
                    RMRow(label: "Position", hint: hint("position", "Fit shows the whole picture. Center lays it on Windows\u{2019} teal in its own size.")) {
                        Picker("", selection: Binding(get: { session.draft.position ?? "fit" }, set: { session.draft.position = $0 == "fit" ? nil : $0 })) {
                            Text("Fit").tag("fit"); Text("Fill").tag("fill"); Text("Center").tag("center"); Text("Stretch").tag("stretch")
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                RMRow(label: "Reset to the theme's default", hint: hint("wallpaper"), isLast: true) {
                    let there = session.draft.wallpaper == .standard && session.draft.position == nil
                    Button("Reset") { session.draft.wallpaper = .standard; session.draft.position = nil }
                        .buttonStyle(RMDefaultButtonStyle()).disabled(there).opacity(there ? 0.5 : 1)
                }
            }
        }
        RMCard(title: "Menu bar", subtitle: "All compatible themes.", bodyPadding: 0) {
            VStack(spacing: 0) {
                // A theme that draws its own bar covers the tinted strip: the tint is offered
                // only where it shows.
                let ownBar = ClassicMenuBarProfile.forTheme(id: cfg.id) != nil
                if ownBar {
                    RMRow(label: "Theme's own menu bar",
                          hint: hint("themeMenuBar", String(format: L("%@'s bar over the Mac's, which covers the Mac's status items. Off keeps the Mac's menu bar."), themeName))) {
                        sw(\.themeMenuBar)
                    }
                }
                if ThemeManager.menuBarStyle(for: cfg) != nil, !ownBar || !session[\.themeMenuBar] {
                    RMRow(label: "Tint the menu bar",
                          hint: hint("menuBarTint", String(format: L("Paints a strip of %@'s bar colour into the top of the wallpaper, behind the translucent menu bar."), themeName))) {
                        sw(\.menuBarTint).help("Last run: \(ThemeManager.lastMenuBarTintNote)")
                    }
                }
                let cover = RainbowAppleController.canPlaceCover
                RMRow(label: "Apple logo",
                      hint: hint("appleLogo", cover ? "A retro Apple over the system one. Also cycled from the flyout."
                                                    : "Needs the Accessibility permission: the cover is placed by asking the menu bar where the Apple is."),
                      isLast: !settings.shaderHidesMenuBar) {
                    if cover {
                        Picker("", selection: option(\.menuBarAppleStyle)) {
                            Text("Off").tag(0); Text("Rainbow").tag(1); Text("Aqua").tag(2); Text("Aqua Classic").tag(3)
                            Text("Apple Hell").tag(4); Text("Futurama").tag(5); Text("Black (1-bit)").tag(6); Text("Pumpkin").tag(7)
                        }
                        .labelsHidden().pickerStyle(.menu).fixedSize()
                    } else { permissionButton }
                }
                if settings.shaderHidesMenuBar {
                    RMRow(label: "Hidden while the shader is on", hint: "A rule of the shader\u{2019}s, which changes nothing here.", isLast: true) { shaderButton }
                }
            }
        }
        if hasIconSize {
            RMCard(bodyPadding: 0) {
                RMLinkRow(icon: "arrow.up.left.and.arrow.down.right", label: "Icon size", hint: L("With the size of the dock or taskbar"), isLast: true) { session.page = .dock }
            }
        }
    }

    private var permissionButton: some View { Button("Permissions\u{2026}") { go(.permissions) }.buttonStyle(RMDefaultButtonStyle()) }
    private var shaderButton: some View { Button("Configure\u{2026}") { go(.shader) }.buttonStyle(RMDefaultButtonStyle()) }

    private var sourceNote: String? {
        switch session.draft.source {
        case nil: return "Both are on the desktop now. Choose one."
        case .finder: return "Your own files and folders. The preview shows examples."
        case .widgets: return "Your Mac\u{2019}s own icons are hidden while the theme is on."
        }
    }

    private struct Object { let name: String, icon: () -> NSImage?, on: Bool, set: (Bool) -> Void }
    private var objects: [Object] {
        let own = cfg.chrome?.style == "gem" ? [] : DesktopStore.load(theme: cfg.settingsKey).added
        var out = (DesktopIconsController.entries(for: theme) + own).map { e in
            Object(name: e.name, icon: { DesktopIconsController.loadIconImage(for: e, theme: theme, size: 32) },
                   on: !session.draft.removed.contains(e.name)) { on in
                if on { session.draft.removed.remove(e.name) } else { session.draft.removed.insert(e.name) }
            }
        }
        // Document 60: RetroMac's own printer, offered on every desktop, off until chosen.
        let printer = DesktopIconsController.printerEntry
        out.append(Object(name: printer.name, icon: { DesktopIconsController.loadIconImage(for: printer, theme: theme, size: 32) },
                          on: session.draft.printer) { session.draft.printer = $0 })
        if cfg.sidebar != nil {
            out.append(Object(name: L("Sidebar"), icon: { NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: nil) },
                              on: session.draft.sidebar) { session.draft.sidebar = $0 })
        }
        return out
    }
    private func check(_ w: Object) -> some View {
        Button { w.set(!w.on) } label: {
            HStack(spacing: 10) {
                if let icon = w.icon() { Image(nsImage: icon).resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true) }
                Text(w.name).font(.rmBody).foregroundColor(.rmTextPrimary).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: w.on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundColor(w.on ? .rmAccent : .rmTextTertiary)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(w.name, isOn: Binding(get: { w.on }, set: w.set)) }
    }

    private var pictures: [DockThemeConfig.WallpaperOption] { (cfg.wallpapers ?? []).filter { $0.file != cfg.wallpaper } }
    private var wallpaperName: String {
        switch session.draft.wallpaper {
        case .standard: return L("Theme default")
        case .bundled(let f): return pictures.first { $0.file == f }?.name ?? (f as NSString).deletingPathExtension
        case .keep: return L("Keep my wallpaper")
        case .own(let p): return ownIsGone ? L("Picture not found") : (p as NSString).lastPathComponent
        }
    }
    private var ownIsGone: Bool {
        if case .own(let p) = session.draft.wallpaper { return !FileManager.default.isReadableFile(atPath: p) }
        return false
    }
    private var backgrounds: some View {
        let now = session.draft.wallpaper
        var own = false
        if case .own = now { own = true }
        func tile(_ w: LookWallpaper, _ name: String) -> some View {
            let file = theme.flatMap { LookMiniature.wallpaperFile(w, theme: $0) }
            return LookTile(name: name, on: now == w) { LookPicture(url: file?.url, tiled: file?.tiled == true) } action: { session.draft.wallpaper = w }
        }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .top)], spacing: 12) {
            tile(.standard, L("Theme default"))
            ForEach(pictures, id: \.file) { tile(.bundled($0.file), $0.name) }
            tile(.keep, L("Keep my wallpaper"))
            LookTile(name: ownIsGone ? L("Choose the picture again\u{2026}") : own ? wallpaperName : L("Own picture\u{2026}"), on: own) {
                if own, !ownIsGone, let file = theme.flatMap({ LookMiniature.wallpaperFile(now, theme: $0) }) { LookPicture(url: file.url) }
                else { Image(systemName: ownIsGone ? "exclamationmark.triangle" : "photo.badge.plus").font(.system(size: 20)).foregroundColor(.rmTextSecondary) }
            } action: {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.image]
                panel.message = L("Choose a wallpaper image")
                if panel.runModal() == .OK, let url = panel.url { session.draft.wallpaper = .own(url.path) }
            }
        }
    }

    // MARK: - Dock and taskbar

    private var barName: String { cfg.dock.fullWidth == true ? "Taskbar" : "Dock" }
    private var hasIconSize: Bool { !session[\.dockOnly] && session.draft.source != .finder && !DesktopIconsController.entries(for: theme).isEmpty }
    private var sizeName: String {
        let s = session.draft.scales
        if !s.linked, s.desktop != s.dock { return L("Individual") }
        return AppSettings.TaskbarSize.step(for: s.dock).map { L($0.title) } ?? "\(Int((s.dock * 100).rounded())) %"
    }

    @ViewBuilder var dockPage: some View {
        RMCard(title: "Layout", subtitle: String(format: L("For %@."), themeName), bodyPadding: 0) {
            VStack(spacing: 0) {
                // Any normal dock can stand elsewhere. Not the full-width taskbars, the Control
                // Strip and the desktops without a dock.
                let movable = !cfg.hidesDock && !cfg.isFullWidth && !cfg.isControlStrip
                let styled = ["Mac OS 6 classic", "Mac OS 9.2 Classic", "BeOS"].contains(cfg.name)
                RMRow(label: "Show retro dock", hint: "Off takes the whole theme off the desktop.",
                      isLast: !movable && !cfg.isWarpCenter && !cfg.isControlStrip && !styled && !cfg.isControlStripModules) {
                    Toggle("", isOn: $session.on).toggleStyle(.switch).tint(.rmAccent)
                }
                if cfg.isWarpCenter {
                    RMRow(label: "Position", hint: hint("dockPosition"), isLast: true) {
                        Picker("", selection: Binding(get: { session.draft.dockPosition ?? cfg.dock.position ?? "bottom" }, set: { session.draft.dockPosition = $0 })) {
                            Text("Top").tag("top"); Text("Bottom").tag("bottom")
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                    }
                }
                if movable {
                    RMRow(label: "Position", hint: hint("dockPosition"), isLast: !styled && !cfg.isControlStripModules) {
                        Picker("", selection: Binding(get: { session.draft.dockPosition ?? cfg.dock.position ?? "bottom" }, set: { session.draft.dockPosition = $0 })) {
                            Text("Bottom").tag("bottom"); Text("Left").tag("left"); Text("Right").tag("right")
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                    }
                }
                if cfg.isControlStrip {
                    RMRow(label: "Control Strip edge", hint: hint("stripSide", "Flush to the left or right screen edge, like classic Mac OS."), isLast: !styled) {
                        Picker("", selection: option(\.controlStripSide)) { Text("Left").tag("left"); Text("Right").tag("right") }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                    }
                }
                if cfg.name == "Mac OS 6 classic" {
                    dockStyle("dockMacOS6", \.macos6UseDock, "Control Strip", "Dock (black & white)", "The Control Strip, or a flat dock with the icons in black and white.")
                }
                if cfg.name == "Mac OS 9.2 Classic" {
                    dockStyle("dockMacOS9", \.macos9UseDock, "Control Strip", "Platinum dock", "The Control Strip, or the Platinum dock.")
                }
                if cfg.name == "BeOS" {
                    dockStyle("dockBeOS", \.beosUseDock, "Deskbar", "Dock", "The Deskbar in the bottom-left corner, or a regular dock along the bottom.")
                }
                if cfg.isControlStripModules {
                    RMRow(label: "Control Strip",
                          hint: hint("stripSide", "System modules along one screen edge, as Mac OS 9 had it: the tab collapses it and drags it up and down, the box at the other end sets how much shows, the arrows scroll. No dock: running apps are in the Application menu at the top right."),
                          stacked: true) {
                        HStack {
                            Picker("", selection: option(\.controlStripSide)) { Text("Left edge").tag("left"); Text("Right edge").tag("right") }
                                .pickerStyle(.segmented).labelsHidden()
                            Button("Reset position now") {
                                settings.controlStripOffsets = [:]
                                settings.controlStripCollapsed = false
                                settings.controlStripVisibleWidth = 0
                                ControlStripController.shared.layout()
                            }
                            .buttonStyle(RMDefaultButtonStyle())
                        }
                    }
                    RMRow(label: "Control Strip size",
                          hint: hint("stripSize", "Medium is one and a half times the strip of a 1\u{00D7} screen, in step with the desktop icons and the menus."), isLast: true) {
                        Picker("", selection: option(\.controlStripScale)) { Text("Small").tag(1.0); Text("Medium").tag(1.5); Text("Large").tag(2.0) }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                }
            }
        }
        if LookMiniature.hasBarSize(cfg) || hasIconSize { sizeCard }
        LookPins(session: session, themeName: themeName, ferramp: hasFerramp)
        RMCard(title: "Behaviour", subtitle: "All compatible themes.", bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Dock only", hint: hint("dockOnly", "Restyle the Dock, not the whole system")) { sw(\.dockOnly) }
                if !cfg.hidesDock {
                    RMRow(label: "Use the Mac's Dock", hint: hint("macDock", "Keeps the theme and leaves its dock or taskbar out. Not with \u{201C}Dock only\u{201D}.")) {
                        sw(\.dockUseMacDock).disabled(session[\.dockOnly])
                    }
                }
                RMRow(label: "Show only when the system Dock is hidden", hint: hint("dockAutoHide", "Appears when the macOS Dock auto-hides.")) { sw(\.dockAutoHide) }
                if cfg.hasMagnification { RMRow(label: "Magnification on hover", hint: hint("magnification")) { sw(\.dockMagnification) } }
                RMRow(label: "Transparency", hint: hint("transparency")) { slider("Transparency", option(\.dockTransparency), 0.3...1, 0.05) }
                RMRow(label: "Keep windows clear of the dock",
                      hint: hint("windowsClear", "As the real systems did: a window that comes to rest under the dock or taskbar moves out from under it. Needs Accessibility.")) { sw(\.dockFix) }
                RMRow(label: "Show indicators for running apps", hint: hint("indicators")) { sw(\.dockShowRunningApps) }
                if DockBadges.style(forThemeID: cfg.id) != nil {
                    RMRow(label: "Badges on icons",
                          hint: hint("badges", "Unread counts and other numbers, as this system showed them: Mac OS X 10.0 only on Mail, 10.5 and later on every app, Windows 7 as an overlay on the taskbar button. Programs that are not running need Accessibility.")) { sw(\.dockBadges) }
                }
                if cfg.hasFolderStacks {
                    RMRow(label: "Show Downloads folder", hint: hint("downloads", "Pinned to the dock; click it to fan out the most recent files.")) { sw(\.dockShowDownloads) }
                    RMRow(label: "Show Applications folder", hint: hint("applications", "Pinned to the dock; click it for a grid of everything installed.")) { sw(\.dockShowApplications) }
                }
                if let g = MacDockGeneration.of(themeID: cfg.id), g != .early {
                    RMRow(label: "Minimize windows into application icon",
                          hint: hint("minimizeIntoApp", "As Mac OS X 10.6 offered it. Off, a minimised window gets a tile of its own beside the Trash.")) { sw(\.dockMinimizeIntoAppIcon) }
                }
                RMRow(label: "24-hour clock", hint: hint("clock24", "For the clock in the dock, taskbar or Deskbar."), isLast: true) { sw(\.clockUse24Hour) }
            }
        }
    }

    private func dockStyle(_ field: String, _ path: ReferenceWritableKeyPath<AppSettings, Bool>, _ off: String, _ on: String, _ note: String) -> some View {
        RMRow(label: "Dock style", hint: hint(field, note), isLast: true, stacked: true) {
            Picker("", selection: option(path)) { Text(L(off)).tag(false); Text(L(on)).tag(true) }.pickerStyle(.segmented).labelsHidden()
        }
    }

    private func slider(_ name: String, _ value: Binding<Float>, _ range: ClosedRange<Float>, _ step: Float) -> some View {
        let percent = "\(Int((value.wrappedValue * 100).rounded()))%"
        return HStack(spacing: 8) {
            Slider(value: value, in: range, step: step).tint(.rmAccent).frame(width: 140)
                .accessibilityLabel(L(name)).accessibilityValue(percent)
            Text(percent).font(.rmMono(size: 11)).foregroundColor(.rmTextSecondary).frame(width: 40, alignment: .trailing).accessibilityHidden(true)
        }
    }

    /// One place for both sizes; they go together until separated.
    private var sizeCard: some View {
        let bar = LookMiniature.hasBarSize(cfg), both = bar && hasIconSize, apart = !session.draft.scales.linked
        return RMCard(title: "Size", subtitle: String(format: L("For %@."), themeName), bodyPadding: 0) {
            VStack(spacing: 0) {
                if bar {
                    RMRow(label: barName, hint: hint("size", both && !apart ? "The desktop icons follow." : nil), isLast: !both) {
                        if cfg.dock.taskbarProfile == "classic" {
                            // Windows 95 to 2000: three sizes for taskbar, Start menu and, while linked, the desktop.
                            Picker("", selection: $session.draft.scales.dock) {
                                ForEach(AppSettings.TaskbarSize.allCases, id: \.self) { Text(L($0.title)).tag($0.rawValue) }
                            }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                        } else { slider(barName, $session.draft.scales.dock, 0.5...2, 0.1) }
                    }
                }
                if both {
                    RMRow(label: "Size the desktop icons separately", isLast: !apart) {
                        Toggle("", isOn: Binding(get: { apart }, set: { on in
                            // Starts where the dock is, so nothing jumps.
                            if on { session.draft.scales.desktop = session.draft.scales.dock }
                            session.draft.scales.linked = !on
                        }))
                        .toggleStyle(.switch).tint(.rmAccent)
                    }
                }
                if hasIconSize, apart || !bar {
                    RMRow(label: "Desktop icons", isLast: true) {
                        slider("Desktop icons", Binding(get: { let s = session.draft.scales; return s.linked ? s.dock : s.desktop }, set: {
                            session.draft.scales.desktop = $0
                            session.draft.scales.linked = false
                        }), 0.5...2, 0.1)
                    }
                }
            }
        }
    }

    // MARK: - Windows and appearance

    private var overlay: TitleBarOverlayController.Style? { cfg.chrome.flatMap { cfg.isXPBeOS || cfg.isMacBeOS ? .beTab : TitleBarOverlayController.style(for: $0.style ?? "") } }

    @ViewBuilder var windowsPage: some View {
        if let s = session.draft.style {
            RMCard(title: "Style", subtitle: session.conflict("style") ? "Changed elsewhere: please check" : String(format: L("For %@."), themeName),
                   headerAction: AnyView(Button("Restore Default") { session.draft.style = WindowsAppearance(s.era) }.buttonStyle(RMGhostButtonStyle())),
                   bodyPadding: 0) {
                VStack(spacing: 0) {
                    WindowsStyleOptions(draft: Binding(get: { session.draft.style ?? s }, set: { session.draft.style = $0 }), spacing: 0)
                }
            }
        }
        if cfg.name == "Windows 98" {
            RMCard(title: "Style", bodyPadding: 0) {
                RMRow(label: "Scheme", hint: hint("scheme98", "A Windows 98 Plus! desktop theme: colours, wallpaper, icons and cursors."), isLast: true) {
                    Picker("", selection: option(\.win98Scheme)) { ForEach(Win98Scheme.pickerOptions, id: \.id) { Text($0.display).tag($0.id) } }
                        .pickerStyle(.menu).labelsHidden().frame(width: 180)
                }
            }
        }
        if let mode = session.draft.mode {
            RMCard(title: "Style", subtitle: String(format: L("RetroMac\u{2019}s own look of %@. The Mac\u{2019}s appearance is under macOS integration."), themeName), bodyPadding: 0) {
                RMRow(label: "Appearance", hint: hint("mode", "Light is the look Mac OS X shipped with. Dark is RetroMac's own design."), isLast: true, stacked: true) {
                    Picker("", selection: Binding(get: { mode }, set: { session.draft.mode = $0 })) {
                        ForEach(AquaDark.Mode.allCases, id: \.self) { Text(L($0.name)).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                }
            }
        }
        if cfg.chrome?.style == "gem" {
            RMCard(title: "Style", bodyPadding: 0) {
                RMRow(label: "Desktop resolution",
                      hint: hint("gemResolution", "TOS original draws each Falcon pixel as two points, as the theme was designed; 50% draws the menu bar, icons and windows at half that size, with room for more."), isLast: true) {
                    Picker("", selection: option(\.gemResolution)) { Text("TOS original").tag("original"); Text("50%").tag("half") }
                        .labelsHidden().pickerStyle(.menu).frame(width: 160)
                }
            }
        }
        decorationCard
        if FirefoxMatch.profile(forTheme: cfg.name) != nil {
            FirefoxMatchCard(on: option(\.matchFirefox), hint: hint("matchFirefox"), themeName: themeName)
        }
        integrationCard
        changesCard
        LookIconPack(theme: theme, themeName: themeName)
    }

    private var decorationCard: some View {
        RMCard(title: "Window decoration", subtitle: "All compatible themes.", bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Window borders", hint: hint("borders", "A border around every window in the theme's colours."), isLast: overlay == nil) { sw(\.themeWindowBorders) }
                if let overlay {
                    let on = session[\.themeTitleBars], moving = session[\.titleBarDragMode]
                    RMRow(label: overlay.isBar ? "Title bars (experimental)" : "Traffic lights (experimental)",
                          hint: hint("titleBars", overlay.isBar
                            ? "The era's title bar above every window, with its own buttons; the real title bar keeps its toolbar, only the lights are hidden. Windows are drawn square, through a setting every app reads when it launches: an app that shows video (Webex, Teams) started while this is on may show grey tiles until it is restarted with it off — excluding it here does not help with that."
                            : "The era's glossy lights over the real ones, and nothing else changes. Close, minimise and zoom work."),
                          isLast: !on) { sw(\.themeTitleBars) }
                    if on {
                        if !TitleBarOverlayController.accessibilityGranted {
                            RMRow(label: "Needs Accessibility",
                                  hint: "The controls drive the real windows through Accessibility; until it is granted nothing is drawn.") { permissionButton }
                        }
                        RMRow(label: "Moving windows",
                              hint: hint("moving", moving == "outline"
                                ? "Dragged by the theme's bar, only an outline moves and the window follows when you let go. Dragged by the app's own title bar, the window itself still moves — macOS gives RetroMac no way to stop that — but the bars and borders step aside for an outline until it stops, so nothing trails behind."
                                : moving == "live"
                                    ? "The window itself moves, under every theme."
                                    : "As the era did: an outline under System 6 and 7, Mac OS 8 and 9, Windows 3.1 and 95 and CDE; the window itself elsewhere.")) {
                            Picker("", selection: option(\.titleBarDragMode)) {
                                Text("As the era did").tag("era"); Text("Outline").tag("outline"); Text("Whole window").tag("live")
                            }
                            .labelsHidden().pickerStyle(.menu).frame(width: 160)
                        }
                        LookExceptions(apps: option(\.themeTitleBarsExcludedApps))
                    }
                }
            }
        }
    }

    private var integrationCard: some View {
        RMCard(title: "macOS integration",
               subtitle: "All compatible themes. Changes to macOS itself while the theme is on; all of them are undone when it goes off.",
               bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Match macOS appearance", hint: hint("matchAppearance", "macOS appearance and accent colour to fit the theme.")) { sw(\.themeAdaptAppearance) }
                RMRow(label: "Match cursor", hint: hint("matchCursor", "The theme's own pointer set, system-wide.")) { sw(\.themeAdaptCursor) }
                if ["Windows XP", "Windows XP · Aqua"].contains(cfg.name) || cfg.isXPBeOS {
                    RMRow(label: "XP cursor size", hint: hint("cursorSize")) {
                        Picker("", selection: option(\.xpCursorSize)) { Text("Normal").tag(0); Text("Large").tag(1); Text("XL").tag(2) }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                    }
                }
                RMRow(label: "Terminal profile", hint: hint("terminal", "A matching Terminal profile: DOS green, BeOS, classic Mac, DOOM.")) { sw(\.themeTerminalProfile) }
                if cfg.systemTweaks != nil {
                    RMRow(label: "Classic Finder", hint: hint("classicFinder", "Opaque windows, classic scrollbars, list view, fewer animations.")) { sw(\.themeApplySystemTweaks) }
                }
                if NotchHider.isAvailable {
                    RMRow(label: "Hide the notch", hint: hint("hideNotch", "The resolution that stops below the camera, so the top of the screen runs straight across.")) { sw(\.hideNotch) }
                }
                RMRow(label: "Theme icons for system apps", hint: hint("systemIcons", "Swap the icons of Safari, Mail and friends in the Finder too.")) { sw(\.applySystemIcons) }
                RMRow(label: "Apply the icons now", hint: "At once, with the icons of the theme that is on.", isLast: true) {
                    HStack(spacing: 6) {
                        Button("Apply icons") { ThemeManager.shared.applyIconsToSystem() }.buttonStyle(RMDefaultButtonStyle())
                        Button("Revert") { ThemeManager.shared.revertSystemIcons() }.buttonStyle(RMDangerButtonStyle())
                    }
                }
            }
        }
    }

    /// Every change the theme makes to macOS as the draft has it, "yours → the theme's".
    private var changesCard: some View {
        let switches = ThemeSystemChanges.Switches(
            hideMenuBar: settings.hideMenuBar, appearance: session[\.themeAdaptAppearance], cursor: session[\.themeAdaptCursor],
            terminal: session[\.themeTerminalProfile], finderTweaks: session[\.themeApplySystemTweaks], titleBarCorners: session[\.themeTitleBars],
            systemIcons: session[\.applySystemIcons], ownWallpaper: session.draft.wallpaper == .keep)
        let changes = ThemeSystemChanges.list(for: cfg, isBuiltIn: theme?.isBuiltIn ?? true, switches: switches,
                                              hasCursors: ThemeSystemChanges.hasCursors(cfg.name), terminalProfile: TerminalThemer.profileName(forThemeNamed: cfg.name))
        return RMCard(title: String(format: L("What %@ changes on your Mac"), themeName),
                      subtitle: "Yours on the left, the theme's on the right. Everything goes back when the theme goes off.", bodyPadding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(changes.enumerated()), id: \.offset) { i, c in
                    RMRow(label: c.what, isLast: i == changes.count - 1) {
                        Text(verbatim: "\(L(c.before))  \u{2192}  \(L(c.after))").font(.rmSecondary).foregroundColor(.rmTextSecondary)
                            .accessibilityLabel("from \(L(c.before)) to \(L(c.after))")
                    }
                }
            }
        }
    }

    // MARK: - Startup sequence

    private var assisted: Bool { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var bootMode: BootPhaseMode {
        BootPhaseMode.effective(session.draft.boot.flatMap(BootPhaseMode.init(rawValue:)) ?? session[\.bootPhaseMode], hasOS: SplashController.hasOSBoot(cfg),
                                hasFirmware: cfg.boot?.firmware != nil, voiceOver: NSWorkspace.shared.isVoiceOverEnabled,
                                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    private var hasPCBIOS: Bool { cfg.boot?.firmware.map { $0 != "chime" && $0 != "uboot" } ?? false }

    @ViewBuilder var startupPage: some View {
        let hasOS = SplashController.hasOSBoot(cfg), hasFirmware = cfg.boot?.firmware != nil
        // Without the two aids' cut: what each choice is.
        let plain = { (m: BootPhaseMode) in LookBootPlayer.title(cfg, BootPhaseMode.effective(m, hasOS: hasOS, hasFirmware: hasFirmware)) }
        RMCard(title: "Default", subtitle: "All themes.", bodyPadding: 0) {
            RMRow(label: "Boot Phases", hint: hint("bootDefault", "What a theme plays when it starts."), isLast: true, stacked: true) {
                BootPhaseSlider(mode: option(\.bootPhaseMode))
            }
        }
        RMCard(title: themeName, bodyPadding: 0) {
            VStack(spacing: 0) {
                if hasOS || hasFirmware {
                    RMRow(label: String(format: L("Boot Phases for \u{201C}%@\u{201D}"), themeName),
                          hint: hint("boot", assisted ? "Off while VoiceOver or Reduce Motion is on: the theme comes straight up."
                                                      : L(session.draft.boot == nil ? "Use default" : "Only this theme") + ": " + plain(bootMode)),
                          isLast: bootMode == .desktop) {
                        Picker("", selection: $session.draft.boot) {
                            Text("Use default").tag(String?.none)
                            Text("Straight to the desktop").tag(String?.some(BootPhaseMode.desktop.rawValue))
                            if hasOS { Text("OS start").tag(String?.some(BootPhaseMode.os.rawValue)) }
                            if hasFirmware { Text(L(hasOS ? "Firmware and OS start" : "Firmware")).tag(String?.some(BootPhaseMode.full.rawValue)) }
                        }
                        .labelsHidden().fixedSize()
                    }
                } else {
                    RMRow(label: "Straight to the desktop", hint: "This theme has no boot of its own: it comes straight up.", isLast: true) { EmptyView() }
                }
                if bootMode != .desktop {
                    RMRow(label: "Start preview", hint: "Plays in the small desktop above.", isLast: true) {
                        Button(L(booting ? "Stop" : "Play")) { booting.toggle() }.buttonStyle(RMDefaultButtonStyle())
                    }
                }
            }
        }
        if WindowsSounds.folder(cfg.id) != nil {
            WindowsSoundsCard(choice: { option($0.setting) }, master: option(\.sounds.enabled),
                              themeID: cfg.id, subtitle: "All Windows themes.")
        }
        if hasPCBIOS {
            RMCard(bodyPadding: 0) {
                DisclosureGroup(isExpanded: $showsBIOS) {
                    VStack(spacing: 0) {
                        RMRow(label: "BIOS setup key", hint: hint("setupKey", "Pressed during the POST of a PC theme. The Mac's delete key (\u{232B}) counts as DEL; F keys may need fn.")) {
                            Picker("", selection: $session.all.bios.setupKey) {
                                Text("DEL (\u{232B})").tag("Delete")
                                ForEach(["F1", "F2", "F10"], id: \.self) { Text($0).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                        RMRow(label: "Quick POST", hint: hint("quickPOST")) { Toggle("", isOn: $session.all.bios.quickPOST).toggleStyle(.switch).tint(.rmAccent) }
                        RMRow(label: "Floppy seek at start", hint: hint("floppySeek")) { Toggle("", isOn: $session.all.bios.floppySeek).toggleStyle(.switch).tint(.rmAccent) }
                        RMRow(label: "BIOS setup", hint: hint("biosValues"), isLast: true) {
                            Button("Open BIOS setup") { quiet(); open = .setup }.buttonStyle(RMDefaultButtonStyle())
                        }
                    }
                } label: {
                    Text(L("All PC BIOS themes")).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary).padding(.vertical, 4)
                }
                .padding(.horizontal, RMSpacing.card).padding(.vertical, 8)
            }
        }
    }

    // MARK: - Theme extras

    /// Windows 98 and XP: Winamp's shortcut in the taskbar, which Ferramp stands in for.
    private var hasFerramp: Bool { ["Windows 98", "Windows XP", "Windows XP · Aqua"].contains(cfg.name) || cfg.isXPBeOS }
    private var hasMessenger: Bool { ["Windows 95", "Windows 98", "Windows Me"].contains(cfg.name) }
    private var hasSandra: Bool { cfg.desktopIcons?.contains { $0.type == "sandra" } == true }
    private var hasOwnExtras: Bool {
        cfg.id == AeroSnap.themeID || hasSandra || hasMessenger || hasFerramp || ["pacman", "doomslayer"].contains(cfg.dock.borderStyle ?? "")
    }

    @ViewBuilder var extrasPage: some View {
        if hasOwnExtras {
            RMCard(title: String(format: L("%@ extras"), themeName), bodyPadding: 0) {
                VStack(spacing: 0) {
                    if cfg.id == AeroSnap.themeID {
                        RMRow(label: "Aero Snap",
                              hint: hint("snap", "Drag a window by its title bar to the left or right edge for half the screen, to the top for all of it. Ctrl+Option+arrows do the same from the keyboard. Needs Accessibility.")) { sw(\.win7Snap) }
                        RMRow(label: "Aero Shake", hint: hint("shake", "Shake a window by its title bar to hide every other app; shake it again to bring them back.")) { sw(\.win7Shake) }
                        RMRow(label: "Aero Peek",
                              hint: hint("peek", "Rest the pointer on the strip at the right end of the taskbar to see the desktop through the windows, or on a window’s picture above its taskbar button or in Alt+Tab to see that window alone where it is. A window’s view needs Screen Recording. Off, the pictures, Alt+Tab and a click on the strip still work."), isLast: true) { sw(\.win7Peek) }
                    }
                    if hasSandra {
                        let own = SandraController.standard.values.merging(session[\.gamingPCHardware]) { $1 }
                        RMLinkRow(icon: "cpu", label: "PC hardware", hint: hint("hardware", "\(own["cpu"] ?? ""), \(own["speed"] ?? "") MHz"), isLast: true) { open = .hardware }
                    }
                    if cfg.id == P120.themeID {
                        // Lastenheft 63, H01 and H05–H07: one switch, the case with its power button, read-only parts.
                        RMRow(label: "Hardware simulation", hint: hint("p120", Win95PC(session[\.win95Hardware]).title), isLast: true) {
                            Toggle("", isOn: Binding(get: { session[\.win95HardwareSim] },
                                                     set: { P120Demo.shared.stop(); session[\.win95HardwareSim] = $0 })).toggleStyle(.switch).tint(.rmAccent)
                        }
                        P120Card()
                    }
                    if hasMessenger {
                        RMRow(label: "Messenger in the tray", hint: hint("messenger", "ICQ arrived in 1996 and MSN Messenger in 1999."), isLast: !hasFerramp) {
                            Picker("", selection: option(\.trayMessenger)) { Text("MSN Messenger").tag("msn"); Text("ICQ").tag("icq") }
                                .pickerStyle(.menu).labelsHidden().frame(width: 160)
                        }
                    }
                    if hasFerramp {
                        RMRow(label: "Ferramp in the taskbar", hint: "The Winamp-style player for macOS, with a shortcut in the taskbar and the Start menu.", isLast: true) {
                            Button("Pinned items\u{2026}") { session.page = .dock }.buttonStyle(RMDefaultButtonStyle())
                        }
                    }
                    if cfg.dock.borderStyle == "pacman" {
                        let on = session[\.pacmanAnimationEnabled]
                        RMRow(label: "Animate Pac-Man border", hint: hint("pacman", "Pac-Man runs once around the dock eating the dots."), isLast: !on) { sw(\.pacmanAnimationEnabled) }
                        if on { RMRow(label: "Clock mode", hint: hint("pacmanClock", "The dots become the hours and Pac-Man the hand."), isLast: true) { sw(\.pacmanClockMode) } }
                    }
                    if cfg.dock.borderStyle == "doomslayer" { slayerRows }
                }
            }
        }
        offerList
        RMCard(title: "Elsewhere in Settings", subtitle: "Both open with this theme, which stays as it is.", bodyPadding: 0) {
            VStack(spacing: 0) {
                RMLinkRow(icon: SettingsTab.shader.icon, label: "Shader", hint: shaderName) { go(.shader) }
                RMLinkRow(icon: SettingsTab.screensaver.icon, label: "Screensaver", hint: L("Which one this theme has"), isLast: true) { go(.screensaver) }
            }
        }
    }

    /// What SiSoft Sandra, Norton Utilities and Regedit report, part by part. An empty field has the theme's own value.
    @ViewBuilder var hardwarePage: some View {
        let standard = SandraController.standard
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(L("The PC that SiSoft Sandra, Norton Utilities and Regedit describe. Nothing is read from your Mac. An empty field has the theme\u{2019}s own value."))
                    .font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !session[\.gamingPCHardware].isEmpty { Button("Reset") { session[\.gamingPCHardware] = [:] }.buttonStyle(RMDefaultButtonStyle()) }
            }
            ForEach(SandraController.hardware, id: \.group) { group in
                RMCard(title: group.group, bodyPadding: 0) {
                    VStack(spacing: 0) {
                        ForEach(group.parts, id: \.id) { part in
                            RMRow(label: part.label, isLast: part.id == group.parts.last?.id) {
                                let own = standard.values[part.id] ?? ""
                                if let range = SandraController.counts[part.id] {
                                    Picker("", selection: hardware(part.id, own)) { ForEach(Array(range), id: \.self) { Text(String($0)).tag(String($0)) } }
                                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                                } else {
                                    TextField(own, text: hardware(part.id, "", digits: standard.numbers.contains(part.id)))
                                        .textFieldStyle(.roundedBorder).frame(width: 230)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func hardware(_ id: String, _ empty: String, digits: Bool = false) -> Binding<String> {
        Binding(get: { session[\.gamingPCHardware][id] ?? empty }, set: { new in
            let value = digits ? String(new.filter { "0"..."9" ~= $0 }.prefix(6)) : new
            session[\.gamingPCHardware][id] = value == empty ? nil : value
        })
    }

    /// The preset the theme runs with.
    var shaderName: String {
        if settings.themeShaderDisabled[cfg.settingsKey] == true { return L("Off with this theme") }
        let id = settings.presetForTheme(name: session.id) ?? settings.defaultPreset
        return (PresetRegistry.availablePresets + PaperLook.presets).first { $0.id == id }?.displayName ?? id
    }

    @ViewBuilder private var slayerRows: some View {
        RMRow(label: "Slayer size", hint: hint("slayerSize"), stacked: true) {
            HStack(spacing: 8) {
                Slider(value: option(\.slayerScale), in: 0.4...2.0, step: 0.05)
                Text(String(format: "%.2f×", session[\.slayerScale])).font(.rmMono(size: 11)).foregroundColor(.rmTextSecondary).frame(width: 44, alignment: .trailing)
            }
        }
        RMRow(label: "Run speed", hint: hint("slayerSpeed", "Pixels per second across the dock."), stacked: true) {
            HStack(spacing: 8) {
                Slider(value: option(\.slayerRunSpeed), in: 20...170, step: 2)
                Text("\(Int(session[\.slayerRunSpeed]))").font(.rmMono(size: 11)).foregroundColor(.rmTextSecondary).frame(width: 44, alignment: .trailing)
            }
        }
        RMRow(label: "Combat", hint: hint("slayerCombat", "How often the Slayer fires and gets fragged."), stacked: true) {
            Picker("", selection: option(\.slayerCombat)) { ForEach(["Calm", "Normal", "Intense"], id: \.self) { Text(L($0)).tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
        }
        RMRow(label: "Weapon", hint: hint("slayerWeapon", "Auto-cycle picks a new one each lap.")) {
            Picker("", selection: option(\.slayerWeapon)) {
                ForEach(["Auto-cycle", "Shotgun", "Chaingun", "Rocket", "Plasma", "Chainsaw", "BFG"], id: \.self) { Text(L($0)).tag($0) }
            }
            .labelsHidden().frame(width: 140)
        }
        RMRow(label: "Direction", hint: hint("slayerDirection")) {
            Picker("", selection: option(\.slayerDirection)) { Text("Right").tag("Right"); Text("Left").tag("Left") }
                .pickerStyle(.segmented).labelsHidden().frame(width: 140)
        }
        RMRow(label: "DOOM tile opens", hint: hint("doom", "Empty finds an installed DOOM by itself. A path or a bundle id also works."), isLast: true, stacked: true) {
            HStack(spacing: 6) {
                TextField("Auto-detect DOOM", text: option(\.doomLaunchTarget)).textFieldStyle(.roundedBorder)
                Button("Choose…") {
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.application]
                    p.canChooseDirectories = false
                    p.directoryURL = URL(fileURLWithPath: "/Applications")
                    if p.runModal() == .OK, let u = p.url { session[\.doomLaunchTarget] = u.path }
                }
                .buttonStyle(RMDefaultButtonStyle())
            }
        }
    }
}

// MARK: - Exceptions from the title bars

/// Apps whose windows keep their native title bar. Running apps are one click away; any other
/// app through the open panel.
/// Match Firefox (Lastenheft 59): the switch, the way to the add-on, whether Firefox is there.
private struct FirefoxMatchCard: View {
    @Binding var on: Bool
    let hint: String?
    let themeName: String
    @ObservedObject private var match = FirefoxMatch.shared

    var body: some View {
        RMCard(title: "Firefox", subtitle: String(format: L("Firefox in the colours of %@."), themeName), bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Match Firefox",
                      hint: hint ?? "Through RetroMac's own Firefox add-on. Firefox learns only which theme is on, and gets no RetroMac title bar: turn off Firefox's own title bar in Customize Toolbar so its tabs sit beside the lights. When the theme goes off, Firefox returns to its default theme, not to one you chose before.",
                      isLast: !on) {
                    Toggle("", isOn: $on).toggleStyle(.switch).tint(.rmAccent)
                }
                if on {
                    RMRow(label: match.connected ? "Firefox is connected" : "Firefox is not connected",
                          hint: match.connected ? nil : "In Firefox, open about:debugging, This Firefox, Load Temporary Add-on, and choose manifest.json from the folder Show Add-on opens. Then Connect to RetroMac in the add-on's settings. Firefox forgets the add-on when it quits.",
                          isLast: true, stacked: true) {
                        HStack(spacing: 6) {
                            Button("Show Add-on") { FirefoxMatch.shared.revealAddon() }.buttonStyle(RMDefaultButtonStyle())
                            Button("Disconnect") { AppSettings.shared.matchFirefox = false }.buttonStyle(RMGhostButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

private struct LookExceptions: View {
    @Binding var apps: [String]
    /// Where VoiceOver goes when the row it was on is removed: the next one, else "Add app…".
    /// Left to itself it landed far from Settings.
    @AccessibilityFocusState private var focus: String?

    var body: some View {
        RMRow(label: "Leave these apps alone", hint: apps.isEmpty ? "Every window gets them." : nil, isLast: apps.isEmpty) {
            Menu("Add app\u{2026}") {
                let running = NSWorkspace.shared.runningApplications
                    .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil
                              && $0.bundleIdentifier != Bundle.main.bundleIdentifier && !apps.contains($0.bundleIdentifier!) }
                    .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                ForEach(running, id: \.processIdentifier) { app in
                    Button(app.localizedName ?? app.bundleIdentifier!) { apps.append(app.bundleIdentifier!) }
                }
                if !running.isEmpty { Divider() }
                Button("Other app\u{2026}", action: choose)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityFocused($focus, equals: "")
        }
        ForEach(Array(apps.enumerated()), id: \.element) { index, id in
            // The app's name only: its bundle id under it read like leftover code, to VoiceOver too.
            RMRow(label: Self.name(id), isLast: index == apps.count - 1) {
                Button("Remove") {
                    let next = index + 1 < apps.count ? apps[index + 1] : (index > 0 ? apps[index - 1] : "")
                    apps.removeAll { $0 == id }
                    DispatchQueue.main.async { focus = next }
                }
                .buttonStyle(RMGhostButtonStyle())
                .accessibilityLabel("Remove \(Self.name(id))")
                .accessibilityFocused($focus, equals: id)
            }
        }
    }

    private static func name(_ id: String) -> String {
        if id == AppSettings.pacmanBundleID { return "Pac-Man" }   // inside RetroMac, not in /Applications
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.message = L("Choose an app whose windows keep their own title bar")
        panel.prompt = L("Exclude")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id) else { return }
        apps.append(id)
    }
}

// MARK: - Historic icons

/// The icon package of a theme: how much of it is in, and the way to bring a new one in or take
/// it out. File actions, which happen at once.
private struct LookIconPack: View {
    let theme: ThemeBundle?
    let themeName: String
    @State private var refresh = false
    @State private var message: String?

    var body: some View {
        let id = theme?.stableID ?? "", store = IconPackStore.shared
        let status = store.status(themeID: id, theme: theme)
        let icons = store.manifest(for: id)?.icons ?? []
        let adaptations = icons.filter { $0.kind == .eraAdaptation }.count
        let report = store.lastReport(for: id)
        _ = refresh
        return RMCard(title: "Historic icons",
                      subtitle: String(format: L("Icon packages for modern apps in \u{201C}%@\u{201D}: a folder with icons.json and its PNGs."), themeName),
                      bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: String(format: L("%d delivered \u{00B7} %d in use here \u{00B7} %d missing \u{00B7} %d invalid"), status.delivered, status.mapped, status.missing, status.invalid),
                      hint: status.delivered == 0 ? "No package for this theme yet. Apps show the theme's own icon or their real one."
                          : String(format: L("%d historical originals, %d style adaptations."), icons.count - adaptations, adaptations)) { EmptyView() }
                if let report, !report.invalid.isEmpty {
                    RMRow(label: "Turned away at the last import",
                          hint: report.invalid.prefix(6).map { "\($0.appID): \(L($0.reason))" }.joined(separator: "\n")
                            + (report.kept.isEmpty ? "" : "\n" + L("Kept the working icon of: ") + report.kept.joined(separator: ", ")),
                          stacked: true) { EmptyView() }
                }
                RMRow(label: "Package", hint: message ?? "Importing and removing happen at once.", isLast: true) {
                    HStack(spacing: 6) {
                        Button("Import\u{2026}") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.message = L("Choose an icon package folder (with icons.json)")
                            guard panel.runModal() == .OK, let url = panel.url else { return }
                            do {
                                let r = try store.importPackage(at: url)
                                message = String(format: L("%d icons in, %d turned away."), r.accepted.count, r.invalid.count)
                            } catch { message = error.localizedDescription }
                            refresh.toggle()
                        }
                        .buttonStyle(RMDefaultButtonStyle())
                        if status.delivered > 0 {
                            Button("Remove") { store.remove(themeID: id); message = nil; refresh.toggle() }.buttonStyle(RMDefaultButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Pinned items

/// What is in the taskbar, Dock or Quick Launch, in its order, and the theme's icon for each.
private struct LookPins: View {
    @ObservedObject var session: LookSession
    let themeName: String
    /// Winamp's place in the taskbar of Windows 98 and XP.
    let ferramp: Bool
    @State private var showAll = false
    @State private var picking: Picked?
    @State private var dragged: String?
    @State private var validated = false
    @State private var frames: [String: CGRect] = [:]
    /// The order when the drag began, for leaving the list with it.
    @State private var before: [String] = []

    private struct Picked: Identifiable { let id: String }

    var body: some View {
        let pins = session.all.pins, few = 5, shown = showAll ? pins : Array(pins.prefix(few)), more = pins.count > shown.count
        let offersFerramp = ferramp && !pins.contains(Ferramp.bundleID)
        RMCard(title: "Pinned items", subtitle: String(format: L("In the dock, taskbar or Quick Launch of all themes. An icon of your own is for %@ alone."), themeName),
               headerAction: AnyView(Button("Add app or folder\u{2026}", action: add).buttonStyle(RMDefaultButtonStyle())), bodyPadding: 0) {
            VStack(spacing: 0) {
                if pins.isEmpty { RMNote(text: "Nothing is pinned.").padding(.vertical, 4) }
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element) { i, id in row(id, isLast: i == shown.count - 1 && !more && !offersFerramp) }
                }
                .coordinateSpace(name: "pins")
                .onPreferenceChange(PinFrames.self) { frames = $0 }
                .onDrop(of: [UTType.text], delegate: PinDrop(pins: $session.all.pins, dragged: $dragged, validated: $validated, frames: frames, before: before))
                if more {
                    Button { withAnimation(.easeInOut(duration: 0.2)) { showAll = true } } label: {
                        Text(String(format: L("Show all %d\u{2026}"), pins.count)).font(.rmSecondary).foregroundColor(.rmAccentText)
                            .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if offersFerramp {
                    RMRow(label: "Ferramp", hint: "The Winamp-style player. Apply offers to install it where it is missing.", isLast: true) {
                        Button("Add") { session.all.pins.append(Ferramp.bundleID) }.buttonStyle(RMDefaultButtonStyle())
                    }
                }
            }
        }
        .sheet(item: $picking) { p in
            ThemeIconPickerSheet(bundleID: p.id, theme: session.theme,
                                 onSelectThemeIcon: { session.draft.icons[p.id] = $0; picking = nil },
                                 onBrowse: {
                                     picking = nil
                                     DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { browse(p.id) }
                                 },
                                 onCancel: { picking = nil })
        }
    }

    private func row(_ id: String, isLast: Bool) -> some View {
        let app = DockApp(id: id), custom = session.draft.icons[id], name = app.displayName
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                // Grip handle
                VStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 2) {
                            Circle().fill(Color.rmTextTertiary).frame(width: 2, height: 2)
                            Circle().fill(Color.rmTextTertiary).frame(width: 2, height: 2)
                        }
                    }
                }
                .accessibilityHidden(true)
                PinIcon(app: app, custom: custom).frame(width: 24, height: 24).accessibilityHidden(true)
                Text(name).font(.system(size: 13, weight: .medium)).foregroundColor(.rmTextPrimary).lineLimit(1)
                Spacer()
                if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == id }) { RMChip(text: "Running", tone: .on, showDot: true) }
                Button { session.theme?.availableIcons().isEmpty == false ? picking = Picked(id: id) : browse(id) } label: {
                    Image(systemName: custom != nil ? "paintbrush.fill" : "paintbrush").font(.system(size: 11))
                        .foregroundColor(custom != nil ? .rmAccent : .rmTextTertiary)
                }
                .buttonStyle(.plain).help(String(format: L("Icon for %@"), themeName))
                .accessibilityLabel("\(name): " + String(format: L("Icon for %@"), themeName))
                Menu {
                    Button("Move to Top") { move(id, by: -session.all.pins.count) }
                    Button("Move Up") { move(id, by: -1) }
                    Button("Move Down") { move(id, by: 1) }
                    if custom != nil { Button("Use the theme\u{2019}s icon") { session.draft.icons[id] = nil } }
                    Divider()
                    Button("Unpin", role: .destructive) { session.all.pins.removeAll { $0 == id } }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12)).foregroundColor(.rmTextTertiary).accessibilityLabel("\(name): " + L("More"))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            .padding(.vertical, 9).padding(.horizontal, RMSpacing.card)
            .contentShape(Rectangle())
            .onDrag {
                (dragged, validated, before) = (id, false, session.all.pins)
                return NSItemProvider(object: id as NSString)
            }
            .background(GeometryReader { g in Color.clear.preference(key: PinFrames.self, value: [id: g.frame(in: .named("pins"))]) })
            if !isLast { Rectangle().fill(Color.rmDivider).frame(height: 1).padding(.horizontal, RMSpacing.card) }
        }
    }

    private func move(_ id: String, by delta: Int) {
        var pins = session.all.pins
        guard let from = pins.firstIndex(of: id) else { return }
        pins.remove(at: from)
        pins.insert(id, at: max(0, min(pins.count, from + delta)))
        session.all.pins = pins
    }

    private func browse(_ id: String) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .icns, .tiff, .jpeg]
        panel.message = String(format: L("Choose a custom icon for \u{201C}%@\u{201D} theme"), themeName)
        panel.prompt = L("Set Icon")
        panel.level = .floating
        if panel.runModal() == .OK, let url = panel.url { session.draft.icons[id] = url.path }
    }

    /// An app, or a folder: a folder sits in the dock as a stack (a Downloads folder on an
    /// external disk, say). Dragging either onto the dock does the same.
    private func add() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application, .folder]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false   // an .app is picked, not opened
        panel.message = L("Select an application or a folder to add to the Dock")
        panel.prompt = L("Add")
        panel.level = .floating
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let id = url.pathExtension.lowercased() == "app" ? Bundle(url: url)?.bundleIdentifier : url.hasDirectoryPath ? DockApp.folderPrefix + url.path : nil
        guard let id, !session.all.pins.contains(id) else { return }
        session.all.pins.append(id)
        showAll = true
    }
}

private struct PinIcon: View {
    let app: DockApp
    let custom: String?

    var body: some View {
        let path = app.folderPath ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)?.path
        if let img = custom.flatMap({ NSImage(contentsOfFile: $0) }) ?? path.map({ NSWorkspace.shared.icon(forFile: $0) }) {
            Image(nsImage: img).resizable().scaledToFit()
        } else { Image(systemName: "app").resizable().scaledToFit() }
    }
}

/// Where each pinned row sits, for the list's drop target.
private struct PinFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

/// The list taking a dragged row, which reorders under the pointer; leaving the list puts the
/// order back, and the same drag can come back in. Only a drag that really carries the row's id
/// counts: a stale id from a drag cut short, or a text dragged in from elsewhere, moves nothing.
private struct PinDrop: DropDelegate {
    @Binding var pins: [String]
    @Binding var dragged: String?
    @Binding var validated: Bool
    let frames: [String: CGRect]
    let before: [String]

    func validateDrop(info: DropInfo) -> Bool { dragged != nil && info.hasItemsConforming(to: [UTType.text]) }

    func dropEntered(info: DropInfo) {
        guard let expected = dragged, let provider = info.itemProviders(for: [UTType.text]).first else { return }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            let carried = object as? String
            DispatchQueue.main.async { validated = carried == expected }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validated, let moving = dragged else { return DropProposal(operation: .cancel) }
        let y = info.location.y
        if let target = frames.first(where: { $0.value.minY <= y && y < $0.value.maxY })?.key, target != moving,
           let from = pins.firstIndex(of: moving), let to = pins.firstIndex(of: target) {
            withAnimation(.easeInOut(duration: 0.12)) { pins.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if validated, Set(before) == Set(pins) { pins = before }
        validated = false
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { dragged = nil; validated = false }
        return validated
    }
}
