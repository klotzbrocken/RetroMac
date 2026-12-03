import SwiftUI
import AppKit

/// The 3.5" Floppy Emulator: the drive with its disk and Eject on top, the box of labelled disks
/// below (new, insert, rename, a ZIP to pass on, delete). One entry under More opens it.
final class FloppyBoxWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 440),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = L("3.5\" Floppy Emulator")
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
    @State private var inserted = FloppyDrive.shared.inserted
    @State private var available = FloppyDrive.isAvailable
    @State private var selection: UUID?
    @State private var newLabel = ""
    @State private var createError: String?

    private var selected: Floppy? { disks.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            drive
            HStack {
                TextField(L("Label of a new disk"), text: $newLabel).onSubmit(create)
                Button(L("New Disk"), action: create).fixedSize()
                    .disabled(newLabel.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let createError { Text(createError).font(.caption).foregroundColor(.red) }
            List(selection: $selection) {
                ForEach(disks) { d in
                    HStack {
                        Image(systemName: "square.fill").foregroundColor(.secondary).font(.caption)
                        Text(d.label).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if inserted?.id == d.id { Text(L("In the drive")).font(.caption).foregroundColor(.accentColor) }
                        Text(String(format: L("%@ free"), ByteCountFormatter.string(fromByteCount: d.usage.free, countStyle: .file)))
                            .font(.caption).foregroundColor(.secondary).monospacedDigit()
                    }
                    .tag(d.id)
                    .contextMenu {
                        Button(L("Insert")) { insert(d) }.disabled(!available || inserted?.id == d.id)
                        Button(L("Rename…")) { rename(d) }
                        Button(L("Pass on a Copy…")) { export(d) }
                        Divider()
                        Button(L("Delete…")) { delete(d) }
                    }
                }
            }
            HStack {
                Button(L("Insert")) { selected.map(insert) }
                    .disabled(selected == nil || !available || inserted?.id == selection)
                    .keyboardShortcut(.defaultAction)
                Button(L("Rename…")) { selected.map(rename) }.disabled(selected == nil)
                Spacer(minLength: 12)
                Button(L("Pass on a Copy…")) { selected.map(export) }.disabled(selected == nil)
                Button(L("Delete…")) { selected.map(delete) }.disabled(selected == nil)
            }
            .fixedSize(horizontal: false, vertical: true)
            .buttonStyle(.bordered)
        }
        .padding(14)
        .frame(minWidth: 480, minHeight: 360)
        .onReceive(NotificationCenter.default.publisher(for: FloppyLibrary.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: FloppyDrive.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .fileOperationsDidChange)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .dockThemeChanged)) { _ in reload() }
    }

    /// The drive itself: what is in it and the eject button, or why there is none.
    private var drive: some View {
        HStack(spacing: 12) {
            Image(systemName: "externaldrive").font(.system(size: 26)).foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Drive")).font(.headline)
                if !available {
                    Text(L("This theme's computer has no floppy drive. The disks wait here until one does."))
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if let d = inserted {
                    Text(d.label).lineLimit(1).truncationMode(.middle)
                } else {
                    Text(L("Empty. Choose a disk below and insert it.")).foregroundColor(.secondary)
                }
            }
            Spacer()
            if inserted != nil {
                Button(L("Eject")) { FloppyDrive.shared.eject() }.fixedSize()
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .quaternaryLabelColor).opacity(0.5)))
    }

    private func reload() {
        disks = FloppyLibrary.all(); inserted = FloppyDrive.shared.inserted; available = FloppyDrive.isAvailable
    }

    private func create() {
        let label = newLabel.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return }
        let d: Floppy
        do { d = try FloppyLibrary.create(label: label) } catch { createError = error.localizedDescription; return }   // the label stays for another try
        newLabel = ""; createError = nil
        reload()
        selection = d.id
    }

    private func insert(_ d: Floppy) {
        guard available else { return }
        FloppyDrive.shared.insert(d)
        CrashSound.shared.playFloppyAccess(seconds: 0.5)
    }

    /// Asked in a small sheet of its own: a text field inside a List row never took the focus.
    private func rename(_ d: Floppy) {
        let a = NSAlert()
        a.messageText = L("Rename the disk")
        a.addButton(withTitle: L("Rename")); a.addButton(withTitle: L("Cancel"))
        let field = NSTextField(string: d.label)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        a.accessoryView = field
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let label = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, label != d.label else { return }
        var copy = d; copy.label = label
        do { try FloppyLibrary.save(copy) } catch { NSAlert(error: error).runModal(); return }
        FloppyDrive.shared.relabelled(copy)
        reload()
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
