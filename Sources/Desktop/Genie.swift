import AppKit

/// Mac OS X's genie, for the minimise RetroMac plays under the Mac OS X themes: the window's
/// picture, cut into strips across the way to the dock, first bends its near end toward the
/// tile and then pours into it. Backwards it comes out of the tile the same way. Each strip is
/// a trapezoid whose edges meet its neighbours', so the curve has no steps.
enum Genie {
    static let strips = 64
    static let duration: TimeInterval = 0.5

    /// What the Mac's own setting says, which the theme sets to the genie; Scale keeps the
    /// even shrink.
    static var wanted: Bool {
        MacDockGeneration.current != nil
            && (CFPreferencesCopyAppValue("mineffect" as CFString, "com.apple.dock" as CFString) as? String ?? "genie") == "genie"
    }

    /// The edge the theme's dock is on, nil for one at the top, where the Mac never had it.
    static var edge: String? {
        let e = ThemeManager.shared.activeTheme?.config.effectiveDockPosition ?? "bottom"
        return ["bottom", "left", "right"].contains(e) ? e : nil
    }

    /// One strip's corners on screen, named as they stand in the picture.
    struct Quad: Equatable {
        var bottomLeft, bottomRight, topRight, topLeft: CGPoint
        var bounds: CGRect {
            let xs = [bottomLeft.x, bottomRight.x, topRight.x, topLeft.x], ys = [bottomLeft.y, bottomRight.y, topRight.y, topLeft.y]
            return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        }
    }

    /// The strips at `p` (0: the window where it stands, 1: inside the tile), the far end
    /// first. `edge`: where the dock is, "bottom", "left" or "right".
    static func strips(window: CGRect, tile: CGRect, edge: String, progress p: CGFloat, count n: Int = strips) -> [Quad] {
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

    /// The transform that lays a layer of `size`, anchored at its origin, onto `q`: the
    /// projective map of a rectangle onto a quadrilateral (Heckbert), in a CATransform3D.
    static func transform(_ size: CGSize, onto q: Quad) -> CATransform3D {
        let (x0, y0, x1, y1) = (q.bottomLeft.x, q.bottomLeft.y, q.bottomRight.x, q.bottomRight.y)
        let (x2, y2, x3, y3) = (q.topRight.x, q.topRight.y, q.topLeft.x, q.topLeft.y)
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        var g: CGFloat = 0, h: CGFloat = 0
        let det = dx1 * dy2 - dx2 * dy1
        if abs(det) > 1e-9 {
            g = (dx3 * dy2 - dx2 * dy3) / det
            h = (dx1 * dy3 - dx3 * dy1) / det
        }
        let a = x1 - x0 + g * x1, b = x3 - x0 + h * x3, d = y1 - y0 + g * y1, e = y3 - y0 + h * y3
        let w = max(size.width, 1e-6), ht = max(size.height, 1e-6)
        var m = CATransform3DIdentity
        m.m11 = a / w;  m.m12 = d / w;  m.m14 = g / w
        m.m21 = b / ht; m.m22 = e / ht; m.m24 = h / ht
        m.m41 = x0;     m.m42 = y0;     m.m44 = 1
        return m
    }

    /// The picture as strips at their start, in `host`'s coordinates (rects already relative to it).
    static func layers(_ image: CGImage, window: CGRect, tile: CGRect, edge: String, reverse: Bool) -> [CALayer] {
        let size = edge == "bottom" ? CGSize(width: window.width, height: window.height / CGFloat(strips))
                                    : CGSize(width: window.width / CGFloat(strips), height: window.height)
        return strips(window: window, tile: tile, edge: edge, progress: reverse ? 1 : 0).enumerated().map { i, q in
            let layer = CALayer()
            layer.contents = image
            layer.contentsGravity = .resize
            layer.contentsRect = contentsRect(i, edge: edge)
            layer.anchorPoint = .zero
            layer.bounds = CGRect(origin: .zero, size: size)
            layer.position = .zero
            layer.transform = transform(size, onto: q)
            // Smooth outer edges, hard seams: two half-covered pixels on a seam let the
            // desktop show through as a line.
            layer.allowsEdgeAntialiasing = true
            layer.edgeAntialiasingMask = edge == "bottom" ? [.layerLeftEdge, .layerRightEdge] : [.layerBottomEdge, .layerTopEdge]
            return layer
        }
    }

    /// Strip `i`, counted from the end away from the dock, as a part of the picture (unit
    /// rectangle, origin at the bottom left).
    static func contentsRect(_ i: Int, edge: String) -> CGRect {
        let f = CGFloat(i) / CGFloat(strips), h = 1 / CGFloat(strips)
        switch edge {
        case "left":  return CGRect(x: 1 - f - h, y: 0, width: h, height: 1)
        case "right": return CGRect(x: f, y: 0, width: h, height: 1)
        default:      return CGRect(x: 0, y: 1 - f - h, width: 1, height: h)
        }
    }

    /// Run the strips from where `layers` put them to the other end, frame by frame: Core
    /// Animation would interpolate the projective transforms through a decomposition and bend
    /// the strips apart between keyframes.
    static func animate(_ layers: [CALayer], window: CGRect, tile: CGRect, edge: String, reverse: Bool, completion: @escaping () -> Void) {
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
            let t = min(1, (CACurrentMediaTime() - start) / duration)
            // In: slow at first, then fast into the tile. Out: fast out of it, settling.
            let p = reverse ? (1 - t) * (1 - t) : t * t
            let quads = strips(window: window, tile: tile, edge: edge, progress: CGFloat(p))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (layer, q) in zip(layers, quads) { layer.transform = transform(layer.bounds.size, onto: q) }
            CATransaction.commit()
            if t >= 1 { timer.invalidate(); completion() }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}
