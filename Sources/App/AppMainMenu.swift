import AppKit

/// The main menu nobody sees. RetroMac lives in the menu bar and shows no menus of its own,
/// but key equivalents still go through `NSApp.mainMenu`: without one, ⌘W closed nothing, Esc
/// did not dismiss Settings, and ⌘C/⌘V only worked while Settings had put an Edit menu in.
enum AppMainMenu {
    /// Only while one of RetroMac's titled windows is key: that is where ⌘W and Esc are wanted.
    /// Standing all the time, a main menu changed how the menu-bar icon's own menu behaved (a
    /// second click on the icon no longer closed it), as Settings' Edit menu once taught.
    private static var observers: [NSObjectProtocol] = []
    private static var menu: NSMenu?
    private static var keyMonitor: Any?

    static func install() {
        guard observers.isEmpty else { return }
        // ⌘W and Esc are taken here, before the window sees them: in a SwiftUI window (Settings)
        // the hosting view used them up, so the menu's key equivalents never fired — Close
        // Window worked from the menu, never from the keys. Found with a blind tester.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let cmdW = mods == .command && event.charactersIgnoringModifiers?.lowercased() == "w"
            let esc = mods.isEmpty && event.keyCode == 53
            guard cmdW || esc, let w = Closer.shared.closableByKey(escape: esc), w === event.window ?? w else { return event }
            Closer.shared.close(w)
            return nil
        }
        let nc = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.willCloseNotification,
                     NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                DispatchQueue.main.async { sync() }   // after the key window has settled
            })
        }
    }

    /// The titled window ⌘W and Esc are for: the key one, else the frontmost titled one. Under
    /// VoiceOver the key window could be one of RetroMac's untitled ones (a desktop, a bar) while
    /// Settings was the window being read, and the keys then reached no menu at all.
    static var target: NSWindow? {
        func ok(_ w: NSWindow?) -> Bool { w.map { $0.styleMask.contains(.titled) && $0.isVisible } ?? false }
        if ok(NSApp.keyWindow) { return NSApp.keyWindow }
        return NSApp.orderedWindows.first { ok($0) && $0.styleMask.contains(.closable) }
    }

    private static func sync() {
        let wanted = NSApp.isActive && target != nil
        if wanted, NSApp.mainMenu == nil {
            NSApp.mainMenu = menu ?? build()
        } else if !wanted, let m = menu, NSApp.mainMenu === m {
            NSApp.mainMenu = nil
        }
    }

    private static func build() -> NSMenu {
        let main = NSMenu()

        let app = NSMenuItem(); app.submenu = NSMenu(); main.addItem(app)

        let edit = NSMenuItem(); let editMenu = NSMenu(title: L("Edit"))
        editMenu.addItem(withTitle: L("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: L("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu; main.addItem(edit)

        let window = NSMenuItem(); let windowMenu = NSMenu(title: L("Window"))
        let close = NSMenuItem(title: L("Close Window"), action: #selector(Closer.closeKeyWindow(_:)), keyEquivalent: "w")
        close.target = Closer.shared
        windowMenu.addItem(close)
        // Esc closes a window too, as asked for by a VoiceOver user; not while text is being typed.
        let esc = NSMenuItem(title: L("Close"), action: #selector(Closer.escapeKeyWindow(_:)), keyEquivalent: "\u{1b}")
        esc.keyEquivalentModifierMask = []
        esc.target = Closer.shared
        windowMenu.addItem(esc)
        window.submenu = windowMenu; main.addItem(window)

        menu = main
        return main
    }

    final class Closer: NSObject, NSMenuItemValidation {
        static let shared = Closer()

        /// A RetroMac window a person opened and can close: titled and closable, no sheet on it.
        private var closable: NSWindow? {
            guard let w = AppMainMenu.target, w.styleMask.contains(.titled), w.styleMask.contains(.closable),
                  w.attachedSheet == nil, w.sheetParent == nil else { return nil }
            return w
        }

        func validateMenuItem(_ item: NSMenuItem) -> Bool {
            guard let w = closable else { return false }
            if item.action == #selector(escapeKeyWindow(_:)) { return !(w.firstResponder is NSText) }
            return true
        }

        @objc func closeKeyWindow(_ sender: Any?) { close(closable) }
        @objc func escapeKeyWindow(_ sender: Any?) { close(closable) }

        /// The window a key closes: as the menu items decide, Esc not while text is typed.
        func closableByKey(escape: Bool) -> NSWindow? {
            guard let w = closable else { return nil }
            return escape && w.firstResponder is NSText ? nil : w
        }

        /// Through the close button when the window shows one (so its delegate is asked), else
        /// straight away: the readme and the setup windows hide theirs and draw their own.
        func close(_ w: NSWindow?) {
            guard let w else { return }
            if let button = w.standardWindowButton(.closeButton), !button.isHidden { w.performClose(nil) } else { w.close() }
        }
    }
}
