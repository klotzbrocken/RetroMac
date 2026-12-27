import AppKit
import Carbon.HIToolbox

/// Mac OS 9 (authentic) has no Dock on screen, so a window minimised the macOS way shrinks
/// into a corner where nothing is. Under that theme a window leaves the Mac OS 9 way instead:
/// its picture, Platinum bar and all, zooms away to the top of the desktop and is gone.
///
/// The real minimise still has to happen, and the WindowServer plays it on the window itself
/// — the window shrinks in place towards the hidden Dock; the Dock draws nothing of its own.
/// So a still of everything under the window goes over it first, ordered just above it, and
/// hides the shrinking window until the app reports the minimise done. Windows above the
/// leaving one stay above the still, and the desktop under it stands for a third of a second.
///
/// ⌘M is taken over while the theme is on, so a minimise from the keyboard goes the same way.
final class MinimizeZoom {

    static let shared = MinimizeZoom()
    private init() {
        memory.setEventHandler { [weak self] in self?.pictures = [] }
        memory.activate()
        NotificationCenter.default.addObserver(self, selector: #selector(stop), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
    private let memory = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)

    /// Under the themes with the Control Strip, Mac OS 9 (authentic) and System 7.1, and under a
    /// Windows taskbar, where a window goes into its button. Copland and Rhapsody minimise the
    /// Mac's way: nothing shows how those builds took a window away.
    static var wanted: Bool {
        // With the Mac's own Dock in place its own minimise is the right one.
        guard let config = ThemeManager.shared.activeTheme?.config, !DockController.usesMacDock else { return false }
        return config.isControlStripModules || config.hasTaskButtons || intoDockIcon
            || config.chrome?.style == "kde"   // into the button on kwm's taskbar
            || config.chrome?.style == "gem"   // up into GEM's Desk menu, where the running programs are
    }

    /// Halloween: its fireballs stand in for the lights, so the Mac's own minimise would show the
    /// real lights on the shrinking window. The picture, fireballs and all, goes into the app's
    /// dock icon instead. Mac OS X 10.0, 10.4, 10.6 and 10.8 too: the Mac's own minimise aims at
    /// the hidden Mac Dock, whose icons sit elsewhere, and the window flew past the theme's dock.
    /// AmigaOS 4.1 too: iconify takes the window to its app's icon on the AmiDock.
    static var intoDockIcon: Bool {
        !XPAqua.isOn && !DockController.usesMacDock && [.fireLights, .aqua, .beTab, .snowLights, .amiga].contains(TitleBarOverlayController.style(for: RetroFrameTheme.key()))
    }

    /// Mac OS X up to 10.5, and from 10.6 on unless "Minimize windows into application icon"
    /// is on: a minimised window became a tile of its own beside the Trash and came back out of it.
    static var intoWindowTile: Bool {
        guard intoDockIcon, let g = MacDockGeneration.current else { return false }
        return g == .early || !AppSettings.shared.dockMinimizeIntoAppIcon
    }

    /// Windows XP, Vista and 7 shrank the whole window into its taskbar button; 95 to 2000
    /// flew the caption alone (IDANI_CAPTION), and only there may the bar go by itself.
    static var windowIntoButton: Bool {
        [.luna, .aero].contains(TitleBarOverlayController.style(for: RetroFrameTheme.key()))
    }

    static let duration: TimeInterval = 0.4
    /// Windows' caption flight to the taskbar: quick, as fast as a maximise feels.
    static let captionDuration: TimeInterval = 0.2

    /// The still over each window on its way: one per window, so a second minimise or a late
    /// answer for the first never takes away the other's. `id` tells this run from a later one.
    /// `back`: on its way back; `turned`: clicked again meanwhile, so it goes the other way next.
    private var covers: [CGWindowID: (panel: NSPanel, id: Int, back: Bool, turned: Bool)] = [:]
    private var nextCoverID = 0
    /// The pictures taken on the way into a dock icon, for the way back: macOS gives none of a
    /// minimised window. The last four only, each at half the display's resolution.
    private var pictures: [(wid: CGWindowID, image: CGImage)] = []
    /// Each window tile's picture, small. A window on its way in has its tile before the
    /// tracker sees it minimised, for three seconds at most; its app is kept for the corner icon.
    private(set) var thumbs: [CGWindowID: CGImage] = [:]
    private(set) var tileBundleIDs: [CGWindowID: String] = [:]
    private var arriving: [CGWindowID: Date] = [:]
    private var tileOrder: [CGWindowID] = []

    /// The window tiles, in the order the windows went: the minimised windows the tracker
    /// knows and the ones still on their way.
    func windowTiles() -> [CGWindowID] {
        guard Self.intoWindowTile else { return [] }
        let known = Set(MinimizedWindowTracker.shared.entries.filter { !$0.isAppLevel && $0.wid != 0 }.map(\.wid))
        arriving = arriving.filter { !known.contains($0.key) && Date().timeIntervalSince($0.value) < 3 }
        let all = known.union(arriving.keys).union(ownTiles.keys)
        tileOrder = tileOrder.filter(all.contains) + all.subtracting(tileOrder).sorted()
        thumbs = thumbs.filter { all.contains($0.key) }
        wantedBack.formIntersection(all)
        tileBundleIDs = tileBundleIDs.filter { all.contains($0.key) }
        return tileOrder
    }

    /// The window's tile, made now so the window has somewhere to fly; the dock grows for it.
    private func makeTile(_ wid: CGWindowID, bundleID: String, picture: NSImage) -> NSRect? {
        let side: CGFloat = 256, s = min(1, side / max(picture.size.width, picture.size.height))
        let size = NSSize(width: max(1, (picture.size.width * s).rounded()), height: max(1, (picture.size.height * s).rounded()))
        let small = NSImage(size: size, flipped: false) { picture.draw(in: $0); return true }
        thumbs[wid] = small.cgImage(forProposedRect: nil, context: nil, hints: nil)
        tileBundleIDs[wid] = bundleID
        arriving[wid] = Date()
        NotificationCenter.default.post(name: .minimizedWindowsChanged, object: nil)   // the dock rebuilds, at once
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) {
            NotificationCenter.default.post(name: .minimizedWindowsChanged, object: nil)   // a window that never went
        }
        return DockController.shared.itemScreenRect(bundleID: DockView.windowTileID(wid))
    }


    // MARK: Zoom away

    /// Put the still over the window and start the zoom. `windowBounds` is the window in
    /// Quartz coordinates (top-left origin), `bar` its bar panel, still on screen. Returns
    /// false when nothing could be photographed; the minimise then runs as macOS plays it.
    /// `target`: the taskbar button to fly into (screen coordinates); nil zooms to the top.
    /// `icon`: the dock icon the whole window shrinks into, evenly (Halloween).
    /// `tileOf`: the window's app, for a tile of its own (Mac OS X), which then is the target.
    func begin(wid: CGWindowID, windowBounds: CGRect, bar: NSPanel, barView: NSView, patch: NSPanel?, corner: NSPanel? = nil, target button: NSRect? = nil,
               icon: NSRect? = nil, tileOf bundleID: String? = nil) -> Bool {
        var icon = icon
        end(wid)
        // Reduce Motion: no flight of our own; macOS fades the window out itself.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(bar.frame) }) ?? NSScreen.main else { return false }
        // Windows XP · Aqua: the taskbar on another display, and the window just goes.
        if XPAqua.isOn, let icon, !screen.frame.intersects(icon) { return false }
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let windowFrame = NSRect(x: windowBounds.minX, y: primaryTop - windowBounds.maxY, width: windowBounds.width, height: windowBounds.height)
        let coverRect = Self.coverRect(window: windowFrame.union(bar.frame), screen: screen.frame,
                                       dockEdge: CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String)
        let coverQuartz = CGRect(x: coverRect.minX, y: primaryTop - coverRect.maxY, width: coverRect.width, height: coverRect.height)

        // The still: everything under the window, at the display's own resolution.
        // Not our own panels on the window (its bar, the patch, the band, the frame): the band
        // behind a square bar's corners lies under the window, and hiding it just before is not
        // seen in time; on the still it stood where the bar was until the window was gone.
        let ours = Set([bar, patch, corner].compactMap { $0.map { CGWindowID($0.windowNumber) } } + [WindowBorderController.shared.borderWindowID(for: wid) ?? 0])
        var under = ((CGWindowListCopyWindowInfo(.optionOnScreenBelowWindow, wid) as? [[String: Any]]) ?? [])
            .compactMap { $0[kCGWindowNumber as String] as? CGWindowID }.filter { !ours.contains($0) }
            .map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let list = CFArrayCreate(nil, &under, under.count, nil),
              let belowCG = CGImage(windowListFromArrayScreenBounds: coverQuartz, windowArray: list, imageOption: [.bestResolution]) else { return false }
        // Into a taskbar button before XP only the bar flies: no picture of the window is needed.
        let captionOnly = button != nil && !Self.windowIntoButton
        var shotCG: CGImage?
        if !captionOnly {
            guard let shot = CGWindowListCreateImage(.null, .optionIncludingWindow, wid, [.boundsIgnoreFraming, .bestResolution]),
                  shot.width > 1, shot.height > 1 else { return false }
            shotCG = shot
            if icon != nil {
                pictures.removeAll { $0.wid == wid }
                pictures.append((wid, Self.halved(shot) ?? shot))
                if pictures.count > 4 { pictures.removeFirst() }
            }
        }

        // The picture that zooms: the window with its bar on top, as they stood. Into a
        // taskbar button only the bar goes up to Windows 2000, which animated the caption alone.
        let union = captionOnly ? bar.frame : windowFrame.union(bar.frame)
        let picture = NSImage(size: union.size)
        picture.lockFocus()
        if let shotCG { NSImage(cgImage: shotCG, size: windowFrame.size).draw(in: NSRect(origin: NSPoint(x: windowFrame.minX - union.minX, y: windowFrame.minY - union.minY), size: windowFrame.size)) }
        if let barLayer = barView.layer, !(barLayer.sublayers ?? []).isEmpty {
            // Layers of its own (the fireballs) are no part of what the view draws: render them.
            let scale = bar.backingScaleFactor
            if let ctx = CGContext(data: nil, width: Int(barView.bounds.width * scale), height: Int(barView.bounds.height * scale),
                                   bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.scaleBy(x: scale, y: scale)
                if barView.isFlipped { ctx.translateBy(x: 0, y: barView.bounds.height); ctx.scaleBy(x: 1, y: -1) }
                (barLayer.presentation() ?? barLayer).render(in: ctx)
                if let cg = ctx.makeImage() {
                    NSImage(cgImage: cg, size: barView.bounds.size)
                        .draw(in: NSRect(origin: NSPoint(x: bar.frame.minX - union.minX, y: bar.frame.minY - union.minY), size: bar.frame.size))
                }
            }
        } else if let rep = barView.bitmapImageRepForCachingDisplay(in: barView.bounds) {
            barView.cacheDisplay(in: barView.bounds, to: rep)
            let barImage = NSImage(size: barView.bounds.size); barImage.addRepresentation(rep)
            barImage.draw(in: NSRect(origin: NSPoint(x: bar.frame.minX - union.minX, y: bar.frame.minY - union.minY), size: bar.frame.size))
        }
        // The patch over the window's own traffic lights goes on the picture too, or the
        // lights would show up on it the moment it starts to move.
        if let patch, let patchView = patch.contentView, let rep = patchView.bitmapImageRepForCachingDisplay(in: patchView.bounds) {
            patchView.cacheDisplay(in: patchView.bounds, to: rep)
            let patchImage = NSImage(size: patchView.bounds.size); patchImage.addRepresentation(rep)
            patchImage.draw(in: NSRect(origin: NSPoint(x: patch.frame.minX - union.minX, y: patch.frame.minY - union.minY), size: patch.frame.size))
        }
        picture.unlockFocus()
        // Into the window's own tile: at the picture there, its shape, wherever the tile goes.
        var aim: () -> NSRect? = { icon }
        if let bundleID, Self.intoWindowTile, let tile = makeTile(wid, bundleID: bundleID, picture: picture) {
            let fit = { DockView.thumbRect(union.size, in: $0) }
            icon = fit(tile)
            var last = fit(tile)
            aim = { last = DockController.shared.itemScreenRect(bundleID: DockView.windowTileID(wid)).map(fit) ?? last; return last }
        }

        let coverPanel = Self.panel(frame: coverRect)
        let coverView = NSImageView(frame: NSRect(origin: .zero, size: coverRect.size))
        coverView.imageScaling = .scaleAxesIndependently
        coverView.image = NSImage(cgImage: belowCG, size: coverRect.size)
        coverPanel.contentView = coverView
        coverPanel.order(.above, relativeTo: Int(wid))
        let id = putCover(coverPanel, for: wid)

        let zoomPanel = Self.panel(frame: screen.frame)
        let host = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        host.wantsLayer = true
        let layer = CALayer()
        layer.contents = picture.cgImage(forProposedRect: nil, context: nil, hints: nil)
        layer.contentsGravity = .resize
        layer.frame = NSRect(x: union.minX - screen.frame.minX, y: union.minY - screen.frame.minY, width: union.width, height: union.height)
        // Mac OS X: the genie, unless Reduce Motion is on.
        let local = { (r: NSRect) in r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
        let edge = Genie.edge
        let strips = button == nil && Genie.wanted && edge != nil ? icon.flatMap { tile in
            (layer.contents as! CGImage?).map { Genie.layers($0, window: local(union), tile: local(tile), edge: edge!, reverse: false) }
        } ?? [] : []
        if strips.isEmpty { host.layer?.addSublayer(layer) } else { strips.forEach { host.layer?.addSublayer($0) } }
        zoomPanel.contentView = host
        zoomPanel.order(.above, relativeTo: coverPanel.windowNumber)
        // Both on screen now, not at the end of this run-loop turn: the bar goes right after
        // this, and a frame with the bar gone and the still not yet up shows the window's own
        // title bar.
        coverPanel.display(); zoomPanel.display()
        CATransaction.flush()

        // Away to the top of the desktop, under the menu bar, shrinking to nothing: a solid
        // picture, not the hollow zoom rectangles Mac OS drew then. Under Windows, into the
        // window's taskbar button, shrinking to its size.
        // Halloween: the whole window, evenly, into its app's dock icon.
        if let tile = icon, let edge, !strips.isEmpty {
            Genie.animate(strips, on: zoomPanel.screen, window: local(union), tile: { local(aim() ?? tile) }, edge: edge, reverse: false) { zoomPanel.orderOut(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.gaveUp(wid, id) }
            return true
        }
        let into = button ?? icon
        let target = into.map { CGPoint(x: $0.midX - screen.frame.minX, y: $0.midY - screen.frame.minY) }
            ?? CGPoint(x: screen.frame.midX - screen.frame.minX, y: screen.visibleFrame.maxY - screen.frame.minY - 12)
        let endScale = button.map { CATransform3DMakeScale($0.width / union.width, $0.height / union.height, 1) }
            ?? icon.map { let s = min($0.width / union.width, $0.height / union.height); return CATransform3DMakeScale(s, s, 1) }
            ?? CATransform3DMakeScale(0.02, 0.02, 1)
        CATransaction.begin()
        CATransaction.setAnimationDuration(button == nil ? Self.duration : Self.captionDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: button == nil ? .easeIn : .easeInEaseOut))
        CATransaction.setCompletionBlock { zoomPanel.orderOut(nil) }
        let move = CABasicAnimation(keyPath: "position"); move.fromValue = layer.position; move.toValue = target
        let shrink = CABasicAnimation(keyPath: "transform"); shrink.fromValue = CATransform3DIdentity; shrink.toValue = endScale
        for a in [move, shrink] { a.isRemovedOnCompletion = false; a.fillMode = .forwards; layer.add(a, forKey: a.keyPath) }
        CATransaction.commit()

        // Never longer than the minimise could take: a window that ignores the request must
        // not leave the desktop frozen under a still.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.gaveUp(wid, id) }
        return true
    }

    /// What the still must hide: the window and the way from it to the hidden Mac Dock, along
    /// which the WindowServer's own minimise shrinks it, across the screen's full width or height.
    static func coverRect(window: NSRect, screen: NSRect, dockEdge: String?) -> NSRect {
        let w = window.intersection(screen)
        guard !w.isEmpty else { return screen }
        switch dockEdge {
        case "left":  return NSRect(x: screen.minX, y: screen.minY, width: w.maxX - screen.minX, height: screen.height)
        case "right": return NSRect(x: w.minX, y: screen.minY, width: screen.maxX - w.minX, height: screen.height)
        default:      return NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: w.maxY - screen.minY)
        }
    }

    // MARK: Back out of the icon

    /// The Mac OS X themes: a minimised window comes back out of its app's icon on the theme's
    /// dock, not out of the hidden Mac Dock, where macOS plays its own way back. A still of the
    /// screen hides that, above the windows and under the dock, while the window's picture
    /// grows from the icon to its place. `perform` un-minimises the window; it always runs,
    /// at once, with the animation or without.
    func restore(_ window: AXUIElement, bundleID: String, perform: () -> Void) {
        guard let started = beginRestore(window, bundleID: bundleID) else { perform(); return }
        perform()
        started()
    }

    private func beginRestore(_ window: AXUIElement, bundleID: String) -> (() -> Void)? {
        guard Self.intoDockIcon || XPAqua.isOn, Self.wanted, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        func fail(_ why: String) -> (() -> Void)? { print("[Minimize] \(bundleID) back the Mac's way: \(why)"); return nil }
        guard let getWindow = axUIElementGetWindow else { return fail("no window id") }
        var wid: CGWindowID = 0
        var pRef: CFTypeRef?, sRef: CFTypeRef?
        var origin = CGPoint.zero, size = CGSize.zero
        guard getWindow(window, &wid) == .success else { return fail("no window id") }
        // Out of the window's own tile where it has one, else out of its app's icon.
        let tileRect = DockController.shared.itemScreenRect(bundleID: DockView.windowTileID(wid))
        let button = XPAqua.isOn ? DockController.shared.taskButtonScreenRect(for: window) : nil
        guard let iconRect = tileRect ?? button ?? DockController.shared.itemScreenRect(bundleID: bundleID) else { return fail("no dock icon") }
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &pRef) == .success, let pRef,
              AXValueGetValue(pRef as! AXValue, .cgPoint, &origin),
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sRef) == .success, let sRef,
              AXValueGetValue(sRef as! AXValue, .cgSize, &size), size.width > 1, size.height > 1 else { return fail("no window frame") }
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        let windowFrame = NSRect(x: origin.x, y: primaryTop - origin.y - size.height, width: size.width, height: size.height)
        // Out of the picture on the window's tile, as it stands there; out of an app icon whole.
        let icon = tileRect.map { DockView.thumbRect(size, in: $0) } ?? iconRect
        // The picture kept from the minimise first; a fresh one of the minimised window only
        // when there is none, as taking it costs time before anything moves.
        func live() -> CGImage? {
            CGWindowListCreateImage(.null, .optionIncludingWindow, wid, [.boundsIgnoreFraming, .bestResolution])
                .flatMap { $0.width > 1 && $0.height > 1 ? $0 : nil }
        }
        let kept = pictures.first { $0.wid == wid }?.image
        pictures.removeAll { $0.wid == wid }
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(windowFrame) }) ?? NSScreen.main else { return fail("no screen") }
        if let button, !screen.frame.intersects(button) { return nil }
        guard let shotCG = kept ?? live() ?? thumbs[wid] else { return fail("no picture of the window") }
        end(wid)
        let coverRect = Self.coverRect(window: windowFrame, screen: screen.frame,
                                       dockEdge: CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String)
        let coverQuartz = CGRect(x: coverRect.minX, y: primaryTop - coverRect.maxY, width: coverRect.width, height: coverRect.height)
        guard let stillCG = CGWindowListCreateImage(coverQuartz, .optionOnScreenOnly, kCGNullWindowID, [.bestResolution]) else { return fail("no still") }

        // Above every window, under the dock (and the menu bar), so both stay live.
        let coverPanel = Self.panel(frame: coverRect)
        coverPanel.level = .floating
        let coverView = NSImageView(frame: NSRect(origin: .zero, size: coverRect.size))
        coverView.imageScaling = .scaleAxesIndependently
        coverView.image = NSImage(cgImage: stillCG, size: coverRect.size)
        coverPanel.contentView = coverView
        coverPanel.orderFrontRegardless()
        let id = putCover(coverPanel, for: wid, back: true)

        let zoomPanel = Self.panel(frame: screen.frame)
        zoomPanel.level = .floating
        let host = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        host.wantsLayer = true
        let layer = CALayer()
        layer.contents = shotCG
        layer.contentsGravity = .resize
        layer.frame = NSRect(x: windowFrame.minX - screen.frame.minX, y: windowFrame.minY - screen.frame.minY,
                             width: windowFrame.width, height: windowFrame.height)
        let s = min(icon.width / windowFrame.width, icon.height / windowFrame.height)
        let from = CGPoint(x: icon.midX - screen.frame.minX, y: icon.midY - screen.frame.minY)
        layer.position = from
        layer.transform = CATransform3DMakeScale(s, s, 1)
        let local = { (r: NSRect) in r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
        let edge = Genie.edge
        let strips = Genie.wanted && edge != nil ? Genie.layers(shotCG, window: local(windowFrame), tile: local(icon), edge: edge!, reverse: true) : []
        if strips.isEmpty { host.layer?.addSublayer(layer) } else { strips.forEach { host.layer?.addSublayer($0) } }
        zoomPanel.contentView = host
        zoomPanel.order(.above, relativeTo: coverPanel.windowNumber)
        coverPanel.display(); zoomPanel.display()
        CATransaction.flush()

        let frame = CGRect(origin: origin, size: size)
        return { [weak self] in
            if let edge, !strips.isEmpty {
                Genie.animate(strips, on: zoomPanel.screen, window: local(windowFrame), tile: { local(icon) }, edge: edge, reverse: true) { [weak self] in
                    self?.endWhenShown(wid, id: id, zoomPanel: zoomPanel, at: frame)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    zoomPanel.orderOut(nil)
                    self?.end(wid, ifStill: id)
                }
                return
            }
            let to = CGPoint(x: windowFrame.midX - screen.frame.minX, y: windowFrame.midY - screen.frame.minY)
            CATransaction.begin()
            CATransaction.setAnimationDuration(Self.duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            CATransaction.setCompletionBlock { [weak self] in self?.endWhenShown(wid, id: id, zoomPanel: zoomPanel, at: frame) }
            let move = CABasicAnimation(keyPath: "position"); move.fromValue = from; move.toValue = to
            let grow = CABasicAnimation(keyPath: "transform"); grow.fromValue = layer.transform; grow.toValue = CATransform3DIdentity
            layer.position = to; layer.transform = CATransform3DIdentity
            layer.add(move, forKey: "position"); layer.add(grow, forKey: "transform")
            CATransaction.commit()
            // Never longer than the way back could take: an app that keeps the window minimised
            // must not leave the screen frozen under a still.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                zoomPanel.orderOut(nil)
                self?.end(wid, ifStill: id)
            }
        }
    }

    /// `image` at half its width and height: a quarter of the memory.
    static func halved(_ image: CGImage) -> CGImage? {
        let w = max(1, image.width / 2), h = max(1, image.height / 2)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// The picture has arrived: the still and the picture go as soon as macOS's own way back
    /// under the still has ended, which shows as the window on screen at its own frame
    /// (`frame`, screen coordinates from the top), as macOS reports the bounds it draws the
    /// window at during that animation (Lastenheft 58, G58-03). A window the app put elsewhere
    /// meanwhile is left to the time limit `beginRestore` set.
    private func endWhenShown(_ wid: CGWindowID, id: Int, zoomPanel: NSPanel, at frame: CGRect) {
        guard covers[wid]?.id == id else { zoomPanel.orderOut(nil); return }
        let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, wid) as? [[String: Any]])?.first
        let bounds = (info?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
        guard (info?[kCGWindowIsOnscreen as String] as? Bool) == true, let bounds, Self.landed(bounds, at: frame) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in
                self?.endWhenShown(wid, id: id, zoomPanel: zoomPanel, at: frame)
            }
            return
        }
        end(wid); zoomPanel.orderOut(nil)
    }

    /// The window stands at its frame, give or take a point of rounding.
    static func landed(_ bounds: CGRect, at frame: CGRect) -> Bool {
        abs(bounds.minX - frame.minX) <= 1 && abs(bounds.minY - frame.minY) <= 1
            && abs(bounds.width - frame.width) <= 1 && abs(bounds.height - frame.height) <= 1
    }

    /// The app answered the minimise. Some answer at once, before the WindowServer's own
    /// minimise has run, which then showed beside our own: the still stays until the window is
    /// off the screen (or the limit `begin` set is up).
    /// The run whose still is over `wid` now.
    func run(of wid: CGWindowID) -> Int? { covers[wid]?.id }

    func endWhenGone(_ wid: CGWindowID, run id: Int) {
        func check() {
            guard covers[wid]?.id == id else { return }
            let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, wid) as? [[String: Any]]
            if (info?.first?[kCGWindowIsOnscreen as String] as? Bool) != true { end(wid); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check() }
        }
        check()
    }

    /// `wid`'s minimise or way back is done, refused or given up: its still goes.
    func end(_ wid: CGWindowID) {
        guard let c = covers.removeValue(forKey: wid) else { return }
        c.panel.orderOut(nil)
        if c.turned { Genie.afterLanding { MinimizedWindowTracker.shared.turnBack(wid, minimize: c.back) } }
    }

    /// Windows XP · Aqua: a click on the button of a window still on its way. The flight ends as
    /// it began, and what was wanted last happens after it. False when nothing is flying.
    func clickedInFlight(_ wid: CGWindowID) -> Bool {
        guard XPAqua.isOn, covers[wid] != nil else { return false }
        covers[wid]!.turned.toggle()
        return true
    }

    /// The theme goes or a display does: nothing of ours stays on screen.
    @objc func stop() {
        pictures = []
        for wid in covers.keys { covers[wid]!.turned = false; end(wid) }
        ownFlights.values.forEach { $0.finish() }
        ownTiles.values.forEach { $0.orderFront(nil) }   // no tile left to bring them back from
        ownTiles = [:]
        Genie.land()
    }

    // MARK: RetroMac's own windows on a Mac OS X dock

    /// The Finder's and the folders' windows: the Mac Dock they would minimise into is hidden,
    /// so each gets a window tile beside the Trash, as other apps' windows do, and comes back from it.
    private var ownTiles: [CGWindowID: NSWindow] = [:]

    /// False where windows do not become tiles (another theme, no dock): the caller minimises as before.
    func minimizeOwn(_ w: NSWindow, bundleID: String) -> Bool {
        let wid = Self.id(w)
        if ownTiles[wid] != nil, flies(w) { return true }   // on its way
        guard Self.intoWindowTile, AppSettings.shared.dockEnabled, wid != 0, w.isVisible,
              let shot = CGWindowListCreateImage(.null, .optionIncludingWindow, wid, [.boundsIgnoreFraming, .bestResolution]), shot.width > 1 else { return false }
        ownTiles[wid] = w
        _ = ownReturn
        let tile = makeTile(wid, bundleID: bundleID, picture: NSImage(cgImage: shot, size: w.frame.size))
        fly(w, out: true, to: tile) { out in if out { w.orderOut(nil) } }
        return true
    }

    /// A click on an own window's tile: the window flies back out of it. False for another app's tile.
    func restoreOwn(_ wid: CGWindowID) -> Bool {
        guard let w = ownTiles.removeValue(forKey: wid) else { return false }
        let tile = DockController.shared.itemScreenRect(bundleID: DockView.windowTileID(wid))
        fly(w, out: false, to: tile) { out in
            guard !out else { return }
            NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(name: .minimizedWindowsChanged, object: nil)
        }
        return true
    }

    private lazy var ownReturn = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] n in
        if let w = n.object as? NSWindow { self?.dropOwn(w) }
    }

    /// The window was opened again from elsewhere (its desktop icon, RetroMac's menu): its tile goes.
    func dropOwn(_ w: NSWindow) {
        guard ownTiles.removeValue(forKey: Self.id(w)) != nil else { return }
        NotificationCenter.default.post(name: .minimizedWindowsChanged, object: nil)
    }

    // MARK: RetroMac's own windows, under Windows XP · Aqua

    private struct OwnFlight { let panel: NSPanel; var wantOut: Bool; let finish: () -> Void }
    private var ownFlights: [CGWindowID: OwnFlight] = [:]

    func flies(_ window: NSWindow) -> Bool { ownFlights[Self.id(window)] != nil }
    private static func id(_ window: NSWindow) -> CGWindowID { CGWindowID(max(0, window.windowNumber)) }
    /// The window has closed: no picture of it stays.
    func forget(_ window: NSWindow?) { if let window { pictures.removeAll { $0.wid == Self.id(window) } } }

    /// Into its taskbar button (`out`) or back. `change` orders the window out or in: once for a
    /// call, at once where there is nothing to fly with (another theme, Reduce Motion, no button,
    /// another display, no picture). Asked again on the way, the last wish counts after landing.
    /// `target`: a Mac OS X dock's window tile instead of the taskbar button.
    func fly(_ window: NSWindow, out: Bool, to target: NSRect? = nil, change: @escaping (_ out: Bool) -> Void) {
        if DockController.usesMacDock {   // no button of ours: into the Mac's Dock, and back out of it
            if out { window.styleMask.insert(.miniaturizable); window.miniaturize(nil) } else { window.deminiaturize(nil); change(false) }
            return
        }
        let wid = Self.id(window)
        if ownFlights[wid] != nil { ownFlights[wid]!.wantOut = out; return }
        guard XPAqua.isOn || target != nil, wid != 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window.isVisible == out, let edge = Genie.edge,
              let button = target ?? DockController.shared.taskButtonScreenRect(forOwn: window),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(window.frame) }), screen.frame.intersects(button) else { change(out); return }
        if out {
            pictures.removeAll { $0.wid == wid }
            if let shot = CGWindowListCreateImage(.null, .optionIncludingWindow, wid, [.boundsIgnoreFraming, .bestResolution]), shot.width > 1 {
                pictures.append((wid, Self.halved(shot) ?? shot))
                if pictures.count > 4 { pictures.removeFirst() }
            }
        }
        guard let picture = pictures.first(where: { $0.wid == wid })?.image else { change(out); return }
        if !out { pictures.removeAll { $0.wid == wid } }
        let local = { (r: NSRect) in r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
        let strips = Genie.layers(picture, window: local(window.frame), tile: local(button), edge: edge, reverse: !out)
        let panel = Self.panel(frame: screen.frame)
        panel.level = min(window.level, .floating)   // under the taskbar, which stands in front of it
        let host = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        host.wantsLayer = true
        strips.forEach { host.layer?.addSublayer($0) }
        panel.contentView = host
        if out { panel.order(.above, relativeTo: Int(wid)) } else { panel.orderFrontRegardless() }
        panel.display()
        CATransaction.flush()
        let finish = { [weak self] in
            guard let self, let flight = ownFlights[wid], flight.panel === panel else { return }
            ownFlights[wid] = nil
            if !out { change(false) }
            panel.orderOut(nil)
            if flight.wantOut != out { fly(window, out: flight.wantOut, to: target, change: change) }
        }
        ownFlights[wid] = OwnFlight(panel: panel, wantOut: out, finish: finish)
        if out { change(true) }
        Genie.animate(strips, on: screen, window: local(window.frame), tile: { local(button) }, edge: edge, reverse: !out, completion: finish)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: finish)   // a display that stopped ticking
    }

    /// The minimise's time is up with its still still standing: the still goes, and a window
    /// still on screen refused, so the tile made for it goes at once, not three seconds on.
    private func gaveUp(_ wid: CGWindowID, _ id: Int) {
        guard covers[wid]?.id == id else { return }
        end(wid)
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, wid) as? [[String: Any]]
        guard (info?.first?[kCGWindowIsOnscreen as String] as? Bool) == true, arriving.removeValue(forKey: wid) != nil else { return }
        wantedBack.remove(wid)
        NotificationCenter.default.post(name: .minimizedWindowsChanged, object: nil)
    }

    /// Tiles clicked before macOS had reported their window minimised: brought back, once,
    /// as soon as it has (Lastenheft 57, G04).
    private var wantedBack = Set<CGWindowID>()
    func wantBack(_ wid: CGWindowID) { if arriving[wid] != nil { wantedBack.insert(wid) } }
    func takeWantedBack(_ ready: (CGWindowID) -> Bool) -> [CGWindowID] {
        let now = wantedBack.filter(ready)
        wantedBack.subtract(now)
        return now.sorted()
    }

    /// Only if the still over `wid` is still the one of run `id`, not a later run's.
    private func end(_ wid: CGWindowID, ifStill id: Int) {
        if covers[wid]?.id == id { end(wid) }
    }

    private func putCover(_ panel: NSPanel, for wid: CGWindowID, back: Bool = false) -> Int {
        end(wid)
        nextCoverID += 1
        covers[wid] = (panel, nextCoverID, back, false)
        return nextCoverID
    }

    private static func panel(frame: NSRect) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.setAccessibilityElement(false)   // drawing only: no "new window" for VoiceOver
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.collectionBehavior = [.ignoresCycle, .fullScreenAuxiliary, .stationary]
        return p
    }

    // MARK: ⌘M

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onCommandM: (() -> Void)?

    /// Take ⌘M while the theme is on (and let it go when it is not).
    func setHotKey(_ on: Bool) {
        if on, hotKey == nil {
            if handler == nil {
                var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
                InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                    var id = EventHotKeyID()
                    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &id)
                    guard id.signature == MinimizeZoom.signature else { return OSStatus(eventNotHandledErr) }
                    DispatchQueue.main.async { MinimizeZoom.shared.onCommandM?() }
                    return noErr
                }, 1, &spec, nil, &handler)
            }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: 1)
            if RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(cmdKey), id, GetApplicationEventTarget(), 0, &ref) == noErr { hotKey = ref }
        } else if !on, let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
    }
    private static let signature = OSType(0x524D5A4D)   // "RMZM"
}
