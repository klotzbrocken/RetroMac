import SwiftUI
import ScreenCaptureKit

/// Pages that can appear in the unified welcome flow.
enum WelcomePage: Equatable {
    case whatsNew
    case getMore
    case setupScreenRecording
    case setupAccessibility
    case coffee

    /// One size for every page here, taken from What's New because that is the tallest and the
    /// least willing to shrink. The Setup Assistant shares the width but is shorter
    /// (`SetupWizardView.windowHeight`): its pages are lists of switches, and at 700 points
    /// most of them were empty.
    static let windowWidth: CGFloat = 460
    static let windowHeight: CGFloat = 700

    var preferredHeight: CGFloat { Self.windowHeight }
}

/// One window, multiple pages: What's New → Setup → Coffee/Unlock, shown conditionally.
struct WelcomeFlowView: View {
    let pages: [WelcomePage]
    let onFinish: (_ coffeeAcknowledged: Bool) -> Void

    @State private var index = 0
    @State private var screenRecordingGranted = false
    @State private var accessibilityGranted = false
    @State private var coffeeAck = false
    @State private var keyInput = ""
    @State private var activationMessage: String?
    @State private var activationSuccess: Bool?
    @ObservedObject private var license = LicenseManager.shared

    private var page: WelcomePage { pages.indices.contains(index) ? pages[index] : .coffee }
    private var isLast: Bool { index >= pages.count - 1 }

    /// Grow/shrink the window to the current page, keeping its top edge put — resizing from
    /// the bottom-left origin would otherwise make the window appear to jump up the screen.
    private func resizeWindowForPage() {
        guard let win = NSApp.windows.first(where: { $0.title == WelcomeFlowWindowController.windowTitle })
        else { return }
        let target = page.preferredHeight
        var frame = win.frame
        let newFrame = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 460, height: target))
        guard abs(frame.height - newFrame.height) > 0.5 else { return }
        frame.origin.y += frame.height - newFrame.height
        frame.size.height = newFrame.height
        win.setFrame(frame, display: true, animate: true)
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case .whatsNew: whatsNewPage
                case .setupScreenRecording: screenRecordingPage
                case .setupAccessibility: accessibilityPage
                // Like the coffee page: the shared view carries no margin of its own, the
                // Setup Assistant pads it and this window has to as well.
                case .getMore: ScrollView { GetMoreView().padding(20) }
                case .coffee: coffeePage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            navBar
        }
        // Per page, not one size for all: What's New is a long list, the setup pages are a
        // couple of paragraphs and a button. Sizing everything to the tallest left the short
        // ones mostly empty. The ScrollViews stay as a safety net for short screens.
        .frame(width: 460, height: page.preferredHeight)
        // The hosting view can't resize its window on its own, so carry the height over
        // whenever the page changes.
        .onChange(of: index) { _ in resizeWindowForPage() }
    }

    // MARK: - Nav

    private var navBar: some View {
        HStack {
            if index > 0 {
                Button("Back") { index -= 1 }
                    .buttonStyle(RMDefaultButtonStyleSafe())
            }
            Spacer()
            // Page indicator dots
            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { i in
                    Circle().fill(i == index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 6, height: 6)
                }
            }
            Spacer()
            Button(L(isLast ? "Done" : "Next")) { advance() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func advance() {
        if isLast { finish() } else { index += 1 }
    }

    private func finish() {
        onFinish(coffeeAck)
        NSApp.keyWindow?.close()
    }

    // MARK: - What's New

    private var whatsNewPage: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 40)).foregroundStyle(.yellow).padding(.top, 24)
                Text("What's New in RetroMac \(whatsNewVersion)").font(.title2.bold())
                Text("A gaming PC from 1999, Aero Glass in sixteen colours, and one page that dresses it all")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(.horizontal, 24).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    feature("gamecontroller.fill", .green, "Windows Gaming PC 99",
                            "Windows 98 SE as it stood under many desks in December 1999, with the games and tools of the time on the desktop. Click through Norton Utilities, Nero and GameSpy 3D. Enter the PC you had, and SiSoft Sandra, Norton Utilities and Regedit report it.")
                    feature("square.on.square.fill", .cyan, "Aero Glass, in your colour",
                            "Windows 7 in sixteen glass colours, Vista in eight, with transparency, intensity and a colour mixer. Or go Basic. Windows XP gets Luna in blue, olive green and silver.")
                    feature("menubar.dock.rectangle.badge.record", .blue, "Windows 7, overhauled",
                            "The Superbar with live previews and jump lists, 7\u{2019}s own Start menu and an Explorer that opens on Libraries. Now the glass tints the taskbar and Start menu too, and the tray shows your Mac\u{2019}s network and battery.")
                    feature("paintpalette.fill", .orange, "Complete the look",
                            "One page for everything a theme changes: desktop, dock, windows, startup and extras. A small desktop shows each choice, and nothing happens until you press Apply.")
                    feature("moon.fill", .indigo, "Aqua after dark",
                            "Mac OS X 10.0, Snow Leopard and Mavericks in dark versions they never had. Light, Dark or Follow System.")
                    feature("menubar.rectangle", .gray, "Menu bars of their own",
                            "System 6, System 7.1, Copland, Mac OS 9 and Mac OS X draw their era\u{2019}s menu bar, with the front app\u{2019}s real menus in it.")
                    feature("dock.rectangle", .purple, "Docks that behave like Mac OS X",
                            "Drag an icon off and it goes in a puff of smoke. Drop a file on an app and it opens there.")

                    sectionHeader("Also new")

                    feature("opticaldisc.fill", .red, "Six more games",
                            "Half-Life, Diablo, Monkey Island, X-Wing Alliance, Tiberian Sun and StarCraft in the Games tab; most need your own copy.")
                    feature("square.grid.2x2.fill", .teal, "More apps in RetroHub",
                            "Nimble Commander, twinc and DOpusMac in the Apps tab, and Ferramp as the Winamp of the Windows themes.")
                    feature("leaf.fill", .green, "Shaders that rest",
                            "Shaders without motion of their own rest while the picture stands still.")

                    sectionHeader("Also in 3.2.1")

                    feature("macwindow.on.rectangle", .cyan, "Windows Vista, all of a piece",
                            "Computer, Documents and every folder open in the Aero Explorer, and Media Player and Notepad wear the same caption as the program windows.")
                    feature("folder.fill", .gray, "Snow Leopard as 10.6.8",
                            "10.6\u{2019}s Apple menu, Applications, Documents and Downloads as stacks with fan, grid and list, and a Finder of its own for Macintosh HD.")
                    feature("cube.fill", .brown, "NeXTSTEP works like 3.3\u{2019}s Workspace",
                            "The Dock, a File Viewer on real folders, Librarian, NeXT\u{2019}s window order and today\u{2019}s programs drawn in NeXT\u{2019}s paper, metal and wood.")
                    feature("mountain.2.fill", .orange, "Mountain Lion speaks for 10.8.5",
                            "About This Mac says Version 10.8.5 with this Mac\u{2019}s hardware, and windows wear the lighter title bar of 10.7 to 10.9.")
                    feature("rectangle.bottomthird.inset.filled", .red, "OS/2 Warp 4 with its WarpCenter",
                            "The WarpCenter along the bottom, the desktop objects and Presentation Manager\u{2019}s title bars on windows and widgets.")
                    feature("b.circle.fill", .yellow, "BeOS R5\u{2019}s Deskbar and Be menu",
                            "The Deskbar at the bottom left with tray and blackboard, the Be menu with Find, Recent Applications and every installed app.")
                    feature("w.square.fill", .teal, "Windows 3.1 and IRIX 6.5",
                            "Windows 3.1 gets its Task List, a Program Manager that reaches every program and icons for today\u{2019}s apps; IRIX gets the Toolchest at the top left.")

                    sectionHeader("Also in 3.2")

                    feature("apple.logo", .gray, "Apple Rhapsody DR2",
                            "The 1998 developer release between NeXTSTEP and Mac OS X: Platinum windows, the Workspace Manager\u{2019}s menu bar and its own Apple menu, the Applications column and the About panel.")
                    feature("macwindow", .blue, "Windows \u{201C}Longhorn\u{201D} 4051",
                            "The 2003 preview of what became Vista: the Slate glass, the sidebar with its tiles and an Explorer of its own.")
                    feature("opticaldiscdrive.fill", .teal, "Atari TOS 4.04, finished",
                            "The Falcon\u{2019}s GEM desktop at twice its size, APPS, SYSTEM and TRASH, GEM\u{2019}s own window gadgets on the widgets and its menu bar over other apps.")
                    feature("externaldrive.fill", .orange, "A floppy drive",
                            "Drive A: on Windows 3.1 to 2000, the Atari and System 6 and 7.1: label disks in the disk box, insert one, copy files onto it as 1.44 MB allow, and hear the drive. Windows 3.1 gets its File Manager.")
                    feature("printer.dotmatrix.fill", .purple, "A dot matrix printer (Premium)",
                            "RetroMac Dot Matrix stands in every Print dialog: whatever you print comes out struck by nine pins, band by band and with the sound, to save as a PDF or print on paper.")
                    feature("sparkles.tv.fill", .pink, "Six new shaders (Premium)",
                            "Water Damage, Broken LCD, CRT Damage, Broken CRT, CRT Mattias and the CRT Beam Simulator.")
                    feature("music.note.tv.fill", .indigo, "Streams on the desktop",
                            "Streams sit under My Music in the Start menu and play in the theme\u{2019}s own Media Player or QuickTime.")
                    feature("menubar.dock.rectangle", .cyan, "Windows 95 to NT 4.0 in one scale",
                            "Taskbar size Original, Standard or Large, with the Start menu and the desktop growing along. Windows that no longer fit wait behind a \u{00BB} button.")
                    feature("character.ja", .red, "\u{65E5}\u{672C}\u{8A9E}",
                            "RetroMac speaks Japanese: Settings \u{203A} General \u{203A} Language.")

                    sectionHeader("Also in 3.1")

                    feature("k.circle.fill", .blue, "KDE 1.0, Atari TOS and OS X Mavericks",
                            "Three desktops of their own: KDE\u{2019}s panel and K menu of 1998, the Falcon030\u{2019}s colour GEM desktop, and 10.9 of 2013 with the wave and the glass dock.")

                }.padding(.horizontal, 24).padding(.bottom, 12)
            }
            // Stars are how RetroMac gets into Homebrew and in front of new people.
            Link("Like RetroMac? \u{2605} Star it on GitHub", destination: URL(string: "https://github.com/klotzbrocken/RetroMac")!)
                .font(.callout).padding(.vertical, 8)
        }
    }

    private var whatsNewVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.3"
    }

    /// Divider between this release's entries and the ones carried over from the last, so anyone
    /// updating across two versions is still told what the one in between brought.
    private func sectionHeader(_ text: String) -> some View {
        HStack(spacing: 8) {
            Text(L(text)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 1)
        }
        .padding(.top, 2)
    }

    private func feature(_ icon: String, _ color: Color, _ title: String, _ desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(color).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(L(title)).font(.headline)
                Text(L(desc)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Setup pages

    private var screenRecordingPage: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "tv.and.mediabox").font(.system(size: 44)).foregroundStyle(.orange)
            Text("Welcome to RetroMac").font(.title2.bold())
            Text("To paint retro shader effects over your screen, RetroMac needs Screen Recording access. It reads the screen live — nothing is ever recorded or stored.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 32)
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }.padding(.top, 4)
            statusIndicator(granted: screenRecordingGranted)
            Spacer()
        }
        .padding()
        .onAppear { checkScreenRecording() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if !screenRecordingGranted { checkScreenRecording() }
        }
    }

    private var accessibilityPage: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "hand.raised.circle").font(.system(size: 36)).foregroundStyle(.blue)
            Text("Accessibility").font(.title3.bold())
            Text("Needed for global hotkeys and hiding the system dock/menu bar. Optional but recommended.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 32)
            HStack(spacing: 12) {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Check Permission") { accessibilityGranted = AXIsProcessTrusted() }
            }.padding(.top, 4)
            statusIndicator(granted: accessibilityGranted)
            Spacer()
        }.padding()
    }

    // MARK: - Coffee / Unlock

    private var coffeePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "heart.fill").font(.system(size: 40)).foregroundStyle(.pink)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep RetroMac free").font(.title2.bold())
                        // Not "no feature locks" any more — presets, Live Wallpaper and the
                        // Virtual Camera are gated, and claiming otherwise on the very page
                        // that sells the unlock was a bad look.
                        Text("No ads, no tracking. The core is free forever; a one-off unlock opens the rest and helps the developer keep improving the app.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if license.isLicensed {
                    Label("License active — everything unlocked", systemImage: "checkmark.seal.fill")
                        .font(.body).foregroundStyle(.green).padding(.vertical, 24)
                } else {
                    // Three benefits
                    HStack(spacing: 10) {
                        benefitCard("lock.fill", .blue, "No Tracking")
                        benefitCard("xmark.octagon.fill", .purple, "Ad-Free")
                        benefitCard("heart.fill", .pink, "100% Optional")
                    }

                    Divider()

                    Text("Choose your support").font(.headline)

                    supportRow(emoji: "☕️", title: "Tasty Coffee",
                               subtitle: "Treat the developer — thank you!",
                               chip: nil) { open(LicenseManager.kofiURL) }

                    supportRow(emoji: "🍕", title: "Buy a Pizza",
                               subtitle: LicenseManager.unlockSummary,
                               chip: "Unlock") { open(LicenseManager.purchaseURL) }

                    supportRow(emoji: "🙁", title: "None of these :-(",
                               subtitle: "Just start using RetroMac",
                               chip: nil) { finish() }

                    // The licence key. Its own card with a heading and a sentence of help: the
                    // bare field under the support rows was easy to miss, and a pasted key in a
                    // small system field was hard to see at all.
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill").font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.orange)
                            Text("Already have a licence key?").font(.headline)
                        }
                        Text("Paste the key from your purchase email here and click Activate. It looks like XXXXXXXX-XXXXXXXX-XXXXXXXX-XXXXXXXX.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            TextField("XXXXXXXX-XXXXXXXX-XXXXXXXX-XXXXXXXX", text: $keyInput)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(nsColor: .textBackgroundColor)))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.secondary.opacity(0.5), lineWidth: 1))
                            Button(license.isValidating ? "…" : L("Activate")) { activateKey() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.large)
                                .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty || license.isValidating)
                        }
                        if let msg = activationMessage {
                            Label(msg, systemImage: activationSuccess == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(activationSuccess == true ? .green : .red)
                        }
                        Toggle("I already chipped in (hide this next time)", isOn: $coffeeAck)
                            .toggleStyle(.checkbox).font(.caption)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.35), lineWidth: 1))
                    .padding(.top, 4)
                    .onAppear {
                        // A key that was entered before but never validated is worth showing
                        // again, the way the Settings tab does.
                        if keyInput.isEmpty && !license.licenseKey.isEmpty { keyInput = license.licenseKey }
                    }
                }
            }
            .padding(20)
        }
    }

    private func benefitCard(_ icon: String, _ tint: Color, _ label: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
            Text(L(label)).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    private func supportRow(emoji: String, title: String, subtitle: String,
                            chip: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(emoji).font(.system(size: 24))
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.10)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(title)).font(.headline)
                    Text(L(subtitle)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let chip = chip {
                    Text(L(chip)).font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.orange))
                } else {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.06)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func open(_ urlString: String) {
        if let u = URL(string: urlString) { NSWorkspace.shared.open(u) }
    }

    private func activateKey() {
        activationMessage = nil; activationSuccess = nil
        license.activate(key: keyInput) { success, error in
            activationSuccess = success
            activationMessage = success ? L("Unlocked — thank you!") : (error ?? L("Activation failed"))
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func statusIndicator(granted: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle").foregroundStyle(granted ? .green : .secondary)
            Text(L(granted ? "Granted" : "Not yet granted")).font(.caption).foregroundStyle(granted ? .primary : .secondary)
        }.padding(.top, 2)
    }

    private func checkScreenRecording() {
        Task {
            do { _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                 screenRecordingGranted = true }
            catch { screenRecordingGranted = false }
        }
    }
}

/// Fallback plain button style (avoids depending on the Settings design-system button).
private struct RMDefaultButtonStyleSafe: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 10).padding(.vertical, 4)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Controller

final class WelcomeFlowWindowController: NSObject, NSWindowDelegate {
    /// Also how the flow view finds this window to resize it per page.
    static let windowTitle = L("Welcome to RetroMac")
    private var window: NSWindow?

    /// RetroMac is an agent app with no menu bar, so Cmd+C/V/A don't reach text fields
    /// (e.g. the license-key field) unless a main menu with those key equivalents exists.
    /// Install a minimal Edit menu while this window is open; restore on close.

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// Compute the page set from current state and show if non-empty.
    func showIfNeeded() {
        let s = AppSettings.shared
        let lm = LicenseManager.shared
        let newVersion = !s.lastSeenVersion.isEmpty && s.lastSeenVersion != currentVersion
        let firstRun = s.lastSeenVersion.isEmpty
        let needSetup = !s.onboardingComplete
        if firstRun && needSetup { WindowsAppearance.seedNewInstall() }

        var pages: [WelcomePage] = []
        if newVersion || firstRun { pages.append(.whatsNew) }
        if needSetup { pages += [.setupScreenRecording, .setupAccessibility] }
        // What the unlock buys, before the page that asks for the money.
        if !LicenseManager.shared.isLicensed, newVersion || firstRun || needSetup {
            pages.append(.getMore)
        }
        // Coffee: always on setup/version events (if unlicensed); otherwise honor 30-day ack
        if !lm.isLicensed {
            if needSetup || newVersion || firstRun || lm.shouldShowCoffee { pages.append(.coffee) }
        }
        guard !pages.isEmpty else { return }
        present(pages: pages)
    }

    /// Open directly at the coffee / unlock page (e.g. when a locked preset is clicked).
    func showCoffee() {
        present(pages: [.coffee])
    }

    private func present(pages: [WelcomePage]) {
        let view = WelcomeFlowView(pages: pages) { coffeeAck in
            let s = AppSettings.shared
            s.onboardingComplete = true
            s.lastSeenVersion = self.currentVersion
            if coffeeAck { s.coffeeAckDate = Date() }
        }
        let hosting = NSHostingView(rootView: view)
        // The window must follow the page's height (see WelcomePage.preferredHeight) — a
        // fixed content rect would otherwise keep every page at the tallest one's size.
        let startHeight = (pages.first ?? .whatsNew).preferredHeight

        // Reuse an existing window but ALWAYS swap in the requested pages, so e.g.
        // clicking a locked feature reliably shows the coffee/unlock page even if the
        // window was already open on a different page.
        if let window = window {
            window.contentView = hosting
            window.setContentSize(NSSize(width: 460, height: startHeight))
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: startHeight),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = Self.windowTitle
        win.contentView = hosting
        win.center()
        win.level = .floating
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }

    func windowWillClose(_ notification: Notification) {
        // Closing via X still marks onboarding + version seen (matches old behavior)
        let s = AppSettings.shared
        s.onboardingComplete = true
        s.lastSeenVersion = currentVersion
        window = nil
    }
}
