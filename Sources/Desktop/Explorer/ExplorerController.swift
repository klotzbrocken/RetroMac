import AppKit
import WebKit
import UniformTypeIdentifiers

/// The Windows Explorer of the Windows themes (`"finder": "explorer"`): My Computer, folders with
/// Large Icons, List and Details, cut, copy, paste, drag and drop, rename, delete and undo, all
/// through FileOps (after retro98, MIT). The same window is the Open and Save As dialog of the
/// Notepad. Paths read the Windows way: the startup disk is C:, other volumes D:, E:….
final class ExplorerController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static var isEnabled: Bool { ThemeManager.shared.activeTheme?.config.finder == "explorer" }
    /// Windows 3.1 (`"finder": "winfile"`): the same window as its File Manager, a drive bar, the
    /// directory tree and the file list (FileManager.html), with every operation of the Explorer.
    static var isFileManager: Bool { ThemeManager.shared.activeTheme?.config.finder == "winfile" }
    /// Windows 95 and NT 4.0, which had 95's shell: a folder is a plain window of icons (no toolbar,
    /// address bar or web view), and the Explorer is "Exploring - C:\" with the All Folders tree.
    static var is95: Bool {
        ["com.retromac.microsoft.windows95", "com.retromac.microsoft.windows-nt4-workstation"].contains(ThemeManager.shared.activeTheme?.config.id ?? "")
    }
    /// Windows 7 (not Vista): its own Explorer with Libraries, the breadcrumb and search (Lastenheft 38, W05).
    static var isSeven: Bool { ThemeManager.shared.activeTheme?.config.id == "com.retromac.microsoft.windows7" }
    /// Vista: 7's Aero Explorer (breadcrumb, search, navigation pane) without what 7 added, Libraries and Homegroup.
    static var isVista: Bool { ThemeManager.shared.activeTheme?.config.id == "com.retromac.microsoft.windowsvista" }
    static var isAero: Bool { isSeven || isVista }
    private static var windows: [ExplorerController] = []
    static let windowsChanged = Notification.Name("explorerWindowsChanged")
    static let finderBundleID = "com.apple.finder"

    /// What Start ▸ Programs ▸ Windows Explorer and Quick Launch opened: C:\ on 95 to Me and NT,
    /// My Documents from 2000 on, Libraries on 7.
    static func showDefault() {
        if isSeven { show(ExplorerListing.place("libraries")); return }
        let classic = RetroFrameTheme.key() == "win98" && ThemeManager.shared.activeTheme?.config.id != "com.retromac.microsoft.windows2000"
        show(classic ? URL(fileURLWithPath: "/") : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
    }

    /// The Finder's name where the Explorer stands in for it.
    static func name(for bundleID: String) -> String? {
        guard bundleID == finderBundleID else { return nil }
        return isEnabled ? "Windows Explorer" : isFileManager ? "File Manager" : nil
    }

    /// The open Explorer windows (not the Open/Save dialogs) for the taskbar: title, in front, and
    /// what a click on its button does (minimise the one in front, bring back any other).
    static var tasks: [(title: String, active: Bool, toggle: () -> Void, window: NSWindow?, close: () -> Void, minimize: () -> Void, maximize: () -> Void)] {
        windows.filter { $0.dialog == nil && $0.panel != nil }.map { w in
            let active = !w.minimized && (w.panel?.isKeyWindow == true || w.panel.map(MinimizeZoom.shared.flies) == true)
            return (w.title, active, { active ? w.minimize() : w.restore() }, w.panel, { w.finish(nil) }, { w.minimize() }, { w.restore(); w.toggleMaximize() })
        }
    }
    /// QA (RETROMAC_EXPLORER_MAX): the newest window maximised.
    static func maximizeLastForQA() { windows.last?.toggleMaximize() }
    private static func changed() { NotificationCenter.default.post(name: windowsChanged, object: nil) }

    /// Windows 3.1's File Manager at `url`, C:\ when nil; one window, as File Manager was one program.
    static func showFileManager(_ url: URL?) {
        if let w = windows.first(where: { $0.fileManager }) { w.go(url ?? URL(fileURLWithPath: "/")); w.restore(); return }
        let w = ExplorerController(dialog: nil, fileManager: true)
        windows.append(w)
        w.present(at: url ?? URL(fileURLWithPath: "/"))
    }

    /// Opens `url` in a new Explorer window; nil is My Computer. On 95 and NT 4.0 every window is
    /// the Explorer, with the tree and the toolbar.
    static func show(_ url: URL?) {
        let w = ExplorerController(dialog: nil)
        windows.append(w)
        w.present(at: url)
    }

    /// Open: a file, or nil when cancelled.
    static func openDialog(extensions: [String], start: URL?, completion: @escaping (URL?) -> Void) {
        let w = ExplorerController(dialog: Dialog(save: false, name: "", extensions: extensions, completion: completion))
        windows.append(w)
        w.present(at: start ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
    }

    /// Save As: where to save, asked again before replacing, or nil when cancelled.
    static func saveDialog(name: String, start: URL?, completion: @escaping (URL?) -> Void) {
        let w = ExplorerController(dialog: Dialog(save: true, name: name, extensions: ["txt"], completion: completion))
        windows.append(w)
        w.present(at: start ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
    }

    /// Windows of a theme that has no Explorer close; the others take the new theme's look (98 to
    /// XP, say), which the page only reads when it loads.
    @objc private static func themeChanged() {
        windows.filter { $0.fileManager ? !isFileManager : !isEnabled }.forEach { $0.finish(nil) }
        windows.forEach { $0.webView?.reload() }
    }
    private static let observer: Void = {
        NotificationCenter.default.addObserver(ExplorerController.self, selector: #selector(themeChanged), name: .dockThemeChanged, object: nil)
    }()

    struct Dialog { let save: Bool; let name: String; let extensions: [String]; let completion: (URL?) -> Void }
    private let dialog: Dialog?
    private let fileManager: Bool
    private var panel: NSPanel?
    private var busy: BusyPointer?
    private var webView: WKWebView?
    private var overlay: DragOverlayView?
    /// One number per listing asked for: only the newest one's answer is shown (Lastenheft 63, H04).
    private var renderSerial = 0
    private var current: URL?                     // nil: My Computer; explorer://libraries and the like: 7's places
    /// The folder shown, nil in My Computer and in 7's places, which hold no files of their own.
    private var folder: URL? { current?.isFileURL == true ? current : nil }
    private var query: NSMetadataQuery?, queryObserver: NSObjectProtocol?
    private var found: [URL] = [], searchBase: URL?
    private var back: [URL?] = [], forward: [URL?] = []
    private var fileObserver: NSObjectProtocol?
    private var cut: [URL] = []
    private var restoreFrame: NSRect?
    private var strip: CGFloat = 0   // of the maximised window, beside the camera housing
    private var pendingSelect: [String] = []
    private var title = "Explorer"
    private var minimized = false
    private var keyObservers: [NSObjectProtocol] = []
    private var mountObservers: [NSObjectProtocol] = []
    private var gone = ""   // why this window is back at Computer, until it goes somewhere else
    private var treeOpened: Set<String> = [], treeClosed: Set<String> = []   // folders opened or closed by hand in 95's tree

    private init(dialog: Dialog?, fileManager: Bool = false) { self.dialog = dialog; self.fileManager = fileManager; super.init(); _ = Self.observer }

    // MARK: - Window

    private func present(at url: URL?) {
        guard let html = Bundle.main.resourceURL?.appendingPathComponent(fileManager ? "Widgets/FileManager/FileManager.html" : "Widgets/Explorer/Explorer.html"),
              FileManager.default.fileExists(atPath: html.path) else { NSSound.beep(); return }
        current = url
        // Windows 7's window as measured in 7-Bibliotheken-normal.png.
        let size = fileManager ? NSSize(width: 640, height: 440) : dialog != nil ? NSSize(width: 560, height: 400)
            : XPAqua.isOn ? NSSize(width: 920, height: 428) : Self.isAero ? NSSize(width: 832, height: 540) : NSSize(width: 720, height: 480)
        let frame = NSRect(origin: .zero, size: size)
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController.add(self, name: "explorer")
        let wv = ExplorerWebView(frame: frame, configuration: cfg)
        wv.dropTarget = { [weak self] in self?.folder }
        wv.onFileDrop = { [weak self] urls in
            guard let self, let to = self.folder else { return }
            self.transfer(urls, to: to, copy: true)
        }
        // From another Explorer window: as in Windows, a move on the same drive and a copy to
        // another (Option copies); what already lies in this folder stays put.
        wv.onPageDrop = { [weak self] urls, forceCopy in
            guard let self, let to = self.folder else { return }
            let urls = urls.filter { $0.deletingLastPathComponent().standardizedFileURL != to.standardizedFileURL && $0.standardizedFileURL != to.standardizedFileURL }
            guard !urls.isEmpty else { return }
            self.transfer(urls, to: to, copy: forceCopy || !urls.allSatisfy { ExplorerWebView.sameVolume($0, to) })
        }
        wv.navigationDelegate = self
        wv.autoresizingMask = [.width, .height]
        wv.setValue(false, forKey: "drawsBackground")
        let ov = DragOverlayView(frame: .zero)
        ov.onClose = { [weak self] in self?.finish(nil) }
        ov.onDoubleClick = { [weak self] in self?.toggleMaximize() }
        ov.onButtonState = { [weak self] slot, state in
            self?.webView?.evaluateJavaScript("window.setBtnState && window.setBtnState('\(slot)','\(state)')")
        }
        let container = NSView(frame: frame)
        container.addSubview(wv); container.addSubview(ov)
        if Self.isAero && !fileManager && dialog == nil { addWin7Glass(to: container) }   // the blurred desktop under the glass, as real programs have it
        let p = KeyableWidgetPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .miniaturizable], backing: .buffered, defer: false)
        p.level = dialog == nil ? .normal : .floating
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.hidesOnDeactivate = false
        p.contentView = container
        // Each new window a little down and right of the last, as Windows cascaded them.
        let n = CGFloat(Self.windows.count - 1)
        if let vf = NSScreen.main?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: vf.minX + 120 + n * 24, y: vf.maxY - 60 - n * 24))
        }
        panel = p; webView = wv; overlay = ov
        fileObserver = NotificationCenter.default.addObserver(forName: .fileOperationsDidChange, object: nil, queue: .main) { [weak self] _ in self?.render() }
        // Resources, not Widgets: the XP title bar takes its buttons from Resources/Chrome/winxp.
        wv.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        let nc = NotificationCenter.default
        keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map {
            nc.addObserver(forName: $0, object: p, queue: .main) { _ in Self.changed() }
        }
        let wnc = NSWorkspace.shared.notificationCenter
        mountObservers = [
            wnc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in self?.render() },
            wnc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] n in
                (n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL).map { self?.lost($0, name: n.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String) }
            }]
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        Self.changed()
    }

    /// A disk went away: a window on it is back at Computer and says why, and no way back leads there.
    private func lost(_ volume: URL, name: String?) {
        func on(_ u: URL?) -> Bool { ExplorerListing.isOn(u, volume: volume) }
        back.removeAll(where: on); forward.removeAll(where: on)
        if on(searchBase) { searchBase = nil }
        if on(current) {
            current = fileManager ? URL(fileURLWithPath: "/") : nil
            gone = "\u{201C}\(name ?? volume.lastPathComponent)\u{201D} was removed. These are the drives that are connected now."
        }
        render()
    }

    /// Into its taskbar button: a borderless panel cannot miniaturise, so it is put away.
    private func minimize() { show(false) }
    private func restore() { show(true) }
    private func show(_ on: Bool) {
        minimized = !on
        guard let panel else { return }
        MinimizeZoom.shared.fly(panel, out: !on) { [weak self] out in
            guard let self, self.panel === panel else { return }   // closed on its way
            if out { panel.orderOut(nil) } else { NSApp.activate(ignoringOtherApps: true); panel.makeKeyAndOrderFront(nil) }
            Self.changed()
        }
    }

    /// Closes the window; a dialog answers its caller first.
    private func finish(_ result: URL?) {
        if let o = fileObserver { NotificationCenter.default.removeObserver(o) }
        fileObserver = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "explorer")
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        mountObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        mountObservers = []
        MinimizeZoom.shared.forget(panel)
        panel?.orderOut(nil)
        panel = nil; webView = nil
        query?.stop(); query = nil
        if let o = queryObserver { NotificationCenter.default.removeObserver(o) }
        Self.windows.removeAll { $0 === self }
        Self.changed()
        dialog?.completion(result)
    }

    private func layoutOverlay() {
        guard let wv = webView else { return }
        wv.evaluateJavaScript("window.regions()") { [weak self] r, _ in
            guard let self, let r = (r as? [NSNumber])?.map({ CGFloat(truncating: $0) }), r.count >= 8, let ov = self.overlay else { return }
            let tabY = r[1], tabH = r[3], H = wv.bounds.height
            // The title text only: the buttons at its right are the page's own (min, max, close).
            ov.frame = CGRect(x: r[0], y: H - (tabY + tabH), width: max(0, r[4] - 4 - r[0]), height: tabH)
            ov.closeRect = .zero
        }
    }

    private func toggleMaximize() {
        guard let p = panel, let screen = p.screen ?? NSScreen.main else { return }
        // Up to the taskbar, as Windows maximised (the Superbar is RetroMac's window, not the Dock).
        var vf = WorkArea.visible(of: screen)
        let strip = WorkArea.notchStrip(above: vf, on: screen)
        vf.size.height += strip
        if let bar = DockController.shared.currentDockFrame(), screen.frame.intersects(bar), bar.width >= bar.height, bar.midY < vf.midY {
            let top = max(vf.minY, bar.maxY); vf.size.height -= top - vf.minY; vf.origin.y = top
        }
        if let r = restoreFrame { p.setFrame(r, display: true, animate: true); restoreFrame = nil }
        else { restoreFrame = p.frame; p.setFrame(vf, display: true, animate: true) }
        self.strip = restoreFrame == nil ? 0 : strip
        webView?.evaluateJavaScript("window.setMax && window.setMax(\(restoreFrame != nil),\(self.strip))")   // 7 drops the frame's edges
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.layoutOverlay() }
    }

    // MARK: - Page

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript(RetroFrameTheme.widgetThemeJS(RetroFrameTheme.widgetKey()))   // setTheme, and Longhorn's Slate
        webView.evaluateJavaScript(Win98Scheme.widgetOverrideJS())   // the theme's title colours, as on its other windows
        BeWidgetChrome.dress(webView)
        webView.evaluateJavaScript("window.setEra95(\(Self.is95 && !fileManager), \(dialog == nil))")   // 95: every window explores (Maik)
        webView.evaluateJavaScript("window.setSeven(\(Self.isAero && !fileManager && dialog == nil), \(Self.isVista))")
        webView.evaluateJavaScript("window.setMax(\(restoreFrame != nil),\(strip))")
        if let d = dialog { send("window.setDialog", ["save": d.save, "name": d.name, "types": d.extensions]) }
        let mode = UserDefaults.standard.string(forKey: "explorerView") ?? "icons"
        webView.evaluateJavaScript("window.setView('\(mode)')")
        render(navigation: true)
        layoutOverlay()
    }

    /// Windows 95's Pentium 120 profile: what reading this place costs, for a navigation in a
    /// browsing window only. A local folder or My Computer; never a dialog, the floppy (it has
    /// its own drive), a network volume or another app's files (R04, H03).
    private func p120Wait(_ at: URL?) -> P120.Wait? {
        guard dialog == nil, Self.is95 else { return nil }
        guard let at else { return P120.shared.myComputer() }
        guard at.isFileURL, !FloppyLibrary.isOnFloppy(at),
              (try? at.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true else { return nil }
        return P120.shared.folder(at.standardizedFileURL.path)
    }

    private func send(_ fn: String, _ value: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: value), let s = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("\(fn)(\(s))")
    }

    /// The listing, built off the main thread (a big folder takes a moment), then shown.
    private func render(navigation: Bool = false) {
        // The disk was ejected under the window: back to My Computer, as Windows did on a refresh.
        if let c = folder, FloppyLibrary.isOnFloppy(c), FloppyDrive.shared.inserted?.path(of: c) == nil {
            current = fileManager ? URL(fileURLWithPath: "/") : nil
        }
        let at = current, own = dialog?.extensions
        let vista = Self.isVista && dialog == nil && !fileManager
        let tree = Self.is95 && dialog == nil, opened = treeOpened, closed = treeClosed
        let seven = Self.isAero && dialog == nil && !fileManager, libraries = Self.isSeven, found = found
        let searchIn = searchBase.map(ExplorerListing.placeTitle) ?? "Computer"
        let aqua = XPAqua.isOn && !XPBeOS.isOn && !fileManager, be = XPBeOS.isOn && !fileManager
        let folders = UserDefaults.standard.bool(forKey: "explorerFolders")
        renderSerial += 1
        let serial = renderSerial, wait = navigation ? p120Wait(at) : nil
        DispatchQueue.global(qos: .userInitiated).async {
            var listing = ExplorerListing.placeName(at).map { ExplorerListing.placePage($0, found: found, searchIn: searchIn) }
                ?? ExplorerListing.build(at, onlyExtensions: own)
            if aqua { listing = ExplorerListing.aqua(listing, at: at) }
            if be, at == nil { listing["items"] = ExplorerListing.xpGroups(listing["items"] as? [[String: Any]] ?? []) }
            if seven { listing.merge(ExplorerListing.seven(at, searchIn: searchIn, libraries: libraries)) { _, new in new } }
            if vista {
                if at == nil { listing.merge(ExplorerListing.vistaComputer(listing)) { _, new in new } }
                if folders {
                    listing["tree"] = ExplorerListing.tree95(for: at, opened: opened, closed: closed).filter { $0["special"] as? String != "control" }
                        .map { $0["name"] as? String == "My Computer" ? $0.merging(["name": "Computer"]) { _, new in new } : $0 }
                }
            }
            if tree {
                listing["tree"] = ExplorerListing.tree95(for: at, opened: opened, closed: closed)
                listing["title"] = "Exploring - " + (at.map(ExplorerListing.toWindows) ?? "My Computer")
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.current == at, self.renderSerial == serial else { return }
                let ops = FileOps.shared
                var page = listing
                // The apps wear the theme's icons; its icon cache lives on the main thread.
                var icons: [String: String] = [:]
                for item in listing["items"] as? [[String: Any]] ?? [] {
                    guard let key = item["icon"] as? String, key.hasPrefix("app:"), icons[key] == nil,
                          let bid = Bundle(url: URL(fileURLWithPath: String(key.dropFirst(4))))?.bundleIdentifier else { continue }
                    icons[key] = ExplorerListing.pngDataURL(ThemeManager.shared.icon(for: bid, size: aqua || be ? 96 : 32))
                }
                page["icons"] = icons
                page["canBack"] = !self.back.isEmpty
                page["p120"] = P120.shared.active && self.dialog == nil
                page["canForward"] = !self.forward.isEmpty
                page["canUp"] = at?.isFileURL == true
                // Back, Forward and the list beside them: the newest first, 0 is where the window is.
                let trail: [URL?] = self.forward + [at] + self.back.reversed()
                page["history"] = trail.enumerated().map { ["name": ExplorerListing.placeTitle($1), "step": self.forward.count - $0] as [String: Any] }
                if at == nil { page["gone"] = self.gone }
                page["folders"] = folders
                page["undo"] = ["can": ops.canUndo, "title": ops.undoTitle]
                page["canPaste"] = at?.isFileURL == true && !FileOps.pasteboardFiles().isEmpty
                page["cut"] = self.cut.map(\.path)
                page["select"] = self.pendingSelect
                if self.fileManager, let at { page.merge(ExplorerListing.fileManagerPage(at)) { _, new in new } }
                if let t = listing["title"] as? String, t != self.title { self.title = t; Self.changed() }
                self.pendingSelect = []
                // The profile's wait, counted from the navigation, not on top of the listing (R03).
                guard let wait, P120.shared.isCurrent(wait), wait.remaining() > 0 else {
                    self.send("window.render", page)
                    if let wait { P120.shared.shown(wait) }
                    return
                }
                self.busy?.end()
                let busy = BusyPointer(window: self.panel, wait: wait)
                self.busy = busy
                DispatchQueue.main.asyncAfter(deadline: .now() + wait.remaining()) { [weak self] in
                    busy.end()
                    guard let self, self.renderSerial == serial, self.current == at else { return }
                    self.send("window.render", page)
                    P120.shared.shown(wait)
                }
            }
        }
    }

    private func go(_ url: URL?, record: Bool = true) {
        gone = ""
        let url = fileManager ? (url ?? URL(fileURLWithPath: "/")) : url   // File Manager always shows a drive
        if record, url != current { back.append(current); forward.removeAll() }
        // Into a folder on the floppy: the head reads its directory first, as a drive took a moment.
        if let u = url, u != current, FloppyLibrary.isOnFloppy(u) {
            current = u
            FloppySound.shared.accessDisk()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.render() }
            return
        }
        current = url
        if Self.isAero, let u = url, u.isFileURL { ExplorerListing.noteRecent(u) }
        render(navigation: true)
    }

    /// 7's search box: the file names in the folder shown (all four libraries from Libraries) through
    /// Spotlight, shown as Search Results; an empty box goes back to where the search began.
    private func search(_ text: String) {
        query?.stop(); query = nil
        if let o = queryObserver { NotificationCenter.default.removeObserver(o); queryObserver = nil }
        let t = text.trimmingCharacters(in: .whitespaces)
        let searching = ExplorerListing.placeName(current) == "search"
        if t.isEmpty { if searching { go(searchBase, record: false) }; return }
        if !searching { searchBase = current }
        find(NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, t), in: ExplorerListing.searchScopes(searchBase), place: "search")
    }

    /// Vista's Recently Changed: the last 30 days' files in the user's own folders, the newest first.
    private func recentlyChanged() {
        query?.stop(); query = nil
        if let o = queryObserver { NotificationCenter.default.removeObserver(o); queryObserver = nil }
        let since = Date().addingTimeInterval(-30 * 86400) as NSDate
        find(NSPredicate(format: "%K >= %@ && %K != 'public.folder'", NSMetadataItemFSContentChangeDateKey, since, NSMetadataItemContentTypeKey),
             in: ExplorerListing.searchScopes(ExplorerListing.place("libraries")), place: "changed")
    }

    private func find(_ what: NSPredicate, in scopes: [Any], place: String) {
        let q = NSMetadataQuery()
        q.predicate = what
        q.searchScopes = scopes
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        queryObserver = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self, weak q] _ in
            guard let self, let q, q === self.query else { return }
            q.stop()
            self.found = (0..<min(q.resultCount, 300)).compactMap { (q.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String }
                .map { URL(fileURLWithPath: $0) }
            self.go(ExplorerListing.place(place), record: ExplorerListing.placeName(self.current) != place)
        }
        query = q
        q.start()
    }

    // MARK: - Messages from the page

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let b = message.body as? [String: Any], let a = b["a"] as? String else { return }
        let paths = (b["paths"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
        let path = (b["path"] as? String).map { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } ?? nil
        let ops = FileOps.shared
        switch a {
        case "close": finish(nil)
        case "min": if dialog == nil { minimize() }
        case "max": toggleMaximize()
        case "sysmenu":   // Windows XP · BeOS: the picture in the tab
            guard XPBeOS.isOn, let f = panel?.frame else { return }
            PlatinumMenuController.shared.show(XPBeOS.windowMenu(zoomed: restoreFrame != nil) { [weak self] k in
                switch k { case .close: self?.finish(nil); case .minimize: self?.minimize(); default: self?.toggleMaximize() }
            }, below: NSRect(x: f.minX, y: f.maxY - strip - BeLook.tabHeight, width: BeLook.tabHeight, height: BeLook.tabHeight), look: .be)
        case "view": UserDefaults.standard.set(b["mode"] as? String, forKey: "explorerView")
        case "nav": go(path)
        case "tree":   // 95's tree: a folder's + or - box
            let p = b["path"] as? String ?? ""
            if b["open"] as? Bool == true { treeOpened.remove(p); treeClosed.insert(p) } else { treeClosed.remove(p); treeOpened.insert(p) }
            render()
        case "up":
            if let c = folder {
                let top = c.path == "/" || c.deletingLastPathComponent().path == "/Volumes" || ExplorerListing.isInsertedFloppy(c)
                if top { if !fileManager { go(nil) } } else { go(c.deletingLastPathComponent()) }
            }
        case "back": if let u = back.popLast() { forward.append(current); go(u, record: false) }
        case "forward": if let u = forward.popLast() { back.append(current); go(u, record: false) }
        case "history":   // several steps at once; negative is back
            var n = b["step"] as? Int ?? 0, to = current
            while n < 0, let u = back.popLast() { forward.append(to); to = u; n += 1 }
            while n > 0, let u = forward.popLast() { back.append(to); to = u; n -= 1 }
            go(to, record: false)
        case "folders":
            UserDefaults.standard.set(b["open"] as? Bool == true, forKey: "explorerFolders")
            render()
        case "system": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.SystemProfiler.AboutExtension")!)
        case "home": go(FileManager.default.homeDirectoryForCurrentUser)
        case "eject": if let u = path { EjectableDrives.shared.eject(u) }
        case "shared": go(URL(fileURLWithPath: "/Users/Shared"))
        case "printers": XPAqua.openPane("com.apple.Print-Scan-Settings.extension")
        case "tv": DesktopLauncher.launch(DockThemeConfig.DesktopIconEntry(name: "TV", icon: "tv.png", type: "tvfolder"))
        case "programs": go(URL(fileURLWithPath: "/Applications"))
        case "public": go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Public"))
        case "changed": recentlyChanged()
        case "address":
            let text = b["text"] as? String ?? ""
            if let u = ExplorerListing.fromWindows(text) { go(u) }
            else if Self.isAero, text.caseInsensitiveCompare("Computer") == .orderedSame { go(nil) }
            else if Self.isSeven, let p = ExplorerListing.placeNamed(text) { go(p) }
            else if let t = RunTarget.resolve(text), case .url(let u) = t { NSWorkspace.shared.open(u) }
            else { alert("Cannot find \u{2018}\(text)\u{2019}. Make sure the path is correct.") }
        case "open": if let u = path { open(u) }
        case "accept": accept(b["name"] as? String ?? "", selected: path)
        case "newFolder":
            guard let c = folder else { return }
            // File Manager's Create Directory names it first; on a DOS disk in DOS's form.
            var name = (b["name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? "New Folder"
            if fileManager, FloppyLibrary.isOnFloppy(c) {
                name = name.uppercased()
                guard FAT12.isShortName(name) else { msgBox("File Manager", "Unable to create directory.\n\nThe name \(name) is not a valid MS-DOS name."); return }
            }
            guard !name.isEmpty, !name.contains("/"), !name.contains(":") else { return }
            if FloppyLibrary.isOnFloppy(c), FloppyDrive.shared.check(newFolder: name, in: c) != .ok {
                msgBox(fileManager ? "File Manager" : "Error", fileManager ? "Unable to create directory." : "Unable to create \u{201C}\(name)\u{201D}.\n\nThe directory or file cannot be created.")
                return
            }
            ops.newFolder(in: c, base: name) { [weak self] o in self?.pendingSelect = o.results.map(\.path); self?.render() }
        case "rename":
            guard let u = path else { return }
            // In My Computer A: is renamed as Windows did it: the disk's label, eleven capitals.
            if ExplorerListing.isInsertedFloppy(u), var disk = FloppyDrive.shared.inserted {
                let label = String((b["name"] as? String ?? "").uppercased().trimmingCharacters(in: .whitespaces).prefix(11))
                if !label.isEmpty, label != disk.label { disk.label = label; try? FloppyLibrary.save(disk); FloppyDrive.shared.relabelled(disk) }
                render(); return
            }
            // A Mac volume keeps its name: renaming its root would mean renaming the disk.
            if u.path == "/" || u.deletingLastPathComponent().path == "/Volumes" { render(); return }
            switch RenameRules.check(original: u.lastPathComponent, typed: b["name"] as? String ?? "", isFolder: FileOperations.isPlainFolder(u)) {
            case .unchanged: render()
            case .invalid(let why): alert(why); render()
            case .accept(var name):
                if fileManager, FloppyLibrary.isOnFloppy(u) {
                    name = name.uppercased()
                    guard FAT12.isShortName(name) else { msgBox("Error Renaming File", "Cannot rename \(u.lastPathComponent): The name \(name) is not a valid MS-DOS name."); render(); return }
                }
                // On the floppy a longer name can take directory entries the disk no longer has.
                if FloppyLibrary.isOnFloppy(u), FloppyDrive.shared.check(rename: u, to: name) != .ok {
                    msgBox("Error Renaming File", "Cannot rename \(u.lastPathComponent): The directory or file cannot be created."); render(); return
                }
                ops.rename(u, to: name) { [weak self] o in self?.pendingSelect = o.results.map(\.path) }
            case .confirmExtensionChange:
                let ask = NSAlert()
                ask.messageText = "Rename"
                ask.informativeText = "If you change a filename extension, the file may become unusable.\n\nAre you sure you want to change it?"
                ask.addButton(withTitle: "Yes"); ask.addButton(withTitle: "No")
                if ask.runModal() == .alertFirstButtonReturn {
                    ops.rename(u, to: (b["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                } else { render() }
            }
        case "delete":
            guard !paths.isEmpty else { return }
            let ask = NSAlert()
            ask.messageText = paths.count == 1 ? "Confirm File Delete" : "Confirm Multiple File Delete"
            if fileManager {   // File Manager named the file by its full path
                ask.messageText = "Confirm File Delete"
                ask.informativeText = paths.count == 1 ? "Delete \(ExplorerListing.toWindows(paths[0]))?" : "Delete these \(paths.count) files?"
                ask.addButton(withTitle: "Yes"); ask.addButton(withTitle: "No")
                if ask.runModal() == .alertFirstButtonReturn { ops.trash(paths) }
                return
            }
            // A floppy had no Recycle Bin; RetroMac still puts the file in the Mac's Trash.
            let bin = paths.contains(where: FloppyLibrary.isOnFloppy) ? "" : " to the Recycle Bin"
            ask.informativeText = paths.count == 1 ? "Are you sure you want to \(bin.isEmpty ? "delete" : "send") \u{2018}\(paths[0].lastPathComponent)\u{2019}\(bin)?"
                : "Are you sure you want to \(bin.isEmpty ? "delete" : "send") these \(paths.count) items\(bin)?"
            ask.addButton(withTitle: "Yes"); ask.addButton(withTitle: "No")
            guard ask.runModal() == .alertFirstButtonReturn else { return }
            ops.trash(paths)
        case "copy": cut = []; FileOps.putOnPasteboard(paths); render()
        case "cut": cut = paths; FileOps.putOnPasteboard(paths); render()
        case "paste":
            guard let c = folder else { return }
            let urls = FileOps.pasteboardFiles()
            let moving = !cut.isEmpty && Set(cut) == Set(urls)
            cut = []
            transfer(urls, to: c, copy: !moving)
        case "dragStart": if let wv = webView as? ExplorerWebView { ExplorerWebView.pageDrag = (wv, paths) }
        case "dragEnd": if ExplorerWebView.pageDrag?.source === webView { ExplorerWebView.pageDrag = nil }
        case "drop":
            guard let to = (b["to"] as? String).map({ URL(fileURLWithPath: $0) }) ?? folder, !paths.isEmpty else { return }
            transfer(paths, to: to, copy: b["copy"] as? Bool == true)
        case "floppy": openFloppy()
        case "msg":
            msgText = b["text"] as? String ?? ""
            if let id = b["id"] as? Int, let reply = messages.removeValue(forKey: id) { reply(b["choice"] as? Int ?? -1) }
        case "label": relabel(b["text"] as? String ?? "")
        case "transferTo":   // File Manager's Move… and Copy…: a path typed the DOS way
            let text = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard !paths.isEmpty, !text.isEmpty else { return }
            if let to = ExplorerListing.fromWindows(text) ?? folder.flatMap({ c in ExplorerListing.fromWindows(ExplorerListing.toWindows(c) + "\\" + text) }) {
                transfer(paths, to: to, copy: b["copy"] as? Bool == true)
            } else { msgBox(b["copy"] as? Bool == true ? "Error Copying File" : "Error Moving File", "Cannot find \(text): Path not found.") }
        case "undo": ops.undo()
        case "redo": ops.redo()
        case "props": if let u = path { properties(u) }
        case "picture": if let u = path, P120Pictures.isPicture(u) { P120Pictures.shared.show(u) }
        case "mydocs": go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
        case "desktop": go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop"))
        case "recycle": DesktopLauncher.launch(DockThemeConfig.DesktopIconEntry(name: "Recycle Bin", icon: "", type: "trash"))
        case "control": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)
        case "about": NSApp.sendAction(Selector(("showAbout")), to: nil, from: nil)
        case "refresh": render()
        case "search": search(b["text"] as? String ?? "")
        case "libraries", "favorites", "recent", "homegroup", "network": go(ExplorerListing.place(a))
        case "downloads": go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"))
        case _ where ExplorerListing.libraries.contains { $0.key == a }:
            go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(ExplorerListing.libraries.first { $0.key == a }!.folder))
        default: break
        }
    }

    /// Copy or move, the floppy's way where one is involved: onto it only what fits, off it always a copy.
    private func transfer(_ urls: [URL], to: URL, copy: Bool) {
        let done: (OperationOutcome) -> Void = { [weak self] o in self?.pendingSelect = o.results.map(\.path) }
        if FloppyLibrary.isOnFloppy(to) {
            // Within the disk a drag moves, as on any drive; onto it from elsewhere it copies.
            let move = !copy && urls.allSatisfy(FloppyLibrary.isOnFloppy)
            let dos = fileManager && !move   // Windows 3.1 knew 8.3 names only
            switch FloppyDrive.shared.check(urls, into: to, moving: move, dos: dos) {
            case .ok:
                let renames = dos ? FloppyDrive.shared.renames(urls, into: to) : []
                guard !renames.isEmpty else { FloppyDrive.shared.write(urls, into: to, move: move, dos: dos, done: done); return }
                let list = renames.prefix(8).map { "\($0.from)  \u{2192}  \($0.to)" }.joined(separator: "\n") + (renames.count > 8 ? "\n\u{2026}" : "")
                msgBox("Copy", "MS-DOS disks take names of eight letters and three. These will be copied as:\n\n\(list)",
                       icon: "info", buttons: ["OK", "Cancel"]) { choice in
                    if choice == 0 { FloppyDrive.shared.write(urls, into: to, move: move, dos: dos, done: done) }
                }
            // Windows' own wording (Microsoft KB 188128, 188074); a file bigger than a whole disk gets the first.
            case .notEnoughSpace(let n):
                let size = urls.first { $0.lastPathComponent == n }.flatMap(FAT12.node).map(FAT12.clusters) ?? 0
                msgBox("Error Copying File", size > FAT12.clusters
                       ? "The file being copied is too large for the destination drive. If possible, insert a higher-capacity disk."
                       : "Cannot create or replace \(n): There is not enough free disk space.")
            // What a full root directory said (224 entries, long names taking more; KB Q120138).
            case .directoryFull(let n): msgBox("Error Copying File", "Cannot copy \(n): The directory or file cannot be created.")
            case .unsupported(let n): msgBox("Error Copying File", "Cannot copy \(n): RetroMac's floppy disks can't hold links or packages.")
            }
            return
        }
        copy || urls.contains(where: FloppyLibrary.isOnFloppy) ? FileOps.shared.copy(urls, to: to, done: done) : FileOps.shared.move(urls, to: to, done: done)
    }

    /// A: with a disk opens it; without, Windows asks for one, and Retry looks again.
    private func openFloppy() {
        if let disk = FloppyDrive.shared.inserted { FloppySound.shared.accessDisk(); go(disk.files); return }
        // An empty drive: the hourglass and the head searching first, then Windows says so.
        FloppySound.shared.searchEmpty(FloppySound.hourglass) { [weak self] in self?.noDisk() }
    }

    private func noDisk() {
        if fileManager {   // Windows 3.x's system error (Microsoft KB Q46409, Q59664)
            msgBox("System Error", "Cannot read from drive A:", buttons: ["Cancel", "Retry"]) { [weak self] choice in
                if choice == 1 { self?.openFloppy() }
            }
            return
        }
        // Microsoft KB Q166013's wording.
        msgBox("A:\\", "A:\\ is not accessible.\n\nThe device is not ready.", buttons: ["Retry", "Cancel"]) { [weak self] choice in
            if choice == 0 { self?.openFloppy() }
        }
    }

    /// The system's own message box, drawn by the page; `reply` gets the button's index.
    private var messages: [Int: (Int) -> Void] = [:]
    /// What was typed into the last message box with a field.
    private var msgText = ""
    private var lastMessage = 0
    private func msgBox(_ title: String, _ text: String, icon: String = "error", buttons: [String] = ["OK"], input: String? = nil, reply: ((Int) -> Void)? = nil) {
        lastMessage += 1
        messages[lastMessage] = reply ?? { _ in }
        if input == nil { NSSound.beep() }
        var m: [String: Any] = ["id": lastMessage, "title": title, "text": text, "icon": icon, "buttons": buttons]
        if let input { m["input"] = input }
        send("window.msgBox", m)
    }

    /// Disk ▸ Label Disk… on the floppy: the label a FAT volume could hold, eleven characters.
    private func relabel(_ text: String) {
        guard var disk = FloppyDrive.shared.inserted, let c = folder, FloppyLibrary.isOnFloppy(c) else { return }
        let label = String(text.uppercased().trimmingCharacters(in: .whitespaces).prefix(11))
        guard !label.isEmpty else { return }
        disk.label = label
        try? FloppyLibrary.save(disk)
        FloppyDrive.shared.relabelled(disk)
        render()
    }

    private func open(_ u: URL) {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir)
        let isPackage = (try? u.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
        if isDir.boolValue && !isPackage { go(u); return }
        if let d = dialog, !d.save { finish(u); return }    // the Open dialog's double-click
        if let id = TVFolder.bookmarkID(of: u) { NotificationCenter.default.post(name: .init("openTVBookmark"), object: id); return }
        if dialog == nil { NSWorkspace.shared.open(u) }
    }

    /// The dialog's Open or Save button. Save checks the name and asks before replacing.
    private func accept(_ typed: String, selected: URL?) {
        guard let d = dialog else { return }
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.save {
            if let s = selected { open(s); return }
            if let u = ExplorerListing.fromWindows(name) ?? folder.map({ $0.appendingPathComponent(name) }), FileManager.default.fileExists(atPath: u.path) { open(u) }
            else { alert("\(name)\nFile not found.\nPlease verify the correct file name was given.") }
            return
        }
        guard let folder else { alert("Choose a folder to save in."); return }
        guard !name.isEmpty, !name.contains("/"), !name.contains(":"), !name.hasPrefix(".") else { alert("The file name is not valid."); return }
        var target = folder.appendingPathComponent(name)
        if target.pathExtension.isEmpty, let ext = d.extensions.first { target.appendPathExtension(ext) }
        if FileManager.default.fileExists(atPath: target.path) {
            let ask = NSAlert()
            ask.messageText = "Save As"
            ask.informativeText = "\(target.lastPathComponent) already exists.\nDo you want to replace it?"
            ask.addButton(withTitle: "Yes"); ask.addButton(withTitle: "No")
            guard ask.runModal() == .alertFirstButtonReturn else { return }
        }
        finish(target)
    }

    private func properties(_ u: URL) {
        let v = try? u.resourceValues(forKeys: [.localizedTypeDescriptionKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey, .isDirectoryKey])
        let size: String
        if v?.isDirectory == true {
            let total = FileCopy.totalSize(of: u, control: OperationControl())
            size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
        } else {
            size = ByteCountFormatter.string(fromByteCount: Int64(v?.fileSize ?? 0), countStyle: .file)
        }
        func date(_ d: Date?) -> String { d.map { DateFormatter.localizedString(from: $0, dateStyle: .long, timeStyle: .short) } ?? "" }
        let a = NSAlert()
        a.messageText = "\(u.lastPathComponent) Properties"
        a.informativeText = "Type:\t\(v?.localizedTypeDescription ?? "")\nLocation:\t\(ExplorerListing.toWindows(u.deletingLastPathComponent()))\nSize:\t\(size)\n\nCreated:\t\(date(v?.creationDate))\nModified:\t\(date(v?.contentModificationDate))"
        a.runModal()
    }

    private func alert(_ text: String) {
        let a = NSAlert(); a.alertStyle = .warning; a.messageText = dialog == nil ? "Explorer" : (dialog!.save ? "Save As" : "Open")
        a.informativeText = text
        a.runModal()
    }
}

/// What a folder (or My Computer) shows, as the page wants it, and the Windows spelling of paths.
enum ExplorerListing {
    static func build(_ folder: URL?, onlyExtensions: [String]?) -> [String: Any] {
        guard let folder else { return myComputer() }
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: itemKeys, options: [.skipsHiddenFiles])) ?? []
        var items: [[String: Any]] = []
        for u in urls {
            let v = try? u.resourceValues(forKeys: Set(itemKeys))
            let isDir = v?.isDirectory == true, isPkg = v?.isPackage == true
            if let only = onlyExtensions, !isDir || isPkg, !only.isEmpty, !only.contains(u.pathExtension.lowercased()) { continue }
            items.append(item(u, v))
        }
        items.sort { a, b in
            let fa = a["folder"] as? Bool == true, fb = b["folder"] as? Bool == true
            if fa != fb { return fa }
            return (a["name"] as? String ?? "").localizedStandardCompare(b["name"] as? String ?? "") == .orderedAscending
        }
        let free = isInsertedFloppy(folder) ? FloppyDrive.shared.inserted?.usage.free
            : (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        return ["title": title(folder), "address": toWindows(folder), "path": folder.path, "items": items, "role": role(folder),
                "free": free.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""]
    }

    private static let itemKeys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey, .isHiddenKey, .contentTypeKey]

    /// One file or folder as the page lists it.
    static func item(_ u: URL, _ values: URLResourceValues? = nil) -> [String: Any] {
        let v = values ?? (try? u.resourceValues(forKeys: Set(itemKeys)))
        let isDir = v?.isDirectory == true, isPkg = v?.isPackage == true
        let isApp = u.pathExtension == "app"
        let icon = isApp ? "app:" + u.path : isDir && !isPkg ? "folder" : kind(v?.contentType, ext: u.pathExtension)
        return [
            "name": isApp ? u.deletingPathExtension().lastPathComponent : u.lastPathComponent,
            "path": u.path, "folder": isDir && !isPkg, "icon": icon,
            "size": isDir ? -1 : Int64(v?.fileSize ?? 0),
            "type": isDir && !isPkg ? "File Folder" : (v?.localizedTypeDescription ?? "File"),
            "mod": (v?.contentModificationDate ?? .distantPast).timeIntervalSince1970,
        ]
    }

    // MARK: Windows 7's places

    /// 7's Libraries in its English order, each the Mac folder it shows.
    static let libraries: [(key: String, title: String, folder: String)] = [
        ("documents", "Documents", "Documents"), ("music", "Music", "Music"), ("pictures", "Pictures", "Pictures"), ("videos", "Videos", "Movies")]
    static let scheme = "explorer"
    private static let placeTitles = ["libraries": "Libraries", "favorites": "Favorites", "recent": "Recent Places", "homegroup": "Homegroup", "network": "Network", "changed": "Recently Changed"]
    static func place(_ name: String) -> URL { URL(string: "\(scheme)://\(name)")! }
    static func placeName(_ u: URL?) -> String? { u?.scheme == scheme ? u?.host : nil }
    static func placeNamed(_ text: String) -> URL? {
        placeTitles.first { $0.value.caseInsensitiveCompare(text.trimmingCharacters(in: .whitespaces)) == .orderedSame }.map { place($0.key) }
    }
    /// What the search box says it searches: "Search Libraries", "Search Computer", "Search Music"….
    static func placeTitle(_ u: URL?) -> String {
        guard let u else { return "Computer" }
        if let n = placeName(u) { return placeTitles[n] ?? "Computer" }
        if let lib = library(of: u), lib.base.path == u.standardizedFileURL.path { return lib.title }
        return title(u)
    }
    private static func library(of u: URL) -> (key: String, title: String, base: URL)? {
        let home = FileManager.default.homeDirectoryForCurrentUser, p = u.standardizedFileURL.path
        for l in libraries {
            let base = home.appendingPathComponent(l.folder).standardizedFileURL
            if p == base.path || p.hasPrefix(base.path + "/") { return (l.key, l.title, base) }
        }
        return nil
    }

    /// Where 7's search looks from `u`: the four libraries from Libraries, the whole Mac from Computer, else the folder.
    static func searchScopes(_ u: URL?) -> [Any] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch placeName(u) {
        case "libraries": return libraries.map { home.appendingPathComponent($0.folder) }
        case .some: return [home]
        case nil: return u.map { [$0] } ?? [NSMetadataQueryLocalComputerScope]
        }
    }

    /// Recent Places: the folders the Explorer showed last, newest first.
    static func noteRecent(_ u: URL) {
        var list = UserDefaults.standard.stringArray(forKey: "explorerRecentPlaces") ?? []
        list.removeAll { $0 == u.path }
        list.insert(u.path, at: 0)
        UserDefaults.standard.set(Array(list.prefix(20)), forKey: "explorerRecentPlaces")
    }

    /// A place of 7's without files of its own; `links` keeps Delete and Cut off what only stands for a folder.
    static func placePage(_ name: String, found: [URL], searchIn: String) -> [String: Any] {
        func link(_ title: String, _ special: String, _ icon: String, _ sub: String) -> [String: Any] {
            ["name": title, "path": "", "special": special, "folder": true, "icon": icon, "size": -1, "type": sub, "mod": 0]
        }
        var items: [[String: Any]] = [], note = "", tiles = true
        switch name {
        case "libraries": items = libraries.map { link($0.title, $0.key, $0.key, "Library") }
        case "favorites": items = [link("Desktop", "desktop", "desktop7", "Shortcut"), link("Downloads", "downloads", "downloads7", "Shortcut"),
                                   link("Recent Places", "recent", "recent7", "Shortcut")]
        case "recent":
            tiles = false
            items = (UserDefaults.standard.stringArray(forKey: "explorerRecentPlaces") ?? [])
                .filter { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue }
                .map { item(URL(fileURLWithPath: $0)) }
        case "homegroup": note = "There is currently no homegroup on the network."
        case "network":
            for v in volumes() where (try? v.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == false {
                items.append(["name": FileManager.default.displayName(atPath: v.path), "path": v.path, "folder": true, "icon": "network",
                              "size": -1, "type": "Network Drive", "mod": 0])
            }
            note = "No network locations are connected."
        case "changed": tiles = false; items = found.map { item($0) }; note = "No files were changed in the last 30 days."
        case "search": tiles = false; items = found.map { item($0) }; note = "No items match your search."
        default: break
        }
        let title = name == "search" ? "Search Results in \(searchIn)" : placeTitles[name] ?? name
        var page: [String: Any] = ["title": title, "address": title, "path": "", "items": items, "place": name,
                                   "links": !["search", "changed"].contains(name), "note": note, "free": ""]
        if tiles { page["view"] = "tiles" }
        return page
    }

    /// What 7's window shows around the files: the breadcrumb, its icon, the details pane's icon, the
    /// navigation pane's row for the place, and the search box's place.
    /// `libraries`: 7 shows a folder of Documents, Music, Pictures or Videos under Libraries; Vista had none.
    static func seven(_ at: URL?, searchIn: String, libraries: Bool = true) -> [String: Any] {
        func crumb(_ name: String, path: String = "", special: String? = nil) -> [String: Any] {
            var c: [String: Any] = ["name": name, "path": path]
            if let special { c["special"] = special }
            return c
        }
        guard let at else {
            return ["title": "Computer", "address": "Computer", "crumbs": [crumb("Computer")], "placeIcon": "computer", "detIcon": "computer", "nav": "mycomputer", "searchIn": "Computer", "view": "tiles"]
        }
        if let n = placeName(at) {
            let icon = ["libraries": "library", "favorites": "star", "homegroup": "homegroup", "network": "network", "recent": "recent7"][n] ?? "folder"
            let crumbs = n == "search" ? [crumb("Search Results in \(searchIn)")] : [crumb(placeTitles[n] ?? n, special: n)]
            return ["crumbs": crumbs, "placeIcon": icon, "detIcon": icon, "nav": n == "search" ? "" : n, "searchIn": n == "search" ? searchIn : placeTitles[n] ?? n]
        }
        let p = at.standardizedFileURL.path, home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        var crumbs: [[String: Any]], base: URL, placeIcon: String, nav = ""
        if libraries, let lib = library(of: at) {
            crumbs = [crumb("Libraries", special: "libraries"), crumb(lib.title, special: lib.key)]
            base = lib.base; placeIcon = "library"
            if p == base.path { nav = lib.key }
        } else {
            base = driveRoot(of: at).standardizedFileURL
            crumbs = [crumb("Computer"), crumb(title(base), path: base.path)]
            placeIcon = "computer"
            nav = ["Desktop": "desktop", "Downloads": "downloads", "Documents": "documents", "Pictures": "pictures", "Music": "music", "Public": "public"]
                .first { home + "/" + $0.key == p }?.value ?? ""
        }
        var walk = base
        for part in p.dropFirst(base.path.count).split(separator: "/") {
            walk.appendPathComponent(String(part))
            crumbs.append(crumb(FileManager.default.displayName(atPath: walk.path), path: walk.path))
        }
        let lib = libraries ? library(of: at) : nil
        let detIcon = lib != nil && p == lib!.base.path ? lib!.key : p == base.path && lib == nil ? (p == "/" ? "sysdrive" : "drive") : "folder"
        return ["crumbs": crumbs, "placeIcon": placeIcon, "detIcon": detIcon, "nav": nav, "searchIn": placeTitle(at)]
    }

    /// My Computer: the drives, then Control Panel.
    static func myComputer() -> [String: Any] {
        var items: [[String: Any]] = []
        if FloppyDrive.isAvailable { items.append(floppyItem()) }
        for (i, v) in volumes().enumerated() {
            let r = try? v.resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsRemovableKey,
                                                    .volumeIsEjectableKey, .volumeIsLocalKey, .volumeTypeNameKey])
            let letter = String(UnicodeScalar(UInt8(67 + i)))   // C:, D:, E:…
            let (icon, type) = driveKind(typeName: r?.volumeTypeName, isLocal: r?.volumeIsLocal ?? true,
                                         isRemovable: r?.volumeIsRemovable == true || r?.volumeIsEjectable == true)
            items.append(["name": "\(r?.volumeName ?? v.lastPathComponent) (\(letter):)", "path": v.path, "folder": true,
                          "icon": icon, "size": -1, "type": type,
                          "mod": 0, "total": r?.volumeAvailableCapacity == nil ? 0 : Int64(r?.volumeTotalCapacity ?? 0), "freeBytes": Int64(r?.volumeAvailableCapacity ?? 0)])
        }
        items.append(["name": "Control Panel", "path": "", "special": "control", "folder": false, "icon": "control", "size": -1, "type": "System Folder", "mod": 0])
        return ["title": "My Computer", "address": "My Computer", "path": "", "items": items, "free": ""]
    }

    /// Windows XP · Aqua: My Computer holds the places beside the drives (Icons/Explorer.png), and
    /// a drive says whether it can be ejected.
    static func aqua(_ page: [String: Any], at: URL?) -> [String: Any] {
        var page = page
        guard let at else {
            var items = (page["items"] as? [[String: Any]] ?? []).map { it in
                var it = it
                if let p = it["path"] as? String, !p.isEmpty, EjectableDrives.canEject(URL(fileURLWithPath: p)) { it["eject"] = true }
                return it
            }
            func place(_ title: String, _ special: String, _ icon: String? = nil, _ type: String = "System Folder") -> [String: Any] {
                ["name": title, "path": "", "special": special, "folder": false, "icon": icon ?? special, "size": -1, "type": type, "mod": 0]
            }
            items.insert(place("Network", "network"), at: items.firstIndex { $0["special"] as? String == "control" } ?? items.count)
            items += [place("Printers", "printers"), place("My Documents", "mydocs", nil, "File Folder"), place("My Pictures", "pictures", nil, "File Folder"),
                      place("My Music", "music", nil, "File Folder"), place("Shared Documents", "shared", nil, "File Folder"),
                      place("Applications", "programs", nil, "File Folder"), place("TV", "tv", nil, "Program")]
            page["items"] = items
            return page
        }
        if at.isFileURL, let v = (try? at.resourceValues(forKeys: [.volumeURLKey]))?.volume, EjectableDrives.canEject(v) { page["eject"] = v.path }
        return page
    }

    /// My Computer as XP sorted it: the drives by kind, then what is no drive.
    static func xpGroups(_ items: [[String: Any]]) -> [[String: Any]] {
        let kinds = ["drive": "Hard Disk Drives", "removable": "Devices with Removable Storage", "cd": "Devices with Removable Storage",
                     "floppy": "Devices with Removable Storage", "netdrive": "Network Drives"]
        let all = items.map { it in it.merging(["group": kinds[it["icon"] as? String ?? ""] ?? "Other"]) { _, new in new } }
        return ["Hard Disk Drives", "Devices with Removable Storage", "Network Drives", "Other"].flatMap { g in all.filter { $0["group"] as? String == g } }
    }

    /// Vista's Computer: the drives by kind, only the kinds there are, and the machine in the details pane.
    static func vistaComputer(_ page: [String: Any]) -> [String: Any] {
        let kinds = ["drive": "Hard Disk Drives", "removable": "Devices with Removable Storage", "cd": "Devices with Removable Storage",
                     "floppy": "Devices with Removable Storage", "netdrive": "Network Location"]
        let order = ["Hard Disk Drives", "Devices with Removable Storage", "Network Location"]
        let items = (page["items"] as? [[String: Any]] ?? []).compactMap { it in
            kinds[it["icon"] as? String ?? ""].map { kind in it.merging(["group": kind]) { _, new in new } }
        }
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var cpu = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &cpu, &size, nil, 0)
        return ["items": order.flatMap { g in items.filter { $0["group"] as? String == g } },
                "machine": ["name": Host.current().localizedName ?? "Computer",
                            "lines": ["Processor: \(String(cString: cpu))",
                                      "Memory: \(ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))"]] as [String: Any]]
    }

    static func isOn(_ u: URL?, volume: URL) -> Bool {
        guard let u, u.isFileURL else { return false }
        let p = u.standardizedFileURL.path, v = volume.standardizedFileURL.path
        return v != "/" && (p == v || p.hasPrefix(v + "/"))
    }

    // MARK: Windows 3.1 File Manager

    /// What File Manager shows besides the files: the drive bar, the drive's label and space,
    /// and the directory tree down to `folder`, each folder on the way open.
    static func fileManagerPage(_ folder: URL) -> [String: Any] {
        let root = driveRoot(of: folder)
        let letter = toWindows(root).prefix(1).lowercased()
        let label: String, free: Int64, total: Int64
        if isInsertedFloppy(root), let disk = FloppyDrive.shared.inserted {
            label = disk.label.uppercased(); free = disk.usage.free; total = FAT12.capacity
        } else {
            let v = try? root.resourceValues(forKeys: [.volumeNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
            label = (v?.volumeName ?? "").uppercased(); free = Int64(v?.volumeAvailableCapacity ?? 0); total = Int64(v?.volumeTotalCapacity ?? 0)
        }
        func kb(_ n: Int64) -> String { NumberFormatter.localizedString(from: NSNumber(value: n / 1024), number: .decimal) + "KB" }
        return ["drives": fileManagerDrives(), "tree": tree(for: folder, root: root), "drive": letter,
                "volume": "\(letter.uppercased()): [\(label)]", "space": "\(letter.uppercased()): \(kb(free)) free, \(kb(total)) total"]
    }

    /// The drive bar: a (the floppy, when the theme's machine has one), then c, d… as My Computer has them.
    static func fileManagerDrives() -> [[String: Any]] {
        var out: [[String: Any]] = []
        if FloppyDrive.isAvailable {
            out.append(["letter": "a", "icon": "drive-floppy", "path": FloppyDrive.shared.inserted?.files.path ?? ""])
        }
        for (i, v) in volumes().enumerated() {
            let r = try? v.resourceValues(forKeys: [.volumeIsLocalKey, .volumeTypeNameKey])
            let kind = driveKind(typeName: r?.volumeTypeName, isLocal: r?.volumeIsLocal ?? true, isRemovable: false).icon
            out.append(["letter": String(UnicodeScalar(UInt8(99 + i))), "icon": kind == "cd" ? "drive-cd" : kind == "netdrive" ? "drive-net" : "drive-hard", "path": v.path])
        }
        return out
    }

    /// The disk, volume or startup disk `u` lies on.
    static func driveRoot(of u: URL) -> URL {
        if let files = FloppyDrive.shared.inserted?.files, FloppyDrive.shared.inserted?.path(of: u) != nil { return files }
        let p = u.standardizedFileURL.path
        return volumes().dropFirst().last { p == $0.path || p.hasPrefix($0.path + "/") } ?? URL(fileURLWithPath: "/")
    }

    /// The tree as File Manager drew it: the root, the folders of every folder on the way down,
    /// the way itself open.
    static func tree(for folder: URL, root: URL) -> [[String: Any]] {
        let here = folder.standardizedFileURL.path
        var rows: [[String: Any]] = [["name": toWindows(root).prefix(3).lowercased(), "path": root.path, "depth": 0, "open": true, "cur": here == root.standardizedFileURL.path]]
        func add(_ dir: URL, _ depth: Int) {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
            let kids = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? [])
                .filter { let v = try? $0.resourceValues(forKeys: Set(keys)); return v?.isDirectory == true && v?.isPackage != true }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            for k in kids {
                let p = k.standardizedFileURL.path
                let onWay = here == p || here.hasPrefix(p + "/")
                rows.append(["name": k.lastPathComponent.lowercased(), "path": k.path, "depth": depth, "open": onWay, "cur": here == p])
                if onWay { add(k, depth + 1) }
            }
        }
        add(root, 1)
        return rows
    }

    /// Windows 95's All Folders: Desktop, My Computer and its drives, the folders of every folder
    /// that is open (on the way to `folder`, or opened by hand and not closed), the Recycle Bin.
    static func tree95(for folder: URL?, opened: Set<String>, closed: Set<String>) -> [[String: Any]] {
        let here = folder?.standardizedFileURL.path
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        func subfolders(_ dir: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? [])
                .filter { let v = try? $0.resourceValues(forKeys: Set(keys)); return v?.isDirectory == true && v?.isPackage != true }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }
        func isOpen(_ p: String, way: Bool) -> Bool { !closed.contains(p) && (way || opened.contains(p)) }
        var rows: [[String: Any]] = []
        func add(_ dir: URL, _ depth: Int) {
            for k in subfolders(dir) {
                let p = k.standardizedFileURL.path
                let open = isOpen(k.path, way: here == p || here?.hasPrefix(p + "/") == true)
                // 95 drew the open folder for the selected one only, an expanded folder stays closed.
                rows.append(["name": k.lastPathComponent, "path": k.path, "depth": depth, "icon": here == p ? "folderopen" : "folder",
                             "open": open, "kids": open || !subfolders(k).isEmpty, "cur": here == p])
                if open { add(k, depth + 1) }
            }
        }
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        rows.append(["name": "Desktop", "path": desktop.path, "depth": 0, "icon": "desktop", "fixed": true, "cur": here == desktop.standardizedFileURL.path])
        rows.append(["name": "My Computer", "path": "", "depth": 1, "icon": "computer", "fixed": true, "cur": folder == nil])
        let root = folder.map { driveRoot(of: $0).standardizedFileURL.path }
        for item in myComputer()["items"] as? [[String: Any]] ?? [] {
            var row = item.filter { ["name", "path", "icon", "special"].contains($0.key) }
            row["depth"] = 2
            let path = item["path"] as? String ?? ""
            if item["special"] != nil || path.isEmpty { rows.append(row); continue }
            let p = URL(fileURLWithPath: path).standardizedFileURL.path
            let open = isOpen(path, way: root == p)
            row["open"] = open; row["kids"] = true; row["cur"] = here == p
            rows.append(row)
            if open { add(URL(fileURLWithPath: path), 3) }
        }
        rows.append(["name": "Recycle Bin", "path": "", "special": "recycle", "depth": 1, "icon": "recycle"])
        return rows
    }

    static let floppyName = "3\u{BD} Floppy (A:)"

    /// A: in My Computer: the disk in the drive, or an empty drive that asks for one when opened.
    static func floppyItem() -> [String: Any] {
        guard let disk = FloppyDrive.shared.inserted else {
            return ["name": floppyName, "path": "", "special": "floppy", "folder": false, "icon": "floppy", "size": -1,
                    "type": "3\u{BD} Inch Floppy Disk", "mod": 0]
        }
        return ["name": floppyName, "path": disk.files.path, "folder": true, "icon": "floppy", "size": -1, "type": "3\u{BD} Inch Floppy Disk",
                "mod": 0, "total": FAT12.capacity, "freeBytes": disk.usage.free, "label": disk.label]
    }

    static func isInsertedFloppy(_ u: URL) -> Bool {
        guard let files = FloppyDrive.shared.inserted?.files else { return false }
        return u.standardizedFileURL.path == files.standardizedFileURL.path
    }

    /// A CD-ROM only for a disc's file system; an external disk is a Removable Disk, a server a
    /// Network Drive.
    static func driveKind(typeName: String?, isLocal: Bool, isRemovable: Bool) -> (icon: String, type: String) {
        if ["cd9660", "udf", "cddafs"].contains(typeName?.lowercased() ?? "") { return ("cd", "CD-ROM Disc") }
        if !isLocal { return ("netdrive", "Network Drive") }
        if isRemovable { return ("removable", "Removable Disk") }
        return ("drive", "Local Disk")
    }

    static func volumes() -> [URL] {
        let all = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        let root = URL(fileURLWithPath: "/")
        return [root] + all.filter { $0.path != "/" && $0.path.hasPrefix("/Volumes/") }
    }

    /// The window icon of the special folders; any other folder shows an open folder.
    static func role(_ u: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        switch u.standardizedFileURL.path {
        case home + "/Documents": return "mydocs"
        case home + "/Desktop": return "desktop"
        case "/Applications": return "programs"
        default: return isInsertedFloppy(u) ? "floppy" : "folderopen"
        }
    }

    static func title(_ u: URL) -> String {
        if u.path == "/" { return FileManager.default.displayName(atPath: "/") + " (C:)" }
        if isInsertedFloppy(u) { return floppyName }
        return FileManager.default.displayName(atPath: u.path)
    }

    /// "/Users/maik" → "C:\Users\maik"; a second volume is D:\, and so on.
    static func toWindows(_ u: URL) -> String {
        if let files = FloppyDrive.shared.inserted?.files.standardizedFileURL.path {
            let p = u.standardizedFileURL.path
            if p == files || p.hasPrefix(files + "/") { return "A:\\" + p.dropFirst(files.count + 1).replacingOccurrences(of: "/", with: "\\") }
        }
        let vols = volumes()
        for (i, v) in vols.enumerated().reversed() where i > 0 && (u.path == v.path || u.path.hasPrefix(v.path + "/")) {
            let rest = String(u.path.dropFirst(v.path.count))
            return String(UnicodeScalar(UInt8(67 + i))) + ":" + (rest.isEmpty ? "\\" : rest.replacingOccurrences(of: "/", with: "\\"))
        }
        return "C:" + u.path.replacingOccurrences(of: "/", with: "\\")
    }

    /// The reverse, for the address bar; Mac paths and ~ work too.
    static func fromWindows(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.caseInsensitiveCompare("My Computer") == .orderedSame { return nil }
        var path: String
        if t.hasPrefix("~") { path = NSHomeDirectory() + t.dropFirst() }
        else if t.hasPrefix("/") { path = t }
        else if t.count >= 2, t.dropFirst().first == ":", t.uppercased().first == "A" {
            guard let files = FloppyDrive.shared.inserted?.files else { return nil }
            let rest = String(t.dropFirst(2)).replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            path = rest.isEmpty ? files.path : files.appendingPathComponent(rest).path
        } else if t.count >= 2, t.dropFirst().first == ":", let letter = t.uppercased().unicodeScalars.first?.value {
            let vols = volumes(), i = Int(letter) - 67
            guard i >= 0, i < vols.count else { return nil }
            let rest = String(t.dropFirst(2)).replacingOccurrences(of: "\\", with: "/")
            path = (i == 0 ? "" : vols[i].path) + (rest.isEmpty ? "/" : rest)
        } else { return nil }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue ? URL(fileURLWithPath: path) : nil
    }

    /// Which of the page's own drawn icons a file gets.
    static func kind(_ type: UTType?, ext: String) -> String {
        if ext.lowercased() == "asx" { return "video" }   // a TV channel (TVFolder)
        guard let t = type else { return "doc" }
        if t.conforms(to: .plainText) || t.conforms(to: .sourceCode) { return "text" }
        if t.conforms(to: .font) { return "font" }
        if t.conforms(to: .image) { return "image" }
        if t.conforms(to: .audio) { return "audio" }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return "video" }
        if t.conforms(to: .archive) || t.conforms(to: .diskImage) { return "archive" }
        if t.conforms(to: .pdf) { return "pdf" }
        if t.conforms(to: .html) || t.conforms(to: .internetLocation) { return "web" }
        if t.conforms(to: .executable) || t.conforms(to: .unixExecutable) { return "exe" }
        return "doc"
    }

    /// The icon drawn once at 64 pixels (32 points on Retina): its TIFF would carry every size up to
    /// 1024 and took seconds per folder of apps.
    static func pngDataURL(_ image: NSImage?, pixels: Int = 64) -> String? {
        guard let image, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                     bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + png.base64EncodedString()
    }
}

/// The Explorer's page, taking files dragged in from the Finder or any other app: they are copied
/// into the folder shown. The page's own drags carry no file URLs and stay with the page.
final class ExplorerWebView: WKWebView {
    var dropTarget: () -> URL? = { nil }
    var onFileDrop: ([URL]) -> Void = { _ in }
    var onPageDrop: ([URL], Bool) -> Void = { _, _ in }
    /// The drag a page started, told by the page itself: its drag data stays inside its own web
    /// view, so another Explorer window learns here what is being dragged.
    static var pageDrag: (source: ExplorerWebView, paths: [URL])?

    private func fromOtherWindow() -> [URL]? {
        guard let d = Self.pageDrag, d.source !== self else { return nil }
        return d.paths
    }
    private func pageOperation() -> NSDragOperation {
        guard let to = dropTarget(), let paths = fromOtherWindow() else { return [] }
        return NSEvent.modifierFlags.contains(.option) || !paths.allSatisfy({ Self.sameVolume($0, to) }) ? .copy : .move
    }
    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let k: Set<URLResourceKey> = [.volumeIdentifierKey]
        guard let x = try? a.resourceValues(forKeys: k).volumeIdentifier as? NSObject,
              let y = try? b.resourceValues(forKeys: k).volumeIdentifier as? NSObject else { return false }
        return x.isEqual(y)
    }

    private func files(_ s: NSDraggingInfo) -> [URL]? {
        let urls = s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return urls?.isEmpty == false ? urls : nil
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        if fromOtherWindow() != nil { return pageOperation() }
        return files(s) == nil ? super.draggingEntered(s) : (dropTarget() == nil ? [] : .copy)
    }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation {
        if fromOtherWindow() != nil { return pageOperation() }
        return files(s) == nil ? super.draggingUpdated(s) : (dropTarget() == nil ? [] : .copy)
    }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        if let paths = fromOtherWindow() {
            guard dropTarget() != nil else { return false }
            Self.pageDrag = nil
            onPageDrop(paths, NSEvent.modifierFlags.contains(.option))
            return true
        }
        guard let urls = files(s) else { return super.performDragOperation(s) }
        guard dropTarget() != nil else { return false }
        onFileDrop(urls)
        return true
    }
}
