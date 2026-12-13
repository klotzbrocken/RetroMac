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
    private static let closer = Closer()

    /// Asks before the window's close cancels jobs printing or waiting.
    private final class Closer: NSObject, NSWindowDelegate {
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            let n = (model.printing ? 1 : 0) + model.waiting.count
            guard n > 0 else { return true }
            let a = NSAlert(); a.alertStyle = .warning
            a.messageText = L(n == 1 ? "Cancel the job in the printer?" : "Cancel the jobs in the printer?")
            a.informativeText = L("Closing the window cancels what prints and what waits.")
            a.addButton(withTitle: L("Keep Printing"))
            a.addButton(withTitle: L("Close and Cancel"))
            return a.runModal() == .alertSecondButtonReturn
        }
    }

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
            // Lastenheft 61: 1120 × 790 with the title bar where the screen has room for it.
            let room = NSScreen.main?.visibleFrame.size ?? .zero
            let size = room.width >= 1120 && room.height >= 790 ? NSSize(width: 1120, height: 762) : NSSize(width: 760, height: 760)
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = L("Dot Matrix Printer")
            w.isReleasedWhenClosed = false
            w.collectionBehavior.insert(.fullScreenPrimary)   // RetroMac is a menu-bar app: full screen is not offered by itself
            w.appearance = NSAppearance(named: .aqua)   // the rm colours are light only, as in Settings
            w.contentViewController = NSHostingController(rootView: DotMatrixView(model: model).preferredColorScheme(.light))
            w.setContentSize(size)   // the hosting controller starts at the view's minimum
            w.center()
            // Closing the window switches the printer off: what prints and what waits is cancelled,
            // after asking while there is any.
            w.delegate = closer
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
    /// The page Print started at, so the queue's percentage starts at 0 from any page.
    private(set) var startPage = 0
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
    /// How much of the sheet in the printer is struck, 0…1.
    @Published private(set) var printed: CGFloat = 0
    /// A job is on the paper, running or held by ON LINE.
    @Published private(set) var printing = false
    @Published var sound = UserDefaults.standard.object(forKey: "dotMatrixSound") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sound, forKey: "dotMatrixSound"); if !sound { player?.stop(); player = nil } }
    }

    // MARK: The printer's state (Lastenheft 61)

    /// ON LINE: off, nothing new starts and a job part way stops at the end of its band.
    @Published private(set) var online = true
    /// A sheet or the continuous web in the printer: a virtual supply, out only after LOAD/EJECT
    /// or a single sheet fed past its end.
    @Published private(set) var paperIn = true
    /// The job on the paper held by ON LINE; ON LINE again goes on from the same band.
    @Published private(set) var paused = false
    /// The struck sheet in the printer, its size in inches; nil while it is blank.
    @Published private(set) var sheet: CGImage?
    @Published private(set) var sheetInches = CGSize(width: 8.5, height: 11)
    /// Paper moved by hand while off line, in inches.
    @Published private(set) var fed: CGFloat = 0
    /// The head across the page, 0 its left edge and 1 its right; nil parked at the left.
    @Published private(set) var head: CGFloat?
    /// The active time of the page on the paper, pauses left out: the head, the paper and the
    /// sound all follow it.
    @Published private(set) var elapsed: Double = 0
    /// What a key just could not do, or the sample its type makes.
    @Published var notice: String?
    @Published var probing = false
    /// The panel key under the pointer or with the keyboard focus: its name and state read out
    /// beside the printer (Lastenheft 61, revision 2).
    @Published var pointed: String?
    func point(_ key: String?) {
        if let key, key != pointed { notice = nil }   // what the last key could not do is no longer about this one
        pointed = key
    }
    @Published var selecType = SelecType.saved { didSet { SelecType.saved = selecType } }

    private var player: NSSound?
    private var timer: Timer?
    private var run = 0
    private var previewRun = 0
    private var timeline: DotMatrixSound.Timeline?
    private var rows: CGFloat = 1
    /// ON LINE was pressed: the band end the page stops at.
    private var holdAt: Double?
    /// The document the test page stood in for, back once it is out.
    private var beforeTest: (doc: PDFDocument?, name: String, page: Int, job: Int?, at: Date)?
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

    /// Printed now, or after the one printing; off line or without paper it waits for ON LINE.
    func enqueue(_ url: URL) {
        guard let d = Self.read(url) else { return }
        enqueue(d, name: url.deletingPathExtension().lastPathComponent, job: nil)
    }
    func enqueue(_ d: PDFDocument, name: String, job: Int?) {
        if printing || !online || !paperIn { waiting.append((d, name, job)) } else { load(d, name: name, print: true, job: job) }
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

    /// The job on the paper is out (9) or stopped (7); with `advance` the next one feeds in, on line.
    private func end(_ state: Int32, advance: Bool) {
        if let j = job { DotMatrixPrinter.shared.setState(j, state) }
        job = nil
        if let b = beforeTest {   // the test page is out: the document it stood in for is back
            beforeTest = nil
            doc = b.doc; name = b.name; pageIndex = b.page; job = b.job; shownAt = b.at
            refresh()
        }
        if advance { feedNext() }
    }

    private func feedNext() {
        guard online, paperIn, !printing, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        load(next.doc, name: next.name, print: true, job: next.job)
    }

    /// Print: paper in from the supply, on line, and the pages from the one shown struck.
    func start() {
        notice = nil; probing = false
        paperIn = true; online = true
        printPages()
    }

    /// Prints from the page shown to the last, the paper coming out band by band with the
    /// printer's sound; the picture is the same with the sound off.
    func printPages() {
        guard let page = doc?.page(at: pageIndex) else { return }
        if !printing { startPage = pageIndex }   // not when the next sheet feeds in
        halt()
        let this = run, withSound = sound, options = DotMatrix.Options(perforation: perforation)
        printing = true; printed = 0; fed = 0; sheet = nil; head = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let d = DotMatrix.dots(for: page)
            let tl = DotMatrixSound.timeline(w: d.w, h: d.h, bits: d.bits)
            let wav = withSound ? DotMatrixSound.wav(w: d.w, h: d.h, bits: d.bits) : nil
            let img = DotMatrix.strike(w: d.w, h: d.h, bits: d.bits, options: options)   // the dots already struck, no second rasterising
            DispatchQueue.main.async {
                guard this == self.run else { return }   // stopped or replaced meanwhile: nothing restarts
                self.timeline = tl; self.rows = CGFloat(max(1, d.h)); self.sheet = img
                self.sheetInches = CGSize(width: CGFloat(d.w) / DotMatrix.dpi, height: CGFloat(d.h) / DotMatrix.dpi)
                if let wav { self.player = NSSound(data: wav) }
                self.elapsed = 0
                // ON LINE pressed while the page was struck: it waits at its first band.
                if self.online { self.player?.play(); self.runTimer() } else { self.paused = true; self.head = nil }
            }
        }
    }

    /// The page goes on from `elapsed`, 30 frames a second; the sound is the clock's partner.
    private func runTimer() {
        guard let tl = timeline else { return }
        let start = Date().addingTimeInterval(-elapsed)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let el = Date().timeIntervalSince(start)
            if el >= tl.duration {
                t.invalidate(); self.timer = nil; self.holdAt = nil
                self.show(tl.duration)
                if let doc = self.doc, self.pageIndex + 1 < doc.pageCount {
                    self.pageIndex += 1; self.refresh(); self.printPages()   // the next sheet feeds in
                } else { self.printing = false; self.head = nil; self.end(9, advance: true) }
            } else if let hold = self.holdAt, el >= hold {
                self.hold(at: hold)
            } else { self.show(el) }
        }
    }

    private func show(_ t: Double) {
        guard let tl = timeline else { return }
        elapsed = t
        let done = tl.bandEnds.firstIndex { $0 > t } ?? tl.bandEnds.count
        printed = min(1, CGFloat(done * DotMatrix.band) / rows)
        head = CGFloat(tl.head(at: t))
    }

    /// Held at a band's end: head, paper and sound stop together.
    private func hold(at t: Double) {
        timer?.invalidate(); timer = nil
        player?.pause()
        holdAt = nil
        show(t)
        paused = true
    }

    private func resume() {
        online = true; paused = false; holdAt = nil; notice = nil
        if let p = player {
            if elapsed > 0 { p.currentTime = elapsed; p.resume() } else { p.play() }
        }
        if timeline != nil { head = CGFloat(timeline!.head(at: elapsed)); runTimer() }
    }

    /// Stop: the job on the paper is cancelled; on line the next one waiting feeds in.
    func stop(advance: Bool = true) {
        let wasPrinting = printing || job != nil
        halt()
        if wasPrinting { end(7, advance: advance) }
    }

    /// The head and the sound stop; the paper stays as it is.
    private func halt() {
        run += 1
        timer?.invalidate(); timer = nil
        player?.stop(); player = nil
        timeline = nil; holdAt = nil
        printing = false; paused = false; head = nil
    }

    // MARK: - The panel

    /// What a key held off while a sheet is part way through.
    static let busyNotice = "Resume or stop this job first."

    /// ON LINE: pauses the job at the end of its band and resumes it; with none, takes the
    /// printer off line and back, and back on line the waiting jobs feed in, in order.
    func onLine() {
        notice = nil; probing = false
        if printing {
            if paused { resume(); return }
            online.toggle()
            // Pressed again before the band was done, it simply goes on.
            holdAt = online ? nil : timeline.map { tl in tl.bandEnds.first { $0 >= elapsed } ?? tl.duration }
            return
        }
        if online { online = false; return }
        guard paperIn else { notice = "LOAD/EJECT feeds a sheet. Then press ON LINE."; return }
        online = true
        feedNext()
    }

    /// The paper keys work off line and between jobs: a job part way is protected.
    private func mayFeed() -> Bool {
        if printing { notice = Self.busyNotice; return false }
        if online { notice = "Press ON LINE first: the paper keys work off line."; return false }
        guard paperIn else { notice = "No paper: LOAD/EJECT feeds a sheet."; return false }
        notice = nil; probing = false
        return true
    }

    /// LINE FEED: one line, a sixth of an inch; a single sheet fed past its end is out.
    func lineFeed() {
        guard mayFeed() else { return }
        fed += 1.0 / 6
        pulse()
        if !perforation && printed * sheetInches.height + fed >= sheetInches.height { eject() }
    }

    /// FORM FEED: a single sheet out, the continuous web on to the next sheet's edge.
    func formFeed() {
        guard mayFeed() else { return }
        pulse()
        if perforation {
            let out = printed * sheetInches.height + fed
            fed += sheetInches.height - out.truncatingRemainder(dividingBy: sheetInches.height)
        } else { eject() }
    }

    /// LOAD/EJECT: paper in or out; the web is pulled back to its park position.
    func loadEject() {
        if printing { notice = Self.busyNotice; return }
        if online { notice = "Press ON LINE first: the paper keys work off line."; return }
        notice = nil; probing = false
        if paperIn { eject() } else { paperIn = true; sheet = nil; printed = 0; fed = 0 }
    }

    private func eject() { paperIn = false; sheet = nil; printed = 0; fed = 0 }

    /// The knob: the paper moved by hand, either way, no further back than its struck top.
    func turn(_ inches: CGFloat) {
        guard mayFeed() else { return }
        fed = max(-printed * sheetInches.height, fed + inches)
        if !perforation && printed * sheetInches.height + fed >= sheetInches.height { eject() }
    }

    /// The paper select lever, coupled to Continuous paper: only between jobs.
    func setPerforation(_ on: Bool) {
        guard !printing else { notice = Self.busyNotice; return }
        perforation = on
    }

    /// FONT, PITCH, CONDENSED: the next setting, its sample shown at once.
    func selec(_ change: (inout SelecType) -> Void) {
        guard !printing else { notice = Self.busyNotice; return }
        var s = selecType; change(&s); selecType = s
        notice = nil; probing = true
    }

    /// The test page as the keys set it, through the same dots and sound; the document shown
    /// comes back once it is out.
    func printTestPage() {
        guard !printing else { return }
        beforeTest = (doc, name, pageIndex, job, shownAt)
        doc = selecType.page(); name = L("Test page"); pageIndex = 0; job = nil
        refresh()
        start()
    }

    /// The line feed's thunk for paper moved by a key, with the printer's sound on.
    private static let feedSound = NSSound(data: DotMatrixSound.feedPulse)
    private func pulse() {
        guard sound, let s = Self.feedSound else { return }
        s.stop(); s.play()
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

/// The printer's window (Lastenheft 61): on the left the LQ-850 at work under its heading, the
/// page's progress under it; on the right what prints and waits, the documents shown before, the
/// four switches and a hint for the moment; along the bottom the PDF in and the ways out, Print
/// the green one. Under 980 points the right column opens from Queue & Settings.
private struct DotMatrixView: View {
    @ObservedObject var model: DotMatrixModel
    @State private var previewing = false
    @State private var sideOpen = false

    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; return f }()

    var body: some View {
        GeometryReader { g in
            let narrow = g.size.width < 980
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    stage(narrow: narrow)
                    if !narrow {
                        Rectangle().fill(Color.rmBorder).frame(width: 1)
                        side.frame(width: 300)
                    }
                }
                Rectangle().fill(Color.rmBorder).frame(height: 1)
                actions
            }
        }
        .background(Color.rmBg)
        .frame(minWidth: 760, minHeight: 700)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.pathExtension.lowercased() == "pdf" { DispatchQueue.main.async { if model.printing { model.enqueue(url) } else { model.load(url) } } }
            }
            return true
        }
        .sheet(isPresented: $previewing) { PagePreview(model: model) }
    }

    private func pages(_ n: Int) -> String { n == 1 ? L("1 page") : String(format: L("%d pages"), n) }
    private var jobs: Int { (model.printing ? 1 : 0) + model.waiting.count }

    /// The printer's state in words, beside the lamps that show it.
    private var status: String {
        let page = model.doc.map { String(format: L("Page %d of %d"), model.pageIndex + 1, $0.pageCount) }
        let parts: [String?]
        if model.paused { parts = [L("Paused"), page] }
        else if model.printing { parts = [L("Printing"), page] }
        else if !model.paperIn { parts = [L("Paper out"), L("Off line")] }
        else if !model.online { parts = [L("Off line"), model.doc.map { pages($0.pageCount) }] }
        else { parts = [L("Ready"), model.doc.map { pages($0.pageCount) }] }
        return parts.compactMap { $0 }.joined(separator: "  \u{00B7}  ")
    }

    // MARK: Stage

    private func stage(narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.doc == nil ? DotMatrixPrinter.name : model.name)
                        .font(.system(size: 17, weight: .semibold)).foregroundColor(.rmTextPrimary)
                        .lineLimit(1).truncationMode(.middle)
                    // Narrow, the column with the key readout is folded away: the key speaks here.
                    Text(narrow ? model.readout()?.title ?? status : status).font(.rmSecondary).foregroundColor(.rmTextSecondary)
                }
                Spacer(minLength: 12)
                if narrow {
                    Button(jobs > 0 ? "\(L("Queue & Settings")) (\(jobs))" : L("Queue & Settings")) { sideOpen.toggle() }
                        .buttonStyle(RMDefaultButtonStyle())
                        .popover(isPresented: $sideOpen, arrowEdge: .bottom) { side.frame(width: 300, height: 560) }
                }
                Button(L("Test page")) { model.printTestPage() }.buttonStyle(RMDefaultButtonStyle())
                    .disabled(model.printing).opacity(model.printing ? 0.5 : 1)
                    .help(L(model.printing ? DotMatrixModel.busyNotice : "Prints a sample in the type FONT, PITCH and CONDENSED set."))
                Button(L("Preview")) { previewing = true }.buttonStyle(RMDefaultButtonStyle())
                    .disabled(model.doc == nil).opacity(model.doc == nil ? 0.5 : 1)
                    .help(L("The whole page, to scroll and zoom, and the page Print starts at."))
            }
            LQ850(model: model)
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { p in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.rmBorder)
                        Capsule().fill(Color.rmAccent).frame(width: p.size.width * (model.printing ? model.printed : 0))
                    }
                }
                .frame(height: 4).accessibilityHidden(true)
                Text(L("Cabinet inspired by the Epson LQ-850 \u{00B7} RetroMac 9-pin output"))
                    .font(.system(size: 11)).foregroundColor(.rmTextTertiary)
            }
        }
        .padding(.horizontal, 26).padding(.top, 20).padding(.bottom, 12)
        .background(Color.rmSurface2)
    }

    // MARK: Right column

    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("Queue", trailing: jobs == 0 ? L("Empty") : (jobs == 1 ? L("1 job") : String(format: L("%d jobs"), jobs))) { queue }
                    if !model.earlier.isEmpty { section("Earlier") { earlier } }
                    section("Paper and sound") {
                        toggle("Continuous paper", "With tractor holes at the sides. Coupled to the paper lever.",
                               Binding(get: { model.perforation }, set: { model.setPerforation($0) }))
                            .disabled(model.printing)
                        toggle("Printer sound", "The head, the feed, every band.", $model.sound)
                    }
                    section("On this Mac") {
                        toggle("In every Print dialog", String(format: L("As the printer \u{201C}%@\u{201D}."), DotMatrixPrinter.name), $model.asPrinter)
                        toggle("In the PDF menu", "As \u{201C}Print as Dot Matrix (RetroMac)\u{201D}, at the bottom of a Print dialog.",
                               Binding(get: { model.inPrintDialog }, set: { model.setInPrintDialog($0) }))
                    }
                }
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 12)
            }
            hint.padding(.horizontal, 24).padding(.bottom, 18).padding(.top, 8)
        }
        .background(Color.rmBg)
    }

    private func section<C: View>(_ title: String, trailing: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(L(title)).font(.system(size: 15, weight: .semibold)).foregroundColor(.rmTextPrimary)
                Spacer()
                if let trailing { Text(trailing).font(.rmSecondary).foregroundColor(.rmTextSecondary) }
            }
            content()
        }
    }

    private func toggle(_ label: String, _ help: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { Text(L(label)).font(.rmBody).foregroundColor(.rmTextPrimary).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).tint(.rmAccent).help(L(help))
    }

    private func docRow(_ name: String, _ detail: String, green: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.plaintext").font(.system(size: 20, weight: .light)).foregroundColor(.rmTextSecondary)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.rmSecondary).foregroundColor(green ? .rmAccentText : .rmTextSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private var rule: some View { Rectangle().fill(Color.rmDivider).frame(height: 1) }

    /// What prints, how far it is, and what waits behind it, each to be taken out again.
    @ViewBuilder private var queue: some View {
        if model.printing {
            docRow(model.name, model.paused ? L("Paused")
                   : "\(L("Printing"))  \u{00B7}  " + String(format: L("%d%% of page %d"), Int(model.printed * 100), model.pageIndex + 1), green: true)
        } else if model.waiting.isEmpty {
            Text(L("Choose a PDF or drop one here.")).font(.rmSecondary).foregroundColor(.rmTextSecondary)
        }
        ForEach(Array(model.waiting.enumerated()), id: \.offset) { i, w in
            HStack(spacing: 4) {
                docRow(w.name, "\(L("Waiting"))  \u{00B7}  \(pages(w.doc.pageCount))")
                Button { model.removeWaiting(at: i) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundColor(.rmTextSecondary)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: L("Remove \u{201C}%@\u{201D} from the queue"), w.name))
            }
        }
        rule
    }

    /// The documents shown before, newest first; a click shows one again.
    @ViewBuilder private var earlier: some View {
        ForEach(Array(zip(model.earlier, model.earlierLabels).enumerated()), id: \.offset) { _, row in
            Button { model.load(row.0.doc, name: row.0.name, at: row.0.at) } label: {
                docRow(row.0.name, "\(pages(row.0.doc.pageCount))  \u{00B7}  \(Self.clock.string(from: row.0.at))").contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(row.1)
            .disabled(model.printing).opacity(model.printing ? 0.5 : 1)   // the printer finishes first
        }
        rule
    }

    /// The hint for the moment: what a key could not do, the sample the type keys make, or
    /// what the keys do now.
    @ViewBuilder private var hint: some View {
        let lines: (String, String?) = {
            if let n = model.notice { return (L(n), nil) }
            if let r = model.readout() { return (r.title, r.help) }
            if model.probing { return (model.selecType.caption, L("Test page prints it.")) }
            if model.paused { return (L("Press ON LINE to resume."), L("The queue stays in order.")) }
            if model.printing { return (L("ON LINE pauses this job."), L("Stop cancels it.")) }
            if !model.paperIn { return (L("LOAD/EJECT feeds a sheet."), L("Then press ON LINE.")) }
            if !model.online {
                return (L("Off line: FORM FEED, LINE FEED and the knob move the paper."),
                        L(model.waiting.isEmpty ? "ON LINE takes the printer back on line." : "ON LINE prints the waiting jobs."))
            }
            if model.doc == nil {
                return (L("Drop a PDF on this window."), model.asPrinter
                        ? String(format: L("Or choose the printer \u{201C}%@\u{201D} in any Print dialog."), DotMatrixPrinter.name) : nil)
            }
            return (L("Print strikes the pages from the page shown."), L("Closing the window cancels what prints and what waits."))
        }()
        VStack(alignment: .leading, spacing: 4) {
            Text(lines.0).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmTextPrimary)
            if model.probing && model.notice == nil {
                Image(nsImage: model.selecType.probe()).accessibilityLabel(SelecType.sample)
            }
            if let l = lines.1 { Text(l).font(.rmSecondary).foregroundColor(.rmTextSecondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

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
                    .help(L("Cancels this document. On line, the next one in the queue feeds in."))
            } else {
                Button(L("Print")) { model.start() }.buttonStyle(RMPrimaryButtonStyle())
                    .disabled(none).opacity(none ? 0.5 : 1).keyboardShortcut(.defaultAction)
                    .help(L("Strikes the pages here, from the page shown to the last."))
            }
        }
        .padding(.horizontal, RMSpacing.page)
        .padding(.vertical, RMSpacing.xl)
        .background(Color.rmSurface)
    }
}

/// Preview: the whole struck page to scroll and zoom, and the page Print starts at; closing it
/// prints nothing.
private struct PagePreview: View {
    @ObservedObject var model: DotMatrixModel
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(model.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.rmTextPrimary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                if let doc = model.doc {
                    let first = model.pageIndex == 0, last = model.pageIndex + 1 >= doc.pageCount
                    Group {   // the sheets come out in order: no leafing while it prints
                        Button { model.pageIndex -= 1; model.refresh() } label: { Image(systemName: "chevron.left") }
                            .disabled(first).accessibilityLabel(L("Previous page"))
                        Text(String(format: L("Page %d of %d"), model.pageIndex + 1, doc.pageCount))
                            .font(.system(size: 12.5)).monospacedDigit().foregroundColor(.rmTextPrimary).fixedSize()
                        Button { model.pageIndex += 1; model.refresh() } label: { Image(systemName: "chevron.right") }
                            .disabled(last).accessibilityLabel(L("Next page"))
                    }
                    .buttonStyle(RMDefaultButtonStyle())
                    .disabled(model.printing)
                }
                Button { zoom = max(0.5, zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(RMDefaultButtonStyle()).accessibilityLabel(L("Zoom out")).keyboardShortcut("-")
                Button { zoom = min(4, zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(RMDefaultButtonStyle()).accessibilityLabel(L("Zoom in")).keyboardShortcut("+")
                Button(L("Done")) { dismiss() }.buttonStyle(RMPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            .padding(RMSpacing.xl)
            Rectangle().fill(Color.rmBorder).frame(height: 1)
            GeometryReader { g in
                ScrollView([.horizontal, .vertical]) {
                    if let img = model.preview {
                        Image(decorative: img, scale: 1).resizable().interpolation(.medium)
                            .aspectRatio(CGFloat(img.width) / CGFloat(img.height), contentMode: .fit)
                            .frame(width: max(200, (g.size.width - 48) * zoom))
                            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                            .padding(24)
                    }
                }
                .overlay { if model.busy { ProgressView() } }
                .gesture(MagnificationGesture().onEnded { zoom = min(4, max(0.5, zoom * $0)) })
            }
            .background(Color.rmSurface2)
        }
        .frame(minWidth: 640, idealWidth: 760, minHeight: 600, idealHeight: 820)
        .onAppear { if model.preview == nil || model.previewPage != model.pageIndex { model.refresh() } }
    }
}
