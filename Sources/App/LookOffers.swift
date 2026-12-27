import AppKit

/// What "Apps & Games" offers under a theme, out of RetroHub's two catalogues.
enum LookOffer: Identifiable, Equatable {
    case app(String), game(String)

    var id: String { switch self { case .app(let i), .game(let i): return i } }
    var isGame: Bool { if case .game = self { return true }; return false }
    var app: AppCatalog.App? { if case .app(let i) = self { return AppCatalog.catalogue.first { $0.id == i } }; return nil }
    var game: InternetArchive.Title? { if case .game(let i) = self { return InternetArchive.title(id: i) }; return nil }

    var name: String { app?.name ?? game?.name ?? id }
    /// Nil for what cannot stand in the Dock: a game, and a program that is not an app.
    var bundleID: String? {
        guard let a = app, !a.bundleID.isEmpty else { return nil }
        if case .terminal = a.source { return nil }
        return a.bundleID
    }

    /// What it is for, in a few words.
    var purpose: String {
        switch id {
        case "ferramp": return "Music player in the Winamp style"
        case "reframe": return "Today\u{2019}s web in the browsers of the time"
        case "retrofind", "classicfinder", "macsplorer", "retroncommander", "dopusmac", "nimblecommander", "twinc": return "File manager"
        case "retrocal": return "Calendar"
        case "retrocontacts": return "Address book"
        case "retroreminder": return "Reminders"
        case "retronotes": return "Notes"
        case "icquel": return "Instant messenger"
        case "quicktune": return "Apple Music in a QuickTime window"
        case "retrolux": return "Photo library"
        case "mojavepaint": return "Paint program"
        case "desktopgames": return "Stress relief on a picture of your screen"
        case "arose", "johnnycastaway": return "Screen saver"
        default: return game?.shareware != nil ? "Shareware, or your own copy" : game?.freelyDistributable == true ? "Free game" : "Plays from your own copy"
        }
    }

    /// The order is the recommendation: the first three stand on the page. By what ran on the
    /// system or belongs to its time; a theme that is not here has no such page.
    private static func ids(_ themeID: String) -> [String] {
        let dos = ["doom", "doom2", "heretic", "duke3d", "shadowwarrior", "warcraft1", "warcraft2", "freedoom"]
        let win9x = ["ferramp", "reframe", "quake", "quake2", "icquel", "macsplorer", "desktopgames", "johnnycastaway", "retroncommander", "twinc"] + dos
        switch ThemeManager.hostID(themeID)?.split(separator: ".").last.map(String.init) ?? "" {
        case "windows31": return ["johnnycastaway", "retroncommander", "twinc", "doom", "heretic", "warcraft1", "duke3d", "freedoom"]
        case "windows95", "windows98", "windowsme", "gaming-pc-1999", "windowsxp", "windowsxp-aqua", "windows-nt4-workstation": return win9x
        case "windows2000": return ["macsplorer"] + win9x.filter { $0 != "macsplorer" }   // its own Explorer
        case "longhorn4051", "windowsvista", "windows7": return ["reframe", "ferramp", "quake2", "quake"]
        case "system6": return ["classicfinder"]
        case "system7-authentic", "copland": return ["classicfinder", "reframe", "warcraft1", "doom", "doom2", "freedoom"]
        case "macos9", "macos9-authentic": return ["reframe", "classicfinder", "quake", "quake2", "warcraft2", "doom", "doom2", "duke3d", "shadowwarrior", "heretic", "freedoom"]
        case "mountain-lion": return ["retrofind", "retrocal", "reframe", "retrocontacts", "retronotes", "retroreminder", "quicktune", "retrolux"]
        case "mavericks": return ["reframe", "quicktune", "retrofind"]
        case "snow-leopard": return ["reframe", "quicktune", "retrolux"]
        case "tiger": return ["reframe", "quicktune"]
        case "aqua-cheetah", "luna-cheetah", "rhapsody-dr2", "beos5", "neutrino621-photon": return ["reframe"]
        case "workbench41": return ["dopusmac", "arose", "quake", "doom", "quake2", "heretic", "freedoom"]
        case "kde1", "solaris8-cde", "irix": return ["reframe", "quake", "doom", "quake2", "freedoom"]
        case "nextstep": return ["reframe", "doom", "doom2", "freedoom"]
        case "os2warp4": return ["reframe", "twinc", "doom", "doom2", "heretic", "freedoom"]
        case "halloween", "maiks-favourite-2": return ["doom", "doom2", "freedoom"]
        default: return []
        }
    }

    static func fitting(themeID: String) -> [LookOffer] {
        ids(themeID).compactMap { i in
            if InternetArchive.title(id: i) != nil { return .game(i) }
            guard let a = AppCatalog.catalogue.first(where: { $0.id == i }) else { return nil }
            if case .appStore = a.source { return .app(i) }
            return AppCatalog.canInstall(a) || AppCatalog.isInstalled(a) ? .app(i) : nil   // cannot run on this Mac
        }
    }
}
