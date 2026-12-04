import AppKit

/// The drive's four sounds (Lastenheft 25, the recordings Maik passed on 3 December 2026): the
/// disk locking in, the head reading, the PC's and Atari's eject button, the Mac's motor pushing
/// it out. Part of the drive, so the crash sound setting does not silence them. One voice for
/// access: a second access while one plays starts nothing; an eject fades a running access out
/// first. Playback never holds up the copy, the eject or a message.
final class FloppySound {
    static let shared = FloppySound()

    enum Clip: String { case insert = "floppy-insert", access = "floppy-access", ejectManual = "floppy-eject-manual", ejectMac = "floppy-eject-mac" }

    private var cache: [Clip: Data] = [:]
    private var access: NSSound?
    /// Insert and eject each have their own voice: a disk swapped right after an eject is heard
    /// as both, not the eject cut off.
    private var voices: [Clip: NSSound] = [:]
    private var fade: Timer?

    func insert() { play(.insert) }

    /// Reading the directory or starting a read or write: one per job, never two at once.
    func accessDisk() {
        if access?.isPlaying == true { return }
        access = sound(.access)
        access?.play()
    }

    /// A long read or write: the head's sound over and over until it ends (the last pass plays out).
    func busy(_ on: Bool) {
        if on {
            access?.stop()
            access = sound(.access)
            access?.loops = true
            access?.play()
        } else {
            access?.loops = false
        }
    }

    /// The disk leaves the drive it was in: a Mac's motor or a button. A running access is faded
    /// out first (80 ms), then the eject sounds; the eject itself has already happened.
    func eject(mac: Bool) {
        let clip: Clip = mac ? .ejectMac : .ejectManual
        guard let a = access, a.isPlaying else { play(clip); return }
        fade?.invalidate()
        var steps = 4
        fade = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] t in
            steps -= 1; a.volume *= 0.5
            guard steps <= 0 else { return }
            a.stop(); t.invalidate(); self?.fade = nil
            self?.play(clip)
        }
    }

    private func play(_ clip: Clip) {
        voices[clip]?.stop()
        voices[clip] = sound(clip)
        voices[clip]?.play()
    }

    private func sound(_ clip: Clip) -> NSSound? {
        if cache[clip] == nil, let u = Bundle.main.resourceURL?.appendingPathComponent("Crashes/\(clip.rawValue).wav") {
            cache[clip] = try? Data(contentsOf: u)
        }
        guard let d = cache[clip], let s = NSSound(data: d) else { return nil }
        s.volume = 0.6
        return s
    }
}
