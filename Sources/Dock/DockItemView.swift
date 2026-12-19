import AppKit

final class DockItemView: NSView {
    let bundleID: String
    private var iconImageView: NSImageView!
    private(set) var reflectionLayer: CALayer?
    /// How much of the picture's height is transparent at its bottom (a folder's is about 13 %).
    /// The reflection starts where the picture does, not at the edge of the image file.
    private var bottomPad: CGFloat = 0
    /// How far above the dock's bottom the reflection must stop: Mountain Lion's front face.
    private var reflectionFloor: CGFloat = 0
    private var trackingArea: NSTrackingArea?
    private var isHovered = false
    private var indicatorLayer: CALayer?
    private var badgeLayer: CALayer?
    private var badge: (text: String, style: DockBadges.Style)?
    // Indicator layout params, kept so the dot can be re-centred whenever the item is
    // resized (magnification grows the frame; a one-shot position drifts off-centre).
    private var indicatorSize: CGFloat = 0
    private var indicatorOffset: CGFloat = 0
    private var indicatorVertical = false
    private var indicatorOnRight = false
    // Actual layer dimensions (differ from indicatorSize for the oval "glow" style), so
    // magnification re-centering keeps any indicator shape correct.
    private var indicatorW: CGFloat = 0
    private var indicatorH: CGFloat = 0
    private var indicatorYOrigin: CGFloat = 0
    private var previewTimer: Timer?
    private var holdTimer: Timer?
    /// Dragging a pin off a Mac OS X dock (Audit 45, point 5): since when it has been off.
    private var offDockSince: CFTimeInterval?
    private var didLongPress = false
    /// A press on a pinned item that may still become a drag along the dock: the click waits
    /// for the mouse-up, the way the Mac's Dock launches on release.
    private var pressPoint: NSPoint?
    private var clickPending = false
    /// Pinned items (apps and folders in the dock's list) can be dragged to another place.
    private var isPinned: Bool { AppManager.shared.apps.contains { $0.bundleID == bundleID } }

    var onLeftClick: ((String) -> Void)?
    var onRightClick: ((String, NSPoint) -> Void)?
    /// Holding this icon shows that app's windows, the way 10.6 did. Only armed while the theme
    /// that had the gesture is active — which is checked when the press happens, not when the
    /// tile is built, because the dock outlives a theme switch.
    var onLongPress: ((String) -> Void)?
    private var holdArmed: Bool { onLongPress != nil && MacDockGeneration.current != nil }   // every Mac OS X dock holds
    var magnificationEnabled = false

    init(bundleID: String, frame: NSRect) {
        self.bundleID = bundleID
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        setupIcon()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // VoiceOver: each item is a button named after its app (or folder, or the Trash).
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { tooltipText() }
    override func accessibilityPerformPress() -> Bool { onLeftClick?(bundleID); return true }
    override func accessibilityPerformShowMenu() -> Bool {
        guard let window else { return false }
        onRightClick?(bundleID, window.convertPoint(toScreen: convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)))
        return true
    }

    private func setupIcon() {
        iconImageView = NSImageView(frame: bounds.insetBy(dx: 2, dy: 2))
        iconImageView.setAccessibilityElement(false)   // the item speaks for it
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        iconImageView.autoresizingMask = [.width, .height]
        addSubview(iconImageView)
    }

    /// The Mac OS X badge at the icon's top right, overhanging it a little as the Dock's did.
    /// Nil takes it away.
    func setBadge(_ text: String?, style: DockBadges.Style?) {
        badgeLayer?.removeFromSuperlayer(); badgeLayer = nil; badge = nil
        guard let text, let style, style != .win7 else { return }
        badge = (text, style)
        let h = max(12, iconImageView.frame.height * 0.36)
        let img = DockBadgeArt.macBadge(text, style: style, height: h)
        let l = CALayer()
        l.contents = img
        l.contentsScale = window?.backingScaleFactor ?? 2
        l.zPosition = 5
        layer?.addSublayer(l)
        badgeLayer = l
        layoutBadge()
    }

    private func layoutBadge() {
        guard let l = badgeLayer, let img = l.contents as? NSImage else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let icon = iconImageView.frame
        l.frame = CGRect(x: icon.maxX - img.size.width + img.size.height * 0.2,
                         y: icon.maxY - img.size.height + img.size.height * 0.15,
                         width: img.size.width, height: img.size.height)
        CATransaction.commit()
    }

    func updateIcon(_ image: NSImage) {
        iconImageView.image = image
        bottomPad = Self.bottomPadding(image)
        updateGround()
        // A new picture (the Trash filling up) gets a new reflection too, not the old one's.
        reflectionLayer?.sublayers?.first?.contents = Self.mirrored(image, size: iconImageView.frame.size)
        layoutReflection()
    }

    /// A dark icon would lose its outline on a dark dock: it gets a soft light behind it. The
    /// picture itself keeps its colours.
    private func updateGround() {
        guard let dark = AquaDark.current, let image = iconImageView.image, Self.hasDarkOutline(image) else { iconImageView.shadow = nil; return }
        let glow = NSShadow()
        glow.shadowColor = dark.color(\.text, 0.7); glow.shadowBlurRadius = 3; glow.shadowOffset = .zero
        iconImageView.wantsLayer = true
        iconImageView.shadow = glow
    }

    /// Whether the picture's outermost pixels are dark on average (measured at 32 px).
    static func hasDarkOutline(_ image: NSImage) -> Bool {
        let n = 32
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32),
              let data = rep.bitmapData else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        func solid(_ x: Int, _ y: Int) -> Bool { (0..<n).contains(x) && (0..<n).contains(y) && data[(y * n + x) * 4 + 3] > 200 }
        var sum = 0, count = 0
        for y in 0..<n {
            for x in 0..<n where solid(x, y) && !(solid(x - 1, y) && solid(x + 1, y) && solid(x, y - 1) && solid(x, y + 1)) {
                let p = (y * n + x) * 4
                sum += (Int(data[p]) * 2 + Int(data[p + 1]) * 7 + Int(data[p + 2])) / 10
                count += 1
            }
        }
        return count > 0 && sum / count < 70
    }

    /// A file held over this app's icon that the app can open: the icon darkens, as Mac OS X's
    /// did for a drop target (Audit 45, point 4).
    private var dropShade: CALayer?
    func setDropTarget(_ on: Bool) {
        guard on != (dropShade != nil) else { return }
        guard on else { dropShade?.removeFromSuperlayer(); dropShade = nil; return }
        iconImageView.wantsLayer = true
        guard let layer = iconImageView.layer, let image = iconImageView.image else { return }
        let shade = CALayer()
        shade.frame = layer.bounds
        shade.backgroundColor = NSColor(white: 0, alpha: 0.4).cgColor
        let mask = CALayer()
        mask.frame = layer.bounds
        mask.contents = image
        mask.contentsGravity = .resizeAspect
        shade.mask = mask
        layer.addSublayer(shade)
        dropShade = shade
    }

    /// The transparent rows under the picture, as a fraction of its height (measured at 64 px).
    static func bottomPadding(_ image: NSImage) -> CGFloat {
        let n = 64
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: n * 4, bitsPerPixel: 32),
              let data = rep.bitmapData else { return 0 }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        // The bitmap's rows run top-down: count empty rows up from the last one.
        for row in stride(from: n - 1, through: 0, by: -1) {
            if (0..<n).contains(where: { data[(row * n + $0) * 4 + 3] > 20 }) { return CGFloat(n - 1 - row) / CGFloat(n) }
        }
        return 0
    }

    /// The whole icon upside down. It is drawn when the layer needs it, at the size and
    /// resolution the layer has then, so a magnified icon's reflection is as sharp as the icon.
    private static func mirrored(_ image: NSImage, size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: 0, y: rect.height)
            ctx.scaleBy(x: 1, y: -1)
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
    }


    func updateTheme(_ theme: DockThemeConfig) {
        if theme.isPixelated {
            iconImageView.layer?.magnificationFilter = .nearest
            iconImageView.layer?.minificationFilter = .nearest
        } else {
            iconImageView.layer?.magnificationFilter = .linear
            iconImageView.layer?.minificationFilter = .linear
        }
        updateReflection(theme: theme)
        updateGround()
    }

    private func updateReflection(theme: DockThemeConfig) {
        reflectionLayer?.removeFromSuperlayer()
        reflectionLayer = nil

        // Vertical docks (left/right) drop the 3D floor entirely — no reflection.
        guard theme.icon.reflectionEnabled, !theme.isVertical,
              let image = iconImageView.image else { return }
        reflectionFloor = theme.hasFrostedShelf ? DockView.frostedFrontHeight : 0

        let mirror = CALayer()
        mirror.contents = Self.mirrored(image, size: iconImageView.frame.size)
        // Shows the strip of the mirror image that lies right under the icon, fading downwards.
        let strip = CALayer()
        strip.masksToBounds = true
        strip.opacity = MavericksLook.isActive ? MavericksLook.reflectionOpacity : Float(theme.icon.reflectionOpacity)
        strip.addSublayer(mirror)
        let fade = CAGradientLayer()
        // The unit space of a layer starts at the BOTTOM on the Mac: 1 is the edge under the icon.
        if theme.has3DShelf && !theme.hasFrostedShelf {
            // Snow Leopard: a soft start under the icon and a long eased tail, not a straight ramp.
            fade.colors = [0.75, 0.55, 0.3, 0.12, 0].map { NSColor.white.withAlphaComponent($0).cgColor }
            fade.locations = [0, 0.2, 0.5, 0.78, 1]
        } else {
            fade.colors = [NSColor.white.cgColor, NSColor.clear.cgColor]
        }
        fade.startPoint = CGPoint(x: 0.5, y: 1)
        fade.endPoint = CGPoint(x: 0.5, y: 0)
        strip.mask = fade

        layer?.insertSublayer(strip, at: 0)
        reflectionLayer = strip
        layoutReflection()
    }

    /// The reflection follows the icon: mirrored at the picture's visible bottom edge, as wide as
    /// it, as far down as 45 % of the picture's height, but never past the bottom of the dock, so
    /// the fade ends on the shelf instead of being cut off by the screen edge. Called again
    /// whenever magnification resizes the item.
    private func layoutReflection() {
        guard let strip = reflectionLayer, let mirror = strip.sublayers?.first else { return }
        let icon = iconImageView.frame
        let pad = icon.height * bottomPad
        let floor = icon.minY + pad                     // where the picture stands
        let room = superview == nil ? icon.height : frame.minY + floor - reflectionFloor   // down to the dock's floor
        let share: CGFloat = AquaDark.current == nil ? 0.45 : 0.28   // on dark glass it fades sooner
        let height = max(0, min((icon.height - pad) * share, room))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.frame = CGRect(x: icon.minX, y: floor - height, width: icon.width, height: height)
        strip.mask?.frame = strip.bounds
        mirror.frame = CGRect(x: 0, y: height - icon.height + pad, width: icon.width, height: icon.height)
        CATransaction.commit()
    }

    func setRunningIndicator(visible: Bool, theme: DockThemeConfig) {
        indicatorLayer?.removeFromSuperlayer()
        indicatorLayer = nil

        guard visible else { return }
        // `indicator.style: "none"` suppresses the running-app dot entirely (e.g. Windows 98/Me/XP,
        // where the taskbar shows running programs as buttons — a dot under the icon isn't authentic).
        guard theme.indicator.style != "none" else { return }

        let dot = CALayer()
        let sz = theme.indicator.size
        let off = theme.indicator.offset
        indicatorSize = sz
        indicatorOffset = off
        indicatorVertical = theme.isVertical
        indicatorOnRight = theme.effectiveDockPosition == "right"
        if theme.isVertical {
            // Indicator sits on the SCREEN-EDGE side of the icon (left dock → left,
            // right dock → right), matching the real Dock.
            let onRight = theme.effectiveDockPosition == "right"
            let x = onRight ? (bounds.width + off - sz) : (-off)
            dot.frame = CGRect(
                x: x,
                y: (bounds.height - sz) / 2,
                width: sz,
                height: sz
            )
        } else {
            dot.frame = CGRect(
                x: (bounds.width - sz) / 2,
                y: -off,
                width: sz,
                height: sz
            )
        }

        indicatorW = dot.frame.width; indicatorH = dot.frame.height; indicatorYOrigin = dot.frame.origin.y

        let color = NSColor.fromHex(theme.indicator.color)
        // Snow Leopard's glow sits on the shelf's front as well, lower than right under the icon
        // (measured off a 10.6.6 dock: its middle about 6 points above the shelf's bottom).
        let snowLight = theme.indicator.style == "glow" && theme.has3DShelf && !theme.hasFrostedShelf
        if theme.indicator.style == "lightbar" || snowLight, !theme.isVertical {
            // Mountain Lion: a bright blue-white light on the shelf's front edge, its halo
            // spilling up onto the glass.
            if MavericksLook.isActive {
                let light = CALayer()
                let image = MavericksLook.runningLight(tile: theme.dock.iconSize * CGFloat(AppSettings.shared.dockIconScale) * ((superview as? DockView)?.dynamicScale ?? 1))
                light.contentsScale = window?.backingScaleFactor ?? 2
                light.contents = image.layerContents(forContentsScale: light.contentsScale)
                indicatorW = image.size.width; indicatorH = image.size.height
                lightMidY = indicatorH / 2
                lightOnShelf = true
                layer?.addSublayer(light)
                indicatorLayer = light
                layoutLightOnShelf()
                return
            }
            let light = CAGradientLayer()
            light.type = .radial
            light.colors = [NSColor.white.cgColor, color.cgColor,
                            NSColor(srgbRed: 0.55, green: 0.82, blue: 1, alpha: 0.55).cgColor,
                            NSColor(srgbRed: 0.55, green: 0.82, blue: 1, alpha: 0).cgColor]
            light.locations = snowLight ? [0, 0.35, 0.6, 1] : [0, 0.22, 0.5, 1]   // 10.6: a small light with a wide white core
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            indicatorW = snowLight ? 11 : 16; indicatorH = snowLight ? 7 : 10
            lightMidY = snowLight ? 6 : Self.shelfLightMidY
            lightOnShelf = true
            layer?.addSublayer(light)
            indicatorLayer = light
            layoutLightOnShelf()
            return
        }
        lightOnShelf = false
        if theme.indicator.style == "glow" {
            // Snow Leopard running indicator: a soft, oval light-blue bloom at the icon's base
            // (radial gradient → transparent edge = washed-out glow).
            let glow = CAGradientLayer()
            glow.type = .radial
            glow.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            glow.locations = [0, 1]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            let gw = sz * 3.4, gh = sz * 1.7   // oval: wider than tall
            let frame: CGRect
            if theme.isVertical {
                let x = indicatorOnRight ? (bounds.width + off - gw) : (-off - gw + sz)
                frame = CGRect(x: x, y: (bounds.height - gh) / 2, width: gw, height: gh)
            } else {
                frame = CGRect(x: (bounds.width - gw) / 2, y: -off - gh * 0.25, width: gw, height: gh)
            }
            glow.frame = frame
            indicatorW = gw; indicatorH = gh; indicatorYOrigin = frame.origin.y
            layer?.addSublayer(glow)
            indicatorLayer = glow
            return
        }
        if theme.indicator.style == "triangle" {
            // Classic Mac OS X running indicator: a small solid triangle pointing toward the
            // icon (up for bottom docks, sideways for vertical docks) — `size` wide and a little
            // over half as tall, 9 × 5 in 10.0.
            let tri = CAShapeLayer()
            let depth = (sz * 0.56).rounded()
            var f = dot.frame
            if theme.isVertical {
                if indicatorOnRight { f.origin.x += sz - depth }
                f.size.width = depth
            } else {
                f.size.height = depth
            }
            tri.frame = f
            indicatorW = f.width; indicatorH = f.height; indicatorYOrigin = f.origin.y
            let p = CGMutablePath()
            if theme.isVertical {
                let pointRight = theme.effectiveDockPosition != "right"
                if pointRight { p.move(to: CGPoint(x: depth, y: sz/2)); p.addLine(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: sz)) }
                else          { p.move(to: CGPoint(x: 0, y: sz/2)); p.addLine(to: CGPoint(x: depth, y: 0)); p.addLine(to: CGPoint(x: depth, y: sz)) }
            } else {
                p.move(to: CGPoint(x: sz/2, y: depth)); p.addLine(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: sz, y: 0))
            }
            p.closeSubpath()
            tri.path = p
            tri.fillColor = color.cgColor
            if MacLuna.isOn {   // white in a dark rim on the blue
                tri.strokeColor = MacLuna.rgb(0x0B3B9D, 0.55).cgColor; tri.lineWidth = 1
            }
            layer?.addSublayer(tri)
            indicatorLayer = tri
            return
        }
        if theme.indicator.style == "square" {
            dot.backgroundColor = color.cgColor
        } else {
            dot.backgroundColor = color.cgColor
            dot.cornerRadius = sz / 2
        }
        layer?.addSublayer(dot)
        indicatorLayer = dot
    }

    /// The light sits on the dock's front edge, wherever the item stands above it.
    private var lightOnShelf = false
    private var lightMidY = DockItemView.shelfLightMidY
    /// The running light's middle above the shelf's bottom: on the lit front edge, as on
    /// Mountain Lion, where the light sat on the lip and glowed up into the glass.
    static var shelfLightMidY: CGFloat { DockView.frostedFrontHeight }
    private func layoutLightOnShelf() {
        guard lightOnShelf, let light = indicatorLayer, let dock = superview as? DockView else { return }
        let y = dock.shelfBottomY + lightMidY - frame.minY - indicatorH / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light.frame = CGRect(x: (bounds.width - indicatorW) / 2, y: y, width: indicatorW, height: indicatorH)
        CATransaction.commit()
    }

    /// Keep the running dot centred when the item is resized (magnification effect) —
    /// its frame was computed against the ORIGINAL bounds and would drift left otherwise.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutReflection()
        // Redrawn at the new size (the horizontal dock resizes frames), not stretched.
        if let b = badge { setBadge(b.text, style: b.style) }
        if lightOnShelf { layoutLightOnShelf(); return }
        guard let ind = indicatorLayer, indicatorW > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if indicatorVertical {
            let x = indicatorOnRight ? (bounds.width + indicatorOffset - indicatorW) : (-indicatorOffset)
            ind.frame = CGRect(x: x, y: (bounds.height - indicatorH) / 2, width: indicatorW, height: indicatorH)
        } else {
            ind.frame = CGRect(x: (bounds.width - indicatorW) / 2, y: indicatorYOrigin, width: indicatorW, height: indicatorH)
        }
        CATransaction.commit()
    }

    // MARK: - Tracking & Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self, userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        // Skip individual hover when magnification handles scaling from DockView
        guard !magnificationEnabled else {
            if let tooltip = tooltipText() { self.toolTip = tooltip }
            return
        }
        let theme = ThemeManager.shared.activeTheme?.config
        let scale = theme?.icon.hoverScale ?? 1.15
        let duration = theme?.icon.hoverAnimationDuration ?? 0.15
        // The layer's anchor is the bottom-LEFT corner, so a plain scale grows up AND to
        // the right. Recenter horizontally (shift left by half the growth) so the icon
        // pops straight UP out of the dock, bottom edge anchored on the dock floor.
        let isVertical = theme?.isVertical ?? false
        let dx = isVertical ? 0 : -(scale - 1.0) * self.bounds.width / 2.0
        // Raise above neighbours so the growth isn't occluded on one side.
        self.layer?.zPosition = 10
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.allowsImplicitAnimation = true
            self.layer?.setAffineTransform(CGAffineTransform(translationX: dx, y: 0).scaledBy(x: scale, y: scale))
        }

        if let tooltip = tooltipText() {
            self.toolTip = tooltip
        }

        // Pac-Man theme: hovering an icon releases a ghost that chases Pac-Man, and the
        // icon also becomes a barrier that reverses whoever runs into it.
        (self.superview as? DockView)?.spawnGhostNearItem(frame: self.frame)
        (self.superview as? DockView)?.setHoverBarrier(bundleID: bundleID, frame: self.frame, active: true)

        startWindowPreviewIfEligible()
    }

    /// After ~2s hovering a RUNNING app's icon (themes with windowPreview), show a small
    /// pixelated snapshot of its front window above the dock.
    private func startWindowPreviewIfEligible() {
        previewTimer?.invalidate(); previewTimer = nil
        let cfg = ThemeManager.shared.activeTheme?.config
        guard cfg?.hasWindowPreview == true,
              !bundleID.hasPrefix("__"),
              AppLauncher.isRunning(bundleID: bundleID) else { return }
        previewTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            guard let self = self, let win = self.window else { return }
            let screenRect = win.convertToScreen(self.convert(self.bounds, to: nil))
            DockPreviewController.shared.show(for: self.bundleID, anchorScreenRect: screenRect)
        }
    }

    private func cancelWindowPreview() {
        previewTimer?.invalidate(); previewTimer = nil
        DockPreviewController.shared.hide()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        cancelWindowPreview()
        // Always lift the Pac-Man barrier, regardless of magnification state.
        (self.superview as? DockView)?.setHoverBarrier(bundleID: bundleID, frame: self.frame, active: false)
        guard !magnificationEnabled else { return }
        let duration = ThemeManager.shared.activeTheme?.config.icon.hoverAnimationDuration ?? 0.15
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.allowsImplicitAnimation = true
            self.layer?.setAffineTransform(.identity)
        } completionHandler: { [weak self] in
            self?.layer?.zPosition = 0
        }
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        layoutReflection()   // how far down it may reach depends on where the item sits
        layoutLightOnShelf()
    }

    func applyMagnification(scale: CGFloat, dx: CGFloat, dy: CGFloat) {
        // Larger icons must render ABOVE their neighbours and the bar, otherwise the
        // part that pops out of the dock is occluded and the icon looks like it stays in.
        layer?.zPosition = scale
        layer?.setAffineTransform(
            CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        )
    }

    func resetMagnification() {
        layer?.zPosition = 0
        layer?.setAffineTransform(.identity)
    }

    // MARK: - Launch bounce

    private(set) var isBouncing = false

    /// The Mac OS X Dock's launch feedback: the icon hops away from the dock's edge, over and
    /// over, until the application has finished launching. `offset` is the hop, in the
    /// direction away from the screen edge (y up for a bottom dock, x for a side dock).
    func startBouncing(offset: CGVector) {
        guard let layer, !isBouncing else { return }
        isBouncing = true
        let horizontal = offset.dx != 0
        let hop = CAKeyframeAnimation(keyPath: horizontal ? "transform.translation.x" : "transform.translation.y")
        hop.values = [0, horizontal ? offset.dx : offset.dy, 0]
        hop.keyTimes = [0, 0.5, 1]
        hop.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
        hop.duration = 0.62
        hop.repeatCount = .infinity
        hop.isAdditive = true   // on top of whatever the magnifier does with the frame
        layer.add(hop, forKey: "launchBounce")
    }

    /// Launched: finish the hop in the air and come down, no snap.
    func stopBouncing() {
        guard let layer, isBouncing else { return }
        isBouncing = false
        guard let hop = layer.animation(forKey: "launchBounce") as? CAKeyframeAnimation else { return }
        let keyPath = hop.keyPath ?? "transform.translation.y"
        let current = (layer.presentation()?.value(forKeyPath: keyPath) as? CGFloat) ?? 0
        layer.removeAnimation(forKey: "launchBounce")
        guard abs(current) > 0.5 else { return }
        let land = CABasicAnimation(keyPath: keyPath)
        land.fromValue = current
        land.toValue = 0
        land.duration = 0.18
        land.timingFunction = CAMediaTimingFunction(name: .easeIn)
        land.isAdditive = true
        layer.add(land, forKey: "launchLand")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        cancelWindowPreview()
        pressPoint = convert(event.locationInWindow, from: nil)
        clickPending = false
        // Themes without a long press fire on mouse-down — except for a pinned item, which
        // might be dragged: its click waits for the mouse-up.
        guard holdArmed else {
            if isPinned { clickPending = true } else { onLeftClick?(bundleID) }
            return
        }
        didLongPress = false
        holdTimer?.invalidate()
        let t = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.didLongPress = true
            self.onLongPress?(self.bundleID)
        }
        // .common, not the default mode scheduledTimer would give it: the moment the pointer
        // twitches under a held button AppKit runs in event-tracking mode, and a default-mode
        // timer simply stops existing for the duration of the hold.
        RunLoop.current.add(t, forMode: .common)
        holdTimer = t
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressPoint, isPinned else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard hypot(p.x - start.x, p.y - start.y) > 5 else { return }
        // A drag: no click, no long press; the icon goes along with the pointer.
        pressPoint = nil
        clickPending = false
        holdTimer?.invalidate(); holdTimer = nil
        let item = NSPasteboardItem()
        item.setString(bundleID, forType: .retromacDockItem)
        let dragItem = NSDraggingItem(pasteboardWriter: item)
        let image = iconImageView.image ?? NSImage(size: bounds.size)
        dragItem.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        pressPoint = nil
        holdTimer?.invalidate(); holdTimer = nil
        if clickPending { clickPending = false; onLeftClick?(bundleID); return }
        guard holdArmed else { return }
        if !didLongPress { onLeftClick?(bundleID) }
        didLongPress = false
    }

    override func rightMouseDown(with event: NSEvent) {
        let screenPoint = window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
        onRightClick?(bundleID, screenPoint)
    }

    private func tooltipText() -> String? {
        if bundleID == "__trash__" { return "Trash" }
        if let window = DockView.windowTileEntry(bundleID) { return window.title }
        if let app = AppManager.shared.apps.first(where: { $0.bundleID == bundleID }) {
            return app.displayName
        }
        if bundleID.hasPrefix("__folder__") {
            return (bundleID.replacingOccurrences(of: "__folder__", with: "") as NSString).lastPathComponent
        }
        // An app that is only running, not kept in the dock: its own name, not its bundle id
        // ("com.adguard.mac.vpn" was what the tooltip and VoiceOver said).
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName {
            return running
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        // The dock's own tiles: "__dashboard__" → "Dashboard".
        if bundleID.hasPrefix("__"), bundleID.hasSuffix("__") {
            return bundleID.trimmingCharacters(in: CharacterSet(charactersIn: "_")).capitalized
        }
        return bundleID
    }
}

extension DockItemView: NSDraggingSource {
    /// Along the dock only: dropped anywhere else, the icon simply goes back to its place.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    /// Mac OS X docks (Audit 45, point 5): a pin dragged off the dock and let go there goes in a
    /// puff of smoke; brought back, it keeps its place. Mountain Lion and Mavericks wanted it held
    /// off the dock a moment first, so a quick slip does not remove it. Finder and Trash stay.
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard let generation = MacDockGeneration.current, !Self.keptInDock.contains(bundleID),
              let dock = window?.frame else { return }
        let off = Self.isOffDock(screenPoint, dock: dock)
        offDockSince = off ? (offDockSince ?? CACurrentMediaTime()) : nil
        // Off the dock the icon no longer slides home on release; for 10.8 a quick slip still keeps the pin.
        session.animatesToStartingPositionsOnCancelOrFail = !off
        (removesNow(generation) ? NSCursor.disappearingItem : NSCursor.arrow).set()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        defer { offDockSince = nil }
        guard operation == [], let generation = MacDockGeneration.current, removesNow(generation) else { return }
        NSCursor.arrow.set()
        NSAnimationEffect.poof.show(centeredAt: screenPoint, size: .zero)
        AppManager.shared.removeApp(bundleID: bundleID)   // the pin only: the app stays, and runs on if it runs
    }

    private func removesNow(_ generation: MacDockGeneration) -> Bool {
        guard !Self.keptInDock.contains(bundleID), let since = offDockSince else { return false }
        return Self.removes(off: true, heldFor: CACurrentMediaTime() - since, generation: generation)
    }

    static let keptInDock: Set<String> = ["com.apple.finder", "__trash__"]

    /// Off the dock: past its window by a third of its depth, so the drag along it never counts.
    static func isOffDock(_ p: NSPoint, dock: NSRect) -> Bool {
        let m = min(dock.width, dock.height) / 3
        return !dock.insetBy(dx: -m, dy: -m).contains(p)
    }

    /// Whether letting go now removes the pin. 10.8 on: only after 0.6 s off the dock.
    static func removes(off: Bool, heldFor: CFTimeInterval, generation: MacDockGeneration) -> Bool {
        off && (generation != .lion || heldFor >= 0.6)
    }
}
