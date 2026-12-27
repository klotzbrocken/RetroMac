import AppKit
import WebKit

/// Desktop Calculator widget — a themed standard calculator (BeOS / Mac OS 9 / Windows XP /
/// Windows 98 / Maiks Favourite / Mac OS X Aqua). Opened from a "Calculator" desktop icon
/// (type "calculator"). Mirrors ClockWidgetController (borderless WKWebView panel +
/// DragOverlayView chrome) but uses a key-accepting panel so the keypad takes keyboard input.
final class CalculatorController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {

    static let shared = CalculatorController()

    private var panel: KeyableWidgetPanel?
    private var webView: WKWebView?
    /// The key-window observers that blur the Mac OS 9 widget; removed with the panel.
    private var blurTokens: [NSObjectProtocol] = []
    private var dragOverlay: DragOverlayView?
    private var moveObserver: NSObjectProtocol?
    private let posKey = "calculatorWidgetOrigin"
    /// Its button on the Windows taskbar.
    let taskbar = PanelTask()

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged),
                                               name: .dockThemeChanged, object: nil)
    }

    @objc private func themeChanged() { destroy() }

    func toggle() { if panel?.isVisible == true { close() } else { show() } }

    /// Warm hide — keeps the WebView alive for instant reopen.
    func close() { saveOrigin(); panel?.orderOut(nil); taskbar.closed() }

    /// Cold teardown — removes the script-message handler and releases the WebView.
    func destroy() {
        saveOrigin()
        if let mo = moveObserver { NotificationCenter.default.removeObserver(mo); moveObserver = nil }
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
        taskbar.closed()
    }

    private func saveOrigin() {
        guard let panel = panel, panel.isVisible else { return }
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: posKey)
    }
    private func restorePosition() {
        guard let panel = panel else { return }
        if let s = UserDefaults.standard.string(forKey: posKey) {
            let origin = NSPointFromString(s)
            // Whole on one screen: a spot remembered on a bigger display can leave it all but off the edge.
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSRect(origin: origin, size: panel.frame.size)) }) {
                panel.setFrameOrigin(origin); return
            }
        }
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: vf.midX - panel.frame.width / 2, y: vf.midY - panel.frame.height / 2))
        }
    }

    func show() {
        guard let html = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Calculator/Calculator.html"),
              FileManager.default.fileExists(atPath: html.path) else { NSSound.beep(); return }
        if taskbar.minimized { taskbar.restore(); return }   // back out of its taskbar button with the sum it held

        if panel == nil {
            let initial = NSRect(x: 0, y: 0, width: 236, height: 240)
            let cfg = WKWebViewConfiguration()
            // Non-persistent: a bundled file: page with no state worth keeping. The default store
            // caches it across launches by URL, and since the path never changes an edited widget
            // kept rendering the previous build. (Notepad is deliberately NOT on this list — it
            // keeps the user's notes in localStorage.)
            cfg.websiteDataStore = .nonPersistent()
            cfg.userContentController.add(self, name: "calculator")
            let wv = WKWebView(frame: initial, configuration: cfg)
            wv.navigationDelegate = self
            wv.autoresizingMask = [.width, .height]
            wv.setValue(false, forKey: "drawsBackground")

            let overlay = DragOverlayView(frame: .zero)
            overlay.onClose = { [weak self] in self?.close() }
            overlay.onCollapse = { [weak self] in self?.taskbar.minimize() }   // Windows' minimise box
            overlay.onHover = { [weak self] h in
                self?.webView?.evaluateJavaScript("window.setHover && window.setHover(\(h))")
            }
            overlay.onButtonState = { [weak self] slot, state in
                self?.webView?.evaluateJavaScript("window.setBtnState && window.setBtnState('\(slot)','\(state)')")
            }

            let container = NSView(frame: initial)
            addWin7Glass(to: container)   // Aero glass behind the transparent webview (win7 only)
            container.addSubview(wv); container.addSubview(overlay)

            let p = KeyableWidgetPanel(contentRect: initial, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = .normal
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.contentView = container
            self.panel = p; self.webView = wv; self.dragOverlay = overlay
            blurTokens = installMacOS9BlurTracking(panel: p) { [weak self] in self?.webView }
            moveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification, object: p, queue: .main) { [weak self] _ in self?.saveOrigin() }
        }

        webView?.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        restorePosition()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        if let p = panel { taskbar.opened(p) }
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "calculator", (message.body as? String) == "close" { close() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript(RetroFrameTheme.widgetThemeJS(RetroFrameTheme.widgetKey()))
        webView.evaluateJavaScript(Win98Scheme.widgetOverrideJS())   // Win98 Plus! scheme recolour
        BeWidgetChrome.dress(webView)
        // Win95/98 title-bar program icon (this widget's matching desktop icon).
        let icoName = ThemeManager.shared.activeTheme?.config.desktopIcons?.first(where: { $0.type == "calculator" })?.icon
        if let dataURL = ThemeManager.shared.iconDataURL(icoName) {
            webView.evaluateJavaScript("window.setWinIcon && window.setWinIcon('\(dataURL)')")
        }
        webView.evaluateJavaScript("window.widgetSize ? window.widgetSize() : [236,240]") { [weak self] result, _ in
            guard let self = self, let panel = self.panel,
                  let a = (result as? [NSNumber])?.map({ CGFloat(truncating: $0) }), a.count == 2, a[0] > 20 else { return }
            panel.setContentSize(NSSize(width: a[0], height: a[1]))
            self.webView?.frame = NSRect(origin: .zero, size: NSSize(width: a[0], height: a[1]))
            self.captureRegions()
        }
    }

    private func captureRegions() {
        webView?.evaluateJavaScript("window.regions ? window.regions() : []") { [weak self] result, _ in
            guard let self = self, let wv = self.webView, let overlay = self.dragOverlay,
                  let a = (result as? [NSNumber])?.map({ CGFloat(truncating: $0) }), a.count >= 8 else { return }
            let tabY = a[1], tabH = a[3]
            let H = wv.bounds.height
            overlay.frame = CGRect(x: 0, y: H - (tabY + tabH), width: wv.bounds.width, height: tabH)
            overlay.closeRect = CGRect(x: a[4], y: tabH - ((a[5] - tabY) + a[7]), width: a[6], height: a[7])
            // Windows titles add a minimise box after the close box's rect.
            overlay.collapseRect = a.count >= 12 ? CGRect(x: a[8], y: tabH - ((a[9] - tabY) + a[11]), width: a[10], height: a[11]) : .zero
            overlay.zoomRect = .zero
        }
    }
}
