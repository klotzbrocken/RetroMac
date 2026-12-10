import SwiftUI
import Carbon.HIToolbox
import ScreenCaptureKit
import Sparkle
import AVFoundation
import UniformTypeIdentifiers

// MARK: - App Info (used by per-app rules + old apps tab)

struct AppInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: NSImage?
    let path: String

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: AppInfo, rhs: AppInfo) -> Bool { lhs.id == rhs.id }
}

// MARK: - Settings Tab

enum SettingsTab: String, CaseIterable {
    case shader = "shader"
    case dock = "dock"
    case look = "look"
    case desktop = "desktop"
    case retroMode = "retroMode"
    case sounds = "sounds"
    case camera = "camera"
    case games = "games"
    case crashes = "crashes"
    case shortcuts = "shortcuts"
    case general = "general"
    case health = "health"
    case about = "about"

    /// The shader tab used to be called Advanced, and its raw value is persisted as the last
    /// open tab. Map the old value rather than dumping anyone back on Themes.
    static func resolve(_ raw: String) -> SettingsTab? {
        raw == "advanced" ? .shader : SettingsTab(rawValue: raw)
    }

    var label: String { L(englishLabel) }

    private var englishLabel: String {
        switch self {
        case .dock: return "Themes"
        case .look: return "Make the look complete"
        case .desktop: return "Desktop"
        case .retroMode: return "Favourite"
        case .sounds: return "Sounds"
        case .camera: return LicenseManager.shared.label("Camera & Streaming")
        case .games: return "Games"
        case .crashes: return LicenseManager.shared.label("Crashes")
        case .shader: return "Shader"
        case .shortcuts: return "Shortcuts"
        case .general: return "General"
        case .health: return "Health Check"
        case .about: return "About"
        }
    }

    var icon: String {
        switch self {
        case .dock: return "paintpalette"
        case .look: return "sparkles"
        case .desktop: return "menubar.dock.rectangle"
        case .retroMode: return "wand.and.stars"
        case .sounds: return "speaker.wave.2"
        case .camera: return "camera.fill"
        case .games: return "gamecontroller"
        case .crashes: return "exclamationmark.triangle"
        case .shader: return "tv"
        case .shortcuts: return "keyboard"
        case .general: return "gearshape"
        case .health: return "stethoscope"
        case .about: return "info.circle"
        }
    }

    /// Section grouping: nil = Main, "Surfaces", "System"
    var section: String? {
        switch self {
        // The shader leads: it is the product, and it had no home of its own until now.
        case .shader, .dock, .look, .desktop, .sounds, .retroMode: return nil
        case .camera, .games, .crashes: return "Surfaces"
        case .shortcuts, .general, .health, .about: return "System"
        }
    }

    /// Title bar subtitle
    var subtitle: String? { englishSubtitle.map(L) }

    private var englishSubtitle: String? {
        switch self {
        case .dock: return "Pick a theme and configure the retro dock."
        case .desktop: return "Wallpaper, desktop icons and widgets for the active theme."
        case .shader: return "Everything about the effect itself: preset, look, where it draws and when it runs."
        case .shortcuts: return "Global hotkeys."
        case .general: return "Setup, startup and the permissions RetroMac needs."
        case .crashes: return "Simulated failures in period. Nothing ever really crashes."
        case .retroMode: return "One click to a favourite look, and back."
        case .sounds: return "Keys, a spinning drive and a fan, for a Mac that makes no sound."
        case .camera: return "A shader on your webcam, and television bookmarks."
        case .games: return "CRT for the games, and where their files live."
        case .health: return "What this Mac can do, and what RetroMac is doing right now."
        case .about, .look: return nil
        }
    }

    /// The name that fits the sidebar's 200 pt; tooltips, VoiceOver and the page's title say it in full.
    var sidebarLabel: String { self == .look ? L("Complete the look") : label }
}

// MARK: - Main Settings View

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var selectedTab: SettingsTab
    let updater: SPUUpdater

    init(updater: SPUUpdater) {
        self.updater = updater
        let saved = AppSettings.shared.lastSettingsTab
        _selectedTab = State(initialValue: SettingsTab.resolve(saved) ?? .dock)
    }

    var body: some View {
        HStack(spacing: 0) {
            // Sidebar
            SettingsSidebar(selectedTab: page)
                .frame(width: settings.settingsSidebarCollapsed ? 56 : 200)
                .accessibilitySortPriority(2)

            // Vertical divider
            VStack(spacing: 0) {
                // Folded, the sidebar is narrower than the window buttons: the page's title bar
                // runs on over it, so they lie on one surface.
                if settings.settingsSidebarCollapsed { DetailTitleBar.strip }
                Rectangle().fill(Color.rmBorder)
            }
            .frame(width: 1)

            // Detail pane
            SettingsDetailPane(selectedTab: page, updater: updater)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilitySortPriority(1)
        }
        // VoiceOver: the sidebar, then the page from its title down. Left to SwiftUI, a page's
        // section switch came out between the sidebar's pop-up and its status line.
        .accessibilityElement(children: .contain)
        .frame(width: 700, height: 640)
        .background(ZStack { Color.rmBg; RMScanline() })
        .onChange(of: selectedTab) { newTab in
            settings.lastSettingsTab = newTab.rawValue
        }
        // The window outlives a close, so a tab asked for from outside (the companion's
        // Options…) must switch the open view too.
        .onChange(of: settings.lastSettingsTab) { saved in
            guard let tab = SettingsTab.resolve(saved), tab != selectedTab else { return }
            guard selectedTab == .look else { selectedTab = tab; return }
            DispatchQueue.main.async {   // the question is a modal window: not from within an update
                page.wrappedValue = tab
                settings.lastSettingsTab = selectedTab.rawValue
            }
        }
    }

    /// The open page. "Make the look complete" asks first what becomes of changes not applied.
    private var page: Binding<SettingsTab> {
        Binding(get: { selectedTab }, set: { tab in
            if tab != .look, selectedTab == .look, !LookSession.shared.mayLeave() { return }
            selectedTab = tab
        })
    }
}

// MARK: - Sidebar

struct SettingsSidebar: View {
    @Binding var selectedTab: SettingsTab
    @ObservedObject private var settings = AppSettings.shared

    // Group tabs by section in order
    private var mainTabs: [SettingsTab] { [.dock, .look, .shader, .desktop, .sounds, .retroMode] }
    private var surfacesTabs: [SettingsTab] { [.camera, .games, .crashes] }
    private var systemTabs: [SettingsTab] { [.general, .shortcuts, .health, .about] }

    private var collapsed: Bool { settings.settingsSidebarCollapsed }

    /// The same button on every page: names and symbols, or symbols alone.
    private var collapseButton: some View {
        let name = L(collapsed ? "Expand sidebar" : "Collapse sidebar")
        return Button { settings.settingsSidebarCollapsed.toggle() } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14))
                .foregroundColor(.rmTextSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Brand mark area (44 px title bar)
            if collapsed {
                DetailTitleBar.strip
                collapseButton.frame(height: 40)
            } else {
            HStack(spacing: 8) {
                // App icon
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 5)).accessibilityHidden(true)
                }
                Text("RetroMac")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.rmTextPrimary)
                Spacer()
                collapseButton
            }
            .frame(height: 44)
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.top, 24) // higher than before but clear of the traffic-light buttons
            }

            // Nav items
            ScrollView {
                VStack(spacing: 2) {
                    // Main group (no header)
                    ForEach(mainTabs, id: \.self) { tab in
                        SidebarNavItem(tab: tab, isSelected: selectedTab == tab, collapsed: collapsed) {
                            selectedTab = tab
                        }
                    }

                    // Surfaces
                    SidebarSectionHeader(title: "Surfaces", collapsed: collapsed)
                    ForEach(surfacesTabs, id: \.self) { tab in
                        SidebarNavItem(tab: tab, isSelected: selectedTab == tab, collapsed: collapsed) {
                            selectedTab = tab
                        }
                    }

                    // System
                    SidebarSectionHeader(title: "System", collapsed: collapsed)
                    ForEach(systemTabs, id: \.self) { tab in
                        SidebarNavItem(tab: tab, isSelected: selectedTab == tab, collapsed: collapsed) {
                            selectedTab = tab
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
            }
            // VoiceOver: one pop-up for the whole list, scroll area and all, which says where
            // you are. As radio buttons VoiceOver entered on the first one ("Themes") whichever
            // tab was open; the blind tester who asked chose this over the faster radios.
            .accessibilityRepresentation {
                Picker("Section", selection: $selectedTab) {
                    ForEach(mainTabs + surfacesTabs + systemTabs, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
            }

            Spacer()

            // Status footer
            SidebarStatusFooter(collapsed: collapsed)
        }
        .background(Color.rmSidebarBg)
    }
}

// MARK: - Sidebar Components

struct SidebarSectionHeader: View {
    var title: String
    var collapsed = false

    var body: some View {
        if collapsed { Color.clear.frame(height: 14) } else { header }
    }

    private var header: some View {
        HStack {
            Text(L(title).uppercased())
                .font(.rmSidebarHeader)
                .tracking(0.6)
                .foregroundColor(.rmTextTertiary)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}

struct SidebarNavItem: View {
    var tab: SettingsTab
    var isSelected: Bool
    var collapsed = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                // Active accent bar
                if isSelected {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.rmAccent)
                        .frame(width: 2, height: 16)
                        .padding(.trailing, 8)
                } else {
                    Color.clear
                        .frame(width: 2)
                        .padding(.trailing, 8)
                }

                Image(systemName: tab.icon)
                    .font(.system(size: 14, weight: .regular))
                    .frame(width: 14, height: 14)
                    .foregroundColor(isSelected ? .rmTextPrimary : .rmTextSecondary)

                if !collapsed {
                    Text(tab.sidebarLabel)
                        .font(.rmSidebarItem)
                        .fontWeight(isSelected ? .medium : .regular)
                        .foregroundColor(isSelected ? .rmTextPrimary : .rmTextSecondary)
                        .padding(.leading, 10)
                }

                Spacer(minLength: 0)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .padding(.horizontal, 2)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: RMRadius.button)
                            .fill(Color.rmSurface)
                            .rmSidebarActiveShadow()
                    }
                }
            )
        }
        .buttonStyle(.plain)
        .help(collapsed ? tab.label : "")
        // VoiceOver: the tab's name, and which one is open. The icon and bar said nothing.
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SidebarStatusFooter: View {
    var collapsed = false
    @ObservedObject private var settings = AppSettings.shared

    private var overlayIsOn: Bool {
        (NSApp.delegate as? AppDelegate)?.isActive ?? false
    }

    private var statusText: String {
        L(overlayIsOn ? "Overlay on" : "Overlay off")
            + (overlayIsOn ? ", " + (settings.targetFPSUserSet ? "\(settings.targetFPS) fps" : L("auto fps")) : "")
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.rmDivider)
                .frame(height: 1)

            HStack(spacing: 10) {
                // Status dot
                ZStack {
                    if overlayIsOn {
                        Circle()
                            .fill(Color.rmAccentSoft)
                            .frame(width: 14, height: 14)
                    }
                    Circle()
                        .fill(overlayIsOn ? Color.rmAccent : Color.rmTextTertiary)
                        .frame(width: 8, height: 8)
                }

                if !collapsed {
                HStack(spacing: 4) {
                    Text("Overlay")
                        .font(.rmSecondary)
                        .foregroundColor(.rmTextSecondary)
                    Text(L(overlayIsOn ? "on" : "off"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(overlayIsOn ? .rmTextPrimary : .rmTextTertiary)
                }

                Spacer()

                if overlayIsOn {
                    // "Auto" rather than a stored number the effect may not be using.
                    Text(settings.targetFPSUserSet ? "\(settings.targetFPS) fps" : L("auto fps"))
                        .font(.rmMono(size: 10.5))
                        .foregroundColor(.rmTextTertiary)
                }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .help(collapsed ? statusText : "")
            // One line for VoiceOver. Combined, the dot still came out as an unlabelled image,
            // hidden or not.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L(overlayIsOn ? "Overlay on" : "Overlay off"))
            .accessibilityAddTraits(.isStaticText)
        }
    }
}

// MARK: - Detail Pane

struct SettingsDetailPane: View {
    @Binding var selectedTab: SettingsTab
    let updater: SPUUpdater

    var body: some View {
        VStack(spacing: 0) {
            // Title bar
            DetailTitleBar(tab: selectedTab, updater: updater)

            // Content
            Group {
                switch selectedTab {
                case .dock:
                    DockThemesTab()
                case .look:
                    LookTab()
                case .desktop:
                    // Identity tied to the theme: the tab's @State holds that theme's desktop
                    // record, and it must not survive a theme switch and be written back under
                    // the next theme's key.
                    DesktopSettingsTab()
                        .id(ThemeManager.shared.activeTheme?.config.settingsKey ?? "")
                case .retroMode:
                    RetroModeTab()
                case .sounds:
                    SoundsTab()
                case .camera:
                    CameraStreamingTab()
                case .games:
                    GamesSettingsTab()
                case .crashes:
                    CrashesTab()
                case .shader:
                    ShaderTab()
                case .shortcuts:
                    ShortcutsTab()
                case .general:
                    SystemSettingsTab()
                case .health:
                    HealthCheckTab()
                case .about:
                    AboutTab(updater: updater)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct DetailTitleBar: View {
    @ObservedObject private var settings = AppSettings.shared   // the button greys out as the theme comes on
    var tab: SettingsTab
    let updater: SPUUpdater

    /// Its ground and lower edge without the content.
    static var strip: some View {
        VStack(spacing: 0) {
            Color.rmSurface.frame(height: 46)
            Color.rmBorder.frame(height: 1)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(tab.label)
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.1)
                    .foregroundColor(.rmTextPrimary)

                if let subtitle = tab.subtitle {
                    Rectangle()
                        .fill(Color.rmBorder)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 8)

                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(.rmTextSecondary)
                }

                Spacer()

                // Toolbar buttons per tab
                toolbarButtons
            }
            .frame(height: 46)
            .padding(.leading, settings.settingsSidebarCollapsed ? 34 : 20).padding(.trailing, 20)   // clear of the window buttons
            .background(Color.rmSurface)

            Rectangle()
                .fill(Color.rmBorder)
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private var toolbarButtons: some View {
        switch tab {
        case .dock:
            // Theme import lives in-context as "Add custom…" in the Themes section.
            // Switches to the theme picked in the dropdown (which no longer switches by itself)
            // and turns it on; greyed out while that theme is the one running.
            Button("Show theme now") {
                // Storing the pick alone switched nothing; the menu's path starts the dock too.
                (NSApp.delegate as? AppDelegate)?.showTheme(settings.themeChoice.isEmpty ? settings.dockTheme : settings.themeChoice)
                MenuKeyboard.announce("Theme on")
            }
            .buttonStyle(RMPrimaryButtonStyle())
            .disabled(settings.dockEnabled && settings.themeChoice == settings.dockTheme)
        default:
            EmptyView()
        }
    }
}

// MARK: - Updates Tab

// MARK: - Camera Tab (kept from old cameraTab)

struct CameraTab: View {
    @ObservedObject var settings = AppSettings.shared
    /// The Virtual Camera is a paid feature (enforced in AppDelegate.toggleVirtualCamera).
    /// This tab used not to know that, which is why it was the one place without a padlock.
    @ObservedObject var license = LicenseManager.shared
    @State private var cameras: [(id: String, name: String)] = []
    @State private var newSceneName = ""

    var body: some View {
        let vcam = VirtualCameraManager.shared
        return ScrollView {
            VStack(alignment: .leading, spacing: RMSpacing.section) {
                scenesCard

                RMCard(title: license.label("Virtual Camera"),
                       subtitle: license.isLicensed
                            ? nil
                            : "Pro — run a shader on your webcam feed for calls and streams.",
                       bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Status") {
                            HStack(spacing: 6) {
                                Circle().fill(vcam.isRunning ? Color.rmAccent : Color.rmTextTertiary)
                                    .frame(width: 8, height: 8)
                                Text(L(vcam.isRunning ? "Active" : "Inactive"))
                                    .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                            }
                        }
                        RMRow(label: "Source",
                              hint: "Pick the webcam to apply the shader to. iPhone (Continuity Camera) appears here when connected.") {
                            Picker("", selection: Binding(get: { settings.cameraSourceID }, set: { vcam.changeSource($0) })) {
                                Text("Automatic").tag("")
                                ForEach(cameras, id: \.id) { Text($0.name).tag($0.id) }
                            }
                            .labelsHidden().pickerStyle(.menu).frame(width: 180)
                        }
                        RMRow(label: "Shader") {
                            // Lite presets are excluded: they tint the DISPLAY via the system
                            // color filter and never affect the camera stream (B&W Lite would
                            // silently do nothing here — use B&W Noir / B&W Film instead).
                            Picker("", selection: Binding(get: { vcam.selectedShader }, set: { vcam.changeShader($0) })) {
                                ForEach(PresetRegistry.categorizedPresets.filter { $0.0 != .lite }, id: \.0) { _, presets in
                                    ForEach(presets, id: \.id) { Text($0.displayName).tag($0.id) }
                                }
                            }
                            .labelsHidden().frame(width: 180)
                        }
                        RMRow(label: "Intensity", isLast: true) {
                            Slider(value: Binding(get: { vcam.shaderIntensity }, set: { vcam.updateIntensity($0) }), in: 0...1)
                                .frame(width: 180)
                        }
                    }
                }

                RMCard(title: "Lower third",
                       subtitle: "Available with Late Night CRT and Newsroom 1987 shaders.",
                       bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Show lower third") { sw($settings.lowerThirdEnabled) }
                        RMRow(label: "Name") {
                            TextField("Your Name", text: $settings.lowerThirdName)
                                .textFieldStyle(.roundedBorder).frame(width: 180)
                        }
                        RMRow(label: "Title") {
                            TextField("Host / Reporter / Guest", text: $settings.lowerThirdTitle)
                                .textFieldStyle(.roundedBorder).frame(width: 180)
                        }
                        RMRow(label: "Handle", hint: "Optional social handle shown at the right, e.g. @maik.") {
                            TextField("@handle", text: $settings.lowerThirdHandle)
                                .textFieldStyle(.roundedBorder).frame(width: 180)
                        }
                        RMRow(label: "Accent colour", hint: "Custom bar colour; Reset falls back to the style default.") {
                            HStack(spacing: 8) {
                                ColorPicker("", selection: Binding(
                                    get: { ltAccentColor },
                                    set: { settings.lowerThirdAccentHex = hexFromColor($0) }
                                )).labelsHidden()
                                Button("Reset") { settings.lowerThirdAccentHex = "" }
                                    .buttonStyle(RMDefaultButtonStyle())
                                    .disabled(settings.lowerThirdAccentHex.isEmpty)
                            }
                        }
                        RMRow(label: "Logo", hint: "Optional image at the right of the lower third.") {
                            HStack(spacing: 8) {
                                Text(ltLogoName).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                                    .lineLimit(1).frame(maxWidth: 90, alignment: .trailing)
                                Button("Choose\u{2026}") { chooseLowerThirdLogo() }
                                    .buttonStyle(RMDefaultButtonStyle())
                                Button("Clear") { settings.lowerThirdLogoPath = "" }
                                    .buttonStyle(RMDefaultButtonStyle())
                                    .disabled(settings.lowerThirdLogoPath.isEmpty)
                            }
                        }
                        RMRow(label: "Style",
                              hint: "Auto-selected by the active shader; manual override applies to others.",
                              isLast: true) {
                            Picker("", selection: $settings.lowerThirdStyle) {
                                Text("Late Night (Gold)").tag("latenight")
                                Text("Newsroom (Red/Blue)").tag("newsroom")
                            }
                            .labelsHidden().pickerStyle(.menu).frame(width: 180)
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { cameras = VirtualCameraManager.availableCameras() }
        // Continuity Camera (iPhone) and USB webcams connect on-demand; refresh the
        // source list live so a device that wakes while Settings is open shows up.
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            cameras = VirtualCameraManager.availableCameras()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            cameras = VirtualCameraManager.availableCameras()
            // If the selected source was just unplugged, fall back to Automatic so the
            // picker and the actual capture source don't diverge (changeSource also
            // restarts capture on the fallback device).
            if !settings.cameraSourceID.isEmpty,
               !cameras.contains(where: { $0.id == settings.cameraSourceID }) {
                vcam.changeSource("")
            }
        }
    }

    private func sw(_ binding: Binding<Bool>) -> some View {
        Toggle("", isOn: binding).toggleStyle(.switch).tint(.rmAccent)
    }

    // MARK: - Lower-third accent / logo helpers

    private var ltAccentColor: Color {
        if let ns = nsColorFromHex(settings.lowerThirdAccentHex) { return Color(nsColor: ns) }
        return settings.lowerThirdStyle == "newsroom"
            ? Color(red: 0.80, green: 0.10, blue: 0.10)
            : Color(red: 0.85, green: 0.65, blue: 0.13)
    }
    private func nsColorFromHex(_ hex: String) -> NSColor? {
        var s = hex.trimmingCharacters(in: .whitespaces); if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                       blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
    private func hexFromColor(_ c: Color) -> String {
        let ns = NSColor(c).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int(round(ns.redComponent * 255)),
                      Int(round(ns.greenComponent * 255)), Int(round(ns.blueComponent * 255)))
    }
    private var ltLogoName: String {
        settings.lowerThirdLogoPath.isEmpty ? L("None") : (settings.lowerThirdLogoPath as NSString).lastPathComponent
    }
    private func chooseLowerThirdLogo() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.canChooseDirectories = false
        if p.runModal() == .OK, let u = p.url { settings.lowerThirdLogoPath = u.path }
    }

    // MARK: - Scenes (Creator wedge)

    private var scenesCard: some View {
        RMCard(title: "Scenes",
               subtitle: "One-click webcam looks — shader, intensity and lower-third in one tap.",
               bodyPadding: RMSpacing.card) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                    ForEach(CameraScene.all) { scene in sceneChip(scene) }
                }
                HStack(spacing: 6) {
                    TextField("Scene name (optional)", text: $newSceneName)
                        .textFieldStyle(.roundedBorder).frame(width: 170)
                    Button("Save current look") {
                        let typed = newSceneName.trimmingCharacters(in: .whitespaces)
                        let name = typed.isEmpty ? String(format: L("My Look %d"), settings.cameraScenes.count + 1) : typed
                        let scene = CameraScene.fromCurrent(name: name)
                        settings.cameraScenes.append(scene)
                        settings.activeCameraSceneID = scene.id
                        newSceneName = ""
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                }
                Toggle("Floating switcher while the camera is on", isOn: $settings.quickSwitchEnabled)
                    .toggleStyle(.switch).tint(.rmAccent)
                    .font(.rmSecondary).foregroundColor(.rmTextSecondary)
            }
        }
    }

    private func sceneChip(_ scene: CameraScene) -> some View {
        let active = settings.activeCameraSceneID == scene.id
        let custom = scene.id.hasPrefix("user.")
        return Button { scene.apply() } label: {
            HStack(spacing: 6) {
                Image(systemName: active ? "checkmark.circle.fill" : "camera.filters")
                    .font(.system(size: 12))
                    .foregroundColor(active ? .rmAccent : .rmTextSecondary).accessibilityHidden(true)
                Text(scene.name).font(.rmBody).foregroundColor(.rmTextPrimary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(active ? Color.rmAccent.opacity(0.15) : Color.rmTextPrimary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(active ? Color.rmAccent.opacity(0.5) : Color.clear))
        }
        .buttonStyle(.plain)
        .help(scene.name)
        .contextMenu {
            if custom {
                Button("Delete", role: .destructive) {
                    settings.cameraScenes.removeAll { $0.id == scene.id }
                    if settings.activeCameraSceneID == scene.id { settings.activeCameraSceneID = "" }
                }
            }
        }
    }
}

// MARK: - Per-App Rules Tab (migrated from old Apps tab)

struct PerAppRulesTab: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var installedApps: [AppInfo] = []
    @State private var searchText: String = ""
    @State private var showAppPicker = false

    var body: some View {
        VStack(spacing: RMSpacing.section) {
                // Rules list
                RMCard(
                    title: "Per-app rules",
                    subtitle: "Auto-switch to a specific preset when an app comes to front.",
                    headerAction: AnyView(
                        Button("Add app\u{2026}") {
                            showAppPicker = true
                        }
                        .buttonStyle(RMPrimaryButtonStyle())
                    ),
                    bodyPadding: 0
                ) {
                    let rules = settings.perAppRules.sorted(by: { $0.key < $1.key })
                    if rules.isEmpty {
                        Text("No per-app rules configured.")
                            .font(.rmSecondary)
                            .foregroundColor(.rmTextSecondary)
                            .padding(RMSpacing.card)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(rules.enumerated()), id: \.element.key) { index, item in
                                PerAppRuleRow(
                                    bundleID: item.key,
                                    rule: item.value,
                                    installedApps: installedApps,
                                    isLast: index == rules.count - 1
                                )
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Add section (app picker)
                if showAppPicker {
                    RMCard(title: "Add Application", bodyPadding: RMSpacing.card) {
                        VStack(spacing: 8) {
                            HStack {
                                Button("Browse\u{2026}") { browseForApp() }
                                    .buttonStyle(RMDefaultButtonStyle())
                                Spacer()
                                Button("Done") {
                                    showAppPicker = false
                                    searchText = ""
                                }
                                .buttonStyle(RMDefaultButtonStyle())
                            }

                            TextField("Search apps\u{2026}", text: $searchText)
                                .textFieldStyle(.roundedBorder)

                            let filtered = filteredInstalledApps
                            if filtered.isEmpty {
                                Text("No apps found.")
                                    .font(.rmCaption)
                                    .foregroundColor(.rmTextSecondary)
                                    .padding(.vertical, 4)
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 2) {
                                        ForEach(filtered) { app in
                                            Button { addApp(app) } label: {
                                                HStack(spacing: 8) {
                                                    if let icon = app.icon {
                                                        Image(nsImage: icon)
                                                            .resizable()
                                                            .frame(width: 20, height: 20)
                                                    }
                                                    Text(app.name)
                                                        .font(.rmBody)
                                                        .foregroundColor(.rmTextPrimary)
                                                    Spacer()
                                                    if settings.perAppRules.keys.contains(app.id) {
                                                        Image(systemName: "checkmark")
                                                            .foregroundColor(.rmAccent)
                                                            .font(.caption).accessibilityHidden(true)
                                                    }
                                                }
                                                .contentShape(Rectangle())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                            }
                                            .buttonStyle(.plain)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(Color.rmTextPrimary.opacity(0.05))
                                            )
                                        }
                                    }
                                }
                                .frame(height: min(CGFloat(filtered.count) * 30, 200))
                            }
                        }
                    }
                }
        }
        .onAppear { refreshInstalledApps() }
    }

    // MARK: - Helpers

    private var filteredInstalledApps: [AppInfo] {
        let available = installedApps.filter { !settings.perAppRules.keys.contains($0.id) }
        if searchText.isEmpty { return available }
        let query = searchText.lowercased()
        return available.filter { $0.name.lowercased().contains(query) }
    }

    private func addApp(_ app: AppInfo) {
        settings.perAppRules[app.id] = AppSettings.PerAppRule(presetID: settings.defaultPreset, reason: nil)
        // Keep old format in sync for backward compat
        settings.perAppPresets[app.id] = settings.defaultPreset
    }

    private func browseForApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = L("Select an application")
        panel.prompt = L("Add")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }

        let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? url.deletingPathExtension().lastPathComponent

        settings.perAppRules[bundleID] = AppSettings.PerAppRule(presetID: settings.defaultPreset, reason: nil)
        settings.perAppPresets[bundleID] = settings.defaultPreset

        if !installedApps.contains(where: { $0.id == bundleID }) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 32, height: 32)
            installedApps.append(AppInfo(id: bundleID, name: name, icon: icon, path: url.path))
            installedApps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    private func refreshInstalledApps() {
        var apps: [AppInfo] = []
        var seen = Set<String>()
        let ownBundle = Bundle.main.bundleIdentifier ?? ""
        let searchPaths = [
            "/Applications",
            "/Applications/Utilities",
            "/System/Applications",
            NSHomeDirectory() + "/Applications",
        ]

        for searchPath in searchPaths {
            let url = URL(fileURLWithPath: searchPath)
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil
            ) else { continue }

            for appURL in contents where appURL.pathExtension == "app" {
                guard let bundle = Bundle(url: appURL),
                      let bundleID = bundle.bundleIdentifier,
                      !bundleID.isEmpty,
                      bundleID != ownBundle,
                      !seen.contains(bundleID) else { continue }
                seen.insert(bundleID)

                let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? appURL.deletingPathExtension().lastPathComponent

                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 32, height: 32)
                apps.append(AppInfo(id: bundleID, name: name, icon: icon, path: appURL.path))
            }
        }

        installedApps = apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// MARK: - Per-App Rule Row

struct PerAppRuleRow: View {
    let bundleID: String
    let rule: AppSettings.PerAppRule
    let installedApps: [AppInfo]
    var isLast: Bool = false

    @ObservedObject private var settings = AppSettings.shared

    private var appName: String {
        if let app = installedApps.first(where: { $0.id == bundleID }) {
            return app.name
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url.deletingPathExtension().lastPathComponent
        }
        return bundleID.components(separatedBy: ".").last ?? bundleID
    }

    private var appIcon: NSImage? {
        if let app = installedApps.first(where: { $0.id == bundleID }), let icon = app.icon {
            return icon
        }
        if let path = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path {
            return NSWorkspace.shared.icon(forFile: path)
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: RMSpacing.lg) {
                // App icon
                if let icon = appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.rmSurface2)
                        .frame(width: 28, height: 28)
                        .overlay(
                            Image(systemName: "app")
                                .font(.system(size: 13))
                                .foregroundColor(.rmTextTertiary).accessibilityHidden(true)
                        )
                }

                // Name + reason
                VStack(alignment: .leading, spacing: 2) {
                    Text(appName)
                        .font(.system(size: 13, weight: .medium))
                        .tracking(-0.05)
                        .foregroundColor(.rmTextPrimary)
                    if let reason = rule.reason, !reason.isEmpty {
                        Text(reason)
                            .font(.system(size: 11.5))
                            .italic()
                            .foregroundColor(.rmTextTertiary)
                    }
                }

                Spacer()

                // USES label + preset picker. This used to be a read-only chip, which pinned
                // every rule to whatever the default preset happened to be when it was added.
                HStack(spacing: 6) {
                    Text("USES")
                        .font(.rmMono(size: 10.5, weight: .semibold))
                        .tracking(0.5)
                        .foregroundColor(.rmTextTertiary)

                    Picker("Uses preset", selection: Binding(
                        get: { rule.presetID },
                        set: { newID in
                            settings.perAppRules[bundleID] = .init(presetID: newID, reason: rule.reason)
                            settings.perAppPresets[bundleID] = newID   // keep the legacy model in sync
                        })) {
                        Text("None \u{2014} overlay off").tag("")
                        ForEach(PresetRegistry.availablePresets, id: \.id) { preset in
                            Text(preset.displayName).tag(preset.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                // Delete button
                Button {
                    settings.perAppRules.removeValue(forKey: bundleID)
                    settings.perAppPresets.removeValue(forKey: bundleID)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12))
                        .foregroundColor(.rmTextTertiary).accessibilityLabel("More")
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, RMSpacing.card)

            if !isLast {
                Rectangle()
                    .fill(Color.rmDivider)
                    .frame(height: 1)
                    .padding(.horizontal, RMSpacing.card)
            }
        }
    }
}

// MARK: - Window Controller

final class SettingsWindowController {
    private var window: NSWindow?
    private var windowDelegate: SettingsWindowDelegate?
    var updater: SPUUpdater?

    func show() {
        if let window = window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Pin the SwiftUI environment to light too (not just the NSWindow appearance below):
        // otherwise in Dark Mode SwiftUI still resolves text as white while the aqua field
        // backgrounds are light — e.g. a pasted license key was white-on-white in Activate.
        let hostingView = NSHostingView(rootView: SettingsView(updater: updater!).preferredColorScheme(.light))
        // The window is full-size-content: the sidebar's brand mark leaves room for the
        // traffic lights itself, so nothing here is safe area. Left to the hosting view, this
        // macOS lays the fixed 700 × 640 pt view out inside the window's content layout rect
        // (the title bar and the rounded sides taken off), centred and cut 9 pt at each side:
        // the sidebar 191 pt wide, the header's buttons at the very edge, 32 pt of window
        // below the view.
        hostingView.safeAreaRegions = []
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "RetroMac Settings"
        // The settings UI uses a fixed light palette (rm* colors). Pin the window to the light
        // appearance so native controls (segmented switchers, pickers, text fields) match —
        // otherwise in Dark Mode e.g. the "Streaming" segment becomes invisible.
        window.appearance = NSAppearance(named: .aqua)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = hostingView
        window.center()
        window.isReleasedWhenClosed = false
        let delegate = SettingsWindowDelegate(controller: self)
        self.windowDelegate = delegate
        window.delegate = delegate
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
        alignWindowButtons()
        // macOS puts them back on its own line whenever it lays out the title bar.
        for button in Self.windowButtons.compactMap(window.standardWindowButton) {
            button.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: button, queue: nil) { [weak self] _ in
                self?.alignWindowButtons()
            }
        }
    }

    private static let windowButtons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    /// The window buttons on the line of the page's title (the middle of DetailTitleBar's 46 points).
    private func alignWindowButtons() {
        guard let window else { return }
        for button in Self.windowButtons.compactMap(window.standardWindowButton) {
            guard let bar = button.superview else { continue }
            let y = bar.convert(NSPoint(x: 0, y: window.frame.height - 23), from: nil).y - button.frame.height / 2
            if abs(button.frame.minY - y) > 0.5 { button.setFrameOrigin(NSPoint(x: button.frame.minX, y: y)) }
        }
    }
}

private final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    weak var controller: SettingsWindowController?

    init(controller: SettingsWindowController) {
        self.controller = controller
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        AppSettings.shared.lastSettingsTab != SettingsTab.look.rawValue || LookSession.shared.mayLeave()
    }

    /// The window stays alive when closed, and so would a preview on the page.
    func windowWillClose(_ notification: Notification) { LookSession.shared.endPreviews() }
}
