import AppKit
import UniformTypeIdentifiers

/// A game of the Windows Gaming PC 99 that runs on a Mac port of its own: the app that plays it, the
/// files of the user's own copy it needs, and how the two come together. Quake and Quake II are
/// RetroHub's, StarCraft is Blizzard's own Mac version; `GamePorts` opens them all.
struct GamePort {
    let id: String
    let name: String
    let year: String
    let app: AppCatalog.App
    /// What the port checks for before it starts, below the game folder; any one of a group will do.
    let needs: [[String]]
    /// What to choose, in the setup and in the file dialog.
    let ask: String
    /// Where the port looks by itself, below ~/Library/Application Support: the files are copied
    /// there. Without one the folder stays where it is, is remembered and handed over at the start.
    var home: String? = nil
    /// What of the chosen folder belongs in `home`; nil takes all of it.
    var item: String? = nil
    var args: (String) -> [String] = { _ in [] }
    var shareware: Shareware? = nil

    struct Shareware { let file: String, url: URL, bytes: Int, sha256: String }

    private var key: String { "gamePort.\(id)" }
    var homeURL: URL? {
        home.map { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent($0) }
    }

    /// What `folder` lacks to be playable, as the port names it; empty when nothing.
    func missing(in folder: URL) -> [String] {
        // shortcut: names are compared as the disk does, so a copy on a case-sensitive disk needs the spelling used here.
        needs.filter { group in !group.contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) } }
            .map { $0.joined(separator: " / ") }
    }

    /// The game folder in what was picked: the folder, the one around it, or the one a file is in.
    func folder(in picked: URL) -> URL? {
        [picked, picked.deletingLastPathComponent()].first { missing(in: $0).isEmpty }
    }

    /// The folder the game starts from, when everything it needs is there.
    var gameFolder: URL? {
        let set = homeURL ?? UserDefaults.standard.string(forKey: key).map { URL(fileURLWithPath: $0) }
        guard let set else { return nil }
        if missing(in: set).isEmpty { return set }
        return shareware.flatMap { FileManager.default.fileExists(atPath: set.appendingPathComponent($0.file).path) ? set : nil }
    }
    var isReady: Bool { gameFolder != nil && AppCatalog.isInstalled(app) }

    /// Takes a complete folder; nothing that was set before is touched until then.
    func adopt(_ folder: URL) throws {
        guard let homeURL else { UserDefaults.standard.set(folder.path, forKey: key); return }
        if let item { try Self.merge(folder.appendingPathComponent(item), into: homeURL.appendingPathComponent(item)) }
        else { try Self.merge(folder, into: homeURL) }
    }

    /// Copies what is not there yet. Saved games and settings in `to` stay, and each file arrives
    /// whole or not at all. A link to a folder is left out: one that points upward would be copied
    /// into itself again and again.
    static func merge(_ from: URL, into to: URL) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: from.path, isDirectory: &isDir), isDir.boolValue {
            try fm.createDirectory(at: to, withIntermediateDirectories: true)
            for f in try fm.contentsOfDirectory(atPath: from.path) where f != ".DS_Store" {
                let file = from.appendingPathComponent(f)
                if (try? fm.destinationOfSymbolicLink(atPath: file.path)) != nil, fm.fileExists(atPath: file.path, isDirectory: &isDir), isDir.boolValue { continue }
                try merge(file, into: to.appendingPathComponent(f))
            }
        } else if !fm.fileExists(atPath: to.path) {
            try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            let new = to.deletingLastPathComponent().appendingPathComponent(".retromac-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: new) }
            try fm.copyItem(at: from, to: new)
            try fm.moveItem(at: new, to: to)
        }
    }
}

/// The games behind the Gaming PC's desktop links: a set-up one starts, any other opens its setup.
enum GamePorts {
    private static func app(_ id: String, _ name: String, _ bundleID: String, _ file: String, _ source: AppCatalog.Source, _ page: String,
                            unsigned: Bool = false, onlyArch: String? = nil, otherBundleID: String? = nil) -> AppCatalog.App {
        AppCatalog.App(id: id, name: name, author: "", blurb: "", bundleID: bundleID, appName: file, source: source,
                       page: URL(string: page)!, screenshot: URL(string: page)!, caveat: nil, onlyArch: onlyArch, unsigned: unsigned, otherBundleID: otherBundleID)
    }

    /// The ports, and what each of them asks for, as their projects document it (December 2026).
    static let all: [GamePort] = [
        GamePort(id: "halflife", name: "Half-Life", year: "1998",
                 app: app("xash3d", "Xash3D FWGS", "com.macsourceports.Xash3D-FWGS", "Xash3D-FWGS",
                          .direct(URL(string: "https://github.com/MacSourcePorts/MSPBuildSystem/releases/download/xash3d-fwgs_0.20-20261209/Xash3D-FWGS-0.20-20261209.dmg")!),
                          "https://www.macsourceports.com/game/halflife/"),
                 needs: [["valve/liblist.gam"], ["valve/pak0.pak", "valve/maps/c0a0.bsp"]],
                 ask: "Choose the folder of your own copy of Half-Life, the one with \u{201C}valve\u{201D} in it.",
                 home: "Xash3D FWGS", item: "valve"),
        GamePort(id: "diablo", name: "Diablo", year: "1997",
                 app: app("devilutionx", "DevilutionX", "com.diasurgical.devilutionx", "devilutionx",
                          .github(repo: "diasurgical/DevilutionX", asset: { $0 == "devilutionx-macos-universal.dmg" }),
                          "https://github.com/diasurgical/DevilutionX", unsigned: true),
                 needs: [["DIABDAT.MPQ"]],
                 ask: "Choose DIABDAT.MPQ from your own Diablo, on its CD or in the folder GOG installs, or the folder it is in.",
                 home: "diasurgical/devilution", item: "DIABDAT.MPQ",
                 shareware: .init(file: "spawn.mpq", url: URL(string: "https://github.com/diasurgical/devilutionx-assets/releases/download/v5/spawn.mpq")!,
                                  bytes: 25_448_219, sha256: "64427cd7c1ba904eaa2e0031c16a6b136d0ecef9abc888c5ff8344b459356e38")),
        GamePort(id: "comi", name: "The Curse of Monkey Island", year: "1997",
                 app: app("scummvm", "ScummVM", "org.scummvm.app", "ScummVM",
                          .direct(URL(string: "https://downloads.scummvm.org/frs/scummvm/2026.4.0/scummvm-2026.4.0-macosx.dmg")!),
                          "https://www.scummvm.org/", unsigned: true, otherBundleID: "org.scummvm.scummvm"),
                 needs: [["COMI.LA0"], ["COMI.LA1"], ["COMI.LA2"]]
                    + ["MUSDISK1.BUN", "MUSDISK2.BUN", "VOXDISK1.BUN", "VOXDISK2.BUN"].map { ["RESOURCE/\($0)", $0] },
                 ask: "Choose the folder of your own copy of The Curse of Monkey Island, with COMI.LA0, COMI.LA1, COMI.LA2 and the RESOURCE files of both CDs.",
                 args: { ["--path=\($0)", "scumm:comi"] }),
        GamePort(id: "xwa", name: "X-Wing Alliance", year: "1999",
                 app: app("openxwa", "OpenXWA", "org.openxwa.openxwa", "OpenXWA",
                          .github(repo: "elyosh/OpenXWA", asset: { $0.hasSuffix("macos-arm64-release.dmg") }),
                          "https://github.com/elyosh/OpenXWA", unsigned: true, onlyArch: "arm64"),
                 needs: ["RESDATA.TXT", "FLIGHTMODELS/SPACECRAFT0.LST", "MISSIONS/MISSION.LST", "MOVIES/PROLOGUE.SNM",
                         "MOVIES/BATTLE1.SNM", "WAVE/FRONTEND/B1M1/N010101.WAV"].map { [$0] },
                 ask: "Choose the folder X-Wing Alliance is installed in, from GOG, Steam or a copy of both CDs.",
                 args: { ["--game-data", $0] }),
        GamePort(id: "tiberiansun", name: "Command & Conquer: Tiberian Sun", year: "1999",
                 app: app("opents", "OpenTS", "com.macsourceports.OpenTS", "OpenTS",
                          .direct(URL(string: "https://github.com/MacSourcePorts/MSPBuildSystem/releases/download/OpenTS_0.2.0_20261202/OpenTS-0.2.0-20261202.dmg")!),
                          "https://www.macsourceports.com/game/cncts/"),
                 needs: [["TIBSUN.MIX"], ["MAPS01.MIX"], ["SCORES.MIX"], ["MOVIES01.MIX", "MOVIES02.MIX", "MOVIES03.MIX"], ["SIDECD01.MIX", "SIDECD02.MIX"]],
                 ask: "Choose the folder Tiberian Sun is installed in, the one with TIBSUN.MIX.",
                 home: "TiberianSun"),
    ]
    private static var busy = false

    /// A game's card in RetroHub, beside the ones of `InternetArchive.catalogue`.
    struct Card: Identifiable { let id, name, year, icon: String; let text: [String] }
    static var cards: [Card] {
        let icons = ["halflife": "half-life.png", "comi": "monkey-island.png", "xwa": "x-wing-alliance.png", "tiberiansun": "tiberian-sun.png"]
        return all.map { p in
            Card(id: p.id, name: p.name, year: p.year, icon: icons[p.id] ?? "\(p.id).png",
                 text: [String(format: L("%@ plays it, with the files of your own copy."), p.app.name), sharewareNote(p), AppCatalog.archNote(p.app).map { L($0) }].compactMap { $0 })
        } + [Card(id: "starcraft", name: "StarCraft", year: "1998", icon: "starcraft.png", text: [starCraftNote])]
    }
    static func isReady(_ id: String) -> Bool { id == "starcraft" ? starCraft != nil : all.first { $0.id == id }?.isReady == true }
    /// The desktop icons of the Windows Gaming PC 99, also when another theme is on.
    static func icon(_ c: Card) -> NSImage? {
        ThemeManager.shared.theme(for: "com.retromac.microsoft.gaming-pc-1999")?.iconResource(c.icon).flatMap { NSImage(contentsOf: $0) }
    }
    private static func sharewareNote(_ p: GamePort) -> String? {
        p.shareware.map { String(format: L("Without one, the shareware is free: %@."), ByteCountFormatter.string(fromByteCount: Int64($0.bytes), countStyle: .file)) }
    }
    private static var starCraftNote: String { L("Blizzard's own Mac version plays it. It installs through Battle.net; the classic game is free there, and Battle.net manages it.") }

    /// The desktop link: the game, or its setup.
    static func open(_ id: String) {
        if let t = InternetArchive.title(id: id) {
            if InternetArchive.isInstalled(t), t.engine.isInstalled { GameLibraryModel.shared.play(t) } else { setUp(id) }
        } else if id == "starcraft" {
            if let url = starCraft { NSWorkspace.shared.open(url) } else { setUp(id) }
        } else if let p = all.first(where: { $0.id == id }) {
            p.isReady ? start(p) : setUp(id)
        }
    }

    /// The setup, also for a game that has one already: the full version after the shareware.
    static func setUp(_ id: String) {
        guard !busy, GameLibraryModel.shared.activeID == nil else { AppCatalog.report(L("Another download is still running."), title: L("One moment")); return }
        if let t = InternetArchive.title(id: id) { setUp(t) }
        else if id == "starcraft" { setUpStarCraft() }
        else if let p = all.first(where: { $0.id == id }) { setUp(p) }
    }

    /// Which button was pressed, counted from the first.
    private static func choose(_ name: String, _ text: [String], _ buttons: [String]) -> Int {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(format: L("Set up %@"), name)
        alert.informativeText = text.joined(separator: "\n\n")
        for b in buttons + [L("Cancel")] { alert.addButton(withTitle: b) }
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    // MARK: - Quake and Quake II, RetroHub's

    private static func setUp(_ t: InternetArchive.Title) {
        let model = GameLibraryModel.shared
        let demo = t.id == "quake2"
        var text = [String(format: L("%@ plays it, with the files of your own copy."), t.engine.name)]
        if let s = t.shareware { text.append(String(format: L(demo ? "Without one, the official demo is free: %@, %@." : "Without one, the shareware is free: %@, %@."), s.episode, s.sizeNote)) }
        switch choose(t.name, text, [L("Choose Game Files…"), L(demo ? "Install Demo" : "Install Shareware")]) {
        case 0: model.importFullVersion(t) {
            if let e = model.errors[t.id] { AppCatalog.report(e, title: String(format: L("%@ is not ready to play"), t.name)) } else { playIfReady(t) }
        }
        case 1: model.downloadShareware(t) { playIfReady(t) }   // the download reports its own failure
        default: break
        }
    }
    private static func playIfReady(_ t: InternetArchive.Title) {
        if InternetArchive.isInstalled(t), t.engine.isInstalled { GameLibraryModel.shared.play(t) }
    }

    // MARK: - StarCraft, Blizzard's

    private static let starCraftKey = "gamePort.starcraft"
    private static var starCraft: URL? {
        [UserDefaults.standard.string(forKey: starCraftKey), "/Applications/StarCraft/StarCraft.app", "/Applications/StarCraft.app"]
            .compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    private static func setUpStarCraft() {
        switch choose("StarCraft", [starCraftNote],
                      [L("Set Up in Battle.net"), L("Choose StarCraft…")]) {
        case 0:
            // The Battle.net app takes its own links once it is installed; "S1" is StarCraft there.
            let app = URL(string: "battlenet://S1")!
            NSWorkspace.shared.open(NSWorkspace.shared.urlForApplication(toOpen: app) != nil ? app
                                    : URL(string: "https://eu.shop.battle.net/en-gb/product/starcraft-remastered")!)
        case 1:
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.applicationBundle]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.message = L("Choose StarCraft.app, in the folder Battle.net installed it to.")
            panel.prompt = L("Use")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard url.lastPathComponent.lowercased().hasPrefix("starcraft") else {
                AppCatalog.report(String(format: L("%@ is not StarCraft."), url.lastPathComponent), title: String(format: L("%@ is not ready to play"), "StarCraft"))
                return
            }
            UserDefaults.standard.set(url.path, forKey: starCraftKey)
            GameLibraryModel.shared.refresh()
            NSWorkspace.shared.open(url)
        default: break
        }
    }

    // MARK: - The ports

    private static func start(_ p: GamePort) {
        guard let folder = p.gameFolder, let url = AppCatalog.installedURL(p.app) else { return }
        let c = NSWorkspace.OpenConfiguration()
        c.arguments = p.args(folder.path)
        NSWorkspace.shared.openApplication(at: url, configuration: c) { _, error in
            if let error { DispatchQueue.main.async { fail(p, error.localizedDescription) } }
        }
    }
    private static func fail(_ p: GamePort, _ why: String) {
        AppCatalog.report(why, title: String(format: L("%@ is not ready to play"), p.name))
    }

    private static func setUp(_ p: GamePort) {
        let installed = AppCatalog.isInstalled(p.app)
        guard installed || AppCatalog.canInstall(p.app) else {
            fail(p, String(format: L("%@ plays it."), p.app.name) + " " + L(AppCatalog.archNote(p.app) ?? ""))
            return
        }
        var text = [String(format: L("%@ plays it, with the files of your own copy."), p.app.name) + " " + L(p.ask)]
        if let note = sharewareNote(p) { text.append(note) }
        if !installed {
            text.append(String(format: L("RetroMac then also installs %@, from %@."), p.app.name, p.app.page.host ?? "")
                        + (p.app.unsigned ? " " + L("If it is not signed with a Developer ID, RetroMac asks first.") : ""))
        }
        switch choose(p.name, text, [L("Choose Game Files…")] + (p.shareware == nil ? [] : [L("Install Shareware")])) {
        case 0:
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = p.item != nil && p.item?.contains(".") == true
            panel.message = L(p.ask)
            panel.prompt = L("Use")
            guard panel.runModal() == .OK, let picked = panel.url else { return }
            guard let folder = p.folder(in: picked) else {
                fail(p, String(format: L("Missing in that folder: %@"), p.missing(in: picked).joined(separator: ", ")))
                return
            }
            install(p, L("Copying the game files…")) { try p.adopt(folder) }
        case 1 where p.shareware != nil:
            guard let s = p.shareware, let home = p.homeURL else { return }
            install(p, String(format: L("Downloading %@…"), p.name)) {
                try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
                let file = home.appendingPathComponent(s.file), new = home.appendingPathComponent(".retromac-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: new) }
                guard !FileManager.default.fileExists(atPath: file.path) else { return }
                guard TrustedDownloadInstaller.download(s.url, to: new, minBytes: s.bytes, sha256: s.sha256) else {
                    throw NSError(domain: "RetroMac", code: 1, userInfo: [NSLocalizedDescriptionKey: String(format: L("The download of %@ did not finish."), p.name)])
                }
                try FileManager.default.moveItem(at: new, to: file)
            }
        default: break
        }
    }

    /// The port first, then its files, then the game.
    private static func install(_ p: GamePort, _ detail: String, files: @escaping () throws -> Void) {
        busy = true
        func fetch() {
            let win = InstallProgressWindow.make(title: String(format: L("Set up %@"), p.name), detail: detail)
            DispatchQueue.global(qos: .userInitiated).async {
                var why: String?
                do { try files() } catch { why = error.localizedDescription }
                DispatchQueue.main.async {
                    win.close(); busy = false
                    GameLibraryModel.shared.refresh()
                    if let why { fail(p, why) } else { start(p) }
                }
            }
        }
        guard !AppCatalog.isInstalled(p.app) else { fetch(); return }
        AppCatalog.install(p.app) { error in
            if let error { busy = false; fail(p, error) } else { fetch() }
        }
    }
}
