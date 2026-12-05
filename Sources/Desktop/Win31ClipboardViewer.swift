import AppKit
import Carbon.HIToolbox

/// Windows 3.1's Clipboard Viewer (Main group): what the Mac's clipboard holds now, text or a
/// picture, in a Win 3.1 window that follows each copy while it is open.
final class Win31ClipboardViewer {
    static let shared = Win31ClipboardViewer()

    private var panel: Win31DialogPanel?
    private var timer: Timer?
    private var seen = -1

    func show() {
        if let panel { panel.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let view = Win31ClipboardView()
        view.onClose = { [weak self] in self?.close() }
        panel = Win31DialogView.present(view)
        refresh()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func close() {
        timer?.invalidate(); timer = nil
        panel?.orderOut(nil); panel = nil
        seen = -1
    }

    private func refresh() {
        let pb = NSPasteboard.general
        guard pb.changeCount != seen, let view = panel?.contentView as? Win31ClipboardView else { return }
        seen = pb.changeCount
        view.show(text: pb.string(forType: .string), image: NSImage(pasteboard: pb))
    }
}

final class Win31ClipboardView: Win31DialogView {
    private let scroll = NSScrollView()
    private let text = NSTextView()
    private let picture = NSImageView()

    init() {
        super.init(title: "Clipboard Viewer", size: NSSize(width: 480, height: 320))
        let well = clientRect.insetBy(dx: 1, dy: 1)
        scroll.frame = well
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        text.isEditable = false
        text.isSelectable = true
        text.font = Win31Chrome.font(size: 12, bold: false)
        text.textContainerInset = NSSize(width: 4, height: 4)
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.frame = NSRect(origin: .zero, size: well.size)
        scroll.documentView = text
        addSubview(scroll)
        picture.frame = well
        picture.imageScaling = .scaleProportionallyDown
        picture.isHidden = true
        addSubview(picture)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(text string: String?, image: NSImage?) {
        if let string {
            text.string = string
            scroll.isHidden = false; picture.isHidden = true
        } else if let image {
            picture.image = image
            scroll.isHidden = true; picture.isHidden = false
        } else {
            text.string = ""
            scroll.isHidden = false; picture.isHidden = true
        }
        setAccessibilityValue(string ?? (image == nil ? "Empty" : "Picture"))
    }

    override func draw(_ dirtyRect: NSRect) {
        drawChrome()
        NSColor.white.setFill(); clientRect.fill()
    }

    override func mouseDown(with event: NSEvent) { _ = handleChromeClick(event) }

    override func keyDown(with event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { onClose?() } else { super.keyDown(with: event) }
    }
}
