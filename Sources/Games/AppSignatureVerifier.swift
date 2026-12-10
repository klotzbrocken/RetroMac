import Foundation

/// Shared Gatekeeper verification for downloaded `.app` bundles before they are installed.
///
/// Downloads happen over the network (curl / GitHub / archive.org), so a MITM, CDN, DNS or
/// build-bot compromise could serve a malicious binary. Before trusting a bundle we require:
///   1. an intact, unmodified code signature (`codesign --verify --deep --strict`), and
///   2. Gatekeeper acceptance (`spctl --assess --type execute` → Developer ID + notarized).
/// Both must return exit status 0.
enum AppSignatureVerifier {
    /// The developer (Apple's team ID) behind a bundle ID, where a signed copy was read: any other
    /// developer can sign an app under the same bundle ID, but not with this team.
    /// shortcut: only these five were at hand, add one once its download has been read (codesign -dv).
    static let teams = [
        AppSettings.reframeBundleID: "FTJLR8JRNS",
        "de.maik.RetroFind": "FTJLR8JRNS",
        "info.filesmanager.Files": "AC5SJT236H",
        "org.vanderheiden.twinc": "T3FY6Z3LZD",
        "com.macsourceports.vkQuake": "9UY8SFDNQ8",
    ]

    /// Returns true only if the bundle at `path` passes both codesign and Gatekeeper checks.
    /// Runs synchronously (call off the main thread) and never blocks on the checks failing.
    static func verifyAppSignature(at path: String) -> Bool {
        func run(_ tool: String, _ args: [String]) -> Bool {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", path]) else { return false }
        return run("/usr/sbin/spctl", ["--assess", "--type", "execute", path])
    }

    /// The same for a bare program, which `spctl` does not judge: intact, signed with a Developer ID
    /// under `identifier`, by the developer in `teams` where one is known, and notarized.
    static func verifyProgram(at path: String, identifier: String) -> Bool {
        let team = teams[identifier].map { " and certificate leaf[subject.OU] = \"\($0)\"" } ?? ""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["--verify", "--strict", "--check-notarization",
                       "-R=notarized and anchor apple generic and identifier \"\(identifier)\" and certificate leaf[field.1.2.840.113635.100.6.1.13]" + team, path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Reads a bundle's code-signing identity via `codesign -dv --verbose=4` (which writes to
    /// stderr). Used to enforce a per-download allowlist so a compromised endpoint can't swap in a
    /// DIFFERENT (but still notarized) app. Returns nil fields when unsigned/unreadable.
    static func readIdentity(at path: String) -> (teamID: String?, bundleID: String?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["-dv", "--verbose=4", path]
        let err = Pipe()
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return (nil, nil) }
        // Read BEFORE waitUntilExit so a large output can't deadlock on a full pipe buffer.
        let data = (try? err.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        var team: String?
        var bundle: String?
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("TeamIdentifier=") {
                team = String(line.dropFirst("TeamIdentifier=".count)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("Identifier=") {
                bundle = String(line.dropFirst("Identifier=".count)).trimmingCharacters(in: .whitespaces)
            }
        }
        if team == "not set" { team = nil }   // codesign prints this for ad-hoc/unsigned
        return (team, bundle)
    }
}
