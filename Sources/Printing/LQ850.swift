import SwiftUI

/// The printer of Lastenheft 61, after the Epson LQ-850: drawn in its own 742 × 545 points from
/// the document's template (61-Retro-Printer/print-v2.svg, the module at 38, 126) and scaled to
/// the stage. Revision 2 gives it the photograph's proportions: the panel at 0.56, the mechanism
/// 1.17 and the back cover 1.16 wider, the knob at 0.75, the lever above the panel. The case is
/// still; the paper, the head, the lamps, the keys, the knob and the lever follow the model.
struct LQ850: View {
    @ObservedObject var model: DotMatrixModel
    @State private var enlarged = false
    static let size = CGSize(width: 742, height: 545)
    /// The panel in the printer's points: at 586, 294, at 0.56 of its own 184 × 340.
    static let panelAt = CGPoint(x: 586, y: 294), panelScale: CGFloat = 0.56

    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width / Self.size.width, g.size.height / Self.size.height, 1.35)
            // Too small to hit a key (under 95 points of panel): a click opens it large instead.
            let small = 188 * Self.panelScale * k < 95
            ZStack(alignment: .topLeading) {
                CaseRear()
                Knob(model: model)
                CaseBody()
                Paper(model: model)
                GlassAndRail()
                Carriage(at: model.head)
                CaseFront()
                Lever(model: model)
                Panel(model: model, enlarge: { enlarged = true }, whole: small)
                    .scaleEffect(Self.panelScale, anchor: .topLeading)
                    .frame(width: 184 * Self.panelScale, height: 340 * Self.panelScale, alignment: .topLeading)
                    .offset(x: Self.panelAt.x, y: Self.panelAt.y)
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: Self.size.width * k, height: Self.size.height * k, alignment: .topLeading)
            // The large panel opens from where the small one is: placed by padding, not offset,
            // as a popover takes its place from the layout.
            .overlay(alignment: .topLeading) {
                Color.clear.frame(width: 184 * Self.panelScale * k, height: 340 * Self.panelScale * k)
                    .popover(isPresented: $enlarged, arrowEdge: .leading) {
                        ScrollView { Panel(model: model, enlarge: nil, whole: false).padding(16) }
                            .frame(width: 184 + 32, height: min(340 + 32, 520))
                    }
                    .padding(.leading, Self.panelAt.x * k).padding(.top, Self.panelAt.y * k)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Printer"))
        .help(L("Cabinet inspired by the Epson LQ-850 \u{00B7} RetroMac 9-pin output"))
    }
}

// MARK: - Material

private extension Color {
    init(hex: UInt32, _ alpha: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

private enum Ink {
    static func down(_ c: [UInt32]) -> LinearGradient { LinearGradient(colors: c.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom) }
    static let ivory = down([0xFFFDF1, 0xDED9C8, 0xF1EDDF, 0xD4CEBB])
    static let front = down([0xCCC5B3, 0xB2AC9E, 0xC7C0AF])
    static let key = down([0xF6F1E2, 0xE1DAC6])
    static let knob = down([0x84796D, 0xDBD3BC, 0xF9F4E3, 0xE5DECB, 0x9A9488, 0x766E63])
    static let metal = down([0x5C564E, 0xDDDCD8, 0x77746D, 0x4D4946])
    static let glass = down([0x2A2530, 0x48404B, 0x211F28, 0x111018])
    static let print = Color(hex: 0x303536)
    static let green = Color(hex: 0x75FF29), amber = Color(hex: 0xFFBC00), red = Color(hex: 0xFF2050)
    /// The paper's own tone, as DotMatrix.strike leaves it.
    static let paper = Color(white: 0.965)
}

private extension View {
    /// Placed at (x, y) in the printer's points, w × h big.
    func at(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> some View {
        frame(width: w, height: h).offset(x: x, y: y)
    }
    /// Drawn in the first template's points and stretched as revision 2 does: x' = -3 + s·x.
    func widened(_ s: CGFloat) -> some View {
        frame(width: LQ850.size.width, height: LQ850.size.height, alignment: .topLeading)
            .scaleEffect(x: s, y: 1, anchor: .topLeading).offset(x: -3)
    }
}

/// The mechanism's stretch, and the paper in it: as wide as the template's 334 points stretched,
/// but its height from the sheet's own proportions, the print never stretched.
private enum Mech {
    static let s: CGFloat = 1.17
    static let paperX: CGFloat = -3 + 87 * s, paperW: CGFloat = 334 * s
}

private func plate<S: ShapeStyle>(_ fill: S, _ r: CGFloat = 0, edge: UInt32? = nil) -> some View {
    RoundedRectangle(cornerRadius: r).fill(fill)
        .overlay(RoundedRectangle(cornerRadius: r).strokeBorder(edge.map { Color(hex: $0) } ?? .clear, lineWidth: 1))
}

/// Printed on the case at the template's baseline: Arial's ascent is 0.905 em.
private func imprint(_ s: String, _ x: CGFloat, _ baseline: CGFloat, _ size: CGFloat, weight: Font.Weight = .regular,
                   color: Color = Ink.print, centred: Bool = false) -> some View {
    Text(verbatim: s).font(.custom("Arial", size: size).weight(weight)).foregroundColor(color)
        .fixedSize().frame(width: centred ? 90 : nil, alignment: .center)
        .offset(x: centred ? x - 45 : x, y: baseline - 0.905 * size)
}

// MARK: - The still parts

/// The base, the back cover with its ribs and the two paper guides.
private struct CaseRear: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            plate(Ink.front, 14, edge: 0x968C7E).at(3, 132, 697, 399).shadow(color: .black.opacity(0.21), radius: 10, y: 10)
            ZStack(alignment: .topLeading) {
                plate(Ink.ivory, 5, edge: 0xA49E8C).at(38, 26, 483, 143)
                Path { p in for x in stride(from: 47.5, through: 512.5, by: 5) { p.move(to: CGPoint(x: x, y: 39)); p.addLine(to: CGPoint(x: x, y: 151)) } }
                    .stroke(Color(hex: 0xAAA393), lineWidth: 1)
                ForEach([62, 436], id: \.self) { (x: CGFloat) in
                    RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x8E897E)).at(x + 3, 6, 45, 149)
                    plate(Ink.ivory, 2, edge: 0xFFFBEA).at(x, 3, 44, 149)
                }
            }
            .widened(1.16)
        }
        .accessibilityHidden(true)
    }
}

/// The case, the dark well under the cover, and the platen.
private struct CaseBody: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            plate(Ink.ivory, 10, edge: 0x8E8676).at(1, 111, 700, 390)
            RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0xFFFAE8), lineWidth: 1).at(4, 114, 694, 383)
            ZStack(alignment: .topLeading) {
                plate(Color(hex: 0x16161A), 4, edge: 0x7C7568).at(16, 123, 478, 173)
                plate(Ink.glass, 4).at(23, 146, 464, 55)
                plate(Ink.metal, 3).at(21, 245, 467, 13)
            }
            .widened(Mech.s)
        }
        .accessibilityHidden(true)
    }
}

/// The smoked cover over the paper and the head's rail.
private struct GlassAndRail: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            plate(Ink.glass, 4, edge: 0x05050B).at(18, 115, 473, 181).opacity(0.66)
            Path { p in for x in stride(from: 26.5, through: 481.5, by: 13) { p.move(to: CGPoint(x: x, y: 117)); p.addLine(to: CGPoint(x: x, y: 211)) } }
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
            Rectangle().fill(Color(hex: 0x131319)).at(24, 212, 461, 6)
            Rectangle().fill(Color(hex: 0xCCC9BB, 0.44)).at(24, 219, 461, 2)
            plate(Ink.metal, 3).at(26, 252, 455, 9)
            Rectangle().fill(Color(hex: 0x0E0E14)).at(26, 264, 455, 9)
            Path { p in for x in stride(from: 32, through: 480, by: 4) { p.addRect(CGRect(x: x, y: 264, width: 2, height: 2)) } }
                .fill(Color(hex: 0x86837D))
        }
        .widened(Mech.s)
        .accessibilityHidden(true)
    }
}

/// The light on the cover, the front below it with the slot the paper leaves by, and the plate.
private struct CaseFront: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) { light; flap }.widened(Mech.s)
            plate(Color(hex: 0xD8D1C2), 2, edge: 0xAAA392).at(24, 505, 199, 19)
            imprint("RETROMAC", 33, 519, 14, weight: .heavy, color: Color(hex: 0x34302E))
            imprint("LQ\u{2013}850", 133, 519, 13, weight: .semibold, color: Color(hex: 0x635D53))
        }
        .accessibilityHidden(true)
    }

    private var light: some View {
            Path { p in
                p.addLines([CGPoint(x: 20, y: 118), CGPoint(x: 100, y: 118), CGPoint(x: 55, y: 292), CGPoint(x: 20, y: 292)]); p.closeSubpath()
                p.addLines([CGPoint(x: 119, y: 118), CGPoint(x: 132, y: 118), CGPoint(x: 87, y: 292), CGPoint(x: 74, y: 292)]); p.closeSubpath()
                p.addLines([CGPoint(x: 351, y: 118), CGPoint(x: 445, y: 118), CGPoint(x: 401, y: 292), CGPoint(x: 309, y: 292)]); p.closeSubpath()
            }
            .fill(Color.white.opacity(0.043))
    }

    /// The front flap and the slot the paper leaves by.
    private var flap: some View {
        ZStack(alignment: .topLeading) {
            plate(Color(hex: 0xE5E0D2), 2, edge: 0x8A8477).at(18, 295, 475, 190)
            Rectangle().fill(Color(hex: 0xFFFBEE)).at(19, 297, 471, 1)
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x131216)).at(73, 285, 367, 26)
            Rectangle().fill(Color(hex: 0x302E30)).at(78, 294, 357, 6)
        }
    }
}

// MARK: - Paper and head

/// The paper above the platen: the struck part of the sheet in the printer, the line being
/// struck at the platen (y 250); above it the blank web, or the sheets waiting in the guides.
/// None while the paper is out.
private struct Paper: View {
    @ObservedObject var model: DotMatrixModel

    var body: some View {
        let inch = Mech.paperW / max(1, model.sheetInches.width)
        let top = 250 - (model.printed * model.sheetInches.height + model.fed) * inch
        ZStack(alignment: .topLeading) {
            if model.paperIn {
                Web(top: top, inch: inch, holes: model.perforation)
                if let sheet = model.sheet {
                    Image(decorative: sheet, scale: 1).resizable().interpolation(.medium)
                        .frame(width: Mech.paperW, height: model.sheetInches.height * inch)
                        .offset(y: top)
                    if !model.perforation { Rectangle().fill(Color.black.opacity(0.25)).frame(width: Mech.paperW, height: 1).offset(y: top) }
                }
            }
        }
        .frame(width: Mech.paperW, height: 250, alignment: .topLeading)
        .clipped()
        .offset(x: Mech.paperX)
        .accessibilityHidden(true)
    }
}

/// Blank paper with the tractor holes of continuous paper in step with the sheet at `top`:
/// a hole every half inch a quarter inch in, the tear line half an inch in, as DotMatrix draws them.
private struct Web: View {
    let top: CGFloat, inch: CGFloat, holes: Bool

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Ink.paper))
            guard holes else { return }
            let d = 11 / 72 * inch, step = inch / 2
            var y = (top + inch / 4).truncatingRemainder(dividingBy: step)
            if y > 0 { y -= step }
            var dots = Path()
            while y < size.height + d {
                for x in [inch / 4, size.width - inch / 4] { dots.addEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)) }
                y += step
            }
            ctx.fill(dots, with: .color(Color(white: 0.82)))
            ctx.stroke(dots, with: .color(Color(white: 0.55)), lineWidth: 0.5)
            var tear = Path()
            for x in [inch / 2, size.width - inch / 2] { tear.move(to: CGPoint(x: x, y: 0)); tear.addLine(to: CGPoint(x: x, y: size.height)) }
            ctx.stroke(tear, with: .color(Color(white: 0.55)), style: StrokeStyle(lineWidth: 0.5, dash: [2, 1.5]))
        }
    }
}

/// The print head over the column being struck; parked at the left between jobs.
private struct Carriage: View {
    let at: CGFloat?

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x111117)).at(-8, 37, 77, 16)
            plate(Color(hex: 0x19191D), 2, edge: 0x747476).at(0, 7, 60, 44)
            Path { p in for k in 0..<11 { p.addRect(CGRect(x: 5 + CGFloat(k) * 5, y: 10, width: 2, height: 26)) } }
                .fill(Color(hex: 0x46464B))
            plate(Ink.metal, 2).at(19, 0, 22, 10)
        }
        .scaleEffect(x: Mech.s, y: 1, anchor: .topLeading)   // stretched with the mechanism, as in the template
        // Its centre over the column struck; parked where the stretched template parks it.
        .offset(x: at.map { Mech.paperX + Mech.paperW * $0 - 30 * Mech.s } ?? -3 + 45 * Mech.s, y: 225)
        .animation(.easeOut(duration: 0.45), value: at == nil)
        .accessibilityHidden(true)
    }
}

// MARK: - What moves by hand

/// The platen knob at the right: off line it moves the paper either way, dragged, by the arrow
/// keys or VoiceOver's adjust; its ridges turn with it.
private struct Knob: View {
    @ObservedObject var model: DotMatrixModel
    @State private var last: CGFloat = 0
    private var inch: CGFloat { Mech.paperW / max(1, model.sheetInches.width) }

    /// The first template's knob at three quarters (revision 2: translate 175, 91, scale 0.75).
    var body: some View {
        let phase = (model.fed * inch).truncatingRemainder(dividingBy: 2.25)
        ZStack(alignment: .topLeading) {
            plate(Ink.knob, 10.5, edge: 0x847E72).at(681.25, 292, 46.5, 74.25)
            Path { p in
                for y in stride(from: 296.75 - phase, through: 362, by: 2.25) where y >= 295 {
                    p.move(to: CGPoint(x: 700, y: y)); p.addLine(to: CGPoint(x: 726.25, y: y))
                }
            }
            .stroke(Color(hex: 0x675F51, 0.37), lineWidth: 0.75)
        }
        .frame(width: 742, height: 545, alignment: .topLeading)
        .contentShape(Rectangle().path(in: CGRect(x: 681.25, y: 292, width: 46.5, height: 74.25)))
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { v in model.turn(-(v.translation.height - last) / inch); last = v.translation.height }
            .onEnded { _ in last = 0 })
        .focusable()
        .onKeyPress(.upArrow) { model.turn(1.0 / 12); return .handled }
        .onKeyPress(.downArrow) { model.turn(-1.0 / 12); return .handled }
        .accessibilityElement()
        .accessibilityLabel(L("Platen knob"))
        .accessibilityHint(L("Off line, moves the paper. Arrow keys turn it."))
        .accessibilityAdjustableAction { model.turn($0 == .increment ? 1.0 / 12 : -1.0 / 12) }
        .help(L("Off line, turn it to move the paper. Arrow keys turn it too."))
    }
}

/// The paper select lever on the case: up for single sheets, down for continuous paper, coupled
/// to Continuous paper; between jobs only.
private struct Lever: View {
    @ObservedObject var model: DotMatrixModel

    var body: some View {
        Button { model.setPerforation(!model.perforation) } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x645F54)).at(0, 0, 26, 31)
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x615A4B)).at(4, 9, 17, 20)
                let y: CGFloat = model.perforation ? 10 : 3
                RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xAEA794)).at(6, y, 14, 18)
                plate(Ink.key, 1, edge: 0xF9F6EC).at(5, y, 13, 15)
                Rectangle().fill(Color(hex: 0xBBB29E)).at(6, y + 15, 12, 1)
            }
            .frame(width: 26, height: 31, alignment: .topLeading)
            // At 0.65 above the panel (revision 2), with 6 points round it to hit.
            .scaleEffect(0.65, anchor: .topLeading)
            .frame(width: 26 * 0.65, height: 31 * 0.65, alignment: .topLeading)
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: 249 + 551 * 0.65 - 6, y: 184 + 114 * 0.65 - 6)
        .animation(.easeOut(duration: 0.15), value: model.perforation)
        .accessibilityLabel(L("Paper lever"))
        .accessibilityValue(L(model.perforation ? "Continuous paper" : "Single sheets"))
        .help(L(model.printing ? DotMatrixModel.busyNotice : "Continuous paper or single sheets, as the switch beside the queue."))
    }
}

// MARK: - The control panel

private struct KeyDown: EnvironmentKey { static let defaultValue = false }
private struct KeyFocused: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var keyDown: Bool { get { self[KeyDown.self] } set { self[KeyDown.self] = newValue } }
    var keyFocused: Bool { get { self[KeyFocused.self] } set { self[KeyFocused.self] = newValue } }
}

/// A panel key: its print and its cap one target; the cap sinks while pressed and carries the
/// focus ring, tight round itself. `held` hears the press and the release, for LINE FEED's
/// repeat; `pointed`, the pointer or the focus coming and going.
private struct KeyStyle: ButtonStyle {
    var held: ((Bool) -> Void)? = nil
    var pointed: (Bool) -> Void = { _ in }
    func makeBody(configuration: Configuration) -> some View { KeyBody(configuration: configuration, held: held, pointed: pointed) }
}

private struct KeyBody: View {
    let configuration: ButtonStyleConfiguration
    let held: ((Bool) -> Void)?
    let pointed: (Bool) -> Void
    @Environment(\.isFocused) private var focused

    var body: some View {
        configuration.label
            .environment(\.keyDown, configuration.isPressed)
            .environment(\.keyFocused, focused)
            .contentShape(Rectangle())
            .onHover { pointed($0) }
            .onChange(of: focused) { _, f in pointed(f) }
            .onChange(of: configuration.isPressed) { _, down in held?(down) }
    }
}

/// A key cap: 48 × 45 square or 67 × 15 narrow, on its darker base.
private struct Cap: View {
    let w: CGFloat, h: CGFloat
    @Environment(\.keyDown) private var down
    @Environment(\.keyFocused) private var focused

    var body: some View {
        let sink: CGFloat = down ? 1.5 : 0
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x615A4B)).at(0, 0, w, h)
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xAEA794)).at(2, 1 + sink, w - 3, h - 2 - sink)
            plate(Ink.key, 1, edge: 0xF9F6EC).at(1, 1 + sink, w - 4, h - 5)
            Rectangle().fill(Color(hex: 0xBBB29E)).at(2, h - 4 + sink, w - 5, 1)
            if focused {
                // 2 points on screen at the panel's 0.56.
                RoundedRectangle(cornerRadius: 4).strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3.5).at(-3, -3, w + 6, h + 6)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }
}

/// A lamp, 13 × 5: dark, or lit with a little glow.
private struct Lamp: View {
    let on: Bool
    var color = Ink.green

    var body: some View {
        ZStack(alignment: .topLeading) {
            plate(Color(hex: 0x625F55), 0.7, edge: 0xEDE7D7).frame(width: 13, height: 5)
            if on {
                RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 15, height: 7).offset(x: -1, y: -1).blur(radius: 2.6)
                RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 13, height: 5)
                Rectangle().fill(Color.white.opacity(0.67)).frame(width: 11, height: 1).offset(x: 1)
            }
        }
        .frame(width: 13, height: 5, alignment: .topLeading)
    }
}

/// The feed arrow printed beside FORM FEED (up) and LINE FEED (down).
private struct Arrow: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines([CGPoint(x: -7, y: 0), CGPoint(x: 0, y: -8), CGPoint(x: 7, y: 0), CGPoint(x: 4, y: 0),
                        CGPoint(x: 4, y: 3), CGPoint(x: -4, y: 3), CGPoint(x: -4, y: 0)]); p.closeSubpath()
            p.addRect(CGRect(x: -4, y: 5, width: 8, height: 2))
            p.addRect(CGRect(x: -4, y: 9, width: 8, height: 1))
        }
        .offsetBy(dx: r.midX, dy: r.midY)
    }
}

extension DotMatrixModel {
    /// What a panel key is and does now, for its tooltip, VoiceOver and the readout beside the
    /// printer: `key`, or the one pointed at.
    func readout(_ key: String? = nil) -> (title: String, value: String, help: String)? {
        guard let key = key ?? pointed else { return nil }
        let busy = printing ? Self.busyNotice : nil
        let (value, help): (String, String)
        switch key {
        case "ON LINE":
            value = L(paused ? "Paused" : online ? "On line" : "Off line")
            help = printing ? (paused ? "Resumes this job." : "Pauses this job at the end of the band.") : "Takes the printer off line and back."
        case "FORM FEED": value = ""; help = busy ?? "Off line: a single sheet out, continuous paper to the next sheet."
        case "LINE FEED": value = ""; help = busy ?? "Off line: one line on. Held, it goes on."
        case "LOAD/EJECT": value = L(paperIn ? "Paper in" : "Paper out"); help = busy ?? "Off line: paper in or out."
        case "FONT": value = selecType.face.rawValue; help = busy ?? "Sets the type of the test page."
        case "PITCH": value = selecType.pitch.rawValue; help = busy ?? "Sets the type of the test page."
        case "CONDENSED":
            value = L(selecType.condensed ? "On" : "Off")
            help = busy ?? (selecType.condensable ? "Sets the type of the test page." : "CONDENSED goes with 10 and 12 CPI only.")
        default: return nil
        }
        return (value.isEmpty ? key : "\(key)  \u{00B7}  \(value)", value, L(help))
    }
}

/// The panel (Lastenheft 61, section 3): lamps for power, ready, paper out and on line, the
/// SelecType fields for the test page, and the four keys that work the paper. In the printer
/// it is drawn at 0.56; `enlarge` opens it at full size from the free field above SelecType,
/// and when it is too small to hit (`whole`) from anywhere on it, no key pressed.
private struct Panel: View {
    @ObservedObject var model: DotMatrixModel
    let enlarge: (() -> Void)?
    let whole: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var repeating: Timer?
    @State private var fedOnPress = false

    /// READY: lit when the printer takes data; it flickers as bands come in, steady with Reduce Motion.
    private var ready: Bool {
        if model.printing { return model.online && !model.paused && (still || Int(model.elapsed * 7) % 5 != 0) }
        return model.online && model.paperIn
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            plate(Color(hex: 0x9B9686), 4, edge: 0xFFFDF3).at(-3, -3, 188, 344)
            plate(Color(hex: 0xE6E1D3), 3, edge: 0xB3AD9A).at(-1, -1, 184, 340)
            Group {
                Lamp(on: true).offset(x: 99, y: 9); imprint("POWER", 116, 15, 9.5)
                Lamp(on: ready).offset(x: 99, y: 22); imprint("READY", 116, 28, 9.5)
                Lamp(on: !model.paperIn, color: Ink.red).offset(x: 99, y: 35); imprint("PAPER OUT", 116, 41, 9.5)
                Lamp(on: false).offset(x: 11, y: 35); imprint("MULTI-PART", 28, 41, 9)
                plate(Color(hex: 0xDDD8C9), 3, edge: 0x817F74).at(7, 48, 88, 282)
                Text(verbatim: "SelecType").font(.custom("Georgia", size: 14).weight(.semibold).italic()).foregroundColor(Ink.print)
                    .fixedSize().frame(width: 88).offset(x: 6, y: 63 - 0.92 * 14)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lampsSpoken)

            if let enlarge {
                // The free field above SelecType, MULTI-PART's lamp in it: the panel at full size.
                Button(action: enlarge) { Color.clear.frame(width: 95, height: 47).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Enlarge controls"))
                    .help(L("Enlarge controls"))
            }

            selec(y: 69, h: 117, title: "FONT",
                  lamps: [("DRAFT", model.selecType.face == .draft), ("ROMAN", model.selecType.face == .roman),
                          ("SANS SERIF", model.selecType.face == .sans), ("", false), ("SLOT A", false), ("SLOT B", false)]) {
                model.selec { $0.nextFace() }
            }
            selec(y: 190, h: 92, title: "PITCH", lamps: SelecType.Pitch.allCases.map { ($0.rawValue, model.selecType.pitch == $0) }) {
                model.selec { $0.nextPitch() }
            }
            // Its own target reaches up to PITCH's and down to the panel's edge: 32 points at 0.56.
            selec(y: 286, h: 40, title: nil, name: "CONDENSED", lamps: [("CONDENSED", model.selecType.condensed)], reach: (4, 14)) {
                if model.selecType.condensable { model.selec { $0.condensed.toggle() } }
                else { model.notice = "CONDENSED goes with 10 and 12 CPI only." }
            }

            key(y: 64, "ON LINE", lamp: model.online) { model.onLine() }
            key(y: 131, "FORM FEED") { model.formFeed() }
            key(y: 198, "LINE FEED", held: lineFeedHeld) {
                if fedOnPress { fedOnPress = false } else { model.lineFeed() }
            }
            key(y: 265, "LOAD/EJECT") { model.loadEject() }
            Arrow().fill(Color(hex: 0x7998AB)).frame(width: 0, height: 0).offset(x: 170, y: 168).accessibilityHidden(true)
            Arrow().fill(Color(hex: 0x7998AB)).rotationEffect(.degrees(180)).frame(width: 0, height: 0).offset(x: 170, y: 235).accessibilityHidden(true)
            Group {
                imprint("BIN1", 164, 295, 7, color: Color(hex: 0x6A8592))
                imprint("BIN2", 164, 313, 7, color: Color(hex: 0x6A8592))
            }
            .accessibilityHidden(true)

            if whole, let enlarge {
                Button(action: enlarge) { Color.clear.frame(width: 184, height: 340).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)   // the keys stay reachable themselves, and Enlarge controls
                    .help(L("Enlarge controls"))
            }
        }
        .frame(width: 184, height: 340, alignment: .topLeading)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in lineFeedHeld(false) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in lineFeedHeld(false) }
    }

    private var lampsSpoken: String {
        [L("Power on"), ready ? L("Ready") : nil, model.paperIn ? nil : L("Paper out")].compactMap { $0 }.joined(separator: ", ")
    }

    /// LINE FEED held: one line at once, after 400 ms six lines a second until it is let go.
    private func lineFeedHeld(_ down: Bool) {
        repeating?.invalidate(); repeating = nil
        guard down else { return }
        model.lineFeed(); fedOnPress = true
        repeating = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
            repeating = Timer.scheduledTimer(withTimeInterval: 1.0 / 6, repeats: true) { t in
                guard model.paperIn, !model.online, !model.printing else { t.invalidate(); return }
                model.lineFeed()
            }
        }
    }

    private func pointed(_ name: String) -> (Bool) -> Void {
        { on in
            if on { model.point(name) } else if model.pointed == name { model.point(nil) }
        }
    }

    /// A SelecType field: its lamps, their names and its narrow key, one target, `reach` points
    /// more of it above and below.
    private func selec(y: CGFloat, h: CGFloat, title: String?, name: String? = nil, lamps: [(String, Bool)],
                       reach: (up: CGFloat, down: CGFloat) = (0, 0), action: @escaping () -> Void) -> some View {
        let name = name ?? title ?? ""
        let r = model.readout(name)
        return Button(action: action) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xA5BAC7)).frame(width: 82, height: h)
                if let title { imprint(title, 5, 14, 10) }
                ForEach(Array(lamps.enumerated()), id: \.offset) { i, l in
                    if !l.0.isEmpty {
                        // FONT leaves a gap before the slots; the others run straight down.
                        let top: CGFloat = (title == nil ? 8 : 21) + CGFloat(i) * 13 - (i > 3 ? 7 : 0)
                        Lamp(on: l.1, color: Ink.amber).offset(x: 5, y: top)
                        imprint(l.0, 22, top + 6, 9.2)
                    }
                }
                Cap(w: 67, h: 15).offset(x: 5, y: h - 18)
            }
            .frame(width: 82, height: h, alignment: .topLeading)
            .padding(.top, reach.up).padding(.bottom, reach.down)
        }
        .buttonStyle(KeyStyle(pointed: pointed(name)))
        .focusEffectDisabled()
        .offset(x: 10, y: y - reach.up)
        .accessibilityLabel(name)
        .accessibilityValue(r?.value ?? "")
        .help(r?.help ?? "")
    }

    /// A square key with its name above it (and ON LINE's lamp), one target from the name down:
    /// 74 × 61, 41 × 34 points at 0.56.
    private func key(y: CGFloat, _ name: String, lamp: Bool? = nil, held: ((Bool) -> Void)? = nil,
                     action: @escaping () -> Void) -> some View {
        let r = model.readout(name)
        return Button(action: action) {
            ZStack(alignment: .topLeading) {
                if let lamp {
                    Lamp(on: lamp, color: Color(hex: 0x71FF36)).offset(x: 2, y: 4)
                    imprint(name, 19, 10, 10)
                } else {
                    imprint(name, 37, 11, 10.3, centred: true)
                }
                Cap(w: 48, h: 45).offset(x: 12, y: 16)
            }
            .frame(width: 74, height: 61, alignment: .topLeading)
        }
        .buttonStyle(KeyStyle(held: held, pointed: pointed(name)))
        .focusEffectDisabled()
        .offset(x: 100, y: y)
        .accessibilityLabel(name)
        .accessibilityValue(r?.value ?? "")
        .help(r?.help ?? "")
    }
}
