import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// The nine-pin printer: a PDF in (from the Print dialog's PDF menu, Open With, a drop or
/// Choose…), its pages struck as dots, out as a PDF or a page as PNG. Premium.
final class DotMatrixWindow {
    private static var window: NSWindow?
    private static let model = DotMatrixModel()

    /// Opens the printer, with `pdf` loaded when given; the unlock screen while unlicensed.
    static func show(pdf: URL? = nil) {
        guard LicenseManager.shared.isLicensed else {
            (NSApp.delegate as? AppDelegate)?.presentUnlockScreen(); return
        }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = L("Dot Matrix Printer")
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: DotMatrixView(model: model))
            w.center()
            window = w
        }
        if let pdf { model.load(pdf) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class DotMatrixModel: ObservableObject {
    @Published var doc: PDFDocument?
    @Published var name = ""
    @Published var pageIndex = 0
    @Published var preview: CGImage?
    @Published var perforation = true { didSet { refresh() } }
    @Published var busy = false
    @Published var inPrintDialog = DotMatrix.isInPrintDialog

    func load(_ url: URL) {
        guard let d = PDFDocument(url: url) else { NSSound.beep(); return }
        doc = d; name = url.deletingPathExtension().lastPathComponent; pageIndex = 0
        refresh()
    }

    func refresh() {
        guard let page = doc?.page(at: pageIndex) else { preview = nil; return }
        let options = DotMatrix.Options(perforation: perforation)
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let img = DotMatrix.render(page, options: options)
            DispatchQueue.main.async { self.preview = img; self.busy = false }
        }
    }

    func choose() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.pdf]
        if p.runModal() == .OK, let u = p.url { load(u) }
    }

    func savePDF() {
        guard let doc else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.pdf]; p.nameFieldStringValue = name + " (dot matrix).pdf"
        guard p.runModal() == .OK, let url = p.url else { return }
        let options = DotMatrix.Options(perforation: perforation)
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let data = DotMatrix.printout(of: doc, options: options)
            DispatchQueue.main.async {
                self.busy = false
                do { try data?.write(to: url) } catch { NSAlert(error: error).runModal() }
            }
        }
    }

    func savePNG() {
        guard let preview, let data = DotMatrix.png(preview) else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.png]; p.nameFieldStringValue = name + " p\(pageIndex + 1).png"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try data.write(to: url) } catch { NSAlert(error: error).runModal() }
    }

    func setInPrintDialog(_ on: Bool) {
        do { try DotMatrix.setInPrintDialog(on) } catch { NSAlert(error: error).runModal() }
        inPrintDialog = DotMatrix.isInPrintDialog
    }
}

private struct DotMatrixView: View {
    @ObservedObject var model: DotMatrixModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(L("Choose PDF…")) { model.choose() }
                if let doc = model.doc {
                    Text(model.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Stepper(String(format: L("Page %d of %d"), model.pageIndex + 1, doc.pageCount), onIncrement: {
                        if model.pageIndex + 1 < doc.pageCount { model.pageIndex += 1; model.refresh() }
                    }, onDecrement: {
                        if model.pageIndex > 0 { model.pageIndex -= 1; model.refresh() }
                    })
                } else { Spacer() }
            }
            ZStack {
                Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
                if let img = model.preview {
                    ScrollView([.vertical, .horizontal]) {
                        Image(decorative: img, scale: 2).interpolation(.none)
                    }
                } else {
                    Text(L("Drop a PDF here, or print from any app with PDF ▸ Print as Dot Matrix (RetroMac)."))
                        .multilineTextAlignment(.center).foregroundColor(.secondary).padding()
                }
                if model.busy { ProgressView() }
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.pathExtension.lowercased() == "pdf" { DispatchQueue.main.async { model.load(url) } }
                }
                return true
            }
            Toggle(L("Continuous paper with tractor holes"), isOn: $model.perforation)
            Toggle(L("Offer in the Print dialog's PDF menu"), isOn: Binding(get: { model.inPrintDialog }, set: { model.setInPrintDialog($0) }))
            HStack {
                Text(L("A nine-pin simulation after the Epson LX-350: 144 dots per inch, struck through a ribbon."))
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button(L("Save Page as PNG…")) { model.savePNG() }.disabled(model.preview == nil)
                Button(L("Save as PDF…")) { model.savePDF() }.disabled(model.doc == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(minWidth: 480, minHeight: 520)
    }
}
