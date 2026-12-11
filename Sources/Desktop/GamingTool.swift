import WebKit

/// The Windows Gaming PC 99's five tools: a Windows 98 window each, with a page of Widgets/GamingTools in it.
/// Four can be used, on the simulated PC alone: they read and change nothing of the Mac's and keep
/// what is typed into them in the page's own storage. Tweak UI is for show.
enum GamingTool: String, CaseIterable {
    case nortonUtilities = "norton-utilities", regedit, gamespy, nero, tweakUI = "tweakui"

    var title: String {
        switch self {
        case .nortonUtilities: return "Norton Utilities Integrator"
        case .regedit: return "Registry Editor"
        case .gamespy: return "GameSpy 3D - Zob The Slayer"
        case .nero: return "Nero - Burning Rom"
        case .tweakUI: return "Tweak UI"
        }
    }
    var icon: String { "\(rawValue).png" }
    var size: NSSize {
        switch self {
        case .nortonUtilities: return NSSize(width: 600, height: 400)
        case .regedit: return NSSize(width: 600, height: 400)
        case .gamespy: return NSSize(width: 766, height: 479)   // the original's 758 × 447 inside the frame
        case .nero: return NSSize(width: 600, height: 420)
        case .tweakUI: return NSSize(width: 372, height: 468)
        }
    }

    /// The Integrator wore a silver frame of its own instead of a Windows title bar; Tweak UI is a
    /// dialog, which has ? and × in its title bar and cannot be resized.
    private var ownFrame: WebAppController.OwnFrame? {
        switch self {
        case .nortonUtilities: return .init(bar: NSRect(x: 0, y: 0, width: 600, height: 34),
                                            minimize: NSRect(x: 542, y: 9, width: 21, height: 18), close: NSRect(x: 564, y: 9, width: 21, height: 18))
        case .tweakUI: return .init(bar: NSRect(x: 0, y: 0, width: 372, height: 21), close: NSRect(x: 351, y: 5, width: 16, height: 14),
                                    idle: NSRect(x: 333, y: 5, width: 16, height: 14))
        default: return nil
        }
    }

    private static let tasks = Dictionary(uniqueKeysWithValues: allCases.map { ($0, PanelTask()) })
    private static let keys = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Keys(tool: $0)) })
    var taskbar: PanelTask { Self.tasks[self]! }
    var page: String? { Bundle.main.resourceURL?.appendingPathComponent("Widgets/GamingTools/\(rawValue).html").path }

    func show() {
        guard let page, let keys = Self.keys[self] else { return }
        WebAppController.open(name: title, url: page, width: size.width, height: size.height, icon: icon, titleOnly: true,
                              messageHandler: ("tool", keys), startScript: startScript, taskbar: taskbar, ownFrame: ownFrame)
    }

    /// Norton Utilities and the registry describe the PC that SiSoft Sandra does.
    private var startScript: String? {
        guard self == .nortonUtilities || self == .regedit else { return nil }
        return SandraController.hardwareScript(AppSettings.shared.gamingPCHardware).map { $0 + "\n" + SandraController.profileSource }
    }

    func close() { if let page { WebAppController.close(url: page) } }

    /// The keys that close or minimise the window, and one tool opening another.
    private final class Keys: NSObject, WKScriptMessageHandler {
        let tool: GamingTool
        init(tool: GamingTool) { self.tool = tool }
        func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.body as? String {
            case "close": tool.close()
            case "minimize": tool.taskbar.minimize()
            case let other?: GamingTool(rawValue: other)?.show()
            default: break
            }
        }
    }
}
