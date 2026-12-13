import AVFoundation
import SwiftUI
import WebKit

/// A theme's boot inside Settings: the phases one after the other in the miniature, or the BIOS
/// setup alone. The same page, film and pictures the real start uses (`SplashController`), with
/// the draft's values, and no window of its own.
struct LookBootView: NSViewRepresentable {
    /// `p120Demo`: the power button's cold start of Windows 95's Pentium 120 (Lastenheft 63, H06).
    enum What { case phases(BootPhaseMode), setup, p120Demo }
    let theme: ThemeBundle
    let what: What
    let bios: BIOSPrefs
    let onSave: (BIOSPrefs) -> Void
    /// The setup key was pressed during the POST.
    let onSetup: () -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> NSView {
        // The power button's run is one player, carried into the larger preview and back (H06).
        if case .p120Demo = what { return P120Demo.shared.host(theme, bios, Win95PC(LookSession.shared[\.win95Hardware])) }
        let v = LookBootPlayer(frame: .zero)
        (v.onSave, v.onSetup, v.onEnd) = (onSave, onSetup, onEnd)
        DispatchQueue.main.async { v.start(theme, what, bios) }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
    static func dismantleNSView(_ v: NSView, coordinator: ()) { (v as? LookBootPlayer)?.stop() }
}

final class LookBootPlayer: NSView {
    var onSave: (BIOSPrefs) -> Void = { _ in }, onSetup: () -> Void = {}, onEnd: () -> Void = {}
    private var steps: [() -> Void] = []
    private var web: WKWebView?
    private var player: AVPlayer?
    private var handler: BootPageHandler?
    private var loop: NSObjectProtocol?
    /// Goes up with every step, so a late message or timer of the last one does nothing.
    private var turn = 0

    override var isFlipped: Bool { true }

    private var themeID: String?
    private var demo = false
    /// The PC the power button's run shows: the draft's, not yet applied (H06).
    var pc = Win95PC.applied
    func start(_ theme: ThemeBundle, _ what: LookBootView.What, _ bios: BIOSPrefs) {
        themeID = theme.config.id
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        let cfg = theme.config
        switch what {
        case .setup:
            guard let firmware = cfg.boot?.firmware else { return onEnd() }
            steps = [{ [weak self] in self?.page(["firmware": firmware], bios, setup: true) }]
        case .phases(let mode):
            steps = Self.phases(cfg, mode).map { phase in { [weak self] in self?.play(phase, theme, bios) } }
        case .p120Demo:
            // The long POST whatever the draft says, the logo for 19 s, then the desktop at work.
            demo = true
            var long = bios; long.quickPOST = false
            if P120Demo.still { steps = [{ [weak self] in self?.play(.demo, theme, long) }]; break }
            steps = ([.firmware("award451"), .video(cfg.splashVideo ?? "boot.mp4"), .demo] as [Phase]).map { phase in
                { [weak self] in self?.play(phase, theme, long) }
            }
        }
        next()
    }

    enum Phase: Equatable { case chime, firmware(String), text(String), video(String), welcome, picture(String), demo }

    /// What `SplashController` would show, in its order.
    static func phases(_ cfg: DockThemeConfig, _ mode: BootPhaseMode) -> [Phase] {
        guard mode != .desktop else { return [] }
        var out: [Phase] = []
        if mode == .full, let f = cfg.boot?.firmware { out.append(f == "chime" ? .chime : .firmware(f)) }
        if let os = cfg.boot?.os { out.append(.text(os)) }
        if let v = cfg.splashVideo { out.append(.video(v)) }
        else if cfg.splashWelcome == true { out.append(.welcome) }
        else if let s = cfg.splashScreen { out.append(.picture(s)) }
        return out
    }

    /// The same in words: "BIOS → OS start → Desktop".
    static func title(_ cfg: DockThemeConfig, _ mode: BootPhaseMode) -> String {
        var parts: [String] = []
        for p in phases(cfg, mode) {
            let name: String
            switch p {
            case .chime: name = L("Startup chime")
            case .firmware(let f): name = f == "uboot" ? "U-Boot" : "BIOS"
            default: name = L("OS start")
            }
            if parts.last != name { parts.append(name) }
        }
        return parts.isEmpty ? L("Straight to the desktop") : (parts + [L("Desktop")]).joined(separator: " \u{2192} ")
    }

    private func next() {
        turn += 1
        clear()
        guard !steps.isEmpty else { return onEnd() }
        steps.removeFirst()()
    }

    func stop() { turn += 1; steps = []; clear(); SoundEngine.shared.stopPreview() }

    /// The film keeps its 4:3 when the player moves into the larger preview.
    override func layout() {
        super.layout()
        guard demo, let l = layer?.sublayers?.first(where: { $0 is AVPlayerLayer }) else { return }
        let w = min(bounds.width, bounds.height * 4 / 3)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        l.frame = NSRect(x: (bounds.width - w) / 2, y: (bounds.height - w * 3 / 4) / 2, width: w, height: w * 3 / 4)
        CATransaction.commit()
    }

    private func clear() {
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web?.stopLoading()
        web = nil; handler = nil
        player?.pause(); player = nil
        if let o = loop { NotificationCenter.default.removeObserver(o); loop = nil }
        subviews.forEach { $0.removeFromSuperview() }
        layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
    }

    private func play(_ phase: Phase, _ theme: ThemeBundle, _ bios: BIOSPrefs) {
        switch phase {
        case .chime: SoundEngine.shared.playPreview(MacChime.buffer); next()   // over the picture that follows
        case .firmware(let f):
            if demo { P120Demo.shared.enter(L("Power-on self-test")); SoundEngine.shared.playEvent(P120.degauss) }
            page(["firmware": f], bios, setup: false)
        case .text(let os): page(["os": os], bios, setup: false)
        case .video(let file):
            guard let url = theme.rootResource(file) else { return next() }
            let p = AVPlayer(url: url), l = AVPlayerLayer(player: p)
            l.videoGravity = .resizeAspectFill
            l.frame = bounds
            if demo {
                // As on the real screen: 4:3 with black sides, the strip looping on, dark at the end (B02, M02).
                P120Demo.shared.enter(L("Starting Windows 95"))
                l.videoGravity = .resize
                needsLayout = true
                loop = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak p] _ in
                    p?.seek(to: CMTime(value: 4, timescale: 1), toleranceBefore: .zero, toleranceAfter: .zero); p?.play()
                }
                let now = turn
                DispatchQueue.main.asyncAfter(deadline: .now() + pc.osStart - 0.7) { [weak self, weak l] in
                    if let self, self.turn == now { self.player?.pause(); l?.isHidden = true }
                }
            }
            layer?.addSublayer(l)
            player = p
            p.play()
            hold(demo ? pc.osStart : SplashController.duration)
        case .welcome:
            let v = WelcomeSplashView(frame: bounds)
            v.setBoundsSize(NSScreen.main?.frame.size ?? NSSize(width: 1470, height: 956))
            addSubview(v)
            hold()
        case .demo: desktopDemo(theme)
        case .picture(let file):
            guard let img = theme.rootResource(file).flatMap({ NSImage(contentsOf: $0) }) else { return next() }
            let full = theme.config.splashFullscreen == true
            let v = NSImageView(frame: full ? bounds : bounds.insetBy(dx: bounds.width * 0.28, dy: bounds.height * 0.28))
            v.image = img; v.imageScaling = .scaleProportionallyUpOrDown; v.animates = true
            addSubview(v)
            hold()
        }
    }

    private func hold(_ seconds: TimeInterval = SplashController.duration) {
        let now = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            if let self, self.turn == now { self.next() }
        }
    }

    /// The desktop at work after the start (Lastenheft 63, section 1.1): My Computer finds its
    /// drives, C: and Programs show their contents after 300 ms, Notepad opens from the Start
    /// menu. The page plans it and asks for the disk's accesses; nothing real is opened.
    private func desktopDemo(_ theme: ThemeBundle) {
        guard let resources = Bundle.main.resourceURL else { return next() }
        let url = resources.appendingPathComponent("Widgets/P120/Demo.html"), now = turn
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let wallpaper = theme.rootResource(theme.config.wallpaper).map { $0.absoluteString } ?? ""
        // The desktop's waits as the chosen PC has them (the Pentium 120's in Demo.html when absent).
        let read = (pc.cpu.factor + pc.disk.factor) / 2
        let setup: [String: Any] = ["still": P120Demo.still, "wallpaper": wallpaper,
                                    "folder": 0.3 * read, "drives": 2.0 * read, "notepad": 0.5 * read * pc.ramFactor, "colors": pc.gpu.colors]
        if let json = try? JSONSerialization.data(withJSONObject: setup) {
            cfg.userContentController.addUserScript(WKUserScript(source: "window.DEMO = \(String(decoding: json, as: UTF8.self));",
                                                                 injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let h = BootPageHandler { [weak self] msg in
            guard let self, self.turn == now else { return }
            switch msg["type"] as? String {
            case "seek": P120Demo.shared.disk.access(seeks: msg["n"] as? Int ?? 1, over: msg["over"] as? Double ?? 0)
            case "phase": P120Demo.shared.enter(L(msg["text"] as? String ?? ""))
            case "done": self.next()
            default: break
            }
        }
        cfg.userContentController.add(h, name: "boot")
        let w = WKWebView(frame: bounds, configuration: cfg)
        w.autoresizingMask = [.width, .height]
        handler = h
        web = w
        addSubview(w)
        w.loadFileURL(url, allowingReadAccessTo: resources.absoluteURL)   // the theme's wallpaper and the Explorer's icons are in there too
    }

    private func page(_ query: [String: String], _ bios: BIOSPrefs, setup: Bool) {
        guard let resources = Bundle.main.resourceURL, let url = SplashController.bootPageURL(resources: resources, query: query) else { return next() }
        let cfg = WKWebViewConfiguration(), now = turn
        cfg.websiteDataStore = .nonPersistent()
        var data = BootHostData.current(p120: demo || (themeID == P120.themeID && AppSettings.shared.win95HardwareSim), pc: pc)
        if demo, var pc = data["pc"] as? [String: Any] { pc["warm"] = false; data["pc"] = pc }   // the preview's PC starts cold
        data["bios"] = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(bios))
        if let json = try? JSONSerialization.data(withJSONObject: data), let text = String(data: json, encoding: .utf8) {
            cfg.userContentController.addUserScript(WKUserScript(source: "window.BOOT = \(text);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        // The setup by itself ends where the machine would go on booting. Entered from the POST it
        // would be too small to read here: the page is asked for the large one.
        cfg.userContentController.addUserScript(WKUserScript(
            source: setup ? "{ const leave = leaveSetup; leaveSetup = save => { leave(save); send({ type: 'left' }); }; }"
                          : "if (window.enterSetup) enterSetup = () => send({ type: 'setup' });",
            injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        var ready = false
        let h = BootPageHandler { [weak self] msg in
            guard let self, self.turn == now else { return }
            switch msg["type"] as? String {
            case "ready" where !ready:
                ready = true
                if setup { self.web?.evaluateJavaScript("enterSetup()") }
                if let web = self.web { self.window?.makeFirstResponder(web) }
            case "save":
                if let raw = msg["bios"], let json = try? JSONSerialization.data(withJSONObject: raw),
                   let prefs = try? JSONDecoder().decode(BIOSPrefs.self, from: json) { self.onSave(prefs) }
            case "setup": self.stop(); self.onSetup()
            case "left", "skip": self.stop(); self.onEnd()
            case "done": self.next()
            default: break
            }
        }
        h.onTerminate = { [weak self] in if let self, self.turn == now { self.stop(); self.onEnd() } }
        cfg.userContentController.add(h, name: "boot")
        let w = BootWebView(frame: bounds, configuration: cfg)
        w.autoresizingMask = [.width, .height]
        w.setValue(false, forKey: "drawsBackground")
        w.navigationDelegate = h
        (web, handler) = (w, h)
        addSubview(w)
        w.loadFileURL(url, allowingReadAccessTo: resources.absoluteURL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if let self, self.turn == now, !ready { self.next() }   // WebKit stuck
        }
    }
}
