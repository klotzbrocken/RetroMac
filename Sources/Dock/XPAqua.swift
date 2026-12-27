import AppKit
import CoreWLAN

/// "Windows XP · Aqua", the concept theme (docs/reference/windows-xp-aqua/Lastenheft.md): XP decides how
/// things start, switch and report, 10.0 how they look. The taskbar's measures, its parts as drawn
/// in Aqua.html, the tray's signs and the names the theme's icons go by.
enum XPAqua {
    static let themeID = "com.retromac.microsoft.windowsxp-aqua"
    static var isOn: Bool { RetroFrameTheme.isXPAqua }

    // MARK: Measures, in points at factor 1

    static let bar: CGFloat = 36, apple: CGFloat = 23
    static var start: CGFloat { XPBeOS.isOn ? 92 : 53 }   // Be's field has the word beside the mark
    /// The item view draws its picture 2 in: 28 for the visible 24.
    static let quickCell: CGFloat = 30, quickItem: CGFloat = 28
    /// 28 take the click, 26 are drawn (Be: 30, all of them).
    static var button: CGFloat { XPBeOS.isOn ? 30 : 28 }
    static var minButton: CGFloat { XPBeOS.isOn ? 40 : 88 }
    static let maxButton: CGFloat = 160, gap: CGFloat = 2
    static let more: CGFloat = 24, groupGap: CGFloat = 13
    static let glyph: CGFloat = 16, trayGap: CGFloat = 13

    static var ink: NSColor { XPBeOS.isOn ? BeLook.ink : inkBlue }
    static var edge: NSColor { XPBeOS.isOn ? BeLook.line : edgeGray }
    private static let inkBlue = NSColor.fromHex("#142339"), edgeGray = NSColor.fromHex("#939CA7")
    static func font(_ size: CGFloat = 13, bold: Bool = false) -> NSFont {
        if XPBeOS.isOn { return BeLook.font(size, bold: bold) }
        return NSFont(name: bold ? "LucidaGrande-Bold" : "LucidaGrande", size: size) ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    // MARK: Who gets the room (A02)

    struct Strip: Equatable {
        /// Starters on the bar; the rest stand behind a double arrow of their own.
        var quick: Int
        /// Whole window buttons; the rest stand in the » list.
        var visible: Int
        var width: CGFloat
        var overflow: Bool
    }

    /// `room` points between the Start field and the tray. Quick Launch gives way first, from the
    /// right, down to three; then windows under 88 points each go into the » list, whose 24 are
    /// taken off first; a bar too narrow for one window loses the last three starters as well.
    static func strip(room: CGFloat, quick: Int, windows: Int) -> Strip {
        func quickWidth(_ n: Int) -> CGFloat {
            let w = CGFloat(n) * quickCell + (n < quick ? more : 0)
            return w > 0 ? w + groupGap : 0
        }
        func fits(_ n: Int, _ free: CGFloat) -> Bool { CGFloat(n) * (minButton + gap) - gap <= free }
        var shown = quick
        while shown > min(3, quick), !fits(windows, room - quickWidth(shown)) { shown -= 1 }
        while shown > 0, room - quickWidth(shown) < (windows == 0 ? 0 : windows == 1 ? minButton : minButton + gap + more) { shown -= 1 }
        let free = max(0, room - quickWidth(shown))
        guard windows > 0 else { return Strip(quick: shown, visible: 0, width: 0, overflow: false) }
        if fits(windows, free) {
            let n = CGFloat(windows)
            return Strip(quick: shown, visible: windows, width: min(maxButton, (free - gap * (n - 1)) / n), overflow: false)
        }
        let left = free - more - gap
        let n = max(0, min(windows - 1, Int((left + gap) / (minButton + gap))))
        return Strip(quick: shown, visible: n, width: n > 0 ? min(maxButton, (left - gap * CGFloat(n - 1)) / CGFloat(n)) : 0, overflow: true)
    }

    // MARK: Drawing

    /// White porcelain to #E2E7EF with 10.0's fine lines, three points apart.
    static func porcelain(in r: NSRect, flipped: Bool = false, stripes: Bool = true) {
        if XPBeOS.isOn { BeLook.drawFrame(r, flipped: flipped); return }
        NSGradient(starting: .white, ending: .fromHex("#E2E7EF"))?.draw(in: r, angle: flipped ? 90 : -90)
        guard stripes else { return }
        var i: CGFloat = 0
        while i < r.height {
            let y = flipped ? r.minY + i : r.maxY - i - 1
            NSColor.white.withAlphaComponent(0.27).setFill()
            NSRect(x: r.minX, y: y, width: r.width, height: 1).fill(using: .sourceOver)
            if i + 1 < r.height {
                NSColor(srgbRed: 128 / 255, green: 145 / 255, blue: 160 / 255, alpha: 0.10).setFill()
                NSRect(x: r.minX, y: flipped ? y + 1 : y - 1, width: r.width, height: 1).fill(using: .sourceOver)
            }
            i += 3
        }
    }

    static func drawBar(in r: NSRect) {
        if XPBeOS.isOn {
            BeLook.face.setFill(); r.fill()
            BeLook.line.setFill(); NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
            NSColor.white.setFill(); NSRect(x: r.minX, y: r.maxY - 2, width: r.width, height: 1).fill()
            return
        }
        porcelain(in: r)
        edge.setFill(); NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1).fill()
    }

    static func separator(x: CGFloat, in bar: NSRect, unit u: CGFloat) {
        let h = 22 * u, y = bar.midY - h / 2
        if XPBeOS.isOn { BeLook.rule(NSRect(x: x.rounded(), y: y, width: 2, height: h), vertical: true); return }
        NSColor.fromHex("#A0A9B5").setFill(); NSRect(x: x.rounded(), y: y, width: 1, height: h).fill()
        NSColor.white.setFill(); NSRect(x: x.rounded() + 1, y: y, width: 1, height: h).fill()
    }

    private static let blueApple: NSImage? = (Bundle.main.resourceURL?.appendingPathComponent("aqua_classic_apple.png")).flatMap { NSImage(contentsOf: $0) }

    /// The Start field: the blue apple alone, light blue under the pointer and while its menu is open.
    static func drawStart(in r: NSRect, open: Bool, hover: Bool, unit u: CGFloat) {
        if XPBeOS.isOn { XPBeOS.drawStart(in: r, open: open, hover: hover, unit: u); return }
        if open || hover {
            NSColor.fromHex("#9FC6EC").withAlphaComponent(open ? 0.62 : 0.3).setFill(); r.fill(using: .sourceOver)
            if open {   // the shade of a field pressed in
                NSGradient(starting: NSColor.fromHex("#424E62").withAlphaComponent(0.3), ending: NSColor.fromHex("#424E62").withAlphaComponent(0))?
                    .draw(in: NSRect(x: r.minX, y: r.maxY - 5 * u, width: r.width, height: 5 * u), angle: -90)
            }
        }
        NSColor.fromHex("#A8ACB2").setFill(); NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height).fill()
        guard let img = blueApple else { return }
        let h = apple * u, w = h * img.size.width / img.size.height
        img.draw(in: NSRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h), from: .zero, operation: .sourceOver,
                 fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    enum Face { case rest, hover, active, pressed, away }
    /// A window's button, or any other push button: porcelain, or the ice-blue gel of the one in front.
    static func drawButton(in r: NSRect, _ face: Face, radius: CGFloat = 6, flipped: Bool = false) {
        if XPBeOS.isOn { XPBeOS.drawButton(in: r, face, flipped: flipped); return }
        let stops: [(String, CGFloat)], border: String
        switch face {
        case .active: stops = [("#CEF0FF", 0), ("#81CAFF", 0.38), ("#47A2EA", 0.52), ("#A7EAFF", 1)]; border = "#5481A7"
        case .pressed: stops = [("#A9D5EC", 0), ("#5FACE4", 0.38), ("#2F86D0", 0.52), ("#86CDEB", 1)]; border = "#3F6A90"
        case .hover: stops = [("#F2FAFF", 0), ("#FFFFFF", 0.42), ("#DCEFFC", 0.53), ("#FFFFFF", 1)]; border = "#7396B8"
        case .rest: stops = [("#E0E1E4", 0), ("#FFFFFF", 0.42), ("#E0E1E5", 0.53), ("#FFFFFF", 1)]; border = "#949AA3"
        case .away: stops = [("#ECEEF1", 0), ("#F4F6F8", 1)]; border = "#B4BAC3"   // minimized: flat, without the light
        }
        let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        var at = stops.map(\.1)
        NSGradient(colors: stops.map { .fromHex($0.0) }, atLocations: &at, colorSpace: .sRGB)?.draw(in: p, angle: flipped ? 90 : -90)
        NSColor.fromHex(border).setStroke(); p.lineWidth = 1; p.stroke()
    }

    /// The selected row of every menu; solid with Increase Contrast.
    static func drawSelection(in r: NSRect, flipped: Bool = false) {
        if XPBeOS.isOn { BeLook.selection.setFill(); r.fill(); return }
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast { NSColor.fromHex("#185ABA").setFill(); r.fill() }
        else { NSGradient(starting: .fromHex("#5E9EED"), ending: .fromHex("#2561BD"))?.draw(in: r, angle: flipped ? 90 : -90) }
    }

    static func drawArrow(at c: NSPoint, color: NSColor, size s: CGFloat = 9) {   // ▶ of a row that opens another menu
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c.x - s * 0.45, y: c.y - s / 2)); p.line(to: NSPoint(x: c.x + s * 0.55, y: c.y))
        p.line(to: NSPoint(x: c.x - s * 0.45, y: c.y + s / 2)); p.close()
        color.setFill(); p.fill()
    }

    // MARK: The tray's signs (A03)

    private static var glyphs: [String: NSImage] = [:]
    /// 16 points in black, or white on a selection; its 32-pixel picture is drawn for Retina.
    /// Be's are in colour and stay so.
    static func glyph(_ role: String, white: Bool = false) -> NSImage? {
        let be = XPBeOS.isOn, role = be ? XPBeOS.tray(role) : role, white = white && !be
        let key = (be ? "be " : "") + role + (white ? " white" : "")
        if let g = glyphs[key] { return g }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Widgets/Tray/" + (be ? "XPBeOS" : "XPAqua")) else { return nil }
        let img = NSImage(size: NSSize(width: 16, height: 16))
        for name in ["\(role).png", "\(role)@2x.png"] {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)), let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = img.size; img.addRepresentation(rep)
        }
        guard !img.representations.isEmpty else { return nil }
        guard white else { glyphs[key] = img; return img }
        let mask = NSImage(size: img.size, flipped: false) { r in
            img.draw(in: r); NSColor.white.set(); r.fill(using: .sourceAtop); return true
        }
        glyphs[key] = mask
        return mask
    }

    static func networkRole(connected: Bool, wifi: Bool, wifiOn: Bool?, strength: Double) -> String {
        if connected { return wifi ? "wifi-\(max(1, min(4, Int((strength * 4).rounded(.up)))))" : "lan" }
        switch wifiOn {
        case true?: return "wifi-0"
        case false?: return "wifi-off"
        case nil: return "lan-offline"
        }
    }
    static func networkRole(_ s: MenuHardwareStatus) -> String {
        networkRole(connected: s.route != nil, wifi: s.usesWiFi, wifiOn: s.wifiPowered, strength: s.wifiStrength)
    }
    static func volumeRole(level: Float?, muted: Bool) -> String {
        guard let level else { return "volume-unknown" }
        if muted || level <= 0 { return "volume-mute" }
        return level < 0.34 ? "volume-low" : level < 0.67 ? "volume-mid" : "volume-high"
    }
    static func batteryRole(fraction: Double, charging: Bool) -> String {
        XPBeOS.isOn ? XPBeOS.power(fraction: fraction, charging: charging) : charging ? "battery-ac" : "battery-\(max(0, min(4, Int((fraction * 4).rounded()))) * 25)"
    }

    // MARK: Icons

    /// What XP's code asks for by name, in the theme's own icons.
    static let aliases: [String: String] = [
        "xp_documents": "documents", "xp_pictures": "pictures", "xp_music": "music", "xp_help": "help", "xp_taskmgr": "task-manager",
        "xp_mycomputer": "finder", "computer": "finder", "xp_controlpanel": "systempreferences", "settings": "systempreferences",
        "xp_search": "sherlock", "xp_run": "terminal", "menu-run": "terminal", "xp_recent": "documents", "menu-documents": "documents",
        "xp_printers": "retro-printer", "xp_programs": "applications", "menu-programs": "applicationsfolder", "programsfolder": "applicationsfolder",
        "menu-multimedia": "quicktime", "menu-games": "solitaire", "notepadclassic": "textedit", "paint98": "paint", "mines": "minesweeper",
        "menu-internet": "genericurl", "ie": "genericurl", "reamp": "itunes", "sandra": "systemprofiler", "network": "networkutility",
    ]
    static func alias(_ file: String, be: Bool = false) -> String? {
        let name = (file as NSString).deletingPathExtension
        return ((be ? XPBeOS.aliases[name] : nil) ?? aliases[name]).map { $0 + ".png" }
    }

    /// The sizes the drawn icons have pictures of their own for, next to the large one.
    static let tuned = [16, 17, 18, 20, 24, 30, 32, 34, 36, 40, 48, 56, 60, 64, 96, 112, 120, 128, 240]
    /// The icon with its small pictures: AppKit takes the one that fits the pixels it has to fill.
    /// `points`: what it is drawn at, where that is 24 or less. The Be themes have a simpler drawing
    /// for a menu's 16 points, and its 32 pixels on Retina are not the 32 of a full-size icon.
    static func icon(contentsOf url: URL, points: CGFloat? = nil) -> NSImage? {
        guard let img = NSImage(contentsOf: url) else { return nil }
        let small = url.deletingLastPathComponent().appendingPathComponent("small")
        guard FileManager.default.fileExists(atPath: small.path) else { return img }
        for px in tuned {
            guard let data = try? Data(contentsOf: small.appendingPathComponent("\(px)/\(url.lastPathComponent)")),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            rep.size = img.size
            img.addRepresentation(rep)
        }
        if let points, points <= 24 {
            for px in [32, 48] {
                guard let data = try? Data(contentsOf: small.appendingPathComponent("mini/\(px)/\(url.lastPathComponent)")), let rep = NSBitmapImageRep(data: data) else { continue }
                img.representations.filter { $0.pixelsWide == px }.forEach(img.removeRepresentation)
                rep.size = img.size
                img.addRepresentation(rep)
            }
        }
        return img
    }

    // MARK: Menus

    static func openPane(_ id: String) { if let u = URL(string: "x-apple.systempreferences:" + id) { NSWorkspace.shared.open(u) } }

    static func networkMenu(_ s: MenuHardwareStatus = .current) -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        func state(_ text: String) -> MI { var i = MI(title: text); i.isEnabled = false; return i }
        var rows = [state(s.networkLabel)]
        if let on = s.wifiPowered {
            rows.append(state("Wi-Fi: " + s.wifiLabel + (on && s.wifiConnected && s.wifiSignal < 0 ? ", \(Int(s.wifiStrength * 100)) %" : "")))
            rows += [MI(separator: true), MI(title: "Wi-Fi Settings…", action: { openPane("com.apple.wifi-settings-extension") })]
        } else { rows.append(MI(separator: true)) }
        return rows + [MI(title: "Network Settings…", action: { openPane("com.apple.Network-Settings.extension") })]
    }

    static func batteryMenu(_ s: MenuHardwareStatus = .current) -> [StartMenuPanel.MenuItem] {
        var state = StartMenuPanel.MenuItem(title: s.batteryLabel); state.isEnabled = false
        return [state, .init(separator: true), .init(title: "Battery Settings…", action: { openPane("com.apple.Battery-Settings.extension") })]
    }

    static func drivesMenu() -> [StartMenuPanel.MenuItem] {
        EjectableDrives.shared.urls.map { url in
            .init(title: "Eject \(EjectableDrives.name(url))", icon: glyph(EjectableDrives.shared.failed.contains(url) ? "usb-error" : "eject"),
                  action: { EjectableDrives.shared.eject(url) })
        }
    }

    /// What the tray does not show: the rows left over on a narrow bar, then those without a sign.
    static func statusMenu(hidden: [TrayRole]) -> [StartMenuPanel.MenuItem] {
        typealias MI = StartMenuPanel.MenuItem
        let s = MenuHardwareStatus.current
        var rows: [MI] = hidden.compactMap { role in
            switch role {
            case .network: return MI(title: "Network", icon: glyph(networkRole(s)), submenuItems: networkMenu(s))
            case .drives: return MI(title: "Removable Drives", icon: glyph("usb"), submenuItems: drivesMenu())
            case .battery: return MI(title: "Battery", icon: glyph(batteryRole(fraction: s.battery ?? 0, charging: s.charging)), submenuItems: batteryMenu(s))
            case .volume: return MI(title: "Sound Settings…", icon: glyph(volumeRole(level: s.volume, muted: s.muted)), action: { openPane("com.apple.Sound-Settings.extension") })
            case .more: return nil
            }
        }
        if !rows.isEmpty { rows.append(MI(separator: true)) }
        return rows + [
            MI(title: "Messages", icon: ThemeManager.shared.icon(for: "com.apple.MobileSMS", size: 16), action: { AppLauncher.launchOrActivate(bundleID: "com.apple.MobileSMS") }),
            MI(title: "Bluetooth Settings…", action: { openPane("com.apple.BluetoothSettings") }),
            MI(title: "Notifications Settings…", action: { openPane("com.apple.Notifications-Settings.extension") }),
            MI(title: "Date & Time Settings…", action: { openPane("com.apple.Date-Time-Settings.extension") }),
        ]
    }

    /// Left to right, in front of the clock.
    enum TrayRole: CaseIterable { case more, drives, network, volume, battery }
    /// What a bar of `width` points shows of `present`; the clock and the arrow always stay.
    static func tray(present: [TrayRole], width: CGFloat) -> (shown: [TrayRole], hidden: [TrayRole]) {
        let order: [TrayRole] = [.battery, .drives, .network, .volume]   // the first to go
        let room = width >= 900 ? 4 : width >= 760 ? 2 : width >= 640 ? 1 : 0
        let keep = Set(order.filter(present.contains).suffix(room))
        return (present.filter { $0 == .more || keep.contains($0) }, present.filter { $0 != .more && !keep.contains($0) })
    }
}

/// The volumes one can take out, for the tray and the Explorer's Eject. Read off the main thread,
/// again whenever a disk comes or goes.
final class EjectableDrives {
    static let shared = EjectableDrives()
    private(set) var urls: [URL] = []
    /// Those that would not come out; they stay in the list.
    private(set) var failed: Set<URL> = []
    var onChange: (() -> Void)?
    private var observers: [NSObjectProtocol] = []

    func watch(_ change: @escaping () -> Void) {
        onChange = change
        guard observers.isEmpty else { return }
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.read() })
        }
        read()
    }

    static func canEject(_ url: URL) -> Bool {
        guard let v = try? url.resourceValues(forKeys: [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsRootFileSystemKey]) else { return false }
        return v.volumeIsRootFileSystem != true && (v.volumeIsEjectable == true || v.volumeIsRemovable == true)
    }
    static func name(_ url: URL) -> String { FileManager.default.displayName(atPath: url.path) }

    private func read() {
        DispatchQueue.global(qos: .utility).async {
            let found = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []).filter(Self.canEject)
            DispatchQueue.main.async {
                guard found != self.urls || !self.failed.isSubset(of: found) else { return }
                self.urls = found; self.failed.formIntersection(found)
                self.onChange?()
            }
        }
    }

    // Replaced by the tests.
    static var takeOut: (URL) throws -> Void = { try NSWorkspace.shared.unmountAndEjectDevice(at: $0) }
    static var report: (String, String) -> Void = { title, text in
        let a = NSAlert(); a.alertStyle = .warning; a.messageText = title; a.informativeText = text
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }

    func eject(_ url: URL, done: ((Bool) -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            var problem: Error?
            do { try Self.takeOut(url) } catch { problem = error }
            DispatchQueue.main.async {
                if let problem {
                    self.failed.insert(url); self.onChange?()
                    Self.report("“\(Self.name(url))” could not be ejected.", problem.localizedDescription)
                } else { self.failed.remove(url) }
                done?(problem == nil)
            }
        }
    }
}
