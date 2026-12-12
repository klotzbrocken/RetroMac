import SwiftUI

/// The Windows sounds card, in Settings ▸ Sounds and on Complete the look's start page of a Windows
/// theme: the download, the Sounds switch where it is not right above, and the six choices.
struct WindowsSoundsCard: View {
    /// The switch for one event, the Sounds switch (nil where the page has its own), and the
    /// Windows theme whose sounds the rows describe and preview (nil: the active one, else XP).
    let choice: (WindowsSounds.Event) -> Binding<Bool>
    var master: Binding<Bool>? = nil
    var themeID: String? = nil
    var subtitle: String? = nil
    @ObservedObject private var sounds = WindowsSounds.shared
    @ObservedObject private var settings = AppSettings.shared

    static let rows: [(WindowsSounds.Event, String, String)] = [
        (.startup, "Start-up", "When a Windows theme comes on, after its boot screen."),
        (.shutdown, "Shut down", "When the Windows theme goes off or RetroMac quits."),
        (.logon, "Log on", "When you unlock the Mac. Windows NT 4.0, 2000, XP, Vista and 7."),
        (.logoff, "Log off", "When you lock the Mac. Windows NT 4.0, 2000, XP, Vista and 7."),
        (.device, "Device in and out", "Windows XP, Vista and 7, in place of the device chime."),
        (.recycle, "Empty Recycle Bin", "When the Trash is emptied. Windows 98 to 7."),
    ]

    var body: some View {
        RMCard(title: "Windows sounds", subtitle: subtitle, bodyPadding: 0) {
            VStack(spacing: 0) {
                RMRow(label: "Microsoft's own sounds", hint: status) {
                    if sounds.installed {
                        Button("Remove") { sounds.remove() }.buttonStyle(RMGhostButtonStyle())
                    } else {
                        Button(L(sounds.downloading ? "Downloading\u{2026}" : "Download")) { sounds.download() }
                            .buttonStyle(RMDefaultButtonStyle()).disabled(sounds.downloading)
                    }
                }
                if let master {
                    RMRow(label: "Sounds", hint: "Off silences all of RetroMac's sounds, the same switch as in Settings \u{25B8} Sounds.") {
                        Toggle("", isOn: master).toggleStyle(.switch).tint(.rmAccent)
                    }
                }
                ForEach(0..<Self.rows.count, id: \.self) { row($0) }
            }
        }
    }

    private var theme: String { themeID ?? ThemeManager.shared.activeTheme?.config.id ?? "" }
    private var previewTheme: String { WindowsSounds.folders[theme] != nil ? theme : "com.retromac.microsoft.windowsxp" }

    private func row(_ i: Int) -> some View {
        let (event, label, hint) = Self.rows[i]
        let key = event == .device ? "deviceIn" : event.rawValue
        // On a theme's own page a sound its version did not have says so.
        let had = themeID.map { WindowsSounds.folders[$0].flatMap { WindowsSounds.catalog[$0]?[key] } != nil } ?? true
        let name = ThemeManager.shared.theme(for: theme)?.config.name ?? ""
        return RMRow(label: label, hint: had ? hint : String(format: L("%@ had no sound for this."), name), isLast: i == Self.rows.count - 1) {
            HStack(spacing: 10) {
                Button("Preview") {
                    if !sounds.play(key, event: event, themeID: previewTheme, force: true) { NSSound.beep() }
                }
                .buttonStyle(RMGhostButtonStyle())
                .accessibilityLabel(String(format: L("Preview %@"), L(label).lowercased()))
                .disabled(!had)
                Toggle("", isOn: choice(event)).toggleStyle(.switch).tint(.rmAccent)
            }
            .disabled(!sounds.installed)
        }
    }

    private var status: String {
        if sounds.failed { return "The download did not complete. Nothing was kept." }
        guard sounds.installed else {
            return "The recordings of Windows 3.1 to 7, 8.5 MB, fetched once from the all-windows-sounds collection on GitHub. RetroMac does not ship them."
        }
        if !(master?.wrappedValue ?? settings.sounds.enabled) { return "Downloaded. Turn on Sounds to hear them." }
        return DeviceSounds.uiSoundsOn ? "Downloaded. Each Windows theme plays the sounds its version had."
            : "Quiet while macOS's \u{201C}Play user interface sound effects\u{201D} is off (System Settings ▸ Sound)."
    }
}
