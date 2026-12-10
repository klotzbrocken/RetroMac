import AppKit
import WebKit

/// Windows Vista's Sidebar: a column on the right edge of the main screen, from the menu bar
/// down to the taskbar, holding gadgets (clock, calendar, CPU/memory meter). Shown for themes
/// that declare `sidebar`. It sits below normal windows, as Vista's did unless "always on top"
/// was ticked. The gadgets live in one web page; this feeds it the CPU and memory load once a
/// second and keeps the user's choice of gadgets.
final class SidebarController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {

    static let shared = SidebarController()
    static let width: CGFloat = 150
    static let vistaGadgets: [(id: String, title: String)] = [("clock", "Clock"), ("calendar", "Calendar"), ("cpu", "CPU Meter")]
    /// Longhorn 4051's tiles (Bild 7): a slide show, Quick Launch and the clock.
    static let longhornGadgets: [(id: String, title: String)] = [("search", "Search"), ("slideshow", "Slide Show"), ("quicklaunch", "Quick Launch"),
                                                                 ("tray", "System Tray"), ("clock", "Clock")]
    private var skin: String? { ThemeManager.shared.activeTheme?.config.sidebar?.skin }
    private var allGadgets: [(id: String, title: String)] { skin == "longhorn" ? Self.longhornGadgets : Self.vistaGadgets }
    private var slideTimer: Timer?
    private var slideIndex = 0

    private var panel: NSPanel?
    private var webView: WKWebView?
    private var timer: Timer?
    private var lastTicks: SystemSampler.Ticks?
    private var screenObserver: NSObjectProtocol?
    private var wakeObservers: [NSObjectProtocol] = []
    /// Vista keeps the keys it always had; another theme's Sidebar remembers its own, so Longhorn's
    /// opens on first use even where Vista's was closed.
    private var themeSuffix: String { Self.suffix(ThemeManager.shared.activeTheme?.config.id) }
    private static func suffix(_ themeID: String?) -> String {
        let id = themeID ?? ""
        return id == "com.retromac.microsoft.windowsvista" || id.isEmpty ? "" : "." + id
    }
    private var gadgetsKey: String { "sidebarGadgets" + themeSuffix }

    /// True while the theme has a Sidebar at all (whether or not the user closed it).
    var isAvailable: Bool { !AppSettings.shared.dockOnly && AppSettings.shared.activeDesktopSource != .finder && ThemeManager.shared.activeTheme?.config.sidebar != nil }
    var isShown: Bool { panel != nil }
    /// Longhorn's Sidebar with its Quick Launch tile on: the taskbar leaves its own out.
    var holdsQuickLaunch: Bool { isShown && loadedSkin == "longhorn" && gadgets.contains("quicklaunch") }

    /// Longhorn's Sidebar runs the full height of the right edge, so the taskbar stops short of it.
    func taskbarInset(on screen: NSScreen) -> CGFloat {
        guard loadedSkin == "longhorn", let p = panel, p.frame.intersects(screen.frame) else { return 0 }
        return p.frame.width
    }

    /// The panel's width on screen: 150 pt, Longhorn's scaled with the screen (see `zoom`).
    var panelWidth: CGFloat { panel?.frame.width ?? Self.width }

    /// Longhorn's Sidebar is laid out in 4074's pixels at 1024 × 768 and zoomed by the screen's
    /// height, so it keeps the share of the screen it had there whatever the aspect ratio.
    private var zoom: CGFloat = 1

    /// "Close Sidebar" sticks, across theme switches and launches, until it is opened again.
    private var userClosed: Bool {
        get { UserDefaults.standard.bool(forKey: "sidebarClosed" + themeSuffix) }
        set { UserDefaults.standard.set(newValue, forKey: "sidebarClosed" + themeSuffix) }
    }

    static func isClosed(themeID: String?) -> Bool { UserDefaults.standard.bool(forKey: "sidebarClosed" + suffix(themeID)) }
    static func setClosed(_ closed: Bool, themeID: String?) { UserDefaults.standard.set(closed, forKey: "sidebarClosed" + suffix(themeID)) }

    func update() {
        defer { DispatchQueue.main.async { LonghornWatermark.shared.update() } }   // it moves aside for the Sidebar
        guard isAvailable, !userClosed, let config = ThemeManager.shared.activeTheme?.config.sidebar else { hide(); return }
        if panel != nil, loadedSkin != (config.skin ?? "") { hide() }   // Vista → Longhorn: the page dresses anew
        show(defaultGadgets: config.gadgets ?? allGadgets.map(\.id))
    }

    /// Open or close it — the Start menu's "Windows Sidebar" entry.
    func toggle() { userClosed = isShown; update() }

    private var loadedSkin = ""

    func hide() {
        let hadTaskbarRoom = loadedSkin == "longhorn" && panel != nil
        defer { if hadTaskbarRoom { DockController.shared.sidebarChanged() } }
        timer?.invalidate(); timer = nil
        slideTimer?.invalidate(); slideTimer = nil
        if let o = appsObserver { NotificationCenter.default.removeObserver(o); appsObserver = nil }
        if let o = screenObserver { NotificationCenter.default.removeObserver(o); screenObserver = nil }
        wakeObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver); wakeObservers = []
        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.configuration.userContentController.removeAllScriptMessageHandlers()
        }
        webView = nil
        panel?.orderOut(nil); panel = nil
        lastTicks = nil
    }

    private var defaultGadgets: [String] = []
    /// The gadgets on show: the user's choice from the "+" menu, else the theme's.
    private var gadgets: [String] {
        get { UserDefaults.standard.stringArray(forKey: gadgetsKey) ?? defaultGadgets }
        set { UserDefaults.standard.set(newValue, forKey: gadgetsKey) }
    }

    private func show(defaultGadgets: [String]) {
        self.defaultGadgets = defaultGadgets
        if panel == nil { loadedSkin = skin ?? "" }   // before the first reposition: Longhorn's runs full height
        // The taskbar may come up after the theme switch that calls this; look again once it has.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.reposition() }
        guard panel == nil else { reposition(); return }
        guard let html = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Sidebar/Sidebar.html"),
              FileManager.default.fileExists(atPath: html.path) else { return }

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()   // a bundled page with nothing to keep
        cfg.userContentController.add(self, name: "sidebar")
        let wv = FirstMouseWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = self
        wv.autoresizingMask = [.width, .height]
        wv.setValue(false, forKey: "drawsBackground")

        let p = KeyableWidgetPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 400),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the desktop icons (normal − 4), below every app window.
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 3)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        // No .fullScreenAuxiliary: the Sidebar stays off full-screen Spaces by itself.
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.contentView = wv
        panel = p; webView = wv

        // After standby the displays come back in steps: put it in place and in front once they have.
        wakeObservers = [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification].map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.reposition(); self?.panel?.orderFrontRegardless() }
            }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            // The taskbar settles after the screen change; follow it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.reposition() }
        }
        reposition()
        wv.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        p.orderFrontRegardless()

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.sample() }
        loadedSkin = skin ?? ""
        if skin == "longhorn" {
            slideTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.nextSlide() }
            appsObserver = NotificationCenter.default.addObserver(forName: .dockAppsChanged, object: nil, queue: .main) { [weak self] _ in self?.pushLaunchers() }
            DockController.shared.sidebarChanged()
        }
    }

    private var topInset: CGFloat = 17
    private var appsObserver: NSObjectProtocol?
    private func pushTopInset() {
        let h = loadedSkin == "longhorn" ? "\(Int(max(17, topInset / zoom)))px" : ""   // page pixels, before the zoom
        webView?.evaluateJavaScript("document.getElementById('bar').style.height='\(h)'")
    }

    private func reposition() {
        guard let panel = panel, let screen = NSScreen.main else { return }
        var f = screen.visibleFrame
        // With the menu bar hidden its strip still slides in under the pointer and takes the
        // click, so Vista's "+" has to sit below it either way. Longhorn has no "+" and runs
        // to the top edge (4074).
        if loadedSkin != "longhorn" {
            f.size.height = min(f.height, screen.frame.maxY - NSStatusBar.system.thickness - f.minY)
        }
        // Longhorn's runs down to the screen's foot beside the taskbar (4051 Bild 7, 4074).
        // A hidden menu bar still keeps its strip out of visibleFrame, so take the screen's top.
        if loadedSkin == "longhorn" {
            let barHides = AppSettings.shared.hideMenuBar || (OriginalSettings.read("-g", "_HIHideMenuBar") as? Bool) == true
            f = NSRect(x: f.minX, y: screen.frame.minY, width: f.width, height: (barHides ? screen.frame.maxY : f.maxY) - screen.frame.minY)
            // The strip slides in over the top on hover, so the search field starts below it.
            let strip = screen.frame.maxY - screen.visibleFrame.maxY
            topInset = barHides ? max(strip, NSStatusBar.system.thickness) + 4 : 17
            zoom = max(1, screen.frame.height / 768)
        }
        // Stop at the taskbar, as Vista's did.
        else if let bar = DockController.shared.barScreenFrame, bar.intersects(f), bar.maxY < f.maxY - 100 {
            f.size.height = f.maxY - bar.maxY; f.origin.y = bar.maxY
        }
        if loadedSkin != "longhorn" { zoom = 1 }
        webView?.pageZoom = zoom
        let width = (Self.width * zoom).rounded()
        panel.setFrame(NSRect(x: f.maxX - width, y: f.minY, width: width, height: f.height), display: true)
        pushTopInset()
    }

    // MARK: - Data

    /// CPU and memory in percent, once a second. Only the system totals are read (no process
    /// list), so this costs next to nothing.
    private func sample() {
        if loadedSkin == "longhorn" { pushTray() }
        guard let wv = webView, let now = SystemSampler.totalTicks() else { return }
        defer { lastTicks = now }
        guard let last = lastTicks, let load = SystemSampler.load(from: last, to: now) else { return }
        var ram = 0.0
        if let vm = SystemSampler.vmStats(), let physical = SystemSampler.sysctlUInt64("hw.memsize"), physical > 0 {
            let used = UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
            ram = min(100, Double(used * UInt64(vm_kernel_page_size)) / Double(physical) * 100)
        }
        wv.evaluateJavaScript("window.update && window.update({cpu:\(Int(load.busy.rounded())),ram:\(Int(ram.rounded()))})")
    }

    // MARK: - Page

    /// macOS may end the page's process while the Mac sleeps; the panel is transparent, so the
    /// Sidebar was simply gone. Load it again; didFinish puts everything back on it.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard let html = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Sidebar/Sidebar.html") else { return }
        webView.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let skin { webView.evaluateJavaScript("window.setSkin && window.setSkin('\(skin)')") }
        pushGadgets()
        sample()
        if skin == "longhorn" { pushLaunchers(); pushTray(force: true); nextSlide(); pushTopInset() }
    }

    // MARK: - Longhorn's tiles

    /// The slide show's folder: the user's choice, else Pictures.
    private var slideFolder: URL {
        UserDefaults.standard.string(forKey: "sidebarSlideFolder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
    }

    /// The next picture, made small off the main thread; a folder without pictures leaves the tile
    /// saying so, and the show waits.
    private func nextSlide() {
        guard gadgets.contains("slideshow") else { return }
        let folder = slideFolder, index = slideIndex
        slideIndex += 1
        DispatchQueue.global(qos: .utility).async {
            let all = Self.pictures(in: folder)
            let url = all.isEmpty ? nil : all[index % all.count]
            let data = url.flatMap { Self.thumbnail($0, width: 292) }
            DispatchQueue.main.async { [weak self] in
                let js = data.map { "'data:image/jpeg;base64,\($0.base64EncodedString())'" } ?? "null"
                self?.webView?.evaluateJavaScript("window.setSlide && window.setSlide(\(js))")
            }
        }
    }

    /// Up to 500 pictures in the folder and its first level of subfolders, by name.
    static func pictures(in folder: URL) -> [URL] {
        let fm = FileManager.default, kinds: Set<String> = ["jpg", "jpeg", "png", "heic", "gif", "tif", "tiff"]
        var out: [URL] = []
        for item in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [] {
            if kinds.contains(item.pathExtension.lowercased()) { out.append(item) }
            else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, item.pathExtension.isEmpty {
                out += ((try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
                    .filter { kinds.contains($0.pathExtension.lowercased()) }
            }
            if out.count >= 500 { break }
        }
        return out.sorted { $0.path < $1.path }
    }

    private static func thumbnail(_ url: URL, width: CGFloat) -> Data? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: width * 1.5] as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    /// Quick Launch: the default browser and mail program, each by its themed icon.
    /// The taskbar's Quick Launch: the apps pinned to it, in its order.
    private var launchers: [String] { AppManager.shared.apps.map(\.bundleID) }
    private func pushLaunchers() {
        let items = launchers.map { bid -> String in
            let png = ThemeManager.shared.icon(for: bid, size: 32).tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid).map { FileManager.default.displayName(atPath: $0.path) } ?? bid
            return "{id:'\(bid)',name:'\(name.replacingOccurrences(of: "'", with: "\\'"))',icon:'data:image/png;base64,\(png?.base64EncodedString() ?? "")'}"
        }
        webView?.evaluateJavaScript("window.setLaunchers && window.setLaunchers([\(items.joined(separator: ","))])")
    }

    private var lastTrayState = ""

    private func pushTray(force: Bool = false) {
        let status = MenuHardwareStatus.current
        let messenger = DockView.trayMessengerIconName()
        let key = [status.networkLabel, status.batteryLabel, String(status.muted), String(status.volume != nil), String(status.wifiStrength < 0.6), messenger].joined(separator: "|")
        guard force || key != lastTrayState else { return }
        lastTrayState = key
        var items: [[String: String]] = []
        func add(_ id: String, _ name: String, file: String? = nil, fallback: NSImage? = nil) {
            let themed = file.flatMap { ThemeManager.shared.activeTheme?.iconResource($0) }.flatMap { NSImage(contentsOf: $0) }
            guard let tiff = (themed ?? fallback)?.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            items.append(["id": id, "name": name, "icon": "data:image/png;base64," + png.base64EncodedString()])
        }
        if status.usesWiFi { add("network", status.networkLabel, fallback: status.wirelessTrayImage) }
        else { add("network", status.networkLabel, file: "lh_network.png") }
        if let fraction = status.battery {
            add("battery", status.batteryLabel, fallback: StripArt.image(StripArt.battery(fraction: fraction, charging: status.charging)))
        }
        if status.volume != nil { add("volume", status.muted ? "Volume — muted" : "Volume", file: "volume.png") }
        add("messenger", "Messenger", file: messenger)
        if let data = try? JSONSerialization.data(withJSONObject: items), let json = String(data: data, encoding: .utf8) {
            webView?.evaluateJavaScript("window.setTray && window.setTray(" + json + ")")
        }
    }

    private func trayAction(_ id: String) {
        switch id {
        case "network": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!)
        case "battery": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
        case "volume": NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
        case "messenger": NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Messages.app"), configuration: .init())
        default: break
        }
    }

    @objc private func chooseSlideFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.directoryURL = slideFolder
        panel.message = L("Choose the folder whose pictures the slide show shows")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: "sidebarSlideFolder")
        slideIndex = 0
        nextSlide()
    }

    private func pushGadgets() {
        let list = gadgets.map { "'\($0)'" }.joined(separator: ",")
        webView?.evaluateJavaScript("window.setGadgets && window.setGadgets([\(list)])")
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "sidebar", let wv = webView, let body = message.body as? [String: Any] else { return }
        if let bid = body["launch"] as? String, launchers.contains(bid) { AppLauncher.launchOrActivate(bundleID: bid); return }
        if let q = body["search"] as? String { if !q.isEmpty { NSWorkspace.shared.showSearchResults(forQueryString: q) }; return }
        if let t = body["tray"] as? String { trayAction(t); return }
        // A gadget dragged to a new place: the order of those on show, top down.
        if let order = body["order"] as? [String] { gadgets = order.filter { id in allGadgets.contains { $0.id == id } }; return }
        guard let x = body["x"] as? Double, let y = body["y"] as? Double else { return }
        if let tile = body["tile"] as? String { tileMenu(tile, at: NSPoint(x: x, y: y), in: wv); return }
        // The "+" and a right-click both open this: which gadgets to show (Vista's "Add Gadgets"
        // gallery, cut down to a list) and "Close Sidebar".
        let menu = NSMenu()
        for g in allGadgets {
            let item = NSMenuItem(title: g.title, action: #selector(toggleGadget(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = g.id
            item.state = gadgets.contains(g.id) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        if skin == "longhorn" {
            let pick = NSMenuItem(title: "Choose Slide Show Folder…", action: #selector(chooseSlideFolder), keyEquivalent: "")
            pick.target = self
            menu.addItem(pick)
            menu.addItem(.separator())
        }
        let close = NSMenuItem(title: "Close Sidebar", action: #selector(closeSidebar), keyEquivalent: "")
        close.target = self
        menu.addItem(close)
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: y), in: wv)   // page coordinates: WKWebView is flipped
    }

    @objc private func closeSidebar() { userClosed = true; hide(); LonghornWatermark.shared.update() }

    @objc private func toggleGadget(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var list = gadgets
        if let i = list.firstIndex(of: id) { list.remove(at: i) } else {
            // In after the gadget it follows in the Sidebar's own list, keeping the order the user dragged.
            let before = allGadgets.map(\.id).prefix { $0 != id }.last(where: list.contains)
            list.insert(id, at: before.flatMap { list.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        gadgets = list
        pushGadgets()
        if id == "slideshow" { nextSlide() }
        if id == "quicklaunch" { DockController.shared.sidebarChanged() }
    }

    /// 4051's tile options, behind the triangle at a tile's top right: Move Up, Move Down and
    /// Remove from Sidebar, and the slide show's Properties (its folder).
    private func tileMenu(_ id: String, at point: NSPoint, in view: NSView) {
        let list = gadgets
        guard let i = list.firstIndex(of: id) else { return }
        let menu = NSMenu(); menu.autoenablesItems = false
        func add(_ title: String, _ enabled: Bool = true, _ run: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
            let action = MenuAction(run); item.target = action; item.representedObject = action
            item.isEnabled = enabled; menu.addItem(item)
        }
        add("Move Up", i > 0) { [weak self] in self?.move(id, by: -1) }
        add("Move Down", i < list.count - 1) { [weak self] in self?.move(id, by: 1) }
        menu.addItem(.separator())
        add("Remove from Sidebar") { [weak self] in
            self?.gadgets.removeAll { $0 == id }; self?.pushGadgets()
            if id == "quicklaunch" { DockController.shared.sidebarChanged() }
        }
        if id == "slideshow" { add("Properties…") { [weak self] in self?.chooseSlideFolder() } }
        menu.popUp(positioning: nil, at: point, in: view)
    }

    func move(_ id: String, by step: Int) {
        var list = gadgets
        guard let i = list.firstIndex(of: id), list.indices.contains(i + step) else { return }
        list.swapAt(i, i + step)
        gadgets = list
        pushGadgets()
    }
}

/// The Sidebar is a panel of an app that is rarely active: the click that makes it key has to
/// reach the page too, or a tile could never be dragged with the first press.
private final class FirstMouseWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
