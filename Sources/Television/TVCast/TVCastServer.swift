#if DEBUG
import AppKit
import CoreImage.CIFilterBuiltins
import Network

/// The feasibility proof's receiver side (Lastenheft 67, 6 to 8): a small HTTP server in the LAN.
/// The QR code carries only an invitation; every browser that opens it joins as its own
/// session with its own key and its own TVCastEngine (station, shader, output), and can steer
/// only itself. The Mac's panel lists every session and switches each one. A session ends
/// 60 seconds after its last request. Started only by RETROMAC_TV_PROOF in debug builds.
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
        let server = TVCastServer {
            let e = try TVCastEngine(channels: channels, start: start, preset: preset)
            e.projectMLibrary = env["RETROMAC_PROJECTM_LIB"]
            return e
        }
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

    private func join(userAgent: String) throws -> Session {
        let kind = userAgent.contains("iPad") || (userAgent.contains("Macintosh") && userAgent.contains("Mobile")) ? "iPad"
            : userAgent.contains("iPhone") ? "iPhone" : "Browser"
        let id = nextID
        nextID += 1
        let n = sessions.values.filter { $0.name.hasPrefix(kind) }.count + 1
        let engine = try makeEngine()
        let s = Session(id: id, key: Self.randomKey(), name: n == 1 ? kind : "\(kind) \(n)", engine: engine, seen: Date())
        engine.log = { NSLog("[TVCast] %@: %@", s.name, $0) }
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
                    let s = try self.join(userAgent: ua)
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
            case "init.mp4":
                guard let d = e.initSegment else { return self.reply(c, 404, "text/plain", Data()) }
                self.reply(c, 200, "video/mp4", d)
            case "tune":
                let r = e.step(Int(q["d"] ?? "1") ?? 1)
                self.json(c, ["id": r.id, "name": r.name])
            case "shader":
                e.stepShader(Int(q["d"] ?? "1") ?? 1, in: Self.shaders)
                self.json(c, ["ok": true])
            case "status":
                let ms = { (d: Date?) -> Any in d.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull() }
                self.json(c, ["name": s.name, "current": e.current, "status": e.status, "shader": e.shader, "now": ms(Date()),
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
        let list = queue.sync { sessions.values.sorted { $0.id < $1.id } }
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
        for s in list { labels[s.id]?.stringValue = "\(s.name) · \(s.engine.current) · \(s.engine.shader) · \(s.engine.status)" }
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
    <!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>RetroMac TV</title>
    <style>body{margin:0;background:#000;color:#ccc;font:16px -apple-system,sans-serif}video{width:100vw;max-height:72vh;background:#000}
    #bar{display:flex;flex-wrap:wrap;gap:12px;padding:12px;align-items:center}button{font-size:24px;min-width:44px;min-height:44px;padding:4px 20px}#log{white-space:pre;font:13px ui-monospace,monospace;padding:0 12px}</style>
    <video id=v playsinline controls></video>
    <div id=bar><button id=prev>‹</button><span id=name>…</span><button id=next>›</button><button id=sh>Shader</button><span id=lat></span></div>
    <div id=log></div>
    <script>
    const k=new URLSearchParams(location.search).get('k');const v=document.getElementById('v');let s=JSON.parse(sessionStorage.getItem('tv-'+k)||'null');let pend=null;
    async function start(){if(!s){const r=await fetch('join?k='+k,{method:'POST'});if(!r.ok){name.textContent='Kein Zugang';return}s=await r.json();sessionStorage.setItem('tv-'+k,JSON.stringify(s));}
     v.src='r/'+s.id+'/live.m3u8?k='+s.key;}
    const q=p=>'r/'+s.id+'/'+p+(p.includes('?')?'&':'?')+'k='+s.key;
    async function tune(d){const t=Date.now();const j=await (await fetch(q('tune?d='+d),{method:'POST'})).json();pend={t,id:j.id};v.play();}
    prev.onclick=()=>tune(-1);next.onclick=()=>tune(1);sh.onclick=()=>fetch(q('shader?d=1'),{method:'POST'});
    setInterval(async()=>{if(!s)return;try{const r=await fetch(q('status'));if(r.status==403){sessionStorage.removeItem('tv-'+k);s=null;start();return}const j=await r.json();
     name.textContent=j.name+' · '+j.current+' · '+j.shader+' · '+j.status;
     const sd=v.getStartDate?v.getStartDate().getTime():NaN;const shown=sd+v.currentTime*1000;
     if(!isNaN(shown))lat.textContent='Abstand zum Mac '+((j.now-shown)/1000).toFixed(1)+' s';
     if(pend){const w=j.switches.find(x=>x.id==pend.id);if(w&&w.first&&shown>=w.first){
      log.textContent=w.name+': '+((Date.now()-pend.t)/1000).toFixed(1)+' s bis zum Bild hier, davon Mac '+((w.first-w.req)/1000).toFixed(1)+' s\\n'+log.textContent;pend=null;}}}catch(e){}},250);
    start();
    </script>
    """
}
#endif
