import Foundation

/// What `/usr/bin/defaults` does for the settings RetroMac touches, without starting a process for
/// each: a theme switch reads and writes a good dozen, one after the other, while the screen is
/// dark. Same place (this user, any host), same answers: a read gives the text `defaults` prints,
/// a missing key is a failure for a read and a delete.
///
/// Anything it is not sure about is nil and goes to the real `defaults`: other domains (Reduce
/// Transparency is checked through another process on purpose), lists, dictionaries, dates, data,
/// values that do not parse, a write the preferences daemon did not take.
enum DirectDefaults {
    static func run(_ args: [String]) -> Result<String, SystemBridgeError>? {
        guard args.count >= 3, let app = application(args[1]) else { return nil }
        let key = args[2] as CFString
        func current() -> CFPropertyList? { CFPreferencesCopyValue(key, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }
        func sync() -> Bool { CFPreferencesSynchronize(app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) }
        func set(_ value: CFPropertyList?) -> Result<String, SystemBridgeError>? {
            CFPreferencesSetValue(key, value, app, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            return sync() ? .success("") : nil
        }
        let missing = Result<String, SystemBridgeError>.failure(.commandFailed("\(args.joined(separator: " ")): not set"))
        switch (args[0], args.count) {
        case ("read", 3):
            _ = sync()   // another process may have written it
            guard let v = current() else { return missing }
            return text(v).map { .success($0) }
        case ("delete", 3):
            _ = sync()
            return current() == nil ? missing : set(nil)
        case ("write", 5):
            return value(flag: args[3], args[4]).flatMap { set($0) }
        default: return nil
        }
    }

    /// The domains written directly; nil for the rest.
    static func application(_ domain: String) -> CFString? {
        switch domain {
        case "-g", "NSGlobalDomain": return kCFPreferencesAnyApplication
        case "com.apple.dock", "com.apple.finder": return domain as CFString
        case let d where d.hasPrefix("com.retromac.tests."): return d as CFString
        default: return nil
        }
    }

    /// A value as `defaults read` prints it.
    static func text(_ v: CFPropertyList) -> String? {
        if CFGetTypeID(v) == CFBooleanGetTypeID() { return CFBooleanGetValue((v as! CFBoolean)) ? "1" : "0" }
        if let n = v as? NSNumber { return n.stringValue }
        return (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The value `defaults write` stores for a type flag; nil where it would refuse the text.
    static func value(flag: String, _ s: String) -> CFPropertyList? {
        switch flag {
        case "-bool":
            switch s.lowercased() {
            case "true", "yes": return kCFBooleanTrue
            case "false", "no": return kCFBooleanFalse
            default: return nil
            }
        case "-int": return Int(s).map { NSNumber(value: $0) }
        case "-float": return Float(s).map { NSNumber(value: $0) }
        case "-string": return s as CFString
        default: return nil
        }
    }
}
