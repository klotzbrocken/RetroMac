import XCTest
@testable import RetroMac

final class MinimizeZoomTests: XCTestCase {
    private let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
    private let window = NSRect(x: 300, y: 200, width: 200, height: 300)   // top 500, right 500

    /// The still covers the window and the way to the Mac Dock's edge, never less.
    /// Without a Mac OS X dock an own window gets no tile: the caller minimises as before, and a
    /// click on another app's tile is not taken for one of ours.
    func testOwnWindowsGetATileOnlyOnAMacOSXDock() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
        XCTAssertFalse(MinimizeZoom.shared.minimizeOwn(w, bundleID: "com.apple.finder"))
        XCTAssertFalse(MinimizeZoom.shared.restoreOwn(CGWindowID(max(0, w.windowNumber))))
        XCTAssertFalse(MinimizeZoom.shared.restoreOwn(424242))
    }

    func testCoverReachesTheDockEdge() {
        XCTAssertEqual(MinimizeZoom.coverRect(window: window, screen: screen, dockEdge: "bottom"),
                       NSRect(x: 0, y: 0, width: 1000, height: 500))
        XCTAssertEqual(MinimizeZoom.coverRect(window: window, screen: screen, dockEdge: nil),
                       NSRect(x: 0, y: 0, width: 1000, height: 500))
        XCTAssertEqual(MinimizeZoom.coverRect(window: window, screen: screen, dockEdge: "left"),
                       NSRect(x: 0, y: 0, width: 500, height: 800))
        XCTAssertEqual(MinimizeZoom.coverRect(window: window, screen: screen, dockEdge: "right"),
                       NSRect(x: 300, y: 0, width: 700, height: 800))
        XCTAssertEqual(MinimizeZoom.coverRect(window: NSRect(x: 2000, y: 0, width: 10, height: 10), screen: screen, dockEdge: "bottom"),
                       screen)
    }

    /// The kept picture is half as wide and high.
    func testPictureIsHalved() throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let half = try XCTUnwrap(MinimizeZoom.halved(try XCTUnwrap(ctx.makeImage())))
        XCTAssertEqual(half.width, 200)
        XCTAssertEqual(half.height, 150)
    }
}
