import SwiftUI
import ScreenCaptureKit

/// General's pages about the app itself: starting up, where the theme appears, and what macOS allows.
struct SystemSettingsTab: View {
    let page: SettingsTab
    @ObservedObject private var settings = AppSettings.shared
    @State private var screenRecordingGranted: Bool?
    @State private var accessibilityGranted: Bool?
    @State private var automationGranted: Bool?
    @State private var language = AppLanguage.current

    private var missingPermissions: Int {
        var count = 0
        if screenRecordingGranted == false { count += 1 }
        if accessibilityGranted == false { count += 1 }
        if automationGranted == false { count += 1 }
        return count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: RMSpacing.section) {
                switch page {
                case .startup: languageCard; setupCard; startupCard
                case .spaces: spacesCard; displayCard
                default: permissionsCard
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .task { if page == .permissions { checkPermissions() } }
    }

    /// The screen of the theme's dock or taskbar. The shader's own display is chosen in the menu.
    private var displayCard: some View {
        RMCard(title: "Displays", bodyPadding: 0) {
            RMRow(label: "Dock display", hint: "The screen the theme\u{2019}s dock or taskbar stands on.", isLast: true) {
                Picker("", selection: $settings.dockTargetDisplayUUID) {
                    Text("Main Display").tag("")
                    ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, screen in
                        let res = "\(Int(screen.frame.width))\u{00D7}\(Int(screen.frame.height))"
                        Text("\(screen.localizedName) (\(res))").tag(screen.displayUUID ?? "")
                    }
                }
                .labelsHidden().pickerStyle(.menu).frame(width: 200)
            }
        }
    }

    /// The theme on every Space, or only on chosen ones. Spaces are added from the Space itself
    /// (Themes ▸ On This Space in the menu, or the button here), because macOS has no names for them.
    private var spacesCard: some View {
        RMCard(title: "Spaces",
               subtitle: "Keep the theme to some Spaces and plain macOS on the others. Appearance, accent colour, Finder and Terminal changes stay on every Space.",
               bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Only on chosen Spaces",
                      hint: "Off: the theme is on every Space.",
                      isLast: !settings.themeOnChosenSpaces) {
                    Toggle("", isOn: Binding(
                        get: { settings.themeOnChosenSpaces },
                        set: { on in
                            if on, settings.themeSpaces.isEmpty, let here = ThemeSpaces.currentSpace { settings.themeSpaces = [here] }
                            settings.themeOnChosenSpaces = on
                        }))
                        .toggleStyle(.switch).tint(.rmAccent)
                }
                if settings.themeOnChosenSpaces {
                    ForEach(settings.themeSpaces, id: \.self) { space in
                        RMRow(label: ThemeSpaces.label(for: space) ?? "A Space that is gone",
                              hint: space == ThemeSpaces.currentSpace ? "The one you are on." : nil) {
                            Button("Remove") {
                                settings.themeSpaces.removeAll { $0 == space }
                                if settings.themeSpaces.isEmpty { settings.themeOnChosenSpaces = false }
                            }
                            .buttonStyle(RMGhostButtonStyle())
                        }
                    }
                    RMRow(label: "Add the Space you are on",
                          hint: "Or switch to a Space and choose Themes ▸ On This Space in the menu.",
                          isLast: true) {
                        Button("Add") {
                            if let here = ThemeSpaces.currentSpace, !settings.themeSpaces.contains(here) { settings.themeSpaces.append(here) }
                        }
                        .buttonStyle(RMDefaultButtonStyle())
                        .disabled(ThemeSpaces.currentSpace.map { settings.themeSpaces.contains($0) } ?? true)
                    }
                }
            }
        }
    }

    /// RetroMac's own language. The new one is read at launch, so choosing offers a restart.
    private var languageCard: some View {
        RMCard(title: "Language", bodyPadding: 0) {
            RMRow(label: "RetroMac's language",
                  hint: "Settings, menus and messages. The themes keep the words their systems had.",
                  isLast: true) {
                Picker("", selection: Binding(
                    get: { language },
                    set: { code in
                        guard code != language else { return }
                        language = code
                        AppLanguage.choose(code)
                        let alert = NSAlert()
                        alert.messageText = L("Restart RetroMac now?")
                        alert.informativeText = L("The new language is used from the next start.")
                        alert.addButton(withTitle: L("Restart"))
                        alert.addButton(withTitle: L("Later"))
                        if alert.runModal() == .alertFirstButtonReturn { AppLanguage.relaunch() }
                    })) {
                    ForEach(AppLanguage.all, id: \.code) { Text(verbatim: $0.name).tag($0.code) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var setupCard: some View {
        RMCard(title: "Setup", bodyPadding: 0) {
            RMRow(label: "Setup Assistant",
                  hint: "Re-run the post-install configuration wizard.",
                  isLast: true) {
                Button("Re-run\u{2026}") {
                    (NSApp.delegate as? AppDelegate)?.openSetupWizard()
                }
                .buttonStyle(RMDefaultButtonStyle())
            }
        }
    }

    private var startupCard: some View {
        RMCard(title: "Startup", bodyPadding: 0) {
            VStack(spacing: 0) {
                // "Turn the shader on when RetroMac launches" lives in Shader ▸ When now, next
                // to the per-theme switch it has to agree with.
                RMRow(label: "Start RetroMac at login") {
                    Toggle("", isOn: $settings.launchAtLogin)
                        .toggleStyle(.switch).tint(.rmAccent)
                }
                RMRow(label: "Activate theme on launch",
                      hint: "Start straight into the last theme instead of the clean desktop.") {
                    Toggle("", isOn: $settings.activateThemeOnLaunch)
                        .toggleStyle(.switch).tint(.rmAccent)
                }
                RMRow(label: "Show RetroMac in the Dock",
                      hint: "A theme-aware Dock icon; click it for the quick launcher.", isLast: true) {
                    Toggle("", isOn: $settings.dockModeEnabled)
                        .toggleStyle(.switch).tint(.rmAccent)
                }
            }
        }
    }

    private var permissionsCard: some View {
        RMCard(
            title: "Permissions",
            subtitle: "RetroMac can\u{2019}t capture your screen without these.",
            headerAction: AnyView(
                HStack(spacing: 10) {
                    if missingPermissions > 0 {
                        RMChip(text: String(format: L("%d missing"), missingPermissions), tone: .warn)
                    }
                    Button("Reset Permissions\u{2026}") {
                        (NSApp.delegate as? AppDelegate)?.resetPermissions()
                    }
                    .buttonStyle(RMGhostButtonStyle())
                    .help("Reset Screen Recording & Camera grants, then reopen the panels — useful after an update.")
                }
            ),
            bodyPadding: 0
        ) {
            VStack(spacing: 0) {
                PermissionRow(
                    name: "Screen Recording",
                    hint: "Required for capturing the desktop.",
                    granted: screenRecordingGranted,
                    isLast: false
                )
                PermissionRow(
                    name: "Accessibility",
                    hint: "Needed for global hotkey + window targeting.",
                    granted: accessibilityGranted,
                    isLast: false,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                )
                PermissionRow(
                    name: "Automation",
                    hint: "Lets RetroMac hide the Dock and menu bar through System Events.",
                    granted: automationGranted,
                    isLast: true,
                    pane: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
                    // Ask first: that is what brings up macOS's prompt and puts RetroMac in the
                    // Automation list. Only a refusal from before needs System Settings.
                    request: { done in
                        DispatchQueue.global(qos: .userInitiated).async {
                            let ok = SystemUIHelper.testAutomation()
                            DispatchQueue.main.async { automationGranted = ok; done(ok) }
                        }
                    }
                )
            }
            .padding(.vertical, 4)
        }
    }

    private func checkPermissions() {
        screenRecordingGranted = nil
        accessibilityGranted = AXIsProcessTrusted()
        // Without the prompt: that comes from Grant, when it is asked for.
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = SystemUIHelper.automationAlreadyGranted()
            DispatchQueue.main.async { automationGranted = ok }
        }
        Task {
            do {
                _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                await MainActor.run { screenRecordingGranted = true }
            } catch {
                await MainActor.run { screenRecordingGranted = false }
            }
        }
    }
}

/// Recovery: what puts macOS back.
struct RecoveryCard: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View { defaultsCard }

    /// The emergency exit: everything RetroMac can change about the system, back to macOS.
    private var defaultsCard: some View {
        RMCard(title: "macOS defaults",
               subtitle: "If something stayed behind — cursors, square window corners, a hidden or moved Dock — this puts the system back, whether or not RetroMac remembers changing it.",
               bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Restore my settings",
                      hint: OriginalSettings.count == 0
                        ? "RetroMac has not changed any macOS setting yet."
                        : OriginalSettings.since.map { String(format: L("The %d macOS settings RetroMac has changed since %@, back to how you had them: your Finder view, your Dock, your menu bar. Turns the theme and the shader off."), OriginalSettings.count, $0.formatted(date: .abbreviated, time: .omitted)) }
                          ?? String(format: L("The %d macOS settings RetroMac has changed, back to how you had them: your Finder view, your Dock, your menu bar. Turns the theme and the shader off."), OriginalSettings.count)) {
                    Button("Restore\u{2026}") {
                        let alert = NSAlert()
                        alert.messageText = L("Restore your settings?")
                        alert.informativeText = L("The theme and the shader are turned off, and every macOS setting RetroMac has changed goes back to what it was before. RetroMac's own settings stay.")
                        alert.addButton(withTitle: L("Restore"))
                        alert.addButton(withTitle: L("Cancel"))
                        if alert.runModal() == .alertFirstButtonReturn {
                            (NSApp.delegate as? AppDelegate)?.restoreMySettings()
                        }
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                    .disabled(OriginalSettings.count == 0)
                }
                RMRow(label: "Restore macOS defaults",
                      hint: "Factory settings instead of yours: turns the theme and the shader off, then restores the cursors, the window corners and every Finder and animation default, the Dock (shown, bottom, Genie), the menu bar, the desktop icons, the wallpaper, the appearance and the Terminal profile.",
                      isLast: false) {
                    Button("Restore\u{2026}") {
                        let alert = NSAlert()
                        alert.messageText = L("Restore macOS defaults?")
                        alert.informativeText = L("The theme and the shader are turned off, and cursors, window corners, the Dock, the menu bar, the desktop icons, the wallpaper, the appearance and the Terminal profile go back to macOS — including settings you may have chosen yourself (the Finder's view style, the Dock's position). RetroMac's own settings stay.")
                        alert.alertStyle = .warning
                        alert.addButton(withTitle: L("Restore"))
                        alert.addButton(withTitle: L("Cancel"))
                        if alert.runModal() == .alertFirstButtonReturn {
                            (NSApp.delegate as? AppDelegate)?.restoreMacOSDefaults()
                        }
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                }
                RMRow(label: "Restore the system cursor",
                      hint: "If a themed pointer got stuck after a force-quit. Also turns Match cursor off.", isLast: true) {
                    Button("Restore") {
                        settings.themeAdaptCursor = false
                        CursorThemeManager.shared.restore(force: true)
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                }
            }
        }
    }
}

private struct PermissionRow: View {
    var name: String
    var hint: String
    var granted: Bool?
    var isLast: Bool
    var pane: String = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    /// Ask macOS directly before sending anyone to System Settings; `done(true)` when granted.
    var request: ((@escaping (Bool) -> Void) -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(granted == true ? Color.rmAccentSoft : Color(red: 0.992, green: 0.914, blue: 0.898))
                        .frame(width: 18, height: 18)
                    Image(systemName: granted == true ? "checkmark" : "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(granted == true ? .rmAccent : .rmDanger).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(L(name)).font(.system(size: 13, weight: .medium)).foregroundColor(.rmTextPrimary)
                    Text(L(hint)).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                }
                Spacer()
                if granted == true {
                    RMChip(text: "Granted", tone: .on, showDot: false)
                } else if granted == nil {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Grant\u{2026}") {
                        let openPane = { if let url = URL(string: pane) { NSWorkspace.shared.open(url) } }
                        if let request { request { granted in if !granted { openPane() } } } else { openPane() }
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                }
            }
            .padding(.vertical, 11)
            .padding(.horizontal, RMSpacing.card)

            if !isLast {
                Rectangle().fill(Color.rmDivider).frame(height: 1)
                    .padding(.horizontal, RMSpacing.card)
            }
        }
    }
}
