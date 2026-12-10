import XCTest
@testable import RetroMac

/// Audit 52: the Windows taskbars' Quick Launch as a drop target, Windows 2000's taskbar sizes,
/// the top edge of a maximised window and the menu of RetroMac's own windows.
final class QuickLaunchDropTests: XCTestCase {
    private static let themes = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Themes")
    private static func theme(_ name: String) throws -> ThemeBundle {
        try ThemeBundle(url: themes.appendingPathComponent(name + ".retromactheme"), isBuiltIn: true)
    }

    /// A drag as AppKit would hand it over.
    private final class Drag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard(name: .init("retromac-test-\(UUID().uuidString)"))
        var draggingLocation = NSPoint.zero
        var draggingSource: Any?
        var draggingDestinationWindow: NSWindow?
        var draggingSourceOperationMask: NSDragOperation = .every
        var draggedImageLocation: NSPoint = .zero
        var draggedImage: NSImage?
        var draggingSequenceNumber = 1
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight = .none
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        func resetSpringLoading() {}

        init(file: URL) { super.init(); draggingPasteboard.clearContents(); draggingPasteboard.writeObjects([file as NSURL]) }
        init(program: String) { super.init(); draggingPasteboard.clearContents(); draggingPasteboard.setString(program, forType: .retromacProgram) }
    }

    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    private var userPins: URL?, scale: Float = 1
    private let pins = FileManager.default.temporaryDirectory.appendingPathComponent("pins-\(UUID().uuidString).json")
    private var order: [String] { AppManager.shared.apps.map(\.bundleID) }
    private let textEdit = "com.apple.TextEdit", calculator = "com.apple.calculator", safari = "com.apple.Safari"

    private func pin(_ ids: [String]) throws {
        let items = ids.enumerated().map { DockApp(bundleID: $1, customIconPath: nil, order: $0) }
        try JSONEncoder().encode(DockAppsConfig(items: items)).write(to: pins)
        let was = AppManager.shared.useForTesting(pins)
        if userPins == nil { userPins = was }
    }

    @MainActor private func bar(_ name: String, scale: Float = 1.25) throws -> DockView {
        ThemeManager.shared.useForTesting(try Self.theme(name))
        AppSettings.shared.dockIconScale = scale
        let h = 28 * CGFloat(scale)
        let view = DockView(frame: NSRect(x: 0, y: 0, width: 1200, height: h))
        window.setContentSize(view.frame.size)
        window.contentView = view   // never shown; its scale is the screen's
        view.rebuildItems()
        return view
    }

    override func setUp() { scale = AppSettings.shared.dockIconScale }
    override func tearDown() {
        ThemeManager.shared.useForTesting(nil)
        AppSettings.shared.dockIconScale = scale
        if let userPins { _ = AppManager.shared.useForTesting(userPins) }
        try? FileManager.default.removeItem(at: pins)
    }

    private func tile(_ view: DockView, _ id: String) throws -> NSRect {
        try XCTUnwrap(view.subviews.compactMap { $0 as? DockItemView }.first { $0.bundleID == id }).frame
    }
    private func app(_ id: String) throws -> URL { try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)) }

    @MainActor func testAProgramIsPinnedFirstLastAndMovedWhenItComesAgain() throws {
        for theme in ["Windows98", "WindowsMe", "Windows2000", "GamingPC1999", "WindowsXP"] {
            try pin([textEdit, calculator])
            let view = try bar(theme), y = view.bounds.midY
            // From the Finder, before the first pin.
            let finder = Drag(file: try app(safari))
            finder.draggingLocation = NSPoint(x: try tile(view, textEdit).minX - 1, y: y)
            XCTAssertEqual(view.draggingEntered(finder), .copy, theme)
            XCTAssertTrue(view.performDragOperation(finder), theme)
            XCTAssertEqual(order, [safari, textEdit, calculator], theme)
            // The same one again, out of the Start menu, behind the last: it moves, no second pin.
            view.rebuildItems()
            let start = Drag(program: safari)
            start.draggingLocation = NSPoint(x: try tile(view, calculator).maxX + 1, y: y)
            XCTAssertEqual(view.draggingEntered(start), .copy, theme)
            XCTAssertTrue(view.performDragOperation(start), theme)
            XCTAssertEqual(order, [textEdit, calculator, safari], theme)
            // Read again from disk, as after a restart.
            AppManager.shared.load()
            XCTAssertEqual(order, [textEdit, calculator, safari], theme)
        }
    }

    @MainActor func testAnEmptyQuickLaunchOpensAndTheWindowsStayWindows() throws {
        try pin([])
        let view = try bar("Windows2000"), y = view.bounds.midY
        let drag = Drag(program: safari)
        // Over the window buttons: Quick Launch opens, but letting go there pins nothing.
        drag.draggingLocation = NSPoint(x: 700, y: y)
        XCTAssertEqual(view.draggingEntered(drag), [])
        XCTAssertFalse(view.performDragOperation(drag))
        XCTAssertEqual(order, [])
        // Broken off over it: nothing either.
        let beside = NSPoint(x: try tile(view, "__showdesktop__").maxX + 8, y: y)
        drag.draggingLocation = beside
        XCTAssertEqual(view.draggingUpdated(drag), .copy)
        view.draggingExited(drag)
        XCTAssertEqual(order, [])
        // In the place that opened.
        XCTAssertEqual(view.draggingEntered(drag), .copy)
        XCTAssertTrue(view.performDragOperation(drag))
        XCTAssertEqual(order, [safari])
    }

    @MainActor func testADocumentOpensOnlyWhereItCanAndIsNotPinnedByAccident() throws {
        try pin([textEdit, calculator])
        let view = try bar("Windows2000"), y = view.bounds.midY
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("drop-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let drag = Drag(file: file)
        drag.draggingLocation = NSPoint(x: try tile(view, textEdit).midX, y: y)
        XCTAssertEqual(view.draggingEntered(drag), .copy)   // not let go: the test opens nothing
        // Calculator does not open text, right up to the edge of its button.
        for x in [try tile(view, calculator).minX, try tile(view, calculator).midX, try tile(view, calculator).maxX] {
            drag.draggingLocation = NSPoint(x: x, y: y)
            XCTAssertEqual(view.draggingUpdated(drag), [])
            XCTAssertFalse(view.performDragOperation(drag))
        }
        XCTAssertEqual(order, [textEdit, calculator])
    }

    @MainActor func testWindows95HasNoQuickLaunchToDropOn() throws {
        try pin([textEdit])
        for theme in ["Windows95", "WindowsNT4-Workstation"] {
            let view = try bar(theme)
            let drag = Drag(program: safari)
            for x in stride(from: CGFloat(0), to: 1200, by: 40) {
                drag.draggingLocation = NSPoint(x: x, y: view.bounds.midY)
                XCTAssertEqual(view.draggingUpdated(drag), [], theme)
                XCTAssertFalse(view.performDragOperation(drag), theme)
            }
        }
        XCTAssertEqual(order, [textEdit])
    }

    func testWindows2000HasTheSizesAndKeepsOneOfItsOwn() throws {
        XCTAssertEqual(try Self.theme("Windows2000").config.dock.taskbarProfile, "classic")
        let id = "com.retromac.microsoft.windows2000", key = "iconScale_dock_" + id
        let was = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(was, forKey: key) }
        for (stored, want) in [(nil, 1.25), (1.0, 1.0), (1.5, 1.5), (1.2, 1.2)] as [(Float?, Float)] {
            UserDefaults.standard.set(stored, forKey: key)
            XCTAssertEqual(AppSettings.shared.iconScales(forTheme: id, sizeSteps: true).dock, want)
        }
    }

    func testAMaximisedWindowReachesTheUsableTop() {
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        // `visibleFrame` still without the strip of the bar that went.
        let late = NSRect(x: 0, y: 0, width: 1920, height: 1047)
        XCTAssertEqual(WorkArea.upToTop(visible: late, screen: screen, notch: 0), screen)
        XCTAssertEqual(WorkArea.upToTop(visible: screen, screen: screen, notch: 0), screen)
        // Beside a camera housing it ends below it; a second screen keeps its own origin.
        let built = NSRect(x: -1280, y: 125, width: 1280, height: 832), below = NSRect(x: -1280, y: 125, width: 1280, height: 804)
        XCTAssertEqual(WorkArea.upToTop(visible: below, screen: built, notch: 28), below)
    }

    @MainActor func testTheMenuOfAnOwnWindowActsOnTheWindowNotOnTheFinder() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        var did: [String] = []
        let own = TaskButtonView.Own(window: window, restore: { did.append("restore") }, minimize: { did.append("minimize") },
                                     maximize: nil, close: { did.append("close") })
        let menu = TaskButtonMenu.make(style: .win98, window: nil, bundleID: ExplorerController.finderBundleID, own: own)
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.map(\.title), ["Restore", "Minimize", "Close"])
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.map(\.isEnabled), [true, false, true])   // put away
        menu.performActionForItem(at: 0)
        XCTAssertEqual(did, ["restore"])
    }

    /// Start's edges as in the originals' screenshots: black over grey while its menu is open, with
    /// the dotted frame everywhere but in 2000, and white at the raised one's left.
    @MainActor func testStartIsPressedWhileItsMenuIsOpen() throws {
        try pin([])
        for (theme, dark, dots) in [("Windows95", 0x00, true), ("Windows98", 0x00, true), ("WindowsMe", 0x40, true),
                                    ("WindowsNT4-Workstation", 0x00, true), ("GamingPC1999", 0x00, true), ("Windows2000", 0x40, false)] {
            let view = try bar(theme, scale: 1)
            func grey(_ x: Int, _ yFromTop: Int) throws -> Int {
                let rep = try picture(view)
                return Int(((try XCTUnwrap(rep.colorAt(x: x, y: yFromTop))).redComponent * 255).rounded())
            }
            // The bar's top edge, then Start at 2, 4 below the top, 22 high.
            XCTAssertEqual(try grey(600, 1), 255, theme)
            XCTAssertEqual(try grey(2, 12), 255, theme)
            XCTAssertEqual(try grey(10, 25), dark, accuracy: 2, theme)   // its outer lower edge
            view.startButtonPressed = true
            XCTAssertEqual(try grey(2, 12), dark, accuracy: 2, theme)
            XCTAssertEqual(try grey(3, 12), 0x80, accuracy: 2, theme)
            XCTAssertEqual(try grey(10, 25), 255, theme)
            XCTAssertEqual(try grey(6, 7) == 0, dots, theme)
            // Nothing along the bar's foot.
            XCTAssertGreaterThan(try grey(600, 27), 0xB0, theme)
        }
    }

    /// The view at one pixel per point, as on a display without Retina.
    @MainActor private func picture(_ view: NSView) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width), pixelsHigh: Int(view.bounds.height), bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// Drawn for a look: RETROMAC_SNAPSHOT_DIR gets each size with and without a drag over it.
    @MainActor func testSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["RETROMAC_SNAPSHOT_DIR"] else { throw XCTSkip("no RETROMAC_SNAPSHOT_DIR") }
        try pin([safari, textEdit, calculator])
        for theme in ["Windows2000", "Windows98", "Windows95"] {
            for size in AppSettings.TaskbarSize.allCases {
                for dragging in [false, true] {
                    let view = try bar(theme, scale: size.rawValue)
                    if dragging, theme != "Windows95" {
                        let drag = Drag(program: "com.apple.Notes")
                        drag.draggingLocation = NSPoint(x: try tile(view, textEdit).maxX + 1, y: view.bounds.midY)
                        XCTAssertEqual(view.draggingEntered(drag), .copy)
                    }
                    view.startButtonPressed = dragging
                    let u = CGFloat(size.rawValue)
                    for (n, active) in [false, true].enumerated() {
                        let b = TaskButtonView(frame: view.onPixels(NSRect(x: 400 + CGFloat(n) * 163 * u, y: 2 * u, width: 160 * u, height: 22 * u)),
                                               title: "Windows - A long title for a window", icon: nil, style: .win98, isActive: active, maxIconSize: 20)
                        b.unit = u
                        view.addSubview(b)
                    }
                    let rep = try picture(view)
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(theme)-\(size.title)\(dragging ? "-drag" : "").png"))
                }
            }
        }
    }
}
