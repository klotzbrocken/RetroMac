import Foundation

/// The PC that Windows 95's hardware simulation pretends to be (Lastenheft 63, widened by Maik on
/// 2026-12-13: processor, memory, graphics and disk chosen in Theme extras). The Pentium 120 with
/// 16 MB, a 1.08 GB IDE disk and an S3 Trio64 is the measured one; the others are scaled from it.
struct Win95PC: Equatable {
    struct CPU { let id, name, award, clock: String; let year: Int; let factor: Double }
    struct Disk { let id, name: String; let mb, rpm: Int; let factor: Double }
    struct GPU { let id, name, detail, mode: String; let colors: Int }

    /// `factor`: how much longer than the Pentium 120 a cold folder or program load takes.
    static let cpus = [
        CPU(id: "486dx4", name: "Intel 486 DX4 100 MHz", award: "486DX4", clock: "100MHz", year: 1994, factor: 2.0),
        CPU(id: "p75", name: "Intel Pentium 75 MHz", award: "PENTIUM", clock: "75MHz", year: 1994, factor: 1.5),
        CPU(id: "p120", name: "Intel Pentium 120 MHz", award: "PENTIUM", clock: "120MHz", year: 1995, factor: 1.0),
        CPU(id: "p166mmx", name: "Intel Pentium MMX 166 MHz", award: "PENTIUM-MMX", clock: "166MHz", year: 1997, factor: 0.7),
        CPU(id: "p2-233", name: "Intel Pentium II 233 MHz", award: "PENTIUM-II", clock: "233MHz", year: 1997, factor: 0.5),
    ]
    static let rams = [8, 16, 32, 64]
    static let disks = [
        Disk(id: "540", name: "540 MB", mb: 540, rpm: 4500, factor: 1.3),
        Disk(id: "1080", name: "1.08 GB", mb: 1080, rpm: 5400, factor: 1.0),
        Disk(id: "2100", name: "2.1 GB", mb: 2100, rpm: 5400, factor: 0.85),
    ]
    static let gpus = [
        GPU(id: "vga", name: "Standard VGA", detail: "ISA, 256 KB video memory", mode: "640 \u{00D7} 480, 16 colors, 60 Hz", colors: 16),
        GPU(id: "trio64", name: "S3 Trio64", detail: "PCI, 1 MB video memory", mode: "800 \u{00D7} 600, 256 colors, 75 Hz", colors: 256),
        GPU(id: "millennium", name: "Matrox Millennium", detail: "PCI, 2 MB video memory", mode: "800 \u{00D7} 600, High Color (16 bit), 75 Hz", colors: 65536),
    ]

    let cpu: CPU, ramMB: Int, disk: Disk, gpu: GPU

    init(_ parts: [String: String]) {
        cpu = Self.cpus.first { $0.id == parts["cpu"] } ?? Self.cpus[2]
        ramMB = parts["ram"].flatMap(Int.init).flatMap { Self.rams.contains($0) ? $0 : nil } ?? 16
        disk = Self.disks.first { $0.id == parts["disk"] } ?? Self.disks[1]
        gpu = Self.gpus.first { $0.id == parts["gpu"] } ?? Self.gpus[1]
    }
    static var applied: Win95PC { Win95PC(AppSettings.shared.win95Hardware) }
    static func == (a: Win95PC, b: Win95PC) -> Bool { a.cpu.id == b.cpu.id && a.ramMB == b.ramMB && a.disk.id == b.disk.id && a.gpu.id == b.gpu.id }

    /// Below 16 MB Windows 95 swaps while it loads; above it, a little less waiting.
    var ramFactor: Double { ramMB <= 8 ? 1.6 : ramMB >= 64 ? 0.85 : ramMB >= 32 ? 0.9 : 1 }
    /// What R05 leaves for opened things after Windows' own 8 MB, at least 1 MB.
    var cacheKiB: Int { max(1, ramMB - 8) * 1024 }

    var colors: String { gpu.colors == 16 ? "16 colors" : gpu.colors == 256 ? "256 colors" : "High Color" }
    var diskName: String { disk.name }
    /// "Pentium 120 MHz · 1995"
    var title: String { cpu.name.replacingOccurrences(of: "Intel ", with: "") + " \u{00B7} \(cpu.year)" }
    /// The profile line, the tray and the information window (H01, H12).
    var summary: String { "\(ramMB) MB RAM, \(disk.name) IDE, \(gpu.name), \(colors), 15\u{2033} Trinitron" }

    /// What the POST, the configuration page and the setup show (B01).
    var boot: [String: Any] {
        ["cpu": cpu.name.replacingOccurrences(of: "Intel ", with: ""), "award": cpu.award, "clock": cpu.clock,
         "memoryKiB": ramMB * 1024, "diskMB": disk.mb,
         // The memory count takes longer with more to count; 4 s for 16 MB as measured.
         "count": 2.0 + 2.0 * (Double(ramMB) / 16).squareRoot()]
    }
    /// Windows' own start behind the logo (B02): 19 s on the Pentium 120.
    var osStart: Double { min(40, max(9, 19 * cpu.factor * ramFactor)) }
}
