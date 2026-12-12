import AppKit

/// Mac OS X's genie, for the minimise RetroMac plays under the Mac OS X themes: the window's
/// picture, cut into strips across the way to the dock, first bends its near end toward the
/// tile and then pours into it. Backwards it comes out of the tile the same way. The strips are
/// two points thin, so the bent sides show no steps.
enum Genie {
    static let duration: TimeInterval = 0.5

    /// Reduce Motion first, then the theme, then the effect the user chose on the Mac: Scale
    /// keeps the even shrink from 10.4 on. Mac OS X 10.0 only ever had the genie.
    static var wanted: Bool {
        guard MacDockGeneration.current != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        return ThemeManager.shared.activeTheme?.config.id == "com.retromac.apple.aqua-cheetah"
            || DockController.shared.chosenMinimizeEffect != "scale"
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
    static func strips(window: CGRect, tile: CGRect, edge: String, progress p: CGFloat, count n: Int) -> [Quad] {
        // Worked out as if the dock were at the bottom: x across, y away from the dock.
        func turn(_ r: CGRect) -> CGRect {
            switch edge {
            case "left":  return CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width)
            case "right": return CGRect(x: r.minY, y: -r.maxX, width: r.height, height: r.width)
            default:      return r
            }
        }
        let w = turn(window), t = turn(tile)
        let bend = min(1, p / 0.4), pour = max(0, (p - 0.4) / 0.6)
        let span = max(1, w.maxY - t.maxY)
        func ease(_ x: CGFloat) -> CGFloat { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        // The sides at a height: the window's at its top, the tile's from the tile's top down.
        func sides(_ y: CGFloat) -> (l: CGFloat, r: CGFloat) {
            let k = ease((w.maxY - y) / span) * bend
            return (w.minX + (t.minX - w.minX) * k, w.maxX + (t.maxX - w.maxX) * k)
        }
        // Moving down, and squeezed into the tile once past its top.
        let top = w.maxY + (t.maxY - w.maxY) * pour
        let squeeze = 1 - pour * (1 - t.height / max(1, w.height))
        func place(_ y: CGFloat) -> CGFloat { y >= t.maxY ? y : t.maxY - (t.maxY - y) * squeeze }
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
    static func animate(_ layers: [CALayer], window: CGRect, tile: CGRect, edge: String, reverse: Bool, completion: @escaping () -> Void) {
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
            let t = min(1, (CACurrentMediaTime() - start) / duration)
            // In: slow at first, then fast into the tile. Out: fast out of it, settling.
            let p = reverse ? (1 - t) * (1 - t) : t * t
            let quads = strips(window: window, tile: tile, edge: edge, progress: CGFloat(p), count: layers.count)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (layer, q) in zip(layers, quads) { layer.frame = q.rect }
            CATransaction.commit()
            if t >= 1 { timer.invalidate(); completion() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}
