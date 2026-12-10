import WebKit

/// The Gaming PC 1999's four tools for show: a Windows 98 window each, with one view of the simulated
/// PC in it (Widgets/GamingTools), drawn, or for GameSpy cut from the picture in its own help file. Only the window works; the page has nothing to press and reads nothing.
enum GamingTool: String, CaseIterable {
    case nortonUtilities = "norton-utilities", regedit, gamespy, nero

    var title: String {
        switch self {
        case .nortonUtilities: return "Norton Utilities Integrator"
        case .regedit: return "Registry Editor"
        case .gamespy: return "GameSpy 3D - Zob The Slayer"
        case .nero: return "Nero - Burning Rom"
        }
    }
    var icon: String { "\(rawValue).png" }
    var size: NSSize {
        switch self {
        case .nortonUtilities: return NSSize(width: 600, height: 400)
        case .regedit: return NSSize(width: 600, height: 400)
        case .gamespy: return NSSize(width: 766, height: 479)   // the original's 758 × 447 inside the frame
        case .nero: return NSSize(width: 600, height: 420)
        }
    }

    /// The Integrator wore a silver frame of its own instead of a Windows title bar.
    private var ownFrame: WebAppController.OwnFrame? {
        self != .nortonUtilities ? nil : .init(bar: NSRect(x: 0, y: 0, width: 600, height: 34),
                                               minimize: NSRect(x: 542, y: 9, width: 21, height: 18), close: NSRect(x: 564, y: 9, width: 21, height: 18))
    }

    private static let tasks = Dictionary(uniqueKeysWithValues: allCases.map { ($0, PanelTask()) })
    private static let keys = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Keys(tool: $0)) })
    var taskbar: PanelTask { Self.tasks[self]! }
    var page: String? { Bundle.main.resourceURL?.appendingPathComponent("Widgets/GamingTools/\(rawValue).html").path }

    func show() {
        guard let page, let keys = Self.keys[self] else { return }
        WebAppController.open(name: title, url: page, width: size.width, height: size.height, icon: icon, titleOnly: true,
                              messageHandler: ("tool", keys), taskbar: taskbar, ownFrame: ownFrame)
    }

    /// The keys that close or minimise the window.
    private final class Keys: NSObject, WKScriptMessageHandler {
        let tool: GamingTool
        init(tool: GamingTool) { self.tool = tool }
        func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.body as? String {
            case "close": if let page = tool.page { WebAppController.close(url: page) }
            case "minimize": tool.taskbar.minimize()
            default: break
            }
        }
    }
}
