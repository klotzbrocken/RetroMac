import SwiftUI

/// Settings ▸ Features ▸ Desktop companion.
struct CompanionSettingsTab: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var companion = CompanionController.shared
    @State private var calendarNote: String?

    var body: some View {
        ScrollView {
            companionCard
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
        }
    }

    /// The sheep or one of the Office assistants. One choice; the assistants also work without a theme.
    private var companionCard: some View {
        RMCard(title: "Desktop companion",
               subtitle: "No AI: it tells you what your Mac already knows.", bodyPadding: 0) {
            VStack(spacing: 0) {
                let choice = settings.companion.character
                let isAgent = choice != "off" && choice != "sheep"
                RMRow(label: "Companion", hint: companionHint, isLast: !isAgent) {
                    HStack(spacing: 8) {
                        if companion.downloading != nil { ProgressView().controlSize(.small) }
                        Picker("", selection: Binding(get: { choice }, set: { companion.choose($0) })) {
                            Text("Off").tag("off")
                            Text("Match the theme").tag("theme")
                            Text("Sheep (Windows themes)").tag("sheep")
                            Divider()
                            ForEach(AgentCatalog.all, id: \.self) { name in
                                Text(AgentCatalog.isAvailable(name) ? AgentCatalog.title(name)
                                                                    : String(format: L("%@ — download"), AgentCatalog.title(name))).tag(name)
                            }
                        }
                        .labelsHidden().pickerStyle(.menu).frame(width: 220)
                        .disabled(companion.downloading != nil)
                    }
                }
                if isAgent {
                    RMRow(label: "Clipboard history",
                          hint: "Click the assistant for the last ten texts you copied. Kept in memory only; password fields stay out. macOS may ask once whether RetroMac may read the clipboard.") {
                        Toggle("", isOn: $settings.companion.clipboard).toggleStyle(.switch).tint(.rmAccent)
                    }
                    RMRow(label: "Calendar & reminders",
                          hint: calendarNote ?? "A word ten minutes before a meeting, with Join for its video link, and reminders as they fall due.") {
                        Toggle("", isOn: Binding(get: { settings.companion.calendar }, set: { on in
                            guard on else { settings.companion.calendar = false; return }
                            companion.calendar.requestAccess { ok in
                                calendarNote = ok ? nil : "macOS refused. Allow RetroMac under Privacy & Security ▸ Calendars and ▸ Reminders."
                                settings.companion.calendar = ok
                            }
                        })).toggleStyle(.switch).tint(.rmAccent)
                    }
                    RMRow(label: "Mac watcher",
                          hint: "Finished downloads, a plugged-in disk, a low battery, a nearly full disk, a Time Machine backup older than a week.") {
                        Toggle("", isOn: $settings.companion.watcher).toggleStyle(.switch).tint(.rmAccent)
                    }
                    RMRow(label: "Mac tips", hint: "A tip for the app in front, at most once a day per app.") {
                        Toggle("", isOn: $settings.companion.tips).toggleStyle(.switch).tint(.rmAccent)
                    }
                    RMRow(label: "RetroMac tips", hint: "What RetroMac can do that you may not have found yet, at most once an hour, with Show me.") {
                        Toggle("", isOn: $settings.companion.retroTips).toggleStyle(.switch).tint(.rmAccent)
                    }
                    RMRow(label: "Wikipedia article of the day",
                          hint: "Once a day, the start of English Wikipedia's featured article, with Read more. The only thing it fetches from the internet (en.wikipedia.org).") {
                        Toggle("", isOn: $settings.companion.wikipedia).toggleStyle(.switch).tint(.rmAccent)
                    }
                    RMRow(label: "Sounds", isLast: true) {
                        Toggle("", isOn: $settings.companion.sounds).toggleStyle(.switch).tint(.rmAccent)
                    }
                }
            }
        }
    }

    private var companionHint: String {
        if let name = companion.downloading { return String(format: L("Downloading %@…"), AgentCatalog.title(name)) }
        switch settings.companion.character {
        case "theme":
            return CompanionController.themeCharacter(ThemeManager.shared.activeTheme?.config.name)
                .map { String(format: L("Now: %@. Clippy on Windows themes, Rover on XP once downloaded."), AgentCatalog.title($0)) }
                ?? "Clippy on the Windows themes, Rover on XP once downloaded; nobody on the others."
        case "sheep": return "Walks on the Windows 95, 98, Me and XP taskbars."
        case "off": return "Clippy and The Genius come with RetroMac; the others download when picked."
        default: return "Click it for the clipboard, a note, today's agenda and Wikipedia's article of the day; double-click to see its animations one by one; right-click for more."
        }
    }
}
