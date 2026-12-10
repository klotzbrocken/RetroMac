import WebKit

/// SiSoft Sandra 99 on the Gaming PC 1999: one window with the module overview, whose fixed
/// hardware profile lives in its page (Widgets/Sandra). It reads nothing of the Mac.
final class SandraController: NSObject, WKScriptMessageHandler {
    static let title = "SiSoft Sandra"
    static let taskbar = PanelTask()
    private static let shared = SandraController()
    private static var page: String? { Bundle.main.resourceURL?.appendingPathComponent("Widgets/Sandra/Sandra.html").path }

    static func show() {
        guard let page else { return }
        WebAppController.open(name: title, url: page, width: 640, height: 544, icon: "sandra.png", titleOnly: true,
                              messageHandler: ("sandra", shared), taskbar: taskbar)
    }

    static func close() { if let page { WebAppController.close(url: page) } }

    /// File > Exit, and the keys that close or minimise the window.
    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.body as? String {
        case "close": Self.close()
        case "minimize": Self.taskbar.minimize()
        default: break
        }
    }
}
