import AppKit

final class AppManager {
    static let shared = AppManager()

    private(set) var apps: [DockApp] = []
    private var configURL: URL

    private static let defaultBundleIDs: [(String, String)] = [
        ("com.apple.finder", "Finder"),
        ("com.apple.Safari", "Safari"),
        ("com.apple.mail", "Mail"),
        ("com.apple.Photos", "Photos"),
        ("com.apple.MobileSMS", "Messages"),
        ("com.apple.Notes", "Notes"),
        ("com.apple.iCal", "Calendar"),
        ("com.apple.systempreferences", "System Settings"),
        ("com.apple.Music", "Music"),
        ("com.apple.Terminal", "Terminal"),
    ]

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("RetroMac")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        configURL = dir.appendingPathComponent("dock-apps.json")
        load()
    }

#if DEBUG
    /// Tests pin and move in a file of their own, never in the user's.
    func useForTesting(_ file: URL) -> URL {
        defer { configURL = file; load() }
        return configURL
    }
#endif

    func load() {
        if FileManager.default.fileExists(atPath: configURL.path) {
            do {
                let data = try Data(contentsOf: configURL)
                let config = try JSONDecoder().decode(DockAppsConfig.self, from: data)
                apps = config.items.filter { $0.isInstalled }.sorted { $0.order < $1.order }
                print("[Dock] Loaded \(apps.count) dock apps")
            } catch {
                print("[Dock] Failed to load apps config: \(error)")
                // Never written over: RetroMac and RetroMac Dev share this list, and a build that
                // cannot read the other's newer one would wipe its pins. Kept aside, and what can
                // still be read is used, one item at a time (as CopyCat does with its own).
                let aside = configURL.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: configURL, to: aside)
                let readable = (try? JSONDecoder().decode(LossyItems.self, from: Data(contentsOf: aside)))?.items.compactMap(\.app) ?? []
                if readable.isEmpty { initDefaults() } else {
                    apps = readable.filter { $0.isInstalled }.sorted { $0.order < $1.order }
                    save()
                }
            }
        } else {
            initDefaults()
        }
    }

    /// The list read item by item: one item a build cannot read is left out, not the whole list.
    private struct LossyItems: Decodable {
        struct Item: Decodable { let app: DockApp?; init(from d: Decoder) { app = try? DockApp(from: d) } }
        let items: [Item]
    }

    private func initDefaults() {
        var items: [DockApp] = []
        for (i, (bundleID, _)) in Self.defaultBundleIDs.enumerated() {
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil {
                items.append(DockApp(bundleID: bundleID, customIconPath: nil, order: i))
            }
        }
        apps = items
        save()
        print("[Dock] Initialized default dock apps: \(apps.count) apps")
    }

    func save() {
        // Preserve ALL fields (esp. folderPath) — only renumber `order`. Reconstructing
        // with the 3-arg init silently dropped folderPath, turning folder items into
        // broken "app" entries that vanished on reload.
        let normalized = apps.enumerated().map { i, app -> DockApp in
            var a = app
            a.order = i
            return a
        }
        apps = normalized
        let config = DockAppsConfig(items: normalized)
        do {
            let data = try JSONEncoder().encode(config)
            try data.write(to: configURL, options: .atomic)
        } catch {
            print("[Dock] Failed to save apps config: \(error)")
        }
    }

    func addApp(bundleID: String) {
        guard !apps.contains(where: { $0.bundleID == bundleID }) else { return }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else { return }
        Self.unpinnedThemeApps.remove(bundleID)
        apps.append(DockApp(bundleID: bundleID, customIconPath: nil, order: apps.count))
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }

    func addFolder(path: String) {
        let folderID = "__folder__\(path)"
        Self.unpinnedAutoFolders.remove(path)   // pinned by hand: it stays, and a stack theme may pin it again
        guard !apps.contains(where: { $0.bundleID == folderID }) else { return }
        guard FileManager.default.fileExists(atPath: path) else { return }
        apps.append(DockApp(bundleID: folderID, customIconPath: nil, order: apps.count, folderPath: path))
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }

    /// Pin/unpin the user's Downloads folder automatically for themes that use folder stacks.
    func syncAutoDownloads(active: Bool) {
        syncAutoFolder(path: NSHomeDirectory() + "/Downloads", flag: "autoDownloadsAdded", active: active)
    }

    /// Same for /Applications, which Snow Leopard keeps in the dock as a grid stack.
    func syncAutoApplications(active: Bool) {
        syncAutoFolder(path: "/Applications", flag: "autoApplicationsAdded", active: active)
    }

    /// Same for ~/Documents, 10.6's third stack (`dock.documentsStack`, Lastenheft 39).
    func syncAutoDocuments(active: Bool) {
        syncAutoFolder(path: NSHomeDirectory() + "/Documents", flag: "autoDocumentsAdded", active: active)
    }

    /// The theme's folders in the order a fresh 10.6 dock had them: Applications, Documents, Downloads.
    func syncThemeFolders(_ config: DockThemeConfig?) {
        syncAutoApplications(active: config?.hasApplicationsStack == true && AppSettings.shared.dockShowApplications)
        syncAutoDocuments(active: config?.hasDocumentsStack == true)
        syncAutoDownloads(active: config?.hasFolderStacks == true && AppSettings.shared.dockShowDownloads)
    }

    /// Folders a stack theme pinned and the user took off: they stay off until pinned by hand.
    static var unpinnedAutoFolders: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "unpinnedAutoFolders") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "unpinnedAutoFolders") }
    }

    enum FolderSync: Equatable { case add, remove, keep }
    /// What a theme's automatic folder does: pinned when the theme wants it, unless it is there or
    /// the user took it off; taken out in a theme without it only where the theme pinned it.
    static func folderSync(active: Bool, present: Bool, autoPinned: Bool, unpinned: Bool) -> FolderSync {
        if active { return present || unpinned ? .keep : .add }
        return autoPinned ? .remove : .keep
    }

    /// Pin/unpin a folder automatically for themes that use folder stacks (Maiks Favourite,
    /// Snow Leopard). Tracked with a per-folder flag so we don't fight a manual remove and so
    /// it's taken back out when switching to a non-stack theme.
    private func syncAutoFolder(path: String, flag: String, active: Bool) {
        let id = "__folder__\(path)"
        let present = apps.contains { $0.bundleID == id }
        // Pinned by a stack theme in this app, or in the other RetroMac (release or dev), which
        // shares the list but not the flag: the dev build on Windows XP kept the release build's
        // Downloads and Applications in its quick launch and Start menu.
        let other = Bundle.main.bundleIdentifier == "com.retromac.app.dev" ? "com.retromac.app" : "com.retromac.app.dev"
        let added = UserDefaults.standard.bool(forKey: flag) || UserDefaults(suiteName: other)?.bool(forKey: flag) == true
            || apps.contains { $0.bundleID == id && $0.auto == true }
        let autoPinned = apps.contains { $0.bundleID == id && $0.auto == true }
        switch Self.folderSync(active: active, present: present, autoPinned: autoPinned, unpinned: Self.unpinnedAutoFolders.contains(path)) {
        case .add:
            guard FileManager.default.fileExists(atPath: path) else { return }
            apps.append(DockApp(bundleID: id, customIconPath: nil, order: apps.count, folderPath: path, auto: true))
            UserDefaults.standard.set(true, forKey: flag)
            save()
            NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
        case .remove:
            apps.removeAll { $0.bundleID == id }; save()
            UserDefaults.standard.set(false, forKey: flag)
            NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
        case .keep:
            // A folder the user pinned by hand stays in a theme without stacks (Lastenheft 39).
            if !active && added { UserDefaults.standard.set(false, forKey: flag) }
        }
    }

    /// Pins the apps a theme's dock came with (`dock.apps`) after the Finder, ahead of the
    /// user's own, marked `auto`; takes them out again in a theme without them. Apps the user
    /// pinned stay as they are. Returns whether the list changed.
    @discardableResult
    func syncThemeApps(_ ids: [String]) -> Bool {
        let want = ids.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil && !Self.unpinnedThemeApps.contains($0) }
        let before = apps
        apps.removeAll { $0.auto == true && $0.folderPath == nil && !want.contains($0.bundleID) }
        let missing = want.filter { id in !apps.contains { $0.bundleID == id } }
        let at = apps.first?.bundleID == "com.apple.finder" ? 1 : 0
        apps.insert(contentsOf: missing.map { DockApp(bundleID: $0, customIconPath: nil, order: 0, auto: true) }, at: at)
        guard apps != before else { return false }
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
        return true
    }

    /// Theme pins (`dock.apps`) the user unpinned.
    private static var unpinnedThemeApps: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "unpinnedThemeApps") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "unpinnedThemeApps") }
    }

    func removeApp(bundleID: String) {
        // A theme's own pin the user took off stays off when the theme syncs its pins again.
        if apps.contains(where: { $0.bundleID == bundleID && $0.auto == true && $0.folderPath == nil }) {
            Self.unpinnedThemeApps.insert(bundleID)
        }
        // …and a stack theme's folder too (Lastenheft 39).
        if let path = apps.first(where: { $0.bundleID == bundleID && $0.auto == true })?.folderPath {
            Self.unpinnedAutoFolders.insert(path)
        }
        apps.removeAll { $0.bundleID == bundleID }
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }

    /// `apps` with `id` moved to `slot` of its row. `slot` counts the items `inRow` puts in the
    /// same row, *without* the moved one — the dock counts the icons it drops between the
    /// same way — and the item goes before the one at that slot, or after the row's last.
    static func reordered(_ apps: [DockApp], moving id: String, toSlot slot: Int,
                          inRow: (DockApp) -> Bool) -> [DockApp] {
        var list = apps
        guard let from = list.firstIndex(where: { $0.bundleID == id }) else { return apps }
        let item = list.remove(at: from)
        let row = list.indices.filter { inRow(list[$0]) }
        let to: Int
        if slot < row.count { to = row[max(0, slot)] }
        else { to = row.last.map { $0 + 1 } ?? list.count }
        list.insert(item, at: min(to, list.count))
        return list
    }

    /// Move a pinned item to `slot` of its row — a drag along the dock.
    func move(bundleID: String, toSlot slot: Int, inRow: (DockApp) -> Bool) {
        let next = Self.reordered(apps, moving: bundleID, toSlot: slot, inRow: inRow)
        guard next.map(\.bundleID) != apps.map(\.bundleID) else { return }
        apps = next
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }

    /// The whole order at once, as the Settings list leaves it after a drag: one save, one
    /// notice. Ids it does not name keep their place after the named ones.
    func setOrder(bundleIDs: [String]) {
        let rank = Dictionary(uniqueKeysWithValues: bundleIDs.enumerated().map { ($1, $0) })
        let next = apps.enumerated().sorted {
            (rank[$0.element.bundleID] ?? Int.max, $0.offset) < (rank[$1.element.bundleID] ?? Int.max, $1.offset)
        }.map(\.element)
        guard next.map(\.bundleID) != apps.map(\.bundleID) else { return }
        apps = next
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }

    /// Pin an app where it was dropped rather than at the end of the row.
    func addApp(bundleID: String, atSlot slot: Int, inRow: (DockApp) -> Bool) {
        addApp(bundleID: bundleID)   // already there: it moves; not an app: there is nothing to move
        move(bundleID: bundleID, toSlot: slot, inRow: inRow)
    }

    /// Pin a folder where it was dropped among the folders.
    func addFolder(path: String, atSlot slot: Int, inRow: (DockApp) -> Bool) {
        addFolder(path: path)
        move(bundleID: "__folder__\(path)", toSlot: slot, inRow: inRow)
    }

    func setCustomIcon(for bundleID: String, path: String?) {
        guard let idx = apps.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        apps[idx].customIconPath = path
        save()
        NotificationCenter.default.post(name: .dockAppsChanged, object: nil)
    }
}

extension NSPasteboard.PasteboardType {
    /// A pinned dock item being dragged along the dock (its bundle id, or `__folder__<path>`).
    static let retromacDockItem = NSPasteboard.PasteboardType("com.retromac.dock-item")
    /// A program dragged out of a Windows Start menu (its bundle id). Not its file, which a folder
    /// window would copy.
    static let retromacProgram = NSPasteboard.PasteboardType("com.retromac.program")
}

extension Notification.Name {
    static let dockAppsChanged = Notification.Name("DockAppsChanged")
    static let dockThemeChanged = Notification.Name("DockThemeChanged")
    /// Posted immediately BEFORE the desktop picture is swapped, by every path that swaps it.
    ///
    /// The desktop-scope overlay is opaque and shows whatever the capture delivers, and macOS
    /// hands out a black frame or two while it exchanges the wallpaper. This is the only moment
    /// that is known in advance, so it is the only place a freeze can start early enough — a
    /// notification sent afterwards arrives when the flash has already been drawn.
    static let desktopPictureWillChange = Notification.Name("DesktopPictureWillChange")
    static let virtualCameraStateChanged = Notification.Name("VirtualCameraStateChanged")
    static let overlayStateChanged = Notification.Name("OverlayStateChanged")
    static let shaderScopeChanged = Notification.Name("ShaderScopeChanged")
    static let pacmanAnimationChanged = Notification.Name("PacmanAnimationChanged")
    static let deskbarSettingsChanged = Notification.Name("DeskbarSettingsChanged")
    static let dockModeChanged = Notification.Name("DockModeChanged")
    static let clockFormatChanged = Notification.Name("ClockFormatChanged")
    static let cameraSceneChanged = Notification.Name("CameraSceneChanged")
}
