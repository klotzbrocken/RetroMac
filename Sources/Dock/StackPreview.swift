import AppKit
import QuickLookThumbnailing

/// "Display as Stack", 10.5 to 10.8: a folder in the dock shows its newest files piled up, the
/// latest on top, and the pile changes as files arrive. Pictures and documents show their Quick
/// Look preview in a white frame, everything else its icon.
final class StackPreview {
    static let shared = StackPreview()
    private init() {}

    /// Called on the main queue with a folder whose pile changed (a file arrived, a preview came in).
    var onChange: ((String) -> Void)?

    private var watchers: [String: DispatchSourceFileSystemObject] = [:]
    private var pending: [String: DispatchWorkItem] = [:]
    /// The previews in use, per folder: only those of the things its pile shows now.
    private var thumbs: [String: [String: NSImage]] = [:]
    /// Each folder's finished pile and what it was made of, so a redraw or the zoom paints no
    /// shadows again.
    private var rendered: [String: (key: String, image: NSImage)] = [:]
    /// Previews being made now, and when one last failed (Audit 46: a set that remembered every
    /// request forever stopped a preview the cache had dropped, or that failed once, from coming back).
    private var inFlight = Set<String>()
    private var failedAt: [String: CFTimeInterval] = [:]
    static let retryAfter: CFTimeInterval = 60
    static func mayRequest(inFlight: Bool, failedAt: CFTimeInterval?, now: CFTimeInterval) -> Bool {
        !inFlight && failedAt.map { now - $0 >= retryAfter } ?? true
    }

    /// Lets go of the folders no longer shown as a pile (unpinned, or a theme without piles):
    /// their watchers, which hold a file descriptor each, and their cached listings.
    func keep(only folders: Set<String>) {
        for (folder, src) in watchers where !folders.contains(folder) {
            src.cancel()
            watchers[folder] = nil
            pending.removeValue(forKey: folder)?.cancel()
        }
        listed = listed.filter { key, _ in folders.contains { key.hasSuffix("|" + $0) } }
        thumbs = thumbs.filter { folders.contains($0.key) }
        rendered = rendered.filter { folders.contains($0.key) }
    }
    var watchedFolders: Set<String> { Set(watchers.keys) }

    /// The pile for `folder`, or nil when it is empty (the dock then shows the folder itself).
    /// The first three of what the open stack lists, in its order (Change 39): the tile and the
    /// popup show the same thing first.
    /// `density` is the display's, `zoom` the most the dock magnifies: the pile is painted once for
    /// rest and once for the full zoom, which then only scales it.
    func icon(for folder: String, size: CGFloat, density: CGFloat = 2, zoom: CGFloat = 1) -> NSImage? {
        watch(folder)
        let sort = StackOptions.load(folder).sort
        let items = contents(of: folder, sort: sort).prefix(3)
        guard !items.isEmpty else { thumbs[folder] = nil; rendered[folder] = nil; return nil }
        let shown = items.map { (url: $0, key: Self.thumbKey($0, side: size * zoom * density)) }
        thumbs[folder] = thumbs[folder]?.filter { t in shown.contains { $0.key == t.key } }
        let state = shown.map { $0.key + (thumbs[folder]?[$0.key] == nil ? "-" : "+") }.joined(separator: "|")
        let key = "\(ThemeManager.shared.activeTheme?.config.id ?? "")|\(sort.rawValue)|\(size)|\(density)|\(zoom)|\(state)"
        if let r = rendered[folder], r.key == key { return r.image }
        let pile = Self.pile(shown.map { picture(for: $0.url, key: $0.key, folder: folder, size: size * zoom, density: density) }, size: size)
        let image = NSImage(size: pile.size)
        for scale in Set([density, density * zoom]) {
            let side = Int((size * scale).rounded())
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return pile }
            rep.size = pile.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            pile.draw(in: NSRect(origin: .zero, size: pile.size))
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        rendered[folder] = (key, image)
        return image
    }

    private static func thumbKey(_ url: URL, side: CGFloat) -> String {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return "\(url.path)|\(mtime)|\(Int(side))"
    }

    /// The open stack has read `folder` afresh: the pile takes the same order, also when a file
    /// was only rewritten, which changes no folder and so wakes no watcher.
    func show(_ items: [URL], sort: StackOptions.Sort, of folder: String) {
        let key = sort.rawValue + "|" + folder
        guard let old = listed[key], old != items else { return }
        listed[key] = items
        onChange?(folder)
    }

    /// The folder's contents per sort, read once and again only when the folder changes, so
    /// redrawing the dock (its zoom) reads no directory.
    private var listed: [String: [URL]] = [:]
    private func contents(of folder: String, sort: StackOptions.Sort) -> [URL] {
        let key = sort.rawValue + "|" + folder
        if let l = listed[key] { return l }
        let l = StackOptions.contents(of: URL(fileURLWithPath: folder), sort: sort)
        listed[key] = l
        return l
    }

    /// The pile, oldest at the back, the newest in front.
    static func pile(_ pictures: [(image: NSImage, framed: Bool)], size: CGFloat) -> NSImage {
        // 10.6: the older one stands straight behind, a little smaller, peeking out above and to the right.
        let tilts: [CGFloat] = [0, 0, 0]      // newest, second, third
        let scales: [CGFloat] = [1, 0.94, 0.88]
        let shifts: [CGPoint] = [CGPoint(x: 0, y: -1), CGPoint(x: 3, y: 2), CGPoint(x: 6, y: 4)]   // in 64ths, kept inside the tile
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            for i in pictures.indices.reversed() {
                let (img, framed) = pictures[i]
                let box = rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.06)   // as full as the icons beside it
                let edge = max(2, size * 0.04)
                // A framed picture keeps its white edge and the older one's step aside inside the tile.
                let fit = framed ? box.insetBy(dx: edge + size * 3 / 64, dy: edge) : box
                let s = min(fit.width / max(img.size.width, 1), fit.height / max(img.size.height, 1)) * scales[i]
                let w = img.size.width * s, h = img.size.height * s
                let shift = pictures.count == 1 ? .zero : shifts[i]   // one thing alone is just its picture
                ctx.saveGState()
                ctx.translateBy(x: rect.midX + shift.x * size / 64, y: rect.midY + shift.y * size / 64)
                ctx.rotate(by: tilts[i] * .pi / 180)
                let r = NSRect(x: -w / 2, y: -h / 2, width: w, height: h)
                if framed {
                    let frame = r.insetBy(dx: -edge, dy: -edge)
                    let shadow = NSShadow(); shadow.shadowBlurRadius = size * 0.04
                    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.015); shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
                    shadow.set()
                    NSColor.white.setFill(); frame.fill()
                    NSShadow().set()
                }
                img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
                ctx.restoreGState()
            }
            return true
        }
    }

    /// An open stack's tile: a pale glass square with the arrow pointing down at the dock, a click
    /// on it closes the stack again.
    static func openArrow(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let box = rect.insetBy(dx: size * 0.06, dy: size * 0.06)
            let square = NSBezierPath(roundedRect: box, xRadius: size * 0.1, yRadius: size * 0.1)
            NSColor.white.withAlphaComponent(0.22).setFill(); square.fill()
            NSColor.white.withAlphaComponent(0.45).setStroke(); square.lineWidth = max(1, size / 64); square.stroke()
            let w = box.width * 0.42, h = w * 0.5, cy = box.minY + box.height * 0.46
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: box.midX - w / 2, y: cy + h / 2))
            tri.line(to: NSPoint(x: box.midX + w / 2, y: cy + h / 2))
            tri.line(to: NSPoint(x: box.midX, y: cy - h / 2))
            tri.close()
            NSColor.white.withAlphaComponent(0.85).setFill(); tri.fill()
            return true
        }
    }

    /// A file's Quick Look preview when there is one (asked for once, in the background), its
    /// icon meanwhile and otherwise. A folder shows the theme's folder, or the icon it was given;
    /// an app or other package its icon. None of those wears the photo frame.
    private func picture(for url: URL, key: String, folder: String, size: CGFloat, density: CGFloat) -> (image: NSImage, framed: Bool) {
        if let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), v.isDirectory == true {
            let ownIcon = FileManager.default.fileExists(atPath: url.appendingPathComponent("Icon\r").path)
            if v.isPackage != true, !ownIcon,
               let art = ThemeManager.shared.activeTheme?.iconResource("folder.png").flatMap({ NSImage(contentsOf: $0) }) {
                return (art, false)
            }
            return (NSWorkspace.shared.icon(forFile: url.path), false)
        }
        if let t = thumbs[folder]?[key] { return (t, true) }
        if Self.mayRequest(inFlight: inFlight.contains(key), failedAt: failedAt[key], now: CACurrentMediaTime()) {
            inFlight.insert(key)
            let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: density,
                                                   representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
                let image = rep?.nsImage
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.inFlight.remove(key)
                    guard let image else { self.failedAt[key] = CACurrentMediaTime(); return }
                    self.failedAt[key] = nil
                    guard self.watchers[folder] != nil else { return }   // unpinned meanwhile
                    self.thumbs[folder, default: [:]][key] = image   // an older order's is dropped with the next pile
                    self.onChange?(folder)
                }
            }
        }
        return (NSWorkspace.shared.icon(forFile: url.path), false)
    }

    /// The folder watched for new files; a burst of changes (a download in progress) is told once.
    private func watch(_ folder: String) {
        guard watchers[folder] == nil else { return }
        let fd = open(folder, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            self.pending[folder]?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.listed = self?.listed.filter { !$0.key.hasSuffix("|" + folder) } ?? [:]
                self?.onChange?(folder)
            }
            self.pending[folder] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watchers[folder] = src
    }
}
