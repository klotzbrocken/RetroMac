import AppKit

/// Vista's one-row taskbar (document 77, V01): its measures in points at factor 1, one reference
/// pixel of 96 dpi each, and who gets the room when there is too little. The dock's own factor is
/// applied once, by the caller.
enum VistaTaskbar {
    static let bar: CGFloat = 30
    /// The orb stands over the bar: 40 across, its middle 30 from the left and 20 from the foot.
    static let orb: CGFloat = 40, orbLeft: CGFloat = 10, overhang: CGFloat = 10
    static let quickLeft: CGFloat = 62, quickCell: CGFloat = 24
    /// A dock item draws its picture 2 in from its frame: 20 for the visible 16.
    static let icon: CGFloat = 16, itemFrame: CGFloat = 20
    static let button: CGFloat = 26, buttonInset: CGFloat = 2, maxButton: CGFloat = 158, gap: CGFloat = 4
    static let font: CGFloat = 12
    /// Under this a button holds its icon and no name one could tell apart.
    static let minButton: CGFloat = 64
    /// The double arrow of Quick Launch and the one for the windows left over.
    static let more: CGFloat = 16
    /// Between Quick Launch and the windows.
    static let groupGap: CGFloat = 8
    /// The Start menu's foot stays this far from the orb's top.
    static let orbAir: CGFloat = 3

    /// A bar at the top of the screen has nothing above it for the orb to stand in: it stays inside.
    static var overhangs: Bool { ThemeManager.shared.activeTheme?.config.effectiveDockPosition != "top" }
    static var isOn: Bool { RetroFrameTheme.isVista && ThemeManager.shared.activeTheme?.config.isVertical != true }

    /// Segoe UI where it is installed. Else Helvetica Neue: of the Mac's fonts the nearest in both
    /// width (+1 %) and x-height (+3 %); Tahoma is 9 % taller, the system font 6 % wider.
    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "SegoeUI-Bold" : "SegoeUI", size: size)
            ?? NSFont(name: bold ? "HelveticaNeue-Bold" : "HelveticaNeue", size: size)
            ?? .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }

    /// The orb's outline in `frame`: only there it is drawn and takes clicks.
    static func onOrb(_ p: NSPoint, _ frame: NSRect) -> Bool { NSBezierPath(ovalIn: frame).contains(p) }

    /// A place on whole device pixels; the sums before it stay unrounded.
    static func snap(_ r: NSRect, scale s: CGFloat) -> NSRect {
        let x = (r.minX * s).rounded() / s, y = (r.minY * s).rounded() / s
        return NSRect(x: x, y: y, width: (r.maxX * s).rounded() / s - x, height: (r.maxY * s).rounded() / s - y)
    }

    /// One place among the windows: one window, or a program's windows together.
    struct Place: Equatable { var windows: [Int] }
    struct Strip: Equatable {
        /// How many starters show; the rest stand behind the double arrow.
        var quick: Int
        var places: [Place]
        /// The windows that found no place, behind the arrow at the right.
        var rest: [Int]
        var width: CGFloat
    }

    /// Who gets the room between Quick Launch's start and the tray, `room` points at factor 1:
    /// first the starters go behind the double arrow, from the right, down to the two of the
    /// system (`kept`); then the buttons shrink alike; then programs with several windows share
    /// one, the fullest first; what is left over goes behind an arrow. Worked out from nothing but
    /// its arguments, so more room brings everything back where it was.
    static func strip(room: CGFloat, quick: Int, kept: Int, apps: [String]) -> Strip {
        func quickWidth(_ n: Int) -> CGFloat {
            let w = CGFloat(n) * quickCell + (n < quick ? more : 0)
            return w > 0 ? w + groupGap : 0
        }
        func needed(_ n: Int, _ w: CGFloat) -> CGFloat { n > 0 ? CGFloat(n) * (w + gap) - gap : 0 }
        var shown = quick
        while shown > min(kept, quick), needed(apps.count, maxButton) > room - quickWidth(shown) { shown -= 1 }
        // A strip too narrow for one window gives up the system's two as well.
        while shown > 0, !apps.isEmpty, room - quickWidth(shown) < minButton + gap + more { shown -= 1 }
        let free = max(0, room - quickWidth(shown))
        var places = apps.indices.map { Place(windows: [$0]) }
        while needed(places.count, minButton) > free {
            var count: [String: Int] = [:]
            for p in places where p.windows.count == 1 { count[apps[p.windows[0]], default: 0] += 1 }
            // The fullest program; of equals the one furthest left.
            guard let most = count.values.max(), most > 1,
                  let app = places.first(where: { $0.windows.count == 1 && count[apps[$0.windows[0]]] == most }).map({ apps[$0.windows[0]] })
            else { break }
            let first = places.firstIndex { apps[$0.windows[0]] == app }!
            let all = apps.indices.filter { apps[$0] == app }
            places.removeAll { apps[$0.windows[0]] == app }
            places.insert(Place(windows: all), at: first)
        }
        var rest: [Int] = []
        if needed(places.count, minButton) > free {
            let fit = max(0, Int((free - more) / (minButton + gap)))
            rest = places.dropFirst(fit).flatMap(\.windows)
            places = Array(places.prefix(fit))
        }
        let left = free - (rest.isEmpty ? 0 : more + gap)
        let n = CGFloat(places.count)
        return Strip(quick: shown, places: places, rest: rest, width: n > 0 ? min(maxButton, (left - gap * (n - 1)) / n) : 0)
    }

    /// Quick Launch's Show desktop, drawn for RetroMac: a blue desktop with its taskbar.
    static func showDesktopIcon(size s: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let r = NSRect(x: 0.03 * s, y: 0.14 * s, width: 0.94 * s, height: 0.72 * s)
            let p = NSBezierPath(roundedRect: r, xRadius: 0.05 * s, yRadius: 0.05 * s)
            NSGradient(starting: .fromHex("#2B62A8"), ending: .fromHex("#9AD0F2"))?.draw(in: p, angle: 90)
            NSGraphicsContext.saveGraphicsState(); p.addClip()
            NSColor.white.withAlphaComponent(0.28).setFill()
            let light = NSBezierPath()
            light.move(to: NSPoint(x: r.minX, y: r.maxY)); light.line(to: NSPoint(x: r.midX + 0.1 * s, y: r.maxY))
            light.line(to: NSPoint(x: r.minX, y: r.minY + 0.2 * s)); light.close(); light.fill()
            NSColor.fromHex("#16283C").setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width, height: 0.13 * s).fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor.fromHex("#E4EEF6").setStroke(); p.lineWidth = max(0.5, s / 22); p.stroke()
            return true
        }
    }
}
