import Foundation

/// What the nine-pin printer sounds like printing a page, made from the page's own dots
/// (Konzept 23: the sound follows the lines actually printed). Each head pass runs only from the
/// first to the last struck column, at 12 inches a second; every column fires its pins as a
/// short metal tick, louder the more pins strike, so text rattles and solid black screams; the
/// carriage motor hums under it; a pass with nothing to print is skipped; each band ends with
/// the line feed's thunk. The picture never depends on it: sound off prints the same dots.
enum DotMatrixSound {
    /// The head's travel while printing: 12 inches a second at 144 columns an inch.
    static let columnsPerSecond = 12.0 * Double(DotMatrix.dpi)
    static let lineFeed = 0.035

    struct Timeline {
        /// When each band (eight rows) is done, in seconds from the start: the animation follows it.
        let bandEnds: [Double]
        let duration: Double
        /// Per band the columns the head crosses (nil: a blank band, only fed), and the page's width
        /// in columns: the carriage's way, on the same clock as the sound.
        var spans: [ClosedRange<Int>?] = []
        var columns = 1

        /// Where the head is at `t`, 0 the page's left edge and 1 its right: across a band's struck
        /// columns while it strikes, left to right as the sound has it, back to the next band's
        /// first column during the feed.
        func head(at t: Double) -> Double {
            guard let i = bandEnds.firstIndex(where: { $0 > t }), spans.indices.contains(i) else {
                return Double(spans.last??.upperBound ?? 0) / Double(columns)
            }
            let start = i == 0 ? 0 : bandEnds[i - 1]
            guard let span = spans[i] else { return Double(spans[..<i].last { $0 != nil }??.upperBound ?? 0) / Double(columns) }
            let strike = Double(span.count) / columnsPerSecond
            if t - start < strike { return (Double(span.lowerBound) + (t - start) * columnsPerSecond) / Double(columns) }
            let next = spans[(i + 1)...].first { $0 != nil } ?? nil
            let k = min(1, (t - start - strike) / lineFeed)
            let to = Double(next?.lowerBound ?? span.upperBound)
            return (Double(span.upperBound) + (to - Double(span.upperBound)) * k) / Double(columns)
        }
    }

    /// The passes' timing for a page's dots.
    static func timeline(w: Int, h: Int, bits: [Bool]) -> Timeline {
        var t = 0.0, ends: [Double] = [], spans: [ClosedRange<Int>?] = []
        for band in passes(w: w, h: h, bits: bits) {
            if let span = band.span { t += Double(span.count) / columnsPerSecond }
            t += lineFeed
            ends.append(t); spans.append(band.span)
        }
        return Timeline(bandEnds: ends, duration: t, spans: spans, columns: max(1, w))
    }

    /// The line feed's thunk alone, for the paper fed by hand.
    static let feedPulse: Data = {
        var samples = [Float](repeating: 0, count: Int(0.12 * CrashSound.sampleRate))
        CrashSound.thud(&samples, at: 0, hz: 170, length: lineFeed, strength: 0.12)
        return CrashSound.wav(samples)
    }()

    /// Per band: the pins fired in each column, and the columns the head has to cross.
    static func passes(w: Int, h: Int, bits: [Bool]) -> [(pins: [UInt8], span: ClosedRange<Int>?)] {
        stride(from: 0, to: h, by: DotMatrix.band).map { top in
            var pins = [UInt8](repeating: 0, count: w)
            for y in top..<min(h, top + DotMatrix.band) {
                let row = y * w
                for x in 0..<w where bits[row + x] { pins[x] += 1 }
            }
            guard let first = pins.firstIndex(where: { $0 > 0 }), let last = pins.lastIndex(where: { $0 > 0 }) else { return (pins, nil) }
            return (pins, first...last)
        }
    }

    /// The page printed, as a WAV.
    static func wav(w: Int, h: Int, bits: [Bool]) -> Data? {
        let rate = CrashSound.sampleRate
        let bands = passes(w: w, h: h, bits: bits)
        let tl = timeline(w: w, h: h, bits: bits)
        var samples = [Float](repeating: 0, count: Int((tl.duration + 0.3) * rate))
        var rng = SystemRandomNumberGenerator()
        // One pin strike: a 3.1 kHz ring that dies in a few milliseconds.
        let tickLength = Int(0.004 * rate)
        let tick = (0..<tickLength).map { k in Float(sin(2 * .pi * 3_100 * Double(k) / rate) * exp(-Double(k) / (Double(tickLength) * 0.25))) }
        var t = 0.0
        for band in bands {
            if let span = band.span {
                let length = Double(span.count) / columnsPerSecond
                CrashSound.whirr(&samples, from: t, length: length, hz: 95, rise: 1.0, strength: 0.05, rng: &rng)
                for x in span where band.pins[x] > 0 {
                    let at = Int((t + Double(x - span.lowerBound) / columnsPerSecond) * rate)
                    let amp = 0.05 + 0.03 * Float(band.pins[x])
                    for k in 0..<tickLength where at + k < samples.count { samples[at + k] += tick[k] * amp }
                }
                t += length
            }
            CrashSound.thud(&samples, at: t, hz: 170, length: lineFeed, strength: 0.12)
            t += lineFeed
        }
        CrashSound.fadeOut(&samples, seconds: 0.05)
        return CrashSound.wav(samples)
    }
}
