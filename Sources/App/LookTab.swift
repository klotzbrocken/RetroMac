import SwiftUI
import UniformTypeIdentifiers

/// Settings › "Make the look complete": one page with a small desktop, three views of at most
/// five rows each, and Apply. Everything it shows is a draft of `LookSession`.
struct LookTab: View {
    @ObservedObject var session = LookSession.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var sound = SoundEngine.shared
    @ObservedObject private var games = GameLibraryModel.shared
    @ObservedObject private var apps = AppLibraryModel.shared
    /// What is open in place of the rows.
    @State private var open: Chooser?
    /// The theme's start plays in the small desktop.
    @State private var booting = false
    /// Goes up when the theme that is on changed outside.
    @State private var tick = 0

    enum Chooser: Equatable { case theme, widgets, background, style, size, sounds, boot, bios, setup, offers, game(String, all: Bool) }

    /// `open`: for the tests, which draw the choosers.
    init(session: LookSession = .shared, open: Chooser? = nil) {
        self.session = session
        _open = State(initialValue: open)
    }

    private var theme: ThemeBundle? { session.theme }
    /// For the rows and their choosers, which stand only under a theme.
    private var cfg: DockThemeConfig { session.theme!.config }
    private var offers: [LookOffer] { LookOffer.fitting(themeID: session.id) }
    private var themeName: String { theme.map { ThemeManager.displayName(for: $0.name, marker: false) } ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                let choosing = open == .theme || theme == nil
                if !wide || open == .setup { themeButton }
                if open == .setup, let theme {
                    setup(theme)
                } else {
                    previewBox
                    if wide { HStack(spacing: 10) { themeButton.layoutPriority(1); if !choosing { tabs } } }
                    if choosing { chooser(L("Choose a theme")) { themeGrid } }
                    else {
                        if !wide { tabs }
                        page
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, RMSpacing.page).padding(.top, 10)
            footer
        }
        .onAppear { refresh(); apps.refresh(); games.refresh() }
        .onDisappear(perform: quiet)
        .onChange(of: session.turn) { _ in open = nil; quiet(); refresh() }
        .onChange(of: session.page) { _ in open = nil; quiet() }
        .onReceive(settings.objectWillChange) { _ in DispatchQueue.main.async { refresh() } }   // once the new value is in
        .onReceive(NotificationCenter.default.publisher(for: .dockThemeChanged)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .dockAppsChanged)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh(); apps.refresh(); games.refresh()
        }
        .background {
            // Escape: first what plays, then the open chooser. The BIOS setup has its own Escape.
            if booting || sound.previewing || (open != nil && open != .setup) {
                Button("") { if booting || sound.previewing { quiet() } else { back() } }
                    .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
    }

    private func refresh() {
        session.refresh()
        tick += 1
        if session.page == .apps, theme != nil, offers.isEmpty { session.page = .look }
    }
    private func quiet() { booting = false; sound.stopPreview() }
    private func back() {
        switch open {
        case .game(_, all: true): open = .offers
        case .setup: open = .bios
        default: open = nil
        }
    }

    // MARK: - Theme and preview

    private var themeButton: some View {
        Button { open = open == .theme ? nil : .theme } label: {
            HStack(spacing: 5) {
                Text(theme == nil ? L("Choose a theme\u{2026}") : String(format: L("Theme: %@"), themeName)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
            }
        }
        .buttonStyle(RMDefaultButtonStyle())
    }

    /// With the sidebar folded the page is wider: the picture takes the room and stands without its
    /// card, the theme's button moves beside the tabs and the rows closer together.
    private var wide: Bool { settings.settingsSidebarCollapsed }
    private var boxHeight: CGFloat { wide ? 288 : 169 }
    private var previewSize: CGSize {
        let s = NSScreen.main?.frame.size ?? NSSize(width: 1470, height: 956), k = wide ? min(560 / s.width, (boxHeight - 4) / s.height) : min(420 / s.width, (boxHeight - 18) / s.height)
        return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
    }

    private var previewBox: some View {
        ZStack {
            if !wide || theme == nil { RoundedRectangle(cornerRadius: RMRadius.card).fill(Color.rmBorder.opacity(0.55)) }
            if let theme {
                Group {
                    if booting {
                        LookBootView(theme: theme, what: .phases(bootMode), bios: session.all.bios, onSave: { _ in },
                                     onSetup: { booting = false; open = .setup }, onEnd: { booting = false })
                            .accessibilityLabel(L("Start preview"))
                    } else {
                        LookPreview(scene: scene(theme, menu: open == .style), size: previewSize).equatable()
                    }
                }
                .frame(width: previewSize.width, height: previewSize.height)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .overlay(alignment: .bottomTrailing) { zoomButton.offset(x: 36) }
            }
        }
        .frame(maxWidth: .infinity).frame(height: boxHeight)
    }

    /// Folds the sidebar for the larger picture and back, like the button above the sidebar. Beside
    /// the picture: on it, it would cover the taskbar's clock or the menu bar.
    private var zoomButton: some View {
        let name = L(wide ? "Smaller preview" : "Larger preview")
        return Button { settings.settingsSidebarCollapsed.toggle() } label: {
            Image(systemName: wide ? "minus.magnifyingglass" : "plus.magnifyingglass")
                .font(.system(size: 14))
                .foregroundColor(.rmTextSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    private func scene(_ theme: ThemeBundle, menu: Bool = false, _ change: (inout LookTheme) -> Void = { _ in }) -> LookScene {
        var look = session.draft
        change(&look)
        return LookScene(theme: theme, look: look, pins: session.all.pins, clock: session.all.clock, menu: menu)
    }

    private var themeGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .top)], spacing: 12) {
            ForEach(ThemeManager.categories, id: \.self) { category in
                let list = ThemeManager.byAge(ThemeManager.shared.availableThemes.filter { ThemeManager.category(of: $0) == category })
                ForEach(list, id: \.stableID) { t in
                    let on = t.stableID == session.store.activeThemeID
                    LookTile(name: ThemeManager.displayName(for: t.name, marker: false), note: on ? L("On now") : nil,
                             on: t.stableID == session.id) {
                        LookPicture(url: t.previewImageURL)
                    } action: {
                        session.choose(t)
                        open = nil
                    }
                }
            }
        }
    }

    // MARK: - Views and footer

    private var tabs: some View {
        let pages = LookSession.Page.allCases.filter { $0 != .apps || !offers.isEmpty }
        return HStack(spacing: 2) {
            ForEach(pages, id: \.self) { p in
                Button { if session.page == p { open = nil } else { session.page = p } } label: {
                    Text(title(p)).font(.system(size: 12.5, weight: session.page == p ? .semibold : .regular))
                        .foregroundColor(session.page == p ? .rmTextPrimary : .rmTextSecondary)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background {
                            if session.page == p {
                                RoundedRectangle(cornerRadius: RMRadius.button).fill(Color.rmSurface).rmSidebarActiveShadow()
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(session.page == p ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: RMRadius.button + 2).fill(Color.rmBorder.opacity(0.55)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("View"))
    }
    private func title(_ p: LookSession.Page) -> String {
        switch p { case .look: return L("Look"); case .sound: return L("Sound & Start"); case .apps: return L("Apps & Games") }
    }

    @ViewBuilder private var page: some View {
        switch open {
        case .widgets: chooser(L("Widgets")) { widgetList }
        case .background: chooser(L("Background")) { backgrounds }
        case .style: chooser(L("Windows style")) { styles }
        case .size: chooser(L("Size")) { sizes }
        case .sounds: chooser(L("RetroMac sounds"), note: L("For all themes")) { soundModules }
        case .boot: chooser(L("Start sequence")) { bootChoices }
        case .bios: chooser(L("BIOS"), note: L("For all PC themes")) { biosOptions }
        case .offers: chooser(L("Apps & Games")) { VStack(spacing: 0) { offerList } }
        case .game(let id, _): if let t = InternetArchive.title(id: id) { chooser(t.name, back: L("Back to Apps & Games")) { gameSetup(t) } }
        case nil, .theme, .setup:
            switch session.page {
            case .look: lookRows
            case .sound: soundRows
            case .apps: appRows
            }
        }
    }

    private func chooser<C: View>(_ title: String, note: String? = nil, back label: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if theme != nil {
                    Button { back() } label: {
                        Label(label ?? L("Back"), systemImage: "chevron.left").font(.system(size: 12.5)).foregroundColor(.rmAccentText)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let note { Text(note).font(.rmSecondary).foregroundColor(.rmTextSecondary) }
            }
            .frame(height: 24)
            ScrollView { content().frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3).padding(.horizontal, 3) }
                .padding(.horizontal, -3)
        }
    }

    private var footer: some View {
        _ = tick   // "is it on?" is asked of the theme manager, which publishes nothing
        let conflicts = (LookTheme.fields.map(\.id) + LookGlobal.fields.map(\.id)).filter { session.conflict($0) }
        return VStack(spacing: 0) {
            Rectangle().fill(Color.rmBorder).frame(height: 1)
            HStack(spacing: RMSpacing.md) {
                Button(L("Discard")) { session.discard() }
                    .buttonStyle(RMDefaultButtonStyle()).disabled(!session.hasOpenDrafts).opacity(session.hasOpenDrafts ? 1 : 0.5)
                Spacer(minLength: 0)
                if !conflicts.isEmpty {
                    Text(L("Some values changed elsewhere. The new ones are shown."))
                        .font(.rmSecondary).foregroundColor(.rmTextSecondary).lineLimit(2)
                    Button(L("Keep them")) { conflicts.forEach { session.settle($0) } }.buttonStyle(RMDefaultButtonStyle())
                }
                let ready = session.hasChanges && conflicts.isEmpty
                Button(L("Apply")) {
                    quiet()
                    if session.apply() { MenuKeyboard.announce(L("Applied")) }
                }
                .buttonStyle(RMPrimaryButtonStyle()).disabled(!ready).opacity(ready ? 1 : 0.5)
            }
            .padding(.horizontal, RMSpacing.page).frame(height: 59)
            .background(Color.rmSurface)
        }
    }

    // MARK: - Rows

    private func row<V: View>(_ name: String, note: String? = nil, warn: Bool = false, field: String? = nil, @ViewBuilder _ value: () -> V) -> some View {
        let changed = field.map { session.conflict($0) } ?? false
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary)
                    .frame(width: 168, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    value()
                    if let note = changed ? L("Changed elsewhere: please check") : note {
                        Text(note).font(.rmCaption).foregroundColor(warn || changed ? .rmDanger : .rmTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: wide ? 32 : 46)
            Rectangle().fill(Color.rmDivider).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
    }

    /// A row that opens its chooser: the whole of it is the button.
    private func opener(_ name: String, _ value: String, note: String? = nil, field: String? = nil, _ to: Chooser) -> some View {
        Button { quiet(); open = to } label: {
            row(name, note: note, field: field) {
                HStack(spacing: 6) {
                    Text(value).font(.rmBody).foregroundColor(.rmTextPrimary).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundColor(.rmTextTertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name).accessibilityValue(value).accessibilityAddTraits(.isButton)
    }

    private func check(_ name: String, icon: NSImage? = nil, note: String? = nil, on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Button { set(!on) } label: {
            HStack(spacing: 10) {
                if let icon { Image(nsImage: icon).resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true) }
                Text(name).font(.rmBody).foregroundColor(.rmTextPrimary)
                if let note { Text(note).font(.rmSecondary).foregroundColor(.rmTextSecondary) }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundColor(on ? .rmAccent : .rmTextTertiary)
            }
            .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(name, isOn: Binding(get: { on }, set: set)) }
    }

    /// One of several in a list.
    private func choice(_ name: String, note: String? = nil, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundColor(.rmAccent).opacity(on ? 1 : 0)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.rmBody).foregroundColor(.rmTextPrimary)
                    if let note { Text(note).font(.rmSecondary).foregroundColor(.rmTextSecondary) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - Look

    private var lookRows: some View {
        VStack(spacing: 0) {
            if settings.dockOnly {
                Text(L("\u{201C}Dock only\u{201D} is on: the theme changes nothing on the desktop itself, so widgets and background are not offered here."))
                    .font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
            } else {
                row(L("Desktop"), note: sourceNote, warn: session.sourceError != nil, field: "source") {
                    Picker(L("Desktop"), selection: $session.draft.source) {
                        Text(L("Widgets")).tag(AppSettings.DesktopSource?.some(.widgets))
                        Text(L("My desktop")).tag(AppSettings.DesktopSource?.some(.finder))
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if session.draft.source == .widgets {
                    opener(L("Widgets"), String(format: L("%d selected"), widgets.filter(\.on).count), .widgets)
                }
                opener(L("Background"), wallpaperName, field: "wallpaper", .background)
            }
            if let s = session.draft.style { opener(L("Windows style"), styleName(s), field: "style", .style) }
            if LookMiniature.hasBarSize(cfg) || hasIconSize { opener(L("Size"), sizeName, field: "size", .size) }
        }
    }

    private var sourceNote: String? {
        if let e = session.sourceError { return e }
        switch session.draft.source {
        case nil: return L("Both are on the desktop now. Choose one.")
        case .finder: return L("Your own files and folders. The preview shows examples.")
        default: return nil
        }
    }

    private struct Widget { let name: String, icon: () -> NSImage?, on: Bool, set: (Bool) -> Void }
    private var widgets: [Widget] {
        let own = cfg.chrome?.style == "gem" ? [] : DesktopStore.load(theme: cfg.settingsKey).added
        var out = (DesktopIconsController.entries(for: theme) + own).map { e in
            Widget(name: e.name, icon: { DesktopIconsController.loadIconImage(for: e, theme: theme, size: 32) },
                   on: !session.draft.removed.contains(e.name)) { on in
                if on { session.draft.removed.remove(e.name) } else { session.draft.removed.insert(e.name) }
            }
        }
        func glyph(_ n: String) -> () -> NSImage? { { NSImage(systemSymbolName: n, accessibilityDescription: nil) } }
        if cfg.sidebar != nil {
            out.append(Widget(name: L("Sidebar"), icon: glyph("sidebar.right"), on: session.draft.sidebar) { session.draft.sidebar = $0 })
        }
        out.append(Widget(name: L("Desktop clock (all themes)"), icon: glyph("clock"), on: session.all.clock) { session.all.clock = $0 })
        return out
    }
    private var widgetList: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible())], spacing: 0) {
            ForEach(Array(widgets.enumerated()), id: \.offset) { _, w in check(w.name, icon: w.icon(), on: w.on, w.set) }
        }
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

    private func styleName(_ s: WindowsAppearance) -> String {
        let names = styleNames(s.era)
        return s.era == .xp ? L(s.luna.name) : s.basic ? names.basic : names.aero + ", " + s.colorName
    }
    private func styleNames(_ era: WindowsAppearance.Era) -> (basic: String, aero: String) {
        era == .vista ? ("Windows Vista Basic", "Windows Aero") : ("Windows 7 Basic", "Aero Glass")
    }
    /// One tile with the small desktop as it would be.
    private func sample(_ name: String, on: Bool, menu: Bool = false, _ change: @escaping (inout LookTheme) -> Void) -> some View {
        LookTile(name: name, on: on) {
            if let theme { LookPreview(scene: scene(theme, menu: menu, change), size: CGSize(width: 130, height: 130 * previewSize.height / previewSize.width)).equatable() }
        } action: { change(&session.draft) }
    }
    @ViewBuilder private var styles: some View {
        if let s = session.draft.style {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(136), spacing: 12, alignment: .top), count: 3), alignment: .leading) {
                    if s.era == .xp {
                        ForEach(WindowsAppearance.Luna.allCases, id: \.self) { l in
                            sample(L(l.name), on: s.luna == l, menu: true) { $0.style?.luna = l }
                        }
                    } else {
                        sample(styleNames(s.era).basic, on: s.basic, menu: true) { $0.style?.basic = true }
                        sample(styleNames(s.era).aero, on: !s.basic, menu: true) { $0.style?.basic = false }
                    }
                }
                if s.era != .xp, !s.basic {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 4), count: 8), alignment: .leading, spacing: 4) {
                        ForEach(WindowsAppearance.colors(s.era), id: \.id) { c in
                            Button { session.draft.style?.pick(c) } label: { WindowsAppearanceView.Swatch(color: c, on: c.id == s.colorID) }
                                .buttonStyle(.plain).help(c.name).accessibilityLabel(c.name)
                                .accessibilityAddTraits(c.id == s.colorID ? .isSelected : [])
                        }
                    }
                    HStack {
                        Text(String(format: L("Current color: %@"), s.colorName)).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                        Spacer(minLength: 0)
                        Button(L("More colors\u{2026}")) { WindowsAppearanceWindow.show(s.era) }.buttonStyle(RMDefaultButtonStyle())
                            .help(L("Opens the color mixer, which has an Apply of its own."))
                    }
                }
            }
        }
    }

    private var hasIconSize: Bool { !settings.dockOnly && session.draft.source == .widgets && !DesktopIconsController.entries(for: theme).isEmpty }
    private var barName: String { L(cfg.dock.fullWidth == true ? "Taskbar" : "Dock") }
    private var sizeName: String {
        let s = session.draft.scales
        if !s.linked, s.desktop != s.dock { return L("Individual") }
        return AppSettings.TaskbarSize.step(for: s.dock).map { L($0.title) } ?? "\(Int((s.dock * 100).rounded())) %"
    }
    private var sizes: some View {
        let s = session.draft.scales, together = s.linked || s.desktop == s.dock
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(136), spacing: 12, alignment: .top), count: 3), alignment: .leading) {
                ForEach(AppSettings.TaskbarSize.allCases, id: \.self) { step in
                    sample(L(step.title), on: together && AppSettings.TaskbarSize.step(for: s.dock) == step) {
                        $0.scales = .init(dock: step.rawValue, desktop: step.rawValue, linked: true)
                    }
                }
            }
            if hasIconSize, LookMiniature.hasBarSize(cfg) {
                Toggle(L("Adjust separately"), isOn: Binding(get: { !session.draft.scales.linked }, set: { apart in
                    if apart { session.draft.scales.desktop = session.draft.scales.dock }
                    session.draft.scales.linked = !apart
                }))
                .toggleStyle(.checkbox).font(.rmBody)
            }
            if LookMiniature.hasBarSize(cfg), !s.linked || !hasIconSize {
                if cfg.dock.taskbarProfile == "classic" {
                    HStack {
                        Text(barName).font(.rmBody).frame(width: 110, alignment: .leading)
                        Picker(barName, selection: $session.draft.scales.dock) {
                            ForEach(AppSettings.TaskbarSize.allCases, id: \.self) { Text(L($0.title)).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                } else { scale(barName, $session.draft.scales.dock) }
            }
            if hasIconSize, !s.linked { scale(L("Desktop icons"), $session.draft.scales.desktop) }
        }
    }
    private func scale(_ name: String, _ value: Binding<Float>) -> some View {
        HStack {
            Text(name).font(.rmBody).frame(width: 110, alignment: .leading)
            Slider(value: value, in: 0.5...2, step: 0.1).tint(.rmAccent).frame(width: 200)
                .accessibilityLabel(name).accessibilityValue("\(Int((value.wrappedValue * 100).rounded())) %")
            Text("\(Int((value.wrappedValue * 100).rounded())) %").font(.rmSecondary).foregroundColor(.rmTextSecondary).accessibilityHidden(true)
        }
    }

    // MARK: - Sound & Start

    private var assisted: Bool { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private func effective(_ raw: String?) -> BootPhaseMode {
        BootPhaseMode.effective(raw.flatMap(BootPhaseMode.init(rawValue:)) ?? settings.bootPhaseMode, hasOS: SplashController.hasOSBoot(cfg),
                                hasFirmware: cfg.boot?.firmware != nil, voiceOver: NSWorkspace.shared.isVoiceOverEnabled,
                                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    private var bootMode: BootPhaseMode { effective(session.draft.boot) }
    private var hasPCBIOS: Bool { cfg.boot?.firmware.map { $0 != "chime" && $0 != "uboot" } ?? false }

    private var soundRows: some View {
        let s = session.all.sounds, blocked = sound.previewBlocked(s)
        let silent = !s.keyboard.enabled && !s.drive.enabled && !s.fan.enabled && !s.deviceSounds
        return VStack(spacing: 0) {
            row(L("RetroMac sounds"), field: "volume") {
                HStack(spacing: 10) {
                    Toggle(L("RetroMac sounds"), isOn: $session.all.sounds.enabled).toggleStyle(.switch).labelsHidden().tint(.rmAccent).controlSize(.small)
                    Slider(value: $session.all.sounds.volume, in: 0...1).tint(.rmAccent).frame(width: 110).disabled(!s.enabled)
                        .accessibilityLabel(L("Volume")).accessibilityValue("\(Int((s.volume * 100).rounded())) %")
                    Button { quiet(); open = .sounds } label: {
                        HStack(spacing: 6) {
                            Text(L("Choose sounds")).font(.rmBody)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundColor(.rmTextTertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            row(L("Sound sample"), note: blocked.map(L) ?? (silent ? L("No sound is chosen.") : nil)) {
                let playing = sound.previewing && !booting
                Button(L(playing ? "Stop" : "Play")) {
                    if playing { sound.stopPreview() } else { quiet(); sound.previewMix(s) }
                }
                .buttonStyle(RMDefaultButtonStyle()).disabled(!playing && (blocked != nil || silent))
            }
            if SplashController.hasOSBoot(cfg) || cfg.boot?.firmware != nil {
                opener(L("Start sequence"), LookBootPlayer.title(cfg, bootMode), note: assisted ? L("VoiceOver or Reduce Motion is on.") : nil, field: "boot", .boot)
            } else {
                row(L("Start sequence")) { Text(L("Straight to the desktop")).font(.rmBody).foregroundColor(.rmTextPrimary) }
            }
            if hasPCBIOS { opener(L("Set up BIOS"), String(format: L("%@ opens it during the start"), keyName(session.all.bios.setupKey)), field: "setupKey", .bios) }
            if bootMode != .desktop {
                row(L("Start preview")) {
                    Button(L(booting ? "Stop" : "Play")) { if booting { quiet() } else { quiet(); booting = true } }
                        .buttonStyle(RMDefaultButtonStyle())
                }
            }
        }
    }

    private var soundModules: some View {
        VStack(spacing: 0) {
            check(L("Keyboard"), on: session.all.sounds.keyboard.enabled) { session.all.sounds.keyboard.enabled = $0 }
            check(L("Virtual drive"), on: session.all.sounds.drive.enabled) { session.all.sounds.drive.enabled = $0 }
            check(L("Fan"), on: session.all.sounds.fan.enabled) { session.all.sounds.fan.enabled = $0 }
            check(L("Device chime"), note: L("Windows XP, Vista and 7"), on: session.all.sounds.deviceSounds) { session.all.sounds.deviceSounds = $0 }
        }
    }

    private var bootChoices: some View {
        // Without the two aids' cut: what each choice is.
        func plain(_ m: BootPhaseMode) -> String {
            LookBootPlayer.title(cfg, BootPhaseMode.effective(m, hasOS: SplashController.hasOSBoot(cfg), hasFirmware: cfg.boot?.firmware != nil))
        }
        var modes: [(BootPhaseMode, String)] = [(.desktop, L("Straight to the desktop"))]
        if SplashController.hasOSBoot(cfg) { modes.append((.os, L("OS start"))) }
        if cfg.boot?.firmware != nil { modes.append((.full, L(SplashController.hasOSBoot(cfg) ? "Firmware and OS start" : "Firmware"))) }
        return VStack(spacing: 0) {
            choice(L("Use default"), note: plain(settings.bootPhaseMode), on: session.draft.boot == nil) { session.draft.boot = nil }
            ForEach(modes, id: \.0) { m, name in
                choice(name, note: m == .desktop ? nil : plain(m), on: session.draft.boot == m.rawValue) { session.draft.boot = m.rawValue }
            }
        }
    }

    private func keyName(_ k: String) -> String { k == "Delete" ? "DEL (\u{232B})" : k }
    private var biosOptions: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("Setup key")).font(.rmBody)
                Spacer(minLength: 0)
                Picker(L("Setup key"), selection: $session.all.bios.setupKey) {
                    ForEach(["Delete", "F1", "F2", "F10"], id: \.self) { Text(keyName($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            .frame(height: 30)
            check(L("Quick POST"), on: session.all.bios.quickPOST) { session.all.bios.quickPOST = $0 }
            check(L("Floppy seek at start"), on: session.all.bios.floppySeek) { session.all.bios.floppySeek = $0 }
            Button(L("Open BIOS setup")) { quiet(); open = .setup }.buttonStyle(RMDefaultButtonStyle()).padding(.top, 6)
        }
    }

    private func setup(_ theme: ThemeBundle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { back() } label: { Label(L("Back"), systemImage: "chevron.left").font(.system(size: 12.5)).foregroundColor(.rmAccentText) }
                    .buttonStyle(.plain)
                Spacer(minLength: 0)
                Text(L("Escape leaves it, F10 saves into your changes.")).font(.rmSecondary).foregroundColor(.rmTextSecondary)
            }
            .frame(height: 24)
            LookBootView(theme: theme, what: .setup, bios: session.all.bios, onSave: { session.all.bios = $0 }, onSetup: {}, onEnd: { back() })
                .aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity)
        }
    }

    // MARK: - Apps & Games

    private var appRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(offers.prefix(3)) { card($0, all: false) }
            if offers.count > 3 {
                Button { open = .offers } label: {
                    Text(String(format: L("Show all %d that fit"), offers.count)).font(.rmBody).foregroundColor(.rmAccentText).frame(height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
    @ViewBuilder private var offerList: some View {
        let parts = [(L("Apps"), offers.filter { !$0.isGame }), (L("Games"), offers.filter(\.isGame))].filter { !$0.1.isEmpty }
        ForEach(parts, id: \.0) { name, list in
            Text(name).font(.rmSecondary).foregroundColor(.rmTextSecondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            ForEach(list) { card($0, all: true) }
        }
    }

    private func card(_ o: LookOffer, all: Bool) -> some View {
        let error = o.isGame ? games.errors[o.id] : apps.errors[o.id]
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: icon(o)).resizable().scaledToFit().frame(width: 32, height: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(o.name).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary).lineLimit(1)
                    Text(error ?? detail(o)).font(.rmSecondary).foregroundColor(error == nil ? .rmTextSecondary : .rmDanger)
                        .lineLimit(error == nil ? 2 : nil).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if let t = o.game { gameActions(t, all: all) } else { appActions(o) }
            }
            .frame(minHeight: wide ? 46 : 56)
            Rectangle().fill(Color.rmDivider).frame(height: 1)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(o.name)
    }

    private func installed(_ o: LookOffer) -> URL? { o.app.flatMap(AppCatalog.installedURL) }
    private func icon(_ o: LookOffer) -> NSImage {
        if o.isGame {
            return DesktopIconsController.loadIconImage(for: .init(name: o.name, icon: "", type: o.id), theme: theme, size: 32)
        }
        if let url = installed(o) { return NSWorkspace.shared.icon(forFile: url.path) }
        if o.id == "ferramp", let url = theme?.iconResource("reamp.png"), let img = NSImage(contentsOf: url) { return img }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
    private func detail(_ o: LookOffer) -> String {
        if let t = o.game, games.activeID == t.id { return games.status }
        if o.isGame || installed(o) != nil || o.app.map(AppCatalog.isInstalled) == true { return L(o.purpose) }
        if apps.activeID == o.id { return L("Installing now\u{2026}") }
        let from: String
        switch o.app?.source {
        case .github, .terminal, nil: from = "GitHub"
        case .direct(let url): from = url.host ?? ""
        case .appStore: from = "Mac App Store"
        case .castaway: from = o.app?.page.host ?? ""
        }
        return L(o.purpose) + " \u{00B7} " + from
    }

    @ViewBuilder private func appActions(_ o: LookOffer) -> some View {
        if let id = o.bundleID, installed(o) != nil, !cfg.hidesDock {
            let on = session.all.pins.contains(id), bar = cfg.dock.fullWidth == true
            Button(L(on ? (bar ? "Remove from taskbar" : "Remove from Dock") : (bar ? "Pin to taskbar" : "Keep in Dock"))) {
                if on { session.all.pins.remove(id) } else { session.all.pins.insert(id) }
            }
            .buttonStyle(RMGhostButtonStyle()).help(L("Shows in the preview first and takes effect with Apply."))
        }
        if apps.activeID == o.id {
            ProgressView().controlSize(.small).accessibilityLabel(L("Installing now\u{2026}"))
        } else if let a = o.app {
            if AppCatalog.isInstalled(a) {
                Button(L("Open")) { apps.open(a) }.buttonStyle(RMDefaultButtonStyle())
            } else if case .appStore(let url) = a.source {
                Button("App Store") { NSWorkspace.shared.open(url) }.buttonStyle(RMDefaultButtonStyle())
            } else {
                Button(L(apps.errors[a.id] == nil ? "Install" : "Try again")) { apps.install(a) }
                    .buttonStyle(RMDefaultButtonStyle()).disabled(apps.activeID != nil)
            }
        }
    }

    @ViewBuilder private func gameActions(_ t: InternetArchive.Title, all: Bool) -> some View {
        let busy = games.activeID != nil, here = games.installed.contains(t.id), failed = games.errors[t.id] != nil
        if games.activeID == t.id {
            if games.indeterminate || games.fraction == 0 { ProgressView().controlSize(.small).accessibilityLabel(L("Installing now\u{2026}")) }
            else { ProgressView(value: games.fraction).frame(width: 80).accessibilityLabel(L("Installing now\u{2026}")) }
        } else if here {
            if t.shareware != nil, !InternetArchive.isFullVersion(t, InternetArchive.installedFiles(t)) {
                Button(L(failed ? "Choose another folder\u{2026}" : "Add full version\u{2026}")) { games.importFullVersion(t) }
                    .buttonStyle(RMGhostButtonStyle()).disabled(busy)
            }
            if t.engine.isInstalled || t.engine == .bundled { Button(L("Play")) { quiet(); games.play(t) }.buttonStyle(RMDefaultButtonStyle()) }
            else { Button(String(format: L("Install %@"), t.engine.name)) { games.download(t) }.buttonStyle(RMDefaultButtonStyle()).disabled(busy) }
        } else if t.shareware == nil, !t.freelyDistributable {
            // One way only: straight to the file dialog, which names what is wanted.
            Button(L(failed ? "Choose another folder\u{2026}" : "Set up\u{2026}")) { games.importFullVersion(t) }
                .buttonStyle(RMDefaultButtonStyle()).disabled(busy)
        } else {
            Button(L("Set up\u{2026}")) { open = .game(t.id, all: all) }.buttonStyle(RMDefaultButtonStyle()).disabled(busy)
        }
    }

    private func gameSetup(_ t: InternetArchive.Title) -> some View {
        let failed = games.errors[t.id], busy = games.activeID != nil
        let done = { if games.errors[t.id] == nil, case .game(t.id, _)? = open { back() } }
        let engine = t.engine.isInstalled || t.engine == .bundled ? "" : " + \(t.engine.name) \(t.engine.sizeNote)"
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("How do you want to play?")).font(.rmBody).foregroundColor(.rmTextSecondary)
            HStack(alignment: .top, spacing: 12) {
                if !t.freelyDistributable {
                    option(L(failed == nil ? "Choose game files\u{2026}" : "Choose another folder\u{2026}"), L("Full version from your own copy") + engine) {
                        games.importFullVersion(t, done: done)
                    }
                }
                if let s = t.shareware {
                    option(L(s.source == .quake2Demo ? "Install demo" : "Install shareware"), "\(s.episode), \(s.sizeNote)" + engine) {
                        games.downloadShareware(t, done: done)
                    }
                } else if t.freelyDistributable {
                    option(String(format: L("Install %@"), t.name), InternetArchive.sizeText(t.bytes) + engine) { games.download(t) }
                }
            }
            .disabled(busy)
            if games.activeID == t.id {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Installing now\u{2026}") + " " + games.status).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                }
                .accessibilityElement(children: .combine)
            }
            if let failed { Text(failed).font(.rmSecondary).foregroundColor(.rmDanger).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: games.installed) { now in if now.contains(t.id), games.errors[t.id] == nil { done() } }
    }
    private func option(_ name: String, _ note: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary)
                Text(note).font(.rmSecondary).foregroundColor(.rmTextSecondary).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: RMRadius.card).fill(Color.rmSurface))
            .overlay(RoundedRectangle(cornerRadius: RMRadius.card).strokeBorder(Color.rmBorderStrong, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A picture with its name and, when chosen, a tick.
private struct LookTile<Picture: View>: View {
    let name: String
    var note: String? = nil
    let on: Bool
    @ViewBuilder let picture: () -> Picture
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Color.rmSurface2.aspectRatio(16 / 10, contentMode: .fit)
                    .overlay(picture().allowsHitTesting(false))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Color.rmAccent : Color.rmBorderStrong, lineWidth: on ? 2 : 1))
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.rmAccent).padding(4)
                        }
                    }
                Text(name).font(.rmSecondary).foregroundColor(.rmTextPrimary).lineLimit(2).multilineTextAlignment(.center)
                if let note { Text(note).font(.rmCaption).foregroundColor(.rmAccentText) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, note].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// A file as a tile shows it: filling it, or laid out as a pattern.
private struct LookPicture: View {
    let url: URL?
    var tiled = false
    var body: some View {
        if let url, let img = LookMiniature.picture(url, max: tiled ? 1200 : 320) {
            if tiled { Image(nsImage: img).resizable(resizingMode: .tile) } else { Image(nsImage: img).resizable().scaledToFill() }
        } else {
            Image(systemName: "photo").font(.system(size: 18)).foregroundColor(.rmTextTertiary)
        }
    }
}
