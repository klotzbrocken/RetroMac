import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Which part of the Shader page is open, so the menu's "Paper Settings…" and "App Exceptions…"
/// land on Paper's own page, and Presets & Effects can switch between Paper and the shaders.
final class ShaderNav: ObservableObject {
    static let shared = ShaderNav()
    @Published var section: ShaderTab.ShaderSection = .effect
    /// Presets & Effects and Screen & Apps show Paper rather than the shader presets.
    @Published var showsPaper = PaperLook.isPaper(AppSettings.shared.defaultPreset)
    var requested = false

    func request(_ s: ShaderTab.ShaderSection, paper: Bool) {
        section = s
        if paper { showsPaper = true }
        requested = true
    }
}

/// The title bar's line: Paper's own while its page is open.
struct ShaderAwareSubtitle: View {
    let tab: SettingsTab
    let fallback: String
    @ObservedObject private var nav = ShaderNav.shared
    var body: some View {
        guard tab == .shader, nav.showsPaper, nav.section == .effect || nav.section == .placement else { return Text(fallback) }
        return Text(L("Paper") + " · " + L(nav.section == .effect ? "Adjust the paper texture and screen colors." : "Choose where the effect applies."))
    }
}

/// Paper's state as the page shows it: on, paused, the filter taken.
private final class PaperState: ObservableObject {
    @Published private(set) var tick = 0
    private var observers: [NSObjectProtocol] = []
    init() {
        for name in [Notification.Name.paperStatusChanged, .overlayStateChanged, .shaderScopeChanged, NSWindow.didChangeScreenNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.tick += 1 })
        }
    }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    var isOn: Bool { AppDelegate.shared?.paperIsOn ?? false }
    var isDrawing: Bool { isOn && PaperOverlay.shared.isDrawing }
}

/// The title of both views of Presets & Effects: a pop-up to the other one.
struct EffectKindMenu: View {
    @ObservedObject private var nav = ShaderNav.shared
    var body: some View {
        Menu {
            Button(L("Paper")) { nav.showsPaper = true }
            Button(L("Shader Presets & Effects")) { nav.showsPaper = false }
        } label: {
            Text(L(nav.showsPaper ? "Paper" : "Shader Presets & Effects"))
                .font(.system(size: 17, weight: .semibold)).tracking(-0.4)
                .foregroundColor(.rmTextPrimary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(L("Effect"))
    }
}

private func paperScopeText(_ settings: AppSettings) -> String {
    if settings.shaderWallpaperOnly && LicenseManager.shared.isLicensed { return L("Wallpaper only") }
    if settings.targetDisplayUUID.isEmpty { return L("All displays") }
    return L(NSScreen.screen(withUUID: settings.targetDisplayUUID) == nil ? "Display not connected" : "This display")
}

private struct LinkButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(.rmAccentText)
        }
        .buttonStyle(.plain)
    }
}

private struct SmallHeading: View {
    let text: String
    var body: some View {
        Text(L(text).uppercased())
            .font(.rmSectionHeader).tracking(0.6)
            .foregroundColor(.rmTextSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Presets & Effects → Paper: five profiles, the live preview and the four sliders.
struct PaperSection: View {
    @ObservedObject private var paper = PaperLook.shared
    @ObservedObject private var settings = AppSettings.shared
    @StateObject private var state = PaperState()

    private static let slots = ["Paper tone", "Warmth", "Grain", "Desaturation"]

    var body: some View {
        let _ = state.tick
        let desat = paper.desaturation
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                EffectKindMenu()
                Text("·  " + L(paper.name)).font(.system(size: 12)).foregroundColor(.rmTextSecondary)
                Spacer()
                Text(L(enabledLabel)).font(.system(size: 12)).foregroundColor(.rmTextSecondary)
                Toggle("", isOn: Binding(get: { state.isOn }, set: { AppDelegate.shared?.setPaper(on: $0) }))
                    .toggleStyle(.switch).tint(.rmAccent).labelsHidden()
                    .accessibilityLabel(L("Paper"))
            }

            HStack(spacing: 7) {
                ForEach(0..<5, id: \.self) { i in swatch(i) }
            }

            HStack {
                SmallHeading(text: paper.original ? "Original" : "Live preview")
                Spacer()
                LinkButton(title: L(paper.original ? "Show Paper" : "Show original")) { paper.original.toggle() }
            }
            // Only what is not over this page already: on screen the real surface and filter
            // would otherwise count twice. Off, all of it, to compare profiles.
            PaperPreview(profile: paper.profile, values: paper.current,
                         surface: !paper.original && !PaperOverlay.shared.coversSurface(of: SettingsWindowController.current?.screen),
                         desaturation: paper.original || state.isDrawing ? 0 : desat)
                .frame(height: 159)

            HStack {
                SmallHeading(text: "Adjustments")
                Spacer()
                LinkButton(title: L("Reset profile")) { paper.resetProfile() }
            }
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { slot in
                    sliderRow(slot, desat: desat)
                    if slot < 3 { Rectangle().fill(Color.rmDivider).frame(height: 1) }
                }
            }
            .background(Color.rmSurface)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.rmBorder, lineWidth: 1))

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(paperScopeText(settings) + " · " + L("No screen recording"))
                    if let note = filterNote { Text(L(note)) }
                }
                .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                Spacer()
                LinkButton(title: String(format: L("App exceptions (%d) \u{203A}"), paper.exceptionsOn ? paper.exceptions.count : 0)) {
                    ShaderNav.shared.section = .placement
                }
            }
        }
    }

    private var enabledLabel: String {
        guard state.isOn else { return "Preview only" }
        if paper.original { return "Paused" }
        if PaperOverlay.shared.targetMissing { return "Paused · Display not connected" }
        return PaperOverlay.shared.exceptionInFront ? "Paused · App exception" : "Enabled"
    }

    /// Why the desaturation is not on although it is wanted.
    private var filterNote: String? {
        guard state.isOn, PaperOverlay.shared.filterBlocked else { return nil }
        if !DisplayFilterHelper.isAvailable { return "Desaturation is not available on this Mac." }
        return DisplayFilterHelper.yielded ? "Desaturation is off: the macOS color filter was changed outside RetroMac. Pick a profile to use it again."
                                           : "Desaturation is off: a macOS color filter is already on."
    }

    private func swatch(_ i: Int) -> some View {
        let chosen = i == paper.profile
        let v = paper.values[i]
        return Button { AppDelegate.shared?.selectPaper(i) } label: {
            VStack(spacing: 5) {
                ZStack {
                    Color(rgb: PaperLook.swatches[i])
                    Image(decorative: PaperTexture.tile(i), scale: 2)
                        .resizable(resizingMode: .tile)
                        .opacity(Double(v[2]) / 100)
                    Text("Aa").font(.custom("Georgia", size: 22).weight(.semibold))
                        .foregroundColor(Color(red: 0.20, green: 0.19, blue: 0.18))
                }
                .frame(height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.13), lineWidth: 1))
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(chosen ? Color.rmAccent : .clear, lineWidth: 2))
                Text(L(PaperLook.names[i]))
                    .font(.system(size: 11.5, weight: chosen ? .semibold : .medium))
                    .foregroundColor(chosen ? .rmAccentText : .rmTextPrimary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L(PaperLook.names[i]) + ", " + L(PaperLook.notes[i]))
        .accessibilityValue(chosen ? L("Selected") : "")
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }

    private func sliderRow(_ slot: Int, desat: Int) -> some View {
        let v = paper.current[slot]
        // At 100 % the grey takes the warmth too; on one display there is no desaturation.
        let off = slot == 3 && !PaperLook.reachesAllDisplays
        let moot = slot == 1 && desat == 100
        let shown = off ? L("Off") : moot ? "\u{2014}" : "\(v)%"
        return HStack(spacing: 12) {
            Text(L(Self.slots[slot])).font(.rmBody).foregroundColor(.rmTextPrimary)
                .frame(width: 120, alignment: .leading)
            Slider(value: Binding(get: { Double(v) }, set: { paper.set(slot, Int($0.rounded())) }), in: 0...100)
                .tint(.rmAccent)
                .disabled(off || moot || paper.original)
                .accessibilityLabel(L(Self.slots[slot]))
                .accessibilityValue(shown)
            Text(shown).font(.rmMono(size: 11)).foregroundColor(.rmTextPrimary)
                .frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
    }
}

/// The reading sample: black type, small capitals and six colour fields, with the profile laid
/// over it when Paper is not already on screen.
struct PaperPreview: View {
    let profile: Int
    let values: [Int]
    /// Draw the tone and grain here (they are not over this page on screen).
    let surface: Bool
    /// The grey drawn here, 0 when the real filter does it or it does not apply.
    let desaturation: Int

    private static let fields: [UInt32] = [0xbb3933, 0xea932b, 0xecc845, 0x418869, 0x397ebe, 0x824797]

    var body: some View {
        let t = PaperTexture.tone(values)
        ZStack(alignment: .topLeading) {
            Color.white
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text("KÜSTENNOTIZEN   /   NATUR")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1)
                        .foregroundColor(Color(rgb: 0x28625f))
                    Spacer()
                    HStack(spacing: 0) { ForEach(Self.fields, id: \.self) { Color(rgb: $0).frame(width: 13.5, height: 11) } }
                }
                .padding(.bottom, 8)
                Rectangle().fill(Color(rgb: 0x427875)).frame(height: 1)
                Text("Wenn das Meer geht")
                    .font(.custom("Georgia", size: 27).weight(.bold))
                    .padding(.top, 12).padding(.bottom, 7)
                Text("Kurz vor Mitternacht fällt der Meeresboden trocken.\nIn den flachen Prielen spiegelt sich der Mond.")
                    .font(.custom("Georgia", size: 15)).lineSpacing(3)
            }
            .foregroundColor(Color(rgb: 0x22262a))
            .padding(.horizontal, 21).padding(.vertical, 15)
            if surface {
                Color(.sRGB, red: t.r, green: t.g, blue: t.b, opacity: t.a)
                Image(decorative: PaperTexture.tile(profile), scale: 2)
                    .resizable(resizingMode: .tile)
                    .opacity(Double(values[2]) / 100)
            }
        }
        .grayscale(Double(desaturation) / 100)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.rmBorder, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Live preview"))
    }
}

/// Screen & Apps → Paper: where it applies, and the apps it pauses for.
struct PaperPlacementSection: View {
    @ObservedObject private var paper = PaperLook.shared
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(L("Paper")).font(.system(size: 17, weight: .semibold)).tracking(-0.4)
                Text("·  " + L(paper.name)).font(.system(size: 12)).foregroundColor(.rmTextSecondary)
                Spacer()
                LinkButton(title: L("Edit profile \u{203A}")) { ShaderNav.shared.section = .effect }
            }

            SmallHeading(text: "Display")
            RMCard(bodyPadding: 0) {
                VStack(spacing: 0) {
                    RMRow(label: "Apply Paper to") {
                        // An unplugged pinned display stays chosen (Paper pauses) until it is back or replaced.
                        let missing = !settings.targetDisplayUUID.isEmpty && NSScreen.screen(withUUID: settings.targetDisplayUUID) == nil
                        Picker("", selection: Binding(get: { missing ? CGDirectDisplayID.max : settings.targetDisplayID },
                                                      set: { if $0 != .max { AppDelegate.shared?.selectTargetDisplay($0) } })) {
                            Text(L("All displays")).tag(CGDirectDisplayID(0))
                            if missing { Text(L("Display not connected")).tag(CGDirectDisplayID.max) }
                            ForEach(NSScreen.screens, id: \.displayID) { Text($0.localizedName).tag($0.displayID) }
                        }
                        .labelsHidden().frame(width: 200)
                    }
                    RMRow(label: "Desaturation", isLast: true) {
                        Text(PaperLook.reachesAllDisplays ? "\(paper.current[3])% · " + L("System-wide") : L("Off · Texture and tint only"))
                            .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                    }
                }
            }

            SmallHeading(text: "App exceptions").padding(.top, 4)
            RMCard(bodyPadding: 0) {
                VStack(spacing: 0) {
                    RMRow(label: "Pause Paper for selected apps") {
                        Toggle("", isOn: $paper.exceptionsOn).toggleStyle(.switch).tint(.rmAccent)
                    }
                    ForEach(paper.exceptions, id: \.self) { id in appRow(id) }
                    HStack {
                        Button(L("+ Add app\u{2026}")) { addApps() }.buttonStyle(RMDefaultButtonStyle())
                        Spacer()
                        Text(String(format: L("%d selected"), paper.exceptions.count))
                            .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                    }
                    .padding(.horizontal, RMSpacing.card).padding(.vertical, 9)
                }
            }
            Text(L(!paper.exceptionsOn ? "Your list is saved. Paper stays on when you switch apps."
                   : settings.targetDisplayUUID.isEmpty ? "When a listed app is in front, Paper pauses on all displays. It resumes automatically when you switch to another app."
                   : "When a listed app is in front, Paper pauses. It resumes automatically when you switch to another app."))
                .font(.rmSecondary).foregroundColor(.rmTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func appRow(_ id: String) -> some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        // An app that is gone keeps its rule, named by its bundle ID, so it can still be removed.
        let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id + " · " + L("not installed")
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle))
                    .resizable().frame(width: 29, height: 29)
                    .accessibilityHidden(true)
                Text(name).font(.rmBody).foregroundColor(.rmTextPrimary)
                Spacer()
                Button { paper.exceptions.removeAll { $0 == id } } label: {
                    Image(systemName: "minus").font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextSecondary)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: L("Remove %@"), name))
            }
            .padding(.horizontal, RMSpacing.card).frame(height: 46)
            .opacity(paper.exceptionsOn ? 1 : 0.5)
            Rectangle().fill(Color.rmDivider).frame(height: 1).padding(.horizontal, RMSpacing.card)
        }
    }

    /// Installed apps, one rule per bundle ID; RetroMac itself is never one.
    private func addApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, id != Bundle.main.bundleIdentifier { paper.addException(id) }
        }
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16 & 0xff) / 255, green: Double(rgb >> 8 & 0xff) / 255, blue: Double(rgb & 0xff) / 255)
    }
}
