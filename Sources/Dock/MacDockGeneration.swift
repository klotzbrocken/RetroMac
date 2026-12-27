import Foundation

/// Which Mac OS X Dock a theme stands for (Audit 45, point 3): what holding a tile does and how
/// its menu is laid out changed twice. 10.0 to 10.5 opened the menu on a hold, a plain list of
/// the app's windows with Keep in Dock, Show in Finder, Hide and Quit; 10.6 made the hold run
/// Exposé for the app and gathered the dock settings under Options; Lion gave the hold back to
/// the menu and kept Options and Show All Windows. nil for every theme that is not a Mac OS X dock.
enum MacDockGeneration: Equatable {
    case early, snowLeopard, lion

    static func of(themeID: String?) -> MacDockGeneration? {
        switch ThemeManager.hostID(themeID) {
        case "com.retromac.apple.aqua-cheetah", "com.retromac.apple.tiger", MacLuna.id: return .early
        case "com.retromac.apple.snow-leopard": return .snowLeopard
        case "com.retromac.apple.mountain-lion", "com.retromac.apple.mavericks": return .lion
        default: return nil
        }
    }

    static var current: MacDockGeneration? { of(themeID: ThemeManager.shared.activeTheme?.config.id) }

    /// A held tile runs Exposé for the app (only 10.6, only while it runs); otherwise the menu opens.
    func holdRunsExpose(appRunning: Bool) -> Bool { self == .snowLeopard && appRunning }

    /// The menu's rows below the window list, as each generation had them (Lastenheft 64b, M05).
    /// 10.0 offers only what its pictures show (XvsXP-572: the windows, Show In Finder, Quit) and
    /// Keep In Dock for a program not kept; 10.4 has Open at Login on the top level; "Options"
    /// holds the Keep in Dock, Open at Login and Show in Finder rows from 10.6 on.
    enum Row: Equatable { case options, keepOrRemove, keepIfLoose, openAtLogin, showInFinder, showAllWindows, hide, quit, open }
    func rows(running: Bool, tenZero: Bool = false) -> [Row] {
        switch self {
        case .early where tenZero: return [.keepIfLoose, .showInFinder] + (running ? [.quit] : [])
        case .early: return [.keepOrRemove, .openAtLogin, .showInFinder] + (running ? [.hide, .quit] : [.open])
        case .snowLeopard, .lion: return [.options] + (running ? [.showAllWindows, .hide, .quit] : [.open])
        }
    }
    /// 10.0 Cheetah, whose rows were capitalised ("Show In Finder").
    static var isTenZero: Bool { MacLuna.isOn || ThemeManager.shared.activeTheme?.config.hostID == "com.retromac.apple.aqua-cheetah" }
}
