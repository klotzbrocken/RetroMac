#if DEBUG
import AppKit
import CoreImage.CIFilterBuiltins
import Network

/// The feasibility proof's receiver side (Lastenheft 67, 6 to 8): a small HTTP server in the LAN.
/// The QR code carries only an invitation; every browser that opens it joins as its own
/// session with its own key and its own TVCastEngine (station, shader, output), and can steer
/// only itself. The Mac's panel lists every session and switches each one. A session ends
/// 60 seconds after its last request. Each page reports its usable area and picks its set
/// (Auto by the Mac's theme, one of the ten fronts, or Screen Only); the Mac composes it.
/// The fronts come from RETROMAC_TV_BEZELS, by default Lastenheft 67's own folder.
/// Started only by RETROMAC_TV_PROOF in debug builds.
///
/// shortcut: HTTP without TLS, no confirmation on the Mac and no PIN, one source and encoder
/// per session even for the same station; the product needs sections 7 and 10.1.
final class TVCastServer: NSObject {
    private static var shared: TVCastServer?
    /// Shaders a receiver steps through; the first that loads wins.
    static let shaders = ["crt-damage", "trinitron-tv", "crt-lottes", "crt-geom", "pvm-20l4", "vhs", "ntsc"]

    struct Session { let id: Int; let key: String; let name: String; let engine: TVCastEngine; var seen: Date }

    private let invite = TVCastServer.randomKey()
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
            let url = "http://\(Self.lanAddress() ?? "localhost"):\(port)/?k=\(self.invite)"
            NSLog("[TVCast] open %@", url)
            DispatchQueue.main.async { self.showPanel(url) }
        }
        l.start(queue: queue)
        listener = l
        let sweep = DispatchSource.makeTimerSource(queue: queue)
        sweep.schedule(deadline: .now() + 10, repeating: 10)
        sweep.setEventHandler { [weak self] in self?.endIdleSessions() }
        sweep.resume()
        self.sweep = sweep
    }
    private var sweep: DispatchSourceTimer?

    private func endIdleSessions() {
        for s in sessions.values where Date().timeIntervalSince(s.seen) > 60 {
            s.engine.stop()
            sessions[s.id] = nil
            NSLog("[TVCast] %@ ended after 60 s without requests", s.name)
        }
    }

    // MARK: Sessions

    /// `touch`: the page's own word that a "Macintosh" has a touch screen, as iPadOS Safari calls itself a Mac.
    private func join(userAgent: String, touch: Bool) throws -> Session {
        let kind = userAgent.contains("iPad") || (userAgent.contains("Macintosh") && touch) ? "iPad"
            : userAgent.contains("iPhone") ? "iPhone" : "Browser"
        let id = nextID
        nextID += 1
        let n = sessions.values.filter { $0.name.hasPrefix(kind) }.count + 1
        let engine = try makeEngine()
        let s = Session(id: id, key: Self.randomKey(), name: n == 1 ? kind : "\(kind) \(n)", engine: engine, seen: Date())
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
            if path == "/" || path == "/join" {
                guard q["k"] == self.invite else { return self.reply(c, 403, "text/plain", Data("forbidden".utf8)) }
                if path == "/" { return self.reply(c, 200, "text/html; charset=utf-8", Data(Self.page.utf8)) }
                let ua = lines.first { $0.lowercased().hasPrefix("user-agent:") } ?? ""
                do {
                    let s = try self.join(userAgent: ua, touch: q["touch"] == "1")
                    self.json(c, ["id": s.id, "key": s.key, "name": s.name])
                } catch { self.reply(c, 503, "text/plain", Data("\(error)".utf8)) }
                return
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
                guard let p = e.playlist(key: s.key) else { return self.reply(c, 404, "text/plain", Data()) }
                self.reply(c, 200, "application/vnd.apple.mpegurl", Data(p.utf8))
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
            case "shader":
                e.stepShader(Int(q["d"] ?? "1") ?? 1, in: Self.shaders)
                self.json(c, ["ok": true])
            case "status":
                let ms = { (d: Date?) -> Any in d.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull() }
                self.json(c, ["name": s.name, "current": e.current, "status": e.status, "shader": e.shader, "now": ms(Date()), "look": e.look,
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

    private func showPanel(_ url: String) {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(url.utf8)
        guard let qr = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
              let cg = CIContext().createCGImage(qr, from: qr.extent) else { return }
        let image = NSImageView(image: NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2)))
        let label = NSTextField(wrappingLabelWithString: "RetroMac TV · Machbarkeitsnachweis\nJedes Gerät scannt selbst (gleiches WLAN).")
        let rows = NSStackView()
        rows.orientation = .vertical
        rows.alignment = .leading
        let stack = NSStackView(views: [image, label, rows])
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
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshRows() }
    }

    /// One row per device with its station, shader and state, and ‹ › to switch it from the Mac.
    private func refreshRows() {
        guard let rows else { return }
        let theme = ThemeManager.shared.activeTheme?.stableID
        let list = queue.sync {
            themeID = theme
            sessions.values.forEach { $0.engine.setTheme(theme) }   // Auto follows the Mac's theme, a fixed front stays
            return sessions.values.sorted { $0.id < $1.id }
        }
        if Set(list.map(\.id)) != Set(labels.keys) {
            rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            labels.removeAll()
            for s in list {
                let text = NSTextField(labelWithString: "")
                text.font = .systemFont(ofSize: 11)
                let back = NSButton(title: "‹", target: self, action: #selector(stepFromMac(_:)))
                back.tag = -s.id
                let next = NSButton(title: "›", target: self, action: #selector(stepFromMac(_:)))
                next.tag = s.id
                rows.addArrangedSubview(NSStackView(views: [back, next, text]))
                labels[s.id] = text
            }
        }
        for s in list { labels[s.id]?.stringValue = "\(s.name) · \(s.engine.current) · \(s.engine.shader) · \(s.engine.look) · \(s.engine.status)" }
    }

    @objc private func stepFromMac(_ sender: NSButton) {
        let id = abs(sender.tag), d = sender.tag < 0 ? -1 : 1
        queue.async { [weak self] in self?.sessions[id]?.engine.step(d) }
    }

    // MARK: Page

    /// The receiver: it joins once per tab (the session survives a reload), plays its own stream
    /// in Safari's player, switches station and shader, and measures the switch from the tap
    /// until the shown picture's time (PROGRAM-DATE-TIME) passes the new station's first picture.
    private static let page = """
    <!doctype html><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover"><title>RetroMac TV</title>
    <style>html,body{margin:0;height:100%;background:#000;color:#ccc;font:16px -apple-system,sans-serif;overflow:hidden}
    #stage{position:fixed;left:env(safe-area-inset-left);right:env(safe-area-inset-right);top:env(safe-area-inset-top);bottom:calc(env(safe-area-inset-bottom) + 64px)}
    video{width:100%;height:100%;object-fit:contain;background:#000;display:block}
    #bar{position:fixed;left:env(safe-area-inset-left);right:env(safe-area-inset-right);bottom:env(safe-area-inset-bottom);height:64px;display:flex;gap:10px;padding:0 10px;align-items:center;overflow-x:auto}
    button,select{font-size:18px;min-width:44px;min-height:44px;padding:4px 14px}#name{flex:1;font-size:13px;min-width:120px}#log{position:fixed;top:0;left:0;white-space:pre;font:12px ui-monospace,monospace;color:#8a8}</style>
    <div id=stage><video id=v playsinline></video></div>
    <div id=bar><button id=prev aria-label="Voriger Sender">‹</button><button id=next aria-label="Nächster Sender">›</button><span id=name>…</span>
    <button id=sh>Shader</button><select id=tv aria-label="TV"><option value=auto>TV: Auto</option>
    <option>Compact</option><option>Platinum</option><option>Aqua</option><option>Aluminium</option><option>Micro</option><option>Multiscan</option>
    <option>Graphite</option><option>Silver</option><option>Living Room</option><option>Pocket</option><option value=screen>Screen Only</option></select>
    <button id=snd aria-label="Ton">🔈</button></div>
    <div id=log></div>
    <script>
    const k=new URLSearchParams(location.search).get('k');const v=document.getElementById('v');let s=JSON.parse(sessionStorage.getItem('tv-'+k)||'null');let pend=null,sw='';
    const q=p=>'r/'+s.id+'/'+p+(p.includes('?')?'&':'?')+'k='+s.key;
    async function start(){if(!s){const r=await fetch('join?k='+k+(navigator.maxTouchPoints>1?'&touch=1':''),{method:'POST'});if(!r.ok){name.textContent='Kein Zugang';return}s=await r.json();sessionStorage.setItem('tv-'+k,JSON.stringify(s));}
     report(true);v.src=q('live.m3u8');v.muted=true;v.play().catch(()=>{});}
    // The usable area in device pixels; only a size that held still for 250 ms counts (Lastenheft 67, 12.2).
    let last='',timer=null;function report(now){clearTimeout(timer);timer=setTimeout(()=>{if(!s)return;const r=stage.getBoundingClientRect(),d=devicePixelRatio||1;
     const a=Math.round(r.width*d)+'x'+Math.round(r.height*d);if(a==last)return;last=a;fetch(q('view?w='+Math.round(r.width*d)+'&h='+Math.round(r.height*d)),{method:'POST'});},now?0:250);}
    addEventListener('resize',()=>report());
    async function tune(d){const t=Date.now();const j=await (await fetch(q('tune?d='+d),{method:'POST'})).json();pend={t,id:j.id};v.play();}
    prev.onclick=()=>tune(-1);next.onclick=()=>tune(1);sh.onclick=()=>fetch(q('shader?d=1'),{method:'POST'});
    tv.onchange=()=>fetch(q('set?b='+encodeURIComponent(tv.value)),{method:'POST'});
    snd.onclick=()=>{v.muted=!v.muted;snd.textContent=v.muted?'🔈':'🔊';v.play();};
    setInterval(async()=>{if(!s)return;try{const r=await fetch(q('status'));if(r.status==403){sessionStorage.removeItem('tv-'+k);s=null;start();return}const j=await r.json();
     name.textContent=j.current+' · '+j.look+' · '+j.shader;
     const sd=v.getStartDate?v.getStartDate().getTime():NaN;const shown=sd+v.currentTime*1000;
     let info=j.name+' · '+j.size+' · Bildhöhe '+j.videoHeight+' · '+j.status;if(!isNaN(shown))info+=' · Abstand '+((j.now-shown)/1000).toFixed(1)+' s';
     if(pend){const w=j.switches.find(x=>x.id==pend.id);if(w&&w.first&&shown>=w.first){sw=w.name+': '+((Date.now()-pend.t)/1000).toFixed(1)+' s bis zum Bild';pend=null;}}
     log.textContent=info+(sw?'\\n'+sw:'');}catch(e){}},500);
    start();
    </script>
    """
}
#endif
