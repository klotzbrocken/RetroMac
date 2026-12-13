import AppKit
import SwiftUI

/// Lastenheft 63, H05–H07: the power button's preview in Settings. A cold start of the Pentium 120
/// in the small preview only (long POST, Windows' logo, the desktop, then My Computer, C:,
/// Programs and Notepad shown as if used), with the case's two lights. It saves nothing, touches
/// no real file or window and needs no new rights; any way out of the page stops it.
final class P120Demo: ObservableObject {
    static let shared = P120Demo()
    static let changed = Notification.Name("P120DemoChanged")
    /// From the power button to the end: 12 s POST, 19 s Windows' start, 20 s on the desktop.
    static var length: TimeInterval {
        let pc = Win95PC(LookSession.shared[\.win95Hardware]), read = (pc.cpu.factor + pc.disk.factor) / 2
        let post = (pc.boot["count"] as? Double ?? 4) + 2.8 + 4.2 + 0.9 + 0.7          // Boot.html's cold long POST
        return post + pc.osStart + 11.4 + read * 2.6 + 0.5 * read * pc.ramFactor + 5.5   // Windows, then Demo.html's steps
    }

    @Published private(set) var running = false
    @Published private(set) var phase = ""
    @Published private(set) var progress = 0.0
    @Published private(set) var hdd = false
    /// The preview's own disk, apart from the running session's (H09).
    let disk = VirtualIDE(notify: changed)
    private var started: TimeInterval = 0
    private var ticker: Timer?
    private var player: LookBootPlayer?
    /// A view holding the run's player, started on first use.
    func host(_ theme: ThemeBundle, _ bios: BIOSPrefs, _ pc: Win95PC) -> NSView {
        let v = NSView(frame: .zero)
        let p: LookBootPlayer
        if let player { p = player } else {
            p = LookBootPlayer(frame: .zero)
            p.onEnd = { [weak self] in self?.stop() }
            p.pc = pc
            player = p
            DispatchQueue.main.async { p.start(theme, .p120Demo, bios) }
        }
        p.frame = v.bounds; p.autoresizingMask = [.width, .height]
        v.addSubview(p)   // taken from the preview shown before: the newest one has it
        return v
    }

    private init() {
        NotificationCenter.default.addObserver(forName: Self.changed, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.running else { return }
            if self.hdd != self.disk.lit { self.hdd = self.disk.lit }
        }
    }

    /// Under VoiceOver or Reduce Motion it shows the end as a still, with the steps in words (H07).
    static var still: Bool { NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func start() {
        guard !running else { return }
        running = true; progress = 0; hdd = false
        started = ProcessInfo.processInfo.systemUptime
        enter(Self.still ? L("Desktop with Notepad open, shown still") : L("Power-on self-test"))
        if Self.still { progress = 1; return }
        // The progress line, only while it runs (A33: nothing ticks at rest).
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.progress = min(1, (ProcessInfo.processInfo.systemUptime - self.started) / Self.length)
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func stop() {
        guard running else { return }
        ticker?.invalidate(); ticker = nil
        running = false
        player?.stop(); player?.removeFromSuperview(); player = nil
        disk.cancel()
        SoundEngine.shared.stopPreview()
        progress = 0; hdd = false; phase = ""
    }

    /// A new step, said once to VoiceOver (no light is ever announced).
    func enter(_ text: String) {
        guard running, text != phase else { return }
        phase = text
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

/// The beige desktop case: a CD-ROM drive, a 3½-inch drive and vents for show, the two lights and
/// a square power button that sinks 2 pt while held and acts on release inside (H05).
struct P120CaseView: View {
    @ObservedObject var demo = P120Demo.shared

    private let beige = Color(red: 0.86, green: 0.83, blue: 0.75), shade = Color(red: 0.66, green: 0.63, blue: 0.55)

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 5) { ForEach(0..<6, id: \.self) { _ in groove } }
                .frame(width: 70)
            VStack(spacing: 6) {
                bay { HStack { Capsule().fill(Color.black.opacity(0.75)).frame(height: 3); Spacer(minLength: 8); eject } }
                bay { HStack { Spacer(); RoundedRectangle(cornerRadius: 1).fill(Color.black.opacity(0.8)).frame(width: 90, height: 5); Spacer(); eject } }
                    .padding(.horizontal, 22)
            }
            .frame(maxWidth: 220)
            HStack(spacing: 3) { ForEach(0..<6, id: \.self) { _ in Capsule().fill(shade.opacity(0.8)).frame(width: 2, height: 46) } }
            Spacer(minLength: 0)
            VStack(spacing: 9) {
                light(on: demo.running, color: Color(red: 0.35, green: 0.95, blue: 0.4))
                light(on: demo.hdd, color: Color(red: 0.72, green: 0.94, blue: 0.11))
            }
            .accessibilityHidden(true)
            Button { demo.running ? demo.stop() : demo.start() } label: {
                Image(systemName: "power").font(.system(size: 17, weight: .medium)).foregroundColor(Color.black.opacity(0.6))
            }
            .buttonStyle(PowerButtonStyle(beige: beige, shade: shade))
            .accessibilityLabel(demo.running ? L("Stop hardware preview") : L("Start hardware preview"))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(LinearGradient(colors: [beige.opacity(0.92), beige, shade.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(shade, lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
        )
    }

    private var groove: some View { Capsule().fill(shade.opacity(0.85)).frame(height: 2) }
    private var eject: some View {
        RoundedRectangle(cornerRadius: 2).fill(beige).frame(width: 22, height: 7)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(shade, lineWidth: 1))
    }
    private func bay<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().padding(.horizontal, 9).frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 2).fill(beige.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(shade, lineWidth: 1))
    }
    private func light(on: Bool, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(on ? color : Color(red: 0.28, green: 0.3, blue: 0.22))
            .frame(width: 14, height: 5)
            .shadow(color: on ? color.opacity(0.9) : .clear, radius: 3)
    }
}

/// 44 × 44 pt: the cap sinks 2 pt while it is held, nothing around it moves (H05).
private struct PowerButtonStyle: ButtonStyle {
    let beige: Color, shade: Color
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        return configuration.label
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: down ? [shade.opacity(0.6), beige] : [beige.opacity(0.95), shade.opacity(0.75)],
                                                                                startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(shade, lineWidth: 1))
            .shadow(color: .black.opacity(down ? 0.05 : 0.25), radius: down ? 0 : 1.5, y: down ? 0 : 2)
            .offset(y: down ? 2 : 0)
            .frame(width: 44, height: 46, alignment: .top)
            .contentShape(Rectangle())
    }
}

/// Under the switch: the case, the profile's parts and the line that starts or stops the preview.
struct P120Card: View {
    @ObservedObject var demo = P120Demo.shared
    @ObservedObject var session = LookSession.shared
    private var pc: Win95PC { Win95PC(session[\.win95Hardware]) }

    /// One part of the draft; a change stops a running preview like the switch does.
    private func part(_ key: String, _ value: String) -> Binding<String> {
        Binding(get: { session[\.win95Hardware][key] ?? value }, set: {
            demo.stop()
            session[\.win95Hardware][key] = $0
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            P120CaseView()
            Text(pc.summary.replacingOccurrences(of: pc.colors, with: L(pc.colors)).replacingOccurrences(of: ", ", with: "  \u{00B7}  "))
                .font(.system(size: 12)).foregroundColor(.rmTextSecondary)
                .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(Color.rmDivider).frame(height: 1)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: demo.running ? "stop.circle" : "power").foregroundColor(.rmAccent).font(.system(size: 14, weight: .medium))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    if demo.running {
                        Button(L("Stop preview")) { demo.stop() }.buttonStyle(.plain)
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(.rmAccent)
                        Text(demo.phase + " \u{00B7} " + L("Press Esc or the power button to return."))
                            .font(.system(size: 12)).foregroundColor(.rmTextSecondary)
                    } else {
                        Text(L("Press the power button to preview")).font(.system(size: 13, weight: .semibold)).foregroundColor(.rmAccent)
                        Text(L("Runs a full start here without applying changes.")).font(.system(size: 12)).foregroundColor(.rmTextSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if demo.running {
                    ProgressView(value: demo.progress).progressViewStyle(.linear).tint(.rmAccent).frame(width: 150).padding(.top, 6)
                        .accessibilityLabel(L("Preview progress"))
                }
            }
        }
        .padding(.horizontal, RMSpacing.card).padding(.bottom, 12)
        parts
    }

    /// Processor, memory, graphics and disk: the PC the simulation and the preview are.
    private var parts: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.rmDivider).frame(height: 1).padding(.horizontal, RMSpacing.card)
            RMRow(label: "Processor") {
                Picker("", selection: part("cpu", pc.cpu.id)) {
                    ForEach(Win95PC.cpus, id: \.id) { Text($0.name.replacingOccurrences(of: "Intel ", with: "") + " \u{00B7} \($0.year)").tag($0.id) }
                }.pickerStyle(.menu).labelsHidden().frame(width: 230)
            }
            RMRow(label: "Memory") {
                Picker("", selection: part("ram", String(pc.ramMB))) {
                    ForEach(Win95PC.rams, id: \.self) { Text("\($0) MB").tag(String($0)) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            RMRow(label: "Graphics", hint: L(pc.colors) + " " + L("on the whole screen (uses Screen Recording)")) {
                Picker("", selection: part("gpu", pc.gpu.id)) {
                    ForEach(Win95PC.gpus, id: \.id) { Text($0.name).tag($0.id) }
                }.pickerStyle(.menu).labelsHidden().frame(width: 230)
            }
            RMRow(label: "Hard disk", isLast: true) {
                Picker("", selection: part("disk", pc.disk.id)) {
                    ForEach(Win95PC.disks, id: \.id) { Text("IDE " + $0.name).tag($0.id) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
    }
}
