import AVFoundation
import AppKit
import Combine
import CryptoKit

/// Microsoft's own sounds for the Windows themes: start-up, shut down, log on and off, a device in
/// or out, and the Recycle Bin emptied. RetroMac ships none of them. On the user's click they come
/// once from the all-windows-sounds collection on GitHub, at one commit, and each file is kept only
/// if it matches its hash, the way the Office Assistants are fetched (`AgentCharacter.download`).
/// A Windows version plays only the events its own default scheme had a sound for.
final class WindowsSounds: ObservableObject {
    static let shared = WindowsSounds()

    /// The six choices in Settings ▸ Sounds; `device` plays one file for in and one for out.
    enum Event: String, CaseIterable { case startup, shutdown, logon, logoff, device, recycle }

    static let repository = "MCPlayer2015/all-windows-sounds"
    static let commit = "7f7a0402f8ebb31c9261ace76fbe644e2232a59f"

    /// The folder in the collection whose sounds each Windows theme plays.
    static let folders: [String: String] = [
        "com.retromac.microsoft.windows31": "(1992) Windows 3x",
        "com.retromac.microsoft.windows95": "(1995) Windows 95",
        "com.retromac.microsoft.windows-nt4-workstation": "(1996) Windows NT 4.0",
        "com.retromac.microsoft.windows98": "(1998) Windows 98",
        "com.retromac.microsoft.gaming-pc-1999": "(1998) Windows 98",
        "com.retromac.microsoft.windowsme": "(2000) Windows Me",
        "com.retromac.microsoft.windows2000": "(2000) Windows 2000 (RTM)",
        "com.retromac.microsoft.windowsxp": "(2001) Windows XP",
        "com.retromac.microsoft.windowsxp-aqua": "(2001) Windows XP",
        "com.retromac.microsoft.longhorn4051": "(2001) Windows XP",
        "com.retromac.microsoft.windowsvista": "(2006) Windows Vista",
        "com.retromac.microsoft.windows7": "(2009) Windows 7",
    ]

    /// Each folder's file per sound (the events, with `deviceIn` and `deviceOut` for `device`), as
    /// the version's default scheme assigned them; a sound it lacked has no entry.
    static func folder(_ themeID: String?) -> String? { ThemeManager.hostID(themeID).flatMap { folders[$0] } }

    static let catalog: [String: [String: String]] = [
        "(1992) Windows 3x": ["startup": "TADA.WAV", "shutdown": "CHIMES.WAV"],
        "(1995) Windows 95": ["startup": "The Microsoft Sound.wav", "shutdown": "TADA.WAV"],
        "(1996) Windows NT 4.0": ["startup": "The Microsoft Sound.wav", "shutdown": "Windows NT Logoff Sound.wav", "logon": "Windows NT Logon Sound.wav", "logoff": "Windows NT Logoff Sound.wav"],
        "(1998) Windows 98": ["startup": "The Microsoft Sound.wav", "shutdown": "LOGOFF.WAV", "recycle": "RECYCLE.WAV"],
        "(2000) Windows Me": ["startup": "The Microsoft Sound.wav", "shutdown": "LOGOFF.WAV", "recycle": "RECYCLE.WAV"],
        "(2000) Windows 2000 (RTM)": ["startup": "Windows Logon Sound.wav", "shutdown": "Windows Logoff Sound.wav", "logon": "Windows Logon Sound.wav", "logoff": "Windows Logoff Sound.wav", "recycle": "recycle.wav"],
        "(2001) Windows XP": ["startup": "Windows XP Startup.wav", "shutdown": "Windows XP Shutdown.wav", "logon": "Windows XP Logon Sound.wav", "logoff": "Windows XP Logoff Sound.wav", "deviceIn": "Windows XP Hardware Insert.wav", "deviceOut": "Windows XP Hardware Remove.wav", "recycle": "Windows XP Recycle.wav"],
        "(2006) Windows Vista": ["startup": "Windows Startup.wav", "shutdown": "Windows Shutdown.wav", "logon": "Windows Logon Sound.wav", "logoff": "Windows Logoff Sound.wav", "deviceIn": "Windows Hardware Insert.wav", "deviceOut": "Windows Hardware Remove.wav", "recycle": "Windows Recycle.wav"],
        "(2009) Windows 7": ["startup": "Startup.wav", "shutdown": "Windows Shutdown.wav", "logon": "Windows Logon Sound.wav", "logoff": "Windows Logoff Sound.wav", "deviceIn": "Windows Hardware Insert.wav", "deviceOut": "Windows Hardware Remove.wav", "recycle": "Windows Recycle.wav"],
    ]

    /// SHA-256 of every file at `commit`.
    static let hashes: [String: String] = [
        "(1992) Windows 3x/CHIMES.WAV": "84798041819704f56ec141ecf2cdc12b95eb8b2c5b4315ba84cab89b820e6060",
        "(1992) Windows 3x/TADA.WAV": "e78187f27ea746aee7ceda0d8daf701d8d3dc469b24c7b25b71fa32bf773b136",
        "(1995) Windows 95/TADA.WAV": "c6b2bb8ecda2d00b2ccb994377427585461256500a3dd03780edb46905c94047",
        "(1995) Windows 95/The Microsoft Sound.wav": "9d667f61d830fc908405d2392a2d695abd046437a2859e9289984fae2e62c0a2",
        "(1996) Windows NT 4.0/The Microsoft Sound.wav": "9d667f61d830fc908405d2392a2d695abd046437a2859e9289984fae2e62c0a2",
        "(1996) Windows NT 4.0/Windows NT Logoff Sound.wav": "b9fdedcf89a4ba4f75ff926b998a63280fa62bd63d7b48d48650fb0e22e135f3",
        "(1996) Windows NT 4.0/Windows NT Logon Sound.wav": "dcfe8d9dfdc5e0e2a52f1697b29ef694b50b828810af3f39d6d9ec98f629ebd4",
        "(1998) Windows 98/LOGOFF.WAV": "7c8127001d7574113bcdb50a9ac76d55641e9aff215af65fa6dd9abae9ce5694",
        "(1998) Windows 98/RECYCLE.WAV": "94b978244f9184b6792271c48fb3372dcc35f11c3d826c663c5973336acae010",
        "(1998) Windows 98/The Microsoft Sound.wav": "fc18b965c256f40645d903c1d66dd0e39eb9d1be4136c56bec0b0672f8ce55fb",
        "(2000) Windows 2000 (RTM)/Windows Logoff Sound.wav": "0339f398777e4d2bafc5456b75a29d41047bb8b0d437786777ad9937b9465e88",
        "(2000) Windows 2000 (RTM)/Windows Logon Sound.wav": "fa15f2b4cb3b45b38f315b2f68051676c6c21a88259a2660a0fe35343de60e26",
        "(2000) Windows 2000 (RTM)/recycle.wav": "94b978244f9184b6792271c48fb3372dcc35f11c3d826c663c5973336acae010",
        "(2000) Windows Me/LOGOFF.WAV": "773658340498461fe89d8428a26ee3c5201e119ad6a7746d6037c0bdac5b283d",
        "(2000) Windows Me/RECYCLE.WAV": "94b978244f9184b6792271c48fb3372dcc35f11c3d826c663c5973336acae010",
        "(2000) Windows Me/The Microsoft Sound.wav": "676ae01f516df0c27a1f9b18ee29e6c5ac1d120e7baa08282d879f6fb2275aa1",
        "(2001) Windows XP/Windows XP Hardware Insert.wav": "a3e44db9179591a705baed6daa00efb988197c0698a9747980126d5939e9d506",
        "(2001) Windows XP/Windows XP Hardware Remove.wav": "c4d09c6ad6a9090c4e611330a7501f7a84abc7c777c6e3d1915179f8d1ed45f3",
        "(2001) Windows XP/Windows XP Logoff Sound.wav": "e0c0e5dea2550c8f235c0bb1584d9011a35ca23bc18597bf7ac6581efcd7b7aa",
        "(2001) Windows XP/Windows XP Logon Sound.wav": "8d71fba4267fb3454030c7289079421a08fc3e773caa47107d832f855ae85396",
        "(2001) Windows XP/Windows XP Recycle.wav": "a8a7028f9fe989cdde61bf22b73f0ff23ae291dbf8e056bb09682a7487c49ad7",
        "(2001) Windows XP/Windows XP Shutdown.wav": "3d937337075a647950f6aa557bca23dea6e17cf6d14814ca7dbc55b827678a0b",
        "(2001) Windows XP/Windows XP Startup.wav": "8f859ebb90247036ced11db854848abe1434dc3ffdfa5795f7c5f06db9a423d5",
        "(2006) Windows Vista/Windows Hardware Insert.wav": "2536d34c366b343cc07b53850ae800fadc608149fe4d04357fefa80b447a1c1e",
        "(2006) Windows Vista/Windows Hardware Remove.wav": "fe1ad6c8b2fdbb60b7c3b5f5303165f713745f05aaf85e0bd358eb3b81700e98",
        "(2006) Windows Vista/Windows Logoff Sound.wav": "1e52df819839e301a2145a373440153422fef3a1ec2bae7e1268c9aba8d32803",
        "(2006) Windows Vista/Windows Logon Sound.wav": "2188c09d0cf64b7eb870c67ce3dd09167589e9d286f488742b2342571d0f8a99",
        "(2006) Windows Vista/Windows Recycle.wav": "f1eb9d205799a5b803b1df4de4e8feb54acd1a9ac9f3732b1a17a0cff02d71a7",
        "(2006) Windows Vista/Windows Shutdown.wav": "a17d556b4744e1578f8e110f60e3c32c44ccdf99107c67cc5fda7da68cf210db",
        "(2006) Windows Vista/Windows Startup.wav": "1d31bad8d79ff31b7917c7290c8b96aa5f3b45a984313247b23c6996c7a29ade",
        "(2009) Windows 7/Startup.wav": "9ece87e8dd7f2633a29fc97a2a3953aeb07e03a9ed8ef3ad3a87b96ea4e812fe",
        "(2009) Windows 7/Windows Hardware Insert.wav": "2536d34c366b343cc07b53850ae800fadc608149fe4d04357fefa80b447a1c1e",
        "(2009) Windows 7/Windows Hardware Remove.wav": "fe1ad6c8b2fdbb60b7c3b5f5303165f713745f05aaf85e0bd358eb3b81700e98",
        "(2009) Windows 7/Windows Logoff Sound.wav": "5be225a34e03182028c69ae0cdda13e3beb491d1c10674e043b5cb7329326a7b",
        "(2009) Windows 7/Windows Logon Sound.wav": "3d9908bad270909fc063e4cf26e9da35cf5c36bc3074fe6fc9a50ebc7777227e",
        "(2009) Windows 7/Windows Recycle.wav": "f1eb9d205799a5b803b1df4de4e8feb54acd1a9ac9f3732b1a17a0cff02d71a7",
        "(2009) Windows 7/Windows Shutdown.wav": "76a53d12ace9bb89b424da5e419fe25a06725d80d13901b12d190b24d9a4edbd",
    ]

    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RetroMac/WindowsSounds")
    }
    static func remoteURL(_ path: String) -> URL {
        URL(string: "https://raw.githubusercontent.com/\(repository)/\(commit)/")!
            .appendingPathComponent(path)
    }
    static func verify(_ data: Data, path: String) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == hashes[path]
    }
    /// The file `key` of the theme `themeID`, where its version had one and it is here.
    static func file(_ key: String, themeID: String?) -> URL? {
        guard let folder = folder(themeID), let name = catalog[folder]?[key] else { return nil }
        let url = root.appendingPathComponent(folder).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    static var bytes: Int { 8_538_556 }

    @Published private(set) var installed = WindowsSounds.allHere()
    @Published private(set) var downloading = false
    @Published private(set) var failed = false

    private static func allHere() -> Bool {
        hashes.keys.allSatisfy { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
    }

    /// Fetches all of them; nothing is kept unless every file matches its hash.
    func download() {
        guard !downloading else { return }
        downloading = true; failed = false
        let group = DispatchGroup(), lock = NSLock()
        var got: [String: Data] = [:]
        for path in Self.hashes.keys {
            group.enter()
            URLSession.shared.dataTask(with: Self.remoteURL(path)) { data, response, _ in
                if let data, (response as? HTTPURLResponse)?.statusCode == 200, Self.verify(data, path: path) {
                    lock.lock(); got[path] = data; lock.unlock()
                }
                group.leave()
            }.resume()
        }
        group.notify(queue: .main) { [self] in
            downloading = false
            guard got.count == Self.hashes.count else {
                NSLog("[WindowsSounds] download failed (\(got.count)/\(Self.hashes.count) verified)")
                failed = true; return
            }
            do {
                for (path, data) in got {
                    let url = Self.root.appendingPathComponent(path)
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: url, options: .atomic)
                }
                installed = true
            } catch {
                NSLog("[WindowsSounds] could not save: \(error.localizedDescription)")
                failed = true
            }
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: Self.root)
        installed = Self.allHere()
    }

    // MARK: Playing

    private var players: [AVAudioPlayer] = []
    private var lastPlayed: [String: CFAbsoluteTime] = [:]

    /// Whether `event` may sound now: on in Settings, the sounds not off or paused, nobody recording
    /// or watching the screen, and macOS playing interface sounds (as the device chime asks).
    static func allowed(_ event: Event, _ p: SoundPrefs) -> Bool {
        p.enabled && p.windows[keyPath: event.choice] && !SoundEngine.shared.held && DeviceSounds.uiSoundsOn
            && !(p.pauseOnRecording && SoundEngine.inputInUse()) && !(p.pauseOnScreenSharing && SoundEngine.screenShared())
    }

    /// Plays the active Windows theme's sound for `key` (an event, or `deviceIn`/`deviceOut`);
    /// false when it has none or may not play. Seconds it lasts, through `duration`.
    @discardableResult
    func play(_ key: String, event: Event, themeID: String? = nil, force: Bool = false) -> Bool {
        let p = AppSettings.shared.sounds
        guard force || Self.allowed(event, p),
              let url = Self.file(key, themeID: themeID ?? ThemeManager.shared.activeTheme?.config.id),
              let player = try? AVAudioPlayer(contentsOf: url) else { return false }
        // One sound per key per two seconds: emptying through RetroMac and the Finder's notice are one event.
        let now = CFAbsoluteTimeGetCurrent()
        guard force || now - (lastPlayed[key] ?? 0) > 2 else { return true }
        lastPlayed[key] = now
        player.volume = Float(p.volume)
        player.play()
        players.append(player)
        DispatchQueue.main.asyncAfter(deadline: .now() + player.duration + 0.5) { [weak self] in
            self?.players.removeAll { !$0.isPlaying }
        }
        lastDuration = player.duration
        return true
    }
    private(set) var lastDuration: TimeInterval = 0

    // MARK: When

    private var subs: Set<AnyCancellable> = []
    /// The Windows theme that is on, by id; nil while none is.
    private var current: String?
    private var trashEmpty: Bool?

    private static func windowsThemeOn() -> String? {
        guard AppSettings.shared.dockEnabled, let id = ThemeManager.shared.activeTheme?.config.id, folder(id) != nil else { return nil }
        return id
    }

    /// Called once at launch.
    func start() {
        guard subs.isEmpty else { return }
        NotificationCenter.default.publisher(for: .dockThemeChanged).sink { [weak self] _ in self?.themeChanged() }.store(in: &subs)
        AppSettings.shared.$dockEnabled.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.themeChanged() }
        }.store(in: &subs)
        let dist = DistributedNotificationCenter.default()
        dist.publisher(for: .init("com.apple.screenIsLocked")).sink { [weak self] _ in
            if let id = self?.current { self?.play("logoff", event: .logoff, themeID: id) }
        }.store(in: &subs)
        dist.publisher(for: .init("com.apple.screenIsUnlocked")).sink { [weak self] _ in
            if let id = self?.current { self?.play("logon", event: .logon, themeID: id) }
        }.store(in: &subs)
        dist.publisher(for: .init("com.apple.finder.trashdirectory.changed")).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.trashChanged() }.store(in: &subs)
        themeChanged()
    }

    private var startupTry = 0

    private func themeChanged() {
        let now = Self.windowsThemeOn()
        guard now != current else { return }
        let before = current
        current = now
        if let now {
            trashEmpty = nil
            if installed && AppSettings.shared.sounds.windows.recycle { TrashState.isEmpty { [weak self] in self?.trashEmpty = $0 } }
            // After the boot screen, when the desktop is there, as Windows played it.
            startupTry += 1
            let attempt = startupTry
            func whenBooted(_ n: Int) {
                guard attempt == startupTry, current == now else { return }
                if SplashController.shared.isPresenting && n < 240 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { whenBooted(n + 1) }
                } else {
                    play("startup", event: .startup, themeID: now)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { whenBooted(0) }
        } else if let before {
            play("shutdown", event: .shutdown, themeID: before)
        }
    }

    private func trashChanged() {
        guard current != nil, installed, AppSettings.shared.sounds.windows.recycle else { return }
        TrashState.invalidate()
        TrashState.isEmpty { [weak self] empty in
            guard let self else { return }
            if empty && self.trashEmpty == false { self.emptied() }
            self.trashEmpty = empty
        }
    }

    /// The Trash was emptied, through RetroMac or the Finder.
    func emptied() {
        trashEmpty = true
        play("recycle", event: .recycle)
    }

    /// RetroMac quits: the shut-down sound, and how long to wait for it (at most five seconds).
    func quitting() -> TimeInterval {
        guard let id = current, play("shutdown", event: .shutdown, themeID: id) else { return 0 }
        return min(lastDuration, 5)
    }
}

/// Which of the six the user wants; all on once the sounds are here.
struct WindowsSoundChoices: Codable, Equatable {
    var startup = true, shutdown = true, logon = true, logoff = true, device = true, recycle = true
}

extension WindowsSounds.Event {
    /// Its switch among AppSettings, for Complete the look's draft.
    var setting: ReferenceWritableKeyPath<AppSettings, Bool> { (\AppSettings.sounds.windows).appending(path: choice) }
    var choice: WritableKeyPath<WindowsSoundChoices, Bool> {
        switch self {
        case .startup: return \.startup
        case .shutdown: return \.shutdown
        case .logon: return \.logon
        case .logoff: return \.logoff
        case .device: return \.device
        case .recycle: return \.recycle
        }
    }
}
