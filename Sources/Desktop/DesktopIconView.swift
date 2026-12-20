import AppKit

/// A single desktop icon: image + label, with Mac OS 9-style label selection and double-click action.
final class DesktopIconView: NSView {

    let entry: DockThemeConfig.DesktopIconEntry

    weak var target: AnyObject?
    var action: Selector?

    private let imageView: NSImageView
    private let label: NSTextField
    private let iconSize: CGFloat
    private var isSelected = false { didSet { if selectedImage != nil { needsLayout = true }; if windowsStyle, isSelected != oldValue { showWholeName() } } }
    /// Windows 98's selection (`desktopStyle`): the name white on navy with a dotted frame, all of
    /// its lines shown while it is selected.
    var windowsStyle = false
    /// Copland D11E4's: the picture itself darkens and the name goes white on black, on a plate
    /// that hugs its 12 px line; the Trash keeps the state it is in.
    var coplandStyle = false
    private var darkened: (of: NSImage, image: NSImage)?
    var selected: Bool { isSelected }
    private var isPixelated: Bool

    private var emptyImage: NSImage
    private var fullImage: NSImage?
    /// The selected picture (AmigaOS): shown instead of the highlight behind the name.
    var selectedImage: NSImage?

    /// The theme's label plate colour, drawn behind the text (nil: shadowed white text).
    private let labelPlate: NSColor?
    /// The theme's measured line pitch and icon-to-plate distance (`DesktopLabelStyle`).
    private let labelLineHeight: CGFloat?
    private let labelGap: CGFloat?

    init(entry: DockThemeConfig.DesktopIconEntry, image: NSImage, fullImage: NSImage?,
         iconSize: CGFloat, isPixelated: Bool, labelStyle: DockThemeConfig.DesktopLabelStyle? = nil) {
        self.entry = entry
        self.iconSize = iconSize
        self.isPixelated = isPixelated
        self.emptyImage = image
        self.fullImage = fullImage
        self.labelPlate = labelStyle?.background.map { NSColor.fromHex($0) }
        self.labelLineHeight = labelStyle?.lineHeight
        self.labelGap = labelStyle?.gap
        defer { if entry.type == "floppy" || entry.type == "trash" { registerForDraggedTypes([.fileURL]) } }   // files dropped onto the disk or the Trash

        // Image view
        imageView = NSImageView()
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        if isPixelated {
            imageView.wantsLayer = true
            imageView.layer?.magnificationFilter = .nearest
            imageView.layer?.minificationFilter = .nearest
        }

        // Label
        label = NSTextField(labelWithString: entry.name)
        // Windows 95 to 2000 named their icons in the same 8-point font as the taskbar and menus.
        label.font = Win9xText.isActive ? Win9xText.font(size: 11 * (Win9xText.hasSizeSteps ? CGFloat(AppSettings.shared.effectiveDesktopIconScale) : 1))
                                          : RetroFonts.mac(12) ?? .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byWordWrapping     // wrap to a second line instead of clipping
        label.maximumNumberOfLines = 2
        label.cell?.wraps = true
        label.cell?.truncatesLastVisibleLine = true
        label.backgroundColor = .clear
        label.drawsBackground = false

        if let style = labelStyle {
            // The theme's own lettering: its font, its colour, and no shadow — the plate
            // behind the text (drawn in `draw`) is what keeps it readable.
            if let name = style.font, let f = RetroFonts.named(name, size: style.size ?? 16) {
                switch name {   // both lack letters: a name with one of those is set whole in the face next to it
                case "FindersKeepers": label.font = RetroFonts.covering(entry.name, f, else: NSFont(name: "Geneva", size: 9))
                case "ChiKareGo2": label.font = RetroFonts.covering(entry.name, f, else: RetroFonts.charcoal(12))
                default: label.font = f
                }
            }
            label.textColor = style.color.map { NSColor.fromHex($0) } ?? .black
            if style.shadow == true {
                let shadow = NSShadow()
                shadow.shadowColor = .black
                shadow.shadowOffset = NSSize(width: 1, height: -1)
                shadow.shadowBlurRadius = 0
                label.shadow = shadow
            }
            if let pitch = style.lineHeight {
                let para = NSMutableParagraphStyle()
                para.alignment = .center; para.lineBreakMode = .byWordWrapping
                para.minimumLineHeight = pitch; para.maximumLineHeight = pitch
                label.attributedStringValue = NSAttributedString(string: entry.name, attributes: [
                    .font: label.font as Any, .foregroundColor: label.textColor as Any, .paragraphStyle: para])
            }
        } else {
            // Drop shadow on label text for readability on desktop
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
            shadow.shadowOffset = NSSize(width: 1, height: -1)
            shadow.shadowBlurRadius = 2
            label.shadow = shadow
        }

        super.init(frame: .zero)

        addSubview(imageView)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width
        let imgX = (w - iconSize) / 2
        let imgY = bounds.height - iconSize - 2
        imageView.frame = NSRect(x: imgX, y: imgY, width: iconSize, height: iconSize)
        // A selected picture bigger than the icon (Rhapsody's grey plate, 66 × 52 behind a 48 × 48
        // motif) is drawn at its own size, its origin 9 left and 2 up, so the motif stays put.
        if isSelected, let sel = selectedImage, let px = sel.representations.first?.pixelsWide,
           let normal = emptyImage.representations.first?.pixelsWide, px > normal, normal > 0 {
            let k = iconSize / CGFloat(normal), h = CGFloat(sel.representations.first?.pixelsHigh ?? 0)
            imageView.frame = NSRect(x: imgX - 9 * k, y: imgY + iconSize + 2 * k - h * k, width: CGFloat(px) * k, height: h * k)
        }

        // Room for the two lines the name may wrap to, in whatever font the theme gives it;
        // exactly the two-line plate where the theme measured its lines.
        let labelH = (labelLineHeight.map { 2 * $0 + 2 } ?? max(30, 2 * lineHeight + 4)) + nameOverflow
        // Label hugs the icon; the remaining cell space below becomes spacing to the
        // NEXT row (instead of a growing icon→label gap). A plate needs a little more air
        // than shadowed text, or it touches the icon. (`gap` counts from the cell's 2 pt top margin.)
        let gap: CGFloat = labelGap.map { $0 + 2 } ?? (labelPlate == nil ? 4 : 9)
        let labelY = max(0, bounds.height - iconSize - gap - labelH)
        // Windows wrapped a name at the icon grid's width; elsewhere it may spill 8 pt each side.
        let spill: CGFloat = Win9xText.isActive ? 2 : 8
        label.frame = NSRect(x: -spill, y: labelY, width: w + 2 * spill, height: labelH)
        if RetroFrameTheme.isRhapsody { fitMiddle() }
    }

    /// Rhapsody kept a long name inside its two lines by shortening it in the middle; the whole
    /// name stays in the tooltip and for VoiceOver.
    private func fitMiddle() {
        let name = entry.name
        guard let cell = label.cell?.copy() as? NSCell else { return }
        let attrs = label.attributedStringValue.length > 0 ? label.attributedStringValue.attributes(at: 0, effectiveRange: nil) : [:]
        func height(_ s: String) -> CGFloat {
            cell.attributedStringValue = NSAttributedString(string: s, attributes: attrs)
            return cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 10_000)).height
        }
        var shown = name
        if height(name) > lineHeight * 2.5 {
            var keep = name.count - 1
            repeat {
                shown = String(name.prefix((keep + 1) / 2)) + "\u{2026}" + String(name.suffix(keep / 2))
                keep -= 1
            } while keep > 2 && height(shown) > lineHeight * 2.5
            toolTip = name
        }
        if label.stringValue != shown { label.attributedStringValue = NSAttributedString(string: shown, attributes: attrs) }
    }

    /// How far a selected Windows icon has grown downwards for the lines of its name two cannot hold.
    private var nameOverflow: CGFloat = 0
    private func showWholeName() {
        label.maximumNumberOfLines = isSelected ? 0 : 2
        var overflow: CGFloat = 0
        if isSelected, let cell = label.cell?.copy() as? NSCell {
            let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 10_000)).height
            overflow = max(0, ceil(needed) - 2 * lineHeight)
        }
        let grow = overflow - nameOverflow
        nameOverflow = overflow
        layer?.zPosition = isSelected ? 1 : 0
        guard grow != 0 else { return }
        frame = NSRect(x: frame.minX, y: frame.minY - grow, width: frame.width, height: frame.height + grow)
        needsLayout = true
    }

    /// One line of the label as its own cell lays it out (a pixel font's metrics say less
    /// than it draws).
    private var lineHeight: CGFloat {
        if let labelLineHeight { return labelLineHeight }
        guard let cell = label.cell else { return 16 }
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 10_000, height: 10_000)).height)
    }

    /// The name's lines as the label wraps them, measured by the label's own cell, so the plate
    /// and the highlight cover exactly what is drawn: `(widest line, number of lines)`.
    private func laidOutText() -> (width: CGFloat, lines: Int) {
        guard let cell = label.cell?.copy() as? NSCell else { return (label.frame.width, 1) }
        let wrapWidth = label.frame.width
        func size(_ s: String, width: CGFloat) -> NSSize {
            cell.stringValue = s
            return cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000))
        }
        let one = lineHeight
        let name = label.stringValue   // Rhapsody may have shortened it (fitMiddle)
        let single = size(name, width: 10_000).width
        guard size(name, width: wrapWidth).height > one * 1.5 else { return (single, 1) }
        // Two lines: the first takes words while they fit on one line, the rest wraps.
        let words = name.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var first = ""
        var n = 0
        for (k, w) in words.enumerated() {
            let candidate = k == 0 ? w : first + " " + w
            if k > 0, size(candidate, width: wrapWidth).height > one * 1.5 { break }
            first = candidate; n = k + 1
        }
        let rest = words.dropFirst(n).joined(separator: " ")
        guard n > 0, !rest.isEmpty else { return (min(single, wrapWidth), 2) }   // one long word, broken
        return (max(size(first, width: 10_000).width, min(size(rest, width: 10_000).width, wrapWidth)), 2)
    }

    /// The rectangle hugging the label's text as it is actually laid out — one or two lines,
    /// as wide as the longer line — for the plate and the highlight.
    private var textRect: NSRect {
        let lf = label.frame
        let (textW, lines) = laidOutText()
        if coplandStyle {
            let w = min(ceil(textW), lf.width), h = CGFloat(lines) * lineHeight
            return NSRect(x: (lf.midX - w / 2).rounded(), y: lf.maxY - h, width: w, height: h)
        }
        let w = min(ceil(textW) + 4, lf.width)
        let h = CGFloat(lines) * lineHeight + nameOverflow + 2
        // The label is TOP-aligned in its frame, so anchor to its top to hug the text. The
        // highlight may lean 2 pt above the frame; the plate stays inside it, clear of the icon.
        let lift: CGFloat = labelPlate == nil ? 2 : 0
        return NSRect(x: lf.midX - w / 2, y: lf.maxY - h + lift, width: w, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let selectedImage {
            imageView.image = isSelected ? selectedImage : emptyImage
            if let plate = labelPlate { plate.setFill(); textRect.fill() }
            return
        }
        if coplandStyle {
            let shown = (trashFull ? fullImage : nil) ?? emptyImage
            if isSelected, darkened?.of !== shown { darkened = (shown, CoplandFolder.darkened(shown)) }
            imageView.image = isSelected ? darkened?.image : shown
            (isSelected ? NSColor.black : labelPlate ?? .white).setFill()
            textRect.fill()
            let ink: NSColor = isSelected ? .white : .black
            if label.attributedStringValue.length > 0, label.textColor != ink {
                let s = NSMutableAttributedString(attributedString: label.attributedStringValue)
                s.addAttribute(.foregroundColor, value: ink, range: NSRange(location: 0, length: s.length))
                label.textColor = ink
                label.attributedStringValue = s
            }
        } else if windowsStyle, isSelected {
            NSColor(srgbRed: 0, green: 0, blue: 0.5, alpha: 1).setFill()
            textRect.fill()
            let frame = NSBezierPath(rect: textRect.insetBy(dx: 0.5, dy: 0.5))
            frame.setLineDash([1, 1], count: 2, phase: 0)
            NSColor.white.setStroke(); frame.stroke()
        } else if isSelected {
            // Highlight hugs the LABEL TEXT only (the word), not the full two-line cell.
            // System 7.1's Finder: the name inverts, white on black, whatever the colours.
            if Mac256.active {
                Mac256.black.setFill()
                textRect.fill()
                label.textColor = Mac256.white
            } else {
                NSColor.selectedContentBackgroundColor.withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: textRect, xRadius: 3, yRadius: 3).fill()
            }
        } else if let plate = labelPlate {
            // Mac OS 9: the name sits on a plate of the label colour, square-cornered.
            if Mac256.active { label.textColor = Mac256.black }
            plate.setFill()
            textRect.fill()
        }
    }

    // MARK: - Trash State

    private var trashFull = false
    func setTrashFull(_ isFull: Bool) {
        if coplandStyle { trashFull = isFull; needsDisplay = true; return }
        imageView.image = (isFull ? fullImage : nil) ?? emptyImage
    }

    // Drag + context menu (desktop icon customization)
    var onMoved: ((DesktopIconView) -> Void)?
    var onContextMenu: ((DesktopIconView, NSEvent) -> Void)?
    private var dragOffset: NSPoint?
    private var dragHome = NSPoint.zero
    private var didDrag = false

    // MARK: - Mouse Handling

    // MARK: The floppy's icon takes files, as the Finder's disk icon did

    private func droppedFiles(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        guard ["floppy", "trash"].contains(entry.type), !droppedFiles(info).isEmpty else { return [] }
        select(); return entry.type == "trash" ? .delete : .copy
    }
    override func draggingExited(_ info: NSDraggingInfo?) { if ["floppy", "trash"].contains(entry.type) { deselect() } }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let urls = droppedFiles(info)
        // Files dropped on the Trash go into the Mac's own, where the Finder can put them back.
        if entry.type == "trash", !urls.isEmpty {
            deselect()
            NSWorkspace.shared.recycle(urls) { _, error in if error != nil { DispatchQueue.main.async { NSSound.beep() } } }
            return true
        }
        guard entry.type == "floppy", !urls.isEmpty, let disk = FloppyDrive.shared.inserted else { return false }
        deselect()
        let into = disk.files
        let message: String
        switch FloppyDrive.shared.check(urls, into: into) {
        case .ok: FloppyDrive.shared.write(urls, into: into); return true
        // The Finder's own sentence (Microsoft KB Q129507 quotes it).
        case .notEnoughSpace(let n), .directoryFull(let n):
            let k = max(1, (FloppyDrive.shared.overrun(urls, into: into) + 1023) / 1024)
            message = "There is not enough room on the disk \u{201C}\(disk.label)\u{201D} to copy \u{201C}\(n)\u{201D} (an additional \(k)K must be thrown away first)."
        case .unsupported(let n): message = "\u{201C}\(n)\u{201D} could not be copied: a disk takes no aliases or packages."
        }
        let a = NSAlert(); a.alertStyle = .warning; a.messageText = message; a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        return false
    }

    override func mouseDown(with event: NSEvent) {
        // Deselect all siblings first
        if let parent = superview {
            for sibling in parent.subviews {
                if let iconView = sibling as? DesktopIconView, iconView !== self {
                    iconView.deselect()
                }
            }
        }

        isSelected = true
        RhapsodyMenuBarController.shared.desktopClicked(in: window)   // a click on the desktop gives the Workspace its menus and the keyboard
        needsDisplay = true
        didDrag = false
        dragHome = frame.origin
        if let parent = superview {
            let m = parent.convert(event.locationInWindow, from: nil)
            dragOffset = NSPoint(x: m.x - frame.minX, y: m.y - frame.minY)
        }

        if event.clickCount >= 2 {
            if let target = target, let action = action {
                NSApp.sendAction(action, to: target, from: self)
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let off = dragOffset, let parent = superview else { return }
        didDrag = true
        let m = parent.convert(event.locationInWindow, from: nil)
        var o = NSPoint(x: m.x - off.x, y: m.y - off.y)
        o.x = max(0, min(o.x, parent.bounds.width - frame.width))
        o.y = max(0, min(o.y, parent.bounds.height - frame.height))
        setFrameOrigin(o)
        if let program, let window { _ = DockController.shared.offerProgram(program, at: window.convertPoint(toScreen: event.locationInWindow)) }
    }

    /// The program this shortcut stands for, which Quick Launch takes as well.
    private var program: String? { entry.type == "app" ? entry.bundleID : nil }

    override func mouseUp(with event: NSEvent) {
        if didDrag {
            // Onto the taskbar: the program may be pinned there, the shortcut stays where it was.
            if let program, let window, DockController.shared.dropProgram(program, at: window.convertPoint(toScreen: event.locationInWindow)) {
                setFrameOrigin(dragHome)
            } else { onMoved?(self) }
        }
        dragOffset = nil; didDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        // AmigaOS: the right button is the menu button; the icon under it is the one the
        // Icons menu works on, so it is selected first.
        if AmigaScreenBarController.shared.beginMenus() {
            superview?.subviews.compactMap { $0 as? DesktopIconView }.filter { $0 !== self }.forEach { $0.deselect() }
            isSelected = true; needsDisplay = true
            return
        }
        onContextMenu?(self, event)
    }

    // VoiceOver: a button that opens what a double-click opens, with the icon's menu.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { entry.name }
    override func accessibilityPerformPress() -> Bool {
        guard let target, let action else { return false }
        return NSApp.sendAction(action, to: target, from: self)
    }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let e = syntheticRightClick() else { return false }
        onContextMenu?(self, e); return true
    }

    /// Select this icon too (the Workbench's Select contents), the others staying selected.
    func select() {
        guard !isSelected else { return }
        isSelected = true
        needsDisplay = true
    }

    /// Deselect this icon.
    func deselect() {
        guard isSelected else { return }
        isSelected = false
        needsDisplay = true
    }
}
