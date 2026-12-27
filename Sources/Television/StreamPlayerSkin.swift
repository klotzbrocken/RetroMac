import AppKit

/// What a theme player shows (Lastenheft Stream-Player): the stream's name, whether it plays,
/// where it is, what can be sought, the volume and a line of status.
struct StreamPlayerState: Equatable {
    var title = ""
    var playing = false
    var status = ""                       // "Buffering…", an error; empty while all is well
    var failed = false
    var time: Double = 0                  // seconds into the stream
    var range: ClosedRange<Double>? = nil // the seekable span; nil = live with nothing to seek
    var volume: Float = 1
    var muted = false
    var isWeb = false                     // a web page: its own controls, the player draws only the frame

    /// What a player can show: times to the second.
    var shown: StreamPlayerState {
        var s = self
        s.time = time.rounded(.down)
        s.range = range.map { $0.lowerBound.rounded(.down)...$0.upperBound.rounded(.down) }
        return s
    }
}

/// The window behind a theme player: the one playback session the player drives.
protocol StreamPlayerControls: AnyObject {
    func togglePlay()
    func stop()
    func seek(to seconds: Double)
    func step(_ seconds: Double)
    /// Rewind (-1) or Forward (+1) held down: winds until `endScan`. Only where the stream can be sought.
    func beginScan(direction: Int)
    func endScan()
    func setVolume(_ v: Float)
    func toggleMute()
    func toggleFullscreen()
    /// Green: between the frame the window had and one that fits what plays (Lastenheft 81, P2-03).
    func zoomPlayer()
    func closePlayer()
    func minimizePlayer()
    func retry()
    /// The window's own menu (channels, shader, window mode), for a player's menu bar.
    func channelMenu() -> NSMenu
    /// The channel `offset` places along the channel list from the one playing; nil where there is none.
    func neighbourChannel(_ offset: Int) -> String?
    func switchChannel(_ offset: Int)
}

extension StreamPlayerControls {
    func neighbourChannel(_ offset: Int) -> String? { nil }
    func switchChannel(_ offset: Int) {}
}

/// Holding Rewind or Forward (Lastenheft Stream-Player: the players scanned while a button was held).
enum StreamScan {
    /// A press shorter than this is a click: one ten-second step.
    static let holdDelay: TimeInterval = 0.3
    /// How fast a held button winds: twice normal speed, four times after two seconds.
    static func rate(scanningFor t: TimeInterval) -> Double { t < 2 ? 2 : 4 }
}

/// A theme's media player drawn around the stream (Lastenheft Stream-Player, sections 1–6). It
/// carries the window's one title bar; the stream's own view (`media`) sits in `mediaRect` and is
/// never rebuilt, so switching between the normal window and the player keeps the session.
class StreamPlayerSkinView: NSView {
    weak var controls: StreamPlayerControls?
    /// The window pushes the state four times a second; the player is drawn again only when
    /// something it shows changed (the time in whole seconds), as every redraw runs on the main
    /// thread the CRT shader draws the picture on.
    var state = StreamPlayerState() {
        didSet {
            if state.shown != oldValue.shown { needsDisplay = true }
            if state.isWeb != oldValue.isWeb { needsLayout = true }
        }
    }
    var isFront = true { didSet { if isFront != oldValue { needsDisplay = true } } }
    let media: NSView

    required init(media: NSView) {
        self.media = media
        super.init(frame: .zero)
        addSubview(media)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func layout() { super.layout(); media.frame = mediaRect }

    /// Where the picture goes, in this view's (flipped) coordinates.
    var mediaRect: NSRect { bounds }
    /// The smallest window that keeps every control reachable.
    var minimumSize: NSSize { NSSize(width: 320, height: 240) }
    /// The window frame around a picture of `media` points.
    func frameSize(forMedia size: NSSize) -> NSSize { size }

    /// A film of shape `aspect` as large as fits in `well`, centred, on whole points; the well itself
    /// while the shape is unknown.
    static func centred(_ aspect: NSSize?, in well: NSRect) -> NSRect {
        guard let a = aspect, a.width > 0, a.height > 0, well.width > 0, well.height > 0 else { return well }
        let k = min(well.width / a.width, well.height / a.height)
        let w = (a.width * k).rounded(), h = (a.height * k).rounded()
        return NSRect(x: well.minX + ((well.width - w) / 2).rounded(), y: well.minY + ((well.height - h) / 2).rounded(), width: w, height: h)
    }

    // MARK: Hold to scan

    private var holdTimer: Timer?
    private var scanning = false

    /// Rewind (-1) or Forward (+1) went down: held past `StreamScan.holdDelay` it winds until let go.
    func pressScan(_ direction: Int) {
        endScan()
        let t = Timer(timeInterval: StreamScan.holdDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.scanning = true
            self.controls?.beginScan(direction: direction)
        }
        RunLoop.main.add(t, forMode: .common)
        holdTimer = t
    }

    /// The button was let go or the mouse left it. True when it had been winding, so the click
    /// does not step ten seconds as well.
    @discardableResult func endScan() -> Bool {
        holdTimer?.invalidate(); holdTimer = nil
        guard scanning else { return false }
        scanning = false
        controls?.endScan()
        return true
    }

    /// A key the player wants before the window's own (space, arrows, Escape); false passes it on.
    func handleKey(_ e: NSEvent) -> Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { endScan() }
    }

    /// Theme → player. Every other theme keeps the normal window (F5).
    static func type(forThemeID id: String?) -> StreamPlayerSkinView.Type? {
        switch ThemeManager.hostID(id) {
        case "com.retromac.microsoft.windows95": return Win95MediaPlayerSkin.self
        case "com.retromac.microsoft.windows98", "com.retromac.microsoft.gaming-pc-1999": return WMP64Skin.self
        case "com.retromac.microsoft.windowsme": return WMP7Skin.self
        case "com.retromac.microsoft.windowsxp": return WMP8Skin.self
        case "com.retromac.microsoft.windowsvista": return WMP11Skin.self
        case "com.retromac.microsoft.windows7": return WMP12Skin.self
        case "com.retromac.apple.macos9-authentic", "com.retromac.apple.macos9": return QuickTime4Skin.self
        case "com.retromac.apple.aqua-cheetah", MacLuna.id, "com.retromac.microsoft.windowsxp-aqua": return QuickTime5Skin.self
        case "com.retromac.apple.tiger": return QuickTime7Skin.self
        // QuickTime Player X from 10.6 on; 10.8 and 10.9 kept its dark title bar and floating controller.
        case "com.retromac.apple.snow-leopard", "com.retromac.apple.mountain-lion", "com.retromac.apple.mavericks": return QuickTimeXSkin.self
        default: return nil
        }
    }

    // MARK: Helpers for the Windows 9x players

    static let face = NSColor(white: 0xC0 / 255.0, alpha: 1), shadow = NSColor(white: 0x80 / 255.0, alpha: 1)
    static let navy = NSColor(srgbRed: 0, green: 0, blue: 0x80 / 255.0, alpha: 1)

    func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }

    /// Chrome that changes only with the window's size, drawn once into an image and laid down
    /// from it after: Windows Media 7's and 8's bodies are some 15 ms of stroked paths each, too
    /// much to draw again every second on the thread the picture is drawn on.
    private var chromeCache: (key: String, image: NSImage)?
    func drawCached(_ key: String, _ body: @escaping () -> Void) {
        let key = "\(key) \(bounds.size)"
        if chromeCache?.key != key {
            chromeCache = (key, NSImage(size: bounds.size, flipped: true) { _ in body(); return true })
        }
        chromeCache!.image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// A Windows 95 bevel: `outer` top-left and bottom-right, then `inner` the same way, one pixel in.
    func bevel(_ r: NSRect, tl: NSColor, br: NSColor, innerTL: NSColor? = nil, innerBR: NSColor? = nil) {
        fill(NSRect(x: r.minX, y: r.minY, width: r.width - 1, height: 1), tl)
        fill(NSRect(x: r.minX, y: r.minY, width: 1, height: r.height - 1), tl)
        fill(NSRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), br)
        fill(NSRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height), br)
        if let innerTL, let innerBR { bevel(r.insetBy(dx: 1, dy: 1), tl: innerTL, br: innerBR) }
    }

    /// Dragging the title bar moves the window; a double-click there toggles full screen.
    func titleBarMouseDown(_ event: NSEvent) {
        if event.clickCount == 2 { controls?.toggleFullscreen(); return }
        window?.performDrag(with: event)
    }
}
