import Foundation

/// Whether a bundled binary can run on this Mac (Audit 46): Pac-Man and the Warcraft engine
/// and extractors are built for Apple silicon only, and Pac-Man with the libraries it carries
/// asks for macOS 27; checking only that the file is executable showed them as available on
/// Macs where they cannot start. Reads the Mach-O headers: a slice for this CPU, and a minimum
/// macOS no newer than the running one.
enum MachOCompat {
    /// nil when it runs, else why not, in a line for the log.
    static func problem(_ url: URL) -> String? {
        guard let h = FileHandle(forReadingAtPath: url.path) else { return "unreadable" }
        defer { try? h.close() }
        // The header and load commands sit in the first pages of each slice.
        guard let head = try? h.read(upToCount: 4096) else { return "unreadable" }
        if let fat = fatSlice(head, cpu: hostCPU) {
            guard let off = fat.offset else { return "no \(hostArchName) code" }
            try? h.seek(toOffset: off)
            guard let slice = try? h.read(upToCount: 65536) else { return "unreadable" }
            return thinProblem(slice)
        }
        guard let slice = try? { try h.seek(toOffset: 0); return try h.read(upToCount: 65536) }() else { return "unreadable" }
        return thinProblem(slice)
    }

    /// Every Mach-O file in a bundle or folder: its own program and the libraries it carries.
    static func problem(inBundle dir: URL) -> String? {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) else { return "unreadable" }
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            guard isMachO(u) else { continue }
            if let p = problem(u) { return "\(u.lastPathComponent): \(p)" }
        }
        return nil
    }

    private static let cache = NSCache<NSString, NSString>()
    /// `problem(inBundle:)` or `problem(_:)` once per path and launch; "" means it runs.
    static func cachedProblem(_ url: URL, bundle: Bool) -> String? {
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) { return hit.length == 0 ? nil : hit as String }
        let p = bundle ? problem(inBundle: url) : problem(url)
        cache.setObject((p ?? "") as NSString, forKey: key)
        if let p { print("[Games] \(url.lastPathComponent) cannot run here: \(p)") }
        return p
    }

    // MARK: - Header reading

    static let cpuARM64: UInt32 = 0x0100_000C, cpuX86_64: UInt32 = 0x0100_0007
    static var hostCPU: UInt32 {
        #if arch(arm64)
        cpuARM64
        #else
        cpuX86_64
        #endif
    }
    private static var hostArchName: String { hostCPU == cpuARM64 ? "arm64" : "x86_64" }
    static var hostOS: UInt32 {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return UInt32(v.majorVersion) << 16 | UInt32(v.minorVersion) << 8 | UInt32(v.patchVersion)
    }

    private static func u32(_ d: Data, _ at: Int, big: Bool) -> UInt32? {
        guard at >= 0, at + 4 <= d.count else { return nil }
        let i = d.startIndex + at
        let b = (0..<4).map { UInt32(d[i + $0]) }
        return big ? b[0] << 24 | b[1] << 16 | b[2] << 8 | b[3] : b[3] << 24 | b[2] << 16 | b[1] << 8 | b[0]
    }

    static func isMachO(_ url: URL) -> Bool {
        guard let h = FileHandle(forReadingAtPath: url.path), let d = try? h.read(upToCount: 4) else { return false }
        try? h.close()
        guard let m = u32(d, 0, big: true) else { return false }
        return [0xCAFE_BABE, 0xCAFE_BABF, 0xCFFA_EDFE, 0xCEFA_EDFE].contains(m)
    }

    /// For a universal file: the offset of this CPU's slice (nil offset when it has none).
    /// nil when the file is not universal.
    static func fatSlice(_ d: Data, cpu: UInt32) -> (offset: UInt64?, Void)? {
        guard let magic = u32(d, 0, big: true), magic == 0xCAFE_BABE || magic == 0xCAFE_BABF,
              let n = u32(d, 4, big: true) else { return nil }
        let wide = magic == 0xCAFE_BABF, size = wide ? 32 : 20
        for i in 0..<Int(min(n, 32)) {
            let at = 8 + i * size
            guard let type = u32(d, at, big: true) else { break }
            guard type == cpu else { continue }
            if wide {
                guard let hi = u32(d, at + 8, big: true), let lo = u32(d, at + 12, big: true) else { break }
                return (UInt64(hi) << 32 | UInt64(lo), ())
            }
            guard let off = u32(d, at + 8, big: true) else { break }
            return (UInt64(off), ())
        }
        return (nil, ())
    }

    /// A single-architecture image: the right CPU, and a minimum macOS this Mac meets.
    static func thinProblem(_ d: Data, cpu: UInt32 = hostCPU, os: UInt32 = hostOS) -> String? {
        guard u32(d, 0, big: false) == 0xFEED_FACF, let type = u32(d, 4, big: false),
              let ncmds = u32(d, 16, big: false) else { return "not a 64-bit Mach-O image" }
        guard type == cpu else { return "built for another processor" }
        var at = 32
        for _ in 0..<min(ncmds, 512) {
            guard let cmd = u32(d, at, big: false), let size = u32(d, at + 4, big: false), size >= 8 else { break }
            let minos: UInt32? = cmd == 0x32 ? u32(d, at + 12, big: false)      // LC_BUILD_VERSION: platform, minos
                               : cmd == 0x24 ? u32(d, at + 8, big: false) : nil  // LC_VERSION_MIN_MACOSX
            if let minos, minos > os {
                return "needs macOS \(minos >> 16).\((minos >> 8) & 0xFF)"
            }
            at += Int(size)
        }
        return nil
    }
}
