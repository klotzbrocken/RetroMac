import AppKit

/// Librarian, RetroMac's reading of NeXT's: it searched the files on the machine by their words;
/// here the Mac's Spotlight index finds files whose names hold the text (Lastenheft 44, NX03).
/// A field, Return searches, the hits in the File Viewer's grid: one click selects, a
/// double-click or Return opens, a folder in the File Viewer.
final class NextLibrarianController {
    static let shared = NextLibrarianController()
    static let changed = Notification.Name("RetroMacNextLibrarianChanged")
    private var window: NSPanel?
    private var view: NextLibrarianView?
    private init() {}

    var isOpen: Bool { window?.isVisible == true }

    func show() {
        if let w = window { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); view?.focusField(); return }
        let panel = KeyableWidgetPanel(contentRect: NSRect(x: 0, y: 0, width: 452, height: 380),
                                       styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .floating
        let root = NextWindowFrameView(title: "Librarian", onClose: { [weak self] in self?.close() })
        let v = NextLibrarianView(frame: root.contentRect())
        root.embed(v)
        panel.contentView = root
        if let f = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: f.midX - 160, y: f.midY - 220)) }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = panel; view = v
        v.focusField()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    func close() {
        view?.stop()
        window?.orderOut(nil); window = nil; view = nil
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}

final class NextLibrarianView: NSView, NSTextFieldDelegate {
    private let field = NSTextField()
    private let scroll = NSScrollView()
    private let grid = NextFileGridView(frame: .zero)
    private let scroller = NextScroller()
    private let search = SpotlightSearch()
    private var status = "Type a word and press Return"
    private let topH: CGFloat = 54

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.font = NeXTChrome.labelFont(13)
        field.isBordered = true; field.isBezeled = true; field.bezelStyle = .squareBezel
        field.placeholderString = "Find"
        field.setAccessibilityLabel("Find")
        field.delegate = self
        field.target = self; field.action = #selector(find)
        addSubview(field)
        scroll.hasVerticalScroller = false; scroll.hasHorizontalScroller = false
        scroll.drawsBackground = true; scroll.backgroundColor = NeXTChrome.face; scroll.borderType = .noBorder
        grid.opensOnDoubleClick = true
        scroll.documentView = grid
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        scroller.attach(to: scroll); addSubview(scroller)
        layoutParts()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); layoutParts() }

    func focusField() { window?.makeFirstResponder(field) }
    func stop() { search.cancel() }

    private var pane: NSRect { NSRect(x: 2, y: topH, width: bounds.width - 4, height: bounds.height - topH - 2) }
    private func layoutParts() {
        field.frame = NSRect(x: 10, y: 8, width: bounds.width - 20, height: 22)
        let p = pane.insetBy(dx: 2, dy: 2)
        scroller.frame = NSRect(x: p.minX, y: p.minY, width: 18, height: p.height)
        scroll.frame = NSRect(x: p.minX + 18, y: p.minY, width: p.width - 18, height: p.height)
        grid.relayout(width: scroll.contentSize.width)
        scroller.refresh()
    }

    @objc private func find() {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        status = "Searching…"; needsDisplay = true
        search.run(text, limit: 200) { [weak self] groups in self?.show(groups.flatMap(\.items)) }
    }

    // Tab and the down arrow go from the field to the hits, where Return opens the selection.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard sel == #selector(insertTab(_:)) || sel == #selector(moveDown(_:)) else { return false }
        window?.makeFirstResponder(grid); return true
    }

    private func show(_ hits: [SpotlightSearch.Hit]) {
        let items = hits.map { hit -> NextFileItem in
            let u = hit.url
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            let isFolder = v?.isDirectory == true && v?.isPackage != true
            let icon = NSWorkspace.shared.icon(forFile: u.path); icon.size = NSSize(width: 48, height: 48)
            return NextFileItem(name: hit.name, icon: icon, url: u,
                                action: { if isFolder { NextAppsWindowController.shared.show(folder: u) } else { NSWorkspace.shared.open(u) } })
        }
        grid.setItems(items, emptyDash: false)
        grid.relayout(width: scroll.contentSize.width)
        scroll.contentView.scroll(to: .zero)
        scroller.refresh()
        status = items.isEmpty ? "Nothing found" : (items.count == 1 ? "1 file found" : "\(items.count) files found")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NeXTChrome.face.setFill(); ctx.fill(bounds)
        let a: [NSAttributedString.Key: Any] = [.font: NeXTChrome.labelFont(12), .foregroundColor: NSColor.black]
        (status as NSString).draw(at: NSPoint(x: 10, y: 35), withAttributes: a)
        NeXTChrome.bevel(pane, raised: false, flipped: true, in: ctx)
    }
}
