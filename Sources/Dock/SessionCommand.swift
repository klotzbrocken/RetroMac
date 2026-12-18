import AppKit
import IOKit.pwr_mgt

/// The ways out of a session that the Windows Start menus offer (document 77, V03): one list for
/// the mouse, the keyboard and VoiceOver. What the Mac cannot do says why and does nothing;
/// nothing else is done in its place.
enum SessionCommand: CaseIterable {
    case switchUser, logOff, lock, restart, sleep, shutDown

    var title: String {
        switch self {
        case .switchUser: return "Switch user"
        case .logOff: return "Log off"
        case .lock: return "Lock"
        case .restart: return "Restart"
        case .sleep: return "Sleep"
        case .shutDown: return "Shut down"
        }
    }

    /// Why this Mac cannot do it, nil when it can.
    var unavailable: String? {
        switch self {
        case .switchUser: return L("macOS gives apps no way to switch the user. Use the user menu in the Mac's menu bar.")
        case .lock: return L("macOS gives apps no way to lock the screen. Press Control-Command-Q.")
        case .sleep: return Self.canSleep() ? nil : L("This Mac cannot sleep at the moment.")
        default: return nil
        }
    }

    /// The name and, where it cannot be done, the reason: its tooltip and what VoiceOver says.
    var spoken: String { unavailable.map { "\(title), \(L("not available")). \($0)" } ?? title }

    /// What the Mac asks before it really quits everything, nil for what loses nothing.
    var question: (title: String, text: String, button: String)? {
        let mac = Host.current().localizedName ?? "Mac"
        switch self {
        case .shutDown: return (String(format: L("Shut down “%@”?"), mac), L("This shuts down the real Mac, not only RetroMac's desktop. All apps quit, and changes that were not saved can be lost."), L("Shut Down"))
        case .restart: return (String(format: L("Restart “%@”?"), mac), L("This restarts the real Mac, not only RetroMac's desktop. All apps quit, and changes that were not saved can be lost."), L("Restart"))
        case .logOff: return (String(format: L("Log out %@?"), NSFullUserName()), L("This ends your session on the real Mac, not only RetroMac's desktop. All apps quit, and changes that were not saved can be lost."), L("Log Out"))
        default: return nil
        }
    }

    func run() {
        guard unavailable == nil else { return }
        if let question, !Self.ask(question) { return }
        Self.perform(self)
    }

    /// From a Start menu of 95 to XP, on the next turn, when the menu over the question is gone.
    /// XP asks in a window of its own; Longhorn 4051 shares its menu, not that window.
    func runFromStartMenu(xp: Bool) {
        DispatchQueue.main.async { xp ? XPSessionDialog.shared.show(self == .logOff ? .logOff : .turnOff) : run() }
    }

    /// The row in a Start menu. It runs on the next turn, when the menu over the question is gone.
    var menuItem: StartMenuPanel.MenuItem {
        var item = StartMenuPanel.MenuItem(title: title, action: { DispatchQueue.main.async { run() } })
        item.note = unavailable
        item.isEnabled = item.note == nil
        return item
    }

    // Replaced by the tests, so none of them ever reaches the Mac.
    static var canSleep: () -> Bool = { IOPMSleepEnabled() != 0 }
    static var ask: ((title: String, text: String, button: String)) -> Bool = { q in
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = q.title
        a.informativeText = q.text
        // Return and Escape both cancel: the way out has to be clicked.
        a.addButton(withTitle: L("Cancel")).keyEquivalent = "\r"
        let go = a.addButton(withTitle: q.button)
        go.keyEquivalent = ""; go.hasDestructiveAction = true
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.keyCode == 53 else { return e }
            NSApp.stopModal(withCode: .alertFirstButtonReturn); return nil
        }
        defer { if let escape { NSEvent.removeMonitor(escape) } }
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertSecondButtonReturn
    }
    static var perform: (SessionCommand) -> Void = { command in
        func events(_ verb: String) { NSAppleScript(source: "tell application \"System Events\" to \(verb)")?.executeAndReturnError(nil) }
        switch command {
        case .shutDown: events("shut down")
        case .restart: events("restart")
        case .logOff: events("log out")
        case .sleep:
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset"); p.arguments = ["sleepnow"]
            try? p.run()
        case .switchUser, .lock: break
        }
    }
}
