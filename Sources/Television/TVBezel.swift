import CoreGraphics

/// RetroMac TV's set on a device (Lastenheft 67, 3 and 12): which of ten fronts a theme gets on
/// "TV → Auto", where each front's picture opening lies in its 2000-pixel-wide drawing, which
/// of the two views (portrait, landscape) a screen area takes, and how media fits the opening.
enum TVBezel {
    enum Family: String, CaseIterable {
        case compact = "Compact", platinum = "Platinum", aqua = "Aqua", aluminium = "Aluminium", micro = "Micro"
        case multiscan = "Multiscan", graphite = "Graphite", silver = "Silver", livingRoom = "Living Room", pocket = "Pocket"
    }

    enum Orientation { case portrait, landscape }

    /// The automatic front by theme ID; an unknown ID (a theme of one's own) takes the living room's.
    static func family(for themeID: String?) -> Family {
        themeID.flatMap { byTheme[$0] } ?? .livingRoom
    }

    private static let byTheme: [String: Family] = {
        let groups: [Family: [String]] = [
            .compact: ["apple.system6", "apple.system7-authentic"],
            .platinum: ["apple.copland", "apple.macos9", "apple.macos9-authentic", "apple.rhapsody-dr2"],
            .aqua: ["apple.aqua-cheetah", "apple.luna-cheetah", "apple.tiger", "microsoft.windowsxp-aqua", "concept.cheetah-beos"],
            .aluminium: ["apple.snow-leopard", "apple.mountain-lion", "apple.mavericks"],
            .micro: ["microsoft.windows30", "microsoft.windows31", "atari.tos404"],
            .multiscan: ["microsoft.windows95", "microsoft.windows98", "microsoft.windows-nt4-workstation", "microsoft.windowsme",
                         "microsoft.windows2000", "microsoft.gaming-pc-1999", "ibm.os2warp4", "kde.kde1", "be.beos5"],
            .graphite: ["next.nextstep", "sgi.irix", "sun.solaris8-cde", "qnx.neutrino621-photon"],
            .silver: ["microsoft.windowsxp", "concept.windowsxp-beos", "microsoft.longhorn4051", "microsoft.windowsvista", "microsoft.windows7", "amiga.workbench41"],
            .livingRoom: ["tv.futurama", "seasonal.halloween", "personal.maiks-favourite", "personal.maiks-favourite-2"],
        ]
        var map: [String: Family] = [:]
        for (f, ids) in groups { for id in ids { map["com.retromac." + id] = f } }
        return map
    }()

    /// A front's drawing size and its picture opening (top-left origin) before the corner radius, from Index.md.
    struct Front: Equatable { let size: CGSize; let opening: CGRect; let radius: CGFloat }

    static func front(_ f: Family, _ o: Orientation) -> Front {
        let (p, l) = fronts[f]!
        let v = o == .portrait ? p : l
        return Front(size: CGSize(width: 2000, height: v[0]), opening: CGRect(x: v[1], y: v[2], width: v[3], height: v[4]), radius: v[5])
    }

    /// Height, x, y, width, height, radius of the portrait and the landscape front.
    private static let fronts: [Family: ([CGFloat], [CGFloat])] = [
        .compact: ([2320, 216, 216, 1568, 1176, 80], [1594, 154, 114, 1692, 1270, 80]),
        .platinum: ([1838, 168, 156, 1664, 1248, 48], [1558, 116, 92, 1768, 1326, 48]),
        .aqua: ([1936, 210, 222, 1580, 1186, 26], [1764, 130, 112, 1740, 1306, 26]),
        .aluminium: ([1620, 90, 90, 1820, 1024, 6], [1242, 64, 64, 1872, 1054, 6]),
        .micro: ([1790, 152, 156, 1696, 1272, 96], [1566, 126, 92, 1748, 1312, 96]),
        .multiscan: ([1820, 128, 122, 1744, 1308, 16], [1570, 108, 86, 1784, 1338, 16]),
        .graphite: ([1788, 140, 144, 1720, 1290, 36], [1560, 110, 88, 1780, 1336, 36]),
        .silver: ([1444, 78, 78, 1844, 1038, 2], [1234, 58, 58, 1884, 1060, 2]),
        .livingRoom: ([1562, 170, 88, 1660, 1246, 110], [1466, 158, 64, 1684, 1264, 110]),
        .pocket: ([1702, 134, 130, 1732, 1300, 0], [1584, 98, 82, 1804, 1354, 0]),
    ]

    /// The view for a usable area after safe areas: landscape above a ratio of 1.08, portrait
    /// under 0.92, in between the current one (on first start the one with the larger picture).
    static func orientation(for area: CGSize, current: Orientation?, family: Family) -> Orientation {
        let r = area.width / max(1, area.height)
        if r > 1.08 { return .landscape }
        if r < 0.92 { return .portrait }
        if let current { return current }
        return pictureArea(front(family, .landscape), in: area) >= pictureArea(front(family, .portrait), in: area) ? .landscape : .portrait
    }

    /// The front scaled to fit `area`, and the area of its opening.
    private static func pictureArea(_ f: Front, in area: CGSize) -> CGFloat {
        let k = min(area.width / f.size.width, area.height / f.size.height)
        return f.opening.width * f.opening.height * k * k
    }

    /// Media of `aspect` (width / height, pixel aspect already applied) inside `opening`, kept
    /// whole and centred: 16:9 in a 4:3 opening gets bars above and below, 4:3 in a wide one at the sides.
    static func fit(aspect: CGFloat, in opening: CGRect) -> CGRect {
        guard aspect > 0, opening.width > 0, opening.height > 0 else { return opening }
        let w = min(opening.width, opening.height * aspect), h = w / aspect
        return CGRect(x: opening.midX - w / 2, y: opening.midY - h / 2, width: w, height: h)
    }
}
