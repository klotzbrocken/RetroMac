import SwiftUI
import PDFKit
import Combine
import UniformTypeIdentifiers

/// The nine-pin printer: a PDF in (from the printer RetroMac Dot Matrix in any Print dialog, the
/// Print dialog's PDF menu, Open With, a drop or Choose…), its pages struck as dots, out as a PDF,
/// a page as PNG or on paper. Premium.
final class DotMatrixWindow {
    private static var window: NSWindow?
    private static let model = DotMatrixModel()

    /// Whether RetroMac Dot Matrix stands in the Print dialogs' printer list. On by default.
    static var asPrinter: Bool {
        get { UserDefaults.standard.object(forKey: "dotMatrixPrinter") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dotMatrixPrinter"); syncPrinter() }
    }
    private static var licenseWatch: AnyCancellable?

    /// Starts or stops the printer: running while licensed and wanted. Called once at launch.
    static func syncPrinter() {
        let printer = DotMatrixPrinter.shared
        if printer.onJob == nil {
            printer.onJob = { doc, name, id in show(document: doc, name: name, job: id) }
            printer.onCancel = { id in model.cancel(job: id) }
        }
        if licenseWatch == nil {
            licenseWatch = LicenseManager.shared.$isLicensed.dropFirst().receive(on: DispatchQueue.main).sink { _ in syncPrinter() }
        }
        if LicenseManager.shared.isLicensed && asPrinter { printer.start() } else { printer.stop() }
    }

    /// A job from the printer: it comes out at once, sound and all, or waits for the one printing.
    static func show(document: PDFDocument, name: String, job: Int? = nil) {
        show()
        guard window != nil else { if let job { DotMatrixPrinter.shared.setState(job, 7) }; return }
        model.enqueue(document, name: name, job: job)
    }

    /// Opens the printer, with `pdf` loaded when given; the unlock screen while unlicensed.
    static func show(pdf: URL? = nil) {
        guard LicenseManager.shared.isLicensed else {
            (NSApp.delegate as? AppDelegate)?.presentUnlockScreen(); return
        }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 760),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = L("Dot Matrix Printer")
            w.isReleasedWhenClosed = false
            w.collectionBehavior.insert(.fullScreenPrimary)   // RetroMac is a menu-bar app: full screen is not offered by itself
            w.contentViewController = NSHostingController(rootView: DotMatrixView(model: model))
            w.setContentSize(NSSize(width: 760, height: 760))   // the hosting controller starts at the view's minimum
            w.center()
            // Closing the window switches the printer off: what prints and what waits is cancelled.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in model.cancelAll() }
            window = w
        }
        if let pdf { model.enqueue(pdf) }   // from the Print dialog's PDF menu: it prints at once, or next
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

final class DotMatrixModel: ObservableObject {
    @Published var doc: PDFDocument?
    @Published var name = ""
    @Published var pageIndex = 0
    @Published var preview: CGImage?
    /// The page `preview` was struck for; it can lag behind `pageIndex` while one is computed.
    @Published var previewPage = 0
    /// Jobs that came in while another printed, first in first out.
    @Published var waiting: [(doc: PDFDocument, name: String, job: Int?)] = []
    /// The documents shown before, newest first, so a job the next one replaced can still be
    /// saved or printed again. Twenty at most: each holds its pages in memory.
    @Published var earlier: [(doc: PDFDocument, name: String, at: Date)] = []
    static let keptEarlier = 20
    /// When the document shown came, for its label once it is earlier.
    private var shownAt = Date()

    /// Each earlier document's menu label: its name and when it came, numbered where both repeat.
    var earlierLabels: [String] {
        let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .medium
        var seen: [String: Int] = [:]
        return earlier.map { e in
            let l = "\(e.name) \u{2013} \(f.string(from: e.at))"
            seen[l, default: 0] += 1
            return seen[l]! > 1 ? "\(l) (\(seen[l]!))" : l
        }
    }
    @Published var perforation = true { didSet { refresh() } }
    @Published var busy = false
    @Published var inPrintDialog = DotMatrix.isInPrintDialog
    @Published var asPrinter = DotMatrixWindow.asPrinter { didSet { DotMatrixWindow.asPrinter = asPrinter } }
    /// How much of the page has come out of the printer, 0…1; 1 when not printing.
    @Published var printed: CGFloat = 1
    @Published var printing = false
    @Published var sound = UserDefaults.standard.object(forKey: "dotMatrixSound") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sound, forKey: "dotMatrixSound"); if !sound { player?.stop() } }
    }
    private var player: NSSound?
    private var timer: Timer?
    private var run = 0
    private var previewRun = 0
    /// The printer job on the paper now, reported back when it is out or stopped.
    private var job: Int?

    /// A PDF that can't be read says so, with its name.
    private static func read(_ url: URL) -> PDFDocument? {
        if let d = PDFDocument(url: url), d.pageCount > 0 { return d }
        let a = NSAlert(); a.alertStyle = .warning
        a.messageText = String(format: L("\u{201C}%@\u{201D} could not be read as a PDF."), url.lastPathComponent)
        a.runModal()
        return nil
    }

    func load(_ url: URL, print: Bool = false) {
        guard let d = Self.read(url) else { return }
        load(d, name: url.deletingPathExtension().lastPathComponent, print: print)
    }

    func load(_ d: PDFDocument, name: String, print: Bool = false, job: Int? = nil, at: Date = Date()) {
        stop(advance: false)
        if let old = doc, old !== d {
            earlier.removeAll { $0.doc === old || $0.doc === d }
            earlier.insert((old, self.name, shownAt), at: 0)
            earlier = Array(earlier.prefix(Self.keptEarlier))
        }
        doc = d; self.name = name; pageIndex = 0; self.job = job; shownAt = at
        refresh()
        if print { printPages() }
    }

    /// Printed now, or after the one printing.
    func enqueue(_ url: URL) {
        guard let d = Self.read(url) else { return }
        enqueue(d, name: url.deletingPathExtension().lastPathComponent, job: nil)
    }
    func enqueue(_ d: PDFDocument, name: String, job: Int?) {
        if printing { waiting.append((d, name, job)) } else { load(d, name: name, print: true, job: job) }
    }

    /// The Mac's print queue cancelled a job: off the paper, or out of the line.
    func cancel(job id: Int) {
        if job == id { stop() } else { waiting.removeAll { $0.job == id } }
    }

    /// The window closes: everything printing or waiting is cancelled.
    func cancelAll() {
        for w in waiting { if let j = w.job { DotMatrixPrinter.shared.setState(j, 7) } }
        waiting = []
        stop(advance: false)
    }

    /// The job on the paper is out (9) or stopped (7); with `advance` the next one feeds in.
    private func end(_ state: Int32, advance: Bool) {
        if let j = job { DotMatrixPrinter.shared.setState(j, state) }
        job = nil
        guard advance, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        load(next.doc, name: next.name, print: true, job: next.job)
    }

    /// Prints from the page shown to the last, the paper coming out band by band with the
    /// printer's sound; the picture is the same with the sound off.
    func printPages() {
        guard let page = doc?.page(at: pageIndex) else { return }
        halt()
        let this = run, withSound = sound
        printing = true; printed = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let d = DotMatrix.dots(for: page)
            let tl = DotMatrixSound.timeline(w: d.w, h: d.h, bits: d.bits)
            let wav = withSound ? DotMatrixSound.wav(w: d.w, h: d.h, bits: d.bits) : nil
            DispatchQueue.main.async {
                guard this == self.run else { return }
                if let wav { self.player = NSSound(data: wav); self.player?.play() }
                let start = Date(), bands = tl.bandEnds, rows = CGFloat(d.h)
                self.timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
                    guard let self else { t.invalidate(); return }
                    let el = Date().timeIntervalSince(start)
                    let done = bands.firstIndex { $0 > el } ?? bands.count
                    self.printed = min(1, CGFloat(done * DotMatrix.band) / rows)
                    guard el >= tl.duration else { return }
                    t.invalidate(); self.timer = nil
                    if let doc = self.doc, self.pageIndex + 1 < doc.pageCount {
                        self.pageIndex += 1; self.refresh(); self.printPages()   // the next sheet feeds in
                    } else { self.printing = false; self.printed = 1; self.end(9, advance: true) }
                }
            }
        }
    }

    /// Stop: the job on the paper is cancelled, and the next one waiting feeds in.
    func stop(advance: Bool = true) {
        let wasPrinting = printing || job != nil
        halt()
        if wasPrinting { end(7, advance: advance) }
    }

    /// The head and the sound stop; the job stays where it is.
    private func halt() {
        run += 1
        timer?.invalidate(); timer = nil
        player?.stop(); player = nil
        printing = false; printed = 1
    }

    /// The page shown, struck again; only the latest request's picture is kept.
    func refresh() {
        previewRun += 1
        let this = previewRun, index = pageIndex
        guard let page = doc?.page(at: index) else { preview = nil; busy = false; return }
        let options = DotMatrix.Options(perforation: perforation)
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let img = DotMatrix.render(page, options: options)
            DispatchQueue.main.async {
                guard this == self.previewRun else { return }
                self.preview = img; self.previewPage = index; self.busy = false
            }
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
            let result = Result { try DotMatrix.printout(of: doc, options: options) }
            DispatchQueue.main.async {
                self.busy = false
                do { try result.get().write(to: url) } catch { NSAlert(error: error).runModal() }
            }
        }
    }

    /// The picture on screen, once it is the page shown.
    func savePNG() {
        guard !busy, let preview, let data = DotMatrix.png(preview) else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.png]; p.nameFieldStringValue = name + " p\(previewPage + 1).png"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try data.write(to: url) } catch { NSAlert(error: error).runModal() }
    }

    /// The struck pages to a real printer: the printout as a PDF, through the Mac's Print dialog.
    func printOnPaper() {
        guard let doc else { return }
        let options = DotMatrix.Options(perforation: perforation)
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try DotMatrix.printout(of: doc, options: options) }
            DispatchQueue.main.async {
                self.busy = false
                let out: PDFDocument
                do {
                    guard let d = PDFDocument(data: try result.get()) else { NSSound.beep(); return }
                    out = d
                } catch { NSAlert(error: error).runModal(); return }
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.jobDisposition = .spool
                out.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true)?
                    .runModal(for: NSApp.keyWindow ?? NSWindow(), delegate: nil, didRun: nil, contextInfo: nil)
            }
        }
    }

    func setInPrintDialog(_ on: Bool) {
        do { try DotMatrix.setInPrintDialog(on) } catch { NSAlert(error: error).runModal() }
        inPrintDialog = DotMatrix.isInPrintDialog
    }
}

/// A filled button that keeps its colour in a window in the back too (a prominent button turns grey).
private struct Filled: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View { FilledLabel(configuration: configuration, color: color) }
    private struct FilledLabel: View {
        let configuration: Configuration, color: Color
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.font(.body.weight(.semibold)).foregroundColor(.white)
                .padding(.horizontal, 22).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(color.opacity(!enabled ? 0.35 : configuration.isPressed ? 0.75 : 1)))
                .contentShape(Rectangle())
        }
    }
}

/// The printer's window in the Mac's own controls: the PDF and its pages on top, the paper as wide
/// as the window in the middle (full screen too), the switches and the saving below.
private struct DotMatrixView: View {
    @ObservedObject var model: DotMatrixModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(L("Choose PDF…")) { model.choose() }.disabled(model.printing)   // the printer finishes first
                if let doc = model.doc {
                    Text(model.name).lineLimit(1).truncationMode(.middle)
                    if !model.earlier.isEmpty {
                        Menu(L("Earlier")) {
                            ForEach(Array(zip(model.earlier, model.earlierLabels).enumerated()), id: \.offset) { _, row in
                                Button(row.1) { model.load(row.0.doc, name: row.0.name, at: row.0.at) }
                            }
                        }
                        .fixedSize().disabled(model.printing)
                    }
                    if !model.waiting.isEmpty {
                        Text(String(format: L("+%d waiting"), model.waiting.count)).foregroundColor(.secondary).fixedSize()
                    }
                    Spacer()
                    Stepper(String(format: L("Page %d of %d"), model.pageIndex + 1, doc.pageCount), onIncrement: {
                        if model.pageIndex + 1 < doc.pageCount { model.pageIndex += 1; model.refresh() }
                    }, onDecrement: {
                        if model.pageIndex > 0 { model.pageIndex -= 1; model.refresh() }
                    })
                    .disabled(model.printing)   // the sheets come out in order
                } else { Spacer() }
            }
            GeometryReader { g in
                ZStack {
                    Rectangle().fill(Color(nsColor: .underPageBackgroundColor))
                    if let img = model.preview {
                        ScrollView(.vertical) {
                            Image(decorative: img, scale: 1).resizable().interpolation(.medium)
                                .aspectRatio(CGFloat(img.width) / CGFloat(img.height), contentMode: .fit)
                                .frame(width: max(200, g.size.width - 32))
                                // The paper comes out band by band while it prints.
                                .mask(alignment: .top) { GeometryReader { p in Rectangle().frame(height: p.size.height * model.printed) } }
                                .padding(16)
                        }
                    } else {
                        Text(String(format: L("Drop a PDF here, or print from any app to the printer \u{201C}%@\u{201D}."), DotMatrixPrinter.name))
                            .multilineTextAlignment(.center).foregroundColor(.secondary).padding()
                    }
                    if model.busy { ProgressView() }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.pathExtension.lowercased() == "pdf" { DispatchQueue.main.async { if model.printing { NSSound.beep() } else { model.load(url) } } }
                }
                return true
            }
            HStack {
                Toggle(L("Continuous paper with tractor holes"), isOn: $model.perforation)
                Spacer()
                Toggle(L("Printer sound"), isOn: $model.sound)
            }
            Toggle(String(format: L("Show as the printer \u{201C}%@\u{201D} in every Print dialog"), DotMatrixPrinter.name), isOn: $model.asPrinter)
            Toggle(L("Offer in the Print dialog's PDF menu"), isOn: Binding(get: { model.inPrintDialog }, set: { model.setInPrintDialog($0) }))
            Text(L("A nine-pin simulation after the Epson LX-350: 144 dots per inch, struck through a ribbon."))
                .font(.caption).foregroundColor(.secondary)
            // Print is the window's main button, with the others at the bottom right, in green (Maik).
            HStack {
                Spacer()
                Button(L("Print on Paper…")) { model.printOnPaper() }.disabled(model.doc == nil)
                Button(L("Save Page as PNG…")) { model.savePNG() }.disabled(model.preview == nil || model.busy)
                Button(L("Save as PDF…")) { model.savePDF() }.disabled(model.doc == nil)
                if model.printing { Button(L("Stop")) { model.stop() }.buttonStyle(Filled(color: .red)) }
                else { Button(L("Print")) { model.printPages() }.buttonStyle(Filled(color: .green)).disabled(model.doc == nil).keyboardShortcut(.defaultAction) }
            }
        }
        .padding(14)
        .frame(minWidth: 560, minHeight: 520)
    }
}
