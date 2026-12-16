import AppKit
import CryptoKit

/// OS X 10.9's own look where it differs from 10.7 and 10.8, whose "lion" chrome Mavericks shares
/// (document 76). Chosen by the theme's ID, here and nowhere else.
enum MavericksLook {
    /// The light theme; the dark one is an interpretation with its own colours (`AquaDark`), but
    /// shares the lights and the dock's measures.
    /// "Displays have separate Spaces" with more than one of them: 10.9's bar on each, and the
    /// dock where the pointer asks for it.
    static var spansDisplays: Bool { isActive && NSScreen.screensHaveSeparateSpaces && NSScreen.screens.count > 1 }

    static var isActive: Bool { ThemeManager.shared.activeTheme?.config.id == "com.retromac.apple.mavericks" }

    // MARK: Traffic lights

    enum LightState: String, CaseIterable { case normal, hover, pressed, inactive, disabled }

    /// One table for every window, web app, widget and title bar overlay. `overGroup`: the pointer
    /// is over the three lights, which show their signs together.
    static func lightState(enabled: Bool, active: Bool, overGroup: Bool, pressed: Bool) -> LightState {
        if !enabled { return .disabled }
        if !active { return .inactive }
        return pressed ? .pressed : overGroup ? .hover : .normal
    }

    static func fileName(_ light: SnowLeopardChrome.Light, _ state: LightState) -> String {
        let base = light == .close ? "close" : light == .minimize ? "min" : "zoom"
        return base + (state == .normal ? "" : state == .pressed ? "-active" : "-" + state.rawValue)
    }

    /// The pictures of `Resources/Chrome/mavericks`, all thirty or none: a missing file, a changed
    /// one or a set for another build leaves the shared lights in place for the whole theme.
    struct LightSet {
        let data: [String: Data]
        let images: [String: NSImage]

        init?(directory: URL, build: String = "13F34") {
            struct Manifest: Decodable { struct File: Decodable { let sha256: String, px: Int }; let build: String, files: [String: File] }
            guard let json = try? Data(contentsOf: directory.appendingPathComponent("set.json")),
                  let set = try? JSONDecoder().decode(Manifest.self, from: json), set.build == build else { return nil }
            var data: [String: Data] = [:], images: [String: NSImage] = [:]
            for light in [SnowLeopardChrome.Light.close, .minimize, .zoom] {
                for state in LightState.allCases {
                    let name = MavericksLook.fileName(light, state), image = NSImage(size: NSSize(width: 14, height: 14))
                    for (file, px) in [(name + ".png", 14), (name + "@2x.png", 28)] {
                        guard let want = set.files[file], want.px == px,
                              let d = try? Data(contentsOf: directory.appendingPathComponent(file)),
                              SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() == want.sha256,
                              let rep = NSBitmapImageRep(data: d), rep.pixelsWide == px, rep.pixelsHigh == px else { return nil }
                        rep.size = image.size
                        image.addRepresentation(rep)
                        data[file] = d
                    }
                    images[name] = image
                }
            }
            self.data = data; self.images = images
        }
    }
    private static let shipped = Bundle.main.resourceURL.flatMap { LightSet(directory: $0.appendingPathComponent("Chrome/mavericks")) }
    /// Tests give their own: the test runner's bundle has no resources.
    static var testSet: LightSet??
    /// The set to draw with, nil under any other theme or when it is not whole.
    static var lights: LightSet? { isActive ? testSet ?? shipped : nil }

    /// Draws the three lights of a window; false where the shared ones are to be drawn instead.
    static func drawLights(_ lights: [(light: SnowLeopardChrome.Light, kind: ChromeButtonKind, rect: NSRect)],
                           tracker: ChromeButtonTracker, active: Bool, disabled: Set<ChromeButtonKind> = []) -> Bool {
        guard let set = Self.lights else { return false }
        for l in lights {
            let state = tracker.state(for: l.kind)
            let shown = lightState(enabled: state != .disabled && !disabled.contains(l.kind), active: active, overGroup: tracker.overLights, pressed: state == .pressed)
            draw(l.light, shown, in: l.rect, from: set)
        }
        return true
    }
    static func draw(_ light: SnowLeopardChrome.Light, _ state: LightState, in rect: NSRect, from set: LightSet) {
        let grey = state == .inactive || state == .disabled
        // As in `SnowLeopardChrome.drawLight`: on a dark bar the grey light steps back.
        set.images[fileName(light, state)]?.draw(in: rect, from: .zero, operation: .sourceOver,
                                                 fraction: grey && AquaDark.current != nil ? 0.45 : 1,
                                                 respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }

    /// The same lights in a widget's page, over Snow Leopard's: `setBtnState` gives the pressed one,
    /// the overlay's "lights" slot the pointer over the group, `rm-blur` the window behind. A light
    /// without an ID is one the widget has no use for.
    static func widgetJS(_ set: LightSet) -> String {
        func picture(_ light: SnowLeopardChrome.Light, _ state: LightState) -> String {
            func url(_ file: String) -> String { "url(data:image/png;base64,\(set.data[file]?.base64EncodedString() ?? ""))" }
            let n = fileName(light, state)
            return "{background-image:-webkit-image-set(\(url(n + ".png")) 1x,\(url(n + "@2x.png")) 2x)!important;box-shadow:none!important;filter:none!important;}"
        }
        var css = ""
        for (light, c) in [(SnowLeopardChrome.Light.close, ".mx-close"), (.minimize, ".mx-min"), (.zoom, ".mx-zoom")] {
            let b = "body.theme-snowleopard"
            css += "\(b) .mx-lights \(c)\(picture(light, .normal))"
            css += "\(b).lights-hot .mx-lights \(c)\(picture(light, .hover))"
            css += "\(b) .mx-lights \(c).is-press,\(b).lights-hot .mx-lights \(c).is-press\(picture(light, .pressed))"
            css += "\(b).rm-blur .mx-lights \(c)\(c)\(c)\(picture(light, .inactive))"
            if light != .close { css += "\(b) .mx-lights \(c)\(c)\(c):not([id])\(picture(light, .disabled))" }
        }
        return """
        (function(){var e=document.getElementById('w98scheme'); if(e) e.remove();
          var s=document.createElement('style'); s.id='w98scheme'; s.textContent=`\(css)`; document.head.appendChild(s);
          if(!window.__mavLights){window.__mavLights=true; var old=window.setBtnState;
            window.setBtnState=function(slot,state){ if(slot==='lights') document.body.classList.toggle('lights-hot',state==='hover'); else if(old) old(slot,state); };}})();
        """
    }

    // MARK: Dock

    /// Measured at 1x on a 10.9.0 dock (mavericks-vorlagen/02-Dock.png): a 3 pt front face under a
    /// 1 pt white edge, the ends drawn in 0.6 pt for each point back, the reflection at about a third.
    static let frontHeight: CGFloat = 4
    static let lean: CGFloat = 0.60
    static let reflectionOpacity: Float = 0.315
    /// The running light: a white bar in the front face, its blue halo spilling on to the glass.
    /// Smaller under tiles of less than 28 pt; the size goes by the dock's setting, never by the
    /// magnified icon. 12 pt high, so its middle lies 6 pt above the shelf's bottom.
    static func runningLight(tile: CGFloat) -> NSImage {
        let core: CGFloat = tile < 28 ? 8 : 12, size = NSSize(width: core + 16, height: 12)
        return NSImage(size: size, flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let blue = NSColor(srgbRed: 0.52, green: 0.80, blue: 1, alpha: 1)
            // A round gradient pressed flat: half an ellipse standing on the front face.
            ctx.saveGState()
            ctx.translateBy(x: r.midX, y: 2); ctx.scaleBy(x: 1, y: 10 / (r.width / 2))
            NSGradient(colors: [blue.withAlphaComponent(0.75), blue.withAlphaComponent(0.35), blue.withAlphaComponent(0)], atLocations: [0, 0.5, 1], colorSpace: .sRGB)?
                .draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: r.width / 2, options: [])
            ctx.restoreGState()
            NSGradient(colors: [blue.withAlphaComponent(0), blue.withAlphaComponent(0.6), blue.withAlphaComponent(0.6), blue.withAlphaComponent(0)],
                       atLocations: [0, 0.3, 0.7, 1], colorSpace: .sRGB)?.draw(in: NSRect(x: r.minX, y: 0, width: r.width, height: 3), angle: 0)
            NSGradient(colors: [NSColor(srgbRed: 0.82, green: 0.90, blue: 0.94, alpha: 1), .white, NSColor(srgbRed: 0.94, green: 0.97, blue: 0.99, alpha: 1)])?
                .draw(in: NSRect(x: r.midX - core / 2, y: 0, width: core, height: 3), angle: 90)
            return true
        }
    }
}
