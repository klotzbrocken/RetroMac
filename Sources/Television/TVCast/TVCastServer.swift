#if DEBUG
import AppKit
import CoreImage.CIFilterBuiltins
import Network

/// The feasibility proof's receiver side (Lastenheft 67, 6 to 8): a small HTTP server in the LAN.
/// Pairing (section 7): "Connect Device" shows a QR code for two minutes whose address carries a
/// one-time invitation in its fragment; the page redeems it and gets a session at once (by Maik's
/// decision without the short code and the Mac's confirmation of section 2), and the panel shows
/// the next invitation. A session has its own key and its own
/// TVCastEngine (station, shader, output), and it can steer only itself. Other hosts and origins
/// are turned away. The Mac's panel lists every session and switches each one. A session ends
/// 60 seconds after its last request. Each page reports its usable area and picks its set
/// (Auto by the Mac's theme, one of the ten fronts, or Screen Only); the Mac composes it.
/// The fronts come from RETROMAC_TV_BEZELS, by default Lastenheft 67's own folder.
/// Started only by RETROMAC_TV_PROOF in debug builds.
///
/// shortcut: HTTP without TLS, no PIN, the key in the address instead of an HttpOnly cookie, one
/// source and encoder per session even for the same station; the product needs sections 7 and 10.1.
final class TVCastServer: NSObject {
    private static var shared: TVCastServer?
    /// Shaders a receiver steps through; the first that loads wins.
    static let shaders = ["off", "crt-damage", "trinitron-tv", "crt-lottes", "crt-geom", "pvm-20l4", "vhs", "ntsc",
                          "pal", "s-vhs", "late-night-crt", "newsroom-1987", "bo-mx8000"]

    struct Session { let id: Int; let key: String; let name: String; let engine: TVCastEngine; var seen: Date }

    /// A browser that redeemed an invitation and waits for the Mac's answer.
    struct Request { let id: Int; let poll: String; let code: String; let name: String; let until: Date; var session: Int?; var denied = false }

    private var invites: [String: Date] = [:]   // on `queue`: one-time tokens and how long they hold
    private var requests: [Int: Request] = [:]
    private var port: UInt16 = 0
    private var hosts: Set<String> = []
    private var qrImage: NSImageView?
    private var qrText: NSTextField?
    private var qrUntil = Date.distantPast
    private let makeEngine: () throws -> TVCastEngine
    private var sessions: [Int: Session] = [:]   // on `queue`
    private var nextID = 1
    private var listener: NWListener?
    private var panel: NSPanel?
    private var rows: NSStackView?
    private var labels: [Int: NSTextField] = [:]
    private let queue = DispatchQueue(label: "RetroMac TV server")
    private var themeID: String?   // on `queue`, from the main thread

    static func startFromEnvironment() {
        let env = ProcessInfo.processInfo.environment
        guard let first = env["RETROMAC_TV_PROOF"] else { return }
        let marks = AppSettings.shared.tvBookmarks.filter { $0.url.contains(".m3u8") }
        // shortcut: three fixed radio stations for the proof (MP3 and AAC); the product takes the user's own.
        let radios = [("Radio Paradise", "https://stream.radioparadise.com/aac-128"), ("SomaFM Groove Salad", "https://ice1.somafm.com/groovesalad-128-mp3"),
                      ("Radio Paradise MP3", "https://stream.radioparadise.com/mp3-128")]
        let channels = marks.compactMap { b in URL(string: b.url).map { TVCastEngine.Channel(name: b.name, url: $0) } }
            + radios.map { TVCastEngine.Channel(name: $0.0, url: URL(string: $0.1)!) }
        let start = channels.firstIndex { $0.name == first } ?? channels.firstIndex { $0.name.contains("90s") } ?? 0
        let preset = marks.first { $0.presetID != nil }?.presetID ?? AppSettings.shared.defaultPreset
        let bezels = URL(fileURLWithPath: env["RETROMAC_TV_BEZELS"] ?? NSHomeDirectory() + "/RetroMac-Audit-2026-11-14/67-Vorlagen/Bezel/Frames")
        TVCastEngine.bezelFolder = FileManager.default.fileExists(atPath: bezels.path) ? bezels : nil
        if TVCastEngine.bezelFolder == nil { NSLog("[TVCast] no fronts at %@, Screen Only", bezels.path) }
        let server = TVCastServer {
            let e = try TVCastEngine(channels: channels, start: start, preset: preset)
            e.projectMLibrary = env["RETROMAC_PROJECTM_LIB"]
            return e
        }
        server.themeID = ThemeManager.shared.activeTheme?.stableID
        do {
            try server.listen()
            shared = server
            NSLog("[TVCast] shader %@, %d stations", preset, channels.count)
        } catch {
            NSLog("[TVCast] could not start: %@", "\(error)")
        }
    }

    private init(makeEngine: @escaping () throws -> TVCastEngine) { self.makeEngine = makeEngine }

    private static func randomKey() -> String {
        var b = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        return b.map { String(format: "%02x", $0) }.joined()
    }

    private func listen() throws {
        let l = try NWListener(using: .tcp)
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.stateUpdateHandler = { [weak self] state in
            guard case .ready = state, let self, let port = l.port?.rawValue else { return }
            self.port = port
            self.hosts = Set(["127.0.0.1", "localhost", Self.lanAddress()].compactMap { $0.map { "\($0):\(port)" } })
            DispatchQueue.main.async { self.showPanel(); self.connectDevice() }
        }
        l.start(queue: queue)
        listener = l
        let sweep = DispatchSource.makeTimerSource(queue: queue)
        sweep.schedule(deadline: .now() + 10, repeating: 10)
        sweep.setEventHandler { [weak self] in self?.endIdleSessions() }
        sweep.resume()
        self.sweep = sweep
        let poll = DispatchSource.makeTimerSource(queue: queue)
        // Held requests are answered when a part is written (onPart); this only ends the ones that time out.
        poll.schedule(deadline: .now(), repeating: .milliseconds(250))
        poll.setEventHandler { [weak self] in self?.answerWaiting() }
        poll.resume()
        self.poll = poll
    }
    private var sweep: DispatchSourceTimer?
    private var poll: DispatchSourceTimer?

    /// Held requests of Low-Latency HLS: a playlist until the asked part exists, a hinted part
    /// until it is written. `attempt(final)` answers and returns true, or waits; at 3 s it is final.
    private var waiting: [(until: Date, attempt: (Bool) -> Bool)] = []

    private func hold(for seconds: Double = 3, _ attempt: @escaping (Bool) -> Bool) {
        if !attempt(false) { waiting.append((Date().addingTimeInterval(seconds), attempt)) }
    }

    private func answerWaiting() {
        let now = Date()
        waiting.removeAll { $0.attempt(now >= $0.until) }
    }

    private func endIdleSessions() {
        for s in sessions.values where Date().timeIntervalSince(s.seen) > 60 { end(s.id, "after 60 s without requests") }
        invites = invites.filter { $0.value > Date() }
        requests = requests.filter { $0.value.until > Date() || $0.value.session != nil }
    }

    /// Stops a session's engine and refuses its key from now on.
    private func end(_ id: Int, _ why: String) {
        guard let s = sessions.removeValue(forKey: id) else { return }
        s.engine.stop()
        NSLog("[TVCast] %@ ended %@", s.name, why)
    }

    // MARK: Sessions

    /// `touch`: the page's own word that a "Macintosh" has a touch screen, as iPadOS Safari calls itself a Mac.
    private func deviceName(userAgent: String, touch: Bool) -> String {
        let kind = userAgent.contains("iPad") || (userAgent.contains("Macintosh") && touch) ? "iPad"
            : userAgent.contains("iPhone") ? "iPhone" : "Browser"
        let n = sessions.values.filter { $0.name.hasPrefix(kind) }.count + requests.values.filter { $0.session == nil && $0.name.hasPrefix(kind) }.count + 1
        return n == 1 ? kind : "\(kind) \(n)"
    }

    private func join(name: String) throws -> Session {
        let id = nextID
        nextID += 1
        let engine = try makeEngine()
        engine.onPart = { [weak self] in self?.queue.async { self?.answerWaiting() } }
        let s = Session(id: id, key: Self.randomKey(), name: name, engine: engine, seen: Date())
        engine.log = { NSLog("[TVCast] %@: %@", s.name, $0) }
        engine.setTheme(themeID)
        engine.start()
        sessions[id] = s
        NSLog("[TVCast] %@ joined", s.name)
        return s
    }

    // MARK: HTTP

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else { return c.cancel() }
            let lines = request.components(separatedBy: "\r\n")
            let parts = lines.first?.split(separator: " ") ?? []
            guard parts.count >= 2, let comps = URLComponents(string: String(parts[1])) else { return self.reply(c, 400, "text/plain", Data()) }
            let q = Dictionary((comps.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
            let path = comps.path
            let header = { (name: String) in lines.first { $0.lowercased().hasPrefix(name + ":") }.map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) } }
            // Only our own addresses, and no request a foreign page sends on the browser's behalf.
            guard let host = header("host"), self.hosts.contains(host), header("origin").map({ $0 == "http://" + host }) ?? true
            else { return self.reply(c, 403, "text/plain", Data("forbidden".utf8)) }
            switch path {
            case "/": return self.reply(c, 200, "text/html; charset=utf-8", Data(Self.page.utf8))
            case "/pair":   // redeems a one-time invitation; the Mac decides
                guard parts[0] == "POST", let t = q["i"], let until = self.invites.removeValue(forKey: t), until > Date()
                else { return self.reply(c, 403, "text/plain", Data("invitation".utf8)) }
                let code = String(format: "%04d", Int.random(in: 0..<10000))
                let r = Request(id: self.nextID, poll: Self.randomKey(), code: code,
                                name: self.deviceName(userAgent: header("user-agent") ?? "", touch: q["touch"] == "1"), until: Date().addingTimeInterval(120))
                self.nextID += 1
                self.requests[r.id] = r
                NSLog("[TVCast] %@ asks to watch, code %@", r.name, code)
                // Maik 2026-12-14: no code check and no confirmation on the Mac, it starts at once; the
                // invitation stays one-time, and the panel shows the next one right away.
                self.answer(r.id, allow: true)
                DispatchQueue.main.async { self.connectDevice() }
                return self.json(c, ["request": r.id, "poll": r.poll, "code": code, "name": r.name])
            case "/pair/wait":   // held until the Mac answers, at most 3 s per call
                guard let id = q["r"].flatMap(Int.init), let r = self.requests[id], q["p"] == r.poll else { return self.reply(c, 403, "text/plain", Data("forbidden".utf8)) }
                return self.hold { final in
                    guard let r = self.requests[id] else { self.reply(c, 403, "text/plain", Data("denied".utf8)); return true }
                    if r.denied { self.requests[id] = nil; self.reply(c, 403, "text/plain", Data("denied".utf8)); return true }
                    if let sid = r.session, let s = self.sessions[sid] { self.requests[id] = nil; self.json(c, ["id": s.id, "key": s.key, "name": s.name]); return true }
                    if final { self.json(c, ["pending": true]) }
                    return final
                }
            default: break
            }
            // /r/<id>/…: a session's own media and controls, only with that session's key.
            let segs = path.split(separator: "/").map(String.init)
            guard segs.count >= 3, segs[0] == "r", let id = Int(segs[1]), var s = self.sessions[id], q["k"] == s.key
            else { return self.reply(c, 403, "text/plain", Data("forbidden".utf8)) }
            s.seen = Date()
            self.sessions[id] = s
            let e = s.engine
            switch segs[2...].joined(separator: "/") {
            case "live.m3u8":
                let msn = q["_HLS_msn"].flatMap(Int.init), part = q["_HLS_part"].flatMap(Int.init)
                // A new session's first playlist waits for a cold station (up to 15 s), so the page can start at once.
                self.hold(for: msn == nil ? 15 : 3) { final in
                    guard final || msn == nil || e.has(msn: msn!, part: part) else { return false }
                    let first = e.playlist(key: s.key)   // a new session's first parts are still coming
                    guard final || first != nil else { return false }
                    if let p = e.playlist(key: s.key, lead: q["lead"].flatMap(Double.init).map { min(max($0, 0.3), 6) } ?? 0.6) { self.reply(c, 200, "application/vnd.apple.mpegurl", Data(p.utf8)) }
                    else { self.reply(c, 404, "text/plain", Data()) }
                    return true
                }
            case let p where p.hasPrefix("part/"):
                let n = p.dropFirst(5).replacingOccurrences(of: ".m4s", with: "").split(separator: ".").compactMap { Int($0) }
                guard n.count == 2 else { return self.reply(c, 404, "text/plain", Data()) }
                self.hold { final in
                    if let d = e.part(n[0], n[1]) { self.reply(c, 200, "video/iso.segment", d); return true }
                    if final { self.reply(c, 404, "text/plain", Data()) }
                    return final
                }
            case let p where p.hasPrefix("init/"):
                guard let n = Int(p.dropFirst(5).replacingOccurrences(of: ".mp4", with: "")), let d = e.initSegment(n) else { return self.reply(c, 404, "text/plain", Data()) }
                self.reply(c, 200, "video/mp4", d)
            case "view":   // the page's usable area in device pixels, after it held still for 250 ms
                guard let w = Double(q["w"] ?? ""), let h = Double(q["h"] ?? ""), w >= 64, h >= 64, w <= 8192, h <= 8192 else { return self.reply(c, 400, "text/plain", Data()) }
                e.setArea(CGSize(width: w, height: h))
                self.json(c, ["ok": true])
            case "set":
                let b = q["b"] ?? ""
                guard b == "auto" || b == "screen" || TVBezel.Family(rawValue: b) != nil else { return self.reply(c, 400, "text/plain", Data()) }
                e.setChoice(b)
                self.json(c, ["ok": true])
            case "tune":
                let r = e.step(Int(q["d"] ?? "1") ?? 1)
                self.json(c, ["id": r.id, "name": r.name])
            case "station":
                guard let i = Int(q["i"] ?? ""), e.channels.indices.contains(i) else { return self.reply(c, 400, "text/plain", Data()) }
                let r = e.tune(i, reason: "switch")
                self.json(c, ["id": r.id, "name": r.name])
            case "picture":   // shader by name, intensity 0 to 1
                if let n = q["shader"], Self.shaders.contains(n) { e.setShader(n) }
                if let v = Float(q["intensity"] ?? ""), (0...1).contains(v) { e.setIntensity(v) }
                self.json(c, ["ok": true])
            case "visuals":   // next, a profile, auto or lock, and music pictures on a video station
                if q["next"] != nil { e.nextVisual() }
                if let i = q["i"].flatMap(Int.init), TVCastVisualizer.profiles.indices.contains(i) { e.showVisual(i) }
                if let a = q["auto"] { e.setVisualAuto(a == "1") }
                if let o = q["video"] { e.setVisualsOnVideo(o == "1") }
                self.json(c, ["ok": true])
            case "volume":
                guard let v = Float(q["v"] ?? ""), (0...1).contains(v) else { return self.reply(c, 400, "text/plain", Data()) }
                e.setVolume(v)
                self.json(c, ["ok": true])
            case "setup":   // what the page's lists offer
                self.json(c, ["stations": e.channels.map(\.name), "visuals": TVCastVisualizer.profiles.map(\.name), "shaders": Self.shaders.map { id in [id, id == "off" ? "Off" : PresetRegistry.availablePresets.first { $0.id == id }?.displayName ?? id] }])
            case "status":
                let ms = { (d: Date?) -> Any in d.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull() }
                self.json(c, ["name": s.name, "current": e.current, "station": e.wantedIndex, "status": e.status, "shader": e.shader, "intensity": e.intensity,
                              "volume": e.volume, "sources": TVCastSource.count, "now": ms(Date()), "visual": e.visualName ?? NSNull(), "visualAuto": e.visualAuto, "visualsOnVideo": e.visualsOnVideo, "look": e.look, "isRadio": e.channels[e.wantedIndex].isRadio,
                              "size": "\(Int(e.layout.size.width)) × \(Int(e.layout.size.height))", "videoHeight": e.videoHeight,
                              "switches": e.recentSwitches().map { ["id": $0.id, "name": $0.name, "req": ms($0.requested), "first": ms($0.firstPicture)] }])
            case let p where p.hasPrefix("seg/"):
                if let n = Int(p.dropFirst(4).replacingOccurrences(of: ".m4s", with: "")), let d = e.segment(n) {
                    self.reply(c, 200, "video/iso.segment", d)
                } else { self.reply(c, 404, "text/plain", Data()) }
            default: self.reply(c, 404, "text/plain", Data())
            }
        }
    }

    private func json(_ c: NWConnection, _ o: Any) {
        reply(c, 200, "application/json", (try? JSONSerialization.data(withJSONObject: o)) ?? Data())
    }

    private func reply(_ c: NWConnection, _ code: Int, _ type: String, _ body: Data) {
        let head = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
        c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
    }

    /// The Mac's IPv4 address in the LAN, for the address the iPad opens.
    private static func lanAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let a = p.pointee
            guard let sa = a.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), String(cString: a.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: host) }
        }
        return nil
    }

    // MARK: Panel

    /// A new one-time invitation, shown as QR code and address for two minutes.
    @objc private func connectDevice() {
        let token = Self.randomKey(), until = Date().addingTimeInterval(120)
        queue.sync { invites[token] = until }
        let url = "http://\(Self.lanAddress() ?? "localhost"):\(port)/#i=\(token)"
        NSLog("[TVCast] open %@", url)
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(url.utf8)
        guard let qr = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
              let cg = CIContext().createCGImage(qr, from: qr.extent) else { return }
        qrImage?.image = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        qrImage?.isHidden = false
        qrUntil = until
    }

    @objc private func stopAll() {
        queue.async { [self] in sessions.keys.forEach { end($0, "by Stop All") } }
    }

    private func answer(_ id: Int, allow: Bool) {
        guard var r = requests[id], r.session == nil else { return }
        if allow, let s = try? join(name: r.name) { r.session = s.id } else { r.denied = true }
        requests[id] = r
        answerWaiting()
    }

    private func showPanel() {
        let image = NSImageView()
        image.isHidden = true
        let label = NSTextField(wrappingLabelWithString: "")
        let rows = NSStackView()
        rows.orientation = .vertical
        rows.alignment = .leading
        let connect = NSButton(title: "Connect Device", target: self, action: #selector(connectDevice))
        let stop = NSButton(title: "Stop All", target: self, action: #selector(stopAll))
        let stack = NSStackView(views: [image, label, rows, NSStackView(views: [connect, stop])])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 400), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        p.title = "RetroMac TV"
        p.contentView = stack
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false   // a panel hides with its app in the background, and RetroMac rarely is in front
        p.center()
        p.orderFrontRegardless()
        panel = p
        self.rows = rows
        qrImage = image
        qrText = label
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshRows() }
    }

    /// One row per waiting browser (code, Allow, Deny) and per device (station, shader, set and
    /// state, ‹ › to switch it from the Mac, Disconnect), refreshed every second.
    private func refreshRows() {
        guard let rows else { return }
        let left = qrUntil.timeIntervalSinceNow
        qrImage?.isHidden = left <= 0
        qrText?.stringValue = left > 0 ? "Scannen (gleiches WLAN), noch \(Int(left)) s · http://\(Self.lanAddress() ?? "?"):\(port)\nUnverschlüsselt: nur im eigenen Netz." : "Connect Device für ein weiteres Gerät."
        let theme = ThemeManager.shared.activeTheme?.stableID
        let (list, waiting) = queue.sync {
            themeID = theme
            sessions.values.forEach { $0.engine.setTheme(theme) }   // Auto follows the Mac's theme, a fixed front stays
            return (sessions.values.sorted { $0.id < $1.id }, requests.values.filter { $0.session == nil && !$0.denied }.sorted { $0.id < $1.id })
        }
        let ids = Set(list.map(\.id) + waiting.map { -$0.id })
        if ids != Set(labels.keys) {
            rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            labels.removeAll()
            for r in waiting {
                let text = NSTextField(labelWithString: "\(r.name) möchte zusehen · Code \(r.code)")
                let allow = NSButton(title: "Allow", target: self, action: #selector(allowFromMac(_:)))
                allow.tag = r.id
                allow.keyEquivalent = "\r"
                let deny = NSButton(title: "Deny", target: self, action: #selector(denyFromMac(_:)))
                deny.tag = r.id
                rows.addArrangedSubview(NSStackView(views: [text, allow, deny]))
                labels[-r.id] = text
            }
            for s in list {
                let text = NSTextField(labelWithString: "")
                text.font = .systemFont(ofSize: 11)
                let back = NSButton(title: "‹", target: self, action: #selector(stepFromMac(_:)))
                back.tag = -s.id
                let next = NSButton(title: "›", target: self, action: #selector(stepFromMac(_:)))
                next.tag = s.id
                let off = NSButton(title: "Disconnect", target: self, action: #selector(disconnectFromMac(_:)))
                off.tag = s.id
                rows.addArrangedSubview(NSStackView(views: [back, next, text, off]))
                labels[s.id] = text
            }
        }
        for s in list { labels[s.id]?.stringValue = "\(s.name) · \(s.engine.current) · \(s.engine.shader) · \(s.engine.look) · \(s.engine.status)" }
    }

    @objc private func stepFromMac(_ sender: NSButton) {
        let id = abs(sender.tag), d = sender.tag < 0 ? -1 : 1
        queue.async { [weak self] in self?.sessions[id]?.engine.step(d) }
    }
    @objc private func allowFromMac(_ sender: NSButton) { let id = sender.tag; queue.async { [weak self] in self?.answer(id, allow: true) } }
    @objc private func denyFromMac(_ sender: NSButton) { let id = sender.tag; queue.async { [weak self] in self?.answer(id, allow: false) } }
    @objc private func disconnectFromMac(_ sender: NSButton) { let id = sender.tag; queue.async { [weak self] in self?.end(id, "by the Mac") } }

    // MARK: Page

    /// The receiver: it joins once per tab (the session survives a reload), plays its own stream
    /// in Safari's player, switches station and shader, and measures the switch from the tap
    /// until the shown picture's time (PROGRAM-DATE-TIME) passes the new station's first picture.
    private static let page = """
    <!doctype html><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover">
    <meta name=apple-mobile-web-app-capable content=yes><meta name=mobile-web-app-capable content=yes><title>RetroMac TV</title>
    <style>html,body{margin:0;height:100%;background:#000;color:#ddd;font:16px -apple-system,sans-serif;overflow:hidden;-webkit-user-select:none;user-select:none}
    #stage{position:fixed;left:env(safe-area-inset-left);right:env(safe-area-inset-right);top:env(safe-area-inset-top);bottom:env(safe-area-inset-bottom)}
    video{width:100%;height:100%;object-fit:contain;background:#000;display:block;pointer-events:none}
    #bar{position:fixed;left:env(safe-area-inset-left);right:env(safe-area-inset-right);bottom:env(safe-area-inset-bottom);display:flex;flex-wrap:wrap;gap:8px;padding:8px;
     align-items:center;justify-content:center;background:rgba(20,20,22,.82);-webkit-backdrop-filter:blur(12px);backdrop-filter:blur(12px);transition:opacity .3s}
    #bar.off,#sheet.off,#vsheet.off,#osd.off{opacity:0;pointer-events:none}#vn{font-size:13px;color:#9cf}
    #vsheet{position:fixed;left:12px;bottom:calc(env(safe-area-inset-bottom) + 130px);background:rgba(28,28,30,.95);border-radius:12px;padding:12px;display:grid;gap:8px;transition:opacity .3s}
    button.on{background:#2a6}
    button,select{font:inherit;font-size:17px;color:#eee;background:#333;border:0;border-radius:8px;min-width:44px;min-height:44px;padding:0 12px}
    #st{max-width:46vw;font-weight:600}input[type=range]{width:120px;min-height:44px}
    @media (orientation:portrait){#st{flex-basis:100%;max-width:none}}
    #sheet{position:fixed;right:12px;bottom:calc(env(safe-area-inset-bottom) + 130px);background:rgba(28,28,30,.95);border-radius:12px;padding:12px;display:grid;gap:8px;transition:opacity .3s}
    #osd{position:fixed;top:calc(env(safe-area-inset-top) + 12px);left:calc(env(safe-area-inset-left) + 12px);background:rgba(0,0,0,.6);padding:8px 12px;border-radius:8px;transition:opacity .3s}
    #gate{position:fixed;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:20px;background:#000;text-align:center;padding:24px;white-space:pre-line;font-size:20px}
    #gate.off{display:none}#gate button{font-size:22px;padding:0 28px;min-height:56px;background:#2a6;color:#fff}#code{font:600 44px ui-monospace,monospace;letter-spacing:6px}
    #info{position:fixed;top:env(safe-area-inset-top);right:env(safe-area-inset-right);font:11px ui-monospace,monospace;color:#7a7;padding:4px 8px;white-space:pre;text-align:right}</style>
    <div id=stage><video id=v playsinline muted autoplay disableRemotePlayback></video></div>
    <div id=osd class=off></div><div id=info></div>
    <div id=gate><div id=gtext>Verbinde…</div><div id=code></div><button id=watch hidden>Tap to watch</button></div>
    <div id=bar><button id=prev aria-label="Voriger Sender">‹</button><select id=st aria-label=Sender></select><button id=next aria-label="Nächster Sender">›</button><span id=vn></span>
    <button id=vis aria-label=Visuals>〰</button><button id=nv aria-label="Nächstes Visual" hidden>⏭</button>
    <button id=pic>Shader</button><select id=tv aria-label=TV><option value=auto>TV: Auto</option><option>Compact</option><option>Platinum</option><option>Aqua</option>
    <option>Aluminium</option><option>Micro</option><option>Multiscan</option><option>Graphite</option><option>Silver</option><option>Living Room</option><option>Pocket</option>
    <option value=screen>Screen Only</option></select><button id=pp aria-label="Pause">⏸</button><button id=mute aria-label="Ton an">🔇</button>
    <input id=vol type=range min=0 max=1 step=0.05 value=1 aria-label=Lautstärke><button id=fs aria-label=Vollbild>⛶</button></div>
    <div id=vsheet class=off><label>Visual <select id=vsel></select></label><div><button id=vauto>Auto</button> <button id=vlock>Lock</button></div>
    <label id=vvid><input type=checkbox id=vvc> Musikbild statt Video</label></div>
    <div id=sheet class=off><label>Shader <select id=sh></select></label><label>Intensität <input id=inten type=range min=0 max=1 step=0.05></label></div>
    <script>
    // The invitation sits in the fragment, which never reaches a server log; it leaves the history at once (Lastenheft 67, 7).
    const inv=new URLSearchParams(location.hash.slice(1)).get('i');if(location.hash)history.replaceState(null,'',location.pathname);
    let s=JSON.parse(sessionStorage.getItem('tv')||'null');let pend=null,sw='',lastTouch=Date.now(),busy=0,lastSet='auto',soundAsked=false;
    function gate(t,c){gtext.textContent=t;code.textContent=c||'';watch.hidden=true;document.getElementById('gate').className='';v.pause();}
    const q=p=>'r/'+s.id+'/'+p+(p.includes('?')?'&':'?')+'k='+s.key;const post=p=>fetch(q(p),{method:'POST'});
    async function start(){
     if(!s){if(!inv)return gate('Am Mac „Connect Device“ wählen und den QR-Code scannen.');
      const r=await fetch('pair?i='+inv+(navigator.maxTouchPoints>1?'&touch=1':''),{method:'POST'});
      if(!r.ok)return gate('Diese Einladung ist abgelaufen oder schon benutzt.\\nAm Mac „Connect Device“ wählen und neu scannen.');
      const p=await r.json();gate('Verbinde '+p.name+'…');
      for(;;){const w=await fetch('pair/wait?r='+p.request+'&p='+p.poll);if(!w.ok)return gate('Der Mac hat die Verbindung abgelehnt.');const j=await w.json();if(!j.pending){s=j;break}}
      sessionStorage.setItem('tv',JSON.stringify(s));}
     const u=await (await fetch(q('setup'))).json();st.innerHTML=u.stations.map((n,i)=>'<option value='+i+'>'+n.replace(/</g,'&lt;')+'</option>').join('');
     sh.innerHTML=u.shaders.map(x=>'<option value="'+x[0]+'">'+x[1]+'</option>').join('');
     vsel.innerHTML=u.visuals.map((n,i)=>'<option value='+i+'>'+n+'</option>').join('');layout();
     // Straight to the picture. Safari allows sound only after a touch: it starts muted, the first tap turns sound on.
     document.getElementById('gate').className='off';v.muted=true;mute.textContent='🔇';osd.textContent='Tippen für Ton';osd.className='';
     v.src=q('live.m3u8');v.play().catch(()=>{gate(s.name+' ist verbunden.');watch.hidden=false;});}
    // One tap for picture and sound; if Safari still refuses, the button stays (Lastenheft 67, 2).
    // Feedback at once: the gate goes, "Lade…" shows until the first picture plays; a refusal or a broken stream says so.
    watch.onclick=()=>{document.getElementById('gate').className='off';osd.textContent='Lade…';osd.className='';v.muted=false;mute.textContent='🔊';
     v.src=q('live.m3u8');v.play().then(()=>touch()).catch(e=>{gate('Safari hat die Wiedergabe nicht gestartet ('+e.name+').');watch.hidden=false;});};
    v.addEventListener('playing',()=>{if(!pend)osd.className='off'});
    v.addEventListener('error',()=>{if(!s)return;gate('Der Stream lädt nicht (Fehler '+(v.error?v.error.code:'?')+').');watch.hidden=false;});
    function live(){v.src=q('live.m3u8');v.play().catch(()=>{watch.hidden=false;document.getElementById('gate').className=''});pp.textContent='⏸';}
    // Bar: a tap shows it, it hides 3 s after the last use or the new station's first picture, whichever is later (P19).
    function touch(){lastTouch=Date.now();bar.classList.remove('off');info.classList.remove('off');}
    setInterval(()=>{const open=!sheet.classList.contains('off')||!vsheet.classList.contains('off')||bar.contains(document.activeElement)&&document.activeElement.tagName=='SELECT';
     if(!open&&!pend&&Date.now()-lastTouch>3000){bar.classList.add('off');info.classList.add('off');sheet.classList.add('off');vsheet.classList.add('off');}},200);
    bar.addEventListener('pointerdown',touch);sheet.addEventListener('pointerdown',touch);vsheet.addEventListener('pointerdown',touch);bar.addEventListener('change',touch);
    // One tap shows the bar, two taps take the set off or put it back; never both (Lastenheft 67, 2).
    let tapT=null;stage.addEventListener('click',()=>{if(v.muted&&!soundAsked){soundAsked=true;v.muted=false;mute.textContent='🔊';v.play();osd.className='off';touch();return}
     if(tapT){clearTimeout(tapT);tapT=null;const b=tv.value=='screen'?lastSet:'screen';if(tv.value!='screen')lastSet=tv.value;tv.value=b;post('set?b='+encodeURIComponent(b));return}
     tapT=setTimeout(()=>{tapT=null;bar.classList.contains('off')?touch():(lastTouch=0)},260);});
    // The usable area in device pixels, after 250 ms of stillness; in portrait the bar keeps its room.
    let last='',rt=null;function layout(){stage.style.bottom=innerHeight>innerWidth?'calc(env(safe-area-inset-bottom) + '+bar.offsetHeight+'px)':'env(safe-area-inset-bottom)';
     clearTimeout(rt);rt=setTimeout(()=>{if(!s)return;const r=stage.getBoundingClientRect(),d=devicePixelRatio||1,w=Math.round(r.width*d),h=Math.round(r.height*d);
     if(w+'x'+h==last)return;last=w+'x'+h;post('view?w='+w+'&h='+h);},250);}
    addEventListener('resize',layout);document.addEventListener('fullscreenchange',layout);document.addEventListener('webkitfullscreenchange',layout);
    function tuned(j){pend={t:Date.now(),id:j.id};osd.textContent=j.name+' · Tuning…';osd.className='';if(v.paused)live();}
    prev.onclick=async()=>tuned(await (await post('tune?d=-1')).json());next.onclick=async()=>tuned(await (await post('tune?d=1')).json());
    st.onchange=async()=>{busy=Date.now();tuned(await (await post('station?i='+st.value)).json());};
    pic.onclick=()=>{sheet.classList.toggle('off');vsheet.classList.add('off');};
    vis.onclick=()=>{vsheet.classList.toggle('off');sheet.classList.add('off');};
    nv.onclick=()=>{busy=Date.now();post('visuals?next=1');};   // only the picture changes, the station keeps playing
    vsel.onchange=()=>{busy=Date.now();post('visuals?i='+vsel.value);};
    vauto.onclick=()=>{busy=Date.now();post('visuals?auto=1');vauto.className='on';vlock.className='';};
    vlock.onclick=()=>{busy=Date.now();post('visuals?auto=0');vlock.className='on';vauto.className='';};
    vvc.onchange=()=>{busy=Date.now();post('visuals?video='+(vvc.checked?1:0));};
    sh.onchange=()=>{busy=Date.now();post('picture?shader='+sh.value);sheet.classList.add('off');};   // a choice closes the sheetinten.oninput=()=>{busy=Date.now();post('picture?intensity='+inten.value);};
    tv.onchange=()=>{busy=Date.now();post('set?b='+encodeURIComponent(tv.value));};
    vol.oninput=()=>{busy=Date.now();post('volume?v='+vol.value);if(v.muted){v.muted=false;mute.textContent='🔊';v.play();}};
    mute.onclick=()=>{v.muted=!v.muted;mute.textContent=v.muted?'🔇':'🔊';mute.setAttribute('aria-label',v.muted?'Ton an':'Ton aus');v.play();};
    pp.onclick=()=>{if(v.paused){live()}else{v.pause();pp.textContent='▶';}};   // back to the live edge, not to the paused second
    fs.onclick=()=>{const d=document,e=d.documentElement;if(d.fullscreenElement||d.webkitFullscreenElement){(d.exitFullscreen||d.webkitExitFullscreen).call(d);return}
     if(e.requestFullscreen&&d.fullscreenEnabled)e.requestFullscreen();else if(e.webkitRequestFullscreen&&d.webkitFullscreenEnabled)e.webkitRequestFullscreen();
     else if(v.webkitEnterFullscreen)v.webkitEnterFullscreen();};   // iPhone: only the video itself goes full screen, the set is part of it
    setInterval(async()=>{if(!s)return;try{const r=await fetch(q('status'));if(r.status==403){sessionStorage.removeItem('tv');s=null;v.removeAttribute('src');gate('Die Verbindung wurde am Mac beendet.\\nFür eine neue: „Connect Device“ am Mac.');return}const j=await r.json();
     if(Date.now()-busy>1500){if(document.activeElement!=st)st.value=j.station;if(document.activeElement!=sh)sh.value=j.shader;inten.value=j.intensity;vol.value=j.volume;
      if(j.visual!=null&&document.activeElement!=vsel)vsel.value=vsel.options[[...vsel.options].findIndex(o=>o.text==j.visual)]?.value??0;
      vauto.className=j.visualAuto?'on':'';vlock.className=j.visualAuto?'':'on';vvc.checked=j.visualsOnVideo;}
     {nv.hidden=j.visual==null;vn.textContent=j.visual?'Visual: '+j.visual:'';vvid.hidden=j.isRadio;if(document.activeElement!=tv)tv.value=j.look.startsWith('Auto')?'auto':j.look=='Screen Only'?'screen':j.look.split(' · ')[0];}
     const sd=v.getStartDate?v.getStartDate().getTime():NaN,shown=sd+v.currentTime*1000;
     if(pend){const w=j.switches.find(x=>x.id==pend.id);if(w&&w.first&&shown>=w.first){sw=w.name+': '+((Date.now()-pend.t)/1000).toFixed(1)+' s bis zum Bild';pend=null;osd.className='off';lastTouch=Math.max(lastTouch,Date.now()-0);}}
     info.textContent=j.name+' · '+j.look+' · '+j.size+' · Bildhöhe '+j.videoHeight+(isNaN(shown)?'':' · Abstand '+((j.now-shown)/1000).toFixed(1)+' s')+(sw?'\\n'+sw:'');}catch(e){}},500);
    start();
    </script>
    """
}
#endif
