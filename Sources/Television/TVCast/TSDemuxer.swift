import Foundation

/// MPEG transport stream to elementary streams, for RetroMac TV's own decoding path
/// (Lastenheft 67, 5: AVPlayer hands out no PCM for HLS, so the Mac reads the segments itself).
/// Knows the PAT, the PMT and PES packets of H.264 (stream type 0x1B) and AAC in ADTS (0x0F).
struct TSDemuxer {
    struct PES { let pid: Int; let streamType: UInt8; let pts: Int64?; let dts: Int64?; let data: Data }

    private var pmtPID: Int?
    private(set) var streams: [Int: UInt8] = [:]          // elementary PID → stream type
    private var pending: [Int: (pts: Int64?, dts: Int64?, data: Data)] = [:]

    /// Feeds whole 188-byte packets; returns the PES packets completed by them.
    mutating func feed(_ bytes: Data) -> [PES] {
        var out: [PES] = []
        let b = [UInt8](bytes)
        var i = 0
        while i + 188 <= b.count {
            guard b[i] == 0x47 else { i += 1; continue }   // resync on a lost byte
            packet(Array(b[i..<i + 188]), into: &out)
            i += 188
        }
        return out
    }

    /// The PES packets still being gathered, at a segment's or a stream's end.
    mutating func flush() -> [PES] {
        let out = pending.compactMap { pid, p in streams[pid].map { PES(pid: pid, streamType: $0, pts: p.pts, dts: p.dts, data: p.data) } }
        pending.removeAll()
        return out.sorted { ($0.dts ?? $0.pts ?? 0) < ($1.dts ?? $1.pts ?? 0) }
    }

    private mutating func packet(_ p: [UInt8], into out: inout [PES]) {
        let pid = Int(p[1] & 0x1F) << 8 | Int(p[2])
        let start = p[1] & 0x40 != 0
        let afc = (p[3] >> 4) & 3
        var o = 4
        if afc == 2 || afc == 3 { o += 1 + Int(p[4]) }
        guard afc & 1 == 1, o < 188 else { return }
        let payload = Array(p[o...])
        if pid == 0 { if start { pat(payload) } }
        else if pid == pmtPID { if start { pmt(payload) } }
        else if let type = streams[pid] {
            if start {
                if let prev = pending.removeValue(forKey: pid) { out.append(PES(pid: pid, streamType: type, pts: prev.pts, dts: prev.dts, data: prev.data)) }
                guard let h = Self.pesHeader(payload) else { return }
                pending[pid] = (h.pts, h.dts, Data(payload[h.length...]))
            } else {
                pending[pid]?.data.append(contentsOf: payload)
            }
        }
    }

    private mutating func pat(_ s: [UInt8]) {
        guard let t = Self.section(s), t.count >= 12 else { return }
        var i = 8
        while i + 4 <= t.count - 4 {   // the CRC closes the section
            let program = Int(t[i]) << 8 | Int(t[i + 1])
            if program != 0 { pmtPID = Int(t[i + 2] & 0x1F) << 8 | Int(t[i + 3]); return }
            i += 4
        }
    }

    private mutating func pmt(_ s: [UInt8]) {
        guard let t = Self.section(s), t.count >= 16 else { return }
        var i = 12 + (Int(t[10] & 0x0F) << 8 | Int(t[11]))
        while i + 5 <= t.count - 4 {
            let type = t[i], pid = Int(t[i + 1] & 0x1F) << 8 | Int(t[i + 2])
            if type == 0x1B || type == 0x0F { streams[pid] = type }
            i += 5 + (Int(t[i + 3] & 0x0F) << 8 | Int(t[i + 4]))
        }
    }

    /// A PSI section after its pointer field, cut to its length.
    private static func section(_ s: [UInt8]) -> [UInt8]? {
        guard let ptr = s.first, s.count > Int(ptr) + 3 else { return nil }
        let t = Array(s[(Int(ptr) + 1)...])
        let len = Int(t[1] & 0x0F) << 8 | Int(t[2])
        return t.count >= len + 3 ? Array(t[..<(len + 3)]) : nil
    }

    private static func pesHeader(_ p: [UInt8]) -> (length: Int, pts: Int64?, dts: Int64?)? {
        guard p.count >= 9, p[0] == 0, p[1] == 0, p[2] == 1 else { return nil }
        let flags = p[7], len = 9 + Int(p[8])
        guard p.count >= len else { return nil }
        let pts = flags & 0x80 != 0 ? timestamp(p, 9) : nil
        let dts = flags & 0x40 != 0 ? timestamp(p, 14) : pts
        return (len, pts, dts)
    }

    private static func timestamp(_ p: [UInt8], _ i: Int) -> Int64 {
        Int64(p[i] & 0x0E) << 29 | Int64(p[i + 1]) << 22 | Int64(p[i + 2] & 0xFE) << 14 | Int64(p[i + 3]) << 7 | Int64(p[i + 4] >> 1)
    }

    // MARK: - Elementary streams

    /// H.264 Annex B: the NAL units between start codes.
    static func nalUnits(_ d: Data) -> [Data] {
        let b = [UInt8](d)
        var starts: [(at: Int, len: Int)] = []
        var i = 0
        while i + 3 <= b.count {
            if b[i] == 0, b[i + 1] == 0 {
                if b[i + 2] == 1 { starts.append((i, 3)); i += 3; continue }
                if i + 4 <= b.count, b[i + 2] == 0, b[i + 3] == 1 { starts.append((i, 4)); i += 4; continue }
            }
            i += 1
        }
        return starts.enumerated().compactMap { k, s in
            let from = s.at + s.len, to = k + 1 < starts.count ? starts[k + 1].at : b.count
            return to > from ? Data(b[from..<to]) : nil
        }
    }

    struct ADTSFrame { let sampleRate: Double; let channels: Int; let profile: Int; let payload: Data }

    /// AAC frames out of an ADTS run, without their headers.
    static func adtsFrames(_ d: Data) -> [ADTSFrame] {
        let b = [UInt8](d)
        let rates: [Double] = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]
        var out: [ADTSFrame] = []
        var i = 0
        while i + 7 <= b.count {
            guard b[i] == 0xFF, b[i + 1] & 0xF0 == 0xF0 else { i += 1; continue }
            let header = b[i + 1] & 1 == 1 ? 7 : 9
            let len = Int(b[i + 3] & 3) << 11 | Int(b[i + 4]) << 3 | Int(b[i + 5] >> 5)
            let rate = Int(b[i + 2] >> 2) & 0xF
            guard len > header, i + len <= b.count, rate < rates.count else { break }
            out.append(ADTSFrame(sampleRate: rates[rate], channels: Int(b[i + 2] & 1) << 2 | Int(b[i + 3] >> 6),
                                 profile: Int(b[i + 2] >> 6) + 1, payload: Data(b[(i + header)..<(i + len)])))
            i += len
        }
        return out
    }
}
