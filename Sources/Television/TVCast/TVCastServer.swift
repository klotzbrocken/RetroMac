#if DEBUG
import AppKit
import CoreImage.CIFilterBuiltins
import Network

/// The feasibility proof's receiver side (Lastenheft 67, 8): a small HTTP server in the LAN that
/// hands a browser the page, the live playlist and the segments of one TVCastEngine. Every
/// request must carry the session key; nothing is served without it. Started only by
/// RETROMAC_TV_PROOF in debug builds.
///
/// shortcut: HTTP without TLS and one receiver, enough to measure on an iPad at home; the
/// product needs the pairing and the encrypted transport of section 9.
final class TVCastServer {
    private static var shared: TVCastServer?
    private let engine: TVCastEngine
    private let key = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    private var listener: NWListener?
    private var panel: NSPanel?
    private let queue = DispatchQueue(label: "RetroMac TV server")

    static func startFromEnvironment() {
        guard ProcessInfo.processInfo.environment["RETROMAC_TV_PROOF"] != nil else { return }
        let marks = AppSettings.shared.tvBookmarks.filter { $0.url.contains(".m3u8") }
        // shortcut: three fixed radio stations for the proof (MP3 and AAC); the product takes the user's own.
        let radios = [("Radio Paradise", "https://stream.radioparadise.com/aac-128"), ("SomaFM Groove Salad", "https://ice1.somafm.com/groovesalad-128-mp3"),
                      ("Radio Paradise MP3", "https://stream.radioparadise.com/mp3-128")]
        let channels = marks.compactMap { b in URL(string: b.url).map { TVCastEngine.Channel(name: b.name, url: $0) } }
            + radios.map { TVCastEngine.Channel(name: $0.0, url: URL(string: $0.1)!) }
        guard !channels.isEmpty else { return NSLog("[TVCast] no HLS stations") }
        let env = ProcessInfo.processInfo.environment
        let start = env["RETROMAC_TV_PROOF"].flatMap { v in channels.firstIndex { $0.name == v } } ?? channels.firstIndex { $0.name.contains("90s") } ?? 0
        let preset = marks.first { $0.presetID != nil }?.presetID ?? AppSettings.shared.defaultPreset
        do {
            let engine = try TVCastEngine(channels: channels, start: start, preset: preset)
            let server = TVCastServer(engine: engine)
            engine.log = { NSLog("[TVCast] %@", $0) }
            engine.projectMLibrary = env["RETROMAC_PROJECTM_LIB"]
            engine.start()
            try server.listen()
            shared = server
            NSLog("[TVCast] shader %@, %d stations", preset, channels.count)
        } catch {
            NSLog("[TVCast] could not start: %@", "\(error)")
        }
    }

    private init(engine: TVCastEngine) { self.engine = engine }

    private func listen() throws {
        let l = try NWListener(using: .tcp)
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.stateUpdateHandler = { [weak self] state in
            guard case .ready = state, let self, let port = l.port?.rawValue else { return }
            let url = "http://\(Self.lanAddress() ?? "localhost"):\(port)/?k=\(self.key)"
            NSLog("[TVCast] open %@", url)
            DispatchQueue.main.async { self.showPanel(url) }
        }
        l.start(queue: queue)
        listener = l
    }

    // MARK: HTTP

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self, let data, let head = String(data: data, encoding: .utf8)?.components(separatedBy: "\r\n").first else { return c.cancel() }
            let parts = head.split(separator: " ")
            guard parts.count >= 2, let comps = URLComponents(string: String(parts[1])) else { return self.reply(c, 400, "text/plain", Data()) }
            let q = Dictionary((comps.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
            guard q["k"] == self.key else { return self.reply(c, 403, "text/plain", Data("forbidden".utf8)) }
            let path = comps.path
            switch path {
            case "/": self.reply(c, 200, "text/html; charset=utf-8", Data(Self.page.utf8))
            case "/live.m3u8":
                guard let p = self.engine.playlist(key: self.key) else { return self.reply(c, 404, "text/plain", Data()) }
                self.reply(c, 200, "application/vnd.apple.mpegurl", Data(p.utf8))
            case "/init.mp4":
                guard let d = self.engineInit() else { return self.reply(c, 404, "text/plain", Data()) }
                self.reply(c, 200, "video/mp4", d)
            case "/tune":
                let r = self.engine.step(Int(q["d"] ?? "1") ?? 1)
                self.json(c, ["id": r.id, "name": r.name])
            case "/status":
                let ms = { (d: Date?) -> Any in d.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull() }
                self.json(c, ["current": self.engine.current, "status": self.engine.status, "now": ms(Date()),
                              "switches": self.engine.recentSwitches().map { ["id": $0.id, "name": $0.name, "req": ms($0.requested), "first": ms($0.firstPicture)] }])
            default:
                if path.hasPrefix("/seg/"), let n = Int(path.dropFirst(5).replacingOccurrences(of: ".m4s", with: "")), let d = self.engine.segment(n) {
                    self.reply(c, 200, "video/iso.segment", d)
                } else {
                    self.reply(c, 404, "text/plain", Data())
                }
            }
        }
    }

    private func engineInit() -> Data? { engine.initSegment }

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
        let label = NSTextField(wrappingLabelWithString: "RetroMac TV · Machbarkeitsnachweis\nMit dem iPad scannen (gleiches WLAN).")
        let stack = NSStackView(views: [image, label])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 340), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        p.title = "RetroMac TV"
        p.contentView = stack
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false   // a panel hides with its app in the background, and RetroMac rarely is in front
        p.center()
        p.orderFrontRegardless()
        panel = p
    }

    // MARK: Page

    /// The receiver: the stream in Safari's own player, ‹ › to switch, and the switch time as the
    /// iPad sees it: from the tap until the shown picture's time (PROGRAM-DATE-TIME) passes the
    /// moment the Mac first drew the new station.
    private static let page = """
    <!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>RetroMac TV</title>
    <style>body{margin:0;background:#000;color:#ccc;font:16px -apple-system,sans-serif}video{width:100vw;max-height:72vh;background:#000}
    #bar{display:flex;gap:14px;padding:12px;align-items:center}button{font-size:30px;padding:6px 30px}#log{white-space:pre;font:13px ui-monospace,monospace;padding:0 12px}</style>
    <video id=v playsinline controls></video>
    <div id=bar><button id=prev>‹</button><span id=name>…</span><button id=next>›</button><span id=lat></span></div>
    <div id=log></div>
    <script>
    const k=new URLSearchParams(location.search).get('k');const v=document.getElementById('v');
    v.src='live.m3u8?k='+k;let pend=null;
    async function tune(d){const t=Date.now();const j=await (await fetch('tune?k='+k+'&d='+d,{method:'POST'})).json();pend={t,id:j.id,name:j.name};v.play();}
    prev.onclick=()=>tune(-1);next.onclick=()=>tune(1);
    setInterval(async()=>{try{const j=await (await fetch('status?k='+k)).json();name.textContent=j.current+' · '+j.status;
     const sd=v.getStartDate?v.getStartDate().getTime():NaN;const shown=sd+v.currentTime*1000;
     if(!isNaN(shown))lat.textContent='Abstand zum Mac '+((j.now-shown)/1000).toFixed(1)+' s';
     if(pend){const s=j.switches.find(x=>x.id==pend.id);if(s&&s.first&&shown>=s.first){
      log.textContent=s.name+': '+((Date.now()-pend.t)/1000).toFixed(1)+' s bis zum Bild hier, davon Mac '+((s.first-s.req)/1000).toFixed(1)+' s\\n'+log.textContent;pend=null;}}}catch(e){}},200);
    </script>
    """
}
#endif
