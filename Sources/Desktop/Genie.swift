import AppKit

/// Mac OS X's genie, for the minimise RetroMac plays under the Mac OS X themes: the window's
/// picture, cut into strips across the way to the dock, first bends its near end toward the
/// tile and then pours into it. Backwards it comes out of the tile the same way. The strips are
/// two points thin, so the bent sides show no steps.
enum Genie {
    /// Windows XP · BeOS has no genie: the window flies into its button as a rectangle, in XP's time.
    static var duration: TimeInterval { flat ? 0.2 : 0.5 }
    private static var flat: Bool { XPBeOS.isOn }

    /// Reduce Motion first, then the theme: every Mac OS X theme plays the genie, whatever the
    /// Mac's own effect says, since hiding the Mac Dock sets that to Scale (Lastenheft 57, G01).
    static var wanted: Bool {
        (MacDockGeneration.current != nil || XPAqua.isOn) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The edge the theme's dock is on, nil for one at the top, where the Mac never had it.
    static var edge: String? {
        let e = ThemeManager.shared.activeTheme?.config.effectiveDockPosition ?? "bottom"
        return ["bottom", "left", "right"].contains(e) ? e : nil
    }

    /// One strip's corners on screen, named as they stand in the picture.
    struct Quad: Equatable {
        var bottomLeft, bottomRight, topRight, topLeft: CGPoint
        /// The strip as a rectangle, its sides halfway along the trapezoid's slanted ones.
        var rect: CGRect {
            let minX = (bottomLeft.x + topLeft.x) / 2, maxX = (bottomRight.x + topRight.x) / 2
            let minY = (bottomLeft.y + bottomRight.y) / 2, maxY = (topLeft.y + topRight.y) / 2
            return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
        }
        var bounds: CGRect {
            let xs = [bottomLeft.x, bottomRight.x, topRight.x, topLeft.x], ys = [bottomLeft.y, bottomRight.y, topRight.y, topLeft.y]
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
    }

    /// The strips at `p` (0: the window where it stands, 1: inside the tile), the far end
    /// first. `edge`: where the dock is, "bottom", "left" or "right".
    static func strips(window: CGRect, tile: CGRect, edge: String, progress p: CGFloat, count n: Int, flat: Bool = Genie.flat) -> [Quad] {
        if flat {
            let k = p * p * (3 - 2 * p)
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * k }
            let r = CGRect(x: mix(window.minX, tile.minX), y: mix(window.minY, tile.minY), width: mix(window.width, tile.width), height: mix(window.height, tile.height))
            return (0..<n).map { i in
                let c = contentsRect(i, of: n, edge: edge)
                let s = CGRect(x: r.minX + c.minX * r.width, y: r.minY + c.minY * r.height, width: c.width * r.width, height: c.height * r.height)
                return Quad(bottomLeft: CGPoint(x: s.minX, y: s.minY), bottomRight: CGPoint(x: s.maxX, y: s.minY),
                            topRight: CGPoint(x: s.maxX, y: s.maxY), topLeft: CGPoint(x: s.minX, y: s.maxY))
            }
        }
        // Worked out as if the dock were at the bottom: x across, y away from the dock.
        func turn(_ r: CGRect) -> CGRect {
            switch edge {
            case "left":  return CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width)
            case "right": return CGRect(x: r.minY, y: -r.maxX, width: r.height, height: r.width)
            default:      return r
            }
        }
        let w = turn(window), t = turn(tile)
        func ease(_ x: CGFloat) -> CGFloat { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        // `p` is the share of the time. The near end bends toward the tile over the first 45 %;
        // from 25 % on the picture runs down the bend, the far end with it, out of rest, fastest
        // in the middle and slowing into the tile, as Snow Leopard's far edge does (Lastenheft 58, G58-02).
        let bend = ease(p / 0.45)
        let travel = ease((p - 0.25) / 0.75)
        let span = max(1, w.maxY - t.maxY)
        // The sides at a height: the window's at its top, the tile's from the tile's top down
        // once bent, so nothing that has gone in stands out of it.
        func sides(_ y: CGFloat) -> (l: CGFloat, r: CGFloat) {
            let k = ease((w.maxY - y) / span) * bend
            return (w.minX + (t.minX - w.minX) * k, w.maxX + (t.maxX - w.maxX) * k)
        }
        // What has passed the tile's top is folded into the tile, the more the further it went
        // in, so none of it shows beyond the tile and none of it comes back out.
        // A window already reaching past the tile's top keeps that part as it is at first.
        let top = w.maxY + (t.maxY - w.maxY) * travel
        let entered = t.maxY - (top - w.height), already = max(0, t.maxY - w.minY)
        let room = max(t.height, already + (t.height - already) * travel)
        let fold = entered > room ? room / entered : 1
        func place(_ y: CGFloat) -> CGFloat { y >= t.maxY ? y : t.maxY - (t.maxY - y) * fold }
        return (0..<n).map { i in
            let a = place(top - w.height * CGFloat(i) / CGFloat(n)), b = place(top - w.height * CGFloat(i + 1) / CGFloat(n))
            let sa = sides(a), sb = sides(b)
            // Back to the screen; which turned corner is which corner of the picture depends on the edge.
            switch edge {
            case "left":
                return Quad(bottomLeft: CGPoint(x: b, y: sb.l), bottomRight: CGPoint(x: a, y: sa.l),
                            topRight: CGPoint(x: a, y: sa.r), topLeft: CGPoint(x: b, y: sb.r))
            case "right":
                return Quad(bottomLeft: CGPoint(x: -a, y: sa.l), bottomRight: CGPoint(x: -b, y: sb.l),
                            topRight: CGPoint(x: -b, y: sb.r), topLeft: CGPoint(x: -a, y: sa.r))
            default:
                return Quad(bottomLeft: CGPoint(x: sb.l, y: b), bottomRight: CGPoint(x: sb.r, y: b),
                            topRight: CGPoint(x: sa.r, y: a), topLeft: CGPoint(x: sa.l, y: a))
            }
        }
    }

    /// As many strips as two points of the window along the way, so the bent sides show no
    /// steps: at least 64, at most 400.
    static func count(window: CGRect, edge: String) -> Int {
        Int(min(400, max(64, ((edge == "bottom" ? window.height : window.width) / 2).rounded())))
    }

    /// The picture as strips at their start, in `host`'s coordinates (rects already relative to it).
    static func layers(_ image: CGImage, window: CGRect, tile: CGRect, edge: String, reverse: Bool) -> [CALayer] {
        let n = count(window: window, edge: edge)
        return strips(window: window, tile: tile, edge: edge, progress: reverse ? 1 : 0, count: n).enumerated().map { i, q in
            let layer = CALayer()
            layer.contents = image
            layer.contentsGravity = .resize
            layer.contentsRect = contentsRect(i, of: n, edge: edge)
            layer.allowsEdgeAntialiasing = false   // a half-covered pixel on a seam shows the desktop as a line
            layer.frame = q.rect
            return layer
        }
    }

    /// Strip `i`, counted from the end away from the dock, as a part of the picture (unit
    /// rectangle, origin at the bottom left).
    static func contentsRect(_ i: Int, of n: Int, edge: String) -> CGRect {
        let f = CGFloat(i) / CGFloat(n), h = 1 / CGFloat(n)
        switch edge {
        case "left":  return CGRect(x: 1 - f - h, y: 0, width: h, height: 1)
        case "right": return CGRect(x: f, y: 0, width: h, height: 1)
        default:      return CGRect(x: 0, y: 1 - f - h, width: 1, height: h)
        }
    }

    /// Run the strips from where `layers` put them to the other end, frame by frame.
    /// `tile` is asked every frame: a tile the dock moves meanwhile is followed to where it is.
    /// Genies in flight. Work that would hold up their frames (the dock laying out its row
    /// anew when the window's tile goes) waits until the last has landed.
    private(set) static var flying = 0
    private static var landed: [() -> Void] = []
    static func afterLanding(_ work: @escaping () -> Void) {
        if flying == 0 { work() } else { landed.append(work) }
    }

    /// Whatever is in flight lands with its next frame.
    static func land() { run += 1 }
    private static var run = 0

    static func animate(_ layers: [CALayer], on screen: NSScreen?, window: CGRect, tile: @escaping () -> CGRect, edge: String, reverse: Bool, completion: @escaping () -> Void) {
        let start = CACurrentMediaTime()
        var frames = 0, last = start, gap = 0.0, gapAt = 0.0
        flying += 1
        let mine = run
        _ = FrameTicker(screen: screen) { timer in
            let now = CACurrentMediaTime()
            frames += 1
            if now - last > gap { gap = now - last; gapAt = last - start }
            last = now
            let t = min(1, (now - start) / duration)
            // Out of the tile it is the way in run backwards.
            let p = reverse ? 1 - t : t
            let quads = strips(window: window, tile: tile(), edge: edge, progress: CGFloat(p), count: layers.count)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (layer, q) in zip(layers, quads) { layer.frame = q.rect }
            CATransaction.commit()
            if t >= 1 || run != mine {
                timer.stop()
                // A stall shows as a long gap: the main thread held up while the genie ran.
                print("[Genie] \(reverse ? "out" : "in"): \(frames) frames, longest gap \(Int(gap * 1000)) ms from \(Int(gapAt * 1000)) ms on")
                completion()
                flying -= 1
                if flying == 0 { let work = landed; landed = []; work.forEach { $0() } }
            }
        }
    }
}
