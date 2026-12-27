import AppKit

extension NSView {
    /// AppKit does not retain a tooltip's owner: a text made on the spot was freed before the
    /// tooltip asked for it, and the app crashed. Each text is kept once, for good.
    @discardableResult
    func addToolTip(_ rect: NSRect, text: String) -> NSView.ToolTipTag {
        let kept = ToolTipTexts.kept[text] ?? text as NSString
        ToolTipTexts.kept[text] = kept
        return addToolTip(rect, owner: kept, userData: nil)
    }
}

// shortcut: never emptied, as only the theme's own few labels go in; empty it if long lists of file names ever do.
enum ToolTipTexts { static var kept: [String: NSString] = [:] }
