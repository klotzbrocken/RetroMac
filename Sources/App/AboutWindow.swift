import Sparkle
import SwiftUI

/// Live view of the captured diagnostics log with Copy / Save (About → Diagnostics).
struct DiagnosticsSectionView: View {
    @State private var text = DiagnosticsLog.shared.snapshot()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                Text(text.isEmpty ? L("No log yet.") : text)
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
            .frame(height: 170)
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))

            HStack {
                Button("Refresh") { text = DiagnosticsLog.shared.snapshot() }
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(DiagnosticsLog.shared.fullReport(), forType: .string)
                }
                Button("Save\u{2026}") { saveReport() }
                Spacer()
            }
            .font(.caption)
        }
        .onReceive(NotificationCenter.default.publisher(for: DiagnosticsLog.didChange)) { _ in
            text = DiagnosticsLog.shared.snapshot()
        }
    }

    private func saveReport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "RetroMac-diagnostics.txt"
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { resp in
            guard resp == .OK, let url = panel.url else { return }
            do { try DiagnosticsLog.shared.fullReport().write(to: url, atomically: true, encoding: .utf8) }
            catch { NSAlert(error: error).runModal() }   // nobody should send support a file that isn't there
        }
    }
}

struct AboutTab: View {
    @ObservedObject private var license = LicenseManager.shared
    @ObservedObject private var settings = AppSettings.shared
    @State private var keyInput: String = ""
    @State private var activationMessage: String?
    @State private var activationSuccess: Bool?
    @State private var autoCheck: Bool
    @State private var betas = UpdateChannels.wantsBetas
    private let updater: SPUUpdater

    init(updater: SPUUpdater) {
        self.updater = updater
        _autoCheck = State(initialValue: updater.automaticallyChecksForUpdates)
    }

    private let shaderCredits: [(name: String, author: String, license: String)] = [
        ("zfast-crt", "Greg Hogan", "GPL-2.0"),
        ("crt-lottes", "Timothy Lottes", "MIT"),
        ("crt-geom", "cgwg / Themaister", "GPL-2.0"),
        ("crt-royale-lite", "TroggleMonkey", "GPL-2.0"),
        ("crt-hyllian-glow", "Hyllian", "MIT"),
        ("crt-gdv-mini-ultra", "Guest.r", "GPL-2.0"),
        ("newpixie-crt", "NewPixie / Shadertoy community", "CC BY-NC-SA 3.0"),
        ("trinitron-tv", "Inspired by Sony Trinitron CRTs", "Original"),
        ("vcr-tracking", "Inspired by VHS aesthetics", "Original"),
        ("cinema-film", "Inspired by analog film processing", "Original"),
        ("joel-gdv-ntsc", "Joel (Special Thanks)", "Contributed"),
        ("retro-crisis", "Retro Crisis (inspired) — Guest.r, crt-guest-advanced-ntsc", "GPL-2.0"),
        ("NLO VHS SP", "NTSC comb-demod + parameters from an ntsc-rs stock preset (valadaptive) — reference only", "MIT / Apache-2.0"),
        ("crt-easymode", "EasyMode CRT (inspired) — Duimon / RetroArch slang-shaders", "GPL-2.0"),
        ("CRT Beam Simulator", "Blur Busters CRT Beam Simulator — Mark Rejhon & Timothy Lottes; ShaderBeam adaptation by mausimus", "MIT"),
    ]

    var body: some View {
        ScrollView {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            Image(nsImage: Self.appIcon)
                                .resizable()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: .black.opacity(0.2), radius: 3, y: 1).accessibilityHidden(true)

                            Text("RetroMac")
                                .font(.title2)
                                .fontWeight(.bold)

                            Text("Real-time retro shader overlay for macOS")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Text("Version \(appVersion)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 8)
                }

                Section("Software Updates") {
                    HStack {
                        Button("Check for Updates…") { updater.checkForUpdates() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!updater.canCheckForUpdates)
                        Spacer()
                        if let last = updater.lastUpdateCheckDate {
                            Text("Last checked \(last.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Automatically check for updates", isOn: $autoCheck)
                        .onChange(of: autoCheck) { updater.automaticallyChecksForUpdates = $0 }
                    Toggle("Include beta versions", isOn: $betas)
                        .onChange(of: betas) { UpdateChannels.wantsBetas = $0 }
                    if betas {
                        Text("Betas come first and may still have rough edges. Turn this off to stay on the released versions; the next release replaces the beta.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Developer") {
                    LabeledContent("Developer", value: "Maik Klotz")
                    LabeledContent("Website") {
                        Link("klotzbrocken.de", destination: URL(string: "https://www.klotzbrocken.de")!)
                    }
                    LabeledContent("Contact") {
                        Link("info@klotzbrocken.de", destination: URL(string: "mailto:info@klotzbrocken.de")!)
                    }
                    Text("Questions? Write me an email!")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LabeledContent("Like RetroMac?") {
                        Link("\u{2605} Star it on GitHub", destination: URL(string: "https://github.com/klotzbrocken/RetroMac")!)
                    }
                }

                // MARK: - License (between Developer and Shader Credits)
                Section("License") {
                    HStack {
                        Image(systemName: license.isLicensed ? "checkmark.seal.fill" : "sparkles")
                            .font(.system(size: 20))
                            .foregroundStyle(license.isLicensed ? .green : .orange).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(license.isLicensed ? LicenseManager.unlockedTitle : L("Basic Edition"))
                                .font(.caption)
                                .fontWeight(.medium)
                            Text(license.isLicensed ? L("Thank you for supporting RetroMac!") : LicenseManager.unlockSummary)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    if !license.isLicensed {
                        TextField("License Key", text: $keyInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.caption, design: .monospaced))

                        HStack {
                            Button(L(license.isValidating ? "Validating..." : "Activate")) {
                                activateKey()
                            }
                            .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty || license.isValidating)
                            .font(.caption)

                            Spacer()

                            if let msg = activationMessage {
                                Text(msg)
                                    .font(.caption2)
                                    .foregroundStyle(activationSuccess == true ? .green : .red)
                            }
                        }

                        Link("Get All Presets on Gumroad", destination: URL(string: LicenseManager.purchaseURL)!)
                            .font(.caption)

                        Link("Buy me a coffee on Ko-fi", destination: URL(string: LicenseManager.kofiURL)!)
                            .font(.caption)
                    } else {
                        if !license.licenseEmail.isEmpty {
                            LabeledContent("Email") {
                                Text(license.licenseEmail)
                                    .font(.caption)
                            }
                        }
                        LabeledContent("Key") {
                            Text(maskedKey)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Button("Deactivate License") {
                            license.deactivate()
                            keyInput = ""
                            activationMessage = nil
                            activationSuccess = nil
                        }
                        .font(.caption)
                        .foregroundStyle(.red)
                    }
                }

                Section("Shader Credits") {
                    Text("Shader presets are original Metal implementations inspired by the following open-source projects from the libretro / RetroArch community:")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(shaderCredits, id: \.name) { credit in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(credit.name)
                                    .font(.caption)
                                    .fontWeight(.medium)
                                Text(credit.author)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(credit.license)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.primary.opacity(0.06))
                                )
                        }
                    }

                    Link("libretro/glsl-shaders on GitHub",
                         destination: URL(string: "https://github.com/libretro/glsl-shaders")!)
                        .font(.caption)
                }

                Section("Privacy & Offline") {
                    Text("RetroMac works fully offline — every theme (dock, wallpaper, menu bar, icons, window chrome) is bundled and rendered locally; no constant internet connection is required. The network is only used for a few optional extras: the classic in-window web apps in the Windows themes (loaded on demand; the Hover! game is the one that ships bundled and needs no network), the retro TV browser, the Dashboard weather widget (only once you pick a city), the desktop \u{201C}sheep\u{201D} pet sprites (fetched once, then cached), and checking for app updates. RetroMac does not track you or send personal data.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Theme Disclaimer") {
                    Text("Theme icons and wallpapers depicting macOS and Windows interfaces, and Remote Play\u{2019}s TV sets with the Apple logo and the look of Apple\u{2019}s machines, are trademarks and copyrighted material of Apple Inc. and Microsoft Corporation respectively. All rights stay with Apple, Microsoft and the other owners named in LEGAL.md. They are included to recreate the look and feel of classic operating systems, and no ownership of them is claimed. RetroMac is not affiliated with, sponsored by, or endorsed by Apple or Microsoft.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Screensaver Credits") {
                    Text("3D Pipes, 3D FlowerBox, Starfield Simulation, 3D Maze and 3D Text are retro-screensavers by Adrian Herskind (github.com/AdrianJHerskind/retro-screensavers), MIT License, Copyright \u{00A9} 2026 Adrian Herskind. The licence travels inside each .saver.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Floppy Drive Credits") {
                    Text("The drive\u{2019}s sounds are edited from freesound.org recordings (excerpt, spectral resynthesis, background lowered, fades, level). Reading: \u{201C}Floppy disk drive - read\u{201D} by MrAuralization (freesound.org/people/MrAuralization/sounds/259292), CC BY 4.0 (creativecommons.org/licenses/by/4.0). Inserting: \u{201C}Floppy Disk Insert\u{201D} by JoBot__, ejecting by button: \u{201C}floppy_eject.ogg\u{201D} by asiekierka, the Mac\u{2019}s eject: \u{201C}MacPlus - Insert & Reject Disk\u{201D} recorded by Wesley Moyer, published by SieuAmThanh, all CC0.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("File Window Credits") {
                    Text("The file operations of the Finder, the drawers and the Explorer (copy without overwriting, replace into the Trash, undo), the Run dialog\u{2019}s way of finding what you typed and Notepad\u{2019}s text files are adapted from retro98 by matheushchaves (github.com/matheushchaves/retro98), MIT License, Copyright \u{00A9} 2026 matheushchaves.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Halloween Theme Credits") {
                    Text("The Halloween theme\u{2019}s wallpapers were generated with Google Gemini. The knife pointer is Maik\u{2019}s own; the pumpkin in the menu bar is macOS\u{2019}s emoji. The Halloween films and their characters belong to their respective owners; the theme is an unofficial fan-made tribute, and RetroMac is not affiliated with, sponsored by, or endorsed by them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("DOOM Theme Credits") {
                    Text("DOOM® and DOOM® II are trademarks of id Software LLC, a ZeniMax Media company. The “Maiks Favourite II” theme uses DOOM character sprites (Doom Slayer, Lost Soul) and is an unofficial fan-made tribute. No ownership of the DOOM name or artwork is claimed. RetroMac is not affiliated with, sponsored by, or endorsed by id Software, Bethesda Softworks, or ZeniMax Media.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Doom Slayer (8-Bit) custom sprite sheet via The Spriters Resource / DOOM Customs.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Lost Soul sprites ripped by Dolphman. Original artwork © id Software / Bethesda.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Amiga Workbench Theme Credits") {
                    Text("Wallpapers from amiga-look.org, freeware: \u{201C}Amiga Abstract Wallpaper Full HD\u{201D} by djnick (deetronic, www.djnick.rs), and \u{201C}Pairing joysticks\u{201D} by Andreas Argirakis (andreas.blazer.nu).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Link("amiga-look.org · Amiga Abstract Wallpaper",
                         destination: URL(string: "https://www.amiga-look.org/artwork/amiga-abstract-wallpaper-full-hd-1920x1080-djnick-deetronic-wwwdjnickrs")!)
                        .font(.caption)
                    Link("amiga-look.org · Pairing joysticks",
                         destination: URL(string: "https://www.amiga-look.org/artwork/pairing-joysticks")!)
                        .font(.caption)
                    Text("Mouse pointers: lvl.pointers_AOS4 by levellord, CC BY-SA 4.0, enlarged for Retina.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Link("amiga-look.org · lvl.pointers_AOS4",
                         destination: URL(string: "https://www.amiga-look.org/node/782")!)
                        .font(.caption)
                    Text("Type: DejaVu Sans (Bitstream Vera licence). AmigaOS is a trademark of Hyperion Entertainment; the theme is an unofficial tribute, its own artwork drawn for RetroMac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Futurama Theme Credits") {
                    Text("Futurama™ is a registered trademark of Twentieth Century Fox Film Corporation (20th Television, a division of The Walt Disney Company). The “Futurama” theme is an unofficial fan-made homage that celebrates the show’s look and feel. RetroMac is not affiliated with, sponsored by, or endorsed by The Walt Disney Company, 20th Television, Matt Groening, or any rights holder, and no ownership of the Futurama name or artwork is claimed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Resources") {
                    Link("paulsmith/classic-mac-patterns · thomasareed/Classic-Mac-icons · danmorgandesigns/classic-mac-elements",
                         destination: URL(string: "https://github.com/thomasareed/Classic-Mac-icons")!)
                        .font(.caption)
                    Text("Mac OS 6 theme: desktop patterns, 1-bit icons and classic fonts from these open GitHub collections.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Mac OS 6 / 9 widget title bars reference the community “Mac OS 9 UI Kit” (Figma).")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("siddhartha77/os9", destination: URL(string: "https://github.com/siddhartha77/os9")!)
                        .font(.caption)
                    Text("Mac OS 9 theme: Platinum desktop, folder, drive, trash and document icons reconstructed by the os9.ca project. Original Platinum artwork © Apple Computer, Inc.; used for an unofficial retro tribute, with no ownership claimed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("jcherven/BeOS-r5-Icons on GitHub",
                         destination: URL(string: "https://github.com/jcherven/BeOS-r5-Icons")!)
                        .font(.caption)
                    Text("BeOS theme icons by Josh Cherven.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("hurtz/platter on GitHub",
                         destination: URL(string: "https://github.com/hurtz/platter")!)
                        .font(.caption)
                    Text("Sounds: the virtual drive is Platter's DriveSynth by Jason O'Connell (MIT).")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("marchmountain/Windows-XP-Icon-Pack on GitHub",
                         destination: URL(string: "https://github.com/marchmountain/-Windows-XP-High-Resolution-Icon-Pack")!)
                        .font(.caption)
                    Text("Windows XP theme icons.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("kfh83/ExplorerEx on GitHub",
                         destination: URL(string: "https://github.com/kfh83/ExplorerEx")!)
                        .font(.caption)
                    Text("Windows XP Luna Blue theme reference.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("mRB0/many-windows-3.1-icons-in-png-format on GitHub",
                         destination: URL(string: "https://github.com/mRB0/many-windows-3.1-icons-in-png-format")!)
                        .font(.caption)
                    Text("Windows 3.1 Program Manager icons.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("int10h.org — The Ultimate Oldschool PC Font Pack",
                         destination: URL(string: "https://int10h.org/oldschool-pc-fonts/")!)
                        .font(.caption)
                    Text("Retro Crashes draws its Windows 9x blue screen in the real VGA text mode, so it uses the real VGA font: Px437 IBM VGA 9x16 by VileR, CC BY-SA 4.0, bundled unmodified. Notepad writes in its sibling PxPlus IBM VGA 8x16 under Windows 95 to 2000, the same licence. Full licences in the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("mdomlop/retrosmart-x11-cursors on GitHub",
                         destination: URL(string: "https://github.com/mdomlop/retrosmart-x11-cursors")!)
                        .font(.caption)
                    Text("Windows 3.1 theme cursors: “retrosmart” X11 cursor theme by Manuel Domínguez López (mdomlop), GPL-3.0 — converted to the macOS cursor format. Full licence bundled in the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("The Macintosh system-error bomb in Retro Crashes was traced from a screenshot of the original System error alert. Original artwork © Apple Computer, Inc.; used here for an unofficial retro tribute, with no ownership claimed, on the same basis as the cursors below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Apple System 6 & 9 theme cursors reconstructed from the classic Mac OS System 7.0.1 and Mac OS 9.2.1 CURS resources (arrow, I-beam, crosshair, wristwatch, the animated Mac OS 9 spinner, HyperCard finger). Original cursor artwork © Apple Computer, Inc.; used here for an unofficial retro tribute, with no ownership claimed. RetroMac is not affiliated with, sponsored by, or endorsed by Apple.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("na0miluv/modernXP-cursor-theme on GitHub",
                         destination: URL(string: "https://github.com/na0miluv/modernXP-cursor-theme")!)
                        .font(.caption)
                    Text("Windows XP theme cursors: “modernXP” — a GPL-3.0 pixel-perfect recreation of the Windows XP cursor set by na0miluv, converted to the macOS cursor format (size selectable in Settings). Full licence bundled in the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("rann01/IRIX-tiles on GitHub",
                         destination: URL(string: "https://github.com/rann01/IRIX-tiles")!)
                        .font(.caption)
                    Text("SGI IRIX desktop wallpaper tiles.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("SGI IRIX icon pack by darkdoomer (DeviantArt)",
                         destination: URL(string: "https://www.deviantart.com/darkdoomer")!)
                        .font(.caption)
                    Text("SGI IRIX theme application icons.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("trunkmaster/nextspace on GitHub",
                         destination: URL(string: "https://github.com/trunkmaster/nextspace")!)
                        .font(.caption)
                    Text("NeXTSTEP theme icons (home, folders, recycler, tile, printer) from the NEXTSPACE theme, licensed GPL-3.0. The NeXT logo is not used.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Web Apps & Desktop Extras") {
                    Link("Bored-Entertainment/98.js on GitHub",
                         destination: URL(string: "https://github.com/Bored-Entertainment/98.js")!)
                        .font(.caption)
                    Text("Classic Windows apps & screensavers (Internet Explorer, Notepad, Paint, Minesweeper, Solitaire, 3D Pipes, FlowerBox) used in the Windows XP & 98 themes — loaded at runtime, nothing bundled.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("Adrianotiger/desktopPet on GitHub",
                         destination: URL(string: "https://github.com/Adrianotiger/desktopPet")!)
                        .font(.caption)
                    Text("eSheep desktop pet (GPL) — original sprite artwork fetched & cached at runtime for sheep.exe on the Windows themes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("nestoris/Win98SE on GitHub",
                         destination: URL(string: "https://github.com/nestoris/Win98SE")!)
                        .font(.caption)
                    Text("Windows 98 SE start-menu and desktop icons (also used by the Windows Me theme).")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("trapd00r/win95-winxp_icons on GitHub",
                         destination: URL(string: "https://github.com/trapd00r/win95-winxp_icons")!)
                        .font(.caption)
                    Text("Windows 95 shell/desktop icons used by the Windows 95 theme.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Windows 95 “Clouds” wallpaper: remastered by ZaDarkSide0, licensed under CC BY-NC-SA 3.0.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Windows NT 4.0 wallpaper: a modern redraw of NT’s start-up artwork (author not known to us), its typing errors corrected, centred on teal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("xb-16/BIOS-Emulator-Web-Interface on GitHub",
                         destination: URL(string: "https://github.com/xb-16/BIOS-Emulator-Web-Interface")!)
                        .font(.caption)
                    Text("The idea of a BIOS setup you can walk through, for Boot Phases. RetroMac’s BIOS is its own reconstruction; no code from it is used.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("ncot.uk: Let’s recreate a 90s PC BIOS boot screen",
                         destination: URL(string: "https://ncot.uk/projects/dosdev/lets-recreate-a-90s-pc-bios-boot-screen/")!)
                        .font(.caption)
                    Text("How the Award POST is laid out in text mode and how its Energy Star mark was drawn.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("Hover! — the Microsoft HTML5 remake",
                         destination: URL(string: "http://hover.ie/")!)
                        .font(.caption)
                    Text("Hover! © 1995, 2013 Microsoft Corporation. The HTML5 remake is bundled with the Windows 95 theme\u{2019}s Fun Stuff CD-ROM and runs entirely offline. Included as an unofficial fan tribute, with no ownership claimed; RetroMac is not affiliated with, sponsored by, or endorsed by Microsoft.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("three.js on GitHub",
                         destination: URL(string: "https://github.com/mrdoob/three.js")!)
                        .font(.caption)
                    Text("three.js r61 (MIT) and jQuery 1.10.2 (MIT) — 3D and DOM libraries bundled inside the Hover! game.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("Open-Meteo",
                         destination: URL(string: "https://open-meteo.com")!)
                        .font(.caption)
                    Text("Weather data for the Dashboard widget, published under CC BY 4.0 and used through Open-Meteo’s free API tier. No account or API key, and nothing is requested until you choose a city.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("RoyCurtis/Flurry-WebGL on GitHub",
                         destination: URL(string: "https://github.com/RoyCurtis/Flurry-WebGL")!)
                        .font(.caption)
                    Text("Flurry screensaver (MIT) \u{2014} Roy Adrian Curtis' WebGL port of Calum Robinson's original, used with his permission. Bundled for the Mac OS X, Snow Leopard and Mountain Lion themes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("robertventurini/FlyingToasters on GitHub",
                         destination: URL(string: "https://github.com/robertventurini/FlyingToasters")!)
                        .font(.caption)
                    Text("After Dark “Flying Toasters” artwork (MIT) — basis for the Mac OS 9 screensaver.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("mrdoob/three.js on GitHub",
                         destination: URL(string: "https://github.com/mrdoob/three.js")!)
                        .font(.caption)
                    Text("three.js (MIT) by mrdoob & contributors — bundled to render the “3D Pipes” screensaver.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("jjuran/metamage_1 on GitHub",
                         destination: URL(string: "https://github.com/jjuran/metamage_1")!)
                        .font(.caption)
                    Text("The Nyanochrome cat and Tic-Tac-Toe desktop widgets (Mac OS 6 & 9 themes) are ports of Josh Juran's metamage_1 apps (AGPL-3.0).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Bundled Game & Libraries") {
                    Link("ebuc99/pacman on GitHub",
                         destination: URL(string: "https://github.com/ebuc99/pacman")!)
                        .font(.caption)
                    Text("Pac-Man clone (GPLv2) — bundled & built from source as the default game.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("libsdl-org/SDL on GitHub",
                         destination: URL(string: "https://github.com/libsdl-org/SDL")!)
                        .font(.caption)
                    Text("SDL2 — render/input layer for the bundled Pac-Man.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("Wargus/stratagus on GitHub",
                         destination: URL(string: "https://github.com/Wargus/stratagus")!)
                        .font(.caption)
                    Link("Wargus/war1gus on GitHub",
                         destination: URL(string: "https://github.com/Wargus/war1gus")!)
                        .font(.caption)
                    Text("Stratagus real-time-strategy engine with the War1gus (Warcraft I) and Wargus (Warcraft II) data mods (GPLv2) — bundled so the games run from your own original data.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Link("sparkle-project/Sparkle on GitHub",
                         destination: URL(string: "https://github.com/sparkle-project/Sparkle")!)
                        .font(.caption)
                    Text("Sparkle — secure automatic app updates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Game Engines (user-installed)") {
                    Link("ZDoom/gzdoom on GitHub",
                         destination: URL(string: "https://github.com/ZDoom/gzdoom")!)
                        .font(.caption)
                    Link("ZDoom/Raze on GitHub",
                         destination: URL(string: "https://github.com/ZDoom/Raze")!)
                        .font(.caption)
                    Link("Novum/vkQuake on GitHub",
                         destination: URL(string: "https://github.com/Novum/vkQuake")!)
                        .font(.caption)
                    Text("Optional external engines RetroMac can launch with CRT shaders.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Shareware Episodes") {
                    Text("RetroHub can fetch the free episodes their publishers released for copying: Doom (Knee-Deep in the Dead) and Heretic (The City of the Damned) from id Software and Raven, Duke Nukem 3D (L.A. Meltdown) and Shadow Warrior from 3D Realms and Apogee, Quake (Dimension of the Doomed) from id Software, and the official Quake II 3.14 demo. Each is distributed under the shareware licence that ships beside it, which permits copying without charge; the trademarks remain their owners\u{2019}. RetroMac does not distribute the full commercial versions of these games and is not affiliated with, sponsored by, or endorsed by their publishers.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Link("id Software file archive (Quake II demo)",
                         destination: URL(string: "https://ftp.gwdg.de/pub/misc/ftp.idsoftware.com/idstuff/")!)
                        .font(.caption)
                }

                Section("Open Source") {
                    Text("RetroMac uses these Apple frameworks: Metal, MetalKit, ScreenCaptureKit, AVKit, WebKit, AppKit, SwiftUI — plus Sparkle (updates) and a bundled Pac-Man built on SDL2 (see above).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Diagnostics") {
                    Text("Captures the app's console output (display matching, screen-capture errors, dock, etc.). Reproduce a problem, then Copy or Save the report and send it over.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle("Debug logging", isOn: $settings.debugLogging)
                    Text("Adds detailed lines to this log, such as every time the retro dock shows or hides and why. Off unless you are tracking down a problem.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    DiagnosticsSectionView()
                }

                Section {
                    HStack {
                        Spacer()
                        Text("\u{00A9} 2025 \u{2013} 2026 Maik Klotz. All rights reserved.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(.top, 8)
        .onAppear {
            if keyInput.isEmpty && !license.licenseKey.isEmpty {
                keyInput = license.licenseKey
            }
        }
    }

    private static var appIcon: NSImage {
        if let path = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
           let icon = NSImage(contentsOfFile: path) {
            return icon
        }
        return NSApp.applicationIconImage
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var maskedKey: String {
        let key = license.licenseKey
        if key.count > 8 {
            return String(key.prefix(4)) + "..." + String(key.suffix(4))
        }
        return key
    }

    private func activateKey() {
        activationMessage = nil
        activationSuccess = nil

        license.activate(key: keyInput) { success, error in
            activationSuccess = success
            if success {
                activationMessage = L("All presets unlocked!")
            } else {
                activationMessage = error ?? L("Activation failed")
            }
        }
    }

}
