import AppKit

/// Started from the DMG or from Downloads, RetroMac offers to move itself to Applications, as
/// many Mac apps do. A user who could not drag it across ran it from the mounted DMG: no menu-bar
/// icon they could find, the app gone from Finder's search once the DMG was ejected, and no way
/// to turn it off.
enum AppMover {
    /// Whether a bundle at `path` is somewhere it should not run from: a disk image, Downloads,
    /// or Gatekeeper's translocated copy of either.
    static func needsMove(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        if path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/") { return false }
        return path.hasPrefix("/Volumes/") || path.hasPrefix(home + "/Downloads/")
            || path.contains("/AppTranslocation/")
    }

    /// Once per launch, early, before anything is themed.
    static func offerIfNeeded() {
        let bundle = Bundle.main.bundleURL
        guard needsMove(bundle.path), let source = originalURL(of: bundle) else { return }
        let target = URL(fileURLWithPath: "/Applications").appendingPathComponent(bundle.lastPathComponent)
        let alert = NSAlert()
        alert.messageText = L("Move RetroMac to Applications?")
        alert.informativeText = L(source.deletingLastPathComponent().path.hasPrefix("/Volumes/")
            ? "RetroMac is running from the disk image. In Applications it stays put, starts again after an eject or a restart, and is easy to find and remove."
            : "RetroMac is running from your Downloads folder. In Applications it stays put, starts again after an eject or a restart, and is easy to find and remove.")
        alert.addButton(withTitle: L("Move to Applications"))
        alert.addButton(withTitle: L("Not Now"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let fm = FileManager.default
        func fail(_ reason: String) {
            let fail = NSAlert()
            fail.messageText = L("RetroMac could not be moved")
            fail.informativeText = String(format: L("Drag it from the disk image into Applications yourself. (%@)"), reason)
            fail.runModal()
        }
        // Audit 68 P2-03: another app of that name is not ours to replace.
        if FileOperations.exists(target), Bundle(url: target)?.bundleIdentifier != Bundle.main.bundleIdentifier {
            return fail(String(format: L("Applications already holds another app named \u{201C}%@\u{201D}."), target.lastPathComponent))
        }
        // The copy is made beside the old one first, so a failure leaves the old one as it was.
        let staged = target.deletingLastPathComponent().appendingPathComponent(".RetroMac-\(UUID().uuidString).app")
        do {
            // ditto keeps the signature, the notarization ticket and the extended attributes.
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = [source.path, staged.path]
            try ditto.run(); ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? fm.removeItem(at: staged)
            return fail(error.localizedDescription)
        }
        // An older RetroMac still running from Applications quits first, or two would run.
        let me = ProcessInfo.processInfo.processIdentifier
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        where other.processIdentifier != me { other.terminate() }
        // One step: the new copy takes the name, an older one swaps into its place and goes to the Trash.
        if FileOperations.exists(target) {
            guard renamex_np(staged.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
                let reason = FileCopy.reason(errno: errno)
                try? fm.removeItem(at: staged)
                return fail(reason)
            }
            try? fm.trashItem(at: staged, resultingItemURL: nil)
        } else if let failure = FileOperations.publish(staged, at: target, source: source) {
            try? fm.removeItem(at: staged)
            return fail(failure.message)
        }
        // The copy in Applications takes over; this one goes only once that one started.
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: target, configuration: config) { _, error in
            DispatchQueue.main.async {
                guard let error else { NSApp.terminate(nil); return }
                let a = NSAlert()
                a.messageText = String(format: L("RetroMac is in Applications but could not be started from there. (%@)"), error.localizedDescription)
                a.runModal()
            }
        }
    }

    /// The bundle's real place: Gatekeeper runs a quarantined app from a random read-only copy
    /// (App Translocation), and only Security knows where it came from.
    private static func originalURL(of url: URL) -> URL? {
        guard url.path.contains("/AppTranslocation/") else { return url }
        typealias Original = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let sym = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        let original = unsafeBitCast(sym, to: Original.self)
        return original(url as CFURL, nil)?.takeRetainedValue() as URL?
    }
}
