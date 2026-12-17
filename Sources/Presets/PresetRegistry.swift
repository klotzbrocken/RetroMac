import Foundation
import Metal

struct PresetInfo {
    let id: String
    let displayName: String
    let description: String
    let isCustom: Bool

    init(id: String, displayName: String, description: String, isCustom: Bool = false) {
        self.id = id
        self.displayName = displayName
        self.description = description
        self.isCustom = isCustom
    }
}

enum PresetRegistry {
    /// Six groups, down from nine. The three that went were splits nobody could act on: a
    /// "Pro Monitor" is a CRT, a film stock and a video signal are both video, and an Apple
    /// device is a retro device. A submenu that makes the reader guess which of two lists a
    /// preset is in costs more than the distinction is worth.
    enum PresetCategory: String, CaseIterable {
        case lite = "Lite (Permission free)"
        case crt = "CRT"
        case video = "Video"
        case retro = "Retro"
        case broken = "Broken Screens"
        case webcam = "Webcam Looks"
        case specialThx = "Special Thx"
    }

    static let categorizedPresets: [(PresetCategory, [PresetInfo])] = [
        (.lite, [
            PresetInfo(id: "crt-lite", displayName: "CRT Lite", description: "Transparent CRT overlay — no screen recording"),
            PresetInfo(id: "lcd-lite", displayName: "LCD Lite", description: "Standard TFT LCD pixel grid overlay"),
            PresetInfo(id: "lcd-retro-lite", displayName: "LCD Retro Lite", description: "Chunky early-2000s TN panel pixel grid"),
            PresetInfo(id: "lcd-macbook", displayName: "LCD MacBook", description: "Glossy early-2000s Apple laptop TFT — sharp subpixels + screen gloss"),
            PresetInfo(id: "lcd-sharp-lite", displayName: "LCD Sharp Lite", description: "Fine IPS-style pixel grid, clean and precise"),
            PresetInfo(id: "bw-lite", displayName: "B&W Lite", description: "Grayscale + film grain — uses macOS Accessibility"),
            PresetInfo(id: "mac-glass-lite", displayName: "Macintosh Glass", description: "A compact Mac's tube glass at the screen's edge, colors stay"),
            PresetInfo(id: "mac-glass-bw-lite", displayName: "Macintosh Glass B&W", description: "The same glass in grayscale — uses macOS Accessibility"),
            PresetInfo(id: "amber-lite", displayName: "Amber Lite", description: "Amber phosphor monitor — uses macOS Accessibility"),
            PresetInfo(id: "green-lite", displayName: "Green Lite", description: "Green phosphor terminal — uses macOS Accessibility"),
            PresetInfo(id: "vhs-lite", displayName: "VHS Lite", description: "VHS tracking lines + noise overlay"),
            PresetInfo(id: "scanlines-lite", displayName: "Scanlines Lite", description: "Pure scanlines overlay — no screen recording"),
            PresetInfo(id: "grain-lite", displayName: "Film Scratches Lite", description: "Vertical scratches, dust specks + projector flicker"),
        ]),
        // The era presets: one look per epoch, tuned so the desktop stays workable. They sit at
        // the top of the CRT group because they are the ones meant to be left switched on.
        (.crt, [
            PresetInfo(id: "crt-readable", displayName: "CRT Era",
                       description: "Windows 95 / Mac OS 9 tube \u{2014} warm white, dimmer highlights, glow on the brightest areas. No scanlines."),
            PresetInfo(id: "lcd-tft", displayName: "TFT Era",
                       description: "Windows Me / XP flat panel \u{2014} cool white, lifted blacks, crisper mid-contrast. No grid."),
            PresetInfo(id: "zfast-crt", displayName: "zfast CRT", description: "Scanlines + chromatic aberration"),
            PresetInfo(id: "crt-lottes", displayName: "CRT Lottes", description: "Shadow mask + scanlines"),
            PresetInfo(id: "crt-geom", displayName: "CRT Geom", description: "Phosphor mask + scanlines"),
            PresetInfo(id: "crt-aperture", displayName: "CRT Aperture", description: "Aperture grille + bloom"),
            PresetInfo(id: "crt-hyllian-glow", displayName: "CRT Hyllian Glow", description: "Phosphor glow + scanlines"),
            PresetInfo(id: "crt-gdv-mini-ultra", displayName: "CRT GDV Mini Ultra", description: "GDV curvature + mask + glow"),
            PresetInfo(id: "crt-royale-lite", displayName: "CRT Royale Lite", description: "Phosphor triad + halation bloom"),
            PresetInfo(id: "trinitron-tv", displayName: "Trinitron TV", description: "Consumer Trinitron, warm vivid"),
            PresetInfo(id: "newpixie-crt", displayName: "NewPixie CRT", description: "Soft warm CRT + curvature"),
            PresetInfo(id: "newpixie", displayName: "NewPixie", description: "Soft pixelation + warm color"),
            PresetInfo(id: "curvature-x", displayName: "CurvatureX 0.01", description: "Very subtle barrel distortion"),
            PresetInfo(id: "crt-easymode", displayName: "CRT EasyMode", description: "Clean, sharp mask + brightness-scaled scanlines"),
            PresetInfo(id: "crt-mattias-style", displayName: "CRT Mattias", description: "RetroMac's own take on Mattias' Shadertoy CRT look — curved glass, soft RGB blur, crawling scanlines, grain"),
            PresetInfo(id: "retro-crisis-composite", displayName: "Retro Crisis Composite", description: "GDV-NTSC composite look — dot crawl, chroma fringe, mask + scanlines"),
            PresetInfo(id: "retro-crisis-rgb", displayName: "Retro Crisis RGB", description: "GDV clean RGB — crisp mask + scanlines, no composite noise"),
            PresetInfo(id: "pvm-2730qm", displayName: "Sony PVM 2730QM", description: "Pro monitor, sharp aperture grille"),
            PresetInfo(id: "pvm-20l4", displayName: "Sony PVM 20L4", description: "Pro monitor, fine slot mask"),
            PresetInfo(id: "mini-ultra-trinitron", displayName: "Mini Ultra Trinitron", description: "Ultra-fine Trinitron stripes"),
            PresetInfo(id: "bo-mx8000", displayName: "B&O MX8000", description: "Hi-end consumer, warm European"),
            PresetInfo(id: "crt-beam-sim", displayName: "CRT Beam Simulator",
                       description: "Blur Busters\u{2019} rolling CRT scan with phosphor fade \u{2014} sharper motion on 100 Hz and faster displays, flickers like a tube"),
        ]),
                (.video, [
            PresetInfo(id: "ntsc", displayName: "NTSC", description: "Composite video artifacts"),
            PresetInfo(id: "ntsc-320px", displayName: "NTSC 320px Composite", description: "Low-res NTSC composite"),
            PresetInfo(id: "pal", displayName: "PAL", description: "Cross-color + Hanover bars"),
            PresetInfo(id: "vhs", displayName: "VHS", description: "VHS tape distortion + noise"),
            PresetInfo(id: "s-vhs", displayName: "S-VHS", description: "Degraded tape + dropouts"),
            PresetInfo(id: "vcr-tracking", displayName: "VCR Tracking", description: "Jitter + tracking lines + head noise"),
            PresetInfo(id: "nlo-vhs-sp", displayName: "NLO VHS SP", description: "Real single-pass NTSC comb demod — dot crawl + cross-colour, gentle VHS"),
            PresetInfo(id: "cinema-film", displayName: "Cinema Film", description: "Cinematic grading + grain + halation"),
            PresetInfo(id: "sepia", displayName: "Sepia", description: "Warm vintage photograph"),
            PresetInfo(id: "bw-film", displayName: "B&W Film", description: "Classic film grain"),
            PresetInfo(id: "bw-noir", displayName: "B&W Noir", description: "High contrast noir"),
        ]),
        (.retro, [
            PresetInfo(id: "lcd-grid", displayName: "LCD Grid", description: "RGB subpixel grid"),
            PresetInfo(id: "lcd3x", displayName: "LCD 3x", description: "Sine-based subpixel columns, early TFT look"),
            PresetInfo(id: "zfast-lcd", displayName: "zfast LCD", description: "Pixel grid + border darkening, 2000s LCD"),
            PresetInfo(id: "gameboy", displayName: "Game Boy", description: "DMG LCD palette + pixel grid, slow LCD"),
            PresetInfo(id: "amber-monitor", displayName: "Amber Monitor (Hercules)", description: "P3 amber phosphor"),
            PresetInfo(id: "green-phosphor", displayName: "Green Phosphor (IBM MDA)", description: "P39 green, long afterglow"),
            PresetInfo(id: "white-phosphor", displayName: "White Phosphor (DEC VT100)", description: "P4 white, cool blue"),
            PresetInfo(id: "orange-plasma", displayName: "Orange Plasma (IBM P70)", description: "Gas plasma laptop screen"),
            PresetInfo(id: "mac-classic", displayName: "Macintosh Classic", description: "Warm white phosphor, subtle scanlines"),
            PresetInfo(id: "apple-ii", displayName: "Apple II", description: "Green phosphor, NTSC color bleed"),
            PresetInfo(id: "aqua", displayName: "Mac OS X Aqua", description: "Glossy bloom, Cinema Display"),
        ]),
        (.broken, [
            PresetInfo(id: "lcd-broken-lite", displayName: "LCD Broken Lite", description: "Damaged LCD — dead pixels, stuck lines, pressure marks"),
            PresetInfo(id: "water-damage", displayName: "Water Damage", description: "Liquid creeping in at one corner — a dim sheet, a capillary tongue along the bezel, a bright reservoir, drying deposits"),
            PresetInfo(id: "lcd-broken", displayName: "Broken LCD", description: "Cracked panel — zones of dead and coloured columns, a pink stripe, stuck pixels"),
            PresetInfo(id: "crt-damage", displayName: "CRT Damage", description: "Failing tube — weak red gun, misconvergence with a ghost image, a line across the glass"),
            PresetInfo(id: "crt-damage-broken", displayName: "Broken CRT", description: "Failing tube without the colour cast — misconvergence with a ghost image, a line across the glass"),
            PresetInfo(id: "crt-worn", displayName: "Worn CRT", description: "Tired office tube, still readable — yellowed phosphor, faded patches, a magnet stain in one corner, scratches at the rim"),
            PresetInfo(id: "lcd-pixel-errors", displayName: "Pixel Errors", description: "Fine alternating lines and cyan pixel clusters in midtones, strongest near one edge."),
            PresetInfo(id: "lcd-image-retention", displayName: "LCD Image Retention", description: "A faint ghost of a desktop bar lingers on flat backgrounds, then slowly fades."),
        ]),
                        (.webcam, [
            PresetInfo(id: "late-night-crt", displayName: "Late Night CRT", description: "Warm 90s late-night TV studio"),
            PresetInfo(id: "newsroom-1987", displayName: "Newsroom 1987", description: "1987 broadcast newsroom look"),
            PresetInfo(id: "vhs-tape", displayName: "VHS Tape", description: "Well-worn rental VHS tape"),
            PresetInfo(id: "terminal-green", displayName: "Terminal Green", description: "Green phosphor terminal"),
        ]),
        (.specialThx, [
            PresetInfo(id: "joel-gdv-ntsc", displayName: "Joel GDV NTSC v4", description: "GDV x NTSC Hybrid — curvature, dot crawl, refresh band"),
        ]),
    ]

    static let builtinPresets: [PresetInfo] = categorizedPresets.flatMap { $0.1 }

    /// The overlays that need no screen recording: the Lite group, and the two broken screens
    /// that are drawn as an overlay although they are listed with the other broken screens.
    static let liteIDs: Set<String> = Set((categorizedPresets.first { $0.0 == .lite }?.1 ?? []).map(\.id))
        .union(["lcd-broken-lite", "water-damage", "lcd-image-retention"])

    static var availablePresets: [PresetInfo] {
        builtinPresets + customPresets()
    }

    static func customPresets() -> [PresetInfo] {
        let dir = AppSettings.shared.customPresetsDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "metal" }
            .map { url in
                let name = url.deletingPathExtension().lastPathComponent
                return PresetInfo(id: "custom:\(name)", displayName: name, description: "Custom shader", isCustom: true)
            }
            .sorted { $0.displayName < $1.displayName }
    }

    static func source(named name: String) throws -> String {
        if name.hasPrefix("custom:") {
            let fileName = String(name.dropFirst("custom:".count))
            let url = AppSettings.shared.customPresetsDirectory.appendingPathComponent("\(fileName).metal")
            return try String(contentsOf: url, encoding: .utf8)
        }
        return try BuiltinShaders.source(for: name)
    }

    /// Whether a shader changes its picture over time: it reads `frameCount` beyond declaring it.
    /// One that does not name the field at all (a custom shader may rename it) counts as moving.
    static func moves(_ source: String) -> Bool {
        source.components(separatedBy: "frameCount").count != 2
    }
}

extension PresetRegistry {
    /// Every preset as (id, name) pairs in the registry's own order, with "None" first — the
    /// list a settings picker offers. Was copied verbatim into two tabs.
    static var pickerList: [(id: String, name: String)] {
        var list: [(id: String, name: String)] = [("", "None")]
        for (_, presets) in categorizedPresets {
            for p in presets { list.append((p.id, p.displayName)) }
        }
        return list
    }
}
