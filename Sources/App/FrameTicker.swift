import AppKit
import QuartzCore

/// Calls `tick` once per refresh of the display it is on: 60 times a second on a 60 Hz screen,
/// 120 on ProMotion. The 1/120 s timers it replaced did every layout twice per frame on a 60 Hz
/// screen, and a timer drifts in and out of phase with the display, so frames land unevenly
/// (CopyCat drives its dock the same way). Off screen, as in the tests, a 60 Hz timer stands in.
final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private var timer: Timer?
    private var last: CFTimeInterval = 0
    private let tick: (FrameTicker) -> Void
    /// Seconds since the previous tick, for animations that integrate a velocity. At most 1/20 s,
    /// so a stall does not throw a spring.
    private(set) var dt: CGFloat = 1.0 / 60

    /// Follows the screen `view`'s window is on.
    convenience init(view: NSView, _ tick: @escaping (FrameTicker) -> Void) {
        self.init(tick) { view.window != nil ? view.displayLink(target: $0, selector: #selector(FrameTicker.fire(_:))) : nil }
    }

    /// Ticks with `screen`, or with the main screen when there is none.
    convenience init(screen: NSScreen?, _ tick: @escaping (FrameTicker) -> Void) {
        self.init(tick) { (screen ?? NSScreen.main)?.displayLink(target: $0, selector: #selector(FrameTicker.fire(_:))) }
    }

    private init(_ tick: @escaping (FrameTicker) -> Void, link make: (FrameTicker) -> CADisplayLink?) {
        self.tick = tick
        super.init()
        last = CACurrentMediaTime()
        if let link = make(self) {
            link.add(to: .main, forMode: .common)
            self.link = link
        } else {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.fire(nil) }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    @objc private func fire(_ link: CADisplayLink?) {
        let now = CACurrentMediaTime()
        dt = CGFloat(min(max(now - last, 1.0 / 240), 1.0 / 20))
        last = now
        withExtendedLifetime(self) { tick(self) }   // a tick that stops the ticker lets the link release it
    }

    /// Ends the ticks; the link holds the ticker until then.
    func stop() {
        link?.invalidate(); link = nil
        timer?.invalidate(); timer = nil
    }
}
