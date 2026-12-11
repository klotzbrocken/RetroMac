import JavaScriptCore
import WebKit

/// SiSoft Sandra 99 on the Windows Gaming PC 99: one window with the module overview, whose
/// hardware profile lives in hardware.js beside its page and in the settings. It reads nothing of the Mac.
final class SandraController: NSObject, WKScriptMessageHandler {
    static let title = "SiSoft Sandra"
    static let taskbar = PanelTask()
    private static let shared = SandraController()
    private static var folder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Widgets/Sandra") }
    private static var page: String? { folder?.appendingPathComponent("Sandra.html").path }

    static func show() {
        guard let page else { return }
        WebAppController.open(name: title, url: page, width: 640, height: 544, icon: "sandra.png", titleOnly: true,
                              messageHandler: ("sandra", shared), startScript: hardwareScript(AppSettings.shared.gamingPCHardware), taskbar: taskbar)
    }

    static func close() { if let page { WebAppController.close(url: page) } }

    /// The hardware was changed in Settings: the open windows show it.
    static func reload() {
        if let page, WebAppController.isOpen(url: page) { close(); show() }
        for tool in [GamingTool.nortonUtilities, .regedit] {
            if let page = tool.page, WebAppController.isOpen(url: page) { tool.close(); tool.show() }
        }
    }

    static func hardwareScript(_ changes: [String: String]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: changes) else { return nil }
        return "window.HARDWARE = \(String(decoding: data, as: UTF8.self));"
    }

    /// hardware.js itself, for pages that cannot load it from Sandra's folder.
    static var profileSource: String { folder.flatMap { try? String(contentsOf: $0.appendingPathComponent("hardware.js"), encoding: .utf8) } ?? "" }

    // MARK: - The hardware in Settings

    /// What Settings offers, by the names of `PC` in hardware.js.
    static let hardware: [(group: String, parts: [(id: String, label: String)])] = [
        ("Processor", [("cpu", "Processor"), ("speed", "Speed (MHz)"), ("slot", "Slot or socket"), ("clock", "Reference clock (MHz)"), ("bus", "Processor bus")]),
        ("Mainboard", [("board", "Mainboard"), ("chipset", "Chipset"), ("bios", "BIOS version"), ("onboard", "On-board audio")]),
        ("Memory", [("modules", "Modules"), ("moduleSize", "Size of each (MB)"), ("moduleClass", "Rated class"), ("memoryClock", "Memory clock (MHz)")]),
        ("Graphics", [("display", "Graphics card"), ("displayBus", "Bus"), ("displayMemory", "Video memory"),
                      ("accelerators", "3D accelerators"), ("accelerator", "3D accelerator"), ("acceleratorMemory", "Memory on each (MB)")]),
        ("Sound", [("sound", "Sound card"), ("soundChip", "Chip")]),
        ("Drives", [("disk", "Hard disk"), ("diskMB", "Capacity (MB)"), ("diskBus", "Interface"), ("rpm", "Speed"), ("floppy", "Drive A:"), ("burner", "Drive D:")]),
    ]
    /// The parts Settings offers as a choice, with the numbers the page takes.
    static let counts: [String: ClosedRange<Int>] = ["modules": 1...4, "accelerators": 0...2]

    /// The page's own hardware, and which parts of it are numbers.
    static let standard = profile(profileSource)

    static func profile(_ source: String) -> (values: [String: String], numbers: Set<String>) {
        let js = JSContext()
        js?.evaluateScript(source)
        let pc = js?.evaluateScript("PC")?.toDictionary() as? [String: Any] ?? [:]
        return (pc.mapValues { "\($0)" }, Set(pc.filter { $0.value is NSNumber }.keys))
    }

    /// File > Exit, and the keys that close or minimise the window.
    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.body as? String {
        case "close": Self.close()
        case "minimize": Self.taskbar.minimize()
        default: break
        }
    }
}
