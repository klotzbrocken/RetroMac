import AppKit
import ScreenCaptureKit

/// Windows 7's thumbnail previews above a Superbar button (Lastenheft 38, W02), measured on
/// 7-Explorer-Vorschau.png: a glass box 8 in from its cards, one card per window (213 x 149 at a
/// gap of 9) with the 16 icon, the title and, under the pointer, a red close box, and the window's
/// picture below. Without the Screen Recording permission the cards are their title rows alone.
/// Where the cards would not fit the screen readably, the group is a scrolling list of titles
/// instead (Lastenheft 41.2), chosen with the mouse or the arrows, Return and Escape.
final class SuperbarPreview {
    struct Card {
        let title: String
        let icon: NSImage?
        let axWindow: AXUIElement?
        let own: NSWindow?
        let activate: () -> Void
        let close: (() -> Void)?
        /// Vista: not on the screen, so only the picture taken while it was can be shown.
        var minimized = false
    }

    static let shared = SuperbarPreview()
    private var panel: NSPanel?
    private var cardViews: [SuperbarPreviewCardView] = []
    private var listView: SuperbarPreviewListView?
    private var timer: Timer?
    private var monitors: [Any] = []
    private var hideWork: DispatchWorkItem?
    private var generation = 0
    /// Vista: each window's last picture, for while it is minimised; gone with the window.
    private var last: [String: NSImage] = [:]
    private var single = false
    /// The program whose windows are shown, and whether a click opened it (it then stays until a
    /// click elsewhere) rather than the pointer resting on the button.
    private(set) var owner: String?
    private(set) var sticky = false
    var isVisible: Bool { panel?.isVisible == true }
    var onHide: (() -> Void)?

    static let cardSize = NSSize(width: 213, height: 149)
    static let headerHeight: CGFloat = 30
    static let pad: CGFloat = 8, gap: CGFloat = 9, bottomPad: CGFloat = 11

    /// The narrowest card whose title still reads; below it the group becomes the list.
    static let minCardWidth: CGFloat = 120
    static let listRowHeight: CGFloat = 26, listWidth: CGFloat = 300

    /// Whether `count` cards fit `maxWidth` at a readable width.
    static func cardsFit(count: Int, maxWidth: CGFloat) -> Bool {
        let n = CGFloat(max(1, count))
        return 2 * pad + n * minCardWidth + (n - 1) * gap <= maxWidth
    }

    /// The list's box: a row per window, at most as many as `maxHeight` holds (the rest scrolls).
    static func listSize(count: Int, maxHeight: CGFloat) -> NSSize {
        let fit = max(1, Int((maxHeight - 2 * pad) / listRowHeight))
        return NSSize(width: listWidth, height: 2 * pad + CGFloat(min(max(1, count), fit)) * listRowHeight)
    }

    /// The box's size for `count` cards at most `maxWidth` wide: the cards shrink before they leave the screen.
    static func panelSize(count: Int, pictures: Bool, maxWidth: CGFloat) -> (size: NSSize, card: NSSize) {
        let n = CGFloat(max(1, count))
        var card = NSSize(width: cardSize.width, height: pictures ? cardSize.height : headerHeight)
        let room = (maxWidth - 2 * pad - (n - 1) * gap) / n
        if room < card.width { card.width = max(100, room) }
        return (NSSize(width: 2 * pad + n * card.width + (n - 1) * gap, height: pad + card.height + bottomPad), card)
    }

    func show(_ cards: [Card], owner: String, anchor: NSRect, barTop: CGFloat, sticky: Bool, single: Bool = false) {
        cancelHide()
        timer?.invalidate(); timer = nil
        guard !cards.isEmpty, let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) ?? NSScreen.main else { return }
        self.owner = owner
        self.sticky = sticky
        generation += 1
        let area = screen.visibleFrame
        let asList = !Self.cardsFit(count: cards.count, maxWidth: area.width - 26)
        self.single = single
        let kept = single && cards[0].minimized ? last[owner] : nil
        let pictures = !asList && CGPreflightScreenCaptureAccess() && (!single || !cards[0].minimized || kept != nil)
        let (cardsSize, cardSize) = Self.panelSize(count: cards.count, pictures: pictures, maxWidth: area.width - 26)
        let size = asList ? Self.listSize(count: cards.count, maxHeight: area.maxY - barTop - 16) : cardsSize
        var x = (anchor.midX - size.width / 2).rounded()
        x = min(max(x, area.minX + 13), area.maxX - 13 - size.width)
        let frame = NSRect(x: x, y: barTop + 4, width: size.width, height: size.height)
        let p = panel ?? makePanel()
        p.setFrame(frame, display: false)
        let box = SuperbarPreviewBoxView(frame: NSRect(origin: .zero, size: size))
        box.onExit = { [weak self] in self?.scheduleHide() }
        box.onEnter = { [weak self] in self?.cancelHide() }
        // Lastenheft 41.8: the pictures are Screen Recording's, apart from choosing a window.
        if !asList && !pictures && !single { box.toolTip = "Allow Screen Recording access to see a picture of each window." }
        MenuKeyboard.detach("superbarList")
        listView = nil
        if asList {
            let list = SuperbarPreviewListView(cards: cards, width: size.width - 2 * Self.pad)
            list.onChoose = { [weak self] c in self?.hide(); c.activate() }
            list.onClose = { [weak self] c in self?.hide(); c.close?() }
            let scroll = NSScrollView(frame: NSRect(x: Self.pad, y: Self.pad, width: size.width - 2 * Self.pad, height: size.height - 2 * Self.pad))
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = list.frame.height > scroll.frame.height
            scroll.autohidesScrollers = true
            scroll.documentView = list
            box.addSubview(scroll)
            listView = list
            cardViews = []
        } else { cardViews = cards.enumerated().map { i, c in
            let v = SuperbarPreviewCardView(frame: NSRect(x: Self.pad + CGFloat(i) * (cardSize.width + Self.gap), y: Self.bottomPad,
                                                          width: cardSize.width, height: cardSize.height), card: c)
            v.onChoose = { [weak self] in self?.hide(); c.activate() }
            v.onClose = c.close.map { close in { [weak self] in self?.hide(); close() } }
            box.addSubview(v)
            return v
        } }
        p.contentView = box
        p.setAccessibilityLabel(cards.first.map { _ in owner })
        p.ignoresMouseEvents = single   // Vista's is only looked at
        p.orderFrontRegardless()
        panel = p
        if let kept { cardViews.first?.picture = kept } else if pictures { capture(); startRefresh() }
        if sticky { watchOutsideClicks() }
        if let list = listView, sticky {
            MenuKeyboard.attach("superbarList", levels: { [weak list] in list.map { [$0] } ?? [] }, close: { [weak self] _ in self?.hide() })
        }
    }

    /// Vista's pictures belong to one window each: a window that went takes its own along.
    func keep(owners: Set<String>) {
        last = last.filter { owners.contains($0.key) }
        if let owner, owner.hasPrefix("window:"), !owners.contains(owner) { hide() }
    }

    func hide() {
        cancelHide()
        timer?.invalidate(); timer = nil
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        MenuKeyboard.detach("superbarList")
        generation += 1
        cardViews = []; listView = nil
        let was = panel?.isVisible == true
        panel?.orderOut(nil)
        owner = nil; sticky = false
        if was { onHide?() }
    }

    /// The pointer left the button or the box: Windows waited a moment, so the way from one to the other keeps it open.
    func scheduleHide() {
        guard !sticky else { return }
        cancelHide()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let p = self.panel, !p.frame.contains(NSEvent.mouseLocation) else { return }
            self.hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func cancelHide() { hideWork?.cancel(); hideWork = nil }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: 26)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        #if DEBUG
        if NSClassFromString("XCTestCase") != nil { p.alphaValue = 0 }   // tests leave the user's screen alone
        #endif
        return p
    }

    private func watchOutsideClicks() {
        let inside: () -> Bool = { [weak self] in self?.panel?.frame.contains(NSEvent.mouseLocation) == true }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.hide() }) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { [weak self] e in
            if e.type == .keyDown { if e.keyCode == 53 { self?.hide(); return nil }; return e }   // Escape
            // A click on the taskbar button itself is the button's to handle (it toggles the box).
            if !inside(), !(e.window is DockWindow) { self?.hide() }
            return e
        }) {
            monitors.append(l)
        }
    }

    // MARK: - Pictures

    private func startRefresh() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.capture() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Each card's window, captured at the card's picture size: other programs' windows through
    /// their Accessibility element, RetroMac's own through their window number.
    private func capture() {
        let gen = generation
        let targets: [(SuperbarPreviewCardView, CGWindowID)] = cardViews.compactMap { v in
            if let own = v.card.own { return own.windowNumber > 0 ? (v, CGWindowID(own.windowNumber)) : nil }
            guard let ax = v.card.axWindow else { return nil }
            var wid: CGWindowID = 0
            return axUIElementGetWindow?(ax, &wid) == .success && wid != 0 ? (v, wid) : nil
        }
        guard !targets.isEmpty else { return }
        let scale = panel?.backingScaleFactor ?? 2
        Task { @MainActor in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return }
            for (view, wid) in targets {
                guard gen == self.generation, let w = content.windows.first(where: { $0.windowID == wid }) else { continue }
                let img = await ScreenCaptureManager.captureThumbnail(w, points: view.pictureRect.size, scale: scale)
                if gen == self.generation, let img {
                    view.picture = img
                    if self.single, let owner = self.owner { self.last[owner] = img }
                }
            }
        }
    }
}

/// The glass box behind the cards: (109,156,184) glass, a dark (53,76,92) edge and a light line inside it.
final class SuperbarPreviewBoxView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        NSColor(srgbRed: 109 / 255, green: 156 / 255, blue: 184 / 255, alpha: 0.9).setFill(); path.fill()
        NSColor(srgbRed: 172 / 255, green: 186 / 255, blue: 192 / 255, alpha: 0.8).setStroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 4, yRadius: 4)
        inner.lineWidth = 1; inner.stroke()
        NSColor(srgbRed: 53 / 255, green: 76 / 255, blue: 92 / 255, alpha: 1).setStroke()
        path.lineWidth = 1; path.stroke()
    }
}

/// One window's card: lighter glass, brighter under the pointer, the close box only then.
final class SuperbarPreviewCardView: NSView {
    let card: SuperbarPreview.Card
    var picture: NSImage? { didSet { needsDisplay = true } }
    var onChoose: (() -> Void)?
    var onClose: (() -> Void)?
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressedClose = false

    init(frame: NSRect, card: SuperbarPreview.Card) {
        self.card = card
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(card.title)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var pictureRect: NSRect {
        NSRect(x: 8, y: 5, width: bounds.width - 16, height: max(0, bounds.height - SuperbarPreview.headerHeight - 5))
    }
    private var closeRect: NSRect { NSRect(x: bounds.maxX - 22, y: bounds.maxY - 24, width: 17, height: 17) }

    override func accessibilityPerformPress() -> Bool { onChoose?(); return true }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        onClose.map { close in [NSAccessibilityCustomAction(name: L("Close window")) { close(); return true }] }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) {
        pressedClose = onClose != nil && closeRect.contains(convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p) else { return }
        if pressedClose { if closeRect.contains(p) { onClose?() } } else { onChoose?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Measured: the card (152,175,196), under the pointer (173,197,216), its edge (210,227,236).
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        NSColor.white.withAlphaComponent(hovered ? 0.44 : 0.29).setFill(); path.fill()
        NSColor.white.withAlphaComponent(0.69).setStroke(); path.lineWidth = 1; path.stroke()
        let top = bounds.maxY - SuperbarPreview.headerHeight
        card.icon?.draw(in: NSRect(x: 8, y: top + 7, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1)
        let font = NSFont(name: "Segoe UI", size: 12) ?? .systemFont(ofSize: 12)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let titleRight = hovered && onClose != nil ? closeRect.minX - 4 : bounds.width - 8
        (card.title as NSString).draw(in: NSRect(x: 30, y: top + 7, width: max(0, titleRight - 30), height: 16),
                                      withAttributes: [.font: font, .foregroundColor: NSColor.black, .paragraphStyle: para])
        if hovered && onClose != nil { drawClose() }
        if let picture, pictureRect.height > 0 {
            let s = min(pictureRect.width / picture.size.width, pictureRect.height / picture.size.height, 1)
            let size = NSSize(width: picture.size.width * s, height: picture.size.height * s)
            picture.draw(in: NSRect(x: pictureRect.midX - size.width / 2, y: pictureRect.midY - size.height / 2,
                                    width: size.width, height: size.height))
        }
    }

    /// Windows 7's red close box: a red gradient, a dark red edge and a white cross.
    private func drawClose() {
        let r = closeRect
        let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        NSGradient(starting: NSColor(srgbRed: 0.75, green: 0.22, blue: 0.15, alpha: 1),
                   ending: NSColor(srgbRed: 0.91, green: 0.55, blue: 0.47, alpha: 1))?.draw(in: path, angle: 90)
        NSColor(srgbRed: 0.45, green: 0.12, blue: 0.08, alpha: 1).setStroke(); path.lineWidth = 1; path.stroke()
        let x = NSBezierPath()
        x.move(to: NSPoint(x: r.minX + 5.5, y: r.minY + 5.5)); x.line(to: NSPoint(x: r.maxX - 5.5, y: r.maxY - 5.5))
        x.move(to: NSPoint(x: r.minX + 5.5, y: r.maxY - 5.5)); x.line(to: NSPoint(x: r.maxX - 5.5, y: r.minY + 5.5))
        x.lineWidth = 2; x.lineCapStyle = .round
        NSColor.white.setStroke(); x.stroke()
    }
}

/// The group as a list of titles where its cards would not fit (Lastenheft 41.2): a row per window
/// with its icon and title, lit under the pointer or the arrow keys, the close box on the lit row.
final class SuperbarPreviewListView: NSView, KeyMenuLevel {
    let cards: [SuperbarPreview.Card]
    var onChoose: ((SuperbarPreview.Card) -> Void)?
    var onClose: ((SuperbarPreview.Card) -> Void)?
    private var lit: Int? { didSet { if lit != oldValue { needsDisplay = true } } }
    private var pressedClose = false
    private let font = NSFont(name: "Segoe UI", size: 12) ?? .systemFont(ofSize: 12)

    init(cards: [SuperbarPreview.Card], width: CGFloat) {
        self.cards = cards
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: CGFloat(cards.count) * SuperbarPreview.listRowHeight))
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: CGFloat(i) * SuperbarPreview.listRowHeight, width: bounds.width, height: SuperbarPreview.listRowHeight) }
    private func closeRect(_ i: Int) -> NSRect { let r = rect(i); return NSRect(x: r.maxX - 22, y: r.midY - 8.5, width: 17, height: 17) }
    private func row(at p: NSPoint) -> Int? { let i = Int(p.y / SuperbarPreview.listRowHeight); return cards.indices.contains(i) ? i : nil }

    // KeyMenuLevel: the arrows, Return and Escape through MenuKeyboard; the lit row stays in view.
    var keyRows: [KeyMenuRow] { cards.map { KeyMenuRow(label: $0.title) } }
    var keyHighlight: Int? { lit }
    func setKeyHighlight(_ i: Int) { lit = i; scrollToVisible(rect(i)) }
    func activateKeyRow(_ i: Int) { onChoose?(cards[i]) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { lit = row(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { lit = nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        pressedClose = row(at: p).map { cards[$0].close != nil && closeRect($0).contains(p) } ?? false
    }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let i = row(at: p) else { return }
        if pressedClose { if closeRect(i).contains(p) { onClose?(cards[i]) } } else { onChoose?(cards[i]) }
    }

    override func accessibilityChildren() -> [Any]? {
        cards.indices.map { i in
            let e = NSAccessibilityElement()
            e.setAccessibilityRole(.button)
            e.setAccessibilityLabel(cards[i].title)
            e.setAccessibilityFrameInParentSpace(rect(i))
            e.setAccessibilityParent(self)
            return e
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        for (i, c) in cards.enumerated() where rect(i).intersects(dirtyRect) {
            let r = rect(i)
            if i == lit {
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 1.5), xRadius: 3, yRadius: 3)
                NSColor.white.withAlphaComponent(0.44).setFill(); path.fill()
                NSColor.white.withAlphaComponent(0.69).setStroke(); path.lineWidth = 1; path.stroke()
            }
            c.icon?.draw(in: NSRect(x: r.minX + 6, y: r.midY - 8, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1,
                         respectFlipped: true, hints: nil)
            let right = i == lit && c.close != nil ? closeRect(i).minX - 4 : r.maxX - 6
            (c.title as NSString).draw(in: NSRect(x: r.minX + 28, y: r.midY - 8, width: max(0, right - r.minX - 28), height: 17),
                                       withAttributes: [.font: font, .foregroundColor: NSColor.black, .paragraphStyle: para])
            if i == lit && c.close != nil {
                let b = closeRect(i)
                let path = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
                NSColor(srgbRed: 0.8, green: 0.3, blue: 0.22, alpha: 1).setFill(); path.fill()
                NSColor(srgbRed: 0.45, green: 0.12, blue: 0.08, alpha: 1).setStroke(); path.lineWidth = 1; path.stroke()
                let x = NSBezierPath()
                x.move(to: NSPoint(x: b.minX + 5.5, y: b.minY + 5.5)); x.line(to: NSPoint(x: b.maxX - 5.5, y: b.maxY - 5.5))
                x.move(to: NSPoint(x: b.minX + 5.5, y: b.maxY - 5.5)); x.line(to: NSPoint(x: b.maxX - 5.5, y: b.minY + 5.5))
                x.lineWidth = 2; x.lineCapStyle = .round
                NSColor.white.setStroke(); x.stroke()
            }
        }
    }
}
