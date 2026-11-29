import AppKit

/// Longhorn 4051's build stamp in the bottom right corner above the taskbar (Bild 4): two white
/// lines, right-aligned. Information only: it takes no clicks and lies under every window.
final class LonghornWatermark {
    static let shared = LonghornWatermark()
    static let lines = ("Windows® Code Name \"Longhorn\"", "Evaluation copy. Build 4051.idx02.031001-1340")
    private var panel: NSPanel?
    private var screenObserver: NSObjectProtocol?

    func update() {
        guard RetroFrameTheme.isLonghorn, !AppSettings.shared.dockOnly, let screen = NSScreen.screens.first else {
            panel?.orderOut(nil); panel = nil
            if let o = screenObserver { NotificationCenter.default.removeObserver(o); screenObserver = nil }
            return
        }
        let view = panel?.contentView as? StampView ?? StampView(frame: .zero)
        let size = view.fittingSize
        var right = screen.frame.maxX - 6
        if SidebarController.shared.isShown { right -= SidebarController.shared.panelWidth }
        let bottom = (DockController.shared.barScreenFrame.map { $0.maxY } ?? screen.visibleFrame.minY) + 4
        let frame = NSRect(x: right - size.width, y: bottom, width: size.width, height: size.height)
        if panel == nil {
            let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.contentView = view
            panel = p
            screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.update() }   // after the taskbar has settled
            }
        }
        panel?.setFrame(frame, display: true)
        panel?.orderFrontRegardless()
    }

    private final class StampView: NSView {
        private static let shadow: NSShadow = { let s = NSShadow(); s.shadowColor = NSColor(white: 0, alpha: 0.8); s.shadowOffset = NSSize(width: 1, height: -1); s.shadowBlurRadius = 1; return s }()
        private let bold: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Tahoma-Bold", size: 11) ?? .boldSystemFont(ofSize: 11), .foregroundColor: NSColor.white, .shadow: StampView.shadow]
        private let plain: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Tahoma", size: 11) ?? .systemFont(ofSize: 11), .foregroundColor: NSColor.white, .shadow: StampView.shadow]
        override var fittingSize: NSSize {
            let a = (LonghornWatermark.lines.0 as NSString).size(withAttributes: bold), b = (LonghornWatermark.lines.1 as NSString).size(withAttributes: plain)
            return NSSize(width: ceil(max(a.width, b.width)) + 2, height: ceil(a.height + b.height) + 2)
        }
        override func draw(_ dirtyRect: NSRect) {
            let a = (LonghornWatermark.lines.0 as NSString).size(withAttributes: bold), b = (LonghornWatermark.lines.1 as NSString).size(withAttributes: plain)
            (LonghornWatermark.lines.1 as NSString).draw(at: NSPoint(x: bounds.maxX - b.width - 1, y: 1), withAttributes: plain)
            (LonghornWatermark.lines.0 as NSString).draw(at: NSPoint(x: bounds.maxX - a.width - 1, y: 1 + b.height), withAttributes: bold)
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityLabel() -> String? { "\(LonghornWatermark.lines.0), \(LonghornWatermark.lines.1)" }
    }
}
