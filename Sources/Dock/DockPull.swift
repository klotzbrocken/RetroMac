import Foundation

/// 10.9 brought the dock to another display when the pointer, already at its lower edge, pushed
/// down once more. Passing along the edge or arriving with a swing does not count.
struct DockPull {
    /// How far the mouse pushes on against the edge, and how long it has lain there before that counts.
    static let distance: CGFloat = 60, rest: CFTimeInterval = 0.3
    private var display: String?
    private var since: CFTimeInterval = 0
    private var pushed: CGFloat = 0

    /// One movement with the pointer at `display`'s lower edge (nil: at none). True when it asks for the dock.
    mutating func move(down: CGFloat, on display: String?, now: CFTimeInterval) -> Bool {
        if display != self.display { self.display = display; since = now; pushed = 0 }
        guard display != nil, now - since >= Self.rest else { return false }
        pushed = down < 0 ? 0 : pushed + down
        guard pushed >= Self.distance else { return false }
        pushed = 0
        return true
    }

    /// The display at whose lower edge `p` lies, unless another display goes on below it there.
    static func edge(at p: CGPoint, displays: [(id: String, frame: CGRect)]) -> String? {
        guard let d = displays.first(where: { p.x >= $0.frame.minX && p.x < $0.frame.maxX && p.y >= $0.frame.minY - 1 && p.y < $0.frame.minY + 2 }),
              !displays.contains(where: { $0.frame.contains(CGPoint(x: p.x, y: d.frame.minY - 3)) }) else { return nil }
        return d.id
    }
}
