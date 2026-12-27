import AppKit

/// A RetroMac panel that sits on the Windows taskbar like a program (Notepad, Calculator): while
/// it is open it has a button there, minimise hides it into that button, and a click on the
/// button brings it back or minimises the window in front. The open state is tracked here, not
/// read from `isVisible`, so a hidden-but-open panel keeps its button.
final class PanelTask {
    private(set) var minimized = false
    private var isOpen = false
    private weak var panel: NSWindow?
    private var tokens: [NSObjectProtocol] = []
    private static let all = NSHashTable<PanelTask>.weakObjects()

    /// A theme switch: every open one into its button.
    static func minimizeAll() { all.allObjects.filter { $0.isOpen && !$0.minimized }.forEach { $0.minimize() } }
    static func holds(_ w: NSWindow) -> Bool { all.allObjects.contains { $0.isOpen && $0.panel === w } }

    func opened(_ p: NSWindow) {
        if panel !== p {
            tokens.forEach(NotificationCenter.default.removeObserver)
            panel = p
            tokens = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: p, queue: .main) { _ in PanelTask.changed() }
            }
        }
        Self.all.add(self)
        if p.isMiniaturized { p.deminiaturize(nil) }   // it went into the Mac's Dock
        isOpen = true; minimized = false; Self.changed()
    }
    func closed() { isOpen = false; minimized = false; MinimizeZoom.shared.forget(panel); Self.changed() }
    func minimize() { guard isOpen else { return }; show(false) }
    func restore() { show(true) }
    private func show(_ on: Bool) {
        minimized = !on
        guard let panel else { Self.changed(); return }
        MinimizeZoom.shared.fly(panel, out: !on) { [weak self] out in
            guard let self, isOpen else { return }   // closed on its way
            if out { panel.orderOut(nil) } else { NSApp.activate(ignoringOtherApps: true); panel.makeKeyAndOrderFront(nil) }
            Self.changed()
        }
    }

    /// The taskbar entry, nil while the panel is closed.
    func task(_ title: String) -> (title: String, active: Bool, toggle: () -> Void, window: NSWindow?)? {
        guard isOpen, let p = panel else { return nil }
        let active = !minimized && (p.isKeyWindow || MinimizeZoom.shared.flies(p))
        return (title, active, { [weak self] in active ? self?.minimize() : self?.restore() }, p)
    }

    static func changed() { NotificationCenter.default.post(name: ExplorerController.windowsChanged, object: nil) }
}
