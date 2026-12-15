import AppKit

/// "Key Layout" (Lastenheft 69, 12.1): the six app keys and four theme keys every Stream Deck shares,
/// numbered row by row. Choosing an app or theme that another key holds swaps the two. Nothing
/// starts while choosing. Cancel keeps the old layout; Save stores both groups together, and a
/// changed layout takes every deck's control back (`onSave`), so each asks the Mac again.
final class StreamDeckLayoutSheet: NSObject {
    private let onSave: () -> Void
    private let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 470), styleMask: [.titled], backing: .buffered, defer: false)
    private var appPopups: [NSPopUpButton] = []
    private var themePopups: [NSPopUpButton] = []
    private var apps: [(id: String, name: String)] = []
    private var themes: [(id: String, name: String)] = []
    private var chosenApps: [String] = []
    private var chosenThemes: [String] = []

    init(onSave: @escaping () -> Void) {
        self.onSave = onSave
        super.init()
        let layout = StreamDeck.layout
        chosenApps = layout.apps
        chosenThemes = layout.themes
        apps = Self.installedApps(adding: layout.apps)
        themes = ThemeManager.shared.availableThemes.map { ($0.stableID, StreamDeck.themeName($0.stableID) ?? $0.name) }
        for id in layout.themes where !themes.contains(where: { $0.id == id }) { themes.append((id, id + " " + L("(missing)"))) }
        build()
    }

    func begin(on window: NSWindow) { window.beginSheet(sheet) }

    /// The apps in the usual folders, by name; a key's app that is gone stays listed as missing.
    static func installedApps(adding kept: [String]) -> [(id: String, name: String)] {
        let fm = FileManager.default
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities"]
        var seen = Set<String>(), list: [(id: String, name: String)] = []
        let urls = folders.flatMap { (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: $0), includingPropertiesForKeys: nil)) ?? [] }
            + [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        for u in urls where u.pathExtension == "app" {
            guard let id = Bundle(url: u)?.bundleIdentifier, seen.insert(id).inserted else { continue }
            list.append((id, fm.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")))
        }
        for id in kept where !seen.contains(id) { list.append((id, id + " " + L("(missing)"))) }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func build() {
        sheet.title = L("Key Layout")
        let title = NSTextField(labelWithString: L("Key Layout"))
        title.font = .systemFont(ofSize: 20, weight: .bold)
        let text = NSTextField(wrappingLabelWithString: L("The same keys on every Stream Deck, numbered row by row. Choosing what another key holds swaps the two. Saving a change takes the decks' control back; each asks this Mac again."))
        text.font = .systemFont(ofSize: 13)
        text.textColor = .secondaryLabelColor
        text.preferredMaxLayoutWidth = 500

        let appGrid = NSGridView(numberOfColumns: 4, rows: 0)
        for row in 0..<3 {
            var cells: [NSView] = []
            for col in 0..<2 {
                let i = row * 2 + col
                let p = popup(apps.map(\.name), selected: apps.firstIndex { $0.id == chosenApps[i] } ?? 0, action: #selector(pickApp(_:)), tag: i)
                for (n, a) in apps.enumerated() { p.item(at: n)?.image = Self.icon(a.id) }
                appPopups.append(p)
                cells += [NSTextField(labelWithString: String(format: L("App %d"), i + 1)), p]
            }
            appGrid.addRow(with: cells)
        }
        let themeGrid = NSGridView(numberOfColumns: 4, rows: 0)
        for row in 0..<2 {
            var cells: [NSView] = []
            for col in 0..<2 {
                let i = row * 2 + col
                let p = popup(themes.map(\.name), selected: themes.firstIndex { $0.id == chosenThemes[i] } ?? 0, action: #selector(pickTheme(_:)), tag: i)
                themePopups.append(p)
                cells += [NSTextField(labelWithString: String(format: L("Theme %d"), i + 1)), p]
            }
            themeGrid.addRow(with: cells)
        }
        for g in [appGrid, themeGrid] { g.columnSpacing = 10; g.rowSpacing = 8; g.column(at: 1).width = 180; g.column(at: 3).width = 180 }

        let cancel = NSButton(title: L("Cancel"), target: self, action: #selector(close))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: L("Save"), target: self, action: #selector(save))
        save.keyEquivalent = "\r"
        let buttons = NSStackView(views: [NSView(), cancel, save])
        let heading = { (s: String) -> NSTextField in let l = NSTextField(labelWithString: s); l.font = .systemFont(ofSize: 13, weight: .semibold); return l }
        let stack = NSStackView(views: [title, text, heading(L("Programs")), appGrid, heading(L("Themes")), themeGrid, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(18, after: text)
        stack.setCustomSpacing(18, after: appGrid)
        stack.setCustomSpacing(22, after: themeGrid)
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 26, bottom: 20, right: 26)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: root.leadingAnchor), stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                                     stack.topAnchor.constraint(equalTo: root.topAnchor), stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                                     buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -52)])
        sheet.contentView = root
    }

    private func popup(_ titles: [String], selected: Int, action: Selector, tag: Int) -> NSPopUpButton {
        let p = NSPopUpButton()
        p.addItems(withTitles: titles)   // a title twice ("Foo (missing)") would merge; names are distinct enough
        p.selectItem(at: selected)
        p.target = self
        p.action = action
        p.tag = tag
        return p
    }

    private static func icon(_ bundleID: String) -> NSImage? {
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let i = NSWorkspace.shared.icon(forFile: u.path)
        i.size = NSSize(width: 16, height: 16)
        return i
    }

    /// The pick swaps with the key that held it (section 12.1, "Platztausch").
    @objc private func pickApp(_ p: NSPopUpButton) {
        let new = apps[p.indexOfSelectedItem].id, old = chosenApps[p.tag]
        if let other = chosenApps.firstIndex(of: new), other != p.tag {
            chosenApps[other] = old
            appPopups[other].selectItem(at: apps.firstIndex { $0.id == old } ?? 0)
        }
        chosenApps[p.tag] = new
    }

    @objc private func pickTheme(_ p: NSPopUpButton) {
        let new = themes[p.indexOfSelectedItem].id, old = chosenThemes[p.tag]
        if let other = chosenThemes.firstIndex(of: new), other != p.tag {
            chosenThemes[other] = old
            themePopups[other].selectItem(at: themes.firstIndex { $0.id == old } ?? 0)
        }
        chosenThemes[p.tag] = new
    }

    @objc private func save() {
        let old = StreamDeck.layout
        if old.apps != chosenApps || old.themes != chosenThemes {
            StreamDeck.layout = StreamDeck.Layout(apps: chosenApps, themes: chosenThemes, version: old.version + 1)
            onSave()
        }
        close()
    }

    @objc private func close() { sheet.sheetParent?.endSheet(sheet) }
}
