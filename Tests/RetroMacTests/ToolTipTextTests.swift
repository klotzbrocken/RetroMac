import XCTest
@testable import RetroMac

final class ToolTipTextTests: XCTestCase {
    /// AppKit keeps no reference to a tooltip's owner, so the text must outlive the call.
    @MainActor
    func testTheTextOutlivesTheCall() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
        let text = ["Show", "the toolbar of", String(view.frame.width.description)].joined(separator: " ")
        view.addToolTip(view.bounds, text: text)
        XCTAssertEqual(ToolTipTexts.kept[text] as String?, text)
        view.addToolTip(view.bounds, text: text)
        XCTAssertEqual(ToolTipTexts.kept.keys.filter { $0 == text }.count, 1)
    }
}
