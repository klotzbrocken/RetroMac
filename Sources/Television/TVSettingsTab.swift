import SwiftUI

struct TVSettingsTab: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var newName: String = ""
    @State private var newURL: String = ""

    private var allPresets: [(id: String, name: String)] { PresetRegistry.pickerList }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RMSpacing.section) {
                RMCard(title: "Television bookmarks",
                       subtitle: "m3u/m3u8 streams with CRT effects. Each bookmark can auto-activate a preset.",
                       bodyPadding: 0) {
                    if settings.tvBookmarks.isEmpty {
                        Text("No bookmarks configured.")
                            .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                            .padding(RMSpacing.card)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(settings.tvBookmarks.enumerated()), id: \.element.id) { index, bookmark in
                                bookmarkRow(index: index, bookmark: bookmark,
                                            isLast: index == settings.tvBookmarks.count - 1)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                RMCard(title: "Stream window",
                       subtitle: "How streams and web bookmarks open. The theme player is the media player of the active desktop — Windows 95's Media Player, for one; themes without one use the normal window. A stream's context menu switches a single window either way.",
                       bodyPadding: RMSpacing.card) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Window").frame(width: 90, alignment: .leading)
                            Picker("Window", selection: $settings.tvWindowMode) {
                                Text("Theme player").tag("theme")
                                Text("Normal window").tag("normal")
                            }
                            .labelsHidden().pickerStyle(.segmented).frame(width: 260)
                        }
                        HStack {
                            Text("Display").frame(width: 90, alignment: .leading)
                            Picker("Display", selection: $settings.tvTubeDisplayID) {
                                Text("Main display").tag(CGDirectDisplayID(0))
                                ForEach(NSScreen.screens, id: \.displayID) { s in
                                    Text(s.localizedName).tag(s.displayID)
                                }
                            }
                            .labelsHidden().frame(width: 260)
                        }
                    }
                }

                RMCard(title: "Add bookmark", bodyPadding: RMSpacing.card) {
                    HStack(spacing: 8) {
                        TextField("Name", text: $newName)
                            .textFieldStyle(.roundedBorder).frame(width: 140)
                        TextField("URL", text: $newURL)
                            .textFieldStyle(.roundedBorder)
                        Button("Add") {
                            guard !newName.isEmpty, !newURL.isEmpty else { return }
                            var url = newURL
                            if !url.hasPrefix("http://") && !url.hasPrefix("https://") { url = "https://" + url }
                            settings.tvBookmarks.append(TVBookmark(name: newName, url: url))
                            newName = ""; newURL = ""
                        }
                        .buttonStyle(RMPrimaryButtonStyle())
                        .disabled(newName.isEmpty || newURL.isEmpty)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func bookmarkRow(index: Int, bookmark: TVBookmark, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bookmark.name).font(.rmBody).foregroundColor(.rmTextPrimary)
                        Text(bookmark.url).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button { settings.tvBookmarks.remove(at: index) } label: {
                        Image(systemName: "minus.circle.fill").foregroundColor(.rmDanger).accessibilityLabel("Remove")
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    Text("Preset").font(.rmSecondary).foregroundColor(.rmTextSecondary)
                    Spacer()
                    Picker("Preset", selection: Binding(
                        get: { bookmark.presetID ?? "" },
                        set: { newVal in
                            var updated = settings.tvBookmarks
                            updated[index].presetID = newVal.isEmpty ? nil : newVal
                            settings.tvBookmarks = updated
                        }
                    )) {
                        ForEach(allPresets, id: \.0) { item in Text(item.1).tag(item.0) }
                    }
                    .labelsHidden().pickerStyle(.menu).frame(width: 180)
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
