import AppKit

// MARK: - Desktop Configuration and Set Video (the Options menu)

/// The Falcon's Options menu had Desktop Configuration and Set Video (`gem-desktop-configuration.png`,
/// `gem-video.png`). RetroMac's versions keep their layout, a label and a pop-up box per row, but
/// offer only what works here: the theme's window settings, the real free memory, and the theme's
/// scale in place of the video mode, since the Mac's own resolution stays as it is. OK applies.
extension GEMDialog {
    static func desktopConfiguration() {
        let st = AppSettings.shared
        let modes = ["era", "outline", "live"]
        let free = SystemSampler.vmStats().map { (UInt64($0.free_count) + UInt64($0.inactive_count) + UInt64($0.speculative_count)) * UInt64(vm_kernel_page_size) }
        let view = GEMOptionsView(title: "DESKTOP CONFIGURATION", rows: [
            .init(label: "Window borders:", choices: ["On", "Off"], value: st.themeWindowBorders ? 0 : 1),
            .init(label: "Title bars:", choices: ["On", "Off"], value: st.themeTitleBars ? 0 : 1),
            .init(label: "Moving windows:", choices: ["As the era did", "Outline", "Whole window"], value: modes.firstIndex(of: st.titleBarDragMode) ?? 0),
        ], notes: free.map { ["System Free Memory:  \($0) bytes"] } ?? [])
        present(view, size: view.preferredSize, title: "Desktop Configuration") { close in
            view.finish = { choice in
                close(choice)
                guard choice == 0 else { return }
                let r = view.rows.map(\.value)
                if st.themeWindowBorders != (r[0] == 0) { st.themeWindowBorders = r[0] == 0 }
                if st.themeTitleBars != (r[1] == 0) { st.themeTitleBars = r[1] == 0 }
                if st.titleBarDragMode != modes[r[2]] { st.titleBarDragMode = modes[r[2]] }
            }
        }
    }

    /// The theme's scale, named as such; Settings › Desktop resolution is the same choice.
    static func setVideo() {
        let st = AppSettings.shared
        let scales = ["original", "half"]
        let view = GEMOptionsView(title: "SET VIDEO DISPLAY", rows: [
            .init(label: "Theme scale:", choices: ["TOS original", "50%"], value: st.gemResolution == "half" ? 1 : 0),
        ], notes: ["The Mac's own resolution stays."])
        present(view, size: view.preferredSize, title: "Set Video Display") { close in
            view.finish = { choice in
                close(choice)
                guard choice == 0, st.gemResolution != scales[view.rows[0].value] else { return }
                st.gemResolution = scales[view.rows[0].value]   // didSet rebuilds the desktop at the new scale
            }
        }
    }
}

/// A GEM dialog of labelled pop-up boxes, as TOS 4 drew them: a white box in a black line with a
/// two-unit shadow, the choice centred in it; a click opens the choices over it, the current one ticked.
final class GEMOptionsView: GEMView {
    struct Row { let label: String; let choices: [String]; var value: Int }
    let title: String
    private(set) var rows: [Row]
    let notes: [String]
    var finish: ((Int) -> Void)?
    private var pressed: Int?
    private let buttons = ["OK", "Cancel"]

    init(title: String, rows: [Row], notes: [String]) {
        self.title = title; self.rows = rows; self.notes = notes
        super.init(frame: .zero)
    }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var labelW: CGFloat { rows.map { GEMChrome.textWidth($0.label) }.max() ?? 0 }
    private var boxW: CGFloat { (rows.flatMap(\.choices).map { GEMChrome.textWidth($0) }.max() ?? 0) + 24 }
    private var notesY: CGFloat { 48 + CGFloat(rows.count) * 32 }
    var preferredSize: NSSize {
        let w = max(labelW + 8 + boxW + 2, GEMChrome.textWidth(title), notes.map { GEMChrome.textWidth($0) }.max() ?? 0, 2 * 74 + 30) + 48
        return NSSize(width: w, height: notesY + CGFloat(notes.count) * 16 + (notes.isEmpty ? 0 : 16) + 26 + 18)
    }
    func boxRect(_ i: Int) -> NSRect {
        let left = ((bounds.width - (labelW + 8 + boxW + 2)) / 2).rounded()
        return NSRect(x: left + labelW + 8, y: 44 + CGFloat(i) * 32, width: boxW, height: 20)
    }
    func buttonRect(_ i: Int) -> NSRect {
        NSRect(x: (bounds.midX - (2 * 74 + 30) / 2).rounded() + CGFloat(i) * 104, y: bounds.height - 18 - 26, width: 74, height: 26)
    }

    override func draw(_ dirtyRect: NSRect) {
        GEMChrome.dialog(bounds)
        GEMChrome.text(title, at: NSPoint(x: (bounds.midX - GEMChrome.textWidth(title) / 2).rounded(), y: 14))
        for (i, row) in rows.enumerated() {
            let b = boxRect(i)
            GEMChrome.text(row.label, at: NSPoint(x: b.minX - 8 - GEMChrome.textWidth(row.label), y: b.minY + 2))
            NSColor.black.setFill(); b.offsetBy(dx: 2, dy: 2).fill()
            NSColor.white.setFill(); b.fill()
            GEMChrome.outline(b)
            let t = row.choices[row.value]
            GEMChrome.text(t, at: NSPoint(x: (b.midX - GEMChrome.textWidth(t) / 2).rounded(), y: b.minY + 2))
        }
        let x = rows.indices.first.map { boxRect($0).minX - 8 - labelW } ?? 24
        for (i, n) in notes.enumerated() { GEMChrome.text(n, at: NSPoint(x: x, y: notesY + CGFloat(i) * 16)) }
        for (i, b) in buttons.enumerated() { GEMChrome.button(buttonRect(i), title: b, isDefault: i == 0, pressed: pressed == i) }
    }

    func choose(_ i: Int, _ value: Int) { rows[i].value = value; needsDisplay = true }

    /// The choices over the box, the current one level with it.
    private func popUp(_ i: Int) {
        guard let window else { return }
        let box = window.convertToScreen(convert(boxRect(i), to: nil))
        let anchor = NSRect(x: box.minX, y: box.maxY + CGFloat(rows[i].value * 16) * GEMChrome.scale, width: box.width, height: 0)
        let items = rows[i].choices.indices.map { j in
            PlatinumMenuItem.action(rows[i].choices[j], ticked: j == rows[i].value) { [weak self] in self?.choose(i, j) }
        }
        PlatinumMenuController.shared.show(items, below: anchor, look: .gem)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = rows.indices.first(where: { boxRect($0).contains(p) }) { popUp(i); return }
        if let i = buttons.indices.first(where: { buttonRect($0).contains(p) }) { pressed = i; needsDisplay = true }
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let was = pressed
        pressed = nil; needsDisplay = true
        if let i = was, buttonRect(i).contains(p) { finish?(i) }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: finish?(0)
        case 53: finish?(1)
        default: super.keyDown(with: event)
        }
    }

    /// VoiceOver: each box says its label and choice and steps to the next choice; then OK and Cancel.
    private var axParts: [AccessibleHotspot] = []
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { window?.title }
    override func accessibilityChildren() -> [Any]? {
        var parts = rows.indices.map { i in
            AccessibleHotspot.make(in: self, label: "\(rows[i].label) \(rows[i].choices[rows[i].value])", rect: boxRect(i)) { [weak self] in
                guard let self else { return }
                self.choose(i, (self.rows[i].value + 1) % self.rows[i].choices.count)
            }
        }
        parts += buttons.indices.map { i in AccessibleHotspot.make(in: self, label: buttons[i], rect: buttonRect(i)) { [weak self] in self?.finish?(i) } }
        axParts = parts
        return parts
    }
}
