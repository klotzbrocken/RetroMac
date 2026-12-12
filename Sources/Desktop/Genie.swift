import AppKit

/// Mac OS X's genie, for the minimise RetroMac plays under the Mac OS X themes: the window's
/// picture, cut into strips across the way to the dock, first bends its near end toward the
/// tile and then pours into it. Backwards it comes out of the tile the same way.
enum Genie {
    static let strips = 48
    static let duration: TimeInterval = 0.5
    private static let frames = 30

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

    /// The strips at `p` (0: the window where it stands, 1: inside the tile), the far end
    /// first. `edge`: where the dock is, "bottom", "left" or "right".
    static func strips(window: CGRect, tile: CGRect, edge: String, progress p: CGFloat, count n: Int = strips) -> [CGRect] {
        // Worked out as if the dock were at the bottom: x across, y away from the dock.
        func turn(_ r: CGRect) -> CGRect {
            switch edge {
            case "left":  return CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width)
            case "right": return CGRect(x: r.minY, y: -r.maxX, width: r.height, height: r.width)
            default:      return r
            }
        }
        func back(_ r: CGRect) -> CGRect {
            switch edge {
            case "left":  return CGRect(x: r.minY, y: r.minX, width: r.height, height: r.width)
            case "right": return CGRect(x: -r.maxY, y: r.minX, width: r.height, height: r.width)
            default:      return r
            }
        }
        let w = turn(window), t = turn(tile)
        let bend = min(1, p / 0.4), pour = max(0, (p - 0.4) / 0.6)
        let span = max(1, w.maxY - t.maxY)
        func ease(_ x: CGFloat) -> CGFloat { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
        // The sides at a height: the window's at its top, the tile's from the tile's top down.
        func sides(_ y: CGFloat) -> (CGFloat, CGFloat) {
            let k = ease((w.maxY - y) / span) * bend
            return (w.minX + (t.minX - w.minX) * k, w.maxX + (t.maxX - w.maxX) * k)
        }
        // Moving down, and squeezed into the tile once past its top.
        let top = w.maxY + (t.maxY - w.maxY) * pour
        let squeeze = 1 - pour * (1 - t.height / max(1, w.height))
        func place(_ y: CGFloat) -> CGFloat { y >= t.maxY ? y : t.maxY - (t.maxY - y) * squeeze }
        return (0..<n).map { i in
            let a = place(top - w.height * CGFloat(i) / CGFloat(n)), b = place(top - w.height * CGFloat(i + 1) / CGFloat(n))
            let (l, r) = sides((a + b) / 2)
            return back(CGRect(x: l, y: b, width: max(0, r - l), height: max(0, a - b)))
        }
    }

    /// The picture as strips at their start, in `host`'s coordinates (rects already relative to it).
    static func layers(_ image: CGImage, window: CGRect, tile: CGRect, edge: String, reverse: Bool) -> [CALayer] {
        strips(window: window, tile: tile, edge: edge, progress: reverse ? 1 : 0).enumerated().map { i, r in
            let layer = CALayer()
            layer.contents = image
            layer.contentsGravity = .resize
            layer.contentsRect = contentsRect(i, edge: edge)
            layer.frame = r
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

    /// Run the strips from where `layers` put them to the other end.
    static func animate(_ layers: [CALayer], window: CGRect, tile: CGRect, edge: String, reverse: Bool, completion: @escaping () -> Void) {
        let steps = (0..<frames).map { k -> [CGRect] in
            let p = CGFloat(k) / CGFloat(frames - 1)
            return strips(window: window, tile: tile, edge: edge, progress: reverse ? 1 - p : p)
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        for (i, layer) in layers.enumerated() {
            let position = CAKeyframeAnimation(keyPath: "position")
            position.values = steps.map { NSValue(point: NSPoint(x: $0[i].midX, y: $0[i].midY)) }
            let bounds = CAKeyframeAnimation(keyPath: "bounds")
            bounds.values = steps.map { NSValue(rect: NSRect(origin: .zero, size: $0[i].size)) }
            for a in [position, bounds] {
                a.duration = duration
                a.timingFunction = CAMediaTimingFunction(name: reverse ? .easeOut : .easeIn)
                a.isRemovedOnCompletion = false
                a.fillMode = .forwards
                layer.add(a, forKey: a.keyPath)
            }
        }
        CATransaction.commit()
    }
}
