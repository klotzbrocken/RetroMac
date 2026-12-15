import AppKit
import CoreImage.CIFilterBuiltins

/// RetroMac TV's window on the Mac (Lastenheft 67, 9, template of 14 December 2026): the connected
/// devices on the left, on the right either the selected device (preview of what it receives,
/// station, shader, set, orientation, music pictures on radio) or the one-time invitation as QR
/// code with countdown and copy action. Without devices it shows the invitation. Closing it
/// changes nothing on the streams. Lastenheft 69, section 12: each device is TV & Radio or
/// Stream Deck (the switch above its detail); a deck's request shows here with its comparison
/// number for the Mac to allow (Crash separately) or deny, and "Key Layout…" edits the one layout.
final class TVCastPanel: NSObject {
    private unowned let server: TVCastServer
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 814, height: 494),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
    private var devices: [TVCastServer.Device] = []
    private var selected: Int?   // a device's id; nil shows the invitation
    private var invite: (url: String, until: Date)?
    private var timer: Timer?

    // Left
    private let rows = NSStackView()
    private let count = TVCastPanel.label("", size: 13, weight: .semibold, color: .secondaryLabelColor)
    private let disconnectAll = NSButton(title: L("Disconnect All…"), target: nil, action: nil)

    // Right: device
    private let detail = NSView()
    private let name = TVCastPanel.label("", size: 20, weight: .bold)
    private let state = TVCastPanel.label("", size: 14, weight: .medium, color: .systemGreen)
    private let preview = NSImageView()
    private let station = NSPopUpButton()
    private let shader = NSPopUpButton()
    private let set = NSPopUpButton()
    private let orientation = TVCastPanel.label("", size: 14, color: .secondaryLabelColor)
    private let visual = NSPopUpButton()
    private let visualAuto = NSButton(checkboxWithTitle: L("Auto"), target: nil, action: nil)
    private var visualRow = NSView()
    private let mode = NSSegmentedControl(labels: [L("TV & Radio"), L("Stream Deck")], trackingMode: .selectOne, target: nil, action: nil)
    private var tvParts: [NSView] = []

    // Right: the deck of the selected device
    private let deckBox = NSStackView()
    private let deckState = TVCastPanel.label("", size: 15, weight: .semibold)
    private let deckText = NSTextField(wrappingLabelWithString: "")
    private let deckCode = TVCastPanel.label("", size: 34, weight: .bold)
    private let allowCrash = NSButton(checkboxWithTitle: L("Also allow Crash"), target: nil, action: nil)
    private let allow = NSButton(title: L("Allow"), target: nil, action: nil)
    private let deny = NSButton(title: L("Deny"), target: nil, action: nil)
    private let revoke = NSButton(title: L("Revoke Control"), target: nil, action: nil)
    private var layoutSheet: StreamDeckLayoutSheet?
    private let startMode = NSSegmentedControl(labels: [L("TV & Radio"), L("Stream Deck")], trackingMode: .selectOne, target: nil, action: nil)

    // Right: invitation
    private let pairing = NSView()
    private let qr = NSImageView()
    private let countdown = NSButton(title: "", target: nil, action: nil)
    private let address = TVCastPanel.label("", size: 12, color: .tertiaryLabelColor)
    private let copy = NSButton(title: L("Copy Invitation Link"), target: nil, action: nil)

    init(server: TVCastServer) {
        self.server = server
        super.init()
        build()
    }

    func show() {
        refresh()
        if devices.isEmpty { showPairing() }
        window.center()
        window.orderFrontRegardless()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func bringToFront() {
        if devices.isEmpty { showPairing() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func refreshSoon() { refresh() }

    /// A deck asks to control the Mac: its device comes forward with the request.
    func deckRequest(_ id: Int) {
        refresh()
        select(id)
        bringToFront()
    }

    /// A browser redeemed the invitation: the window shows it (in QA the next invitation waits in the background).
    func joined(_ id: Int?) {
        refresh()
        if let id { select(id) }
        if ProcessInfo.processInfo.environment["RETROMAC_TV_AUTOALLOW"] != nil { _ = server.newInvite() }
    }

    // MARK: State

    private func refresh() {
        let list = server.devices(theme: ThemeManager.shared.activeTheme?.stableID)
        if list.map(\.id) != devices.map(\.id) {
            devices = list
            rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for d in list { rows.addArrangedSubview(DeviceRow(d) { [weak self] in self?.select(d.id) }) }
            if let s = selected, !list.contains(where: { $0.id == s }) { list.isEmpty ? showPairing() : select(list[0].id) }
        }
        devices = list   // the newest state of each device (its mode and the deck's rights)
        count.stringValue = "\(list.count)"
        disconnectAll.isHidden = list.isEmpty
        for case let row as DeviceRow in rows.arrangedSubviews {
            if let d = list.first(where: { $0.id == row.device.id }) { row.device = d }
            row.update(selected: row.device.id == selected)
        }
        if let d = list.first(where: { $0.id == selected }) { update(d) }
        updateInvite()
    }

    private func select(_ id: Int) {
        if selected == nil, invite != nil { server.revokeInvites(); invite = nil }   // leaving the invitation revokes it
        [station, shader, set, visual].forEach { $0.menu?.cancelTracking() }   // an open menu never acts on another device
        selected = id
        pairing.isHidden = true
        detail.isHidden = false
        lastStations = []
        refresh()
    }

    @objc private func showPairing() {
        selected = nil
        detail.isHidden = true
        pairing.isHidden = false
        invite = server.newInvite(deck: startMode.selectedSegment == 1)
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(invite!.url.utf8)
        if let img = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)), let cg = CIContext().createCGImage(img, from: img.extent) {
            qr.image = NSImage(cgImage: cg, size: NSSize(width: 170, height: 170))
        }
        address.stringValue = invite!.url.components(separatedBy: "/#").first ?? ""
        refresh()
    }

    private func updateInvite() {
        guard selected == nil else { return }
        let left = Int((invite?.until.timeIntervalSinceNow ?? 0).rounded(.up))
        let valid = left > 0
        qr.alphaValue = valid ? 1 : 0.15
        countdown.title = valid ? String(format: L("Valid for %d:%02d"), left / 60, left % 60) : L("Code expired")
        copy.title = valid ? L("Copy Invitation Link") : L("Create New Code")
        copy.image = NSImage(systemSymbolName: valid ? "doc.on.doc" : "arrow.clockwise", accessibilityDescription: nil)
    }

    private var lastStations: [String] = []

    private func update(_ d: TVCastServer.Device) {
        name.stringValue = d.name
        mode.selectedSegment = d.engine == nil ? 1 : 0
        tvParts.forEach { $0.isHidden = d.engine == nil }
        deckBox.isHidden = d.engine != nil
        guard let e = d.engine else { return updateDeck(d) }
        let live = e.status.hasPrefix("Live")
        state.stringValue = live ? "● " + L("Live") : e.status.hasPrefix("Tuning") || e.status.hasPrefix("Waiting") || e.status.hasPrefix("Starting") ? L("Loading…") : e.status
        state.textColor = live ? .systemGreen : e.status.contains(":") ? .systemRed : .secondaryLabelColor
        let names = e.channels.map(\.name)
        if names != lastStations { station.removeAllItems(); station.addItems(withTitles: names); lastStations = names }
        if station.indexOfSelectedItem != e.wantedIndex { station.selectItem(at: e.wantedIndex) }
        if let i = TVCastServer.shaderNames.firstIndex(where: { $0.id == e.shader }), shader.indexOfSelectedItem != i { shader.selectItem(at: i) }
        let auto = TVBezel.family(for: ThemeManager.shared.activeTheme?.stableID).rawValue
        set.item(at: 0)?.title = L("Auto") + " · " + auto
        let si = e.choice == "auto" ? 0 : e.choice == "screen" ? set.numberOfItems - 1 : (TVBezel.Family.allCases.firstIndex { $0.rawValue == e.choice } ?? -1) + 1
        if set.indexOfSelectedItem != si { set.selectItem(at: si) }
        orientation.stringValue = e.layout.family == nil ? L("Screen Only") : e.layout.orientation == .portrait ? L("Portrait") : L("Landscape")
        visualRow.isHidden = !e.showsVisuals
        if visual.indexOfSelectedItem != e.visualIndex { visual.selectItem(at: e.visualIndex) }
        visualAuto.state = e.visualAuto ? .on : .off
        if let cg = e.preview(width: 464) { preview.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
    }

    private func updateDeck(_ d: TVCastServer.Device) {
        var pending = false, granted = false
        switch d.grant {
        case let .pending(code, until) where until > Date():
            pending = true
            deckState.stringValue = L("Asks to control this Mac")
            deckCode.stringValue = String(code.prefix(3)) + " " + String(code.suffix(3))
            deckText.stringValue = L("Allow only if the device shows the same number. The deck may then open the apps and themes of the key layout, switch the effects and run Rescue Desktop.")
        case let .granted(crash, _):
            granted = true
            deckState.stringValue = L("Controls this Mac")
            deckText.stringValue = crash ? L("Apps, themes, effects, Rescue Desktop and Crash.") : L("Apps, themes, effects and Rescue Desktop. Crash is not allowed.")
        case .denied:
            deckState.stringValue = L("Denied")
            deckText.stringValue = L("The device stays connected without control. It can ask again.")
        default:
            deckState.stringValue = L("No control yet")
            deckText.stringValue = L("The device asks when someone taps “Freigabe anfragen” on it.")
        }
        state.stringValue = granted ? "● " + L("Stream Deck") : L("Stream Deck")
        state.textColor = granted ? .systemGreen : .secondaryLabelColor
        deckCode.isHidden = !pending
        [allowCrash, allow, deny].forEach { $0.isHidden = !pending }
        revoke.isHidden = !granted
        if !pending { allowCrash.state = .off }   // Crash is off by default for every request
    }

    private var engine: TVCastEngine? { devices.first { $0.id == selected }?.engine }

    // MARK: Actions

    @objc private func stepBack() { engine?.step(-1) }
    @objc private func stepNext() { engine?.step(1) }
    @objc private func pickStation() { engine?.tune(station.indexOfSelectedItem, reason: "switch from the Mac") }
    @objc private func pickShader() { engine?.setShader(TVCastServer.shaderNames[shader.indexOfSelectedItem].id) }
    @objc private func pickSet() {
        let i = set.indexOfSelectedItem
        engine?.setChoice(i == 0 ? "auto" : i == set.numberOfItems - 1 ? "screen" : TVBezel.Family.allCases[i - 1].rawValue)
    }
    @objc private func pickVisual() { engine?.showVisual(visual.indexOfSelectedItem) }
    @objc private func toggleVisualAuto() { engine?.setVisualAuto(visualAuto.state == .on) }
    @objc private func disconnectSelected() { if let s = selected { server.disconnect(s) } }
    @objc private func pickMode() { if let s = selected { server.setMode(of: s, deck: mode.selectedSegment == 1) } }
    @objc private func allowDeck() { if let s = selected { server.answerDeck(s, allow: true, crash: allowCrash.state == .on) } }
    @objc private func denyDeck() { if let s = selected { server.answerDeck(s, allow: false, crash: false) } }
    @objc private func revokeDeck() { if let s = selected { server.revokeDeck(s, "by the Mac") } }
    @objc private func renewInvite() { showPairing() }   // another start mode makes the old code invalid
    @objc private func editLayout() {
        layoutSheet = StreamDeckLayoutSheet { [weak self] in self?.server.revokeDeck(nil, "the key layout changed") }
        layoutSheet?.begin(on: window)
    }

    @objc private func copyOrRenew() {
        guard let invite, invite.until > Date() else { return showPairing() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(invite.url, forType: .string)   // the whole invitation: the page needs its fragment
    }

    @objc private func confirmDisconnectAll() {
        let a = NSAlert()
        a.messageText = String(format: L("Disconnect %d devices?"), devices.count)
        a.informativeText = L("Each device stops playing and needs a new invitation.")
        a.addButton(withTitle: L("Disconnect All"))
        a.addButton(withTitle: L("Cancel"))
        a.beginSheetModal(for: window) { [weak self] r in if r == .alertFirstButtonReturn { self?.server.disconnectAll() } }
    }

    // MARK: Building

    private func build() {
        window.title = "RetroMac TV & Stream Deck"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false

        let side = NSVisualEffectView()
        side.material = .sidebar
        side.blendingMode = .behindWindow
        let tv = NSImageView(image: NSImage(systemSymbolName: "tv", accessibilityDescription: nil)!)
        tv.symbolConfiguration = .init(pointSize: 16, weight: .medium)
        let title = NSStackView(views: [tv, Self.label("TV & Stream Deck", size: 17, weight: .bold)])
        let header = NSStackView(views: [Self.label(L("Connected Devices"), size: 13, weight: .semibold, color: .secondaryLabelColor), NSView(), count])
        rows.orientation = .vertical
        rows.spacing = 2
        rows.alignment = .width
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let doc = FlippedView()
        doc.addSubview(rows)
        scroll.documentView = doc
        let connect = Self.linkButton(L("Connect Device"), symbol: "plus.circle.fill", color: .controlAccentColor, target: self, action: #selector(showPairing))
        let keys = Self.linkButton(L("Key Layout…"), symbol: "square.grid.3x2", color: .secondaryLabelColor, target: self, action: #selector(editLayout))
        keys.font = .systemFont(ofSize: 13, weight: .medium)
        let wifi = NSStackView(views: [NSImageView(image: NSImage(systemSymbolName: "wifi", accessibilityDescription: nil)!), Self.label(L("Local Network"), size: 12, color: .secondaryLabelColor)])
        disconnectAll.target = self
        disconnectAll.action = #selector(confirmDisconnectAll)
        disconnectAll.isBordered = false
        disconnectAll.contentTintColor = .systemRed
        disconnectAll.font = .systemFont(ofSize: 12)
        let sideFooter = NSStackView(views: [wifi, NSView(), disconnectAll])
        let line = NSBox()
        line.boxType = .separator
        let footLine = NSBox()
        footLine.boxType = .separator

        buildDetail()
        buildPairing()
        let root = NSView()
        for v in [side, title, header, scroll, line, connect, keys, footLine, sideFooter, detail, pairing] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        rows.translatesAutoresizingMaskIntoConstraints = false
        doc.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            side.leadingAnchor.constraint(equalTo: root.leadingAnchor), side.topAnchor.constraint(equalTo: root.topAnchor),
            side.bottomAnchor.constraint(equalTo: root.bottomAnchor), side.widthAnchor.constraint(equalToConstant: 300),
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 102), title.centerYAnchor.constraint(equalTo: root.topAnchor, constant: 26),
            header.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 21), header.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -21),
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 68),
            scroll.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 11), scroll.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -11),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            rows.leadingAnchor.constraint(equalTo: doc.leadingAnchor), rows.topAnchor.constraint(equalTo: doc.topAnchor),
            doc.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), doc.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            rows.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            doc.heightAnchor.constraint(greaterThanOrEqualTo: rows.heightAnchor),
            line.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8), line.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 20),
            line.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -20),
            connect.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 14), connect.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 22),
            keys.topAnchor.constraint(equalTo: connect.bottomAnchor, constant: 10), keys.leadingAnchor.constraint(equalTo: connect.leadingAnchor),
            keys.bottomAnchor.constraint(lessThanOrEqualTo: footLine.topAnchor, constant: -14),
            footLine.leadingAnchor.constraint(equalTo: root.leadingAnchor), footLine.trailingAnchor.constraint(equalTo: side.trailingAnchor),
            footLine.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -52),
            sideFooter.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 22), sideFooter.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -22),
            sideFooter.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -26),
            scroll.heightAnchor.constraint(lessThanOrEqualToConstant: 230),
            scroll.heightAnchor.constraint(equalTo: rows.heightAnchor).withPriority(.defaultHigh),
        ])
        for v in [detail, pairing] {
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: side.trailingAnchor), v.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                                         v.topAnchor.constraint(equalTo: root.topAnchor), v.bottomAnchor.constraint(equalTo: root.bottomAnchor)])
        }
        window.contentView = root
        pairing.isHidden = true
    }

    private func buildDetail() {
        let off = NSButton(title: L("Disconnect"), target: self, action: #selector(disconnectSelected))
        off.bezelStyle = .rounded
        off.controlSize = .large
        mode.target = self; mode.action = #selector(pickMode)
        let top = NSStackView(views: [name, state, NSView(), mode, off])
        top.spacing = 18
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1).cgColor
        box.layer?.cornerRadius = 14
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.setAccessibilityLabel(L("Preview of the device's picture"))
        preview.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(preview)
        NSLayoutConstraint.activate([preview.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10), preview.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
                                     preview.topAnchor.constraint(equalTo: box.topAnchor, constant: 10), preview.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -10)])
        preview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        station.target = self; station.action = #selector(pickStation)
        station.isBordered = false
        station.font = .systemFont(ofSize: 15, weight: .semibold)
        (station.cell as? NSPopUpButtonCell)?.alignment = .center
        let back = Self.iconButton("chevron.left", L("Previous Station"), self, #selector(stepBack))
        let next = Self.iconButton("chevron.right", L("Next Station"), self, #selector(stepNext))
        let bar = NSStackView(views: [back, station, next])
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.08).cgColor
        bar.layer?.cornerRadius = 9
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        station.setContentHuggingPriority(.defaultLow, for: .horizontal)
        bar.distribution = .fill

        shader.addItems(withTitles: TVCastServer.shaderNames.map(\.name))
        shader.target = self; shader.action = #selector(pickShader)
        set.addItems(withTitles: [L("Auto")] + TVBezel.Family.allCases.map(\.rawValue) + [L("Screen Only")])
        set.target = self; set.action = #selector(pickSet)
        visual.addItems(withTitles: TVCastVisualizer.profiles.map(\.name))
        visual.target = self; visual.action = #selector(pickVisual)
        visualAuto.target = self; visualAuto.action = #selector(toggleVisualAuto)
        visualAuto.toolTip = L("Another visual every 45 seconds; off keeps the current one")
        for p in [shader, set, visual] { p.isBordered = false; p.font = .systemFont(ofSize: 14); (p.cell as? NSPopUpButtonCell)?.alignment = .right }
        let visualControls = NSStackView(views: [visualAuto, visual])
        visualRow = Self.row("waveform", L("Visual"), visualControls)
        let settings = NSStackView(views: [Self.row("slider.horizontal.3", L("Picture Filter"), shader), Self.separator(),
                                           Self.row("tv", L("Set"), set), Self.separator(),
                                           visualRow,
                                           Self.row("rectangle.landscape.rotate", L("Orientation"), orientation)])
        settings.orientation = .vertical
        settings.alignment = .width
        settings.spacing = 0

        tvParts = [box, bar, settings]
        allowCrash.target = self; allowCrash.action = nil
        for (b, a) in [(allow, #selector(allowDeck)), (deny, #selector(denyDeck)), (revoke, #selector(revokeDeck))] {
            b.target = self; b.action = a; b.bezelStyle = .rounded; b.controlSize = .large
        }
        allow.keyEquivalent = ""   // no allowing by Return (section 3)
        deckText.font = .systemFont(ofSize: 13)
        deckText.textColor = .secondaryLabelColor
        deckText.preferredMaxLayoutWidth = 440
        deckCode.font = .monospacedDigitSystemFont(ofSize: 34, weight: .bold)
        let buttons = NSStackView(views: [allowCrash, NSView(), deny, allow, revoke])
        let deckIcon = NSImageView(image: NSImage(systemSymbolName: "square.grid.3x2", accessibilityDescription: nil)!)
        deckIcon.symbolConfiguration = .init(pointSize: 18, weight: .medium)
        let deckHead = NSStackView(views: [deckIcon, deckState])
        [deckHead, deckCode, deckText, buttons].forEach { deckBox.addArrangedSubview($0) }
        deckBox.orientation = .vertical
        deckBox.alignment = .leading
        deckBox.spacing = 12
        deckBox.edgeInsets = NSEdgeInsets(top: 24, left: 0, bottom: 0, right: 0)
        buttons.widthAnchor.constraint(equalTo: deckBox.widthAnchor).isActive = true
        deckBox.isHidden = true
        let stack = NSStackView(views: [top, box, bar, settings, deckBox, NSView()])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 26, bottom: 6, right: 26)
        stack.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: detail.leadingAnchor), stack.trailingAnchor.constraint(equalTo: detail.trailingAnchor),
                                     stack.topAnchor.constraint(equalTo: detail.topAnchor), stack.bottomAnchor.constraint(equalTo: detail.bottomAnchor),
                                     top.heightAnchor.constraint(equalToConstant: 34), bar.heightAnchor.constraint(equalToConstant: 40),
                                     bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -52), box.widthAnchor.constraint(equalTo: bar.widthAnchor),
                                     box.heightAnchor.constraint(greaterThanOrEqualToConstant: 150)])
        box.setContentHuggingPriority(.defaultLow, for: .vertical)
    }

    private func buildPairing() {
        let title = Self.label(L("Connect Device"), size: 26, weight: .bold)
        let text = NSTextField(wrappingLabelWithString: L("Scan the QR code with the camera of your iPhone or iPad on the same Wi-Fi."))
        text.alignment = .center
        text.font = .systemFont(ofSize: 14)
        text.textColor = .secondaryLabelColor
        text.preferredMaxLayoutWidth = 360
        let frame = NSView()
        frame.wantsLayer = true
        frame.layer?.backgroundColor = NSColor.white.cgColor
        frame.layer?.cornerRadius = 16
        frame.layer?.borderWidth = 1
        frame.layer?.borderColor = NSColor.separatorColor.cgColor
        qr.translatesAutoresizingMaskIntoConstraints = false
        qr.setAccessibilityLabel(L("QR code with the invitation"))
        frame.addSubview(qr)
        NSLayoutConstraint.activate([frame.widthAnchor.constraint(equalToConstant: 190), frame.heightAnchor.constraint(equalToConstant: 190),
                                     qr.centerXAnchor.constraint(equalTo: frame.centerXAnchor), qr.centerYAnchor.constraint(equalTo: frame.centerYAnchor),
                                     qr.widthAnchor.constraint(equalToConstant: 150), qr.heightAnchor.constraint(equalToConstant: 150)])
        countdown.isBordered = false
        countdown.image = NSImage(systemSymbolName: "timer", accessibilityDescription: nil)
        countdown.imagePosition = .imageLeading
        countdown.contentTintColor = .controlAccentColor
        countdown.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        copy.target = self
        copy.action = #selector(copyOrRenew)
        copy.bezelStyle = .rounded
        copy.controlSize = .large
        copy.imagePosition = .imageTrailing
        let lock = NSStackView(views: [NSImageView(image: NSImage(systemSymbolName: "lock.open", accessibilityDescription: nil)!),
                                       Self.label(L("Unencrypted. Use only on your own Wi-Fi."), size: 13, color: .secondaryLabelColor)])
        startMode.selectedSegment = server.hasStations ? 0 : 1   // TV & Radio is the default (section 12.2); without stations only the deck
        startMode.setEnabled(server.hasStations, forSegment: 0)
        startMode.target = self; startMode.action = #selector(renewInvite)
        let stack = NSStackView(views: [title, text, startMode, frame, countdown, copy, address])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(18, after: text)
        stack.setCustomSpacing(4, after: copy)
        let line = NSBox()
        line.boxType = .separator
        for v in [stack, lock, line] { v.translatesAutoresizingMaskIntoConstraints = false; pairing.addSubview(v) }
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: pairing.centerXAnchor), stack.topAnchor.constraint(equalTo: pairing.topAnchor, constant: 30),
                                     copy.widthAnchor.constraint(equalToConstant: 320),
                                     lock.centerXAnchor.constraint(equalTo: pairing.centerXAnchor), lock.centerYAnchor.constraint(equalTo: pairing.bottomAnchor, constant: -26),
                                     line.leadingAnchor.constraint(equalTo: pairing.leadingAnchor), line.trailingAnchor.constraint(equalTo: pairing.trailingAnchor),
                                     line.bottomAnchor.constraint(equalTo: pairing.bottomAnchor, constant: -52)])
    }

    // MARK: Pieces

    private static func label(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        return l
    }

    private static func iconButton(_ symbol: String, _ help: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: help)!, target: target, action: action)
        b.isBordered = false
        b.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
        b.toolTip = help
        b.widthAnchor.constraint(equalToConstant: 28).isActive = true
        return b
    }

    private static func linkButton(_ title: String, symbol: String, color: NSColor, target: AnyObject, action: Selector) -> NSButton {
        let b = NSButton(title: title, image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!, target: target, action: action)
        b.isBordered = false
        b.imagePosition = .imageLeading
        b.contentTintColor = color
        b.font = .systemFont(ofSize: 15, weight: .semibold)
        b.symbolConfiguration = .init(pointSize: 16, weight: .regular)
        return b
    }

    private static func row(_ symbol: String, _ title: String, _ value: NSView) -> NSView {
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        icon.contentTintColor = .secondaryLabelColor
        icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let row = NSStackView(views: [icon, label(title, size: 14, weight: .medium), NSView(), value])
        row.spacing = 12
        row.heightAnchor.constraint(equalToConstant: 38).isActive = true
        return row
    }

    private static func separator() -> NSView { let b = NSBox(); b.boxType = .separator; return b }
}

/// One connected device in the list: kind, name, station and state (waveform while it plays,
/// a spinner while it loads, a warning with the reason on an error), selected in the accent colour.
private final class DeviceRow: NSView {
    var device: TVCastServer.Device
    private let onClick: () -> Void
    private let icon = NSImageView(), name = NSTextField(labelWithString: ""), station = NSTextField(labelWithString: "")
    private let state = NSImageView(), spinner = NSProgressIndicator()

    init(_ device: TVCastServer.Device, onClick: @escaping () -> Void) {
        self.device = device
        self.onClick = onClick
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        let symbol = device.name.hasPrefix("iPhone") ? "iphone" : device.name.hasPrefix("iPad") ? "ipad.landscape" : "laptopcomputer"
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 22, weight: .regular)
        name.font = .systemFont(ofSize: 15, weight: .semibold)
        station.font = .systemFont(ofSize: 13)
        [name, station].forEach { $0.lineBreakMode = .byTruncatingTail }
        spinner.style = .spinning
        spinner.controlSize = .small
        let text = NSStackView(views: [name, station])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let h = NSStackView(views: [icon, text, NSView(), spinner, state])
        h.spacing = 14
        h.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        h.translatesAutoresizingMaskIntoConstraints = false
        addSubview(h)
        NSLayoutConstraint.activate([h.leadingAnchor.constraint(equalTo: leadingAnchor), h.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     h.topAnchor.constraint(equalTo: topAnchor), h.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     heightAnchor.constraint(equalToConstant: 64), icon.widthAnchor.constraint(equalToConstant: 30)])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(selected: Bool) {
        let status = device.engine?.status ?? "Live", current = device.engine?.current ?? L("Stream Deck")
        let live = status.hasPrefix("Live"), failed = status.contains(":")
        name.stringValue = device.name
        station.stringValue = current
        toolTip = "\(device.name) · \(current)" + (failed ? "\n\(status)" : "")
        let what = live ? L("Playing") : failed ? status : L("Loading…")
        setAccessibilityLabel("\(device.name), \(current), \(device.engine == nil ? L("Stream Deck") : what)")
        if live || failed { spinner.stopAnimation(nil); spinner.isHidden = true } else { spinner.isHidden = false; spinner.startAnimation(nil) }
        state.isHidden = !(live || failed)
        state.image = NSImage(systemSymbolName: failed ? "exclamationmark.triangle.fill" : device.engine == nil ? "square.grid.3x2" : "waveform", accessibilityDescription: nil)
        state.symbolConfiguration = .init(pointSize: 15, weight: .medium)
        layer?.backgroundColor = selected ? NSColor.controlAccentColor.cgColor : NSColor.clear.cgColor
        let fg: NSColor = selected ? .white : .labelColor
        name.textColor = fg
        station.textColor = selected ? .white : .secondaryLabelColor
        icon.contentTintColor = selected ? .white : .secondaryLabelColor
        state.contentTintColor = selected ? .white : failed ? .systemOrange : .systemGreen
    }

    override func mouseDown(with event: NSEvent) { onClick() }
    override func accessibilityPerformPress() -> Bool { onClick(); return true }
}

private final class FlippedView: NSView { override var isFlipped: Bool { true } }

private extension NSLayoutConstraint {
    func withPriority(_ p: NSLayoutConstraint.Priority) -> NSLayoutConstraint { priority = p; return self }
}
