import Foundation

/// The channels as files, for the desktops whose folders open in the Explorer (Windows 95 to XP):
/// one Windows Media redirector (.asx, as streams were handed out then) per TV bookmark in
/// RetroMac's support folder. The TV icon then opens the same Explorer window Programs does, and
/// a double-click on a channel plays it in the theme's player.
enum TVFolder {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RetroMac/TV", isDirectory: true)
    }

    /// Writes the bookmarks' files and removes ones for channels that are gone; returns the folder.
    @discardableResult
    static func sync(_ bookmarks: [TVBookmark] = AppSettings.shared.tvBookmarks, into dir: URL = url) -> URL {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var keep: Set<String> = []
        for b in bookmarks {
            var name = b.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            if name.hasPrefix(".") || name.isEmpty { name = "Channel" }
            var file = name + ".asx", n = 2
            while keep.contains(file) { file = "\(name) (\(n)).asx"; n += 1 }
            keep.insert(file)
            let body = """
            <ASX version="3.0">
            <!-- RetroMac TV: \(b.id.uuidString) -->
            <Entry><Title>\(escape(b.name))</Title><Ref href="\(escape(b.url))"/></Entry>
            </ASX>

            """
            let target = dir.appendingPathComponent(file)
            if (try? String(contentsOf: target, encoding: .utf8)) != body { try? body.write(to: target, atomically: true, encoding: .utf8) }
        }
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasSuffix(".asx") && !keep.contains(f) {
            try? fm.removeItem(at: dir.appendingPathComponent(f))
        }
        return dir
    }

    /// The bookmark a channel file stands for; nil for any file outside the TV folder.
    static func bookmarkID(of file: URL, in dir: URL = url) -> String? {
        guard file.pathExtension.lowercased() == "asx",
              file.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path,
              let text = try? String(contentsOf: file, encoding: .utf8),
              let r = text.range(of: #"(?<=RetroMac TV: )[0-9A-F-]{36}"#, options: .regularExpression) else { return nil }
        return String(text[r])
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
