import AppKit

/// Rhapsody DR2's About Workspace Manager panel, after Maik's DR2 screenshot: the file cabinet,
/// "Workspace Manager™" in a serif, this Mac's processor, memory and disk at the top right, the
/// release line and copyright, Apple Computer, Inc. and "Developed with Yellow Box" at the foot.
/// The picture of boxes behind the name is left out. A click or Esc closes it.
final class RhapsodyAboutWindow: NSPanel {
    private static var shown: RhapsodyAboutWindow?

    static func show() {
        if let w = shown { w.makeKeyAndOrderFront(nil); return }
        let w = RhapsodyAboutWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 250),
                                    styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .floating
        w.hasShadow = true
        w.isReleasedWhenClosed = false
        w.contentView = RhapsodyAboutView(frame: NSRect(x: 0, y: 0, width: 400, height: 250))
        w.center()
        shown = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    func dismiss() { orderOut(nil); Self.shown = nil }

    /// This Mac in DR2's three lines: processor, memory and the start-up disk's size.
    static func machineLines() -> [String] {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var cpu = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("machdep.cpu.brand_string", &cpu, &size, nil, 0)
        let processor = String(cString: cpu).trimmingCharacters(in: .whitespaces)
        let disk = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey]).volumeTotalCapacity) ?? 0
        return ["Processor: " + (processor.isEmpty ? "Unknown" : processor),
                "Memory: " + gb(Double(ProcessInfo.processInfo.physicalMemory)),
                "Disk: " + gb(Double(disk))]
    }
    /// DR2 wrote sizes as "32.0MB" and "1.9GB": one decimal, no space.
    static func gb(_ bytes: Double) -> String { String(format: "%.1fGB", bytes / 1_073_741_824) }
}

private final class RhapsodyAboutView: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { (window as? RhapsodyAboutWindow)?.dismiss() }

    private func text(_ s: String, _ font: NSFont, at p: NSPoint, right: Bool = false, color: NSColor = .black) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let w = s.size(withAttributes: attrs).width
        s.draw(at: NSPoint(x: right ? p.x - w : p.x, y: p.y), withAttributes: attrs)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0xDD / 255.0, alpha: 1).setFill(); bounds.fill()
        // Platinum's edge: white above and left, grey below and right, black round it.
        NSColor.black.setStroke(); NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        NSColor.white.setFill(); NSRect(x: 1, y: 1, width: bounds.width - 2, height: 1).fill(); NSRect(x: 1, y: 1, width: 1, height: bounds.height - 2).fill()
        NSColor(white: 0x93 / 255.0, alpha: 1).setFill()
        NSRect(x: 1, y: bounds.height - 2, width: bounds.width - 2, height: 1).fill(); NSRect(x: bounds.width - 2, y: 1, width: 1, height: bounds.height - 2).fill()

        let helv = { (size: CGFloat) in NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size) }
        let serif = { (size: CGFloat) in NSFont(name: "Times New Roman", size: size) ?? NSFont(name: "Times", size: size) ?? .systemFont(ofSize: size) }

        // The file cabinet, the Workspace's icon, drawn up from its 16-pixel picture.
        if let icon = AppleMenuController.themeIcon("workspace.png") {
            NSGraphicsContext.current?.imageInterpolation = .none
            icon.draw(in: NSRect(x: 26, y: 26, width: 48, height: 48), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        text("Workspace", serif(44), at: NSPoint(x: 100, y: 22))
        text("Manager", serif(44), at: NSPoint(x: 318, y: 68), right: true)
        text("\u{2122}", serif(14), at: NSPoint(x: 319, y: 74))   // small and raised, as printed

        for (i, line) in RhapsodyAboutWindow.machineLines().enumerated() {
            text(line, helv(10), at: NSPoint(x: bounds.width - 10, y: 6 + CGFloat(i) * 12), right: true)
        }
        text("Release 5.1 (v341.dev)", helv(11), at: NSPoint(x: 100, y: 146))
        text("PostScript Version 201.5", helv(11), at: NSPoint(x: bounds.width - 10, y: 146), right: true)
        NSColor(white: 0x93 / 255.0, alpha: 1).setFill(); NSRect(x: 100, y: 164, width: bounds.width - 110, height: 1).fill()
        NSColor.white.setFill(); NSRect(x: 100, y: 165, width: bounds.width - 110, height: 1).fill()
        text("\u{00A9} 1988-1998 Apple Computer, Inc.", helv(11), at: NSPoint(x: 100, y: 170))
        text("All Rights Reserved. Apple and the Apple logo are trademarks of Apple", helv(9), at: NSPoint(x: 100, y: 186))
        text("Computer, Inc., registered in the U.S.A. and other countries", helv(9), at: NSPoint(x: 100, y: 197))

        let apple = RainbowAppleController.shared.appleImage()
        let h: CGFloat = 26, w = h * apple.size.width / max(1, apple.size.height)
        apple.draw(in: NSRect(x: 16, y: 212, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        text("Apple Computer, Inc.", serif(22), at: NSPoint(x: 22 + w, y: 212))
        let bold = NSFont(name: "Helvetica-Bold", size: 11) ?? .boldSystemFont(ofSize: 11)
        let boxW = "YELLOW BOX".size(withAttributes: [.font: bold]).width
        text("YELLOW BOX", bold, at: NSPoint(x: bounds.width - 10, y: 222), right: true)
        text("DEVELOPED WITH ", helv(8), at: NSPoint(x: bounds.width - 10 - boxW, y: 225), right: true, color: NSColor(white: 0.25, alpha: 1))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        (["Workspace Manager", "Release 5.1 (v341.dev)"] + RhapsodyAboutWindow.machineLines()).joined(separator: ", ")
    }
}
