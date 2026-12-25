import AppKit

/// RetroMac's own words in the chosen language (Settings › General › Language). English is the
/// source and the key: a sentence without a translation in `ja.lproj/Localizable.strings` shows
/// in English. SwiftUI's `Text("…")`, `Button("…")` and `Toggle("…")` with a literal look up the
/// same table by themselves; `L` is for text that arrives as a `String`.
/// The themes' own words (Start, My Computer, the Finder's menus) stay as the original systems had them.
func L(_ english: String) -> String {
    Bundle.main.localizedString(forKey: english, value: english, table: nil)
}

enum AppLanguage {
    /// Code and the language's name in itself.
    static let all: [(code: String, name: String)] = [("en", "English"), ("ja", "日本語"), ("zh-Hans", "简体中文")]

    /// The language RetroMac is showing: the one chosen here, else the Mac's own if RetroMac has it.
    static var current: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return all.contains { $0.code == code } ? code : "en"
    }

    /// macOS's own per-app language (System Settings › General › Language & Region › Applications
    /// writes the same key), so alerts, open panels and the updater follow too. Takes effect at
    /// the next launch.
    static func choose(_ code: String) {
        UserDefaults.standard.set([code], forKey: "AppleLanguages")
    }

    /// Quits and starts again once this process is gone, so the new language is read at launch.
    static func relaunch() {
        let path = Bundle.main.bundlePath, pid = ProcessInfo.processInfo.processIdentifier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
