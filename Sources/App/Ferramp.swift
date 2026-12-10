import Foundation

/// The player behind every theme's Winamp: Ferramp, a free rebuild of Winamp 2, from RetroHub.
enum Ferramp {
    static let bundleID = "io.github.spankulatorx.ferramp"

    /// Its shortcut in the taskbar and the Start menu, or none, with the theme's own icon for it.
    /// Starts and installs nothing.
    static func setPinned(_ on: Bool) {
        AppSettings.shared.winampEnabled = on
        guard on else {
            AppManager.shared.removeApp(bundleID: bundleID)
            ThemeManager.shared.setCustomIcon(for: bundleID, path: nil)
            return
        }
        if let icon = ThemeManager.shared.activeTheme?.iconResource("reamp.png") {
            ThemeManager.shared.setCustomIcon(for: bundleID, path: icon.path)
        }
        AppManager.shared.addApp(bundleID: bundleID)   // does nothing until it is installed
    }

    /// Opens it, or offers to install it first; `then` runs once it has been opened.
    static func openOrOffer(then: @escaping () -> Void = {}) { AppCatalog.openOrOffer(id: "ferramp", then: then) }
}
