import Foundation
import Security

final class LicenseManager: ObservableObject {
    static let shared = LicenseManager()

    // MARK: - Configuration
    static let gumroadProductID = "CgpY00IEkPvaLvnOJXk26g=="
    static let purchaseURL = "https://klotzzy2.gumroad.com/l/retromac-licence"
    static let kofiURL = "https://ko-fi.com/N4N11K1NC"

    // Basic presets — always free, no license needed
    static let freePresetIDs: Set<String> = [
        "passthrough",
        "crt-lite",          // CRT Lite — transparent overlay, no screen recording
        "lcd-lite",          // LCD Lite — standard TFT pixel grid
        "lcd-retro-lite",    // LCD Retro Lite — chunky early-2000s TN panel
        "lcd-sharp-lite",    // LCD Sharp Lite — fine IPS-style grid
        "lcd-broken-lite",   // LCD Broken Lite — damaged LCD panel
        "bw-lite",           // B&W Lite — grayscale + film grain overlay
        "mac-glass-lite",    // Macintosh Glass — tube glass at the edge
        "mac-glass-bw-lite", // the same in grayscale
        "amber-lite",        // Amber Lite — amber phosphor monitor overlay
        "green-lite",        // Green Lite — green phosphor terminal overlay
        "vhs-lite",          // VHS Lite — transparent overlay, no screen recording
        "scanlines-lite",    // Scanlines Lite — transparent overlay, no screen recording
        "grain-lite",        // Film Scratches Lite — scratches, dust, flicker
        "crt-royale-lite",   // CRT Royale
        "trinitron-tv",      // Sony Trinitron
        "ntsc",              // NTSC
        "pal",               // PAL
        "aqua",              // macOS Aqua
        "vhs",               // VHS
        "lcd-grid",          // Retro LCD
        "vcr-tracking",      // VCR
        "mac-classic",       // Macintosh Classic
        "gameboy",           // Game Boy
        "amber-monitor",     // Amber Monitor
    ]

    /// Returns a random free preset ID for the "Surprise" feature
    static var surprisePresetID: String {
        freePresetIDs.filter { $0 != "passthrough" }.randomElement() ?? "crt-royale-lite"
    }

    /// What the licence unlocks BESIDES the presets.
    ///
    /// `freePresetIDs` above only covers presets, so every other paid feature used to be an
    /// ad-hoc `isLicensed` check at each call site — and every place that shows a lock or
    /// lists what you get had to remember on its own. It didn't: the Virtual Camera row never
    /// got a lock, and Live Wallpaper appeared in none of the three licence blurbs. One list,
    /// so the next feature can't drift the same way.
    struct PremiumFeature {
        let name: String
        let symbol: String
    }
    static let premiumFeatures: [PremiumFeature] = [
        PremiumFeature(name: "Live Wallpaper", symbol: "photo.on.rectangle.angled"),
        PremiumFeature(name: "Virtual Camera", symbol: "camera.fill"),
        PremiumFeature(name: "Retro Crashes", symbol: "exclamationmark.triangle.fill"),
        PremiumFeature(name: "Dot Matrix Printer", symbol: "printer.dotmatrix"),
        PremiumFeature(name: "Remote Play", symbol: "qrcode"),
    ]

    /// A feature's name, with a padlock appended while it's locked — e.g. "Live Camera 🔒".
    /// Use this everywhere a paid feature is labelled, so the two never disagree again.
    func label(_ name: String) -> String {
        isLicensed ? L(name) : "\(L(name)) \u{1F512}"
    }

    /// What a licence gets you, in one sentence — presets plus everything in `premiumFeatures`.
    /// Welcome, About and Settings each used to word this themselves, so each was wrong in a
    /// different way: none mentioned Live Wallpaper, and only one mentioned the camera.
    static var unlockSummary: String {
        let items = [String(format: L("all %d presets"), PresetRegistry.builtinPresets.count)]   // your own shaders are free
            + premiumFeatures.map { L($0.name) }
        guard let last = items.last, items.count > 1 else { return String(format: L("Unlock %@"), items.first ?? "") }
        return String(format: L("Unlock %@"), items.dropLast().joined(separator: L(", ")) + L(" & ") + last)
    }

    /// Licensed-state heading. Deliberately not "All Presets Unlocked": that framed the licence
    /// as a presets-only deal, which stopped being true once the camera and Live Wallpaper
    /// were gated behind it.
    static var unlockedTitle: String { L("Everything Unlocked") }

    private let defaults = UserDefaults.standard
    private let licenseKeyKey = "licenseKey"
    private let licenseEmailKey = "licenseEmail"
    private let licenseValidKey = "licenseValid"
    private let lastValidationKey = "lastLicenseValidation"

    @Published var licenseKey: String
    @Published var licenseEmail: String
    @Published var isLicensed: Bool
    @Published var validationError: String?
    @Published var isValidating = false

    /// All presets unlocked (licensed)
    var hasAllPresets: Bool { isLicensed }

    /// Check if a specific preset is available
    func isPresetAvailable(_ presetID: String) -> Bool {
        if isLicensed { return true }
        if presetID.hasPrefix("custom:") { return true }  // user's own shaders are always available
        if PaperLook.isPaper(presetID) { return true }      // Paper, like the Lite overlays it stands beside
        return Self.freePresetIDs.contains(presetID)
    }

    /// Whether the recurring coffee/unlock page should appear (unlicensed + 30-day ack window).
    var shouldShowCoffee: Bool {
        if isLicensed { return false }
        if let ack = AppSettings.shared.coffeeAckDate {
            let days = Calendar.current.dateComponents([.day], from: ack, to: Date()).day ?? 0
            return days >= 30
        }
        return true
    }

    init() {
        // Migrate key and email from UserDefaults to the Keychain (one-time). The old copy goes
        // only once the Keychain holds it; until then it is read from where it is.
        for k in [licenseKeyKey, licenseEmailKey] {
            let legacy = UserDefaults.standard.string(forKey: k)
            if Self.migrate(legacy: legacy, read: { Self.keychainRead(key: k) }, save: { Self.keychainSave(key: k, value: $0) }) {
                UserDefaults.standard.removeObject(forKey: k)
                print("[License] Migrated \(k) from UserDefaults to Keychain")
            }
        }

        licenseKey = Self.keychainLoad(key: licenseKeyKey) ?? UserDefaults.standard.string(forKey: licenseKeyKey) ?? ""
        licenseEmail = Self.keychainLoad(key: licenseEmailKey) ?? UserDefaults.standard.string(forKey: licenseEmailKey) ?? ""
        isLicensed = defaults.bool(forKey: licenseValidKey)

        // Re-validate periodically (every 7 days)
        if isLicensed, let lastValidation = defaults.object(forKey: lastValidationKey) as? Date {
            let daysSince = Calendar.current.dateComponents([.day], from: lastValidation, to: Date()).day ?? 0
            if daysSince > 7 {
                revalidate()
            }
        }
    }

    /// What the Keychain answered: the value, no such item, or no answer (locked, denied).
    enum KeychainRead: Equatable { case value(String), missing, unavailable }

    /// Whether a value left in UserDefaults may be removed: the Keychain holds that very value,
    /// already or now. A Keychain that is locked or refuses, or holds another value, keeps the
    /// old copy where it is.
    static func migrate(legacy: String?, read: () -> KeychainRead, save: (String) -> Bool) -> Bool {
        guard let legacy, !legacy.isEmpty else { return false }
        switch read() {
        case .value(let v): return v == legacy
        case .unavailable: return false
        case .missing: return save(legacy) && read() == .value(legacy)
        }
    }

    // MARK: - Activation

    func activate(key: String, completion: @escaping (Bool, String?) -> Void) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            completion(false, L("Please enter a license key."))
            return
        }

        isValidating = true
        validationError = nil

        verifyWithGumroad(key: trimmedKey) { [weak self] success, email, error, _ in
            DispatchQueue.main.async {
                self?.isValidating = false
                if success {
                    self?.licenseKey = trimmedKey
                    self?.licenseEmail = email ?? ""
                    self?.isLicensed = true
                    self?.validationError = nil
                    self?.saveLicense()
                    print("[License] Activated")   // without the address: the log goes into bug reports
                } else {
                    self?.validationError = error ?? L("Validation failed")
                    print("[License] Activation failed: \(error ?? "unknown")")
                }
                completion(success, error)
            }
        }
    }

    func deactivate() {
        licenseKey = ""
        licenseEmail = ""
        isLicensed = false
        validationError = nil
        Self.keychainDelete(key: licenseKeyKey)
        Self.keychainDelete(key: licenseEmailKey)
        defaults.set(false, forKey: licenseValidKey)
        defaults.removeObject(forKey: lastValidationKey)
        print("[License] Deactivated")
    }

    private func revalidate() {
        guard !licenseKey.isEmpty else { return }
        let key = licenseKey
        verifyWithGumroad(key: key) { [weak self] valid, _, error, definitive in
            DispatchQueue.main.async {
                // An answer about a key replaced or removed meanwhile says nothing about this one.
                guard let self = self, Self.answerApplies(checked: key, current: self.licenseKey) else { return }
                if valid {
                    // Refresh the timestamp so we don't re-check on every launch past the 7-day mark.
                    self.defaults.set(Date(), forKey: self.lastValidationKey)
                } else if definitive {
                    // The server says this license is no longer valid (refunded / chargebacked /
                    // unknown key) — revoke access. Transient failures fall through and keep status.
                    self.isLicensed = false
                    self.defaults.set(false, forKey: self.licenseValidKey)
                    self.validationError = error
                    print("[License] Revoked on revalidation: \(error ?? "invalid")")
                } else {
                    print("[License] Revalidation deferred (transient): \(error ?? "unknown")")
                }
            }
        }
    }

    static func answerApplies(checked: String, current: String) -> Bool { checked == current }

    private func saveLicense() {
        // The licence counts even when the Keychain refuses; the key then lives in memory for
        // this run, and the log says why it will be asked for again.
        if !Self.keychainSave(key: licenseKeyKey, value: licenseKey) { print("[License] Keychain refused the key") }
        if !Self.keychainSave(key: licenseEmailKey, value: licenseEmail) { print("[License] Keychain refused the email") }
        defaults.set(true, forKey: licenseValidKey)
        defaults.set(Date(), forKey: lastValidationKey)
    }

    // MARK: - Keychain

    private static let keychainService = "com.retromac.app.license"

    /// Updates the item in place, or adds it; never deletes first, so a failed write keeps the old one.
    @discardableResult
    private static func keychainSave(key: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: key
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { print("[License] Keychain update failed: \(status)"); return false }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        let added = SecItemAdd(addQuery as CFDictionary, nil)
        if added != errSecSuccess { print("[License] Keychain add failed: \(added)") }
        return added == errSecSuccess
    }

    private static func keychainLoad(key: String) -> String? {
        if case .value(let v) = keychainRead(key: key) { return v }
        return nil
    }

    private static func keychainRead(key: String) -> KeychainRead {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data, let s = String(data: data, encoding: .utf8) else { return .unavailable }
        return .value(s)
    }

    private static func keychainDelete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Gumroad API

    /// Pure decode of a Gumroad verify response. `definitive` = the server returned a clear verdict
    /// (valid, refunded, chargebacked, or `success:false`) → callers may act on it (activate / revoke).
    /// It is `false` only for transient failures (network / unparsable body), which must NOT be
    /// treated as "license invalid". `internal` so it can be unit-tested without a network call.
    static func parseGumroad(_ json: [String: Any], status: Int = 200) -> (valid: Bool, email: String?, error: String?, definitive: Bool) {
        // A server in trouble or throttling says nothing about the licence, whatever its body holds.
        if status == 429 || (500...599).contains(status) {
            return (false, nil, String(format: L("Network error: %@"), "HTTP \(status)"), false)
        }
        // No boolean `success` field ⇒ not a real Gumroad verdict (proxy/error page): treat as
        // transient so we never revoke a paying user on a malformed-but-parseable response.
        guard let success = json["success"] as? Bool else {
            return (false, nil, L("Invalid response"), false)
        }
        guard success else {
            let message = json["message"] as? String ?? L("Invalid license key")
            return (false, nil, message, true)   // server verdict: definitively invalid
        }
        let purchase = json["purchase"] as? [String: Any]
        if let refunded = purchase?["refunded"] as? Bool, refunded {
            return (false, nil, L("This license has been refunded."), true)
        }
        if let chargebacked = purchase?["chargebacked"] as? Bool, chargebacked {
            return (false, nil, L("This license has been chargebacked."), true)
        }
        return (true, purchase?["email"] as? String, nil, true)
    }

    private func verifyWithGumroad(key: String, completion: @escaping (Bool, String?, String?, Bool) -> Void) {
        guard let url = URL(string: "https://api.gumroad.com/v2/licenses/verify") else {
            completion(false, nil, L("Invalid API URL"), true)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        func formEncode(_ s: String) -> String {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        let body = "product_id=\(formEncode(Self.gumroadProductID))&license_key=\(formEncode(key))"
        request.httpBody = body.data(using: .utf8)

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(false, nil, String(format: L("Network error: %@"), error.localizedDescription), false)   // transient — keep status
                return
            }

            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(false, nil, L("Invalid response"), false)   // transient — keep status
                return
            }

            let r = Self.parseGumroad(json, status: (response as? HTTPURLResponse)?.statusCode ?? 200)
            completion(r.valid, r.email, r.error, r.definitive)
        }.resume()
    }
}
