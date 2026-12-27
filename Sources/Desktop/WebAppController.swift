import AppKit
import WebKit

/// Key-accepting borderless panel — the 98.js games need keyboard input.
final class WebAppPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Themed app window: NATIVE chrome (Win98 spec / XP Luna / plain) drawn in Swift —
/// crisp at any scale, close always works — hosting a WKWebView that loads the target
/// URL top-level (sites that forbid iframes, like yahoo.com, work fine).
final class WebAppController: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {

    private static var openWindows: [String: WebAppController] = [:]

    /// A page that draws its whole window, as programs with a frame of their own did: where it is
    /// dragged and where its two buttons are, from the page's top left.
    /// `idle`: a button drawn there that does nothing, so that a click on it is not taken for its neighbour.
    struct OwnFrame { let bar: NSRect; var minimize = NSRect.zero; let close: NSRect; var idle = NSRect.zero }

    /// `messageHandler`: a bundled page's own bridge to the app (SETI@home), local pages only.
    /// `taskbar`: the window's taskbar button; with one it minimises into it and zooms.
    static func open(name: String, url rawURL: String, width: CGFloat, height: CGFloat, icon: String? = nil, titleOnly: Bool = false,
                     messageHandler: (String, WKScriptMessageHandler)? = nil, startScript: String? = nil, taskbar: PanelTask? = nil, ownFrame: OwnFrame? = nil) {
        let url = rehomed(rawURL)
        if openWindows[url] != nil, let taskbar { taskbar.restore(); return }
        if let existing = openWindows[url], existing.panel?.isVisible == true {
            existing.panel?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let c = WebAppController(name: name, url: url, size: NSSize(width: width, height: height), icon: icon, titleOnly: titleOnly)
        c.messageHandler = messageHandler
        c.startScript = startScript
        c.taskbar = taskbar
        c.ownFrame = ownFrame
        openWindows[url] = c
        c.show()
    }

    /// Hosts that serve the self-contained 98.js apps and may carry the native Save/Print
    /// bridge. The apps come from 98.js.org, the upstream project's own site (Isaiah Odhner,
    /// github.com/1j01/98). The bored-entertainment fork that hosted them before (github.io,
    /// then bored-win98.pisaucer.com) went off the air in September 2026 — its DNS name is
    /// gone — and the github.io URL still 301-redirects into that void, so neither of the old
    /// hosts is trusted any more: a redirect there would only land on nothing. Themes and
    /// bookmarks that still name the old host are rewritten on load (`rehomed(_:)`).
    static func isTrusted98Host(_ host: String?) -> Bool {
        host == "98.js.org"
    }

    /// True only for a trusted 98.js APP URL — this gates the native Save/Print bridge,
    /// path-scoped to where the apps actually live (/programs/). Unrelated content later
    /// hosted elsewhere on the same domain does NOT inherit the bridge.
    static func isTrusted98App(_ urlString: String) -> Bool {
        guard let c = URLComponents(string: urlString), c.scheme == "https" else { return false }
        return c.host == "98.js.org" && c.path.hasPrefix("/programs/")
    }

    /// The old hosts' program URLs, moved to the live one. A user theme imported or duplicated
    /// before the move still carries them, and so does a saved desktop layout; the bundled
    /// manifests were rewritten, but those cannot be.
    static func rehomed(_ urlString: String) -> String {
        for old in ["https://bored-win98.pisaucer.com/programs/", "https://bored-entertainment.github.io/98.js/programs/"]
        where urlString.hasPrefix(old) {
            return "https://98.js.org/programs/" + urlString.dropFirst(old.count)
        }
        return urlString
    }

    private let appName: String
    private let appURL: String
    private let appIcon: String?
    private let titleOnly: Bool   // force just a title bar + close (no nav chrome), e.g. video/game windows
    private var localQuery: String?   // query string for a local file URL (loadFileURL can't carry one)
    private let size: NSSize
    private var panel: WebAppPanel?
    private var preZoomFrame: NSRect?

    /// System 6 zoom box: toggle the window between its size and (near-)full screen.
    private func toggleZoom() {
        guard let p = panel, let screen = p.screen ?? NSScreen.main else { return }
        if let f = preZoomFrame {
            p.setFrame(f, display: true, animate: true); preZoomFrame = nil
        } else {
            preZoomFrame = p.frame
            // A Windows program's maximise reaches the edges and the taskbar; the Mac's zoom stops short.
            p.setFrame(taskbar == nil ? screen.visibleFrame.insetBy(dx: 24, dy: 24)
                                      : DesktopIconsController.iconArea(of: screen, bar: DockController.shared.barScreenFrame), display: true, animate: taskbar == nil)
        }
    }
    private weak var webView: WKWebView?
    private var bridgeActive = false   // true only for trusted 98.js windows (native Save/Print)
    private var messageHandler: (String, WKScriptMessageHandler)?
    private var startScript: String?   // runs before the scripts of a page of the app's own
    private var taskbar: PanelTask?
    private var ownFrame: OwnFrame?

    static func close(url: String) { openWindows[url]?.close() }
    /// Runs `js` in the open window of `url`, if there is one.
    static func run(url: String, js: String) { openWindows[rehomed(url)]?.webView?.evaluateJavaScript(js) }
    static func isOpen(url: String) -> Bool { openWindows[url] != nil }
    static func panel(url: String) -> NSWindow? { openWindows[url]?.panel }
    /// Posted with the window's URL as object once it is closed.
    static let didClose = Notification.Name("WebAppControllerDidClose")

    private init(name: String, url: String, size: NSSize, icon: String? = nil, titleOnly: Bool = false) {
        self.appName = name; self.appURL = url; self.size = size; self.appIcon = icon; self.titleOnly = titleOnly
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged),
                                               name: .dockThemeChanged, object: nil)
    }

    @objc private func themeChanged() { close() }

    /// Windows XP · Aqua's green gem and double-click: the work area without the taskbar, and back.
    private var restFrame: NSRect?
    private func toggleMaximized() {
        guard let p = panel, let screen = p.screen ?? NSScreen.main else { return }
        if let f = restFrame { p.setFrame(f, display: true); restFrame = nil; return }
        restFrame = p.frame
        p.setFrame(WorkArea.maximized(on: screen), display: true)
    }

    private func show() {
        let frame = NSRect(origin: .zero, size: size)
        // A window is a trusted self-contained 98.js app ONLY if it is served from the exact
        // 98.js host + path — not any URL that merely contains "github.io" somewhere (e.g.
        // github.io.evil.com or example.com/?github.io). Trusted apps get the native
        // Save/Print bridge and no nav chrome; everything else is a plain browser window.
        let isTrusted98 = Self.isTrusted98App(appURL)
        // titleOnly windows (Fun Stuff videos / Hover) get just a caption bar — no nav chrome and
        // no Save/Print bridge (the bridge stays gated to the real trusted-98 apps).
        let showNav = titleOnly ? false : !isTrusted98
        bridgeActive = isTrusted98
        // Resolve the launching desktop icon from the active theme bundle for the title bar.
        let iconImage: NSImage? = ThemeManager.shared.activeTheme?.iconResource(appIcon)
            .flatMap { NSImage(contentsOf: $0) }
        let chrome = WebAppChromeView(frame: frame, title: appName, showNav: showNav, iconImage: iconImage)
        chrome.onClose = { [weak self] in self?.close() }
        if let taskbar {
            chrome.drawsWindowControls = true
            if XPAqua.isOn {   // the gems beside the red one work too
                chrome.windowControls = true
                chrome.onZoom = { [weak self] in self?.toggleMaximized() }
            }
            chrome.onMinimize = { taskbar.minimize() }
        }

        let cfg = WKWebViewConfiguration()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        if titleOnly { cfg.mediaTypesRequiringUserActionForPlayback = [] }   // autoplay Fun Stuff videos
        if appURL.hasPrefix("/") || appURL.hasPrefix("file://") {
            // Local bundled web apps (e.g. the offline Hover game) load sounds/data via XHR, which
            // WKWebView blocks for file:// origins by default → enable file-URL access.
            cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
            cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
        }
        // Bridge the hosted apps' File/Print menus to native macOS: window.print() and
        // <a download> clicks (how Notepad/Paint "Save"/"Save As" fall back when the
        // File System Access API is unavailable, as it is in WKWebView) are routed to Swift.
        //
        // SECURITY: only install the bridge for the self-contained 98.js app windows — NOT
        // for the IE/browser windows (`showNav`), which load arbitrary websites. And only from
        // the main frame (checked in `didReceive`), so iframes, including the sites 98.js's own
        // Internet Explorer browses, can never trigger a native save/print dialog.
        if bridgeActive {
            let ucc = WKUserContentController()
            ucc.add(self, name: "webapp")
            ucc.addUserScript(WKUserScript(source: Self.bridgeJS, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true))
            ucc.addUserScript(WKUserScript(source: Self.saveAsJS, injectionTime: .atDocumentEnd,
                                           forMainFrameOnly: true))
            // Internet Explorer (98.js explorer shell): point its hardcoded Home button at RetroMac.
            if appURL.contains("programs/explorer") {
                ucc.addUserScript(WKUserScript(source: Self.homeOverrideJS, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true))
            }
            cfg.userContentController = ucc
        } else if titleOnly, appURL.lowercased().contains("youtube.com") {
            // YouTube watch pages open behind an EU cookie-consent wall; auto-dismiss it so the
            // video plays without the user having to click through (these clips have embedding
            // disabled by their owners, so the full watch page is the only way to play them).
            let ucc = WKUserContentController()
            ucc.addUserScript(WKUserScript(source: Self.youTubeConsentJS, injectionTime: .atDocumentEnd,
                                           forMainFrameOnly: true))
            cfg.userContentController = ucc
        }

        if let (name, handler) = messageHandler, appURL.hasPrefix("/") || appURL.hasPrefix("file://") {
            cfg.userContentController.add(handler, name: name)
            if let startScript {
                cfg.userContentController.addUserScript(WKUserScript(source: startScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            }
        }
        let wv = WKWebView(frame: chrome.contentRect(), configuration: cfg)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.uiDelegate = self
        if appURL.hasPrefix("/") || appURL.hasPrefix("file://") {
            // Local file (e.g. a bundled Fun Stuff video, or the offline Hover game) — WKWebView
            // plays/serves it directly. `loadFileURL` needs a bare file path, so a query string
            // (e.g. "?retro") is split off and re-attached via loadSimulatedRequest-style reload.
            let raw = appURL.hasPrefix("file://") ? (URL(string: appURL) ?? URL(fileURLWithPath: appURL)) : URL(fileURLWithPath: appURL)
            var comps = URLComponents(url: raw, resolvingAgainstBaseURL: false)
            let query = comps?.query
            comps?.query = nil
            let fileURL = comps?.url ?? raw
            // A query string (e.g. "?retro") can't ride along with loadFileURL — remember it and
            // hand it to the page as `window.__rmQuery` once it has loaded (see didFinish).
            localQuery = (query?.isEmpty == false) ? query : nil
            wv.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())
        } else if let u = URL(string: appURL) { wv.load(URLRequest(url: u)) }
        chrome.embed(wv)
        self.webView = wv
        chrome.onBack = { [weak wv] in if wv?.canGoBack == true { wv?.goBack() } }
        chrome.onForward = { [weak wv] in if wv?.canGoForward == true { wv?.goForward() } }
        chrome.onZoom = { [weak self] in self?.toggleZoom() }

        let p = WebAppPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.level = .normal
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = BeLook.host == nil
        p.hidesOnDeactivate = false
        p.minSize = NSSize(width: 360, height: 240)            // resizable, with a floor
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // Windows 7: real Aero glass. Put an NSVisualEffectView (behindWindow) behind the chrome
        // so the live desktop is blurred through the translucent title bar + frame; the chrome
        // draws its tints semi-transparently (see drawWin7). Other themes keep the opaque chrome.
        if let own = ownFrame {
            wv.setValue(false, forKey: "drawsBackground")
            p.contentView = hostOwnFrame(own, wv)
        } else if RetroFrameTheme.key() == "win7" {
            let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
            container.autoresizesSubviews = true
            let glass = AeroGlassView(frame: container.bounds)
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 6
            glass.layer?.masksToBounds = true
            chrome.frame = container.bounds
            chrome.autoresizingMask = [.width, .height]
            container.addSubview(glass)
            container.addSubview(chrome)
            p.contentView = container
        } else {
            p.contentView = chrome
        }
        self.panel = p
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2))
        }
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        if taskbar != nil { p.makeFirstResponder(wv) }   // the page's keys work at once
        taskbar?.opened(p)
    }

    private func hostOwnFrame(_ own: OwnFrame, _ wv: WKWebView) -> NSView {
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        wv.frame = container.bounds
        container.addSubview(wv)
        let bar = DragOverlayView(frame: NSRect(x: own.bar.minX, y: size.height - own.bar.maxY, width: own.bar.width, height: own.bar.height))
        func inBar(_ r: NSRect) -> NSRect { NSRect(x: r.minX - own.bar.minX, y: own.bar.maxY - r.maxY, width: r.width, height: r.height) }
        bar.closeRect = inBar(own.close)
        bar.collapseRect = inBar(own.minimize)
        bar.zoomRect = inBar(own.idle)
        bar.onClose = { [weak self] in self?.close() }
        bar.onCollapse = { [weak self] in self?.taskbar?.minimize() }
        container.addSubview(bar)
        return container
    }

    private func close() {
        defer { NotificationCenter.default.post(name: Self.didClose, object: appURL) }
        taskbar?.closed()
        // Tear down the WebView explicitly: removing the script-message handler breaks the
        // userContentController → self retain cycle (WebKit can otherwise keep the handler,
        // config and web content process alive long after the window is gone).
        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.uiDelegate = nil
            wv.configuration.userContentController.removeAllScriptMessageHandlers()
            wv.removeFromSuperview()
        }
        webView = nil
        panel?.orderOut(nil); panel = nil
        WebAppController.openWindows.removeValue(forKey: appURL)
    }

    // MARK: - File dialogs / popups / downloads (Notepad & Paint open/save support)

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.canChooseDirectories = parameters.allowsDirectories
        NSApp.activate(ignoringOtherApps: true)
        p.begin { resp in completionHandler(resp == .OK ? p.urls : nil) }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // window.open / target=_blank → load in the same window instead of nothing.
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // The shadow follows the page's own outline, which is there only now.
        if ownFrame != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.panel?.invalidateShadow() } }
        // A local page opened with a query (e.g. Hover's "?retro" classic mode) can't get it via
        // loadFileURL — expose it as `window.__rmQuery` and let the page act on it.
        guard let q = localQuery else { return }
        let esc = q.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        webView.evaluateJavaScript("(function(){window.__rmQuery='\(esc)';window.dispatchEvent(new Event('rmquery'));})();")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        // Bridge-equipped (trusted 98.js) windows must STAY on the trusted PATH — the
        // bridge grant is path-scoped (/98.js/), so a same-host navigation to another
        // path must not inherit the native Save/Print bridge either.
        if bridgeActive,
           navigationAction.targetFrame?.isMainFrame == true,
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
           !Self.isTrusted98App(url.absoluteString) {
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        // Always ask the user where to save — never write to ~/Downloads silently, so a page
        // (e.g. inside the IE window) can't drop files without explicit consent.
        let sp = NSSavePanel()
        sp.nameFieldStringValue = suggestedFilename
        sp.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        sp.begin { resp in
            completionHandler(resp == .OK ? sp.url : nil)
        }
    }

    // MARK: - JS bridge (Save / Save As / Print / Page Setup)

    /// Injected at document start. Routes the hosted apps' save/print actions to native macOS.
    /// Best-effort auto-dismiss of YouTube's "Before you continue" EU consent wall so a watch
    /// page plays straight away (injected only into title-only YouTube video windows).
    /// For title-only YouTube video windows: dismiss the EU cookie-consent wall AND strip the watch
    /// page down to just the video player filling the window (no masthead, sidebar, comments or
    /// branding). Lets an embed-restricted clip stream cleanly, "without the YouTube stuff", with no
    /// bundled file needed.
    private static let youTubeConsentJS = """
    (function(){
      function clickConsent(){
        var els = document.querySelectorAll('button,[role="button"],a,span,div');
        for (var i=0;i<els.length;i++){
          if (els[i].children.length) continue;
          var t = (els[i].textContent || '').trim();
          if (/^(Alle ablehnen|Reject all|Alle akzeptieren|Accept all|Ich stimme zu|I agree)$/i.test(t)) {
            (els[i].closest('button,[role="button"],a,form') || els[i]).click();
            return true;
          }
        }
        return false;
      }
      function strip(){
        if (document.getElementById('rm-clean')) return true;
        if (!document.getElementById('movie_player')) return false;
        // Size only the player CONTAINER and let YouTube's own layout size the <video> inside it
        // (forcing the <video> element's size makes the picture go black while audio keeps playing).
        var s = document.createElement('style'); s.id = 'rm-clean';
        s.textContent =
          'ytd-masthead,#masthead-container,#secondary,#secondary-inner,#below,#comments,ytd-watch-metadata,tp-yt-app-drawer,#chat,ytd-merch-shelf-renderer,ytd-watch-next-secondary-results-renderer,#related,#chips-wrapper,ytd-popup-container,tp-yt-iron-overlay-backdrop,#masthead-ad{display:none!important}' +
          'html,body{margin:0!important;overflow:hidden!important;background:#000!important}' +
          'ytd-app,#content,#page-manager,ytd-watch-flexy,ytd-watch-flexy #columns,ytd-watch-flexy #primary,ytd-watch-flexy #primary-inner{margin:0!important;padding:0!important;background:#000!important;max-width:none!important;width:100vw!important}' +
          '#page-manager{margin-top:0!important}' +
          '#player,#player-container,#player-container-inner,#player-container-outer,#ytd-player,#movie_player{width:100vw!important;height:100vh!important;max-width:none!important;margin:0!important;left:0!important;top:0!important}' +
          '.html5-video-player{width:100%!important;height:100%!important}';
        (document.head || document.documentElement).appendChild(s);
        window.dispatchEvent(new Event('resize'));
        return true;
      }
      var n = 0;
      var iv = setInterval(function(){ clickConsent(); strip(); window.dispatchEvent(new Event('resize')); if (++n > 40) clearInterval(iv); }, 350);
    })();
    """

    /// Save paths covered: real <a download> clicks (jspaint), programmatic a.click(), and
    /// FileSaver.js / blob saveAs() which dispatch a click on a *detached* anchor (Notepad).
    private static let bridgeJS = """
    (function(){
      function post(m){ try{ window.webkit.messageHandlers.webapp.postMessage(m); }catch(e){} }
      function saveHref(href, name){
        if(!href) return;
        fetch(href).then(function(r){return r.blob();}).then(function(b){
          var fr = new FileReader();
          fr.onload = function(){ post({action:'save', name:(name||'document'), data:fr.result}); };
          fr.readAsDataURL(b);
        }).catch(function(){});
      }
      // Print + Page Setup → native print panel.
      window.print = function(){ post({action:'print'}); };
      // Real clicks on a download link (capture phase).
      document.addEventListener('click', function(e){
        var a = e.target && e.target.closest ? e.target.closest('a[download]') : null;
        if(!a || !a.href) return;
        e.preventDefault(); e.stopPropagation();
        saveHref(a.href, a.getAttribute('download'));
      }, true);
      // Programmatic anchor.click() on a download link.
      var origClick = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function(){
        if(this.download && this.href){ saveHref(this.href, this.download); return; }
        return origClick.apply(this, arguments);
      };
      // FileSaver.js path: dispatchEvent(new MouseEvent('click')) on a detached anchor.
      var origDispatch = EventTarget.prototype.dispatchEvent;
      EventTarget.prototype.dispatchEvent = function(ev){
        if(ev && ev.type === 'click' && this.tagName === 'A' && this.download && this.href){
          saveHref(this.href, this.download); return true;
        }
        return origDispatch.call(this, ev);
      };
    })();
    """

    /// Repoints the 98.js explorer's hardcoded Home button at RetroMac. A capture-phase
    /// listener runs before jQuery's bubble handler and cancels the original go_home().
    private static let homeOverrideJS = """
    (function(){
      var HOME = "https://www.myretromac.app";
      document.addEventListener('click', function(e){
        var h = e.target && e.target.closest ? e.target.closest('.home-button') : null;
        if(!h) return;
        e.stopImmediatePropagation(); e.preventDefault();
        if (typeof window.go_to === 'function') { window.go_to(HOME); }
        else { var a = document.getElementById('address'); if(a){ a.value = HOME; } window.location.href = window.location.href; }
      }, true);
    })();
    """

    /// Injected at document end — after FileSaver.js has installed its global — so Notepad's
    /// saveAs(blob, name) is captured directly even if the anchor path is missed.
    private static let saveAsJS = """
    (function(){
      function post(m){ try{ window.webkit.messageHandlers.webapp.postMessage(m); }catch(e){} }
      if (typeof window.saveAs === 'function') {
        window.saveAs = function(blob, name){
          var fr = new FileReader();
          fr.onload = function(){ post({action:'save', name:(name||'document'), data:fr.result}); };
          fr.readAsDataURL(blob);
        };
      }
    })();
    """

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        // The handler is reachable from every frame (forMainFrameOnly limits only the scripts),
        // and 98.js's Internet Explorer shows the sites it browses in an iframe.
        guard message.frameInfo.isMainFrame,
              Self.isTrusted98App(message.frameInfo.request.url?.absoluteString ?? ""),
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        switch action {
        case "print": runPrint()
        case "save":  saveFromBridge(name: body["name"] as? String ?? "document",
                                     dataURL: body["data"] as? String ?? "")
        default: break
        }
    }

    private func runPrint() {
        guard let wv = webView else { return }
        let info = NSPrintInfo.shared
        let op = wv.printOperation(with: info)
        op.showsPrintPanel = true          // the print panel also exposes paper/orientation (Page Setup)
        op.showsProgressPanel = true
        if let win = panel { op.runModal(for: win, delegate: nil, didRun: nil, contextInfo: nil) }
        else { op.run() }
    }

    /// Max accepted bridge-save payload (the base64 string length, pre-decode).
    private static let maxSavePayloadBytes = 25 * 1024 * 1024

    private func saveFromBridge(name: String, dataURL: String) {
        // data:[<mime>][;base64],<payload>
        guard let comma = dataURL.firstIndex(of: ",") else { return }
        let payload = String(dataURL[dataURL.index(after: comma)...])
        guard payload.utf8.count <= Self.maxSavePayloadBytes else {
            NSLog("[WebApp] Save rejected — payload exceeds %d bytes", Self.maxSavePayloadBytes)
            return
        }
        // Decode off the main thread (large images can be multi-MB), then present the panel.
        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = Data(base64Encoded: payload) else { return }
            DispatchQueue.main.async {
                let sp = NSSavePanel()
                sp.nameFieldStringValue = name
                sp.canCreateDirectories = true
                NSApp.activate(ignoringOtherApps: true)
                sp.begin { resp in
                    guard resp == .OK, let url = sp.url else { return }
                    try? data.write(to: url)
                }
            }
        }
    }
}

/// Native themed window frame. Flipped coordinates (origin top-left) keep the math simple.
final class WebAppChromeView: NSView {

    enum Style { case win98, winxp, win7, macClassic, system6, system7, nextstep, aqua, snowLeopard, futurama, amiga, be, plain }

    var onClose: (() -> Void)?
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onZoom: (() -> Void)?
    var onMinimize: (() -> Void)?
    /// Windows 98: minimise and maximise beside Close, for a window with a taskbar button.
    var drawsWindowControls = false
    /// A real window (Tiger's Finder): all three lights in colour and working, not a widget's close.
    var windowControls = false
    /// The Tiger Finder retitles its window as it moves from folder to folder.
    var title: String { didSet { needsDisplay = true } }
    /// The object's picture beside the title, where the look has one there (XP, Luna).
    var iconImage: NSImage? { didSet { needsDisplay = true } }
    /// Mac OS X · Luna's Finder: the pill that shows and hides the toolbar, and whether the window is zoomed.
    var onToolbar: (() -> Void)?
    var zoomed = false { didSet { needsDisplay = true } }
    private let style: Style
    private let showNav: Bool
    private var backHit: CGRect = .zero
    private var fwdHit: CGRect = .zero
    private weak var hosted: NSView?
    private var grip: ResizeGripView?

    /// Shared chrome model (nil for Futurama and the plain fallback). Every style registers its
    /// caption buttons with `tracker`, which handles hover, press and mouse-up-inside.
    private let chromeStyle: ChromeStyle?
    private var tracker = ChromeButtonTracker()

    init(frame: NSRect, title: String, showNav: Bool = false, iconImage: NSImage? = nil) {
        self.title = title
        self.iconImage = iconImage
        self.showNav = showNav
        switch RetroFrameTheme.key() {
        case "win98":  style = .win98;      chromeStyle = ChromeStyleFactory.win98()
        case "winxp":  style = .winxp;      chromeStyle = ChromeStyleFactory.xp()
        case "win7":   style = .win7;       chromeStyle = ChromeStyleFactory.win7()
        case "macos9": style = .macClassic; chromeStyle = ChromeStyleFactory.macClassic()
        case "macos6": style = .system6;    chromeStyle = ChromeStyleFactory.system6()
        case "system7": style = .system7;   chromeStyle = ChromeStyleFactory.system7()
        case "nextstep": style = .nextstep; chromeStyle = ChromeStyleFactory.nextstep()
        case "xpbeos": style = .be;         chromeStyle = nil
        case "macosx" where MacBeOS.isOn: style = .be; chromeStyle = nil
        case "macosx", "xpaqua": style = .aqua;       chromeStyle = ChromeStyleFactory.snowLeopard()   // the tracker's lights
        case "snowleopard": style = .snowLeopard; chromeStyle = ChromeStyleFactory.snowLeopard()
        case "futurama": style = .futurama; chromeStyle = nil
        case "amiga":  style = .amiga;      chromeStyle = nil
        default:       style = .plain;      chromeStyle = nil
        }
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Every era drew a window behind others differently (Lastenheft 81, P2-04): 10.6 a lighter
    /// caption and colourless lights, the classic Mac a bar without stripes or boxes, NeXT a grey
    /// bar, Windows its inactive caption. The chrome follows key changes for all of them.
    private var isActiveWindow: Bool { window?.isKeyWindow ?? true }

    private var keyTokens: [NSObjectProtocol] = []
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Block observers are removed by their tokens, not by `removeObserver(self)`: that
        // left two behind every time the view changed windows.
        keyTokens.forEach { NotificationCenter.default.removeObserver($0) }
        keyTokens = []
        guard let win = window else { return }
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                  NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {   // NeXT's main state
            keyTokens.append(NotificationCenter.default.addObserver(forName: n, object: win, queue: .main) { [weak self] note in
                if note.name == NSWindow.didResignKeyNotification { self?.tracker.cancelPress() }
                self?.needsDisplay = true
            })
        }
    }

    private var titleH: CGFloat {
        switch style { case .be: return BeLook.tabHeight; case .amiga: return AmigaChrome.barHeight; case .winxp, .win7: return 30; case .system6: return 20; case .system7: return System7Chrome.barHeight; case .aqua: return AquaChrome.barHeight; case .nextstep: return 22; case .futurama: return 26; case .snowLeopard: return SnowLeopardChrome.windowBarH; default: return 22 }
    }
    private var pad: CGFloat { 4 }
    /// 10.6's Finder (Lastenheft 39): the content right under the title bar, edge to edge, so the
    /// toolbar joins the bar instead of sitting below a white strip.
    var unified = false { didSet { needsLayout = true } }

    /// Frame for the hosted webview (below the title bar, inside the window border).
    func contentRect() -> NSRect {
        if style == .amiga {
            // Inside the 5 pt sides, under the bar, over the 24 pt bottom border with the sizer.
            let f = AmigaChrome.frameWidth, top = AmigaChrome.barHeight
            return NSRect(x: f, y: top, width: bounds.width - 2 * f, height: bounds.height - top - AmigaChrome.sizerBorderHeight)
        }
        if style == .be {   // the frame's line, light and shade, and a point of grey
            return NSRect(x: 3, y: titleH + 2, width: bounds.width - 6, height: bounds.height - titleH - 5)
        }
        if style == .aqua, MacLuna.isOn {   // three points of blue round it
            return NSRect(x: 3, y: titleH, width: bounds.width - 6, height: bounds.height - titleH - 3)
        }
        if unified && style == .snowLeopard {
            return NSRect(x: 1, y: SnowLeopardChrome.windowBarH, width: bounds.width - 2, height: bounds.height - SnowLeopardChrome.windowBarH - 1)
        }
        let topOffset = pad + titleH + 2
        return NSRect(x: pad, y: topOffset,
                      width: bounds.width - pad * 2,
                      height: bounds.height - topOffset - pad)
    }

    /// Host the webview and add a bottom-right resize grip on top of it.
    func embed(_ view: NSView) {
        hosted = view
        view.frame = contentRect()
        addSubview(view)
        let g = ResizeGripView(frame: .zero)
        grip = g
        addSubview(g)   // last → stays on top of the webview, so the corner is grabbable
        layoutContents()
    }

    private func layoutContents() {
        hosted?.frame = contentRect()
        let s: CGFloat = 16
        if style == .amiga {
            // The grip lies over the drawn sizer and draws nothing of its own.
            grip?.frame = AmigaChrome.sizerRect(in: NSRect(x: 0, y: AmigaChrome.barHeight, width: bounds.width,
                                                           height: bounds.height - AmigaChrome.barHeight)).insetBy(dx: -2, dy: -2)
            grip?.drawsHatch = false
            return
        }
        grip?.frame = NSRect(x: bounds.maxX - pad - s, y: bounds.maxY - pad - s, width: s, height: s)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutContents()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let b = bounds
        switch style {
        case .win98:      drawWin98(ctx, b)
        case .winxp:      drawXP(ctx, b)
        case .win7:       drawWin7(ctx, b)
        case .macClassic: drawMacClassic(ctx, b)
        case .system6:    drawSystem6(ctx, b)
        case .system7:    drawSystem7(b)
        case .nextstep:   drawNextstep(ctx, b)
        case .aqua:       drawAqua(b)
        case .snowLeopard: drawSnowLeopard(ctx, b)
        case .futurama:   drawFuturama(ctx, b)
        case .amiga:      drawAmiga(b)
        case .be:         drawBe(b)
        case .plain:      drawPlain(ctx, b)
        }
    }

    // ---- AmigaOS 4.1: the banded bar, blue on the key window and silver on the others, the
    //      five-point frame and the sizer, all from `AmigaChrome`, as the bars over other
    //      apps' windows draw them. A widget gets close and depth; a real window also
    //      iconify and zoom. ----
    private func drawAmiga(_ b: NSRect) {
        let active = isActiveWindow
        AmigaChrome.rgb(0xE9E8E8).setFill(); contentRect().fill()
        AmigaChrome.drawFrame(in: NSRect(x: 0, y: AmigaChrome.barHeight - 1, width: b.width, height: b.height - AmigaChrome.barHeight + 1),
                              active: active, sizer: true)
        let bar = NSRect(x: 0, y: 0, width: b.width, height: AmigaChrome.barHeight)
        AmigaChrome.drawTitleBar(in: bar, active: active)
        let kinds: Set<AmigaChrome.Gadget> = windowControls ? [.close, .iconify, .zoom, .depth] : [.close, .depth]
        let gadgets = AmigaChrome.titleGadgets(width: b.width, kinds: kinds)
        tracker.reset()
        for (g, r) in gadgets { tracker.add(AmigaChrome.kind(g), r.insetBy(dx: -2, dy: -2), interactive: true) }
        for (g, r) in gadgets {
            AmigaChrome.drawGadget(g, in: r, tone: active ? .active : .inactive, pressed: tracker.state(for: AmigaChrome.kind(g)) == .pressed)
        }
        let left = (gadgets.first { $0.0 == .close }?.1.maxX ?? 0) + 16
        let right = (gadgets.filter { $0.0 != .close }.map { $0.1.minX }.min() ?? b.width) - 6
        AmigaChrome.drawTitle(title, in: bar, left: left, right: right)
    }

    /// The depth gadget on one of RetroMac's own windows: the key window goes to the back of
    /// everything, any other comes to the front.
    private func depth() {
        guard let w = window else { return }
        if AmigaChrome.depthSendsBack(isFrontmost: w.isKeyWindow && NSApp.isActive) { w.orderBack(nil) }
        else { NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil) }
    }

    // ---- *What if* in BeOS' look: the tab and the host's other buttons over the frame; what lies
    //      between the two is no window (`BeLook`). A widget has its close button only. ----
    private var beHead: BeLook.Head {
        let host = BeLook.host ?? .xp
        let own: [ChromeButtonKind] = windowControls ? (host == .xp ? [.minimize, .zoom, .close] : [.close, .minimize, .zoom]) : [.close]
        return BeLook.head(width: bounds.width, title: title, icon: host == .xp && iconImage != nil, left: host == .mac ? own : [],
                           right: host == .xp ? own : onToolbar == nil ? [] : [.collapse])
    }
    private func drawBe(_ b: NSRect) {
        let host = BeLook.host ?? .xp, active = isActiveWindow, beHead = beHead
        tracker.reset()
        for k in beHead.buttons.keys { tracker.add(k, beHead.zone(k), interactive: true) }
        BeLook.drawFrame(NSRect(x: 0, y: titleH, width: b.width, height: b.height - titleH), flipped: true)
        BeLook.drawHead(beHead, title: title, icon: iconImage, active: active, flipped: true, filled: zoomed && host == .xp,
                        pressed: beHead.buttons.keys.first { tracker.state(for: $0) == .pressed },
                        hover: tracker.hovered != nil && tracker.hovered != .collapse, zoomed: zoomed, host: host)
    }
    /// The gap between the tab and the buttons belongs to whatever lies behind the window.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        if style == .be, p.y < titleH, !beHead.holds(p), !(zoomed && XPBeOS.isOn) { return nil }
        return super.hitTest(point)
    }
    /// XP's window menu under the picture on the tab.
    private func showSystemMenu() {
        guard let window else { return }
        let rows = XPBeOS.windowMenu(zoomed: zoomed) { [weak self] k in
            switch k { case .close: self?.onClose?(); case .minimize: self?.onMinimize?(); default: self?.onZoom?() }
        }
        PlatinumMenuController.shared.show(windowControls ? rows : Array(rows.suffix(1)),
                                           below: window.convertToScreen(convert(NSRect(x: 0, y: 0, width: 24, height: titleH), to: nil)), look: .be)
    }

    // ---- Mac OS X 10.0: the white pinstriped bar and the gems of `AquaChrome`, as the title
    //      bars over the real windows draw them. No pill: a widget does not roll up. ----
    private func drawAqua(_ b: NSRect) {
        let active = isActiveWindow, luna = MacLuna.isOn
        let outline = AquaChrome.outline(b, flipped: true)
        // 10.4's metal windows are metal to the edge; 10.0's frame is white under the bar.
        (AquaDark.current?.color(\.content) ?? (AquaChrome.brushed ? NSColor(srgbRed: 0.77, green: 0.77, blue: 0.77, alpha: 1) : NSColor.white)).setFill(); outline.fill()
        if luna { MacLuna.drawWindow(b, active: active); NSColor.white.setFill(); contentRect().fill() }
        let bar = NSRect(x: 0, y: 0, width: b.width, height: AquaChrome.barHeight)
        AquaChrome.titleBar(bar, active: active, flipped: true)
        let lights = AquaChrome.lightRects(in: bar, flipped: true)
        tracker.reset()
        tracker.add(.close, lights[0].insetBy(dx: -2, dy: -2), interactive: true)
        if windowControls {
            tracker.add(.minimize, lights[1].insetBy(dx: -2, dy: -2), interactive: true)
            tracker.add(.zoom, lights[2].insetBy(dx: -2, dy: -2), interactive: true)
        }
        // A widget neither minimises nor zooms: those two wear the grey of a button that is not
        // there for this window, as Aqua drew them, rather than promising something in colour.
        let kinds: [(SnowLeopardChrome.Light, ChromeButtonKind)] = [(.close, .close), (.minimize, .minimize), (.zoom, .zoom)]
        for ((k, b), r) in zip(kinds, lights) {
            let live = k == .close || windowControls
            AquaGem.draw(r, k, active: active && (live || luna), pressed: live && tracker.state(for: b) == .pressed, flipped: true, enabled: live, zoomed: zoomed)
        }
        // Over the group, gaps included, every live light shows its sign at once.
        if active && !luna && tracker.overLights {
            for ((k, _), r) in zip(kinds, lights) where k == .close || windowControls { SnowLeopardChrome.drawGlyph(k, in: r) }
        }
        if onToolbar != nil {
            let pill = AquaChrome.pillRect(in: bar, flipped: true)
            tracker.add(.collapse, pill.insetBy(dx: -3, dy: -4), interactive: true)
            AquaChrome.pill(pill, active: active, pressed: tracker.state(for: .collapse) == .pressed, flipped: true)
        }
        AquaChrome.title(title, bar: bar, active: active, flipped: true, minX: lights[2].maxX, maxX: b.width - lights[2].maxX,
                          icon: XPAqua.isOn || luna ? iconImage : nil)
        if luna { return }
        // The grey edge down the sides and along the bottom.
        (active ? AquaChrome.edge : AquaDark.current?.color(\.edgeInactive) ?? AquaChrome.edge).setStroke()
        outline.lineWidth = 2
        NSGraphicsContext.saveGraphicsState(); outline.addClip(); outline.stroke(); NSGraphicsContext.restoreGraphicsState()
    }

    // ---- Mac OS X 10.6 Snow Leopard. Every measurement lives in `SnowLeopardChrome`, which
    //      the TV window and the widget CSS mirror, so the four surfaces stay one design. ----
    private func drawSnowLeopard(_ ctx: CGContext, _ b: NSRect) {
        let cs = chromeStyle ?? ChromeStyleFactory.snowLeopard()
        let active = isActiveWindow
        let r = cs.cornerRadius

        // Body: rounded at the top, square at the bottom (the window sits on the screen edge).
        let body = NSBezierPath()
        body.move(to: NSPoint(x: b.minX, y: b.maxY))
        body.line(to: NSPoint(x: b.minX, y: b.minY + r))
        body.appendArc(withCenter: NSPoint(x: b.minX + r, y: b.minY + r), radius: r, startAngle: 180, endAngle: 270)
        body.line(to: NSPoint(x: b.maxX - r, y: b.minY))
        body.appendArc(withCenter: NSPoint(x: b.maxX - r, y: b.minY + r), radius: r, startAngle: 270, endAngle: 360)
        body.line(to: NSPoint(x: b.maxX, y: b.maxY))
        body.close()
        (AquaDark.current?.color(\.content) ?? .white).setFill(); body.fill()

        let barH = SnowLeopardChrome.windowBarH
        let bar = NSRect(x: 0, y: 0, width: b.width, height: barH)
        ctx.saveGState(); body.addClip()
        SnowLeopardChrome.drawTitleBar(bar, active: active, flipped: true)
        ctx.restoreGState()

        let d = SnowLeopardChrome.windowLightD
        let ly = SnowLeopardChrome.windowLightCentreY - d / 2
        let xs = SnowLeopardChrome.windowLightCentres.map { $0 - d / 2 }
        let closeR    = NSRect(x: xs[0], y: ly, width: d, height: d)
        let collapseR = NSRect(x: xs[1], y: ly, width: d, height: d)
        let zoomR     = NSRect(x: xs[2], y: ly, width: d, height: d)
        tracker.reset()
        tracker.add(.close, closeR.insetBy(dx: -2, dy: -2), interactive: true)
        if windowControls {
            tracker.add(.minimize, collapseR.insetBy(dx: -2, dy: -2), interactive: true)
            tracker.add(.zoom, zoomR.insetBy(dx: -2, dy: -2), interactive: true)
        } else if MavericksLook.isActive {
            tracker.add(.minimize, collapseR.insetBy(dx: -2, dy: -2), interactive: false)
            tracker.add(.zoom, zoomR.insetBy(dx: -2, dy: -2), interactive: false)
        }

        if !MavericksLook.drawLights([(.close, .close, closeR), (.minimize, .minimize, collapseR), (.zoom, .zoom, zoomR)], tracker: tracker, active: active) {
            // Minimise and zoom do nothing on a widget, so they stay grey and show no glyph — the
            // look 10.6 gave a button a window does not offer. A window that has them (the Finder) lights them.
            SnowLeopardChrome.drawLight(closeR, .close, active: active, flipped: true)
            SnowLeopardChrome.drawLight(collapseR, .minimize, active: active && windowControls, flipped: true)
            SnowLeopardChrome.drawLight(zoomR, .zoom, active: active && windowControls, flipped: true)
            if active && tracker.overLights {
                SnowLeopardChrome.drawGlyph(.close, in: closeR)
                if windowControls { SnowLeopardChrome.drawGlyph(.minimize, in: collapseR); SnowLeopardChrome.drawGlyph(.zoom, in: zoomR) }
            }
        }
        // 10.6's pill at the right of the title row, on a window that has a toolbar to hide (the Finder).
        if onToolbar != nil, !MavericksLook.isActive {
            let s = AquaChrome.pillSize
            let pill = NSRect(x: b.width - 8 - s.width, y: SnowLeopardChrome.windowLightCentreY - s.height / 2, width: s.width, height: s.height)
            tracker.add(.collapse, pill.insetBy(dx: -3, dy: -4), interactive: true)
            AquaChrome.pill(pill, active: active, pressed: tracker.state(for: .collapse) == .pressed, flipped: true)
        }

        let inset = zoomR.maxX + 8
        SnowLeopardChrome.drawTitle(title,
                                    in: NSRect(x: inset, y: (barH - 15) / 2,
                                               width: max(0, b.width - inset * 2), height: 15),
                                    active: active, flipped: true)

        (AquaDark.current?.color(active ? \.edge : \.edgeInactive) ?? (active ? NSColor(white: 0.42, alpha: 1) : SnowLeopardChrome.borderInactive)).setStroke()
        let outline = NSBezierPath()
        outline.appendRoundedRect(b.insetBy(dx: 0.5, dy: 0.5), xRadius: r, yRadius: r)
        outline.lineWidth = 1; outline.stroke()

    }

    // ---- Futurama: cream body, sage-green rounded title bar, macOS traffic lights LEFT,
    //      centered dark title (as in the FuturamaOS mockup) ----
    private func drawFuturama(_ ctx: CGContext, _ b: NSRect) {
        let cream = NSColor(srgbRed: 0.95, green: 0.93, blue: 0.86, alpha: 1)
        let sageTop = NSColor(srgbRed: 0.72, green: 0.82, blue: 0.74, alpha: 1)
        let sageBot = NSColor(srgbRed: 0.62, green: 0.74, blue: 0.67, alpha: 1)
        let edge = NSColor(srgbRed: 0.40, green: 0.52, blue: 0.46, alpha: 1)
        // Window body + a soft rounded outer frame.
        let frame = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        cream.setFill(); frame.fill()
        // Title bar (rounded top only).
        let bar = NSRect(x: 1, y: 1, width: b.width - 2, height: titleH)
        ctx.saveGState()
        let clip = NSBezierPath(); let r: CGFloat = 9
        clip.move(to: NSPoint(x: bar.minX, y: bar.maxY))
        clip.line(to: NSPoint(x: bar.minX, y: bar.minY + r))
        clip.appendArc(withCenter: NSPoint(x: bar.minX + r, y: bar.minY + r), radius: r, startAngle: 180, endAngle: 270)
        clip.line(to: NSPoint(x: bar.maxX - r, y: bar.minY))
        clip.appendArc(withCenter: NSPoint(x: bar.maxX - r, y: bar.minY + r), radius: r, startAngle: 270, endAngle: 360)
        clip.line(to: NSPoint(x: bar.maxX, y: bar.maxY))
        clip.close(); clip.addClip()
        NSGradient(colors: [sageTop, sageBot])!.draw(in: bar, angle: 90)
        ctx.restoreGState()
        edge.withAlphaComponent(0.6).setStroke()
        let sep = NSBezierPath(); sep.move(to: NSPoint(x: bar.minX, y: bar.maxY)); sep.line(to: NSPoint(x: bar.maxX, y: bar.maxY)); sep.lineWidth = 1; sep.stroke()
        frame.lineWidth = 1; edge.withAlphaComponent(0.5).setStroke(); frame.stroke()

        // Traffic lights on the LEFT (close red / min yellow / zoom green), dark outline.
        let d: CGFloat = 12, gap: CGFloat = 8, ly = bar.midY - d/2
        let lights: [(NSColor, CGFloat)] = [
            (NSColor(srgbRed: 0.94, green: 0.33, blue: 0.31, alpha: 1), bar.minX + 12),
            (NSColor(srgbRed: 0.96, green: 0.74, blue: 0.22, alpha: 1), bar.minX + 12 + d + gap),
            (NSColor(srgbRed: 0.36, green: 0.78, blue: 0.36, alpha: 1), bar.minX + 12 + 2*(d + gap))]
        for (col, lx) in lights {
            let dot = NSRect(x: lx, y: ly, width: d, height: d)
            col.setFill(); NSBezierPath(ovalIn: dot).fill()
            NSColor.black.withAlphaComponent(0.35).setStroke()
            let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.5, dy: 0.5)); ring.lineWidth = 1; ring.stroke()
        }
        let closeR = NSRect(x: bar.minX + 12, y: ly, width: d, height: d)
        tracker.reset()
        tracker.add(.close, closeR.insetBy(dx: -4, dy: -4), interactive: true)

        // Centered title.
        let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byTruncatingTail
        let font = NSFont(name: "Helvetica-Bold", size: 13) ?? .boldSystemFont(ofSize: 13)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: 0.12, alpha: 1), .paragraphStyle: p]
        let ts = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(in: NSRect(x: bar.minX + 90, y: bar.midY - ts.height/2, width: bar.width - 180, height: ts.height), withAttributes: attrs)
    }

    // ---- NeXTSTEP: chiseled grey window, black title bar, miniaturize LEFT + close RIGHT ----
    private func drawNextstep(_ ctx: CGContext, _ b: NSRect) {
        // Body (grey face) + the 2px chiseled window frame (white TL / dark BR).
        NeXTChrome.face.setFill(); ctx.fill(b)
        NeXTChrome.bevel(b, raised: true, width: 2, flipped: true, in: ctx)

        // Title bar across the top (flipped: y=0 is the top): black for the key window, dark grey
        // for the main one, light grey behind.
        let bar = NSRect(x: 2, y: 2, width: b.width - 4, height: titleH)
        let state: NeXTChrome.WindowState = isActiveWindow ? .key : window?.isMainWindow == true ? .main : .inactive
        NeXTChrome.titleBar(bar, title: title, state: state, in: ctx)

        // Close top-RIGHT. No miniaturize button: a widget does not miniaturize, and a NeXT
        // window that could not left the button out, as panels did.
        let s: CGFloat = 16
        let by = bar.midY - s/2
        let closeR = NSRect(x: bar.maxX - 3 - s, y: by, width: s, height: s)
        tracker.reset()
        tracker.add(.close, closeR.insetBy(dx: -3, dy: -3), interactive: true)
        NeXTChrome.button(closeR, kind: .close, pressed: tracker.state(for: .close) == .pressed, flipped: true, in: ctx)
    }

    // ---- Mac System 6 (authentic 1-bit B/W) — shared with the TV window via System6Chrome ----
    private func drawSystem6(_ ctx: CGContext, _ b: NSRect) {
        let cs = chromeStyle ?? ChromeStyleFactory.system6()
        NSColor.white.setFill(); ctx.fill(b)                        // white body
        let bar = NSRect(x: 0, y: 0, width: b.width, height: titleH)   // flipped: title bar at top
        let active = isActiveWindow
        System6Chrome.titleBar(bar, active: active)                 // racing stripes, none behind
        // 1px black line along the bar's last row, as the title-bar overlay draws it, + the window frame
        System6Chrome.black.setFill(); ctx.fill(NSRect(x: 0, y: bar.maxY - 1, width: b.width, height: 1))
        System6Chrome.windowFrame(b)
        // close box alone on the LEFT; no zoom/collapse in System 6
        let boxS = System6Chrome.boxSize
        let boxY = ((titleH - boxS) / 2).rounded()
        let closeR = NSRect(x: cs.buttonInset, y: boxY, width: boxS, height: boxS)
        let zoomR  = NSRect(x: b.width - cs.buttonInset - boxS, y: boxY, width: boxS, height: boxS)
        tracker.reset()
        if active {   // a window behind shows no boxes; a click only brings it forward
            tracker.add(.close, closeR.insetBy(dx: -3, dy: -3), interactive: true)
            tracker.add(.zoom, zoomR.insetBy(dx: -3, dy: -3), interactive: true)
            System6Chrome.closeBox(closeR, state: tracker.state(for: .close))
            System6Chrome.resizeBox(zoomR, state: tracker.state(for: .zoom), flipped: true)
        }
        System6Chrome.titlePlaque(title, bar: bar, font: cs.titleFont, active: active)
    }

    // ---- System 7.1 at 256 colours — shared with the TV window and the title bars via System7Chrome ----
    private func drawSystem7(_ b: NSRect) {
        NSColor.white.setFill(); b.fill()
        System7Chrome.frame(b)
        let bar = NSRect(x: 0, y: 0, width: b.width, height: titleH)   // flipped: the bar at the top
        let active = isActiveWindow
        System7Chrome.titleBar(bar, active: active, flipped: true)
        let closeR = System7Chrome.closeRect(in: bar, flipped: true)
        let zoomR = System7Chrome.zoomRect(in: bar, flipped: true)
        tracker.reset()
        if active {   // a window behind shows no boxes
            tracker.add(.close, closeR.insetBy(dx: -3, dy: -3), interactive: true)
            tracker.add(.zoom, zoomR.insetBy(dx: -3, dy: -3), interactive: true)
            System7Chrome.closeBox(closeR, pressed: tracker.state(for: .close) == .pressed, flipped: true)
            System7Chrome.zoomBox(zoomR, pressed: tracker.state(for: .zoom) == .pressed, flipped: true)
        }
        System7Chrome.title(title, bar: bar, active: active, flipped: true, minX: closeR.maxX, maxX: zoomR.minX,
                            font: (chromeStyle ?? ChromeStyleFactory.system7()).titleFont)
    }

    // ---- Classic Mac (System 6 / Platinum) — shared look with the TV window via ClassicMacChrome ----
    private func drawMacClassic(_ ctx: CGContext, _ b: NSRect) {
        NSColor.white.setFill(); ctx.fill(b)                       // window body
        NSColor.black.setStroke(); NSBezierPath(rect: b.insetBy(dx: 0.5, dy: 0.5)).stroke()  // 1px frame
        // The bar as the Applications widget draws it (`PlatinumBar`, from os9.ca's CSS), so
        // every Platinum window in RetroMac wears the same one.
        let bar = NSRect(x: 0, y: 0, width: b.width, height: titleH)   // flipped: title bar at top
        let active = isActiveWindow
        PlatinumBar.drawBar(bar, active: active, stripes: active)
        let boxes = PlatinumBar.boxRects(width: b.width)
        tracker.reset()
        // Only the close box: Platinum left out the zoom and collapse boxes of a window that
        // could not do either, and a widget does neither. Behind, the box goes too.
        if active {
            tracker.add(.close, boxes.close.insetBy(dx: -4, dy: -4), interactive: true)
            PlatinumBar.drawBox(boxes.close, active: true, state: tracker.state(for: .close))
        }
        let proxy = iconImage.map { img -> NSImage in let c = img.copy() as! NSImage; c.size = NSSize(width: 16, height: 16); return c }
        PlatinumBar.drawTitle(title, icon: proxy, in: bar, active: active, minX: boxes.close.maxX + 8, maxX: b.width - boxes.close.maxX - 8)
    }

    // ---- Windows 98 (SPEC: #C4C4C4 surface, 4-step bevel, #00007B→#1085D2 caption) ----
    private func drawWin98(_ ctx: CGContext, _ b: NSRect) {
        let cs = chromeStyle ?? ChromeStyleFactory.win98()
        let hi = cs.bevelHilight ?? .white
        let lo = cs.bevelDkShadow ?? .black
        let light = cs.bevelLight ?? NSColor(srgbRed: 0.859, green: 0.859, blue: 0.859, alpha: 1)  // #DBDBDB
        let shade = cs.bevelShadow ?? NSColor(srgbRed: 0.502, green: 0.502, blue: 0.502, alpha: 1) // #808080
        cs.windowFill.setFill()   // ButtonFace (#C4C4C4 default)
        ctx.fill(b)
        // raised window bevel (outer hilight/dkShadow, inner light/shadow)
        func line(_ r: NSRect, _ c: NSColor) { c.setFill(); ctx.fill(r) }
        line(NSRect(x: 0, y: 0, width: b.width, height: 1), hi)
        line(NSRect(x: 0, y: 0, width: 1, height: b.height), hi)
        line(NSRect(x: 0, y: b.height - 1, width: b.width, height: 1), lo)
        line(NSRect(x: b.width - 1, y: 0, width: 1, height: b.height), lo)
        line(NSRect(x: 1, y: 1, width: b.width - 2, height: 1), light)
        line(NSRect(x: 1, y: 1, width: 1, height: b.height - 2), light)
        line(NSRect(x: 1, y: b.height - 2, width: b.width - 2, height: 1), shade)
        line(NSRect(x: b.width - 2, y: 1, width: 1, height: b.height - 2), shade)

        // caption: active-title gradient (scheme, or built-in navy), left → right
        let cap = NSRect(x: pad, y: pad, width: b.width - pad * 2, height: titleH)
        let behind = drawsWindowControls && !isActiveWindow   // the taskbar shows it as behind, so does its title
        if behind { line(cap, shade) } else { cs.captionGradient?.draw(in: cap) }

        // Caption button: only Close, unless the window has a taskbar button to minimise into —
        // no dead grey placeholders (98.css likewise only styles real controls).
        let bw: CGFloat = 20, bh: CGFloat = 18
        let by = cap.minY + (titleH - bh) / 2
        let closeR = NSRect(x: cap.maxX - 2 - bw, y: by, width: bw, height: bh)
        tracker.reset()
        tracker.add(.close, closeR, interactive: true)
        let sClose = tracker.state(for: .close)
        drawW98Button(ctx, closeR, state: sClose)
        // close glyph (black ×) — nudged 1px down-right while pressed
        let o: CGFloat = (sClose == .pressed) ? 1 : 0
        NSColor.black.setStroke()
        let x = NSBezierPath()
        x.lineWidth = 1.6
        x.move(to: NSPoint(x: closeR.minX + 6 + o, y: closeR.minY + 5 + o))
        x.line(to: NSPoint(x: closeR.maxX - 6 + o, y: closeR.maxY - 5 + o))
        x.move(to: NSPoint(x: closeR.maxX - 6 + o, y: closeR.minY + 5 + o))
        x.line(to: NSPoint(x: closeR.minX + 6 + o, y: closeR.maxY - 5 + o))
        x.stroke()
        if drawsWindowControls {
            let maxR = closeR.offsetBy(dx: -bw - 2, dy: 0), minR = maxR.offsetBy(dx: -bw, dy: 0)
            for (kind, r) in [(ChromeButtonKind.minimize, minR), (.zoom, maxR)] {
                tracker.add(kind, r, interactive: true)
                let state = tracker.state(for: kind), o: CGFloat = state == .pressed ? 1 : 0
                drawW98Button(ctx, r, state: state)
                if kind == .minimize {
                    line(NSRect(x: r.minX + 5 + o, y: r.maxY - 6 + o, width: 7, height: 2), .black)
                } else {
                    let g = NSRect(x: r.minX + 4 + o, y: r.minY + 3 + o, width: 11, height: 11)
                    line(NSRect(x: g.minX, y: g.minY, width: g.width, height: 2), .black)
                    line(NSRect(x: g.minX, y: g.minY, width: 1, height: g.height), .black)
                    line(NSRect(x: g.maxX - 1, y: g.minY, width: 1, height: g.height), .black)
                    line(NSRect(x: g.minX, y: g.maxY - 1, width: g.width, height: 1), .black)
                }
            }
        }

        // program icon at the far left of the caption (Win95/98 title bars always show one)
        var titleX = cap.minX + 6
        if let ic = iconImage {
            let s: CGFloat = 16
            let ir = NSRect(x: cap.minX + 3, y: cap.minY + (titleH - s) / 2, width: s, height: s)
            ic.draw(in: ir, from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            titleX = ir.maxX + 5
        }
        backHit = .zero; fwdHit = .zero
        if showNav {
            let backR = NSRect(x: titleX, y: by, width: bw, height: bh)
            let fwdR  = NSRect(x: backR.maxX + 2, y: by, width: bw, height: bh)
            for r in [backR, fwdR] { drawW98Button(ctx, r) }
            NSColor.black.setFill()
            func tri(_ r: NSRect, left: Bool) {
                let t = NSBezierPath()
                if left {
                    t.move(to: NSPoint(x: r.minX + 13, y: r.minY + 4))
                    t.line(to: NSPoint(x: r.minX + 13, y: r.maxY - 4))
                    t.line(to: NSPoint(x: r.minX + 6,  y: r.midY))
                } else {
                    t.move(to: NSPoint(x: r.minX + 7, y: r.minY + 4))
                    t.line(to: NSPoint(x: r.minX + 7, y: r.maxY - 4))
                    t.line(to: NSPoint(x: r.minX + 14, y: r.midY))
                }
                t.close(); t.fill()
            }
            tri(backR, left: true); tri(fwdR, left: false)
            backHit = backR.insetBy(dx: -2, dy: -3); fwdHit = fwdR.insetBy(dx: -2, dy: -3)
            titleX = fwdR.maxX + 7
        }

        // title text — bold, scheme title colour (white default), left
        let font = NSFont(name: "Tahoma-Bold", size: 12) ?? NSFont.boldSystemFont(ofSize: 12)
        (title as NSString).draw(at: NSPoint(x: titleX, y: cap.minY + (titleH - 15) / 2),
                                 withAttributes: [.font: font, .foregroundColor: behind ? cs.windowFill : cs.titleColor])
    }

    private func drawW98Button(_ ctx: CGContext, _ r: NSRect, state: ChromeButtonState = .normal) {
        let cs = chromeStyle ?? ChromeStyleFactory.win98()
        let hi = cs.bevelHilight ?? .white
        let lo = cs.bevelDkShadow ?? .black
        let light = cs.bevelLight ?? NSColor(srgbRed: 0.859, green: 0.859, blue: 0.859, alpha: 1)
        let shade = cs.bevelShadow ?? NSColor(srgbRed: 0.502, green: 0.502, blue: 0.502, alpha: 1)
        var faceCol = cs.windowFill
        if state == .hovered { faceCol = faceCol.blended(withFraction: 0.08, of: .white) ?? faceCol }
        faceCol.setFill(); ctx.fill(r)
        func line(_ rr: NSRect, _ c: NSColor) { c.setFill(); ctx.fill(rr) }
        if state == .pressed {
            // Sunken bevel (inverted): dark top-left, light bottom-right.
            line(NSRect(x: r.minX, y: r.minY, width: r.width, height: 1), shade)
            line(NSRect(x: r.minX, y: r.minY, width: 1, height: r.height), shade)
            line(NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), hi)
            line(NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height), hi)
            line(NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: 1), lo)
            line(NSRect(x: r.minX + 1, y: r.minY + 1, width: 1, height: r.height - 2), lo)
        } else {
            // Raised bevel (outer hilight/dkShadow, inner light/shade).
            line(NSRect(x: r.minX, y: r.minY, width: r.width, height: 1), light)
            line(NSRect(x: r.minX, y: r.minY, width: 1, height: r.height), light)
            line(NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), lo)
            line(NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height), lo)
            line(NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: 1), hi)
            line(NSRect(x: r.minX + 1, y: r.minY + 1, width: 1, height: r.height - 2), hi)
            line(NSRect(x: r.minX + 1, y: r.maxY - 2, width: r.width - 2, height: 1), shade)
            line(NSRect(x: r.maxX - 2, y: r.minY + 1, width: 1, height: r.height - 2), shade)
        }
    }

    // ---- Windows XP (Luna) ----
    private func drawXP(_ ctx: CGContext, _ b: NSRect) {
        // Outer Luna frame — blue, rounded. Matches the title-bar's bottom gradient stop so the
        // border flows out of the title bar with no visible seam ("aus einem Guss").
        let luna = LunaPalette.current   // Olive Green or Silver
        (luna.map { .fromRGB($0.frame) } ?? NSColor(srgbRed: 0.10, green: 0.33, blue: 0.88, alpha: 1)).setFill()
        NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8).fill()

        // Title bar: authentic Luna blue, CLIPPED to the window's rounded shape so its top
        // corners round with the frame but its bottom edge stays FLAT — a seamless transition
        // into the content (like the Notepad widget), with no domed "stuck-on" bulge.
        let cap = NSRect(x: 0, y: 0, width: b.width, height: titleH)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8).addClip()
        let grad = NSGradient(colorsAndLocations:
            (NSColor(srgbRed: 0.27, green: 0.60, blue: 0.99, alpha: 1), 0.0),     // #459AFD bright top
            (NSColor(srgbRed: 0.11, green: 0.47, blue: 0.96, alpha: 1), 0.08),    // gloss
            (NSColor(srgbRed: 0.04, green: 0.38, blue: 0.93, alpha: 1), 0.42),
            (NSColor(srgbRed: 0.02, green: 0.31, blue: 0.86, alpha: 1), 0.50),    // dip
            (NSColor(srgbRed: 0.06, green: 0.27, blue: 0.83, alpha: 1), 0.55),
            (NSColor(srgbRed: 0.10, green: 0.33, blue: 0.88, alpha: 1), 1.0))     // flows into the frame blue
        if let luna { (isActiveWindow ? luna.caption : luna.captionInactive).draw(in: cap, flipped: true) } else {
            grad?.draw(in: cap, angle: -90)
            // Subtle 1px top highlight only — no heavy gloss dome.
            NSColor.white.withAlphaComponent(0.45).setFill()
            ctx.fill(NSRect(x: 8, y: 0, width: b.width - 16, height: 1))
            NSColor.white.withAlphaComponent(0.08).setFill()
            ctx.fill(NSRect(x: 1, y: 1, width: b.width - 2, height: titleH * 0.32))
        }
        NSGraphicsContext.restoreGraphicsState()

        // Caption buttons via ChromeStyle + tracker. Close is interactive (hover/press);
        // min/max are decorative on a fixed-size window → drawn muted, no hit region, so they
        // no longer read as clickable.
        let cs = chromeStyle ?? ChromeStyleFactory.xp()
        let bw = cs.buttonSize.width, bh = cs.buttonSize.height
        let by = (titleH - bh) / 2
        let closeR = NSRect(x: b.width - cs.buttonInset - bw, y: by, width: bw, height: bh)
        tracker.reset()
        tracker.add(.close, closeR, interactive: true)
        let sClose = tracker.state(for: .close)

        // Neutral srgb tints (same colorspace as the button colors → blend never fails).
        let W = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let K = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let Gy = NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        func gel(_ r: NSRect, top: NSColor, bottom: NSColor, state: ChromeButtonState) {
            var t = top, bot = bottom, gloss: CGFloat = 0.45, edge: CGFloat = 0.55
            switch state {
            case .hovered:  t = top.blended(withFraction: 0.20, of: W) ?? top
                            bot = bottom.blended(withFraction: 0.12, of: W) ?? bottom; gloss = 0.60
            case .pressed:  t = top.blended(withFraction: 0.30, of: K) ?? top
                            bot = bottom.blended(withFraction: 0.24, of: K) ?? bottom
                            gloss = 0.12; edge = 0.35
            case .disabled: t = top.blended(withFraction: 0.55, of: Gy) ?? top
                            bot = bottom.blended(withFraction: 0.55, of: Gy) ?? bottom
                            gloss = 0.22; edge = 0.35
            case .normal:   break
            }
            let p = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
            NSGradient(starting: t, ending: bot)?.draw(in: p, angle: -90)
            let hl = NSBezierPath(roundedRect: NSRect(x: r.minX + 1.5, y: r.minY + 1.5,
                                                      width: r.width - 3, height: r.height * 0.42),
                                  xRadius: 2, yRadius: 2)
            NSColor.white.withAlphaComponent(gloss).setFill(); hl.fill()
            // Subtle dark-blue outline (not white) — a white rim reads as a stuck-on border.
            NSColor(srgbRed: 0.03, green: 0.13, blue: 0.42, alpha: 0.55).setStroke(); p.stroke()
            _ = edge
        }
        let redTop  = NSColor(srgbRed: 0.96, green: 0.55, blue: 0.45, alpha: 1)
        let redBot  = NSColor(srgbRed: 0.72, green: 0.13, blue: 0.09, alpha: 1)
        // Smooth red gel Close button (matches the TV XP chrome; no min/max on a web-app window).
        if luna != nil {
            ChromeAssets.image(dir: LunaPalette.buttons, base: "close", state: sClose)?
                .draw(in: closeR, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            gel(closeR, top: redTop, bottom: redBot, state: sClose)
            NSColor.white.setStroke()
            let x = NSBezierPath(); x.lineWidth = 2
            x.move(to: NSPoint(x: closeR.minX + 6, y: closeR.minY + 5))
            x.line(to: NSPoint(x: closeR.maxX - 6, y: closeR.maxY - 5))
            x.move(to: NSPoint(x: closeR.maxX - 6, y: closeR.minY + 5))
            x.line(to: NSPoint(x: closeR.minX + 6, y: closeR.maxY - 5))
            x.stroke()
        }

        var titleX: CGFloat = 9
        backHit = .zero; fwdHit = .zero
        if showNav {
            let backR = NSRect(x: 6, y: by, width: bw, height: bh)
            let fwdR  = NSRect(x: backR.maxX + 2, y: by, width: bw, height: bh)
            for r in [backR, fwdR] {
                gel(r, top: NSColor(srgbRed: 0.61, green: 0.85, blue: 0.55, alpha: 1),
                       bottom: NSColor(srgbRed: 0.13, green: 0.55, blue: 0.18, alpha: 1), state: .normal)
            }
            NSColor.white.setFill()
            func tri(_ r: NSRect, left: Bool) {
                let t = NSBezierPath()
                if left {
                    t.move(to: NSPoint(x: r.minX + 14, y: r.minY + 4))
                    t.line(to: NSPoint(x: r.minX + 14, y: r.maxY - 4))
                    t.line(to: NSPoint(x: r.minX + 6,  y: r.midY))
                } else {
                    t.move(to: NSPoint(x: r.minX + 7, y: r.minY + 4))
                    t.line(to: NSPoint(x: r.minX + 7, y: r.maxY - 4))
                    t.line(to: NSPoint(x: r.minX + 15, y: r.midY))
                }
                t.close(); t.fill()
            }
            tri(backR, left: true); tri(fwdR, left: false)
            backHit = backR.insetBy(dx: -2, dy: -3); fwdHit = fwdR.insetBy(dx: -2, dy: -3)
            titleX = fwdR.maxX + 8
        }

        let font = NSFont(name: "Trebuchet MS Bold", size: 13) ?? NSFont.boldSystemFont(ofSize: 13)
        let shadow = NSShadow(); shadow.shadowColor = NSColor(white: 0, alpha: 0.5)
        shadow.shadowOffset = NSSize(width: 1, height: -1)
        (title as NSString).draw(at: NSPoint(x: titleX, y: (titleH - 16) / 2),
                                 withAttributes: luna?.titleAttributes(font, active: isActiveWindow)
                                     ?? [.font: font, .foregroundColor: NSColor.white, .shadow: shadow])
    }

    // ---- Windows 7 (Aero glass; 7.css recipe, MIT © Khang Nguyen Duy) ----
    private func drawWin7(_ ctx: CGContext, _ b: NSRect) {
        let cs = chromeStyle ?? ChromeStyleFactory.win7()
        let radius = cs.cornerRadius   // 6

        // REAL Aero glass: an NSVisualEffectView (behindWindow) sits behind this transparent
        // view and blurs the live desktop. We therefore paint only SEMI-TRANSPARENT tints so the
        // blur shows through — no opaque frame fill (see the win7 branch in WebAppController).
        let framePath = NSBezierPath(roundedRect: b, xRadius: radius, yRadius: radius)

        // Title-bar + thin frame border are glass, clipped to the rounded window.
        let cap = NSRect(x: 0, y: 0, width: b.width, height: titleH)
        NSGraphicsContext.saveGraphicsState()
        framePath.addClip()
        let look = AeroLook.current   // the chosen glass colour, or Basic
        if let look {
            look.frame(active: isActiveWindow).setFill()
            NSRect(x: 0, y: titleH, width: b.width, height: b.height - titleH).fill(using: .sourceOver)
            look.drawCaption(in: cap, active: isActiveWindow)
        } else {
            // faint blue frost over the whole glass frame, stronger on the title bar
            NSColor(srgbRed: 0.271, green: 0.502, blue: 0.769, alpha: 0.16).setFill()
            framePath.fill()
            NSColor(srgbRed: 0.271, green: 0.502, blue: 0.769, alpha: 0.28).setFill()
            ctx.fill(cap)
            cs.captionGradient?.draw(in: cap)   // left→right white/dark/white sheen
            // top highlight band: transparent → white → transparent
            NSGradient(colorsAndLocations:
                (NSColor.white.withAlphaComponent(0.0), 0.0),
                (NSColor.white.withAlphaComponent(0.55), 0.5),
                (NSColor.white.withAlphaComponent(0.0), 1.0))?
                .draw(in: NSRect(x: 0, y: titleH * 0.18, width: b.width, height: titleH * 0.24), angle: -90)
        }
        NSGraphicsContext.restoreGraphicsState()

        // Content body — OPAQUE #f0f0f0 (the webview covers it); a `pad` glass border stays
        // translucent around it so the frame reads as Aero glass.
        let body = NSRect(x: pad, y: titleH, width: b.width - pad * 2, height: b.height - titleH - pad)
        NSColor(srgbRed: 0.941, green: 0.941, blue: 0.941, alpha: 1).setFill()
        ctx.fill(body)

        // White inner glow (box-shadow inset 0 0 0 1px #fffa) + 1px dark frame edge.
        NSColor.white.withAlphaComponent(0.66).setStroke()
        let inner = NSBezierPath(roundedRect: b.insetBy(dx: 1, dy: 1),
                                 xRadius: radius - 1, yRadius: radius - 1)
        inner.lineWidth = 1; inner.stroke()
        (look?.edge ?? NSColor.black.withAlphaComponent(0.55)).setStroke()
        let edge = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        edge.lineWidth = 1; edge.stroke()

        // Caption cluster: [min][max][close]. Close is red + interactive; on a fixed web-app
        // window min/max are decorative (muted glass, no hit region) — same choice as XP.
        let bw = AeroLook.buttonSize(.minimize).width, bh = AeroLook.buttonSize(.close).height, cw = AeroLook.buttonSize(.close).width
        let by: CGFloat = look?.basic == true ? AeroLook.basicButtonTop : 0
        let closeR = NSRect(x: b.width - cs.buttonInset - cw, y: by, width: cw, height: bh)
        let maxR   = NSRect(x: closeR.minX - bw, y: by, width: bw, height: bh)
        let minR   = NSRect(x: maxR.minX - bw, y: by, width: bw, height: bh)
        tracker.reset()
        tracker.add(.close, closeR, interactive: true)
        let sClose = tracker.state(for: .close)

        if look?.basic == true {
            for (k, r) in [(ChromeButtonKind.minimize, minR), (.maximize, maxR), (.close, closeR)] {
                AeroLook.drawBasicButton(k, in: r.insetBy(dx: 1, dy: 0), state: k == .close ? sClose : .normal, active: isActiveWindow)
            }
        } else {
        let cluster = NSRect(x: minR.minX, y: by, width: closeR.maxX - minR.minX, height: bh)
        let clusterPath = NSBezierPath(roundedRect: cluster, xRadius: 4, yRadius: 4)
        NSGraphicsContext.saveGraphicsState()
        clusterPath.addClip()
        // min + max: translucent glass (`--w7-wct-bg`); close: red (`--w7-wct_close-bg`)
        win7GlassFill(NSRect(x: minR.minX, y: by, width: maxR.maxX - minR.minX, height: bh))
        win7CloseFill(closeR, state: sClose)
        NSGraphicsContext.restoreGraphicsState()
        // dividers + cluster border
        NSColor.black.withAlphaComponent(0.28).setFill()
        ctx.fill(NSRect(x: maxR.minX, y: by + 1, width: 1, height: bh - 2))
        ctx.fill(NSRect(x: closeR.minX, y: by + 1, width: 1, height: bh - 2))
        NSColor.black.withAlphaComponent(0.30).setStroke(); clusterPath.lineWidth = 1; clusterPath.stroke()
        }

        // Glyphs
        win7Glyph(.minimize, in: minR, color: NSColor.black.withAlphaComponent(0.72))
        win7Glyph(.maximize, in: maxR, color: NSColor.black.withAlphaComponent(0.72))
        win7Glyph(.close, in: closeR, color: .white)
        backHit = .zero; fwdHit = .zero

        // Title text: black with a white glow halo for legibility on glass.
        let glow = NSShadow(); glow.shadowColor = NSColor.white.withAlphaComponent(0.95)
        glow.shadowOffset = .zero; glow.shadowBlurRadius = 4
        look?.drawHaze(behind: NSRect(origin: NSPoint(x: 10, y: (titleH - 16) / 2), size: (title as NSString).size(withAttributes: [.font: cs.titleFont])))
        (title as NSString).draw(at: NSPoint(x: 10, y: (titleH - 16) / 2),
                                 withAttributes: look?.titleAttributes(cs.titleFont, active: isActiveWindow)
                                     ?? [.font: cs.titleFont, .foregroundColor: NSColor.black, .shadow: glow])
    }

    /// Aero caption glass (`--w7-wct-bg`): translucent white top, dark mid-band, white bottom.
    private func win7GlassFill(_ r: NSRect) {
        if RetroFrameTheme.isVista { AeroLook.vistaButton?.draw(in: r, angle: 90); return }
        let W = { (a: CGFloat) in NSColor(srgbRed: 1, green: 1, blue: 1, alpha: a) }
        let K = { (a: CGFloat) in NSColor(srgbRed: 0, green: 0, blue: 0, alpha: a) }
        NSGradient(colorsAndLocations:
            (W(0.50), 0.0), (W(0.30), 0.45),
            (K(0.10), 0.50), (K(0.10), 0.75), (W(0.50), 1.0))?
            .draw(in: r, angle: -90)
    }

    /// Aero red Close button (`--w7-wct_close-bg`), brighter with an inner glow on hover.
    private func win7CloseFill(_ r: NSRect, state: ChromeButtonState) {
        func c(_ hex: (CGFloat, CGFloat, CGFloat), _ a: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: hex.0, green: hex.1, blue: hex.2, alpha: a)
        }
        var top = c((0.878, 0.631, 0.592))    // #E0A197
        var mid = c((0.812, 0.475, 0.416))    // #CF796A
        var bot = c((0.835, 0.310, 0.212))    // #D54F36
        switch state {
        case .hovered: top = c((0.98, 0.72, 0.66)); mid = c((0.90, 0.42, 0.34)); bot = c((0.92, 0.28, 0.16))
        case .pressed: top = c((0.72, 0.34, 0.28)); mid = c((0.64, 0.20, 0.14)); bot = c((0.58, 0.12, 0.08))
        default: break
        }
        NSGradient(colorsAndLocations: (top, 0.0), (mid, 0.25), (mid, 0.5), (bot, 0.5), (bot, 1.0))?
            .draw(in: r, angle: -90)
        if state == .hovered {   // cyan-tinged inner glow along the bottom, like Aero
            NSColor.white.withAlphaComponent(0.22).setFill()
            NSBezierPath(rect: NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.4)).fill()
        }
    }

    /// Native Aero caption glyphs (minimize `_`, maximize `▢`, close `✕`).
    private func win7Glyph(_ kind: ChromeButtonKind, in r: NSRect, color: NSColor) {
        color.setStroke(); color.setFill()
        switch kind {
        case .minimize:
            NSBezierPath(rect: NSRect(x: r.midX - 4, y: r.midY + 3, width: 8, height: 2)).fill()
        case .maximize:
            let sq = NSRect(x: r.midX - 5, y: r.midY - 4, width: 10, height: 8)
            let p = NSBezierPath(rect: sq); p.lineWidth = 1; p.stroke()
            NSBezierPath(rect: NSRect(x: sq.minX, y: sq.minY, width: sq.width, height: 2)).fill()  // title cap
        case .close:
            let x = NSBezierPath(); x.lineWidth = 2
            x.move(to: NSPoint(x: r.midX - 4, y: r.midY - 4)); x.line(to: NSPoint(x: r.midX + 4, y: r.midY + 4))
            x.move(to: NSPoint(x: r.midX + 4, y: r.midY - 4)); x.line(to: NSPoint(x: r.midX - 4, y: r.midY + 4))
            x.stroke()
        default: break
        }
    }

    // ---- Plain fallback ----
    private func drawPlain(_ ctx: CGContext, _ b: NSRect) {
        NSColor(srgbRed: 0.85, green: 0.83, blue: 0.75, alpha: 1).setFill(); ctx.fill(b)
        let cap = NSRect(x: pad, y: pad, width: b.width - pad * 2, height: titleH)
        NSColor(srgbRed: 0.98, green: 0.85, blue: 0.36, alpha: 1).setFill(); ctx.fill(cap)
        NSColor.black.setStroke(); NSBezierPath(rect: cap).stroke()
        let closeR = NSRect(x: cap.minX + 5, y: cap.minY + 4, width: 14, height: 14)
        NSColor(srgbRed: 0.92, green: 0.73, blue: 0.16, alpha: 1).setFill(); ctx.fill(closeR)
        NSColor.black.setStroke(); NSBezierPath(rect: closeR).stroke()
        tracker.reset()
        tracker.add(.close, closeR.insetBy(dx: -3, dy: -3), interactive: true)
        (title as NSString).draw(at: NSPoint(x: closeR.maxX + 6, y: cap.minY + 3),
                                 withAttributes: [.font: NSFont.boldSystemFont(ofSize: 12),
                                                  .foregroundColor: NSColor.black])
    }

    // ---- Interaction: caption buttons (tracked, fire on mouse-up-inside) or window drag ----
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        if tracker.mouseMoved(to: convert(event.locationInWindow, from: nil)) { needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        if tracker.mouseExited() { needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // A tracked caption button: press it (visual only); it fires on mouse-up-inside.
        if tracker.hitTest(p) != nil {
            if tracker.mouseDown(at: p) { needsDisplay = true }
            return
        }
        if backHit.contains(p) { onBack?(); return }
        if fwdHit.contains(p) { onForward?(); return }
        if style == .be, beHead.icon.width > 0, beHead.icon.insetBy(dx: -4, dy: -4).contains(p) {
            if event.clickCount == 2 { onClose?() } else { showSystemMenu() }
            return
        }
        if MacBeOS.isOn, p.y <= titleH, event.clickCount == 2, windowControls { onMinimize?(); return }
        if style == .amiga || XPAqua.isOn, p.y <= titleH, event.clickCount == 2, windowControls { onZoom?(); return }
        if p.y <= pad + titleH + 2 { window?.dragWithMouse(from: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        if tracker.mouseDragged(to: convert(event.locationInWindow, from: nil)) { needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        let r = tracker.mouseUp(at: convert(event.locationInWindow, from: nil))
        if r.needsRedraw { needsDisplay = true }
        switch r.fire {
        case .close: onClose?()
        case .zoom:  onZoom?()
        case .minimize: onMinimize?()
        case .collapse: onToolbar?()
        case .depth: depth()
        default: break
        }
    }
}

/// Bottom-right corner grip that resizes the borderless window (Notepad/Paint/IE et al.).
final class ResizeGripView: NSView {
    /// Off where the frame draws its own sizer (AmigaOS).
    var drawsHatch = true { didSet { needsDisplay = true } }
    private var startMouse: NSPoint = .zero
    private var startFrame: NSRect = .zero

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard drawsHatch else { return }
        // three subtle diagonal hatch lines, like a classic resize gripper
        NSColor(white: 0, alpha: 0.28).setStroke()
        let p = NSBezierPath(); p.lineWidth = 1
        for o in [CGFloat(3), 7, 11] {
            p.move(to: NSPoint(x: bounds.maxX - o, y: bounds.maxY - 1))
            p.line(to: NSPoint(x: bounds.maxX - 1, y: bounds.maxY - o))
        }
        p.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        guard let win = window else { return }
        startMouse = NSEvent.mouseLocation
        startFrame = win.frame
    }

    override func mouseDragged(with event: NSEvent) {
        guard let win = window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - startMouse.x
        let dy = now.y - startMouse.y                 // screen y grows upward
        var newW = startFrame.width + dx
        var newH = startFrame.height - dy             // drag down (dy<0) → taller
        newW = max(win.minSize.width, newW)
        newH = max(win.minSize.height, newH)
        let top = startFrame.maxY                      // keep the title bar anchored
        win.setFrame(NSRect(x: startFrame.minX, y: top - newH, width: newW, height: newH),
                     display: true, animate: false)
    }
}
