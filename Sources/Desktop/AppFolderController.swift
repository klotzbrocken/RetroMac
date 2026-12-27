import AppKit
import WebKit

/// BeOS "App Folder" — a Tracker-style window listing the installed applications with
/// matching BeOS icons. Launched from the Deskbar "Applikationen" entry or the desktop
/// "Applikationen" folder. Movable by its yellow title-tab.
final class AppFolderController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {

    enum Kind: Equatable { case apps, tv, funStuff, folder(URL) }

    static let shared = AppFolderController(kind: .apps)
    /// Second instance reusing the same window design to list the RetroMac "Television" streams.
    static let tv = AppFolderController(kind: .tv)
    /// Windows 95 CD-ROM "Fun Stuff" explorer — a small in-window folder tree (videos, wallpapers,
    /// the Hover game) browsed with the same window chrome.
    static let funStuff = AppFolderController(kind: .funStuff)

    /// Copland D11E4: one window per real folder, by its canonical path (document 74).
    private(set) static var folders: [String: AppFolderController] = [:]
    /// Names that were being typed when the theme changed, by folder: offered again when it opens.
    private static var keptDrafts: [String: (path: String, text: String)] = [:]

    private let kind: Kind
    private var panel: NSPanel?
    private var webView: WKWebView?
    /// The key-window observers that blur the Mac OS 9 widget; removed with the panel.
    private var blurTokens: [NSObjectProtocol] = []
    private var dragOverlay: DragOverlayView?
    /// funStuff only: the current folder path within the virtual CD-ROM tree ([] = disc root).
    private var funPath: [String] = []
    private var windowTitle: String {
        switch kind {
        case .tv: return "Television"
        case .funStuff: return funPath.last ?? "Fun Stuff (D:)"
        case .folder(let url): return folder?.title ?? url.lastPathComponent
        case .apps: return Self.isCDE ? "Application Manager" : Self.isWarp ? "Programs - Icon View" : "Applications"
        }
    }

    private init(kind: Kind) {
        self.kind = kind
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged),
                                               name: .dockThemeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// On theme switch, drop the cached window so it rebuilds fresh (correct chrome, no
    /// stale collapsed/zoom state — fixes the "only BeOS tab, no window" carry-over).
    @objc private func themeChanged() {
        if case .folder(let url) = kind, let draft { Self.keptDrafts[url.path] = draft }
        destroy()
    }

    func toggle() { if panel?.isVisible == true { close() } else { show() } }
    var isVisible: Bool { panel?.isVisible == true }
    var window: NSWindow? { panel }

    func show() {
        guard let html = Bundle.main.resourceURL?
            .appendingPathComponent("Widgets/AppFolder/AppFolder.html"),
              FileManager.default.fileExists(atPath: html.path) else { NSSound.beep(); return }

        if panel == nil {
            // DR2's catalogue opens six columns wide (desktop-16x10-katalog-word.png).
            let initial = RetroFrameTheme.isRhapsody && kind == .apps ? NSRect(x: 0, y: 0, width: 756, height: 552)
                : isFolder ? NSRect(x: 0, y: 0, width: 426, height: 300) : NSRect(x: 0, y: 0, width: 700, height: 484)
            let cfg = WKWebViewConfiguration()
            // Non-persistent: the widget is a bundled file: page with no state worth keeping, and
            // the default store caches it across launches by URL. Since the path never changes,
            // an edited AppFolder.html kept rendering the previous build — the same trap that made
            // the traffic-light sprites go stale until they were inlined.
            cfg.websiteDataStore = .nonPersistent()
            cfg.userContentController.add(self, name: "appfolder")
            let wv = WKWebView(frame: initial, configuration: cfg)
            wv.navigationDelegate = self
            wv.autoresizingMask = [.width, .height]
            wv.setValue(false, forKey: "drawsBackground")

            let overlay = DragOverlayView(frame: .zero)
            overlay.onClose = { [weak self] in self?.close() }
            overlay.onHover = { [weak self] h in
                self?.webView?.evaluateJavaScript("window.setHover && window.setHover(\(h))")
            }
            overlay.onButtonState = { [weak self] slot, state in
                self?.webView?.evaluateJavaScript("window.setBtnState && window.setBtnState('\(slot)','\(state)')")
            }
            overlay.autoresizingMask = [.minYMargin]   // stay pinned to the top tab on resize

            let container = NSView(frame: initial)
            addWin7Glass(to: container)   // Aero glass behind the transparent webview (win7 only)
            container.addSubview(wv)

            // Resize gadgets — bottom corners only. (The top corners would sit right on the
            // Mac OS 9 title-bar close/zoom boxes and steal their clicks; the title bar's
            // drag overlay is added AFTER these so it stays on top for the boxes.)
            let g: CGFloat = 16
            let corners: [(ResizeCorner, NSRect, NSView.AutoresizingMask)] = [
                (.br, NSRect(x: initial.width - g, y: 0, width: g, height: g), [.minXMargin]),
                (.bl, NSRect(x: 0, y: 0, width: g, height: g), [.maxXMargin]),
            ]
            for (corner, frame, mask) in corners {
                let r = ResizeOverlayView(frame: frame)
                r.autoresizingMask = mask
                r.onResize = { [weak self] p in self?.resizeBy(corner: corner, to: p) }
                container.addSubview(r)
            }

            container.addSubview(overlay)   // topmost: title-bar boxes + drag win over resize grips

            let p = KeyableWidgetPanel(contentRect: initial, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = .normal   // behaves like a normal window (not always-on-top)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.contentView = container
            p.title = isFolder ? windowTitle : "Applications"   // what VoiceOver calls it; the page draws the visible title
            self.panel = p; self.webView = wv; self.dragOverlay = overlay
            blurTokens = installMacOS9BlurTracking(panel: p) { [weak self] in self?.webView }
        }

        if kind == .funStuff { funPath = [] }   // always (re)open the disc at its root
        cdeGroup = nil                          // the Application Manager opens on its groups
        webView?.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        if let panel = panel, let screen = NSScreen.main {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: vf.midX - panel.frame.width / 2, y: vf.midY - panel.frame.height / 2))
            // The next folder opens down and to the right of the last, on its screen.
            if isFolder, let last = NSApp.windows.last(where: { $0 !== panel && $0.isVisible && CoplandMenus.folderWindow($0) != nil }) ?? Self.shared.panel.flatMap({ $0.isVisible ? $0 : nil }),
               let vf = last.screen?.visibleFrame {
                panel.setFrame(Self.fitted(NSRect(x: last.frame.minX + 20, y: last.frame.maxY - 20 - panel.frame.height, width: panel.frame.width, height: panel.frame.height), in: vf), display: false)
            }
        }
        // Minimised under Mac OS X: the icon brings it back, and its dock tile goes.
        if let p = panel { MinimizeZoom.shared.dropOwn(p) }
        if panel?.isMiniaturized == true { panel?.deminiaturize(nil) }
        if PlatinumBar.isCopland { panel?.makeKeyAndOrderFront(nil) } else { panel?.orderFrontRegardless() }
    }

    /// Warm hide — keeps the WebView alive for instant reopen. A folder's window goes for good,
    /// after asking about a name still being typed.
    func close() {
        guard isFolder else { panel?.orderOut(nil); return }
        if let draft, panel != nil {
            let what = draft.path.isEmpty ? "Create the folder \u{201C}\(draft.text)\u{201D}" : "Use the name \u{201C}\(draft.text)\u{201D}"
            switch CoplandAlert.run("\(what) before closing the window?", buttons: ["Don\u{2019}t Save", "Cancel", "Save"], standard: 2, cancel: 1) {
            case 0: break
            case 2: closeWhenNamed = true; webView?.evaluateJavaScript("commitName()"); return
            default: return
            }
        }
        destroy()
    }

    /// Cold teardown — removes the script-message handler and releases the WebView.
    func destroy() {
        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.configuration.userContentController.removeAllScriptMessageHandlers()
            wv.removeFromSuperview()
        }
        webView = nil
        dragOverlay = nil
        blurTokens.forEach { NotificationCenter.default.removeObserver($0) }
        blurTokens = []
        panel?.orderOut(nil); panel = nil
        collapsed = false; preZoomFrame = nil; preCollapseHeight = 0
        if case .folder(let url) = kind {
            serial += 1   // a read still on its way finds no window
            watch?.cancel(); watch = nil
            if let o = mountObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); mountObserver = nil }
            draft = nil
            if Self.folders[url.path] === self { Self.folders[url.path] = nil }
        }
    }

    private func resizeTo(_ w: CGFloat, _ h: CGFloat) {
        guard let panel = panel, let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let top = panel.frame.maxY
        panel.setContentSize(NSSize(width: min(max(w, 320), vf.width - 20), height: min(max(h, 200), vf.height - 40)))
        var f = panel.frame; f.origin.y = top - f.height   // keep the top-left corner anchored
        panel.setFrame(f, display: true)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Theme the window chrome (BeOS tab vs Mac OS 9 Platinum) before populating.
        // Warp's Presentation Manager frame goes over the Windows 98 furniture, as on the widgets.
        webView.evaluateJavaScript(RetroFrameTheme.widgetThemeJS(Self.isWarp || RetroFrameTheme.isXPAqua ? RetroFrameTheme.widgetKey() : RetroFrameTheme.key()))
        // The chrome key alone cannot tell Windows Me from 95 and 98 — see `eraSlug`. The window
        // furniture differs between them, so the page gets the era as well.
        let era = RetroFrameTheme.eraSlug()
        webView.evaluateJavaScript("""
        (function(){var b=document.body; if(!b) return;
          b.className = b.className.split(' ').filter(function(c){return c.indexOf('era-')!==0;}).join(' ');
          if ('\(era)') b.classList.add('era-\(era)');})();
        """)
        webView.evaluateJavaScript(Win98Scheme.widgetOverrideJS())   // Win98 Plus! scheme recolour
        BeWidgetChrome.dress(webView)
        if Self.isWarp { webView.evaluateJavaScript("buildGrid()") }   // the frame's own cells and margins
        if kind == .funStuff {
            reloadFunGrid()
        } else if isFolder {
            openFolder()
        } else {
        let escTitle = windowTitle.replacingOccurrences(of: "'", with: "\\'")
        webView.evaluateJavaScript("window.setTitle && window.setTitle('\(escTitle)')")
        // Win95/98 title bar shows the folder's program icon (the matching desktop icon).
        let iconType = (kind == .tv) ? "tvfolder" : "appfolder"
        let iconName = ThemeManager.shared.activeTheme?.config.desktopIcons?.first(where: { $0.type == iconType })?.icon
        if let dataURL = ThemeManager.shared.iconDataURL(iconName) {
            webView.evaluateJavaScript("window.setWinIcon && window.setWinIcon('\(dataURL)')")
        }
        if kind == .apps && Self.isCDE {
            reloadCDE()
        } else if kind == .apps && RetroFrameTheme.isRhapsody {
            loadRhapsodyCatalogue()
        } else {
            let items = (kind == .tv) ? Self.tvItems() : Self.installedApps()
            if let data = try? JSONSerialization.data(withJSONObject: items),
               let json = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.setApps && window.setApps(\(json))")
            }
        }
        // Finder-style "N items, X GB available" info bar (Mac OS 9 theme). DR2's catalogue spans
        // every disk, so it gives the count alone.
        // Copland's mixes disks too.
        if !RetroFrameTheme.isRhapsody, !PlatinumBar.isCopland, let avail = Self.availableSpaceString() {
            webView.evaluateJavaScript("window.setDiskFree && window.setDiskFree('\(avail)')")
        }
        }
        // Position the drag/close overlay over the title bar (BeOS tab or Mac OS 9 bar).
        webView.evaluateJavaScript("window.regions ? window.regions() : []") { [weak self] result, _ in
            guard let self = self, let wv = self.webView, let overlay = self.dragOverlay,
                  let a = (result as? [NSNumber]).map({ $0.map { CGFloat(truncating: $0) } }),
                  a.count >= 8 else { return }
            let tabY = a[1], tabH = a[3]
            let H = wv.bounds.height
            // Overlay spans from x=0 to the title bar's right edge (a[0]+a[2], from the
            // DOM — always valid even before the webview reaches its final width, which
            // wv.bounds.width isn't at this point in didFinish). Box rects in absolute x.
            overlay.frame = CGRect(x: 0, y: H - (tabY + tabH), width: a[0] + a[2], height: tabH)
            self.titleStripHeight = tabH   // for WindowShade collapse
            func local(_ i: Int) -> CGRect {
                CGRect(x: a[i], y: tabH - ((a[i+1] - tabY) + a[i+3]), width: a[i+2], height: a[i+3])
            }
            overlay.closeRect = local(4)
            if a.count >= 16 {   // Mac OS 9: collapse (WindowShade) + zoom boxes
                overlay.collapseRect = local(8)
                overlay.zoomRect = local(12)
                overlay.onCollapse = { [weak self] in self?.toggleCollapse() }
                overlay.onZoom = { [weak self] in self?.toggleZoom() }
                // Mac OS X's yellow minimised, as the Finder's does; WindowShade was Mac OS 8 and 9.
                if ["macosx", "snowleopard"].contains(RetroFrameTheme.key()) {
                    overlay.onCollapse = { [weak self] in
                        guard let p = self?.panel else { return }
                        if MinimizeZoom.shared.minimizeOwn(p, bundleID: "com.apple.finder") { return }
                        p.styleMask.insert(.miniaturizable); p.miniaturize(nil)
                    }
                }
            } else {
                overlay.collapseRect = .zero; overlay.zoomRect = .zero
            }
            if Self.isCDE {
                overlay.onClose = { [weak self] in self?.showCDEWindowMenu() }
                overlay.onCollapse = { [weak self] in self?.close() }   // minimise: out of the way
            }
        }
    }

    // MARK: - Solaris 8 CDE: Application Manager (Lastenheft 3.0, CDE-04)

    private static var isCDE: Bool { RetroFrameTheme.key() == "cde" }
    /// OS/2 Warp 4: the Workplace Shell's icon view.
    private static var isWarp: Bool { RetroFrameTheme.key() == "os2" }
    /// The open group, nil at the top where the groups lie as folders.
    private var cdeGroup: String?
    static let cdeGroups = ["Desktop_Apps", "Desktop_Tools", "Developer_Tools", "Graphics", "Audio_Video", "Information", "Games"]
    static let cdeAllGroup = "All_Applications"

    /// Solaris sorted its applications into groups (Desktop_Apps, Desktop_Tools …); a Mac app
    /// goes to the group of the App Store category it declares, Desktop_Apps when it declares none.
    static func cdeGroup(forCategory category: String?) -> String {
        let c = (category ?? "").replacingOccurrences(of: "public.app-category.", with: "")
        if c.hasSuffix("games") { return "Games" }
        switch c {
        case "utilities": return "Desktop_Tools"
        case "developer-tools": return "Developer_Tools"
        case "graphics-design", "photography": return "Graphics"
        case "music", "video", "entertainment": return "Audio_Video"
        case "education", "reference", "news", "books", "weather", "medical", "healthcare-fitness",
             "sports", "travel", "lifestyle", "social-networking", "navigation": return "Information"
        default: return "Desktop_Apps"
        }
    }

    private static func cdeGroup(ofApp path: String?) -> String {
        cdeGroup(forCategory: path.flatMap { Bundle(path: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String })
    }

    /// The groups as folders, with every app in one more; inside a group "..(go up)" and its apps.
    private func reloadCDE() {
        guard let wv = webView else { return }
        let tm = ThemeManager.shared
        let folder = tm.iconDataURL("cde_folder.png") ?? ""
        let apps = Self.installedApps()
        var items: [[String: String]]
        if let g = cdeGroup {
            items = [["id": "cdeup", "name": "..(go up)", "img": tm.iconDataURL("cde_goup.png") ?? ""]]
                + (g == Self.cdeAllGroup ? apps : apps.filter { Self.cdeGroup(ofApp: $0["path"]) == g })
        } else {
            let present = Set(apps.map { Self.cdeGroup(ofApp: $0["path"]) })
            items = (Self.cdeGroups.filter(present.contains) + [Self.cdeAllGroup]).map { ["id": "cdegroup:\($0)", "name": $0, "img": folder] }
        }
        let names = ["Applications"] + (cdeGroup.map { [$0] } ?? [])
        guard let itemsJSON = try? JSONSerialization.data(withJSONObject: items),
              let namesJSON = try? JSONSerialization.data(withJSONObject: [names, "/" + names.joined(separator: "/"), folder]) else { return }
        wv.evaluateJavaScript("window.setApps && window.setApps(\(String(decoding: itemsJSON, as: UTF8.self)))")
        wv.evaluateJavaScript("window.setCDEPath && window.setCDEPath(...\(String(decoding: namesJSON, as: UTF8.self)))")
    }

    /// dtwm's window menu behind the box at the left of the title bar; a double-click closes.
    private func showCDEWindowMenu() {
        guard let panel, let overlay = dragOverlay else { return }
        let box = panel.convertToScreen(overlay.convert(overlay.closeRect, to: nil))
        let zoomed = preZoomFrame != nil
        let zoom: () -> Void = { [weak self] in self?.toggleZoom() }
        let hide: () -> Void = { [weak self] in self?.close() }
        CDEMenu.show(CDEDesktop.windowMenu(restore: zoomed ? zoom : nil, minimize: hide, maximize: zoomed ? nil : zoom, close: hide),
                     at: NSPoint(x: box.minX, y: box.minY), anchor: box, onAnchorDoubleClick: hide)
    }

    // MARK: - Copland D11E4: a real folder's window (document 74, P1.1 and P1.2)

    private var isFolder: Bool { if case .folder = kind { return true } else { return false } }
    /// What the window shows; the number of the read it came from, so a late answer is dropped.
    private var folder: CoplandFolder?
    private var serial = 0
    private var reloadWork: DispatchWorkItem?
    private var watch: DispatchSourceFileSystemObject?
    private var mountObserver: NSObjectProtocol?
    /// The name being typed: the object's path, empty for a new folder.
    private var draft: (path: String, text: String)?
    private var closeWhenNamed = false
    /// What the next listing selects, and the names that changed, until it is shown.
    private var selectNext: String?
    private var movedNext: [String: String] = [:]
    private(set) var selectedPath: String?
    var isNaming: Bool { draft != nil }
    /// Only a real folder that can be written to; never the catalogue.
    var canChange: Bool { isFolder && folder?.state == .ok && folder?.writable == true }

    /// The window of a real folder: the one already open comes forward.
    static func showFolder(_ url: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let path = CoplandFolder.canonicalPath(url)
            DispatchQueue.main.async {
                guard PlatinumBar.isCopland, AppSettings.shared.dockEnabled else { return }
                if let open = folders[path] {
                    if open.collapsed { open.toggleCollapse() }
                    open.panel?.makeKeyAndOrderFront(nil)
                    return
                }
                let c = AppFolderController(kind: .folder(URL(fileURLWithPath: path, isDirectory: true)))
                folders[path] = c
                c.show()
            }
        }
    }

    private func openFolder() {
        guard case .folder(let url) = kind else { return }
        push(CoplandFolder(url: url, title: windowTitle, state: .loading, message: "Reading the folder\u{2026}"))
        if mountObserver == nil {
            mountObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in self?.reloadFolder() }
        }
        reloadFolder()
    }

    /// Reads the folder again off the main thread; only the last read asked for is shown.
    private func reloadFolder() {
        guard case .folder(let url) = kind, webView != nil else { return }
        serial += 1
        let n = serial, device = folder?.device, watching = watch != nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let read = CoplandFolder.read(url, device: device)
            let fd = watching || read.state != .ok ? -1 : open(url.path, O_EVTONLY)
            DispatchQueue.main.async {
                guard let self, self.serial == n, self.webView != nil else { if fd >= 0 { Darwin.close(fd) }; return }
                if fd >= 0 { self.startWatch(fd) }
                self.push(read)
            }
        }
    }

    /// The folder changed on the disk: read again once it has been quiet for a moment.
    private func startWatch(_ fd: Int32) {
        guard watch == nil else { Darwin.close(fd); return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .revoke], queue: .main)
        s.setCancelHandler { Darwin.close(fd) }
        s.setEventHandler { [weak self, weak s] in
            guard let self, let s else { return }
            if !s.data.isDisjoint(with: [.delete, .rename, .revoke]) { s.cancel(); self.watch = nil }   // another place by that name is watched anew
            self.reloadWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.reloadFolder() }
            self.reloadWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
        }
        watch = s
        s.resume()
    }

    /// Programs' pictures as the page takes them, by theme and program: made once, on the main
    /// thread as the theme's icon cache is, one at a time after the listing is on screen.
    private static var programImages: [String: String] = [:]
    private static var programImagesTheme = ""

    private func push(_ f: CoplandFolder) {
        guard let wv = webView else { return }
        let known = folder?.device
        folder = f
        if f.device == nil { folder?.device = known }
        let tm = ThemeManager.shared, theme = tm.activeTheme?.stableID ?? ""
        if Self.programImagesTheme != theme { Self.programImages = [:]; Self.programImagesTheme = theme }
        let icons = Dictionary(uniqueKeysWithValues: ["folder", "harddrive", "generic", "document"].map { ($0, tm.iconDataURL($0 + ".png") ?? "") })
        guard let json = f.json(icons: icons, images: Self.programImages, select: selectNext, moved: movedNext) else { return }
        if f.state != .loading { selectNext = nil; movedNext = [:] }
        panel?.title = f.title
        if let t = try? JSONSerialization.data(withJSONObject: [f.title]) { wv.evaluateJavaScript("setTitle(\(String(decoding: t, as: UTF8.self))[0])") }
        wv.evaluateJavaScript("setFolder(\(json))")
        fillPrograms(f.items.filter { $0.bundleID.map { Self.programImages[$0] == nil } ?? false }, read: serial)
        if f.state == .ok, f.writable, draft == nil, let kept = Self.keptDrafts.removeValue(forKey: f.url.path) { editName(kept.path, kept.text) }
    }

    private func fillPrograms(_ rest: [CoplandFolder.Item], read n: Int) {
        guard let item = rest.first, let id = item.bundleID else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.serial == n, let wv = self.webView else { return }
            if let img = Self.programImages[id] ?? Self.iconDataURL(bundleID: id, path: item.url.path) {
                Self.programImages[id] = img
                if let d = try? JSONSerialization.data(withJSONObject: [item.url.path, img]) { wv.evaluateJavaScript("setItemImage(...\(String(decoding: d, as: UTF8.self)))") }
            }
            self.fillPrograms(Array(rest.dropFirst()), read: n)
        }
    }

    private func item(_ path: String?) -> CoplandFolder.Item? { folder?.items.first { $0.url.path == path } }

    /// The page's messages; only a path the window lists is ever acted on.
    private func folderMessage(_ a: String, _ d: [String: Any]) {
        let path = d["path"] as? String ?? "", text = d["text"] as? String ?? ""
        switch a {
        case "open": if let i = item(path) { openObject(i) }
        case "sel": selectedPath = item(path)?.url.path
        case "reload": reloadFolder()
        case "finder": showInFinder()
        case "draft": draft = (path, text)
        case "nameend": draft = nil; closeWhenNamed = false
        case "name": commitName(path, text)
        case "menu":
            guard let panel, let h = webView?.bounds.height, let x = (d["x"] as? NSNumber)?.doubleValue, let y = (d["y"] as? NSNumber)?.doubleValue else { return }
            let p = panel.convertPoint(toScreen: NSPoint(x: x, y: h - y))
            // The page's word on the selection goes ahead of this one.
            PlatinumMenuController.shared.ignoreClickWindow = nil
            PlatinumMenuController.shared.show(CoplandMenus.items(for: panel), below: NSRect(x: p.x, y: p.y, width: 1, height: 1))
        default: break
        }
    }

    /// A folder opens its own window, anything else the program macOS has for it.
    private func openObject(_ i: CoplandFolder.Item) {
        DispatchQueue.global(qos: .userInitiated).async {
            let t = CoplandFolder.target(of: i.url)
            if t.isFolder { Self.showFolder(t.url); return }
            DispatchQueue.main.async {
                if !NSWorkspace.shared.open(t.url) { _ = CoplandAlert.run("\u{201C}\(i.name)\u{201D} could not be opened. No program on this Mac opens it, or it is not there any more.") }
            }
        }
    }

    /// The selected object in the Mac's Finder, else the folder itself.
    func showInFinder() {
        if case .folder(let url) = kind {
            if let i = item(selectedPath) { NSWorkspace.shared.activateFileViewerSelecting([i.url]) }
            else { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path) }
        } else {
            let app = selectedPath.flatMap(Self.validatedAppPath)
            if let app { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app)]) }
            else { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: "/Applications") }
        }
    }

    func newFolder() { if canChange { editName("", nil) } }
    func renameSelection() { if canChange, let p = selectedPath { editName(p, nil) } }
    private func editName(_ path: String, _ text: String?) {
        guard let d = try? JSONSerialization.data(withJSONObject: [path, text as Any? ?? NSNull()]) else { return }
        webView?.evaluateJavaScript("editName(...\(String(decoding: d, as: UTF8.self)))")
    }

    /// The name typed, once: a new folder is made only now, a taken name is never written over, and
    /// a name that will not do leaves the field open with what was typed.
    private func commitName(_ path: String, _ text: String) {
        guard let folder, canChange else { return refuseName("This folder cannot be changed.") }
        let renamed = item(path)
        if !path.isEmpty, renamed == nil { return refuseName("The object is not in this folder any more.") }
        let name: String
        switch RenameRules.check(original: renamed?.url.lastPathComponent ?? "", typed: text, isFolder: renamed?.isFolder ?? true) {
        case .unchanged:
            guard renamed != nil else { return refuseName("Please type a name for the folder.") }
            return named(nil, nil)
        case .invalid(let why): return refuseName(why)
        case .confirmExtensionChange(let from, let to):
            let ask = to.isEmpty ? "Remove \u{201C}\(from)\u{201D} from the name?" : "Change \u{201C}\(from)\u{201D} in the name to \u{201C}\(to)\u{201D}?"
            guard CoplandAlert.run(ask + " The document may then open in another program.", buttons: ["Cancel", "OK"], standard: 1, cancel: 0) == 1 else { return refuseName(nil) }
            name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case .accept(let n): name = n
        }
        let target = folder.url.appendingPathComponent(name)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let failure = CoplandFolder.name(target, from: renamed?.url)
            DispatchQueue.main.async {
                if let failure { self?.refuseName(failure + " Please use another name.") } else { self?.named(target.path, renamed?.url.path) }
            }
        }
    }
    private func refuseName(_ why: String?) {
        closeWhenNamed = false
        if let why { _ = CoplandAlert.run(why) }
        panel?.makeKeyAndOrderFront(nil)
        webView?.evaluateJavaScript("nameRefused()")
    }
    private func named(_ path: String?, _ old: String?) {
        let closing = closeWhenNamed
        draft = nil; closeWhenNamed = false
        if closing { close(); return }
        webView?.evaluateJavaScript("nameDone(true)")
        guard let path else { return }
        selectNext = path
        if let old { movedNext[old] = path }
        reloadFolder()
    }

    // MARK: - Mac OS 9 title-bar controls

    private var collapsed = false
    private var preCollapseHeight: CGFloat = 0
    private var preZoomFrame: NSRect?
    private var titleStripHeight: CGFloat = 22   // active chrome's title-bar height (captured live)

    /// WindowShade: roll the window up to just the title bar, or restore.
    /// Free space on the home volume, formatted like the Mac OS 9 Finder ("12.3 GB available").
    private static func availableSpaceString() -> String? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let vals = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let bytes = vals.volumeAvailableCapacityForImportantUsage else { return nil }
        let f = ByteCountFormatter(); f.allowedUnits = [.useGB]; f.countStyle = .file
        return f.string(fromByteCount: bytes) + " available"
    }

    /// Rolled up to its title strip (Copland's drive window, DR2's File Viewer).
    var isCollapsed: Bool { collapsed }

    func toggleCollapse() {
        guard let panel = panel else { return }
        if collapsed {
            // Back down from the strip where it stands, so all four edges are where they were.
            var f = panel.frame
            f.origin.y = f.maxY - preCollapseHeight; f.size.height = preCollapseHeight
            panel.setFrame(f, display: true)
            collapsed = false
        } else {
            preCollapseHeight = panel.frame.height
            let top = panel.frame.maxY
            panel.setContentSize(NSSize(width: panel.frame.width, height: titleStripHeight))
            var f = panel.frame; f.origin.y = top - f.height; panel.setFrame(f, display: true)
            collapsed = true
        }
        scheduleReposition()
    }

    /// Zoom: toggle between the current size and a standard full-content size, on the screen the
    /// window is on and all of it in view; back to where it was, or as near as the screens left allow.
    private func toggleZoom() {
        guard let panel = panel, let vf = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        if collapsed { toggleCollapse() }
        if let f = preZoomFrame {
            preZoomFrame = nil
            let home = NSScreen.screens.first { $0.frame.intersects(f) }?.visibleFrame
            panel.setFrame(home == nil ? Self.fitted(f, in: vf) : f, display: true)
        } else {
            preZoomFrame = panel.frame
            panel.setFrame(Self.zoomed(panel.frame, in: vf), display: true)
        }
        scheduleReposition()
    }
    static func zoomed(_ f: NSRect, in area: NSRect) -> NSRect {
        let size = NSSize(width: min(820, area.width - 20), height: min(620, area.height - 40))
        return fitted(NSRect(x: f.minX, y: f.maxY - size.height, width: size.width, height: size.height), in: area)
    }
    /// `f` moved, and shrunk only where it must be, until all of it lies in `area`; the title bar's
    /// end is the one kept when it cannot.
    static func fitted(_ f: NSRect, in area: NSRect) -> NSRect {
        let w = min(f.width, area.width), h = min(f.height, area.height)
        return NSRect(x: min(max(f.minX, area.minX), area.maxX - w), y: min(max(f.maxY - h, area.minY), area.maxY - h), width: w, height: h)
    }
    /// A display went: a window with its title bar on none of those left comes back into view.
    @objc private func screensChanged() {
        guard let panel, panel.isVisible, let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let f = panel.frame, strip = NSRect(x: f.minX, y: f.maxY - titleStripHeight, width: f.width, height: titleStripHeight)
        if !NSScreen.screens.contains(where: { $0.frame.intersects(strip) }) { panel.setFrame(Self.fitted(f, in: area), display: true) }
    }

    /// Debounced re-capture: coalesces rapid resize events and waits a beat so the
    /// WKWebView has reflowed (regions() read immediately after setFrame returns the
    /// OLD box positions — that's why clicks broke after a resize).
    private var repositionWork: DispatchWorkItem?
    private func scheduleReposition() {
        repositionWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.repositionOverlay() }
        repositionWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: w)
    }

    /// Re-run regions() so the overlay tracks the title bar after a resize.
    private func repositionOverlay() {
        webView?.evaluateJavaScript("window.regions ? window.regions() : []") { [weak self] result, _ in
            guard let self = self, let wv = self.webView, let overlay = self.dragOverlay,
                  let a = (result as? [NSNumber]).map({ $0.map { CGFloat(truncating: $0) } }),
                  a.count >= 8 else { return }
            let tabY = a[1], tabH = a[3]
            let H = wv.bounds.height
            overlay.frame = CGRect(x: 0, y: H - (tabY + tabH), width: a[0] + a[2], height: tabH)
            func local(_ i: Int) -> CGRect {
                CGRect(x: a[i], y: tabH - ((a[i+1] - tabY) + a[i+3]), width: a[i+2], height: a[i+3])
            }
            overlay.closeRect = local(4)
            if a.count >= 16 { overlay.collapseRect = local(8); overlay.zoomRect = local(12) }
        }
    }

    // MARK: - WKScriptMessageHandler (menu actions + double-click launch)

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "appfolder", let d = message.body as? [String: Any],
              let a = d["a"] as? String else { return }
        // Only ever act on a path this window actually lists. The page is bundle-local, but
        // the handler stays installed for the window's whole life and the file operations are
        // real, so the path is re-derived rather than trusted.
        let path = (d["path"] as? String).flatMap(Self.validatedAppPath)
        let name = (d["name"] as? String) ?? (path.map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") } ?? "App")
        if isFolder { folderMessage(a, d); return }
        switch a {
        case "sel": selectedPath = (d["path"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        case "open":
            if let id = d["id"] as? String {
                if id.hasPrefix("fun:") {
                    handleFunOpen(id, name: name)
                } else if id.hasPrefix("tv:") {
                    // TV folder entry → open the stream via AppDelegate's retained TV window.
                    NotificationCenter.default.post(name: .init("openTVBookmark"), object: String(id.dropFirst(3)))
                } else if id.hasPrefix("/") {
                    // DR2's catalogue: exactly the package it listed, so a twin elsewhere never starts.
                    if rhapsodyPaths.contains(id) { NSWorkspace.shared.open(URL(fileURLWithPath: id)) }
                    else if let p = Self.validatedAppPath(id) { NSWorkspace.shared.open(URL(fileURLWithPath: p)) }
                }
                else if id.hasPrefix("cdegroup:") { cdeGroup = String(id.dropFirst("cdegroup:".count)); reloadCDE() }
                else if id == "cdeup" { cdeGroup = nil; reloadCDE() }
                else { AppLauncher.launchOrActivate(bundleID: id) }
            }
        case "close":   close()
        case "zoom":    toggleZoom()
        case "openparent" where kind == .apps && Self.isCDE, "cdecrumb":
            cdeGroup = nil; reloadCDE()
        case "help": ThemeReadmeController.shared.showForActiveTheme()
        case "openparent":
            if kind == .funStuff { if !funPath.isEmpty { funPath.removeLast(); reloadFunGrid() } }
            else { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications")) }
        case "resizefit":
            if let w = (d["w"] as? NSNumber)?.doubleValue, let h = (d["h"] as? NSNumber)?.doubleValue {
                resizeTo(CGFloat(w), CGFloat(h))
                scheduleReposition()   // re-capture the title/box regions at the final size
            }
        case "find":    NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
        case "newfolder": makeNewFolderOnDesktop()
        case "getinfo": if let p = path { getInfo(p) }
        case "editname": if let p = path { editName(p, current: name) }
        case "duplicate": if let p = path { duplicate(p) }
        case "trash": if let p = path { trash(p, name: name) }
        case "moveto": if let p = path, let dest = d["dest"] as? String { transfer(p, to: dest, copy: false) }
        case "copyto": if let p = path, let dest = d["dest"] as? String { transfer(p, to: dest, copy: true) }
        case "createlink": if let p = path { createLink(p, name: name) }
        case "iconown": pickOwnIcon(bundleID: d["id"] as? String)
        // Rhapsody's shelf: only a package the catalogue listed goes on it; taking one off drops the reference alone.
        case "shelfadd":
            if let p = d["path"] as? String, rhapsodyPaths.contains(p), !Self.rhapsodyShelf.contains(p) { Self.rhapsodyShelf.append(p) }
        case "shelfremove":
            if let p = d["path"] as? String { Self.rhapsodyShelf.removeAll { $0 == p } }
        default: break
        }
    }

    // MARK: - Windows 95 "Fun Stuff" CD-ROM explorer

    /// The virtual folder tree browsed inside the funStuff window, keyed by the current `funPath`.
    private func funItems() -> [[String: String]] {
        let tm = ThemeManager.shared
        let folder = tm.iconDataURL("programsfolder.png") ?? ""
        let media  = tm.iconDataURL("menu-multimedia.png") ?? ""
        let game   = tm.iconDataURL("menu-games.png") ?? ""
        let pic    = tm.iconDataURL("paint98.png") ?? ""
        func it(_ id: String, _ name: String, _ img: String) -> [String: String] { ["id": id, "name": name, "img": img] }
        var items: [[String: String]]
        switch funPath {
        case []:
            items = [it("fun:folder:FUNSTUFF", "FUNSTUFF", folder)]
        case ["FUNSTUFF"]:
            items = [it("fun:folder:HOVER", "HOVER", folder),
                     it("fun:folder:VIDEOS", "VIDEOS", folder),
                     it("fun:folder:PICTURES", "PICTURES", folder)]
        case ["FUNSTUFF", "VIDEOS"]:
            items = [it("fun:video:https://www.youtube.com/watch?v=kemivUKb4f4", "Weezer", media),
                     it("fun:video:https://www.youtube.com/watch?v=p76fH8_a32Y", "RobRoy", media)]
        case ["FUNSTUFF", "PICTURES"]:
            items = [it("fun:wall:wallpaper-clouds.png", "Clouds.exe", pic),
                     it("fun:wall:winbmp.jpg", "WINBMP.EXE", pic)]
        case ["FUNSTUFF", "HOVER"]:
            // Classic (original pixel-graphics) mode only — that's the period-correct one for a
            // Windows 95 CD-ROM, and the only maze scheme bundled offline is MAZE1.
            items = [it("fun:hover:retro", "Hover!", game)]
        default:
            items = []
        }
        // A ".." up-one-level entry in every subfolder (root disc has nowhere up to go).
        if !funPath.isEmpty { items.insert(it("fun:up", "..", folder), at: 0) }
        return items
    }

    /// Push the current folder's title, CD/folder icon and items into the reused AppFolder grid.
    private func reloadFunGrid() {
        guard let wv = webView else { return }
        let title = windowTitle.replacingOccurrences(of: "'", with: "\\'")
        wv.evaluateJavaScript("window.setTitle && window.setTitle('\(title)')")
        let icoName = funPath.isEmpty ? "cdrom.png" : "programsfolder.png"
        if let d = ThemeManager.shared.iconDataURL(icoName) {
            wv.evaluateJavaScript("window.setWinIcon && window.setWinIcon('\(d)')")
        }
        if let data = try? JSONSerialization.data(withJSONObject: funItems()),
           let json = String(data: data, encoding: .utf8) {
            wv.evaluateJavaScript("window.setApps && window.setApps(\(json))")
        }
    }

    /// Double-click inside the funStuff window: navigate a subfolder, play a video in a
    /// title-bar-only window, set the desktop wallpaper, or launch the Hover web port.
    private func handleFunOpen(_ id: String, name: String) {
        if id == "fun:up" {
            if !funPath.isEmpty { funPath.removeLast(); reloadFunGrid() }
        } else if id.hasPrefix("fun:folder:") {
            funPath.append(String(id.dropFirst("fun:folder:".count)))
            reloadFunGrid()
        } else if id.hasPrefix("fun:video:") {
            let url = String(id.dropFirst("fun:video:".count))
            if url.hasPrefix("/"), !FileManager.default.fileExists(atPath: url) { NSSound.beep(); return }
            WebAppController.open(name: name, url: url, width: 720, height: 436, icon: "menu-multimedia.png", titleOnly: true)
        } else if id.hasPrefix("fun:wall:") {
            setFunWallpaper(String(id.dropFirst("fun:wall:".count)))
        } else if id.hasPrefix("fun:hover") {
            // The genuine Microsoft 2013 HTML5 remake, self-hosted (bundled offline copy).
            // "…:retro" starts the game's built-in CLASSIC pixel-graphics mode (normally hidden
            // behind typing "bambi" on the menu) straight away.
            let retro = id.hasSuffix(":retro")
            if let base = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Hover/index.html"),
               FileManager.default.fileExists(atPath: base.path) {
                let url = retro ? base.absoluteString + "?retro" : base.path
                WebAppController.open(name: "Hover!", url: url,
                                      width: 900, height: 680, icon: "menu-games.png", titleOnly: true)
            } else { NSSound.beep() }
        }
    }

    /// "Clouds.exe" / "WINBMP.EXE": set the desktop wallpaper to a bundled image in the active theme.
    private func setFunWallpaper(_ file: String) {
        guard let base = ThemeManager.shared.activeTheme?.url else { NSSound.beep(); return }
        let url = base.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else { NSSound.beep(); return }
        for screen in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:]) }
    }

    // MARK: - File operations (real, with confirmation; system apps are protected)

    private func isProtected(_ path: String) -> Bool { path.hasPrefix("/System/") }
    private func systemBlocked() {
        let a = NSAlert(); a.messageText = "Protected by macOS"
        a.informativeText = "System applications can't be renamed, moved, duplicated or trashed (System Integrity Protection)."
        a.addButton(withTitle: "OK"); a.runModal()
    }
    private func confirm(_ msg: String, _ info: String) -> Bool {
        let a = NSAlert(); a.messageText = msg; a.informativeText = info; a.alertStyle = .warning
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel"); return a.runModal() == .alertFirstButtonReturn
    }
    private func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent(), base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        var n = 2
        while true {
            let cand = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            if !fm.fileExists(atPath: cand.path) { return cand }; n += 1
        }
    }
    private func refresh() {
        if let data = try? JSONSerialization.data(withJSONObject: Self.installedApps()),
           let json = String(data: data, encoding: .utf8) {
            webView?.evaluateJavaScript("window.setApps && window.setApps(\(json))")
        }
    }
    private func folderURL(_ dest: String) -> URL {
        let fm = FileManager.default
        switch dest {
        case "Documents": return fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.homeDirectoryForCurrentUser
        case "Downloads": return fm.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? fm.homeDirectoryForCurrentUser
        case "Applications": return URL(fileURLWithPath: "/Applications")
        case "Home": return fm.homeDirectoryForCurrentUser
        default: return fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        }
    }

    private func getInfo(_ path: String) {
        // Escape before interpolating: an app name may legally contain a quote or a backslash,
        // which would otherwise terminate the AppleScript string literal early.
        let escaped = path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let src = "tell application \"Finder\"\nactivate\nopen information window of (POSIX file \"\(escaped)\" as alias)\nend tell"
        var e: NSDictionary?; NSAppleScript(source: src)?.executeAndReturnError(&e)
    }
    private func editName(_ path: String, current: String) {
        if isProtected(path) { systemBlocked(); return }
        let alert = NSAlert(); alert.messageText = "Edit Name"; alert.addButton(withTitle: "Rename"); alert.addButton(withTitle: "Cancel")
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); tf.stringValue = current; alert.accessoryView = tf
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newName = tf.stringValue.trimmingCharacters(in: .whitespaces); guard !newName.isEmpty else { return }
        let url = URL(fileURLWithPath: path)
        let dst = url.deletingLastPathComponent().appendingPathComponent(newName + (url.pathExtension.isEmpty ? "" : "." + url.pathExtension))
        do { try FileManager.default.moveItem(at: url, to: dst); refresh() } catch { NSSound.beep() }
    }
    private func duplicate(_ path: String) {
        if isProtected(path) { systemBlocked(); return }
        let url = URL(fileURLWithPath: path)
        let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        let dst = uniqueURL(url.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? "\(base) copy" : "\(base) copy.\(ext)"))
        do { try FileManager.default.copyItem(at: url, to: dst); refresh() } catch { NSSound.beep() }
    }
    private func trash(_ path: String, name: String) {
        if isProtected(path) { systemBlocked(); return }
        guard confirm("Move “\(name)” to the Trash?", "You can restore it from the Trash later.") else { return }
        do { try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil); refresh() } catch { NSSound.beep() }
    }
    private func transfer(_ path: String, to dest: String, copy: Bool) {
        if !copy && isProtected(path) { systemBlocked(); return }
        let url = URL(fileURLWithPath: path)
        let dst = uniqueURL(folderURL(dest).appendingPathComponent(url.lastPathComponent))
        do {
            if copy { try FileManager.default.copyItem(at: url, to: dst) }
            else { try FileManager.default.moveItem(at: url, to: dst); refresh() }
        } catch { NSSound.beep() }
    }
    private func createLink(_ path: String, name: String) {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let link = uniqueURL(desktop.appendingPathComponent(name))
        do { try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: path)) }
        catch { NSSound.beep() }
    }
    private func makeNewFolderOnDesktop() {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let dir = uniqueURL(desktop.appendingPathComponent("New Folder"))
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false); NSWorkspace.shared.activateFileViewerSelecting([dir]) }
        catch { NSSound.beep() }
    }
    fileprivate func resizeBy(corner: ResizeCorner, to mouse: NSPoint) {
        guard let panel = panel else { return }
        let f = panel.frame
        let minW: CGFloat = 360, minH: CGFloat = 220
        var x = f.minX, y = f.minY, w = f.width, h = f.height
        switch corner {
        case .br:  w = max(minW, mouse.x - f.minX); h = max(minH, f.maxY - mouse.y); x = f.minX;        y = f.maxY - h
        case .bl:  w = max(minW, f.maxX - mouse.x); h = max(minH, f.maxY - mouse.y); x = f.maxX - w;    y = f.maxY - h
        case .tr:  w = max(minW, mouse.x - f.minX); h = max(minH, mouse.y - f.minY); x = f.minX;        y = f.minY
        case .tl:  w = max(minW, f.maxX - mouse.x); h = max(minH, mouse.y - f.minY); x = f.maxX - w;    y = f.minY
        }
        panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
        scheduleReposition()   // keep the title-bar box hit areas aligned after resizing
    }

    private func pickOwnIcon(bundleID: String?) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.png, .jpeg, .tiff, .icns, .image]
        panel.allowsMultipleSelection = false; panel.message = "Choose an icon image"
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        // Persist per-theme (so the same icon also shows in the Dock / Start menu) when this
        // entry is a real app; path-only entries fall back to the per-window visual below.
        if let bid = bundleID, !bid.hasPrefix("/") {
            ThemeManager.shared.setCustomIcon(for: bid, path: url.path)
            reloadApps()   // rebuild the grid so the themed icon picks up the override
        }
        let mime = url.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
        let dataURL = "data:\(mime);base64,\(data.base64EncodedString())"
        webView?.evaluateJavaScript("window.setOwnIcon && window.setOwnIcon('\(dataURL)')")
    }

    /// Re-scan installed apps and push them to the grid (picks up icon overrides).
    private func reloadApps() {
        let apps = Self.installedApps()
        if let data = try? JSONSerialization.data(withJSONObject: apps),
           let json = String(data: data, encoding: .utf8) {
            webView?.evaluateJavaScript("window.setApps && window.setApps(\(json))")
        }
    }

    // MARK: - Installed apps + BeOS icon mapping

    /// BeOS icon keys (from beos-icons.js): generic, folder, browser, mail, messages, maps,
    /// photos, video, calendar, people, notes, settings, clock, calculator, terminal, text.
    private static let bundleIcon: [String: String] = [
        "com.apple.finder": "folder", "com.apple.Safari": "browser", "com.apple.mail": "mail",
        "com.apple.MobileSMS": "messages", "com.apple.Maps": "maps", "com.apple.Photos": "photos",
        "com.apple.FaceTime": "video", "com.apple.iCal": "calendar", "com.apple.AddressBook": "people",
        "com.apple.Notes": "notes", "com.apple.reminders": "text", "com.apple.Music": "generic",
        "com.apple.podcasts": "messages", "com.apple.TV": "video", "com.apple.calculator": "calculator",
        "com.apple.Terminal": "terminal", "com.apple.systempreferences": "settings", "com.apple.AppStore": "generic",
        "com.apple.Preview": "photos", "com.apple.TextEdit": "text", "com.apple.clock": "clock",
        "com.apple.ActivityMonitor": "generic", "com.apple.Console": "terminal", "com.apple.DiskUtility": "generic",
        "com.apple.FontBook": "text", "com.apple.keychainaccess": "settings", "com.apple.ScriptEditor2": "text",
        "com.apple.iWork.Pages": "text", "com.apple.iWork.Numbers": "calculator", "com.apple.iWork.Keynote": "photos",
        "com.apple.dt.Xcode": "terminal", "com.apple.freeform": "notes", "com.apple.weather": "maps",
        "com.apple.VoiceMemos": "messages", "com.apple.Home": "settings", "com.apple.shortcuts": "settings",
        "com.apple.QuickTimePlayerX": "video", "com.apple.Dictionary": "text", "com.apple.Stocks": "generic",
        "com.apple.Image_Capture": "photos", "com.apple.PhotoBooth": "photos", "com.apple.Automator": "settings",
    ]

    private static func iconKey(bundleID: String?, name: String) -> String {
        if let b = bundleID, let k = bundleIcon[b] { return k }
        let n = name.lowercased()
        func has(_ xs: [String]) -> Bool { xs.contains { n.contains($0) } }
        if has(["safari", "chrome", "firefox", "browser", "edge", "arc", "comet", "opera"]) { return "browser" }
        if has(["mail", "outlook", "spark"]) { return "mail" }
        if has(["message", "chat", "slack", "discord", "telegram", "whatsapp", "signal", "teams"]) { return "messages" }
        if has(["map"]) { return "maps" }
        if has(["calendar"]) { return "calendar" }
        if has(["contact", "people", "address"]) { return "people" }
        if has(["note"]) { return "notes" }
        if has(["calc"]) { return "calculator" }
        if has(["clock", "timer", "stopwatch"]) { return "clock" }
        if has(["terminal", "console", "code", "iterm", "warp"]) { return "terminal" }
        if has(["setting", "preference", "keychain", "config"]) { return "settings" }
        if has(["photo", "image", "preview", "pixel", "affinity", "gimp"]) { return "photos" }
        if has(["video", "movie", "player", "vlc", "quicktime", "tv", "music", "podcast"]) { return "video" }
        if has(["text", "edit", "word", "pages", "font", "writer", "doc"]) { return "text" }
        return "generic"
    }

    /// Themed icon (mapped PNG, else real app icon) as a small PNG data URL — the Mac OS 9 /
    /// Windows XP equivalent of BeOS' SVG icon set. Rendered into a FIXED 40×40 bitmap:
    /// NSImage.tiffRepresentation would otherwise emit the largest underlying rep (often 512px),
    /// so 30+ system icons produced multi-megabyte JSON that froze the main thread.
    private static func iconDataURL(bundleID: String?, path: String) -> String? {
        let img: NSImage
        var inset: CGFloat = 0, crisp = false
        if let b = bundleID {
            img = ThemeManager.shared.icon(for: b, size: 128)
            // Mapped pixel-art theme icons are edge-to-edge; native macOS icons carry ~10% built-in
            // transparent padding. Inset the theme icons by the same amount so all grid icons read
            // as one consistent size (fixes "native and Windows icons have different sizes").
            // Warp's icon view shows its 32-pixel drawings at their own size instead.
            if ThemeManager.shared.hasThemedIcon(for: b) {
                if isWarp || PlatinumBar.isCopland { crisp = [32, 64].contains(img.representations.first?.pixelsWide) } else { inset = 0.10 }
            }
        } else {
            img = NSWorkspace.shared.icon(forFile: path)
        }
        return pngDataURL(img, inset: inset, crisp: crisp)
    }

    /// Render an NSImage into a fixed 128×128 PNG data URL (bounded size — see note above).
    /// `inset` (fraction per side) pads edge-to-edge icons to match native icons' built-in margin.
    /// `crisp` repeats the pixels of a 32- or 64-pixel drawing, so each stays square on screen.
    private static func pngDataURL(_ img: NSImage, inset: CGFloat = 0, crisp: Bool = false) -> String? {
        let side = 128
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let pad = CGFloat(side) * inset
        img.draw(in: NSRect(x: pad, y: pad, width: CGFloat(side) - 2 * pad, height: CGFloat(side) - 2 * pad),
                 from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true,
                 hints: crisp ? [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)] : nil)
        NSGraphicsContext.restoreGraphicsState()
        // A 256-colour theme's grid is in the 256 colours too — the same snap the dock and the
        // desktop get, done once here rather than in every page.
        var out = rep
        if ThemeManager.shared.activeTheme?.config.hasMac256Palette == true {
            let img = NSImage(size: NSSize(width: side, height: side)); img.addRepresentation(rep)
            if let c = Mac256.icon(img, points: CGFloat(side), scale: 1).representations.first as? NSBitmapImageRep { out = c }
        }
        guard let png = out.representation(using: .png, properties: [:]) else { return nil }
        return "data:image/png;base64," + png.base64EncodedString()
    }

    /// The RetroMac "Television" streams as folder items (id = "tv:<uuid>").
    private static func tvItems() -> [[String: String]] {
        // A themed music/TV icon (used by the Mac OS 9 / Windows XP grids that show it.img).
        var img: String? = nil
        if let dir = ThemeManager.shared.activeTheme?.iconsDirectory {
            for cand in XPAqua.isOn ? ["tv.png"] : ["TVStreams.icns", "xp_music.png", "music.png", "video.png", "tv.png", "quicktime.png"] {
                let u = dir.appendingPathComponent(cand)
                if FileManager.default.fileExists(atPath: u.path), let i = NSImage(contentsOf: u) {
                    img = pngDataURL(i); break
                }
            }
        }
        return AppSettings.shared.tvBookmarks.map { bm in
            var rec: [String: String] = ["id": "tv:\(bm.id.uuidString)", "name": bm.name, "path": "", "icon": "video"]
            if let img = img { rec["img"] = img }
            return rec
        }
    }

    /// The directories `installedApps()` scans. Anything the web page hands back has to be a
    /// direct `.app` child of one of them, or it is not something this window put on screen.
    /// The packages DR2's catalogue listed last, by path: the only ones it opens.
    private var rhapsodyPaths: Set<String> = []

    /// Rhapsody's Applications: every app GEM's scan finds (subfolders included, two copies of one
    /// app told apart by their folder or disk), by path, read off the main thread.
    private func loadRhapsodyCatalogue() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apps = GEMApps.scan(roots: GEMApps.roots).sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
            DispatchQueue.main.async { [weak self] in
                // The pictures on the main thread: the theme's icon cache is not shared across threads.
                let items: [[String: String]] = apps.map { a in
                    var rec = ["id": a.url.path, "name": a.label, "path": a.url.path, "icon": Self.iconKey(bundleID: a.bundleID, name: a.name)]
                    if let img = Self.iconDataURL(bundleID: a.bundleID, path: a.url.path) { rec["img"] = img }
                    return rec
                }
                guard let self, let wv = self.webView,
                      let data = try? JSONSerialization.data(withJSONObject: items), let json = String(data: data, encoding: .utf8) else { return }
                self.rhapsodyPaths = Set(apps.map(\.url.path))
                wv.evaluateJavaScript("window.setApps && window.setApps(\(json))")
                self.pushRhapsodyView()
            }
        }
    }

    // MARK: - Rhapsody DR2: View › Icons / Columns, the shelf, File › Open

    /// The catalogue's view (the browser's columns, else icons), whether the shelf shows (hidden at
    /// first, as in DR2) and the apps dropped on it by path, kept across launches.
    static var rhapsodyColumns: Bool {
        get { UserDefaults.standard.bool(forKey: "rhapsodyCatalogueColumns") }
        set { UserDefaults.standard.set(newValue, forKey: "rhapsodyCatalogueColumns") }
    }
    static var rhapsodyShelfShown: Bool {
        get { UserDefaults.standard.bool(forKey: "rhapsodyShelfShown") }
        set { UserDefaults.standard.set(newValue, forKey: "rhapsodyShelfShown") }
    }
    static var rhapsodyShelf: [String] {
        get { UserDefaults.standard.stringArray(forKey: "rhapsodyShelf") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "rhapsodyShelf") }
    }

    func setRhapsodyColumns(_ on: Bool) { Self.rhapsodyColumns = on; pushRhapsodyView() }
    func toggleRhapsodyShelf() { Self.rhapsodyShelfShown.toggle(); pushRhapsodyView() }
    /// Opens the app selected in the window (File › Open, ⌘O).
    func openSelection() { webView?.evaluateJavaScript("window.openSelected && window.openSelected()") }

    private func pushRhapsodyView() {
        guard kind == .apps, RetroFrameTheme.isRhapsody, let wv = webView,
              let data = try? JSONSerialization.data(withJSONObject: Self.rhapsodyShelf), let shelf = String(data: data, encoding: .utf8) else { return }
        wv.evaluateJavaScript("window.setRhapsodyView && window.setRhapsodyView(\(Self.rhapsodyColumns), \(Self.rhapsodyShelfShown), \(shelf))")
    }

    private static var appSearchDirs: [String] {
        ["/Applications", "/Applications/Utilities",
         "/System/Applications", "/System/Applications/Utilities",
         NSHomeDirectory() + "/Applications"]
    }

    /// Returns the canonical path if it is an existing app inside a scanned directory, else nil.
    private static func validatedAppPath(_ path: String) -> String? {
        let std = URL(fileURLWithPath: path).standardizedFileURL
        guard std.pathExtension == "app" else { return nil }
        let parent = std.deletingLastPathComponent().path
        guard appSearchDirs.contains(parent) else { return nil }
        guard FileManager.default.fileExists(atPath: std.path) else { return nil }
        return std.path
    }

    private static func installedApps() -> [[String: String]] {
        let k = RetroFrameTheme.key()
        let themed = (k == "macos6" || k == "system7" || k == "macos9" || k == "winxp" || k == "maiksfav"
                      || k == "macosx" || k == "xpaqua" || k == "xpbeos" || k == "snowleopard" || k == "win98" || k == "cde" || k == "os2")
        let fm = FileManager.default
        let dirs = appSearchDirs
        var seen = Set<String>()
        var out: [[String: String]] = []
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let path = dir + "/" + item
                let url = URL(fileURLWithPath: path)
                let bundleID = Bundle(url: url)?.bundleIdentifier
                let key = bundleID ?? path
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                let name = fm.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                var rec: [String: String] = ["id": bundleID ?? path, "name": name, "path": path,
                                             "icon": iconKey(bundleID: bundleID, name: name)]
                if themed, let dataURL = iconDataURL(bundleID: bundleID, path: path) { rec["img"] = dataURL }
                out.append(rec)
            }
        }
        return out.sorted { ($0["name"] ?? "").localizedCaseInsensitiveCompare($1["name"] ?? "") == .orderedAscending }
    }
}

enum ResizeCorner { case br, bl, tr, tl }

/// Transparent grip over a window resize gadget: dragging it resizes the window,
/// anchoring the opposite corner.
final class ResizeOverlayView: NSView {
    var onResize: ((NSPoint) -> Void)?   // owning controller resizes ITS window
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        onResize?(NSEvent.mouseLocation)
    }
}
