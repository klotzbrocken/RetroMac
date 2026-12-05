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
            w.appearance = NSAppearance(named: .aqua)   // the rm colours are light only, as in Settings
            w.contentViewController = NSHostingController(rootView: DotMatrixView(model: model).preferredColorScheme(.light))
            // The hosting controller starts at the view's minimum. Tall enough that a job printing, one
            // waiting, three earlier documents and the switches stand without scrolling; never taller
            // than the screen has room for under the title bar.
            let room = (NSScreen.main?.visibleFrame.height ?? 880) - 28
            w.setContentSize(NSSize(width: 760, height: min(880, room)))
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

    /// A waiting job taken out of the line in the window; the Mac's print queue hears it is cancelled.
    func removeWaiting(at i: Int) {
        guard waiting.indices.contains(i) else { return }
        if let j = waiting.remove(at: i).job { DotMatrixPrinter.shared.setState(j, 7) }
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
        guard p.runModal() == .OK, let u = p.url else { return }
        // A job that came in while the panel was open is printing: the chosen PDF waits its turn
        // instead of taking it off the paper and leaving the line behind it standing.
        if printing { enqueue(u) } else { load(u) }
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

/// The printer drawn as one: its case with the name it has in the Print dialogs, the paper knob
/// at the side, and under it the slot the paper comes out of.
private struct PrinterCase: View {
    private let shape = UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 8)
    private let knob = UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)

    var body: some View {
        VStack(spacing: 0) {
            Text(DotMatrixPrinter.name).font(.system(size: 12.5, weight: .semibold)).foregroundColor(.rmTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.bottom, 4).frame(height: 44)
                .background(Color.rmSidebarBg)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.rmBorder).frame(height: 4) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.rmBorderStrong, lineWidth: 1))
                .overlay(alignment: .trailing) {
                    knob.fill(Color.rmBorder).overlay(knob.strokeBorder(Color.rmBorderStrong, lineWidth: 1))
                        .frame(width: 7, height: 24).offset(x: 7, y: -2).accessibilityHidden(true)
                }
            UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3).fill(Color.rmTextPrimary)
                .frame(height: 10).padding(.horizontal, 8).accessibilityHidden(true)
        }
    }
}

/// The printer's window in the look of Settings: on the left the printer drawn as one with the
/// paper coming out of it, as wide as the column; on the right what prints and what waits, the
/// documents shown before and the four switches in two groups; along the bottom the PDF in on the
/// left and the ways out on the right, Print the green one (Maik).
private struct DotMatrixView: View {
    @ObservedObject var model: DotMatrixModel

    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .medium; return f }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: RMSpacing.section) {
                VStack(alignment: .leading, spacing: RMSpacing.xl) {
                    if let doc = model.doc { heading(doc) }
                    stage
                    Text(L("A nine-pin simulation after the Epson LX-350: 144 dots per inch, struck through a ribbon."))
                        .font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize(horizontal: false, vertical: true)
                }
                ScrollView { side.padding(.bottom, 2) }.frame(width: 240)
            }
            .padding(RMSpacing.page)
            Rectangle().fill(Color.rmBorder).frame(height: 1)
            actions
        }
        .background(ZStack { Color.rmBg; RMScanline() })
        .frame(minWidth: 640, minHeight: 520)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.pathExtension.lowercased() == "pdf" { DispatchQueue.main.async { if model.printing { NSSound.beep() } else { model.load(url) } } }
            }
            return true
        }
    }

    private func pages(_ n: Int) -> String { n == 1 ? L("1 page") : String(format: L("%d pages"), n) }

    /// The document shown: its name, what the printer does with it, and the page to look at.
    private func heading(_ doc: PDFDocument) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.rmTextPrimary)
                    .lineLimit(1).truncationMode(.middle)
                Text(model.printing ? String(format: L("Printing page %d of %d"), model.pageIndex + 1, doc.pageCount) : pages(doc.pageCount))
                    .font(.rmSecondary).foregroundColor(.rmTextSecondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {   // the sheets come out in order: no leafing while it prints
                let first = model.pageIndex == 0, last = model.pageIndex + 1 >= doc.pageCount
                Button { model.pageIndex -= 1; model.refresh() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(RMDefaultButtonStyle()).disabled(first).opacity(first ? 0.5 : 1)
                    .accessibilityLabel(L("Previous page"))
                Text(String(format: L("Page %d of %d"), model.pageIndex + 1, doc.pageCount))
                    .font(.system(size: 12.5)).monospacedDigit().foregroundColor(.rmTextPrimary).fixedSize()
                Button { model.pageIndex += 1; model.refresh() } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(RMDefaultButtonStyle()).disabled(last).opacity(last ? 0.5 : 1)
                    .accessibilityLabel(L("Next page"))
            }
            .disabled(model.printing).opacity(model.printing ? 0.5 : 1)
        }
    }

    /// The printer and its paper, or the ways to put paper in.
    private var stage: some View {
        VStack(spacing: 0) {
            PrinterCase()
            if model.doc == nil {
                empty.padding(.top, RMSpacing.xl)
                Spacer(minLength: 0)
            } else {
                GeometryReader { g in
                    ZStack {
                        if let img = model.preview {
                            ScrollView(.vertical) {
                                Image(decorative: img, scale: 1).resizable().interpolation(.medium)
                                    .aspectRatio(CGFloat(img.width) / CGFloat(img.height), contentMode: .fit)
                                    .frame(width: max(200, g.size.width - 32))
                                    // The paper comes out band by band while it prints.
                                    .mask(alignment: .top) { GeometryReader { p in Rectangle().frame(height: p.size.height * model.printed) } }
                                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                                    .overlay(alignment: .topLeading) { if model.printing { head } }
                                    .frame(maxWidth: .infinity).padding(.bottom, RMSpacing.card)
                            }
                        }
                        if model.busy { ProgressView() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(RMSpacing.card)
        .background(Color.rmSurface2)
        .clipShape(RoundedRectangle(cornerRadius: RMRadius.card))
        .overlay(RoundedRectangle(cornerRadius: RMRadius.card).strokeBorder(Color.rmBorder, lineWidth: 1))
    }

    /// The head at the band being struck; it crosses as the paper's picture is redrawn, 30 times a second.
    private var head: some View {
        GeometryReader { p in
            let y = p.size.height * model.printed
            let x = (p.size.width - 30) * abs(sin(Date().timeIntervalSinceReferenceDate * 4))
            Rectangle().fill(Color.rmTextTertiary).frame(height: 1).offset(y: y)
            RoundedRectangle(cornerRadius: 2).fill(Color.rmTextPrimary).frame(width: 30, height: 9).offset(x: x, y: y - 4)
        }
        .accessibilityHidden(true)
    }

    private var empty: some View {
        VStack(spacing: RMSpacing.xxl) {
            Text(L("No paper in the printer")).font(.system(size: 15, weight: .semibold)).foregroundColor(.rmTextPrimary)
            VStack(alignment: .leading, spacing: RMSpacing.md) {
                if model.asPrinter {
                    way(L("Print from any app."), String(format: L("Choose the printer \u{201C}%@\u{201D} in its Print dialog."), DotMatrixPrinter.name))
                }
                way(L("Drop a PDF on this window."), L("It waits here until you press Print."))
                way(L("Or pick one from the Mac."), L("Any PDF will do."))
            }
            .frame(maxWidth: 320)
            Button(L("Choose PDF…")) { model.choose() }.buttonStyle(RMDefaultButtonStyle())
        }
        .padding(.horizontal, 24).padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(Color.rmSurface)
        .clipShape(RoundedRectangle(cornerRadius: RMRadius.tile))
        .overlay(RoundedRectangle(cornerRadius: RMRadius.tile)
            .strokeBorder(Color.rmTextTertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    private func way(_ lead: String, _ rest: String) -> some View {
        (Text(lead).fontWeight(.semibold).foregroundColor(.rmTextPrimary) + Text(" " + rest).foregroundColor(.rmTextSecondary))
            .font(.rmBody).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Beside the paper: the line of jobs, the documents shown before, and the switches, those for
    /// the printout apart from those for where the printer shows up on the Mac.
    private var side: some View {
        VStack(alignment: .leading, spacing: RMSpacing.section) {
            group("Queue") { queue }
            group("Earlier") { earlier }
            group("Paper and sound") {
                RMRow(label: "Continuous paper", hint: "With tractor holes at the sides.") { flip($model.perforation) }
                RMRow(label: "Printer sound", hint: "The head, the feed, every band.", isLast: true) { flip($model.sound) }
            }
            group("On this Mac") {
                RMRow(label: "In every Print dialog",
                      hint: String(format: L("As the printer \u{201C}%@\u{201D}."), DotMatrixPrinter.name)) { flip($model.asPrinter) }
                RMRow(label: "In the PDF menu",
                      hint: "As \u{201C}Print as Dot Matrix (RetroMac)\u{201D}, at the bottom of a Print dialog.", isLast: true) {
                    flip(Binding(get: { model.inPrintDialog }, set: { model.setInPrintDialog($0) }))
                }
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: @escaping () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RMSectionHeaderView(title: title)
            RMCard(bodyPadding: 0) { VStack(alignment: .leading, spacing: 0, content: content) }
        }
    }

    private func flip(_ on: Binding<Bool>) -> some View { Toggle("", isOn: on).toggleStyle(.switch).tint(.rmAccent) }

    private func note(_ s: String) -> some View {
        Text(s).font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var rule: some View { Rectangle().fill(Color.rmDivider).frame(height: 1) }

    /// What prints, how far it is, and what waits behind it, each to be taken out again.
    @ViewBuilder private var queue: some View {
        if model.printing, let doc = model.doc {
            let done = (Double(model.pageIndex) + Double(model.printed)) / Double(max(1, doc.pageCount))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(model.name).font(.system(size: 13, weight: .medium)).foregroundColor(.rmTextPrimary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(String(format: "%d %%", Int(done * 100))).font(.rmMono(size: 10.5)).foregroundColor(.rmTextSecondary)
                }
                ProgressView(value: min(1, done)).progressViewStyle(.linear).tint(.rmAccent).accessibilityHidden(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
        } else {
            note(L("Nothing is printing. What you send while a page prints waits here."))
        }
        ForEach(Array(model.waiting.enumerated()), id: \.offset) { i, w in
            rule
            HStack(spacing: 8) {
                Text("\(i + 1)").font(.rmSecondary).foregroundColor(.rmTextSecondary).accessibilityHidden(true)
                Text(w.name).font(.rmBody).foregroundColor(.rmTextPrimary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(pages(w.doc.pageCount)).font(.rmSecondary).foregroundColor(.rmTextSecondary).fixedSize()
                Button { model.removeWaiting(at: i) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundColor(.rmTextSecondary)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: L("Remove \u{201C}%@\u{201D} from the queue"), w.name))
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 5)
        }
        if model.printing {
            rule
            note(L("Closing the window cancels what prints and what waits."))
        }
    }

    /// The documents shown before, newest first; a click shows one again.
    @ViewBuilder private var earlier: some View {
        ForEach(Array(zip(model.earlier, model.earlierLabels).enumerated()), id: \.offset) { _, row in
            Button { model.load(row.0.doc, name: row.0.name, at: row.0.at) } label: {
                HStack(spacing: 8) {
                    Text(row.0.name).font(.rmBody).foregroundColor(.rmTextPrimary).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(Self.clock.string(from: row.0.at)).font(.rmSecondary).monospacedDigit().foregroundColor(.rmTextSecondary).fixedSize()
                }
                .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(row.1)
            .disabled(model.printing).opacity(model.printing ? 0.5 : 1)   // the printer finishes first
            rule
        }
        note(model.earlier.isEmpty ? L("Documents you printed before come back from here.")
             : String(format: L("Click one to bring it back. The last %d stay until RetroMac quits."), DotMatrixModel.keptEarlier))
    }

    /// The PDF in on the left; on the right the ways out, Print the main one.
    private var actions: some View {
        let none = model.doc == nil
        return HStack(spacing: 8) {
            Button(L("Choose PDF…")) { model.choose() }.buttonStyle(RMDefaultButtonStyle())
                .disabled(model.printing).opacity(model.printing ? 0.5 : 1)   // the printer finishes first
            Spacer(minLength: 12)
            Group {
                Button(L("Print on paper…")) { model.printOnPaper() }.buttonStyle(RMDefaultButtonStyle())
                    .help(L("Sends the struck pages to a real printer."))
                Menu(L("Save as")) {
                    Button(L("All pages as a PDF…")) { model.savePDF() }
                    Button(L("This page as a PNG…")) { model.savePNG() }.disabled(model.preview == nil || model.busy)
                }
                .fixedSize()
            }
            .disabled(none).opacity(none ? 0.5 : 1)
            if model.printing {
                Button(L("Stop")) { model.stop() }.buttonStyle(RMDangerButtonStyle())
                    .help(L("Cancels this document. The next one in the queue feeds in."))
            } else {
                Button(L("Print")) { model.printPages() }.buttonStyle(RMPrimaryButtonStyle())
                    .disabled(none).opacity(none ? 0.5 : 1).keyboardShortcut(.defaultAction)
                    .help(L("Strikes the pages here, from the page shown to the last."))
            }
        }
        .padding(.horizontal, RMSpacing.page)
        .padding(.vertical, RMSpacing.xl)
        .background(Color.rmSurface)
    }
}
