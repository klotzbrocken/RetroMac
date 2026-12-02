import SwiftUI
import AppKit

/// The disk box beside the drive: the labelled disks, a new one, insert and eject, rename, a ZIP
/// to pass on, and delete. The RetroMac menu opens it while a theme with a drive is on.
final class FloppyBoxWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 420),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = L("Disk Box")
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: FloppyBoxView())
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct FloppyBoxView: View {
    @State private var disks = FloppyLibrary.all()
    @State private var inserted = FloppyDrive.shared.inserted?.id
    @State private var selection: UUID?
    @State private var newLabel = ""
    @State private var renaming: UUID?
    @State private var renameText = ""

    private var selected: Floppy? { disks.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(L("Label of a new disk"), text: $newLabel).onSubmit(create)
                Button(L("New Disk"), action: create).disabled(newLabel.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List(selection: $selection) {
                ForEach(disks) { d in
                    HStack {
                        if renaming == d.id {
                            TextField("", text: $renameText).onSubmit { rename(d) }
                        } else {
                            Text(d.label)
                        }
                        Spacer()
                        if inserted == d.id { Text(L("In the drive")).font(.caption).foregroundColor(.accentColor) }
                        Text(String(format: L("%@ free"), ByteCountFormatter.string(fromByteCount: d.usage.free, countStyle: .file)))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .tag(d.id)
                }
            }
            HStack {
                if let d = selected, inserted == d.id {
                    Button(L("Eject")) { FloppyDrive.shared.eject() }
                } else {
                    Button(L("Insert")) {
                        guard let d = selected else { return }
                        FloppyDrive.shared.insert(d)
                        CrashSound.shared.playFloppyAccess(seconds: 0.5)
                    }
                        .disabled(selected == nil || !FloppyDrive.isAvailable)
                        .keyboardShortcut(.defaultAction)
                }
                Button(L("Rename")) { if let d = selected { renameText = d.label; renaming = d.id } }.disabled(selected == nil)
                Spacer()
                Button(L("Pass on a Copy…")) { selected.map(export) }.disabled(selected == nil)
                Button(L("Delete…")) { selected.map(delete) }.disabled(selected == nil)
            }
            if !FloppyDrive.isAvailable {
                Text(L("This theme's computer has no floppy drive. The disks wait here until one does."))
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(minWidth: 360, minHeight: 300)
        .onReceive(NotificationCenter.default.publisher(for: FloppyLibrary.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: FloppyDrive.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .fileOperationsDidChange)) { _ in reload() }
    }

    private func reload() { disks = FloppyLibrary.all(); inserted = FloppyDrive.shared.inserted?.id }

    private func create() {
        let label = newLabel.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, let d = try? FloppyLibrary.create(label: label) else { return }
        newLabel = ""
        reload()
        selection = d.id
    }

    private func rename(_ d: Floppy) {
        renaming = nil
        let label = renameText.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, label != d.label else { return }
        var copy = d; copy.label = label
        try? FloppyLibrary.save(copy)
        FloppyDrive.shared.relabelled(copy)
    }

    private func export(_ d: Floppy) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = d.label + ".zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try FloppyLibrary.exportZIP(d, to: url) } catch { NSAlert(error: error).runModal() }
    }

    private func delete(_ d: Floppy) {
        let a = NSAlert()
        a.messageText = String(format: L("Throw away the disk \u{201C}%@\u{201D}?"), d.label)
        a.informativeText = L("The disk and its files go to the Trash.")
        a.addButton(withTitle: L("Move to Trash")); a.addButton(withTitle: L("Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do { try FloppyLibrary.delete(d) } catch { NSAlert(error: error).runModal() }
        selection = nil
    }
}
