import SwiftUI
import AppKit

/// "Customize Appearance…": XP's three colour schemes, Vista's and 7's Basic or Aero style with
/// the glass colours and the mixer. Everything shows in the preview only until Apply.
final class WindowsAppearanceWindow {
    private static var window: NSWindow?

    static func show(_ era: WindowsAppearance.Era) {
        let w = window ?? NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window = w
        w.title = L("Customize Appearance")
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .aqua)   // the rm colours are light only, as in Settings
        // A fresh view each time: what was not applied is gone.
        let view = WindowsAppearanceView(draft: WindowsAppearance.chosen(era) ?? WindowsAppearance(era)) { w.close() }
        w.contentViewController = NSHostingController(rootView: view.preferredColorScheme(.light))
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
}

struct WindowsAppearanceView: View {
    @State var draft: WindowsAppearance
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: RMSpacing.md) {
                Preview(appearance: draft)
                    .frame(width: 520, height: 250)
                    .clipShape(RoundedRectangle(cornerRadius: RMRadius.card))
                    .overlay(RoundedRectangle(cornerRadius: RMRadius.card).strokeBorder(Color.rmBorder, lineWidth: 1))
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(String(format: L("Preview: %@"), summary))
                RMCard(bodyPadding: 0) { VStack(spacing: 0) { WindowsStyleOptions(draft: $draft) } }
            }
            .padding(RMSpacing.page)
            Rectangle().fill(Color.rmBorder).frame(height: 1)
            HStack(spacing: RMSpacing.sm) {
                Button("Restore Default") { draft = WindowsAppearance(draft.era) }.buttonStyle(RMGhostButtonStyle())
                Spacer()
                Button("Cancel", action: close).buttonStyle(RMDefaultButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Apply") {
                    WindowsAppearance.save(draft)
                    WindowsAppearance.refresh()
                    close()
                }
                .buttonStyle(RMPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, RMSpacing.page).padding(.vertical, 12)
        }
        .frame(width: 520 + 2 * RMSpacing.page)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.rmBg)
    }

    private var summary: String {
        draft.summary
    }

    struct Swatch: View {
        let color: WindowsAppearance.Glass
        let on: Bool
        var body: some View {
            let tint = Color(nsColor: .fromRGB(color.argb, CGFloat(color.argb >> 24) / 255))
            RoundedRectangle(cornerRadius: 4).fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 4).fill(tint))
                .overlay(LinearGradient(stops: [.init(color: .white.opacity(0.45), location: 0), .init(color: .white.opacity(0.12), location: 0.5),
                                                .init(color: .clear, location: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 4)))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.45), lineWidth: 1))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Color(nsColor: .fromRGB(0x3FA9E0)) : .clear, lineWidth: 2))
                .frame(width: 50, height: 36)
                .contentShape(Rectangle())
        }
    }

    private struct Preview: NSViewRepresentable {
        var appearance: WindowsAppearance
        func makeNSView(context: Context) -> WindowsAppearancePreview { WindowsAppearancePreview(appearance) }
        func updateNSView(_ v: WindowsAppearancePreview, context: Context) { v.look = appearance }
    }
}

/// The rows of a Windows look: XP's scheme, or style, glass colours and the mixer. In the window
/// above and on Settings' "Windows & appearance", each with its own draft.
struct WindowsStyleOptions: View {
    @Binding var draft: WindowsAppearance
    /// Between the colours; Settings' page is narrower than the window.
    var spacing: CGFloat = 8
    @State private var mixing = false
    @State private var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    private var palette: [WindowsAppearance.Glass] { WindowsAppearance.colors(draft.era) }

    var body: some View {
        rows
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
                reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            }
    }

    @ViewBuilder private var rows: some View {
        if draft.era == .xp {
            RMRow(label: "Color scheme", isLast: true) {
                Picker("", selection: $draft.luna) {
                    ForEach(WindowsAppearance.Luna.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        } else {
            RMRow(label: "Style", isLast: draft.basic) {
                Picker("", selection: $draft.basic) {
                    Text(draft.styleNames.basic).tag(true)
                    Text(draft.styleNames.aero).tag(false)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if !draft.basic {
                RMRow(label: String(format: L("Current color: %@"), draft.colorName), stacked: true) { swatches }
                RMRow(label: "Enable transparency",
                      hint: reduced ? "Reduce Transparency is on in macOS, so the glass is drawn solid. Your choice returns when it is off." : nil) {
                    Toggle("", isOn: $draft.transparency).toggleStyle(.switch).tint(.rmAccent)
                }
                RMRow(label: "Color intensity", isLast: !mixing) { slider($draft.intensity) }
                if mixing {
                    RMRow(label: "Hue") { slider(mix(\.hue)) }
                    RMRow(label: "Saturation") { slider(mix(\.saturation)) }
                    RMRow(label: "Brightness", isLast: true) { slider(mix(\.brightness)) }
                }
                Button(mixing ? L("Hide color mixer") : L("Show color mixer")) { mixing.toggle() }
                    .buttonStyle(RMGhostButtonStyle())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 8).padding(.leading, 4)
            }
        }
    }

    private func slider(_ v: Binding<Double>) -> some View {
        Slider(value: v, in: 0...1).frame(width: 260)
            .accessibilityValue("\(Int((v.wrappedValue * 100).rounded())) %")
    }

    private func mix(_ k: WritableKeyPath<WindowsAppearance.Mix, Double>) -> Binding<Double> {
        Binding(get: { draft.mix[keyPath: k] }, set: { var m = draft.mix; m[keyPath: k] = $0; draft.remix(m) })
    }

    /// Two rows of eight in 7, one in Vista, in the original order. The arrow keys walk them.
    private var swatches: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: spacing), count: 8), alignment: .leading, spacing: 8) {
            ForEach(palette, id: \.id) { c in
                Button { draft.pick(c) } label: { WindowsAppearanceView.Swatch(color: c, on: c.id == draft.colorID) }
                    .buttonStyle(.plain)
                    .focusable(false)   // the grid takes the focus as a whole
                    .help(c.name)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(c.id == draft.colorID ? .isSelected : [])
            }
        }
        .focusable()
        .onMoveCommand { d in
            guard let i = palette.firstIndex(where: { $0.id == draft.colorID }) else { draft.pick(palette[0]); return }
            let to = i + [.left: -1, .right: 1, .up: -8, .down: 8][d, default: 0]
            if palette.indices.contains(to) { draft.pick(palette[to]) }
        }
    }
}

extension WindowsAppearance {
    var styleNames: (basic: String, aero: String) { era == .vista ? ("Windows Vista Basic", "Windows Aero") : ("Windows 7 Basic", "Aero Glass") }
    /// The look in a few words.
    var summary: String { era == .xp ? L(luna.name) : basic ? styleNames.basic : styleNames.aero + ", " + colorName }
}

/// A small desktop in the chosen look, over a ground with one sharp light-dark edge: through
/// glass the edge shows softened, through Basic not at all. Drawn with the theme's own painters.
final class WindowsAppearancePreview: NSView {
    var look: WindowsAppearance { didSet { needsDisplay = true } }
    private let start: NSImage?
    /// What shows through the glass: the two-tone ground, unless a caller paints its own.
    var behindGlass: ((NSRect) -> Void)?
    /// The pinned programs beside the Start button; their icons push the window buttons along.
    var quickLaunch: [NSImage] = []
    private var luna: LunaPalette? { look.era == .xp ? LunaPalette.preview(look.luna) : nil }
    private var aero: AeroLook? { look.era == .xp ? nil : AeroLook(look) }
    /// The same parts for the small desktop of "Complete the look", in the current context.
    func drawWindow(_ r: NSRect, _ title: String) { window(r, title, active: true, luna, aero) }
    func drawMenu(_ r: NSRect) { menu(r, luna, aero) }
    func drawTaskbar(width: CGFloat) { taskbar(NSRect(x: 0, y: 0, width: width, height: 30), luna, aero) }

    init(_ a: WindowsAppearance) {
        look = a
        let file = a.era == .xp ? "startxpgreen" : a.era == .vista ? "startvista" : "startwin7"
        start = ThemeManager.shared.availableThemes.first { $0.stableID == a.era.rawValue }
            .flatMap { NSImage(contentsOf: $0.iconsDirectory.appendingPathComponent(file + ".png")) }
        super.init(frame: NSRect(x: 0, y: 0, width: 520, height: 250))
    }
    required init?(coder: NSCoder) { fatalError() }

    private var edgeX: CGFloat { bounds.width * 0.66 }
    /// The ground; `soft` is how far the edge is smeared, as the blur behind glass does.
    private func ground(_ r: NSRect, soft: CGFloat) {
        let e = max(soft, 0.5), w = bounds.width
        NSGraphicsContext.saveGraphicsState(); r.clip()
        NSGradient(colorsAndLocations: (.fromRGB(0xD4E6F4), 0), (.fromRGB(0xD4E6F4), (edgeX - e) / w),
                   (.fromRGB(0x23466B), (edgeX + e) / w), (.fromRGB(0x23466B), 1))?.draw(in: bounds, angle: 0)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func draw(_ dirtyRect: NSRect) {
        ground(bounds, soft: 0)
        let luna = luna, aero = aero
        window(NSRect(x: 250, y: 96, width: 220, height: 130), "Inactive Window", active: false, luna, aero)
        window(NSRect(x: 214, y: 58, width: 240, height: 132), "Active Window", active: true, luna, aero)
        menu(NSRect(x: 0, y: 30, width: 176, height: 172), luna, aero)
        taskbar(NSRect(x: 0, y: 0, width: bounds.width, height: 30), luna, aero)
    }

    private func glass(_ r: NSRect, radius: CGFloat = 0, _ aero: AeroLook, _ paint: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).addClip()
        if aero.glass { if let behindGlass { behindGlass(r) } else { ground(r, soft: 22) } }
        paint()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func window(_ r: NSRect, _ title: String, active: Bool, _ luna: LunaPalette?, _ aero: AeroLook?) {
        let h: CGFloat = 26, cap = NSRect(x: r.minX, y: r.maxY - h, width: r.width, height: h), f: CGFloat = luna == nil ? 6 : 3
        let outline = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        NSGraphicsContext.saveGraphicsState()
        if active {
            let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(0.4); s.shadowBlurRadius = 8; s.shadowOffset = NSSize(width: 0, height: -2); s.set()
            NSColor.gray.setFill(); outline.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let font: NSFont
        var attrs: [NSAttributedString.Key: Any]
        if let luna {
            font = NSFont(name: "Trebuchet MS Bold", size: 12) ?? .boldSystemFont(ofSize: 12)
            attrs = luna.titleAttributes(font, active: active)
            NSGraphicsContext.saveGraphicsState(); outline.addClip()
            NSColor.fromRGB(luna.frame).setFill(); r.fill()
            (active ? luna.caption : luna.captionInactive).draw(in: cap, flipped: false)
            NSGraphicsContext.restoreGraphicsState()
            let dir = look.luna == .blue ? "winxp" : "luna-" + look.luna.rawValue
            for (i, b) in ["close", "max", "min"].enumerated() {
                ChromeAssets.image(dir: dir, base: b, state: .normal)?
                    .draw(in: NSRect(x: r.maxX - 22 - CGFloat(i) * 20, y: cap.midY - 9, width: 18, height: 18), from: .zero, operation: .sourceOver, fraction: active ? 1 : 0.6)
            }
        } else if let aero {
            font = NSFont(name: "Segoe UI", size: 12) ?? .systemFont(ofSize: 12)
            attrs = aero.titleAttributes(font, active: active)
            glass(r, radius: 6, aero) {
                aero.frame(active: active).setFill()
                NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height - h).fill(using: .sourceOver)
                aero.drawCaption(in: cap, active: active, flipped: false)
            }
            aero.edge.setStroke(); outline.stroke()
            for (i, k) in [ChromeButtonKind.close, .maximize, .minimize].enumerated() {
                let b = NSRect(x: r.maxX - 31 - CGFloat(i) * 25, y: aero.basic ? cap.maxY - 20 : cap.maxY - 17, width: 24, height: 16)
                if aero.basic { AeroLook.drawBasicButton(k, in: b, state: .normal, active: active, flipped: false) } else {
                (k == .close && active ? NSColor.fromRGB(0xD54F36, 0.9) : NSColor(white: 1, alpha: 0.35)).setFill(); b.fill(using: .sourceOver)
                NSColor.black.withAlphaComponent(0.35).setStroke(); NSBezierPath(rect: b.insetBy(dx: 0.5, dy: 0.5)).stroke()
                }
                let c = NSPoint(x: b.midX, y: b.midY), p = NSBezierPath(), ink = NSColor(white: 0.15, alpha: 0.85)
                switch k {
                case .close:
                    p.move(to: NSPoint(x: c.x - 3, y: c.y - 3)); p.line(to: NSPoint(x: c.x + 3, y: c.y + 3))
                    p.move(to: NSPoint(x: c.x - 3, y: c.y + 3)); p.line(to: NSPoint(x: c.x + 3, y: c.y - 3))
                    p.lineWidth = 1.6; NSColor.white.setStroke(); p.stroke()
                case .maximize: ink.setStroke(); NSBezierPath(rect: NSRect(x: c.x - 3.5, y: c.y - 2.5, width: 7, height: 5)).stroke()
                default: ink.setFill(); NSRect(x: c.x - 4, y: c.y - 3, width: 8, height: 2).fill()
                }
            }
        } else { return }
        let at = NSPoint(x: r.minX + 9, y: cap.midY - (font.ascender - font.descender) / 2)
        aero?.drawHaze(behind: NSRect(origin: at, size: (title as NSString).size(withAttributes: attrs)))
        (title as NSString).draw(at: at, withAttributes: attrs)
        let body = NSRect(x: r.minX + f, y: r.minY + f, width: r.width - 2 * f, height: r.height - h - f)
        NSColor.white.setFill(); body.fill()
        guard let luna, active else { return }
        let pane = NSRect(x: body.minX, y: body.minY, width: 76, height: body.height)   // the Explorer's task pane
        luna.pane.draw(in: pane, flipped: false)
        let box = NSRect(x: pane.minX + 7, y: pane.maxY - 58, width: 62, height: 50)
        NSColor.fromRGB(luna.box).setFill(); box.fill()
        NSGradient(starting: .white, ending: .fromRGB(luna.boxHead))?.draw(in: NSRect(x: box.minX, y: box.maxY - 14, width: 62, height: 14), angle: 0)
        text("File Tasks", NSPoint(x: box.minX + 4, y: box.maxY - 13), 8, true, .fromRGB(luna.link))
        text("New folder", NSPoint(x: box.minX + 4, y: box.maxY - 28), 8, false, .fromRGB(luna.link))
        text("Share", NSPoint(x: box.minX + 4, y: box.maxY - 41), 8, false, .fromRGB(luna.link))
    }

    private func text(_ s: String, _ p: NSPoint, _ size: CGFloat, _ bold: Bool, _ c: NSColor, shadow: NSShadow? = nil) {
        var a: [NSAttributedString.Key: Any] = [.font: NSFont(name: bold ? "Tahoma-Bold" : "Tahoma", size: size) ?? .systemFont(ofSize: size), .foregroundColor: c]
        a[.shadow] = shadow
        (s as NSString).draw(at: p, withAttributes: a)
    }

    private func menu(_ r: NSRect, _ luna: LunaPalette?, _ aero: AeroLook?) {
        let left: NSRect, rightX: CGFloat, ink: NSColor
        if let luna {
            let out = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            NSGraphicsContext.saveGraphicsState(); out.addClip()
            NSColor.fromRGB(luna.places).setFill(); r.fill()
            let head = NSRect(x: r.minX, y: r.maxY - 34, width: r.width, height: 34), foot = NSRect(x: r.minX, y: r.minY, width: r.width, height: 22)
            luna.header.draw(in: head, flipped: false); luna.footer.draw(in: foot, flipped: false)
            let s = NSShadow(); s.shadowColor = .fromRGB(luna.headerShadow); s.shadowOffset = NSSize(width: 1, height: -1); s.shadowBlurRadius = 2
            text(NSFullUserName(), NSPoint(x: 10, y: head.midY - 8), 12, true, .white, shadow: s)
            text("Turn Off Computer", NSPoint(x: 72, y: foot.midY - 6), 9, false, .fromRGB(luna.footerText))
            left = NSRect(x: r.minX + 1, y: foot.maxY, width: 92, height: head.minY - foot.maxY)
            NSGraphicsContext.restoreGraphicsState()
            NSColor.fromRGB(luna.menuBorder).setStroke(); out.stroke()
            rightX = left.maxX + 7; ink = .fromRGB(luna.placesText)
        } else if let aero {
            glass(r, radius: 6, aero) { aero.drawMenu(in: r) }
            NSColor.black.withAlphaComponent(0.5).setStroke(); NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6).stroke()
            left = NSRect(x: r.minX + 6, y: r.minY + 26, width: 94, height: r.height - 32)
            let search = NSRect(x: left.minX, y: r.minY + 6, width: left.width, height: 16)
            NSColor.white.setFill(); search.fill()
            text("Search", NSPoint(x: search.minX + 4, y: search.minY + 2), 8, false, .gray)
            rightX = left.maxX + 8; ink = aero.menuInk
        } else { return }
        NSColor.white.setFill(); left.fill()
        for (i, s) in ["Internet", "E-mail", "Notepad", "Calculator"].enumerated() {
            let row = NSRect(x: left.minX, y: left.maxY - 20 - CGFloat(i) * 20, width: left.width, height: 18)
            if i == 1 { (luna.map { .fromRGB($0.selection) } ?? NSColor.fromRGB(0xCFE5FB)).setFill(); row.fill() }
            text(s, NSPoint(x: row.minX + 8, y: row.midY - 6), 9, i < 2, i == 1 ? luna.map { .fromRGB($0.selectionText) } ?? .black : .black)
        }
        for (i, s) in ["Documents", "Pictures", "Music", "Computer"].enumerated() {
            text(s, NSPoint(x: rightX, y: left.maxY - 17 - CGFloat(i) * 20), 9, i == 3 && luna != nil, ink)
        }
    }

    private func taskbar(_ r: NSRect, _ luna: LunaPalette?, _ aero: AeroLook?) {
        let names = quickLaunch.isEmpty ? ["Active Window", "Inactive Window"] : ["Active Window"], clock = "12:00"
        let past = CGFloat(quickLaunch.count) * 24
        defer {
            for (i, img) in quickLaunch.enumerated() { img.draw(in: NSRect(x: (luna == nil ? 48 : 106) + CGFloat(i) * 24, y: 5, width: 20, height: 20)) }
        }
        if let luna {
            luna.taskbar.draw(in: r, flipped: false)
            let tray = NSRect(x: r.maxX - 62, y: r.minY, width: 62, height: r.height)
            luna.tray.draw(in: tray, flipped: false)
            NSColor.fromRGB(luna.trayEdge).setFill(); NSRect(x: tray.minX, y: 0, width: 1, height: r.height).fill()
            text(clock, NSPoint(x: tray.midX - 13, y: 9), 10, false, .fromRGB(luna.trayText))
            startButton(NSRect(x: 0, y: 0, width: 99, height: 30))
            for (i, n) in names.enumerated() {
                let look = i == 0 ? luna.taskActive : luna.task, b = NSRect(x: 106 + past + CGFloat(i) * 112, y: 3, width: 108, height: 23)
                let p = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
                NSGradient(starting: .fromRGB(look.top), ending: .fromRGB(look.foot))?.draw(in: p, angle: -90)
                NSColor.fromRGB(look.border).setStroke(); p.stroke()
                text(n, NSPoint(x: b.minX + 8, y: b.midY - 7), 10, false, .fromRGB(look.text))
            }
        } else if let aero {
            glass(r, aero) { aero.drawTaskbar(in: r, alpha: 1) }
            startButton(NSRect(x: 2, y: -4, width: 38, height: 38))
            text(clock, NSPoint(x: r.maxX - 44, y: 9), 10, false, .white, shadow: AeroLook.trayShadow)
            for i in names.indices {
                let b = NSRect(x: 50 + past + CGFloat(i) * 118, y: 2, width: 114, height: 25)
                NSColor(white: 1, alpha: i == 0 ? 0.35 : 0.14).setFill(); NSBezierPath(roundedRect: b, xRadius: 3, yRadius: 3).fill()
                NSColor.black.withAlphaComponent(0.4).setStroke(); NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3).stroke()
                text(names[i], NSPoint(x: b.minX + 8, y: b.midY - 7), 10, false, .white, shadow: AeroLook.trayShadow)
            }
        }
    }

    /// The top third of the theme's three-state start button.
    private func startButton(_ r: NSRect) {
        guard let start else { return }
        let h = start.size.height / 3
        start.draw(in: r, from: NSRect(x: 0, y: start.size.height - h, width: start.size.width, height: h), operation: .sourceOver, fraction: 1)
    }
}
