import SwiftUI
import AppKit

/// The 3.5" Floppy Emulator, in the look of Settings: the drive drawn as a drive with the disk in
/// it, how full that is and where it shows up in the theme; below it the box of labelled disks as
/// tiles (new, insert, rename, a ZIP to pass on, delete). One entry under More opens it.
final class FloppyBoxWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = L("3.5\" Floppy Emulator")
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .aqua)   // the rm colours are light only, as in Settings
            w.contentViewController = NSHostingController(rootView: FloppyBoxView().preferredColorScheme(.light))
            w.setContentSize(NSSize(width: 560, height: 640))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

/// The front of a 3.5" drive: slot, LED, eject key. The slot shows a disk's edge and the LED is
/// green while one is in.
private struct DriveFace: View {
    var loaded: Bool
    var dimmed: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Color.rmSidebarBg)
            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.rmBorderStrong, lineWidth: 1)
            RoundedRectangle(cornerRadius: 2).fill(Color.rmTextPrimary).frame(width: 136, height: 12).offset(x: 16, y: 20)
            if loaded {
                RoundedRectangle(cornerRadius: 1).fill(Color.rmTextSecondary).frame(width: 124, height: 6).offset(x: 22, y: 23)
            }
            RoundedRectangle(cornerRadius: 1).fill(loaded ? Color.rmAccent : Color.rmBorderStrong)
                .frame(width: 12, height: 6).offset(x: 16, y: 52)
            RoundedRectangle(cornerRadius: 2).fill(Color.rmBorder)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.rmBorderStrong, lineWidth: 1))
                .frame(width: 26, height: 14).offset(x: 126, y: 48)
        }
        .frame(width: 168, height: 72)
        .opacity(dimmed ? 0.45 : 1)
        .accessibilityHidden(true)
    }
}

/// A 3.5" disk with its label written on the paper; faded while the disk itself is in the drive.
private struct DiskArt: View {
    var label: String
    var faded: Bool

    private struct Case: Shape {   // the cut corner at the top right
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: r.origin)
                p.addLine(to: CGPoint(x: r.maxX - 10, y: r.minY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 10))
                p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                p.closeSubpath()
            }
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Case().fill(Color.rmTextPrimary)
                Rectangle().fill(Color.rmBorderStrong).frame(width: 46, height: 30).offset(x: 24)
                RoundedRectangle(cornerRadius: 1).fill(Color.rmTextPrimary).frame(width: 10, height: 20).offset(x: 52, y: 5)
                Rectangle().fill(Color.rmSurface).frame(width: 76, height: 52).offset(x: 10, y: 48)
                Rectangle().fill(Color.rmAccent).frame(width: 76, height: 6).offset(x: 10, y: 48)
            }
            .compositingGroup()   // fades as one picture, not layer by layer
            .opacity(faded ? 0.35 : 1)
            Text(label)
                .font(.rmMono(size: 10.5, weight: .medium)).foregroundColor(.rmTextPrimary)
                .lineLimit(3).multilineTextAlignment(.center)
                .frame(width: 68, height: 42, alignment: .top).offset(x: 14, y: 56)
        }
        .frame(width: 96, height: 100)
        .accessibilityHidden(true)
    }
}

private struct UsageBar: View {
    var usage: FAT12.Usage
    var tint: Color
    var height: CGFloat

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.rmDivider)
                Capsule().fill(tint).frame(width: g.size.width * min(1, Double(usage.used) / Double(FAT12.capacity)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct FloppyBoxView: View {
    @State private var disks = FloppyLibrary.all()
    @State private var usage: [UUID: FAT12.Usage] = [:]   // walked once per reload, not per redraw
    @State private var inserted = FloppyDrive.shared.inserted
    @State private var available = FloppyDrive.isAvailable
    @State private var letter = FloppyDrive.driveLetter(forThemeID: ThemeManager.shared.activeTheme?.config.id)
    @State private var selection: UUID?
    @State private var creating = false
    @State private var newLabel = ""
    @State private var createError: String?
    @FocusState private var labelFocused: Bool

    private var selected: Floppy? { disks.first { $0.id == selection } }
    private func used(_ d: Floppy) -> FAT12.Usage { usage[d.id] ?? d.usage }
    private func free(_ d: Floppy) -> String { String(format: L("%@ free"), bytes(used(d).free)) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RMSpacing.section) {
                    VStack(alignment: .leading, spacing: 0) {
                        RMSectionHeaderView(title: "Drive")
                        RMCard { drive }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        RMSectionHeaderView(title: "Disk box",
                                            hint: disks.count == 1 ? L("1 disk") : String(format: L("%d disks"), disks.count))
                        box
                    }
                }
                .padding(RMSpacing.page)
            }
            Rectangle().fill(Color.rmBorder).frame(height: 1)
            actions
        }
        .background(ZStack { Color.rmBg; RMScanline() })
        .frame(minWidth: 560, minHeight: 420)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: FloppyLibrary.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: FloppyDrive.changed)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .fileOperationsDidChange)) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .dockThemeChanged)) { _ in reload() }
    }

    /// The drive itself: what is in it, how full that is and where the theme shows it, with the
    /// eject button; or why there is no drive.
    private var drive: some View {
        HStack(spacing: 16) {
            DriveFace(loaded: available && inserted != nil, dimmed: !available)
            VStack(alignment: .leading, spacing: 6) {
                if !available {
                    Text(L("This theme's computer has no floppy drive")).font(.system(size: 13, weight: .semibold))
                    hint(L("Your disks wait in the box. Windows 3.1 to 2000, Atari TOS, System 6 and System 7.1 have a drive."))
                } else if let d = inserted {
                    HStack(spacing: 8) {
                        Text(d.label).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        RMChip(text: "In the drive", tone: .on)
                    }
                    UsageBar(usage: used(d), tint: .rmAccent, height: 6)
                    Text(String(format: L("%@ used, %@ free"), bytes(used(d).used), bytes(used(d).free)))
                        .font(.rmMono(size: 11)).foregroundColor(.rmTextSecondary)
                    hint(letter.map { String(format: L("It is drive %@: on this theme's computer."), $0) }
                         ?? L("It sits on the desktop, under the hard disk."))
                } else {
                    Text(L("The drive is empty")).font(.system(size: 13, weight: .semibold))
                    hint(L("Pick a disk from the box and insert it."))
                }
            }
            .foregroundColor(.rmTextPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            if available, inserted != nil {
                Button(L("Eject")) { FloppyDrive.shared.eject() }.buttonStyle(RMDefaultButtonStyle()).fixedSize()
            }
        }
    }

    private func hint(_ s: String) -> some View {
        Text(s).font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize(horizontal: false, vertical: true)
    }

    /// The disks as tiles, the last tile a new one; its label is asked for in a card underneath.
    private var box: some View {
        VStack(alignment: .leading, spacing: RMSpacing.md) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 122, maximum: 122), spacing: RMSpacing.md)],
                      alignment: .leading, spacing: RMSpacing.md) {
                ForEach(disks) { tile($0) }
                if !creating {
                    Button { creating = true; labelFocused = true } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.system(size: 16)).accessibilityHidden(true)
                            Text(L("New disk")).font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(.rmTextSecondary)
                        .frame(width: 122, height: 160)
                        .overlay(RoundedRectangle(cornerRadius: RMRadius.tile)
                            .strokeBorder(Color.rmTextTertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if creating {
                RMCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("Label of the new disk")).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary)
                        TextField("", text: $newLabel).textFieldStyle(.roundedBorder)
                            .focused($labelFocused).onSubmit(create).onExitCommand(perform: cancelNew)
                            .accessibilityLabel(L("Label of the new disk"))
                        hint(L("An empty disk holds 1.44 MB."))
                        if let createError { Text(createError).font(.rmSecondary).foregroundColor(.rmDanger) }
                        HStack(spacing: 8) {
                            let empty = newLabel.trimmingCharacters(in: .whitespaces).isEmpty
                            Button(L("Create"), action: create).buttonStyle(RMPrimaryButtonStyle())
                                .disabled(empty).opacity(empty ? 0.5 : 1)
                            Button(L("Cancel"), action: cancelNew).buttonStyle(RMGhostButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func tile(_ d: Floppy) -> some View {
        let isIn = inserted?.id == d.id, isSelected = selection == d.id
        return Button { selection = d.id } label: {
            VStack(spacing: 8) {
                DiskArt(label: d.label, faded: isIn)
                if isIn {
                    RMChip(text: "In the drive", tone: .on)
                } else {
                    VStack(spacing: 4) {
                        UsageBar(usage: used(d), tint: .rmTextSecondary, height: 4)
                        Text(free(d)).font(.rmMono(size: 10.5)).foregroundColor(.rmTextSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(width: 122, height: 160)
            .background(Color.rmSurface)
            .clipShape(RoundedRectangle(cornerRadius: RMRadius.tile))
            .overlay(RoundedRectangle(cornerRadius: RMRadius.tile)
                .strokeBorder(isSelected ? Color.rmAccent : Color.rmBorder, lineWidth: isSelected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.label)
        .accessibilityValue(isIn ? L("In the drive") : free(d))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button(L("Insert")) { insert(d) }.disabled(!available || isIn)
            Button(L("Rename…")) { rename(d) }
            Button(L("Save as ZIP…")) { export(d) }
            Divider()
            Button(L("Delete…")) { delete(d) }
        }
    }

    /// What can be done with the selected disk. One main action: Insert, or Eject for the disk
    /// that is in the drive.
    private var actions: some View {
        let none = selected == nil, isIn = !none && inserted?.id == selection
        return HStack(spacing: 8) {
            if let d = selected {
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.label).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary)
                        .lineLimit(1).truncationMode(.middle)
                    Text(isIn ? L("In the drive") : free(d)).font(.rmMono(size: 11)).foregroundColor(.rmTextSecondary)
                }
            } else {
                hint(L("Select a disk to insert, rename, copy or delete it."))
            }
            Spacer(minLength: 12)
            if isIn {
                Button(L("Eject")) { FloppyDrive.shared.eject() }.buttonStyle(RMPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(L("Insert")) { selected.map(insert) }.buttonStyle(RMPrimaryButtonStyle())
                    .disabled(none || !available).opacity(none || !available ? 0.5 : 1)
                    .keyboardShortcut(.defaultAction)
            }
            Group {
                Button(L("Rename…")) { selected.map(rename) }.buttonStyle(RMDefaultButtonStyle())
                Button(L("Save as ZIP…")) { selected.map(export) }.buttonStyle(RMDefaultButtonStyle())
                Button(L("Delete…")) { selected.map(delete) }.buttonStyle(RMDangerButtonStyle())
            }
            .disabled(none).opacity(none ? 0.5 : 1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, RMSpacing.page)
        .padding(.vertical, RMSpacing.xl)
        .background(Color.rmSurface)
    }

    private func reload() {
        disks = FloppyLibrary.all(); inserted = FloppyDrive.shared.inserted; available = FloppyDrive.isAvailable
        letter = FloppyDrive.driveLetter(forThemeID: ThemeManager.shared.activeTheme?.config.id)
        usage = Dictionary(uniqueKeysWithValues: disks.map { ($0.id, $0.usage) })
    }

    private func cancelNew() { creating = false; newLabel = ""; createError = nil }

    private func create() {
        let label = newLabel.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return }
        let d: Floppy
        do { d = try FloppyLibrary.create(label: label) } catch { createError = error.localizedDescription; return }   // the label stays for another try
        cancelNew()
        reload()
        selection = d.id
    }

    private func insert(_ d: Floppy) {
        guard available else { return }
        FloppyDrive.shared.insert(d)   // the drive locks it in, with its sound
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
