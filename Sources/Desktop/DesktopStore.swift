import AppKit

/// Persists user customizations to a theme's desktop icons (free-drag positions, added
/// shortcuts, icon overrides, removals) per theme in UserDefaults.
enum DesktopStore {
    struct ThemeCustom: Codable {
        var added: [DockThemeConfig.DesktopIconEntry] = []
        var iconOverrides: [String: String] = [:]   // item name → absolute icon path
        var positions: [String: [CGFloat]] = [:]     // item name → [x, y] (panel coords)
        var removed: [String] = []                    // item names hidden
        var layoutHash: String? = nil                 // default-layout fingerprint (reset positions on change)
        var printer: Bool? = nil                      // the Printer shown (document 60); nil: the default, `DesktopIconsController.printerOn`
    }

    private static func key(_ theme: String) -> String { "desktopCustom.\(theme)" }

    static func load(theme: String) -> ThemeCustom {
        guard let data = UserDefaults.standard.data(forKey: key(theme)),
              let c = try? JSONDecoder().decode(ThemeCustom.self, from: data) else { return ThemeCustom() }
        return c
    }

    static func save(_ c: ThemeCustom, theme: String) {
        if let data = try? JSONEncoder().encode(c) {
            UserDefaults.standard.set(data, forKey: key(theme))
        }
    }

    /// A new installation's Vista and Windows 7 desktops have the Recycle Bin alone, as theirs had; the rest is in
    /// Start. Anything already kept for this theme is the user's and stays (documents 77 and 78).
    static func seedAero(_ config: DockThemeConfig?) {
        guard let config, UserDefaults.standard.data(forKey: key(config.settingsKey)) == nil else { return }
        save(ThemeCustom(removed: (config.desktopIcons ?? []).map(\.name).filter { $0 != "Recycle Bin" }), theme: config.settingsKey)
    }
}
