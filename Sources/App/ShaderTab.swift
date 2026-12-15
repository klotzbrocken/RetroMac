import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Everything about the shader itself, in one place.
///
/// This was the "Advanced" tab, which is how the app's own centrepiece ended up with no home:
/// four of its six sections were shader topics, while the on/off state, the per-theme choice and
/// the launch behaviour sat in three other places. Hotkeys and system setup moved out to tabs of
/// their own; what stays is the effect, from the preset down to when it runs.
struct ShaderTab: View {
    /// Sent here for a theme: its shader is under On & Off; from Paper's menu, to Paper.
    @ObservedObject private var nav = ShaderNav.shared
    private var section: ShaderSection { nav.section }

    /// Four tabs, each named for what it is about. Preset and Look were one topic in two places,
    /// and so were Where and Per-App: where the effect draws, and for which app it changes.
    enum ShaderSection: String, CaseIterable, Identifiable {
        case effect = "Presets & Effects"
        case placement = "Screen & Apps"
        case performance = "Performance"
        case schedule = "On & Off"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Tabs as wide as their names. A segmented Picker makes every segment as wide as
            // "Presets & Effects", which came to more than the pane and pushed the window wider.
            HStack(spacing: 2) {
                ForEach(ShaderSection.allCases) { s in
                    Button { nav.section = s } label: {
                        Text(L(s.rawValue))
                            .font(.system(size: 12, weight: section == s ? .semibold : .regular))
                            .foregroundColor(section == s ? .white : .rmTextPrimary)
                            .lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(section == s ? Color.rmAccent : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.rmTextPrimary.opacity(0.06)))
            // VoiceOver: a pop-up like the sidebar's, which the blind tester knew from 2.8 and
            // went looking for; as radio buttons he could not find the four parts.
            .accessibilityRepresentation {
                Picker("Shader section", selection: $nav.section) {
                    ForEach(ShaderSection.allCases) { Text(L($0.rawValue)).tag($0) }
                }
                .pickerStyle(.menu)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)

            Rectangle().fill(Color.rmDivider).frame(height: 1)

            ScrollView {
                VStack(spacing: RMSpacing.section) {
                    switch section {
                    case .effect where nav.showsPaper: PaperSection()
                    case .effect:      HStack { EffectKindMenu(); Spacer() }; CustomPresetsSection(); LookSection()
                    case .placement where nav.showsPaper: PaperPlacementSection(); ScopeSection(paper: true)
                    case .placement:   ScopeSection(); PerAppRulesTab()
                    case .performance: PerformanceSection()
                    case .schedule:    WhenSection()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if !nav.requested {
                nav.section = SettingsThemeScope.shared.themeID == nil ? .effect : .schedule
                nav.showsPaper = PaperLook.isPaper(AppDelegate.shared?.launcherCurrentPreset)
            }
            nav.requested = false
        }
    }
}

/// Single "Quality" control (replaces the old four-tile performance card + scattered
/// toggles). The profile already maps to fps / half-resolution internally.
private struct PerformanceSection: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: RMSpacing.section) {
                RMCard(title: "Performance", subtitle: "Higher quality uses more GPU.", bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Quality", hint: "Balances GPU load against visual fidelity.", isLast: false) {
                            Picker("", selection: $settings.performanceProfile) {
                                ForEach(PerformanceProfile.allCases) { Text(L($0.displayName)).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 180)
                            .onChange(of: settings.performanceProfile) { _, _ in
                                // Quality drives the capture RESOLUTION, and nothing else
                                // reconfigured the running stream. Between two profiles that share
                                // a frame rate — high and balanced both sit at 30 — the frame-rate
                                // handler below never fired, so the picker described a resolution
                                // that only took effect at the next manual restart.
                                (NSApp.delegate as? AppDelegate)?.reapplyCaptureSettings()
                            }
                        }
                        RMRow(label: "Frame rate",
                              hint: "How often the effect redraws. Higher is smoother while scrolling or dragging windows, and costs more GPU and battery.",
                              isLast: true) {
                            // "Automatic" is a real state, not the absence of a choice: with the
                            // picker untouched, the desktop scope runs at the display's own
                            // refresh rate. Binding straight to the stored number showed 30 while
                            // 100 was running, which reads as a setting that does nothing.
                            Picker("", selection: Binding<Int>(
                                get: { settings.targetFPSUserSet ? settings.targetFPS : 0 },
                                set: { value in
                                    if value == 0 {
                                        settings.targetFPSUserSet = false
                                    } else {
                                        settings.targetFPS = value
                                        settings.targetFPSUserSet = true
                                    }
                                    (NSApp.delegate as? AppDelegate)?.reapplyCaptureSettings()
                                })) {
                                Text("Automatic \u{2014} follows the display").tag(0)
                                Text("30 fps \u{2014} lower power").tag(30)
                                Text("60 fps \u{2014} smoother").tag(60)
                                // Only where a display can actually show it: a 100 Hz panel would
                                // silently cap 120, which looks like the setting does nothing.
                                if NSScreen.screens.contains(where: { $0.maximumFramesPerSecond >= 120 }) {
                                    Text("120 fps \u{2014} ProMotion").tag(120)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 180)

                        }
                    }
                }
            }
    }
}

/// Where the effect draws: over everything, or only on the wallpaper.
private struct ScopeSection: View {
    /// Paper has no Desktop scope: its surface lies over the screen or behind the windows.
    var paper = false
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var license = LicenseManager.shared

    /// 0 = whole screen, 1 = wallpaper only, 2 = wallpaper, icons and dock.
    private var mode: Binding<Int> {
        Binding<Int>(
            get: {
                guard settings.shaderWallpaperOnly, license.isLicensed else { return 0 }
                return settings.liveWallpaperPlus && !paper ? 2 : 1
            },
            set: { mode in
                if mode > 0 && !license.isLicensed {
                    (NSApp.delegate as? AppDelegate)?.presentUnlockScreen()
                    return
                }
                settings.liveWallpaperPlus = (mode == 2)
                settings.shaderWallpaperOnly = (mode > 0)
                (NSApp.delegate as? AppDelegate)?.restartLiveWallpaperScope()
            })
    }

    var body: some View {
        let lock = license.isLicensed ? "" : " \u{1F512}"
        VStack(spacing: RMSpacing.section) {
                RMCard(title: "Effect scope",
                       subtitle: license.isLicensed
                            ? "Draw the effect over everything, or only on the wallpaper \u{2014} animated, behind your icons and windows."
                            : "Draw the effect over everything, or only on the wallpaper (Pro) \u{2014} animated, behind your icons and windows.",
                       bodyPadding: 0) {
                    // One choice, three answers, each with its own line of explanation. It was a
                    // segmented control whose third segment read "Desktop: wallpaper, icons and
                    // dock", squeezed to 240 points: AppKit does not clip a segmented control to
                    // its frame, so it drew over the hint and off the card. The reach used to be
                    // split across two tabs, too — this picker said "Wallpaper only" while a
                    // separate switch over in Desktop silently widened it to wallpaper, icons and
                    // dock. A label that can mean two different things is worse than no label.
                    VStack(alignment: .leading, spacing: 0) {
                        choice(0, L("Whole screen"),
                               L("Over everything, windows and menu bar included \u{2014} like a monitor."))
                        divider
                        choice(1, L("Wallpaper only") + lock,
                               L("Only the desktop picture, animated, behind your icons and windows."))
                        if !paper {
                            divider
                            choice(2, L("Desktop: wallpaper, icons and dock") + lock,
                                   L("One pass over the picture, RetroMac's desktop icons and the retro dock. While this is on, the retro dock sits behind your application windows."))
                        }
                    }
                    // VoiceOver: three radio buttons, which is what they are.
                    .accessibilityRepresentation {
                        Picker("Effect scope", selection: mode) {
                            Text("Whole screen").tag(0)
                            Text(L("Wallpaper only") + lock).tag(1)
                            if !paper { Text(L("Desktop: wallpaper, icons and dock") + lock).tag(2) }
                        }
                        .pickerStyle(.radioGroup)
                    }
                }

                RMCard(title: "While the shader is on", subtitle: "Only as long as it runs. Off again, the menu bar and the icons are as the theme that is on then wants them.", bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Hide the system menu bar") {
                            Toggle("", isOn: $settings.shaderHidesMenuBar)
                                .toggleStyle(.switch).tint(.rmAccent)
                        }
                        RMRow(label: "Hide the desktop icons", isLast: true) {
                            Toggle("", isOn: $settings.shaderHidesDesktopIcons)
                                .toggleStyle(.switch).tint(.rmAccent)
                        }
                    }
                }
            }
    }

    private var divider: some View {
        Rectangle().fill(Color.rmDivider).frame(height: 1).padding(.horizontal, RMSpacing.card)
    }

    /// One radio line: the button, the name, and the sentence under it. A row of its own
    /// rather than an RMRow, because the control IS the row.
    private func choice(_ value: Int, _ title: String, _ hint: String) -> some View {
        let selected = mode.wrappedValue == value
        return Button { mode.wrappedValue = value } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 14))
                    .foregroundColor(selected ? .rmAccent : .rmTextSecondary)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.rmBody).foregroundColor(.rmTextPrimary)
                    Text(hint).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                        .lineSpacing(1.45)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 11)
            .padding(.horizontal, RMSpacing.card)
        }
        .buttonStyle(.plain)
        // One radio button to VoiceOver, named and selected or not: the drawn circle beside the
        // name was read as an unnamed image.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct LookSection: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: RMSpacing.section) {
                RMCard(title: "Overlay effects",
                       subtitle: "Extra layers drawn on top of the shader.",
                       bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Scanline overlay") {
                            Picker("", selection: $settings.scanlineOverlayName) {
                                Text("None").tag("")
                                Text("Light").tag("scanlines-light")
                                Text("Medium").tag("scanlines-medium")
                                Text("Heavy").tag("scanlines-heavy")
                            }
                            .labelsHidden().frame(width: 180)
                        }
                        RMRow(label: "Scanline intensity") {
                            Slider(value: $settings.scanlineOverlayIntensity, in: 0...1)
                                .frame(width: 180)
                                .disabled(settings.scanlineOverlayName.isEmpty)
                        }
                        RMRow(label: "Glass reflection") {
                            Picker("", selection: $settings.reflectionName) {
                                Text("None").tag("")
                                Text("Subtle").tag("reflection-subtle")
                                Text("Strong").tag("reflection-strong")
                            }
                            .labelsHidden().frame(width: 180)
                        }
                        RMRow(label: "Reflection intensity", isLast: true) {
                            Slider(value: $settings.reflectionIntensity, in: 0...1)
                                .frame(width: 180)
                                .disabled(settings.reflectionName.isEmpty)
                        }
                    }
                }
            }
    }
}

/// Mirrors the shader's on/off state into SwiftUI. The overlay can start asynchronously, so the
/// switch follows `.overlayStateChanged` rather than reading once and going stale.
private final class ShaderRunState: ObservableObject {
    @Published var isOn = AppDelegate.shared?.launcherShaderActive ?? false
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .overlayStateChanged, object: nil, queue: .main) { [weak self] _ in
            self?.isOn = AppDelegate.shared?.launcherShaderActive ?? false
        }
    }
    deinit { if let o = observer { NotificationCenter.default.removeObserver(o) } }
}

/// When the shader runs: right now, at launch, for this theme, and around sleep.
///
/// These four lived in three different places, which is how the app came to remember "off for
/// this theme" and then switch the shader back on at the next launch without anyone noticing.
private struct WhenSection: View {
    @ObservedObject private var settings = AppSettings.shared
    @StateObject private var run = ShaderRunState()

    @ObservedObject private var scope = SettingsThemeScope.shared
    private var theme: ThemeBundle? { scope.theme ?? ThemeManager.shared.activeTheme }
    private var themeKey: String { theme?.config.settingsKey ?? settings.dockTheme }
    private var themeName: String { theme?.config.name ?? "" }
    private var disabledForTheme: Bool { settings.themeShaderDisabled[themeKey] == true }
    private var presetDisplayName: String {
        (PresetRegistry.availablePresets + PaperLook.presets).first(where: { $0.id == settings.defaultPreset })?.displayName
            ?? settings.defaultPreset
    }

    /// The themes whose shader is switched off, by name.
    private var themesWithShaderOff: [String] {
        settings.themeShaderDisabled.filter(\.value).keys
            .map { ThemeManager.shared.theme(for: $0)?.name ?? $0 }.sorted()
    }

    var body: some View {
        VStack(spacing: RMSpacing.section) {
                RMCard(title: "Running", bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Shader",
                              hint: "The same switch as the one in the menu-bar popover.") {
                            Toggle("", isOn: Binding(get: { run.isOn },
                                                     set: { _ in AppDelegate.shared?.launcherToggleShader() }))
                                .toggleStyle(.switch).tint(.rmAccent)
                        }
                        RMRow(label: "Turn the shader on when RetroMac launches", isLast: themesWithShaderOff.isEmpty) {
                            Toggle("", isOn: $settings.enableOnLaunch)
                                .toggleStyle(.switch).tint(.rmAccent)
                        }
                        // Said where the launch switch is: a theme the shader was switched off
                        // in keeps it off at launch too, and nothing showed it — the switch
                        // looked broken (a VoiceOver tester, with the theme on every launch).
                        if !themesWithShaderOff.isEmpty {
                            RMRow(label: String(format: L("Off for %@"), ListFormatter.localizedString(byJoining: themesWithShaderOff)),
                                  hint: themesWithShaderOff.count == 1
                                      ? "You switched the shader off while this theme was on. That outranks the launch switch."
                                      : "You switched the shader off while these themes were on. That outranks the launch switch.",
                                  isLast: true) {
                                Button("Turn On Again") { settings.themeShaderDisabled = [:] }
                                    .buttonStyle(RMGhostButtonStyle())
                            }
                        }
                    }
                }

                if (settings.dockEnabled || scope.theme != nil) && !themeName.isEmpty {
                    RMCard(title: String(format: L("For \u{201C}%@\u{201D}"), themeName),
                           subtitle: "Switching the shader off here is remembered for this theme, and it outranks the launch switch above.",
                           bodyPadding: 0) {
                        VStack(spacing: 0) {
                            RMRow(label: "Shader") {
                                Toggle("", isOn: Binding(
                                    get: { !disabledForTheme },
                                    set: { on in settings.themeShaderDisabled[themeKey] = on ? nil : true }))
                                    .toggleStyle(.switch).tint(.rmAccent)
                            }
                            RMRow(label: "Preset",
                                  hint: "Kept even while the shader is off for this theme.",
                                  isLast: true) {
                                Picker("", selection: Binding(
                                    get: { settings.themePresetOverrides[themeKey]
                                            ?? theme?.config.defaultPreset ?? "" },
                                    set: { settings.themePresetOverrides[themeKey] = $0 })) {
                                    ForEach(PresetRegistry.builtinPresets, id: \.id) { preset in
                                        Text(preset.displayName).tag(preset.id)
                                    }
                                }
                                .labelsHidden().frame(width: 180)
                                .disabled(disabledForTheme)
                            }
                        }
                    }
                }

                RMCard(title: "When my Mac sleeps",
                       subtitle: PaperLook.isPaper(settings.defaultPreset) ? "For the other effects. Paper pauses by itself and is back after you unlock." : nil,
                       bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Stop overlay on sleep or lock") {
                            Toggle("", isOn: $settings.stopOnSleep)
                                .toggleStyle(.switch).tint(.rmAccent)
                        }
                        RMRow(label: "Resume overlay after wake") {
                            Toggle("", isOn: $settings.resumeAfterSleep)
                                .toggleStyle(.switch).tint(.rmAccent)
                                .disabled(!settings.stopOnSleep)
                        }
                        RMRow(label: "Reset to default preset after wake",
                              hint: String(format: L("Restores %@ regardless of last-used preset."), presetDisplayName),
                              isLast: true) {
                            Toggle("", isOn: $settings.resetOnWake)
                                .toggleStyle(.switch).tint(.rmAccent)
                                .disabled(!settings.stopOnSleep || !settings.resumeAfterSleep)
                        }
                    }
                }
            }
    }
}

/// Import / manage custom .metal CRT shaders. Imported files land in the custom-presets
/// directory and appear under "Shader Presets" in the status-bar menu.
private struct CustomPresetsSection: View {
    @State private var files: [String] = []

    var body: some View {
        VStack(spacing: RMSpacing.section) {
                installedCard

                RMCard(title: "Custom presets",
                       subtitle: "Import your own .metal CRT shaders — they show up under Shader Presets in the menu.",
                       bodyPadding: 0) {
                    VStack(spacing: 0) {
                        RMRow(label: "Import shaders") {
                            Button("Import .metal\u{2026}") { importMetal() }
                                .buttonStyle(RMDefaultButtonStyle())
                        }
                        RMRow(label: "How to build a shader",
                              hint: "Metal format + a copy-paste template.",
                              isLast: files.isEmpty) {
                            Button("Open guide") {
                                if let u = URL(string: "https://github.com/klotzbrocken/RetroMac/blob/main/docs/CUSTOM-SHADERS.md") {
                                    NSWorkspace.shared.open(u)
                                }
                            }
                            .buttonStyle(RMDefaultButtonStyle())
                        }
                        ForEach(Array(files.enumerated()), id: \.offset) { idx, name in
                            RMRow(label: (name as NSString).deletingPathExtension,
                                  isLast: idx == files.count - 1) {
                                Button("Remove") { remove(name) }
                                    .buttonStyle(RMGhostButtonStyle())
                            }
                        }
                    }
                }
            }
        .onAppear(perform: refresh)
    }

    /// Read-only catalogue of the built-in presets, grouped by category (collapsed).
    private var installedCard: some View {
        RMCard(title: "Installed presets",
               subtitle: "Built-in shaders — choose them from Shader Presets in the menu.",
               bodyPadding: RMSpacing.card) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PresetRegistry.categorizedPresets, id: \.0) { category, presets in
                    DisclosureGroup("\(L(category.rawValue))  (\(presets.count))") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(presets, id: \.id) { p in
                                // Same 120 Hz test as the frame-rate picker, for the target screen.
                                let blocked = p.id == BeamSim.presetID && !BeamSim.isAvailableOnTarget
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(.rmTextPrimary)
                                    Text(L(p.description))
                                        .font(.rmSecondary)
                                        .foregroundColor(.rmTextSecondary)
                                    if blocked {
                                        Text(L("Needs a 100 Hz display"))
                                            .font(.rmSecondary)
                                            .foregroundColor(.rmTextSecondary)
                                    }
                                }
                                .opacity(blocked ? 0.5 : 1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.top, 4)
                        .padding(.leading, 8)
                    }
                    .font(.system(size: 12, weight: .semibold))
                }
            }
        }
    }

    private func refresh() {
        let dir = AppSettings.shared.customPresetsDirectory
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        files = urls.filter { $0.pathExtension == "metal" }.map { $0.lastPathComponent }.sorted()
    }

    private func importMetal() {
        let panel = NSOpenPanel()
        if let metalType = UTType(filenameExtension: "metal") {
            panel.allowedContentTypes = [metalType]
        }
        panel.allowsMultipleSelection = true
        panel.message = L("Select Metal shader files to import")
        guard panel.runModal() == .OK else { return }
        do { try CustomShaders.install(panel.urls, into: AppSettings.shared.customPresetsDirectory) }
        catch { NSAlert(error: error).runModal() }
        refresh()
    }

    private func remove(_ filename: String) {
        let url = AppSettings.shared.customPresetsDirectory.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
        refresh()
    }
}

/// Your own .metal files, copied into the presets folder.
enum CustomShaders {
    /// A re-import replaces the old copy only once the new one is whole; picking the installed
    /// file itself (also through a link or a hard link) leaves it alone. A file that fails does
    /// not stop the others; the failures are reported together at the end.
    static func install(_ urls: [URL], into dir: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var failed: [String] = []
        for url in urls {
            let target = dir.appendingPathComponent(url.lastPathComponent)
            if isSameFile(url, target) { continue }
            do { try fm.replaceSafely(target, with: url) } catch { failed.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        guard failed.isEmpty else {
            throw NSError(domain: "RetroMac", code: 22, userInfo: [NSLocalizedDescriptionKey: failed.joined(separator: "\n")])
        }
    }

    static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        if a.resolvingSymlinksInPath().standardizedFileURL == b.resolvingSymlinksInPath().standardizedFileURL { return true }
        let key = URLResourceKey.fileResourceIdentifierKey
        guard let x = try? a.resourceValues(forKeys: [key]).fileResourceIdentifier,
              let y = try? b.resourceValues(forKeys: [key]).fileResourceIdentifier else { return false }
        return x.isEqual(y)
    }
}
