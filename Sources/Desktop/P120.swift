import AppKit
import AVFoundation
import WebKit

/// Lastenheft 63: Windows 95 on a Pentium 120 with 16 MB, a 1.08 GB IDE disk, an S3 Trio64 at
/// 256 colours and a 15″ Trinitron. Nothing of x86 runs: the profile only gives RetroMac's own
/// Windows 95 windows the waits and the disk of that machine (a folder read cold, then from its
/// cache), and leaves the Mac, its apps and its files as they are (H03).
final class P120 {
    static let shared = P120()
    static let themeID = "com.retromac.microsoft.windows95"
    /// The session or the disk light changed: the tray cell and the information window follow.
    static let changed = Notification.Name("P120Changed")

    /// The parts of the session, fixed at its start (H02).
    private(set) var pc = Win95PC.applied

    var active: Bool { Self.applies(to: ThemeManager.shared.activeTheme) }
    /// For a boot screen: the theme it is for, not yet the active one during a switch.
    static func applies(to theme: ThemeBundle?) -> Bool { AppSettings.shared.win95HardwareSim && theme?.config.id == themeID }

    /// M01: the Trinitron's switch-on, a relay's click and the degaussing coil's hum dying away
    /// within about a second and a half (no five-second loop), drawn here rather than recorded.
    static let degauss: AVAudioPCMBuffer = {
        let sr = SoundEngine.sampleRate, frames = AVAudioFrameCount(sr * 1.8)
        let buffer = AVAudioPCMBuffer(pcmFormat: SoundEngine.mono, frameCapacity: frames)!
        buffer.frameLength = frames
        let out = buffer.floatChannelData![0]
        var noise: UInt32 = 0x2545F491, lp = 0.0
        for i in 0..<Int(frames) {
            let t = Double(i) / sr
            noise ^= noise << 13; noise ^= noise >> 17; noise ^= noise << 5
            let n = Double(noise) / Double(UInt32.max) * 2 - 1
            lp += (n - lp) * 0.35
            let click = t < 0.012 ? lp * (1 - t / 0.012) * 0.9 : 0                 // the relay
            let h = t - 0.015
            var hum = 0.0
            if h > 0 {
                let env = min(1, h / 0.02) * exp(-h / 0.42)
                let base = sin(2 * .pi * 50 * h)                                   // mains through the coil
                hum = (0.55 * base + 0.35 * sin(2 * .pi * 100 * h) + 0.22 * sin(2 * .pi * 150 * h)
                       + 0.12 * sin(2 * .pi * 250 * h) + 0.05 * lp) * env
                hum = tanh(hum * 1.6) / 1.6                                        // the buzz of a coil at full current
            }
            out[i] = Float((click + hum) * 0.45)
        }
        return buffer
    }()

    /// A new session on every theme change, profile change and virtual restart (H04): work that
    /// was planned for an older one is dropped when it comes due.
    private(set) var session = 0
    let disk = VirtualIDE()
    private var cache = VirtualRAM()
    private var deviceListWarm = false
    private var wasActive = false

    private init() {
        NotificationCenter.default.addObserver(forName: .dockThemeChanged, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        #if DEBUG
        Self.runQASteps()
        #endif
    }

    #if DEBUG
    /// QA: RETROMAC_P120_QA="explorer:/path@8,notepad@12,close@14,info@16,menu@18,restart@20" runs those
    /// steps that many seconds after launch; RETROMAC_P120_LOG names a file for the waits.
    static func qa(_ line: String) {
        guard let path = ProcessInfo.processInfo.environment["RETROMAC_P120_LOG"],
              let data = String(format: "%.3f %@\n", ProcessInfo.processInfo.systemUptime, line).data(using: .utf8) else { return }
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { FileManager.default.createFile(atPath: path, contents: data) }
    }
    private static func closeAllForQA() { P120Windows.closeAll() }
    private static func runQASteps() {
        guard let steps = ProcessInfo.processInfo.environment["RETROMAC_P120_QA"] else { return }
        for step in steps.split(separator: ",") {
            let parts = step.split(separator: "@"), at = Double(parts.last ?? "") ?? 0
            let what = String(parts.first ?? "")
            DispatchQueue.main.asyncAfter(deadline: .now() + at) {
                qa("step " + what + " active=\(shared.active)")
                if what.hasPrefix("explorer:") { ExplorerController.show(URL(fileURLWithPath: String(what.dropFirst(9)))) }
                else if what == "mycomputer" { ExplorerController.show(nil) }
                else if what == "notepad" { NotepadController.shared.show() }
                else if what == "close" { NotepadController.shared.close() }
                else if what == "info" { P120Windows.shared.showInfo() }
                else if what == "menu" { DockController.shared.p120QAMenu() }
                else if what.hasPrefix("alttab"), let n = Int(what.dropFirst(6)) { CoolSwitch.shared.showForQA(count: n) }
                else if what.hasPrefix("flip"), let n = Int(what.dropFirst(4)) { CoolSwitch.shared.showForQA(count: n, style: .flip) }
                else if what == "flip3d" || what == "flip3dsticky" { CoolSwitch.shared.showForQA(count: 0, style: .flip3D, sticky: what == "flip3dsticky") }
                else if what == "pmapps" { ProgramManagerController.shared.qaApplications() }
                else if what == "tasklist" { Win31TaskList.shared.show() }
                else if what == "run" { Win30Run.show(entries: []) }
                else if what.hasPrefix("flyout") {   // flyout[:x:y]: hanging from that point (from the screen's top-left)
                    let xy = what.split(separator: ":").dropFirst().compactMap { Double($0) }
                    if xy.count == 2, let f = NSScreen.main?.frame {
                        LauncherController.shared.open(anchorRect: NSRect(x: f.minX + xy[0], y: f.maxY - xy[1], width: 1, height: 1))
                    } else { LauncherController.shared.open() }
                }
                else if what.hasPrefix("desktopmenu:") {   // desktopmenu:x:y, points from the screen's top-left
                    let xy = what.split(separator: ":").dropFirst().compactMap { Double($0) }
                    if xy.count == 2 { DesktopIconsController.shared.qaDesktopMenu(at: NSPoint(x: xy[0], y: xy[1]), hold: 8) }
                }
                else if what.hasPrefix("tilemenu:") { DockController.shared.tileQAMenu(String(what.dropFirst(9))) }
                else if what == "barmenu" || what == "clockmenu" { DockController.shared.taskbarQAMenu(clock: what == "clockmenu") }
                else if what == "restart" { P120Windows.shared.askRestart() }
                else if what == "confirm" { closeAllForQA(); P120Windows.shared.restart() }
                else if what == "demostop" { P120Demo.shared.stop() }
                else if what == "demo" { P120Windows.openSettings(); DispatchQueue.main.asyncAfter(deadline: .now() + 2) { P120Demo.shared.start() } }
                else if what == "pictures" { P120Pictures.testPictures.forEach { P120Pictures.shared.show($0) } }
                else if what.hasPrefix("front"), let i = Int(what.dropFirst(5)), i < P120Pictures.shared.open.count {
                    WebAppController.panel(url: P120Pictures.shared.open[i].url)?.makeKeyAndOrderFront(nil)
                }
                else if what == "cold", let theme = ThemeManager.shared.activeTheme {   // a theme switch's full boot
                    SplashController.shared.playForced(for: theme, firmware: true) {}
                }
            }
        }
    }
    #endif

    /// The theme or the setting changed: a new session, nothing carried over.
    func refresh() {
        let now = active
        if now || wasActive { restart() }
        if now && !wasActive { P120Pictures.copyTestPictures() }
        wasActive = now
        SoundEngine.shared.update()
    }

    /// A new, cold session: caches empty, disk light out, planned accesses dropped. The disk keeps
    /// spinning and the windows stay as they are (H04, B05 step 1).
    func restart() {
        session += 1
        pc = Win95PC.applied
        cache = VirtualRAM(budget: pc.cacheKiB)
        deviceListWarm = false
        disk.cancel()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    // MARK: - Waits (R01–R03)

    /// A wait the profile adds to one action: the content shows at `due` after the action was
    /// confirmed, or when its data is ready if that is later (R03: no second wait).
    struct Wait {
        let session: Int
        let start: TimeInterval
        let due: TimeInterval
        let key: String?
        var cold: Bool

        func remaining(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval { max(0, start + due - now) }
    }

    /// Half the processor, half the disk: what a cold read waits for.
    private var readFactor: Double { (pc.cpu.factor + pc.disk.factor) / 2 }

    /// A local folder in RetroMac's own Explorer: on the Pentium 120 300 ms cold with eight 12 ms
    /// seeks, 40 ms warm (R01, R02); the other parts scale it.
    func folder(_ path: String) -> Wait? {
        begin(key: "dir:" + path, cold: 0.3 * readFactor, warm: 0.04 * pc.cpu.factor, seeks: 8, over: 0.221 * pc.disk.factor)
    }

    /// My Computer: the first look at the drives takes 2.0 s, then it stays warm until a restart (R03).
    func myComputer() -> Wait? {
        guard active else { return nil }
        if deviceListWarm { return Wait(session: session, start: now, due: 0.04, key: nil, cold: false) }
        disk.access(seeks: 3, over: 0.6 * pc.disk.factor)
        return Wait(session: session, start: now, due: 2.0 * readFactor, key: nil, cold: true)
    }

    /// The empty Notepad: 500 ms to the caret the first time, 70 ms warm (R01).
    func notepad() -> Wait? {
        begin(key: "notepad", cold: 0.5 * readFactor * pc.ramFactor, warm: 0.05 * pc.cpu.factor, seeks: 6, over: 0.36 * pc.disk.factor)
    }   // ~40 ms more to the window on screen

    /// The action's content is on screen: it is in the cache from now on. An action given up
    /// before warms nothing (A24).
    func shown(_ wait: Wait) {
        #if DEBUG
        Self.qa("shown \(wait.key ?? "mycomputer") cold=\(wait.cold) after=\(Int((now - wait.start) * 1000)) ms")
        #endif
        guard wait.session == session else { return }
        if let key = wait.key { cache.insert(key, kib: key == "notepad" ? 1024 : 256) }
        else { deviceListWarm = true }
    }

    func isCurrent(_ wait: Wait) -> Bool { wait.session == session && active }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func begin(key: String, cold: TimeInterval, warm: TimeInterval, seeks: Int, over: TimeInterval) -> Wait? {
        guard active else { return nil }
        if cache.touch(key) { return Wait(session: session, start: now, due: warm, key: key, cold: false) }
        disk.access(seeks: seeks, over: over)
        return Wait(session: session, start: now, due: cold, key: key, cold: true)
    }
}

/// The 16 MB, as R05 weighs them: 8 MB for Windows itself, 8 MB for what was opened, the
/// longest unused going first. Virtual weights only; no file or document is ever dropped.
struct VirtualRAM {
    var budget = 8 * 1024   // KiB
    private(set) var entries: [(key: String, kib: Int)] = []   // oldest first

    /// Whether `key` is held; if it is, it is the most recently used now.
    mutating func touch(_ key: String) -> Bool {
        guard let i = entries.firstIndex(where: { $0.key == key }) else { return false }
        entries.append(entries.remove(at: i))
        return true
    }

    mutating func insert(_ key: String, kib: Int) {
        entries.removeAll { $0.key == key }
        entries.append((key, kib))
        while entries.map(\.kib).reduce(0, +) > budget, entries.count > 1 { entries.removeFirst() }
    }
}

/// The IDE disk of the profile: planned seeks, heard through the drive sound RetroMac already
/// has (when it is on) and seen on the disk light, each at least 45 ms, close ones run together
/// (R06, R07). One planner, one pending switch-off; nothing runs while the disk is idle.
final class VirtualIDE {
    /// Posted when the light changes: the session's disk tells the tray, the Settings preview's its case.
    let notify: Notification.Name
    init(notify: Notification.Name = P120.changed) { self.notify = notify }
    private(set) var lit = false
    private(set) var writing = false
    private var planned: [DispatchWorkItem] = []
    private var off: DispatchWorkItem?
    static let minimumLight: TimeInterval = 0.045

    /// `seeks` accesses spread over `over` seconds from now.
    func access(seeks: Int, over: TimeInterval, write: Bool = false) {
        let step = seeks > 1 ? over / Double(seeks - 1) : 0
        for i in 0..<max(1, seeks) {
            let item = DispatchWorkItem { [weak self] in self?.pulse(write: write) }
            planned.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i), execute: item)
        }
        if planned.count > 64 { planned.removeFirst(planned.count - 64) }   // long since run
    }

    func cancel() {
        planned.forEach { $0.cancel() }; planned = []
        off?.cancel(); off = nil
        set(false, writing: false)
    }

    private func pulse(write: Bool) {
        SoundEngine.shared.drive.seek(write: write)
        set(true, writing: write)
        off?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.set(false, writing: false) }
        off = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.minimumLight, execute: item)
    }

    private func set(_ on: Bool, writing w: Bool) {
        guard on != lit || w != writing else { return }
        lit = on; writing = w
        NotificationCenter.default.post(name: notify, object: nil)
    }
}

/// R03: a wait still running after 150 ms shows the hourglass in the window it is for (any of
/// RetroMac's windows when there is none yet, as for a Notepad not yet on screen), until `end()`.
/// The timer runs only for the wait; the pointer is set each frame because a web view under the
/// mouse puts its own back.
final class BusyPointer {
    private var timer: Timer?
    private var shown = false

    init(window: NSWindow?, wait: P120.Wait) {
        let from = wait.start + 0.15
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self, weak window] _ in
            guard let self, ProcessInfo.processInfo.systemUptime >= from else { return }
            let at = NSEvent.mouseLocation
            let inside = window.map { $0.isVisible && $0.frame.contains(at) }
                ?? NSApp.windows.contains { $0.isVisible && $0.frame.contains(at) }
            guard inside, !FloppySound.hourglass.isEmpty else { return }
            FloppySound.hourglass[Int(ProcessInfo.processInfo.systemUptime * 2) % FloppySound.hourglass.count].set()
            self.shown = true
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func end() {
        timer?.invalidate(); timer = nil
        if shown { NSCursor.arrow.set(); shown = false }
    }
    deinit { timer?.invalidate() }
}

/// The disk's menu in the tray and what it opens: the hardware information (H11–H13), the
/// question before a virtual restart (B04) and the card in Settings (H10).
final class P120Windows: NSObject, WKScriptMessageHandler {
    static let shared = P120Windows()
    private static let infoTask = PanelTask()
    private static var folder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Widgets/P120") }
    private static var info: String? { folder?.appendingPathComponent("Info.html").path }
    private static var question: String? { folder?.appendingPathComponent("Restart.html").path }
    private(set) var restarting = false

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(forName: P120.changed, object: nil, queue: .main) { _ in
            guard let info = Self.info, WebAppController.isOpen(url: info) else { return }
            if !P120.shared.active { Self.closeAll(); return }
            let disk = P120.shared.disk
            WebAppController.run(url: info, js: "window.disk(\(disk.lit), \(disk.writing))")
        }
    }

    /// The four rows, the default one bold (H10).
    var menu: [StartMenuPanel.MenuItem] {
        [.init(title: "Hardware information...", action: { [weak self] in self?.showInfo() }),
         .init(title: "Restart computer...", action: { [weak self] in self?.askRestart() }),
         .init(separator: true),
         .init(title: "Hardware settings...", action: { Self.openSettings() }, isBold: true)]
    }

    static func openSettings() {
        LookSession.shared.open(themeID: P120.themeID, page: .extras)   // the draft stays as it is
        AppDelegate.shared?.showSettings(tab: .look)
    }

    private static func icon(_ name: String) -> String? {
        guard let dir = ThemeManager.shared.activeTheme?.iconsDirectory else { return nil }
        return ExplorerListing.pngDataURL(NSImage(contentsOf: dir.appendingPathComponent(name)))
    }

    private static func script(_ values: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: values) else { return nil }
        return "window.P120 = \(String(decoding: data, as: UTF8.self));"
    }

    func showInfo() {
        guard P120.shared.active, let info = Self.info else { return }
        let floppy = FloppyDrive.shared.inserted.map { $0.label.isEmpty ? "Disk inserted" : $0.label } ?? "No disk inserted"
        let disk = P120.shared.disk, pc = P120.shared.pc
        let values: [String: Any] = [
            "computerIcon": Self.icon("computer.png") ?? "", "displayIcon": Self.icon("screensaver.png") ?? "",
            "diskIcon": ExplorerListing.pngDataURL(StripArt.image(StripArt.ideDisk(lit: false))) ?? "",
            "floppy": floppy, "lit": disk.lit, "writing": disk.writing,
            "cpu": pc.cpu.name, "memory": "\(pc.ramMB) MB (\((pc.ramMB * 1024).formatted()) KB)",
            "disk": "IDE, \((pc.disk.mb).formatted()) MB nominal, \((pc.disk.rpm).formatted()) rpm",
            "adapter": pc.gpu.name + ", " + pc.gpu.detail, "mode": pc.gpu.mode,
        ]
        WebAppController.open(name: "Hardware information", url: info, width: 440, height: 390, icon: "computer.png", titleOnly: true,
                              messageHandler: ("p120", self), startScript: Self.script(values), taskbar: Self.infoTask)
    }

    func askRestart() {
        guard P120.shared.active, !restarting, !P120Demo.shared.running, let question = Self.question else { return }
        WebAppController.open(name: "RetroMac - Windows 95", url: question, width: 340, height: 120, titleOnly: true,
                              messageHandler: ("p120", self), startScript: Self.script(["icon": Self.icon("computer.png") ?? ""]))
    }

    static func closeAll() {
        for page in [info, question].compactMap({ $0 }) where WebAppController.isOpen(url: page) { WebAppController.close(url: page) }
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.body as? String {
        case "close": if let info = Self.info { WebAppController.close(url: info) }
        case "cancel": if let q = Self.question { WebAppController.close(url: q) }
        case "restart":
            if let q = Self.question { WebAppController.close(url: q) }
            restart()
        default: break
        }
    }

    /// B05: the PC starts again, the Mac does not. Caches empty, light out, the disk keeps
    /// spinning; the POST and Windows' start play once over the desktop, whatever the start-up
    /// setting is, and the windows, their text and the clipboard stay as they were.
    func restart() {
        guard P120.shared.active, !restarting, let theme = ThemeManager.shared.activeTheme else { return }
        restarting = true
        P120.shared.restart()
        let direct = NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if direct { restarting = false; return }
        SplashController.shared.playForced(for: theme, firmware: true) { [weak self] in self?.restarting = false }
    }
}
