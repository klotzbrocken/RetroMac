import AppKit

/// The Kaleidoscope choice (Lastenheft Kaleidoscope, "Bedienung"): a row per scheme with its name,
/// author and year and a strip of its title bar, a preview of the same set of parts for each
/// (title, folder, scroll bar, a selected switch, the default button), the arrow keys to move
/// through them, Apply to keep the choice and Cancel to leave everything as it was.
final class KaleidoscopePicker: NSObject, NSWindowDelegate {
    static let shared = KaleidoscopePicker()
    private var panel: NSPanel?
    private var themeID = ""
    private var done: ((Bool) -> Void)?

    /// `done(true)` after Apply, `done(false)` after Cancel or closing the window.
    func open(for themeID: String, done: @escaping (Bool) -> Void) {
        panel?.close()
        self.themeID = themeID
        self.done = done
        let view = PickerView(frame: NSRect(x: 0, y: 0, width: 560, height: 300))
        view.selection = Kaleidoscope.all.firstIndex { $0 == Kaleidoscope.scheme(for: themeID) } ?? 0
        let p = NSPanel(contentRect: view.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "Kaleidoscope"
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = view
        let cancel = NSButton(title: L("Cancel"), target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let apply = NSButton(title: L("Apply"), target: self, action: #selector(apply))
        apply.keyEquivalent = "\r"
        for (b, x) in [(apply, 560 - 16 - 90), (cancel, 560 - 16 - 90 - 8 - 90)] {
            b.bezelStyle = .rounded
            b.frame = NSRect(x: CGFloat(x), y: 12, width: 90, height: 28)
            view.addSubview(b)
        }
        p.center()
        panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        p.makeFirstResponder(view)
    }

    @objc private func apply() {
        guard let view = panel?.contentView as? PickerView else { return }
        Kaleidoscope.choose(Kaleidoscope.all[view.selection], for: themeID)
        finish(true)
    }
    @objc private func cancel() { finish(false) }
    func windowWillClose(_ notification: Notification) { finish(false) }

    private func finish(_ applied: Bool) {
        let d = done
        done = nil
        panel?.delegate = nil
        panel?.close()
        panel = nil
        d?(applied)
    }

    private final class PickerView: NSView {
        var selection = 0 { didSet { needsDisplay = true; NSAccessibility.post(element: self, notification: .valueChanged) } }
        private let listWidth: CGFloat = 210
        private let rowHeight: CGFloat = 52
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 125: selection = min(selection + 1, Kaleidoscope.all.count - 1)   // down
            case 126: selection = max(selection - 1, 0)                            // up
            default: super.keyDown(with: event)
            }
        }
        override func mouseDown(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            guard p.x < listWidth else { return }
            let row = Int((p.y - 12) / rowHeight)
            if Kaleidoscope.all.indices.contains(row) { selection = row }
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.windowBackgroundColor.setFill(); bounds.fill()
            for (i, s) in Kaleidoscope.all.enumerated() {
                let row = NSRect(x: 8, y: 12 + CGFloat(i) * rowHeight, width: listWidth - 16, height: rowHeight - 4)
                if i == selection {
                    NSColor.selectedContentBackgroundColor.setFill()
                    NSBezierPath(roundedRect: row, xRadius: 6, yRadius: 6).fill()
                }
                let text: NSColor = i == selection ? .alternateSelectedControlTextColor : .labelColor
                s.name.draw(at: NSPoint(x: row.minX + 8, y: row.minY + 5),
                            withAttributes: [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: text])
                "\(s.author) \u{00B7} \(s.year)".draw(at: NSPoint(x: row.minX + 8, y: row.minY + 23),
                            withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: text.withAlphaComponent(0.75)])
                Denim.swatch(in: NSRect(x: row.maxX - 52, y: row.minY + 8, width: 44, height: 18))
            }
            NSColor.separatorColor.setFill(); NSRect(x: listWidth, y: 0, width: 1, height: bounds.height - 52).fill()
            Denim.sampler(in: NSRect(x: listWidth + 16, y: 12, width: bounds.width - listWidth - 32, height: bounds.height - 76))
        }

        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .list }
        override func accessibilityLabel() -> String? { "Kaleidoscope" }
        override func accessibilityValue() -> Any? {
            let s = Kaleidoscope.all[selection]
            return "\(s.name), \(s.author), \(s.year)"
        }
    }
}

extension Denim {
    /// A short piece of the title bar, for the picker's row.
    static func swatch(in r: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        cloth(r)
        stitches(y: r.minY + 3.5, from: r.minX, to: r.maxX)
        stitches(y: r.maxY - 3.5, from: r.minX, to: r.maxX)
        rivet(in: NSRect(x: r.minX + 2, y: r.minY, width: 14, height: r.height), size: 11)
        NSGraphicsContext.restoreGraphicsState()
        seam.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    /// The preview's set of parts in denim, in a flipped view: a window with its title on the
    /// label, a folder, the scroll bar, a selected switch and the default button.
    static func sampler(in r: NSRect) {
        // The window: cloth, dark edge.
        cloth(r)
        seam.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
        // Title bar: stitched top and foot, rivets for the boxes, the name on the label.
        let bar = NSRect(x: r.minX, y: r.minY, width: r.width, height: 22)
        stitches(y: bar.minY + 3.5, from: bar.minX + 1, to: bar.maxX - 1)
        stitches(y: bar.maxY - 3.5, from: bar.minX + 1, to: bar.maxX - 1)
        rivet(in: NSRect(x: bar.minX + 4, y: bar.minY, width: 14, height: 22), size: 13)
        rivet(in: NSRect(x: bar.maxX - 36, y: bar.minY, width: 14, height: 22), size: 13)
        rivet(in: NSRect(x: bar.maxX - 18, y: bar.minY, width: 14, height: 22), size: 13)
        let title = "Macintosh HD" as NSString
        let font = NSFont(name: "Charcoal", size: 12) ?? NSFont(name: "ChicagoFLF", size: 12) ?? .boldSystemFont(ofSize: 12)
        let size = title.size(withAttributes: [.font: font])
        let plaque = NSRect(x: bar.midX - size.width / 2 - 8, y: bar.minY + 4, width: size.width + 16, height: 15)
        label.setFill(); plaque.fill()
        let edge = NSBezierPath(rect: plaque.insetBy(dx: 0.5, dy: 0.5))
        edge.setLineDash([2, 1], count: 2, phase: 0)
        NSColor(srgbRed: 0.69, green: 0.53, blue: 0.31, alpha: 1).setStroke(); edge.stroke()
        title.draw(at: NSPoint(x: plaque.minX + 8, y: plaque.minY + (15 - size.height) / 2),
                   withAttributes: [.font: font, .foregroundColor: ink])
        // The content: white, with the frame's dark edge, a scroll bar on the right.
        let body = NSRect(x: r.minX + 5, y: bar.maxY + 1, width: r.width - 10, height: r.height - bar.height - 6)
        NSColor.white.setFill(); body.fill()
        seam.setStroke(); NSBezierPath(rect: body.insetBy(dx: -0.5, dy: -0.5)).stroke()
        let track = NSRect(x: body.maxX - 15, y: body.minY, width: 15, height: body.height)
        NSColor(srgbRed: 0.16, green: 0.26, blue: 0.42, alpha: 1).setFill(); track.fill()
        let thumb = NSRect(x: track.minX + 1, y: track.minY + 18, width: 13, height: 34)
        NSGradient(colors: [NSColor(srgbRed: 0.91, green: 0.65, blue: 0.40, alpha: 1),
                            NSColor(srgbRed: 0.72, green: 0.41, blue: 0.18, alpha: 1),
                            NSColor(srgbRed: 0.54, green: 0.29, blue: 0.12, alpha: 1)])?.draw(in: thumb, angle: 0)
        NSColor(srgbRed: 0.36, green: 0.18, blue: 0.06, alpha: 1).setStroke(); NSBezierPath(rect: thumb.insetBy(dx: 0.5, dy: 0.5)).stroke()
        // A folder in the scheme: the system folder, dyed.
        let folder = NSRect(x: body.minX + 16, y: body.minY + 12, width: 40, height: 40)
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.beginTransparencyLayer(in: folder, auxiliaryInfo: nil)
            NSWorkspace.shared.icon(for: .folder).draw(in: folder, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            ctx.setAlpha(0.8)
            if let twill { NSColor(patternImage: twill).setFill() }
            folder.fill(using: .sourceAtop)
            ctx.endTransparencyLayer()
        }
        let small: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Geneva", size: 10) ?? .systemFont(ofSize: 10), .foregroundColor: NSColor.black]
        ("Documents" as NSString).draw(at: NSPoint(x: folder.minX - 6, y: folder.maxY + 2), withAttributes: small)
        // A selected switch: a rivet set in a label-coloured socket.
        let radio = NSRect(x: body.minX + 82, y: body.minY + 18, width: 14, height: 14)
        label.setFill(); NSBezierPath(ovalIn: radio).fill()
        seam.setStroke(); NSBezierPath(ovalIn: radio.insetBy(dx: 0.5, dy: 0.5)).stroke()
        rivet(in: radio, size: 9)
        ("Selected" as NSString).draw(at: NSPoint(x: radio.maxX + 6, y: radio.minY + 1), withAttributes: small)
        // The default button: the label colour, the thick ring round it, stitched inside.
        let button = NSRect(x: body.maxX - 15 - 16 - 70, y: body.maxY - 34, width: 70, height: 22)
        seam.setStroke()
        let ring = NSBezierPath(roundedRect: button.insetBy(dx: -3, dy: -3), xRadius: 8, yRadius: 8); ring.lineWidth = 2.5; ring.stroke()
        label.setFill(); NSBezierPath(roundedRect: button, xRadius: 5, yRadius: 5).fill()
        let inner = NSBezierPath(roundedRect: button.insetBy(dx: 3, dy: 3), xRadius: 3, yRadius: 3)
        inner.setLineDash([2, 1.5], count: 2, phase: 0); NSColor(srgbRed: 0.69, green: 0.53, blue: 0.31, alpha: 1).setStroke(); inner.stroke()
        let ok = "OK" as NSString
        let okSize = ok.size(withAttributes: [.font: font])
        ok.draw(at: NSPoint(x: button.midX - okSize.width / 2, y: button.midY - okSize.height / 2), withAttributes: [.font: font, .foregroundColor: ink])
    }
}
