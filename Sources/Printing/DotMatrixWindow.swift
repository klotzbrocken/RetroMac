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
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 760),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = L("Dot Matrix Printer")
            w.isReleasedWhenClosed = false
            w.collectionBehavior.insert(.fullScreenPrimary)   // RetroMac is a menu-bar app: full screen is not offered by itself
            w.contentViewController = NSHostingController(rootView: DotMatrixView(model: model))
            w.center()
            // Closing the window stops the printer, sound and all.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in model.stop() }
            window = w
        }
        if let pdf { model.load(pdf, print: true) }   // from the Print dialog: it prints at once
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
    /// How much of the page has come out of the printer, 0…1; 1 when not printing.
    @Published var printed: CGFloat = 1
    @Published var printing = false
    @Published var sound = UserDefaults.standard.object(forKey: "dotMatrixSound") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sound, forKey: "dotMatrixSound"); if !sound { player?.stop() } }
    }
    private var player: NSSound?
    private var timer: Timer?
    private var run = 0

    func load(_ url: URL, print: Bool = false) {
        guard let d = PDFDocument(url: url) else { NSSound.beep(); return }
        stop()
        doc = d; name = url.deletingPathExtension().lastPathComponent; pageIndex = 0
        refresh()
        if print { printPages() }
    }

    /// Prints from the page shown to the last, the paper coming out band by band with the
    /// printer's sound; the picture is the same with the sound off.
    func printPages() {
        guard let page = doc?.page(at: pageIndex) else { return }
        stop()
        run += 1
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
                    } else { self.printing = false; self.printed = 1 }
                }
            }
        }
    }

    func stop() {
        run += 1
        timer?.invalidate(); timer = nil
        player?.stop(); player = nil
        printing = false; printed = 1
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

    /// The struck pages to a real printer: the printout as a PDF, through the Mac's Print dialog.
    func printOnPaper() {
        guard let doc else { return }
        let options = DotMatrix.Options(perforation: perforation)
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let data = DotMatrix.printout(of: doc, options: options)
            DispatchQueue.main.async {
                self.busy = false
                guard let data, let out = PDFDocument(data: data) else { NSSound.beep(); return }
                let info = NSPrintInfo.shared.copy() as! NSPrintInfo
                info.jobDisposition = .spool
                out.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true)?
                    .runModal(for: NSApp.keyWindow ?? NSWindow(), delegate: nil, didRun: nil, contextInfo: nil)
            }
        }
    }

    /// One line for the printer's display.
    var status: String {
        guard let doc else { return L("NO PAPER") }
        let page = String(format: L("PAGE %d/%d"), pageIndex + 1, doc.pageCount)
        if busy { return L("BUSY") + "  " + page }
        if printing { return L("PRINTING") + "  " + page + String(format: "  %3d%%", Int(printed * 100)) }
        return L("READY") + "  " + page
    }

    func setInPrintDialog(_ on: Bool) {
        do { try DotMatrix.setInPrintDialog(on) } catch { NSAlert(error: error).runModal() }
        inPrintDialog = DotMatrix.isInPrintDialog
    }
}

/// The window as the printer itself: a beige case with its display, lamps and panel keys on top,
/// the paper coming out of the slot below it, the switches and the saving at the foot.
struct DotMatrixView: View {
    @ObservedObject var model: DotMatrixModel

    static let caseColor = Color(red: 0.85, green: 0.82, blue: 0.74)
    static let caseDark = Color(red: 0.66, green: 0.63, blue: 0.55)
    static func vga(_ size: CGFloat = 16) -> Font { CrashFont.registerIfNeeded(); return .custom(CrashFont.postScriptName, size: size) }

    var body: some View {
        VStack(spacing: 0) {
            top
            // The paper slot.
            LinearGradient(colors: [.black, Color(white: 0.25)], startPoint: .top, endPoint: .bottom).frame(height: 8)
            paper
            bottom
        }
        .frame(minWidth: 620, minHeight: 560)
        .background(Self.caseColor)
    }

    private var top: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("DOT MATRIX").font(Self.vga()).foregroundColor(Color(white: 0.2))
                HStack(spacing: 10) {
                    Lamp(label: "POWER", on: true, color: .green)
                    Lamp(label: "ON LINE", on: model.printing, color: .green)
                    Lamp(label: "PAPER", on: model.doc == nil, color: .orange)
                }
            }
            // The display.
            Text(model.status)
                .font(Self.vga()).foregroundColor(Color(red: 0.55, green: 1, blue: 0.45))
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.06, green: 0.12, blue: 0.06)))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.6), lineWidth: 2))
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button(L("Choose PDF…").uppercased()) { model.choose() }
                    if model.printing { Button(L("Stop").uppercased()) { model.stop() } }
                    else { Button(L("Print").uppercased()) { model.printPages() }.disabled(model.doc == nil) }
                }
                if let doc = model.doc {
                    HStack(spacing: 6) {
                        Button("\u{25C0}") { if model.pageIndex > 0 { model.stop(); model.pageIndex -= 1; model.refresh() } }
                            .disabled(model.pageIndex == 0).help(String(format: L("Page %d of %d"), model.pageIndex + 1, doc.pageCount))
                        Button("\u{25B6}") { if model.pageIndex + 1 < doc.pageCount { model.stop(); model.pageIndex += 1; model.refresh() } }
                            .disabled(model.pageIndex + 1 >= doc.pageCount).help(String(format: L("Page %d of %d"), model.pageIndex + 1, doc.pageCount))
                    }
                }
            }
        }
        .buttonStyle(PanelKey())
        .padding(14)
        .background(LinearGradient(colors: [Self.caseColor, Self.caseDark], startPoint: .top, endPoint: .bottom))
    }

    private var paper: some View {
        GeometryReader { g in
            ZStack {
                Color(white: 0.18)
                if let img = model.preview {
                    ScrollView(.vertical) {
                        // As wide as the window lets it: in full screen the page fills the screen.
                        let w = max(200, g.size.width - 48)
                        Image(decorative: img, scale: 1).resizable().interpolation(.medium)
                            .aspectRatio(CGFloat(img.width) / CGFloat(img.height), contentMode: .fit)
                            .frame(width: w)
                            // The paper comes out band by band while it prints.
                            .mask(alignment: .top) { GeometryReader { p in Rectangle().frame(height: p.size.height * model.printed) } }
                            .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                            .padding(.horizontal, 24).padding(.vertical, 16)
                    }
                } else {
                    Text(L("Drop a PDF here, or print from any app with PDF ▸ Print as Dot Matrix (RetroMac)."))
                        .font(Self.vga()).foregroundColor(Color(white: 0.75))
                        .multilineTextAlignment(.center).padding(30)
                }
                if model.busy { ProgressView().controlSize(.large) }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.pathExtension.lowercased() == "pdf" { DispatchQueue.main.async { model.load(url) } }
            }
            return true
        }
    }

    private var bottom: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Switch(label: L("Tractor paper"), on: $model.perforation).help(L("Continuous paper with tractor holes"))
                Switch(label: L("Sound"), on: $model.sound).help(L("Printer sound"))
                Switch(label: L("In Print dialog"), on: Binding(get: { model.inPrintDialog }, set: { model.setInPrintDialog($0) }))
                    .help(L("Offer in the Print dialog's PDF menu"))
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button(L("Save as PDF…").uppercased()) { model.savePDF() }.disabled(model.doc == nil)
                Button(L("Save Page as PNG…").uppercased()) { model.savePNG() }.disabled(model.preview == nil)
                Spacer(minLength: 0)
                Button(L("Print on Paper…").uppercased()) { model.printOnPaper() }.disabled(model.doc == nil)
            }
            Text(L("A nine-pin simulation after the Epson LX-350: 144 dots per inch, struck through a ribbon."))
                .font(.caption).foregroundColor(Color(white: 0.3))
        }
        .buttonStyle(PanelKey())
        .padding(14)
        .background(LinearGradient(colors: [Self.caseDark, Self.caseColor], startPoint: .top, endPoint: .bottom))
    }
}

/// A rubbery key of the printer's panel.
private struct PanelKey: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DotMatrixView.vga()).foregroundColor(enabled ? Color(white: 0.12) : Color(white: 0.5))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 4).fill(configuration.isPressed ? DotMatrixView.caseDark : Color(red: 0.92, green: 0.9, blue: 0.84)))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.45), lineWidth: 1))
            .shadow(color: .black.opacity(configuration.isPressed ? 0 : 0.35), radius: 0, x: 1, y: 2)
            .offset(y: configuration.isPressed ? 1 : 0)
    }
}

/// A lamp with its name under it.
private struct Lamp: View {
    let label: String, on: Bool, color: Color
    var body: some View {
        VStack(spacing: 3) {
            Circle().fill(on ? color : Color(white: 0.35)).frame(width: 9, height: 9)
                .shadow(color: on ? color.opacity(0.8) : .clear, radius: 3)
                .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
            Text(label).font(DotMatrixView.vga(10)).foregroundColor(Color(white: 0.25)).fixedSize()
        }
    }
}

/// A panel key that stays down: its lamp says whether it is on.
private struct Switch: View {
    let label: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            HStack(spacing: 6) {
                Circle().fill(on ? Color.green : Color(white: 0.4)).frame(width: 8, height: 8)
                    .shadow(color: on ? .green.opacity(0.8) : .clear, radius: 3)
                Text(label.uppercased())
            }
        }
        .buttonStyle(PanelKey())
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(on ? L("On") : L("Off"))
    }
}
