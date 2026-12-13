import AppKit
import WebKit

/// Lastenheft 63, G01–G04: the S3 Trio64 at 256 colours. Windows' palette manager in small: 20
/// reserved system colours that never move, 236 that the window in front fills with the colours
/// its picture wants, and every other picture drawn with the nearest colours that are left.
/// Only RetroMac's own two picture windows take part; the Mac's desktop picture, its apps and
/// screenshots are left alone (G04).
enum Win95Palette {
    typealias RGB = UInt32   // 0x00RRGGBB

    /// The 20 static colours of Windows' default palette, at indices 0–9 and 246–255.
    static let system: [(index: Int, rgb: RGB)] = [
        (0, 0x000000), (1, 0x800000), (2, 0x008000), (3, 0x808000), (4, 0x000080),
        (5, 0x800080), (6, 0x008080), (7, 0xC0C0C0), (8, 0xC0DCC0), (9, 0xA6CAF0),
        (246, 0xFFFBF0), (247, 0xA0A0A4), (248, 0x808080), (249, 0xFF0000), (250, 0x00FF00),
        (251, 0xFFFF00), (252, 0x0000FF), (253, 0xFF00FF), (254, 0x00FFFF), (255, 0xFFFFFF),
    ]
    static let free = 236
    /// Standard VGA's 16 colours, all a 16-colour card has.
    static let vga16: [RGB] = [0x000000, 0x800000, 0x008000, 0x808000, 0x000080, 0x800080, 0x008080, 0xC0C0C0,
                               0x808080, 0xFF0000, 0x00FF00, 0xFFFF00, 0x0000FF, 0xFF00FF, 0x00FFFF, 0xFFFFFF]

    /// A picture's wish (G03): median cut over a fixed sample of its original pixels, most used
    /// colours first. The same picture always gives the same wish.
    static func wish(_ pixels: [RGB], colors: Int = free) -> [RGB] {
        let step = max(1, pixels.count / 32768)
        let sample = stride(from: 0, to: pixels.count, by: step).map { pixels[$0] }
        guard !sample.isEmpty else { return [] }
        var boxes: [[RGB]] = [sample]
        func channel(_ c: RGB, _ k: Int) -> Int { Int((c >> UInt32(16 - 8 * k)) & 0xFF) }
        func range(_ box: [RGB]) -> (k: Int, span: Int) {
            var best = (k: 0, span: -1)
            for k in 0..<3 {
                var lo = 255, hi = 0
                for c in box { let v = channel(c, k); lo = min(lo, v); hi = max(hi, v) }
                if hi - lo > best.span { best = (k, hi - lo) }   // a tie keeps the earlier channel
            }
            return best
        }
        while boxes.count < colors {
            // Split the box with the widest spread weighted by its size; ties go to the first.
            var best = -1, score = 0
            for (i, b) in boxes.enumerated() where b.count > 1 {
                let s = range(b).span * b.count
                if s > score { best = i; score = s }
            }
            guard best >= 0 else { break }
            let (k, _) = range(boxes[best])
            let sorted = boxes[best].sorted { channel($0, k) < channel($1, k) || (channel($0, k) == channel($1, k) && $0 < $1) }
            boxes[best] = Array(sorted[..<(sorted.count / 2)])
            boxes.insert(Array(sorted[(sorted.count / 2)...]), at: best + 1)
        }
        return boxes.sorted { $0.count > $1.count }.map { box in
            var s = [0, 0, 0]
            for c in box { for k in 0..<3 { s[k] += channel(c, k) } }
            let n = box.count
            return RGB((s[0] + n / 2) / n) << 16 | RGB((s[1] + n / 2) / n) << 8 | RGB((s[2] + n / 2) / n)
        }
    }

    /// The realised 256 entries (G03): the system colours in place, the front picture's wish in
    /// the free slots, then what fits of the others' wishes, in their order.
    static func realize(front: [RGB], others: [[RGB]]) -> [RGB] {
        var table = [RGB](repeating: 0, count: 256)
        for s in system { table[s.index] = s.rgb }
        var taken = Set(system.map(\.rgb)), slot = 10
        for c in front + others.joined() where slot < 246 && !taken.contains(c) {
            table[slot] = c; taken.insert(c); slot += 1
        }
        while slot < 246 { table[slot] = 0; slot += 1 }   // unused entries stay black
        return table
    }

    /// The picture as palette indices: each pixel to the nearest entry, a tie to the lower index.
    static func indices(_ pixels: [RGB], table: [RGB]) -> [UInt8] {
        var memo: [RGB: UInt8] = [:]
        return pixels.map { p in
            if let i = memo[p] { return i }
            var best = 0, dist = Int.max
            let r = Int(p >> 16 & 0xFF), g = Int(p >> 8 & 0xFF), b = Int(p & 0xFF)
            for (i, c) in table.enumerated() {
                let dr = r - Int(c >> 16 & 0xFF), dg = g - Int(c >> 8 & 0xFF), db = b - Int(c & 0xFF)
                let d = dr * dr + dg * dg + db * db
                if d < dist { dist = d; best = i; if d == 0 { break } }
            }
            memo[p] = UInt8(best)
            return UInt8(best)
        }
    }
}

/// The two picture windows (G02): "Open in RetroMac Preview" in the Explorer opens a picture in
/// one, read once from its file and never written.
final class P120Pictures: NSObject, WKScriptMessageHandler {
    static let shared = P120Pictures()
    /// One picture window: its original pixels and wish, kept for the life of the window.
    struct Picture {
        let url: String, name: String, width: Int, height: Int
        let pixels: [Win95Palette.RGB], wish: [Win95Palette.RGB]
    }
    private(set) var open: [Picture] = []
    private(set) var front: String?
    private(set) var table: [Win95Palette.RGB] = []
    private static var page: String? { Bundle.main.resourceURL?.appendingPathComponent("Widgets/P120/Picture.html").path }
    /// The two pictures RetroMac draws for the test (G02), so no photo library is needed.
    static var testPictures: [URL] {
        ["Sunset", "Lagoon"].compactMap { Bundle.main.resourceURL?.appendingPathComponent("Widgets/P120/\($0).png") }
    }
    static let maxSize = NSSize(width: 400, height: 300)

    /// Where the copies of the test pictures go, so the Explorer can reach them (Maik, 13 December 2026).
    static var testFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/RetroMac", isDirectory: true)
    }

    /// Copies Sunset and Lagoon there when the profile comes on; a file already there is never replaced.
    static func copyTestPictures() {
        let fm = FileManager.default
        try? fm.createDirectory(at: testFolder, withIntermediateDirectories: true)
        for src in testPictures {
            let dst = testFolder.appendingPathComponent(src.lastPathComponent)
            if !fm.fileExists(atPath: dst.path) { try? fm.copyItem(at: src, to: dst) }
        }
    }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let win = n.object as? NSWindow,
                  let pic = self.open.first(where: { WebAppController.panel(url: $0.url) === win }), pic.url != self.front else { return }
            self.front = pic.url
            self.publish()   // a picture coming forward takes the palette; any other window leaves it (G03)
        }
        NotificationCenter.default.addObserver(forName: WebAppController.didClose, object: nil, queue: .main) { [weak self] n in
            if let url = n.object as? String { self?.closed(url: url) }
        }
        NotificationCenter.default.addObserver(forName: P120.changed, object: nil, queue: .main) { [weak self] _ in
            if !P120.shared.active { self?.closeAll() }
        }
    }

    static func isPicture(_ url: URL) -> Bool {
        ["png", "jpg", "jpeg", "gif", "bmp", "tif", "tiff", "heic"].contains(url.pathExtension.lowercased())
    }

    /// The original, at most 400 × 300, as 0xRRGGBB on white (G04: indexed before any scaling).
    static func load(_ file: URL) -> (Int, Int, [Win95Palette.RGB])? {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil), img.width > 0, img.height > 0 else { return nil }
        let k = min(1, maxSize.width / CGFloat(img.width), maxSize.height / CGFloat(img.height))
        let w = max(1, Int((CGFloat(img.width) * k).rounded())), h = max(1, Int((CGFloat(img.height) * k).rounded()))
        var raw = [UInt8](repeating: 255, count: w * h * 4)
        guard let ctx = CGContext(data: &raw, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = (0..<w * h).map { i in Win95Palette.RGB(raw[i * 4]) << 16 | Win95Palette.RGB(raw[i * 4 + 1]) << 8 | Win95Palette.RGB(raw[i * 4 + 2]) }
        return (w, h, px)
    }

    /// The palette work runs off the main thread; only the newest result is shown (H04).
    private let work = DispatchQueue(label: "com.retromac.p120.palette", qos: .userInitiated)
    private var serial = 0

    func show(_ file: URL) {
        guard P120.shared.active, let page = Self.page, let (w, h, px) = Self.load(file) else { return }
        // A file URL with the query kept apart: a path with "?" in it would name another file.
        let url = URL(fileURLWithPath: page).absoluteString + "?" + String(UInt(bitPattern: file.path.hashValue), radix: 36)
        if let pic = open.first(where: { $0.url == url }) { WebAppController.panel(url: pic.url)?.makeKeyAndOrderFront(nil); return }
        let name = file.lastPathComponent
        open.append(Picture(url: url, name: name, width: w, height: h, pixels: px, wish: []))
        front = url
        work.async { [weak self] in
            let wish = Win95Palette.wish(px)
            DispatchQueue.main.async {
                guard let self, let i = self.open.firstIndex(where: { $0.url == url }) else { return }
                let p = self.open[i]
                self.open[i] = Picture(url: url, name: name, width: w, height: h, pixels: p.pixels, wish: wish)
                self.publish()
            }
        }
        WebAppController.open(name: name + " - RetroMac Preview", url: url, width: CGFloat(max(w, 220) + 16), height: CGFloat(h + 62),
                              icon: "paint.png", titleOnly: true, messageHandler: ("picture", self), startScript: "window.PICTURE = \"\(url)\";")
        // Side by side, the first on the left of the middle and the next on its right (G02).
        if let p = WebAppController.panel(url: url), let vf = (p.screen ?? NSScreen.main)?.visibleFrame {
            let left = open.count % 2 == 1
            p.setFrameOrigin(NSPoint(x: left ? vf.midX - p.frame.width - 12 : vf.midX + 12, y: vf.midY - p.frame.height / 2))
        }
    }

    /// The one place the realised palette changes: every open picture redrawn from its original.
    private func publish() {
        guard let f = open.first(where: { $0.url == front }) ?? open.last else { table = []; return }
        front = f.url
        serial += 1
        let now = serial, pictures = open.filter { !$0.wish.isEmpty }, t0 = ProcessInfo.processInfo.systemUptime
        let colors = P120.shared.pc.gpu.colors
        work.async { [weak self] in
            // Only 256 colours have a palette to fight over; 16 are fixed and High Color has no palette.
            let table = colors == 256 ? Win95Palette.realize(front: f.wish, others: pictures.filter { $0.url != f.url }.map(\.wish))
                      : colors == 16 ? Win95Palette.vga16 : []
            let shown = pictures.compactMap { pic in Self.render(pic, table: table, front: pic.url == f.url).map { (pic.url, $0) } }
            DispatchQueue.main.async {
                guard let self, now == self.serial else { return }
                self.table = colors == 256 ? table : []
                // All pictures in one go, as one change of the palette (G03).
                for (url, js) in shown where self.open.contains(where: { $0.url == url }) { WebAppController.run(url: url, js: js) }
                #if DEBUG
                P120.qa("palette for \(f.name): \(Int((ProcessInfo.processInfo.systemUptime - t0) * 1000)) ms")
                #endif
            }
        }
    }

    private static func render(_ pic: Picture, table: [Win95Palette.RGB], front: Bool) -> String? {
        // An empty table is High Color: each channel cut to 5, 6 and 5 bits.
        let idx = table.isEmpty ? [] : Win95Palette.indices(pic.pixels, table: table)
        var raw = [UInt8](repeating: 255, count: pic.width * pic.height * 4)
        for i in 0..<pic.pixels.count {
            let rgb = table.isEmpty ? pic.pixels[i] : table[Int(idx[i])]
            let r = rgb >> 16 & 0xFF, g = rgb >> 8 & 0xFF, b = rgb & 0xFF
            raw[i * 4] = UInt8(table.isEmpty ? (r >> 3) * 255 / 31 : r)
            raw[i * 4 + 1] = UInt8(table.isEmpty ? (g >> 2) * 255 / 63 : g)
            raw[i * 4 + 2] = UInt8(table.isEmpty ? (b >> 3) * 255 / 31 : b)
        }
        guard let provider = CGDataProvider(data: Data(raw) as CFData),
              let cg = CGImage(width: pic.width, height: pic.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pic.width * 4,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return nil }
        let used = Set(idx).count
        let status = table.isEmpty ? "High Color (16 bit)" : table.count == 16 ? "\(used) of 16 colors"
            : front ? "Foreground palette, \(used) of 256 colors" : "Background, \(used) of 256 colors"
        return "window.show('data:image/png;base64,\(png.base64EncodedString())', '\(status)')"
    }

    func closeAll() { for pic in open { WebAppController.close(url: pic.url) } }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let url = body["url"] as? String else { return }
        switch body["a"] as? String {
        case "ready": if open.contains(where: { $0.url == url }) { publish() }
        case "close": WebAppController.close(url: url)
        default: break
        }
    }

    /// A window went away: its wish leaves the palette; with none left the desktop has its own again.
    func closed(url: String) {
        guard open.contains(where: { $0.url == url }) else { return }
        open.removeAll { $0.url == url }
        if front == url { front = open.last?.url }
        publish()
    }
}
