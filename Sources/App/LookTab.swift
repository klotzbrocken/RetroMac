import SwiftUI
import UniformTypeIdentifiers

/// Settings ▸ "Complete the look": the theme with a small desktop and its five parts, each a
/// page of its own (`LookPages.swift`), and Apply. Everything it shows is a draft of `LookSession`.
struct LookTab: View {
    @ObservedObject var session = LookSession.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var games = GameLibraryModel.shared
    @ObservedObject var apps = AppLibraryModel.shared
    @ObservedObject var p120Demo = P120Demo.shared
    /// What is open in place of the page.
    @State var open: Chooser?
    /// The theme's start plays in the small desktop.
    @State var booting = false
    /// The PC BIOS options are open.
    @State var showsBIOS = false
    /// Goes up when the theme that is on changed outside.
    @State private var tick = 0
    /// Coming back from a part, VoiceOver stands on its row again.
    @AccessibilityFocusState private var rowFocus: LookSession.Page?

    enum Chooser: Equatable { case theme, library, zoom, setup, hardware, game(String) }

    /// `open`: for the tests, which draw the choosers.
    init(session: LookSession = .shared, open: Chooser? = nil) {
        self.session = session
        _open = State(initialValue: open)
    }

    var theme: ThemeBundle? { session.theme }
    /// For the pages, which stand only under a theme.
    var cfg: DockThemeConfig { session.theme!.config }
    var offers: [LookOffer] { LookOffer.fitting(themeID: session.id) }
    var themeName: String { theme.map { ThemeManager.displayName(for: $0.name, marker: false) } ?? "" }
    /// A plain setting of the draft.
    func option<V: Hashable>(_ path: ReferenceWritableKeyPath<AppSettings, V>) -> Binding<V> {
        Binding(get: { session[path] }, set: { session[path] = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if theme == nil || open == .theme { chooser(L("Change theme")) { themeGrid } }
                else if let open { self.open(open) }
                else if session.page == .overview { overview }
                else { part }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
            // Escape: first what plays, then what is open, then the overview. The BIOS setup has its own.
            if booting || p120Demo.running || (open != .setup && (open != nil || session.page != .overview)) {
                Button("") { if booting || p120Demo.running { quiet() } else { back() } }
                    .keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
    }

    func refresh() { session.refresh(); tick += 1 }
    func quiet() { booting = false; P120Demo.shared.stop() }
    func back() {
        if open == .library { open = .theme; return }
        if open != nil { open = nil; return }
        let from = session.page
        session.page = .overview
        DispatchQueue.main.async { rowFocus = from }
    }
    /// Another page of Settings, about the theme shown here. It asks first what becomes of the draft.
    func go(_ tab: SettingsTab) {
        SettingsThemeScope.shared.themeID = session.id
        settings.lastSettingsTab = tab.rawValue
    }

    // MARK: - Theme and preview

    private func previewSize(_ height: CGFloat) -> CGSize {
        let s = NSScreen.main?.frame.size ?? NSSize(width: 1470, height: 956)
        let k = min((settings.settingsSidebarCollapsed ? 590 : 440) / s.width, height / s.height)
        return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
    }

    private func preview(_ height: CGFloat, zoom: Bool = true) -> some View {
        let size = previewSize(height)
        return ZStack {
            if let theme {
                Group {
                    if p120Demo.running {
                        // The power button's start of the Pentium 120 (Lastenheft 63, H06).
                        LookBootView(theme: theme, what: .p120Demo, bios: session.all.bios, onSave: { _ in },
                                     onSetup: {}, onEnd: { P120Demo.shared.stop() })
                            .accessibilityLabel(L("Hardware preview"))
                    } else if booting {
                        LookBootView(theme: theme, what: .phases(bootMode), bios: session.all.bios, onSave: { _ in },
                                     onSetup: { booting = false; open = .setup }, onEnd: { booting = false })
                            .accessibilityLabel(L("Start preview"))
                    } else {
                        LookPreview(scene: scene(theme), size: size).equatable()
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .overlay(alignment: .bottomTrailing) { if zoom { zoomButton.offset(x: 34) } }
            }
        }
        .frame(maxWidth: .infinity).frame(height: size.height)
    }

    /// Beside the picture: on it, it would cover the taskbar's clock or the menu bar.
    private var zoomButton: some View {
        Button { booting = false; open = .zoom } label: {   // a hardware preview goes on in the larger one (H06)
            Image(systemName: "plus.magnifyingglass")
                .font(.system(size: 14))
                .foregroundColor(.rmTextSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Larger preview"))
        .accessibilityLabel(L("Larger preview"))
    }

    private func scene(_ theme: ThemeBundle) -> LookScene {
        LookScene(theme: theme, look: session.draft, pins: session.all.pins,
                  clock: session.all.clock && session[\.themeIncludeWidgets], variants: session.variants, menu: session.page == .windows && session.draft.style != nil,
                  macDock: DockController.usesMacDock(wanted: session[\.dockUseMacDock], dockOnly: session[\.dockOnly], config: theme.config))
    }

    private var themeGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Button(L("Add custom\u{2026}")) { importTheme() }.buttonStyle(RMDefaultButtonStyle())
                Button(L("Theme library\u{2026}")) { open = .library }.buttonStyle(RMDefaultButtonStyle())
            }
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
    }

    // MARK: - Overview

    private var status: (text: String, on: Bool) {
        _ = tick   // "is it on?" is asked of the theme manager, which publishes nothing
        if session.isActiveTheme { return (L(session.on ? "Active theme" : "Goes off with Apply"), session.on) }
        return (L(session.on ? "Preview" : "Off"), false)
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(themeName).font(.system(size: 14, weight: .semibold)).foregroundColor(.rmTextPrimary).lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 5) {
                            Circle().fill(status.on ? Color.rmAccent : Color.rmTextTertiary).frame(width: 7, height: 7).accessibilityHidden(true)
                            Text(status.text).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if !session.on { Button(L("Turn on")) { session.on = true }.buttonStyle(RMDefaultButtonStyle()) }
                    Button { open = .theme } label: {
                        HStack(spacing: 5) {
                            Text(L("Change theme"))
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                }
                .frame(minHeight: 34)
                preview(206)
                if session[\.dockOnly] {
                    Text(L("\u{201C}Dock only\u{201D} is on: the theme changes nothing on the desktop itself, so the desktop is not offered here."))
                        .font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize(horizontal: false, vertical: true)
                }
                RMCard(bodyPadding: 0) {
                    VStack(spacing: 0) {
                        let parts = LookSession.Page.allCases.filter { $0 != .overview && !($0 == .desktop && session[\.dockOnly]) }
                        ForEach(parts, id: \.self) { p in
                            RMLinkRow(icon: icon(p), label: title(p), hint: summary(p), isLast: p == parts.last) { quiet(); session.page = p }
                                .accessibilityFocused($rowFocus, equals: p)
                        }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
    }

    /// One part of the theme: the small desktop stays in sight, the options run under it.
    private var part: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                bar(title(session.page), note: themeName)
                preview(150)
            }
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 12)
            Rectangle().fill(Color.rmDivider).frame(height: 1)
            ScrollView {
                VStack(spacing: RMSpacing.section) {
                    switch session.page {
                    case .desktop: desktopPage
                    case .dock: dockPage
                    case .windows: windowsPage
                    case .startup: startupPage
                    case .extras: extrasPage
                    case .overview: EmptyView()
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 16)
            }
            .id(session.page)   // each starts at its top
        }
    }

    @ViewBuilder private func open(_ what: Chooser) -> some View {
        switch what {
        case .theme: EmptyView()
        case .library: chooser(L("Theme library")) { LookLibrary(session: session, importTheme: importTheme) }
        case .zoom:
            VStack(alignment: .leading, spacing: 10) {
                bar(themeName)
                preview(440, zoom: false)
            }
            .padding(.horizontal, 24).padding(.top, 8)
        case .setup: if let theme { setup(theme).padding(.horizontal, 24).padding(.top, 8) }
        case .hardware: chooser(L("PC hardware")) { hardwarePage }
        case .game(let id): if let t = InternetArchive.title(id: id) { chooser(t.name) { gameSetup(t) } }
        }
    }

    private func bar(_ title: String, note: String? = nil) -> some View {
        HStack(spacing: 10) {
            if theme != nil {
                Button { back() } label: {
                    Label(L("Back"), systemImage: "chevron.left").font(.system(size: 12.5)).foregroundColor(.rmAccentText)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let note { Text(note).font(.rmSecondary).foregroundColor(.rmTextSecondary).lineLimit(1) }
        }
        .frame(height: 24)
    }

    private func chooser<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            bar(title).padding(.horizontal, 24).padding(.top, 8)
            ScrollView { content().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 16) }
        }
    }

    private func importTheme() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        // A .retromactheme is a package, which the panel shows as a file: with only folders
        // allowed it could not be chosen at all, and the button seemed to do nothing.
        panel.allowedContentTypes = [UTType(exportedAs: "de.klotzbrocken.retromac.theme"), .zip]
        panel.message = L("Select a .retromactheme theme or a .zip containing one")
        panel.prompt = L("Import")
        panel.level = .floating
        guard panel.runModal() == .OK, let url = panel.url else { return }
        AppDelegate.shared?.importThemeFile(url)   // shows it here; Apply turns it on
    }

    // MARK: - Footer

    private var footer: some View {
        _ = tick
        let conflicts = (LookTheme.fields.map(\.id) + LookGlobal.fields.map(\.id)).filter { session.conflict($0) }
        let n = session.pending
        return VStack(spacing: 0) {
            Rectangle().fill(Color.rmBorder).frame(height: 1)
            HStack(spacing: RMSpacing.md) {
                if !conflicts.isEmpty {
                    Text(L("Some values changed elsewhere. The new ones are shown."))
                        .font(.rmSecondary).foregroundColor(.rmTextSecondary).lineLimit(2)
                    Button(L("Keep them")) { conflicts.forEach { session.settle($0) } }.buttonStyle(RMDefaultButtonStyle())
                } else if let error = session.sourceError {
                    Text(error).font(.rmSecondary).foregroundColor(.rmTextPrimary).lineLimit(2)
                } else {
                    Text(n == 0 ? L(session.hasOpenDrafts ? "Changes to another theme are open" : "No pending changes")
                                : n == 1 ? L("1 pending change") : String(format: L("%d pending changes"), n))
                        .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                }
                Spacer(minLength: 0)
                Button(L("Discard")) { quiet(); session.discard() }
                    .buttonStyle(RMDefaultButtonStyle()).disabled(!session.hasOpenDrafts).opacity(session.hasOpenDrafts ? 1 : 0.5)
                let ready = n > 0 && conflicts.isEmpty
                Button(L("Apply")) {
                    quiet()
                    MenuKeyboard.announce(session.apply() ? L("Applied") : session.sourceError ?? L("Some values changed elsewhere. The new ones are shown."))
                }
                .buttonStyle(RMPrimaryButtonStyle()).disabled(!ready).opacity(ready ? 1 : 0.5)
            }
            .padding(.horizontal, 24).frame(height: 59)
            .background(Color.rmSurface)
        }
    }
}

/// Your own themes as files. These are actions and happen at once; only what is applied is saved.
private struct LookLibrary: View {
    @ObservedObject var session: LookSession
    let importTheme: () -> Void
    @State private var newName = ""
    @State private var tick = false   // the theme manager publishes nothing

    var body: some View {
        _ = tick
        let manager = ThemeManager.shared, own = manager.availableThemes.filter { !$0.isBuiltIn }
        let active = manager.activeTheme.map { ThemeManager.displayName(for: $0.name, marker: false) }
        return VStack(spacing: RMSpacing.section) {
            RMCard(title: "Your own themes",
                   headerAction: AnyView(Button("Add custom\u{2026}", action: importTheme).buttonStyle(RMDefaultButtonStyle())),
                   bodyPadding: 0) {
                VStack(spacing: 0) {
                    if own.isEmpty {
                        RMRow(label: "None yet", hint: "Import a .retromactheme or a .zip with one, or save the theme that is on as a new one.") { EmptyView() }
                    }
                    ForEach(own, id: \.stableID) { t in
                        RMRow(label: ThemeManager.displayName(for: t.name)) {
                            Button("Delete\u{2026}") { delete(t) }.buttonStyle(RMGhostButtonStyle())
                        }
                    }
                    RMRow(label: "Themes folder", isLast: true) {
                        Button("Open in Finder") { NSWorkspace.shared.open(manager.userThemesDirectory) }.buttonStyle(RMDefaultButtonStyle())
                    }
                }
            }
            if let active {
                RMCard(title: "Save", subtitle: session.hasChanges ? "Apply or discard your changes first: only what is applied is saved." : nil, bodyPadding: 0) {
                    VStack(spacing: 0) {
                        if manager.canSaveExistingTheme {
                            RMRow(label: String(format: L("Save changes to \u{201C}%@\u{201D}"), active)) {
                                Button("Save") { run { try manager.saveExistingTheme() } }.buttonStyle(RMDefaultButtonStyle())
                            }
                        }
                        RMRow(label: String(format: L("Save \u{201C}%@\u{201D} as a new theme"), active),
                              hint: "The theme that is on, with your icon changes. The new one is switched to.", isLast: true, stacked: true) {
                            HStack(spacing: 6) {
                                TextField("New theme name", text: $newName).textFieldStyle(.roundedBorder)
                                Button("Save") { run { try manager.saveAsNewTheme(name: newName); newName = "" } }
                                    .buttonStyle(RMDefaultButtonStyle()).disabled(newName.isEmpty)
                            }
                        }
                    }
                    .disabled(session.hasChanges)
                }
            }
        }
    }

    private func run(_ save: () throws -> Void) {
        do { try save(); session.discard() } catch { NSAlert(error: error).runModal() }
        tick.toggle()
    }

    private func delete(_ theme: ThemeBundle) {
        let alert = NSAlert()
        alert.messageText = String(format: L("Delete \u{201C}%@\u{201D}?"), theme.name)
        alert.informativeText = L("The theme goes to the Trash, so you can still put it back from there.")
        alert.addButton(withTitle: L("Move to Trash"))
        alert.addButton(withTitle: L("Cancel"))
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try ThemeManager.shared.deleteTheme(stableID: theme.stableID)
            session.forget(theme.stableID)
        } catch {
            let fail = NSAlert()
            fail.messageText = String(format: L("%@ could not be deleted"), theme.name)
            fail.informativeText = error.localizedDescription
            fail.runModal()
        }
        tick.toggle()
    }
}

/// A picture with its name and, when chosen, a tick.
struct LookTile<Picture: View>: View {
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
struct LookPicture: View {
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
