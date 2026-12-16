import AppKit
import ScreenCaptureKit

/// Windows Flip, Vista's and 7's Alt+Tab (Lastenheft 64a, W02): one flat glass panel, the selected
/// window's title on top, a picture of each window with its program's icon at the lower right,
/// and the desktop as the last target. Selecting moves nothing (the real stack stays as it is).
/// Pictures only with Screen Recording already granted (never asked for here); without it, or for
/// a minimized window, the program's icon stands in its place: never a black stand-in.
struct FlipLayout {
    /// Measured off Vista's Flip with five targets: 736 × 168, pictures up to 128 wide in steps of
    /// 146, the selection 142 wide at x 297 around the third.
    static let pitch: CGFloat = 146, rowHeight: CGFloat = 112, top: CGFloat = 40, thumb = NSSize(width: 128, height: 100)
    let count: Int
    let maxColumns: Int

    init(count: Int, screenWidth: CGFloat = 1440) {
        self.count = count
        maxColumns = max(1, min(7, Int((screenWidth * 0.9 - 6) / Self.pitch)))
    }
    var columns: Int { max(1, min(count, maxColumns)) }
    var rows: Int { max(1, Int((Double(count) / Double(columns)).rounded(.up))) }
    var size: NSSize { NSSize(width: CGFloat(columns) * Self.pitch + 6, height: Self.top + CGFloat(rows) * Self.rowHeight + 16) }
    /// The picture's box of target `i`, from the top left; a short last row is centred.
    func box(_ i: Int) -> NSRect {
        let row = i / columns, col = i % columns
        let inRow = row == rows - 1 ? count - row * columns : columns
        let left = (size.width - CGFloat(inRow) * Self.pitch) / 2 + (Self.pitch - Self.thumb.width) / 2
        return NSRect(x: left + CGFloat(col) * Self.pitch, y: Self.top + 6 + CGFloat(row) * Self.rowHeight,
                      width: Self.thumb.width, height: Self.thumb.height)
    }
    func selection(_ i: Int) -> NSRect { box(i).insetBy(dx: -7, dy: -7) }
}

final class FlipView: NSView {
    let layout: FlipLayout
    private let targets: [MinimizedWindowTracker.Entry]
    private let icons: [NSImage]
    private var pictures: [Int: NSImage] = [:]
    private var selected = 0
    private let look: AeroLook

    init(targets: [MinimizedWindowTracker.Entry], look: AeroLook, screenWidth: CGFloat) {
        self.targets = targets
        self.look = look
        layout = FlipLayout(count: targets.count, screenWidth: screenWidth)
        icons = targets.map { CoolSwitch.isDesktop($0) ? NSImage(named: NSImage.computerName)! : ThemeManager.shared.icon(for: $0.bundleID, size: 32) }
        super.init(frame: NSRect(origin: .zero, size: layout.size))
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        loadPictures()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    func select(_ i: Int) {
        selected = i
        needsDisplay = true
        if targets.indices.contains(i) { NSAccessibility.post(element: self, notification: .announcementRequested,
                                                              userInfo: [.announcement: CoolSwitch.title(targets[i]), .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    }

    /// The desktop picture and, with Screen Recording granted, each open window's still.
    private func loadPictures() {
        if let d = targets.firstIndex(where: CoolSwitch.isDesktop), let screen = NSScreen.main,
           let url = NSWorkspace.shared.desktopImageURL(for: screen), let img = NSImage(contentsOf: url) { pictures[d] = img }
        guard CGPreflightScreenCaptureAccess() else { return }
        let wanted = Dictionary(targets.enumerated().compactMap { i, t in t.isMinimized || t.wid == 0 ? nil : (t.wid, i) }, uniquingKeysWith: { a, _ in a })
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        Task { [weak self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
            for w in content.windows {
                guard let i = wanted[w.windowID],
                      let img = await ScreenCaptureManager.captureThumbnail(w, points: FlipLayout.thumb, scale: scale) else { continue }
                await MainActor.run { self?.pictures[i] = img; self?.needsDisplay = true }
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        // The window frame's glass (Basic's solid blue), a light line inside and a dark edge.
        look.frame(active: true).setFill(); shape.fill()
        if !look.basic {
            NSGradient(starting: NSColor.white.withAlphaComponent(0.30), ending: NSColor.white.withAlphaComponent(0.04))?
                .draw(in: NSRect(x: 0, y: 0, width: bounds.width, height: 38), angle: 90)
        }
        NSColor.white.withAlphaComponent(0.55).setStroke()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7).stroke()
        look.edge.setStroke(); shape.stroke()

        if targets.indices.contains(selected) {
            let sel = layout.selection(selected)
            NSColor.white.withAlphaComponent(0.22).setFill()
            NSBezierPath(roundedRect: sel, xRadius: 4, yRadius: 4).fill()
            NSColor.white.withAlphaComponent(0.9).setStroke()
            NSBezierPath(roundedRect: sel.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4).stroke()
            NSColor.white.withAlphaComponent(0.45).setStroke()
            NSBezierPath(roundedRect: sel.insetBy(dx: 1.5, dy: 1.5), xRadius: 3, yRadius: 3).stroke()
            // The title, centred on top, black on a white haze as Aero writes on glass.
            let font = NSFont.systemFont(ofSize: 15)
            let attrs = look.titleAttributes(font, active: true)
            var text = CoolSwitch.title(targets[selected])
            let maxW = bounds.width - 24
            if (text as NSString).size(withAttributes: attrs).width > maxW {
                while !text.isEmpty, ((text + "…") as NSString).size(withAttributes: attrs).width > maxW { text.removeLast() }
                text += "…"
            }
            let sz = (text as NSString).size(withAttributes: attrs)
            let r = NSRect(x: ((bounds.width - sz.width) / 2).rounded(), y: ((FlipLayout.top - sz.height) / 2).rounded(), width: sz.width, height: sz.height)
            look.drawHaze(behind: r)
            (text as NSString).draw(in: r, withAttributes: attrs)
        }

        for i in targets.indices {
            let box = layout.box(i)
            if let pic = pictures[i] {
                let s = min(box.width / pic.size.width, box.height / pic.size.height)
                let w = (pic.size.width * s).rounded(), h = (pic.size.height * s).rounded()
                let r = NSRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
                pic.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
                NSColor.black.withAlphaComponent(0.35).setStroke(); NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5)).stroke()
                icons[i].draw(in: NSRect(x: r.maxX - 26, y: r.maxY - 26, width: 32, height: 32), from: .zero, operation: .sourceOver,
                              fraction: 1, respectFlipped: true, hints: nil)
            } else {   // no picture: the program's icon, larger, where the picture would be
                icons[i].draw(in: NSRect(x: box.midX - 24, y: box.midY - 24, width: 48, height: 48), from: .zero, operation: .sourceOver,
                              fraction: 1, respectFlipped: true, hints: nil)
            }
        }
    }
}
