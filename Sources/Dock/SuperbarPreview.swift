import AppKit
import ScreenCaptureKit

/// Windows 7's thumbnail previews above a Superbar button (Lastenheft 38, W02), measured on
/// 7-Explorer-Vorschau.png: a glass box 8 in from its cards, one card per window (213 x 149 at a
/// gap of 9) with the 16 icon, the title and, under the pointer, a red close box, and the window's
/// picture below. Without the Screen Recording permission the cards are their title rows alone.
/// Where the cards would not fit the screen readably, the group is a scrolling list of titles
/// instead (Lastenheft 41.2), chosen with the mouse or the arrows, Return and Escape.
///
/// A card stands for one window and keeps to it whatever its title or place (document 78): the
/// group is filled again in place, with its choice, its place in the list and its pictures.
final class SuperbarPreview: KeyMenuLevel {
    struct Card {
        /// The window itself, not its title: two windows may share one.
        let id: String
        let title: String
        var app = ""
        let icon: NSImage?
        /// 0 where the window has no id: then there is no picture of it either.
        var wid: CGWindowID = 0
        let activate: () -> Void
        let close: (() -> Void)?
        /// Not on the screen, so only the picture taken while it was can be shown.
        var minimized = false
        /// RetroMac's stream player: its state and three keys under the picture (W78.4).
        var player: SuperbarPlayer?
        /// What VoiceOver and the arrow keys call it.
        var spoken: String { app.isEmpty || app == title ? title : "\(app), \(title)" }
    }

    static let shared = SuperbarPreview()
    private var panel: NSPanel?
    private(set) var cardViews: [SuperbarPreviewCardView] = []
    private(set) var listView: SuperbarPreviewListView?
    private var scroll: NSScrollView?
    private var timer: Timer?
    private var monitors: [Any] = []
    private var hideWork: DispatchWorkItem?
    private var generation = 0
    /// One round of pictures at a time; what is asked for meanwhile is one more after it (W78.5).
    private var rounding = false, roundAgain = false
    private var lastRound = Date.distantPast
    /// Vista: each window's last picture, for while it is minimised; gone with the window.
    private var last: [String: NSImage] = [:]
    private var single = false
    private var anchor = NSRect.zero
    /// The card under the pointer or chosen with the arrows.
    private(set) var selected: String?
    /// The program whose windows are shown, and whether a click opened it (it then stays until a
    /// click elsewhere) rather than the pointer resting on the button.
    private(set) var owner: String?
    private(set) var sticky = false
    var isVisible: Bool { panel?.isVisible == true && !leaving }
    var onHide: (() -> Void)?
    /// The box on its way in, out or to the next button; on its way out nothing is open any more.
    private var ticker: FrameTicker?
    private var leaving = false
    private var place = NSRect.zero

    /// Windows 7's times (Bevel95's measurements): the first pictures after half a second, the next
    /// button's after 0.3 s, gone half a second after the pointer left.
    static let restDelay = 0.5, nextDelay = 0.3, leaveDelay = 0.5
    private static let fadeIn = 0.12, fadeOut = 0.15, slide = 0.365
    /// How far the box rises as it comes and sinks as it goes.
    private static let rise: CGFloat = 16

    static let cardSize = NSSize(width: 213, height: 149)
    static let headerHeight: CGFloat = 30
    static let pad: CGFloat = 8, gap: CGFloat = 9, bottomPad: CGFloat = 11
    /// The player's row of keys under its picture.
    static let keysHeight: CGFloat = 26

    /// The narrowest card whose title still reads; below it the group becomes the list.
    static let minCardWidth: CGFloat = 120
    static let listRowHeight: CGFloat = 26, listWidth: CGFloat = 300

    private init() {
        // What is open belongs to this Space and these displays.
        let gone: (Notification) -> Void = { _ in SuperbarPreview.shared.hide() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: gone)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: gone)
    }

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
    static func panelSize(count: Int, pictures: Bool, maxWidth: CGFloat, player: Bool = false) -> (size: NSSize, card: NSSize) {
        let n = CGFloat(max(1, count))
        var card = NSSize(width: cardSize.width, height: player ? cardSize.height + keysHeight : pictures ? cardSize.height : headerHeight)
        let room = (maxWidth - 2 * pad - (n - 1) * gap) / n
        if room < card.width { card.width = max(100, room) }
        return (NSSize(width: 2 * pad + n * card.width + (n - 1) * gap, height: pad + card.height + bottomPad), card)
    }

    func show(_ cards: [Card], owner: String, anchor: NSRect, barTop: CGFloat, sticky: Bool, single: Bool = false) {
        cancelHide()
        guard !cards.isEmpty, let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) ?? NSScreen.main else { return hide() }
        let open = isVisible
        let refill = open && self.owner == owner && self.single == single
        let old = refill ? shownIDs : [], ids = cards.map(\.id)
        if !refill { selected = nil }
        self.owner = owner
        self.sticky = sticky
        self.single = single
        self.anchor = anchor
        let area = screen.visibleFrame
        let asList = !Self.cardsFit(count: cards.count, maxWidth: area.width - 26)
        let kept = single && cards[0].minimized ? last[owner] : nil
        let pictures = !asList && CGPreflightScreenCaptureAccess() && (!single || !cards[0].minimized || kept != nil)
        let (cardsSize, cardSize) = Self.panelSize(count: cards.count, pictures: pictures, maxWidth: area.width - 26, player: cards.contains { $0.player != nil })
        let size = asList ? Self.listSize(count: cards.count, maxHeight: area.maxY - barTop - 16) : cardsSize
        var x = (anchor.midX - size.width / 2).rounded()
        x = min(max(x, area.minX + 13), area.maxX - 13 - size.width)
        let frame = NSRect(x: x, y: barTop + 4, width: size.width, height: size.height)
        let p = panel ?? makePanel()
        panel = p
        // Along the bar the box slides to the next button; filled again on its way, it keeps going.
        let from = p.frame, slides = open && !refill && !single && Self.moves, going = refill && ticker != nil && place == frame
        let before = slides ? picture(of: p.contentView) : nil
        if !going { settle() }
        let placed = place
        place = frame
        if old == ids, placed.size == size, asList == (listView != nil) {
            // The same windows: only their titles and states are new, and a press under way stays one.
            if !going { p.setFrame(frame, display: false) }
            if let listView { listView.cards = cards } else { for (v, c) in zip(cardViews, cards) { v.card = c } }
        } else {
            if old != ids { generation += 1; AeroPeek.shared.end(.card) }
            fill(p, frame: frame, with: cards, cardSize: cardSize, asList: asList, pictures: pictures, old: old)
        }
        if slides { slide(p, from: from, to: frame, over: before) }
        else if !open { if single || !Self.moves { p.alphaValue = Self.shown } else { comeIn(p, to: frame) } }
        p.setAccessibilityLabel(owner)
        p.ignoresMouseEvents = single   // Vista's is only looked at
        p.orderFrontRegardless()
        if let kept { cardViews.first?.picture = kept }
        if cards.contains(where: { $0.player != nil }) || (pictures && kept == nil) { startRefresh() } else { stopRefresh() }
        if sticky { watch() } else { unwatch(); if refill { scheduleHide() } }
    }

    // MARK: - Coming, going and sliding

    private static var moves: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Whole on the screen; unseen in the tests, which leave the user's screen alone.
    private static let shown: CGFloat = {
        #if DEBUG
        if NSClassFromString("XCTestCase") != nil { return 0 }
        #endif
        return 1
    }()

    /// Calls `step` with 0 to 1 over `time`, then `done`. One at a time.
    private func run(_ time: Double, _ step: @escaping (CGFloat) -> Void, done: @escaping () -> Void = {}) {
        ticker?.stop()
        let began = CACurrentMediaTime()
        step(0)
        ticker = FrameTicker(screen: panel?.screen) { [weak self] t in
            let k = min(1, (CACurrentMediaTime() - began) / time)
            step(CGFloat(k))
            guard k >= 1 else { return }
            t.stop()
            if self?.ticker === t { self?.ticker = nil }
            done()
        }
    }

    /// Whatever moves is there at once; a box on its way out is gone.
    private func settle() {
        let moving = ticker != nil
        ticker?.stop(); ticker = nil
        guard leaving else {
            if moving, let panel { panel.alphaValue = Self.shown; panel.setFrame(place, display: false) }
            (panel?.contentView as? SuperbarPreviewBoxView)?.endSlide()
            return
        }
        leaving = false
        panel?.orderOut(nil)
    }

    private func comeIn(_ p: NSPanel, to frame: NSRect) {
        run(Self.fadeIn) { t in
            let k = 1 - (1 - t) * (1 - t)
            p.alphaValue = k * Self.shown
            p.setFrameOrigin(NSPoint(x: frame.minX, y: frame.minY - (Self.rise * (1 - k)).rounded()))
        }
    }

    private func goOut(_ p: NSPanel) {
        let from = p.frame, alpha = p.alphaValue
        leaving = true
        p.ignoresMouseEvents = true
        run(Self.fadeOut, { t in
            p.alphaValue = alpha * (1 - t)
            p.setFrameOrigin(NSPoint(x: from.minX, y: from.minY - (Self.rise * t).rounded()))
        }, done: { [weak self] in self?.settle() })
    }

    /// Quick, then slow; what was shown fades into the new cards on the way.
    private func slide(_ p: NSPanel, from: NSRect, to: NSRect, over before: NSImage?) {
        let box = p.contentView as? SuperbarPreviewBoxView
        box?.beginSlide(over: before)
        p.alphaValue = Self.shown
        run(Self.slide, { t in
            let k = 1 - (1 - t) * (1 - t)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * k).rounded() }
            p.setFrame(NSRect(x: mix(from.minX, to.minX), y: to.minY, width: mix(from.width, to.width), height: mix(from.height, to.height)), display: true)
            box?.slide(k)
        }, done: { box?.endSlide() })
    }

    private func picture(of view: NSView?) -> NSImage? {
        guard let view = (view as? SuperbarPreviewBoxView)?.content, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let img = NSImage(size: view.bounds.size)
        img.addRepresentation(rep)
        return img
    }

    private var shownIDs: [String] { (listView?.cards ?? cardViews.map(\.card)).map(\.id) }

    /// New views for `cards`; what `old` had and is still there keeps its picture, its choice and its place.
    private func fill(_ p: NSPanel, frame: NSRect, with cards: [Card], cardSize: NSSize, asList: Bool, pictures: Bool, old: [String]) {
        let had = Dictionary(cardViews.compactMap { v in v.picture.map { (v.card.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let top = listView.flatMap { l -> (id: String, off: CGFloat)? in
            let y = l.visibleRect.minY, i = Int(y / Self.listRowHeight)
            return l.cards.indices.contains(i) ? (l.cards[i].id, y - l.rect(i).minY) : nil
        }
        // The chosen window went: the one that took its place is next.
        if let s = selected, !cards.contains(where: { $0.id == s }) {
            selected = sticky ? old.firstIndex(of: s).map { cards[min($0, cards.count - 1)].id } : nil
        }
        p.setFrame(frame, display: false)
        let size = frame.size
        let box = SuperbarPreviewBoxView(frame: NSRect(origin: .zero, size: size))
        box.onExit = { [weak self] in self?.scheduleHide() }
        box.onEnter = { [weak self] in self?.cancelHide() }
        // Lastenheft 41.8: the pictures are Screen Recording's, apart from choosing a window.
        if !asList && !pictures && !single { box.toolTip = "Allow Screen Recording access to see a picture of each window." }
        listView = nil; scroll = nil; cardViews = []
        if asList {
            let list = SuperbarPreviewListView(cards: cards, width: size.width - 2 * Self.pad)
            list.onChoose = { [weak self] c in self?.choose(c) }
            list.onClose = { [weak self] c in self?.close(c) }
            list.onLit = { [weak self] id in self?.selected = id }
            let s = NSScrollView(frame: NSRect(x: Self.pad, y: Self.pad, width: size.width - 2 * Self.pad, height: size.height - 2 * Self.pad))
            s.drawsBackground = false
            s.hasVerticalScroller = list.frame.height > s.frame.height
            s.autohidesScrollers = true
            s.documentView = list
            box.content.addSubview(s)
            listView = list; scroll = s
            if let top, let i = cards.firstIndex(where: { $0.id == top.id }) { list.scroll(NSPoint(x: 0, y: list.rect(i).minY + top.off)) }
            list.light(selected)
        } else { cardViews = cards.enumerated().map { i, c in
            let v = SuperbarPreviewCardView(frame: NSRect(x: Self.pad + CGFloat(i) * (cardSize.width + Self.gap), y: Self.bottomPad,
                                                          width: cardSize.width, height: cardSize.height), card: c)
            v.picture = had[c.id]
            v.lit = c.id == selected
            v.onChoose = { [weak self] c in self?.choose(c) }
            v.onClose = { [weak self] c in self?.close(c) }
            v.onPoint = { [weak self] c, part in self?.point(c, part) }
            box.content.addSubview(v)
            return v
        } }
        p.contentView = box
    }

    /// The preview and any peek are gone before the one window comes.
    private func choose(_ c: Card) { hide(); c.activate() }
    /// The others stay; the bar fills the group again once the window has really gone, which a
    /// question about unsaved work may prevent.
    private func close(_ c: Card) { AeroPeek.shared.end(.card); c.close?() }

    /// The pointer is on a part of a card, or on none. On the picture its window is peeked at; the
    /// close box and the player's keys come first (document 78, section 4).
    private func point(_ card: Card?, _ part: SuperbarPreviewCardView.Part) {
        if card?.id != selected {
            AeroPeek.shared.end(.card)
            selected = card?.id
            for v in cardViews { v.lit = v.card.id == selected }
        }
        guard let card else { return }
        switch part {
        case .close: AeroPeek.shared.stopWaiting(.card)
        case .stop, .play, .mute: AeroPeek.shared.end(.card)
        case .body:
            guard !single, !card.minimized, card.wid != 0, AeroPeek.shared.owner != .card else { return }
            // The open group has Escape already; over a fleeting one it is taken only while the view is up.
            AeroPeek.shared.rest(on: .window(card.wid), owner: .card, onEscape: sticky ? nil : { [weak self] in self?.hide() })
        }
    }

    // KeyMenuLevel: the cards from the keyboard, left and right (the list is its own level).
    var keyRows: [KeyMenuRow] { cardViews.map { KeyMenuRow(label: $0.card.spoken) } }
    var keyHighlight: Int? { cardViews.firstIndex { $0.card.id == selected } }
    func setKeyHighlight(_ i: Int) { point(cardViews[i].card, .body) }
    func activateKeyRow(_ i: Int) { choose(cardViews[i].card) }

    /// Vista's pictures belong to one window each: a window that went takes its own along.
    func keep(owners: Set<String>) {
        last = last.filter { owners.contains($0.key) }
        if let owner, owner.hasPrefix("window:"), !owners.contains(owner) { hide() }
    }

    /// At once, or fading where the pointer just went away.
    func hide(fading: Bool = false) {
        if leaving { return fading ? () : settle() }
        cancelHide()
        stopRefresh()
        unwatch()
        AeroPeek.shared.end(.card)
        generation += 1
        cardViews = []; listView = nil; scroll = nil; selected = nil
        let was = panel?.isVisible == true
        settle()
        if was, fading, !single, Self.moves, let panel { goOut(panel) } else { panel?.orderOut(nil) }
        owner = nil; sticky = false
        if was { onHide?() }
    }

    /// The pointer left the button or the box: Windows waited a moment, so the way from one to the other keeps it open.
    func scheduleHide() {
        guard !sticky else { return }
        cancelHide()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let p = self.panel, !p.frame.contains(NSEvent.mouseLocation), !self.anchor.contains(NSEvent.mouseLocation) else { return }
            self.hide(fading: true)
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.leaveDelay, execute: work)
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

    /// Opened by a click: one pair of mouse monitors and the keys, however often the group is filled again.
    private func watch() {
        guard monitors.isEmpty else { return }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.hide() }) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            guard let self, e.window !== self.panel else { return e }
            // A click on a program's button is the button's to handle (it toggles the box).
            let hit = e.window is DockWindow ? e.window?.contentView?.hitTest(e.locationInWindow) as? TaskButtonView : nil
            if hit?.windowCount == nil { self.hide() }
            return e
        }) {
            monitors.append(l)
        }
        MenuKeyboard.attach("superbarList", sideways: { [weak self] in self?.listView == nil },
                            levels: { [weak self] in
                                guard let self, self.isVisible else { return [] }
                                return [self.listView ?? self]
                            }, close: { [weak self] _ in self?.hide() })
    }

    private func unwatch() {
        guard !monitors.isEmpty else { return }
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        MenuKeyboard.detach("superbarList")
    }

    // MARK: - Pictures

    /// A player's state and film ten times a second at most, every other picture once a second.
    private func startRefresh() {
        let every: TimeInterval = cardViews.contains { $0.card.player != nil } ? 0.1 : 1
        if timer?.timeInterval != every {
            stopRefresh()
            let t = Timer(timeInterval: every, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        if cardViews.contains(where: { $0.picture == nil }) { lastRound = .distantPast }
        tick()
    }

    private func stopRefresh() { timer?.invalidate(); timer = nil; roundAgain = false }

    private func tick() {
        for v in cardViews { v.readPlayer() }
        if Date().timeIntervalSince(lastRound) > 0.95 { capture() }
    }

    /// Each card's window, captured at the card's picture size through its window number. A film the
    /// player itself hands over needs no capture.
    private func capture() {
        guard !rounding else { roundAgain = true; return }
        guard CGPreflightScreenCaptureAccess() else { return }
        let targets = cardViews.filter { $0.card.wid != 0 && !$0.hasOwnFrame && !($0.card.minimized && $0.picture != nil) }.map { ($0.card.id, $0.card.wid, $0.pictureRect.size) }
        guard !targets.isEmpty else { return }
        rounding = true; lastRound = Date()
        let gen = generation, scale = panel?.backingScaleFactor ?? 2
        Task { @MainActor in
            if let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) {
                for (id, wid, size) in targets {
                    guard gen == self.generation, self.timer != nil else { break }
                    guard let w = content.windows.first(where: { $0.windowID == wid }) else { continue }
                    let img = await ScreenCaptureManager.captureThumbnail(w, points: size, scale: scale)
                    if gen == self.generation, let img, let v = self.cardViews.first(where: { $0.card.id == id }) {
                        v.picture = img
                        if self.single, let owner = self.owner { self.last[owner] = img }
                    }
                }
            }
            self.rounding = false
            if self.roundAgain, self.timer != nil { self.roundAgain = false; self.capture() }
        }
    }
}

/// The glass box behind the cards: (109,156,184) glass, a dark (53,76,92) edge and a light line inside it.
final class SuperbarPreviewBoxView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    /// The cards, in the middle of the box while it changes its size.
    let content: NSView
    private var before: NSImageView?

    override init(frame: NSRect) {
        content = NSView(frame: NSRect(origin: .zero, size: frame.size))
        super.init(frame: frame)
        addSubview(content)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        for v in [content, before].compactMap({ $0 }) { v.setFrameOrigin(NSPoint(x: ((newSize.width - v.frame.width) / 2).rounded(), y: 0)) }
        needsDisplay = true
    }

    /// What the last button's box showed, over the new cards until it has faded.
    func beginSlide(over picture: NSImage?) {
        guard let picture else { return }
        let v = NSImageView(frame: NSRect(origin: .zero, size: picture.size))
        v.image = picture
        v.setAccessibilityElement(false)
        addSubview(v, positioned: .below, relativeTo: content)
        before = v
        slide(0)
    }
    func slide(_ k: CGFloat) { before?.alphaValue = 1 - k; content.alphaValue = before == nil ? 1 : k }
    func endSlide() { before?.removeFromSuperview(); before = nil; content.alphaValue = 1 }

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

/// One window's card: lighter glass, brighter under the pointer, the close box only then. The
/// stream player's has its state over the picture's foot and three keys under it.
final class SuperbarPreviewCardView: NSView {
    enum Part { case body, close, stop, play, mute }
    var card: SuperbarPreview.Card { didSet { label(); needsDisplay = true } }
    var picture: NSImage? { didSet { if picture !== oldValue { needsDisplay = true } } }
    var onChoose: ((SuperbarPreview.Card) -> Void)?
    var onClose: ((SuperbarPreview.Card) -> Void)?
    /// The part under the pointer; no card once it has left.
    var onPoint: ((SuperbarPreview.Card?, Part) -> Void)?
    var lit = false { didSet { if lit != oldValue { needsDisplay = true } } }
    /// The picture comes from the player, not from the screen.
    private(set) var hasOwnFrame = false
    private(set) var state = StreamPlayerState()
    private var format: String?
    private var pressed: Part?
    private var hot: Part? { didSet { if hot != oldValue { needsDisplay = true } } }

    init(frame: NSRect, card: SuperbarPreview.Card) {
        self.card = card
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        readPlayer()
        label()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var keys: CGFloat { card.player == nil ? 0 : SuperbarPreview.keysHeight }
    var pictureRect: NSRect {
        NSRect(x: 8, y: 5 + keys, width: bounds.width - 16, height: max(0, bounds.height - SuperbarPreview.headerHeight - 5 - keys))
    }
    private var closeRect: NSRect { NSRect(x: bounds.maxX - 22, y: bounds.maxY - 24, width: 17, height: 17) }
    /// Stop, Pause or Resume and Mute: three touching fields of 24 x 26 in the middle of the row.
    func keyRect(_ p: Part) -> NSRect {
        guard card.player != nil, let i = [Part.stop, .play, .mute].firstIndex(of: p) else { return .zero }
        return NSRect(x: (bounds.midX - 36).rounded() + CGFloat(i) * 24, y: 1, width: 24, height: SuperbarPreview.keysHeight)
    }
    func part(at p: NSPoint) -> Part? {
        guard bounds.contains(p) else { return nil }
        if card.close != nil, closeRect.contains(p) { return .close }
        return [Part.stop, .play, .mute].first { keyRect($0).contains(p) } ?? .body
    }

    // MARK: The player

    /// Asked to play and not heard from yet: the middle key waits.
    var connecting: Bool { state.playing && !state.failed && !state.status.isEmpty }
    private var status: String { state.failed ? L("Not available") : connecting ? L("Connecting…") : state.playing ? L("Playing") : L("Paused") }

    func readPlayer() {
        guard let player = card.player else { return }
        let s = player.playerState
        if s.shown != state.shown || player.sourceFormat != format { state = s; format = player.sourceFormat; label(); needsDisplay = true }
        let own = player.previewFrame(fitting: pictureRect.size, scale: window?.backingScaleFactor ?? 2)
        hasOwnFrame = own != nil
        if let own { picture = own }
    }

    /// A key's command goes to this player alone; the card stays and no program comes forward.
    func press(_ p: Part) {
        guard let player = card.player else { return }
        switch p {
        case .stop: player.stop()
        case .play:
            guard !connecting, !state.failed else { return }
            player.togglePlay()
        case .mute: player.toggleMute()
        default: return
        }
        readPlayer()
        MenuKeyboard.announce(p == .mute ? (state.muted ? L("Muted") : L("Sound on")) : status)
    }

    private func spoken(_ p: Part) -> String {
        switch p {
        case .stop: return String(format: L("Stop %@"), card.title)
        case .play: return String(format: L(state.playing ? "Pause %@" : "Resume %@"), card.title)
        default: return String(format: L(state.muted ? "Unmute %@" : "Mute %@"), card.title)
        }
    }

    private func label() {
        setAccessibilityLabel(card.spoken)
        setAccessibilityValue(card.player == nil ? nil : status)
    }
    override func accessibilityPerformPress() -> Bool { onChoose?(card); return true }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        var out = card.player == nil ? [] : [Part.stop, .play, .mute].map { p in
            NSAccessibilityCustomAction(name: spoken(p)) { [weak self] in self?.press(p); return true }
        }
        if card.close != nil {
            out.append(NSAccessibilityCustomAction(name: L("Close window")) { [weak self] in
                if let self { self.onClose?(self.card) }
                return true
            })
        }
        return out.isEmpty ? nil : out
    }

    // MARK: The mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { point(part(at: convert(event.locationInWindow, from: nil))) }
    override func mouseExited(with event: NSEvent) { point(nil) }
    func point(_ p: Part?) { hot = p; onPoint?(p == nil ? nil : card, p ?? .body) }
    override func mouseDown(with event: NSEvent) { pressed = part(at: convert(event.locationInWindow, from: nil)); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let p = part(at: convert(event.locationInWindow, from: nil)), was = pressed
        pressed = nil; needsDisplay = true
        guard let p, p == was else { return }
        switch p {
        case .body: onChoose?(card)
        case .close: onClose?(card)
        default: press(p)
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        // Measured: the card (152,175,196), under the pointer (173,197,216), its edge (210,227,236).
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        NSColor.white.withAlphaComponent(lit ? 0.44 : 0.29).setFill(); path.fill()
        NSColor.white.withAlphaComponent(0.69).setStroke(); path.lineWidth = 1; path.stroke()
        let top = bounds.maxY - SuperbarPreview.headerHeight, closes = lit && card.close != nil
        card.icon?.draw(in: NSRect(x: 8, y: top + 7, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1)
        let font = NSFont(name: "Segoe UI", size: 12) ?? .systemFont(ofSize: 12)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        let titleRight = closes ? closeRect.minX - 4 : bounds.width - 8
        (card.title as NSString).draw(in: NSRect(x: 30, y: top + 7, width: max(0, titleRight - 30), height: 16),
                                      withAttributes: [.font: font, .foregroundColor: NSColor.black, .paragraphStyle: para])
        if closes { drawClose() }
        if card.player != nil { drawPlayer() } else if let picture { draw(picture, in: pictureRect) }
    }

    private func draw(_ picture: NSImage, in r: NSRect) {
        guard r.height > 0, picture.size.width > 0, picture.size.height > 0 else { return }
        let s = min(r.width / picture.size.width, r.height / picture.size.height, 1)
        let size = NSSize(width: picture.size.width * s, height: picture.size.height * s)
        picture.draw(in: NSRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height))
    }

    /// The picture on black with the state along its foot, then the keys: Windows Media Player 7's
    /// silver ones, made small (78-Streamplayer/WMP7.png).
    private func drawPlayer() {
        let r = pictureRect, c = WMP7Skin.rgb
        c(0x0A1422).setFill(); r.fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        if let picture { draw(picture, in: r) }
        else { card.icon?.draw(in: NSRect(x: r.midX - 24, y: r.midY - 12, width: 48, height: 48), from: .zero, operation: .sourceOver, fraction: 1) }
        NSGraphicsContext.restoreGraphicsState()
        let foot = NSRect(x: r.minX, y: r.minY, width: r.width, height: 24)
        c(0x0A1A2C).withAlphaComponent(0.92).setFill(); foot.fill()
        // Bars while it plays, two beams at rest, nothing while it is still being fetched.
        var x = foot.minX + 8
        if state.playing, !connecting, !state.failed {
            c(0x7FE3F5).setFill()
            for (i, h) in [5, 8, 6, 10, 7].enumerated() { NSRect(x: x + CGFloat(i) * 3, y: foot.minY + 7, width: 2, height: CGFloat(h)).fill() }
            x += 20
        } else if !connecting, !state.failed {
            c(0xE8C49A).setFill()
            for i in 0..<2 { NSRect(x: x + CGFloat(i) * 4, y: foot.minY + 8, width: 2, height: 8).fill() }
            x += 12
        }
        func text(_ s: String, _ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: NSFont(name: "Segoe UI", size: size) ?? .systemFont(ofSize: size), .foregroundColor: NSColor.white])
        }
        let word = text(status, 11), end = x + word.size().width
        word.draw(at: NSPoint(x: x, y: foot.midY - word.size().height / 2))
        if let format {
            let t = text(format, 10), at = foot.maxX - 8 - t.size().width
            if at > end + 8 { t.draw(at: NSPoint(x: at, y: foot.midY - t.size().height / 2)) }
        }
        NSColor.black.withAlphaComponent(0.55).setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
        drawKeys(c)
    }

    private func drawKeys(_ c: (UInt32) -> NSColor) {
        func down(_ p: Part) -> Bool { pressed == p && hot == p }
        func round(_ r: NSRect, _ from: UInt32, _ to: UInt32, _ angle: CGFloat = -45) { NSGradient(starting: c(from), ending: c(to))?.draw(in: NSBezierPath(ovalIn: r), angle: angle) }
        let a = keyRect(.stop), m = keyRect(.play), z = keyRect(.mute)
        let tray = NSRect(x: a.minX, y: a.midY - 10, width: 72, height: 20)
        NSGraphicsContext.saveGraphicsState()
        let light = NSShadow(); light.shadowColor = NSColor.white.withAlphaComponent(0.8); light.shadowOffset = NSSize(width: 0, height: -1); light.set()
        let pill = NSBezierPath(roundedRect: tray, xRadius: 10, yRadius: 10)
        c(0xBDBABD).setFill(); pill.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: c(0x9C99A4), ending: c(0xDAD8DE))?.draw(in: pill, angle: -90)
        // Stop: the small oval leaning left.
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform(); t.translateX(by: a.midX, yBy: a.midY); t.rotate(byDegrees: 12); t.concat()
        round(NSRect(x: -8, y: -9.5, width: 16, height: 19), 0x6A6973, 0x8B8994)
        round(NSRect(x: -7, y: -8.5, width: 14, height: 17), down(.stop) ? 0x8B8994 : hot == .stop ? 0xFFFFFF : 0xE6E2E6, down(.stop) ? 0xD5D2D5 : 0xA4A1AC)
        c(0x4A4852).setFill(); NSRect(x: -3, y: -4.5, width: 8, height: 8).fill()
        c(0xF6F2F6).setFill(); NSRect(x: -4, y: -3.5, width: 8, height: 8).fill()
        NSGraphicsContext.restoreGraphicsState()
        // Pause or Resume: the round one over the tray.
        let orb = NSRect(x: m.midX - 12.5, y: m.midY - 12.5, width: 25, height: 25), ready = !connecting && !state.failed
        round(orb, 0xCDCACD, 0xCDCACD)
        round(orb.insetBy(dx: 1, dy: 1), 0x5A595A, 0x5A595A)
        let lit = hot == .play && ready
        round(orb.insetBy(dx: 2, dy: 2), down(.play) && ready ? 0x737173 : lit ? 0xB6B4D5 : 0xD5D2D5, down(.play) && ready ? 0xA4A1B4 : lit ? 0x5A5998 : 0x737173)
        func glyph(_ dx: CGFloat, _ dy: CGFloat) {
            if state.playing {
                for x: CGFloat in [-4, 1] { NSRect(x: m.midX + x + dx, y: m.midY - 5 + dy, width: 3, height: 10).fill() }
            } else {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: m.midX - 4 + dx, y: m.midY - 6 + dy)); p.line(to: NSPoint(x: m.midX + 7 + dx, y: m.midY + dy)); p.line(to: NSPoint(x: m.midX - 4 + dx, y: m.midY + 6 + dy)); p.close()
                p.fill()
            }
        }
        c(0x393839).withAlphaComponent(ready ? 1 : 0.4).setFill(); glyph(1, -1)
        c(0xF6F2F6).withAlphaComponent(ready ? 1 : 0.5).setFill(); glyph(0, 0)
        // Mute: the player's own speaker, crossed out while there is no sound.
        let side: CGFloat = 16
        WMP7Skin.speaker.draw(in: NSRect(x: z.midX - side / 2 - 1, y: z.midY - side / 2, width: side, height: side), from: .zero, operation: .sourceOver,
                              fraction: hot == .mute ? 1 : 0.85)
        if state.muted {
            c(0xC02020).setStroke()
            let x = NSBezierPath(), q = NSRect(x: z.midX - 5, y: z.midY - 5, width: 10, height: 10); x.lineWidth = 2; x.lineCapStyle = .round
            x.move(to: NSPoint(x: q.minX, y: q.minY)); x.line(to: NSPoint(x: q.maxX, y: q.maxY)); x.move(to: NSPoint(x: q.minX, y: q.maxY)); x.line(to: NSPoint(x: q.maxX, y: q.minY)); x.stroke()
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
    /// The same windows with new titles; other windows need another list.
    var cards: [SuperbarPreview.Card] { didSet { needsDisplay = true } }
    var onChoose: ((SuperbarPreview.Card) -> Void)?
    var onClose: ((SuperbarPreview.Card) -> Void)?
    var onLit: ((String?) -> Void)?
    private var lit: Int? { didSet { if lit != oldValue { needsDisplay = true; onLit?(lit.map { cards[$0].id }) } } }
    func light(_ id: String?) { lit = cards.firstIndex { $0.id == id } }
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
    var keyRows: [KeyMenuRow] { cards.map { KeyMenuRow(label: $0.spoken) } }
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
            e.setAccessibilityLabel(cards[i].spoken)
            e.setAccessibilityFrameInParentSpace(rect(i))
            e.setAccessibilityParent(self)
            if cards[i].close != nil {
                e.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: L("Close window")) { [weak self] in
                    if let self, self.cards.indices.contains(i) { self.onClose?(self.cards[i]) }
                    return true
                }])
            }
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
