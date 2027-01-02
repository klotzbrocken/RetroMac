import Foundation

/// What Launch Services keeps about a running app that the Mac's Dock shows: the badge the app put
/// on its icon ("StatusLabel") and whether it asks for attention ("LSWantsAttention", set by
/// `NSApp.requestUserAttention`). No permission is needed, `lsappinfo` reads the same. The calls are
/// private and looked up at runtime: where one is missing there is no badge, no bounce, no flash.
///
/// After OldMacDoc's BadgeMonitor and AttentionMonitor (github.com/kewonit/oldmacdoc, MIT; LEGAL.md).
enum LaunchServicesInfo {
    private typealias MakeASN = @convention(c) (CFAllocator?, pid_t) -> Unmanaged<CFTypeRef>?
    private typealias CopyItem = @convention(c) (Int32, UnsafeRawPointer?, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Callback = @convention(c) (Int, Double, UnsafeRawPointer?, UnsafeRawPointer?,
                                                 UnsafeRawPointer?, Int, UnsafeRawPointer?) -> Void
    private typealias Schedule = @convention(c) (Int, Callback, UnsafeRawPointer?, Int, CFRunLoop, CFString) -> UnsafeRawPointer?
    private typealias Modify = @convention(c) (UnsafeRawPointer?, Int, UnsafePointer<Int>?, Int, UnsafePointer<Int>?,
                                               UnsafeRawPointer?, UnsafeRawPointer?) -> Int32

    private static let library = dlopen("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/LaunchServices", RTLD_LAZY)
    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let library, let p = dlsym(library, name) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }
    private static let makeASN = symbol("_LSASNCreateWithPid", as: MakeASN.self)
    private static let copyItem = symbol("_LSCopyApplicationInformationItem", as: CopyItem.self)

    /// kLSDefaultSessionID
    private static let session = -2
    /// kLSNotifyApplicationWantsAttentionChanged
    private static let wantsAttentionChanged = 0x233

    /// The badge on the app's icon, nil without one. Any thread.
    static func badge(pid: pid_t) -> String? {
        guard let makeASN, let copyItem, let asn = makeASN(nil, pid)?.takeRetainedValue() else { return nil }
        let info = copyItem(Int32(session), Unmanaged.passUnretained(asn).toOpaque(), "StatusLabel" as CFString)?.takeRetainedValue()
        return label(in: info)
    }

    static func label(in info: Any?) -> String? {
        guard let label = (info as? [String: Any])?["label"] as? String, !label.isEmpty else { return nil }
        return label
    }

    /// Set once by `watchAttention`; the C callback cannot capture.
    private static var onAttention: ((pid_t, Bool) -> Void)?

    /// Calls `handler` on the main thread whenever an app begins or stops asking for attention, for
    /// as long as RetroMac runs. A second call only replaces the handler.
    static func watchAttention(_ handler: @escaping (pid_t, Bool) -> Void) {
        let watching = onAttention != nil
        onAttention = handler
        guard !watching, copyItem != nil,
              let schedule = symbol("_LSScheduleNotificationFunction", as: Schedule.self),
              let modify = symbol("_LSModifyNotification", as: Modify.self) else { return }
        let callback: Callback = { code, _, info, asn, _, _, _ in
            guard code & 0xFFFF_FFFF == LaunchServicesInfo.wantsAttentionChanged, let asn, let info,
                  let wants = (Unmanaged<CFTypeRef>.fromOpaque(info).takeUnretainedValue() as? [String: Any])?["LSWantsAttention"] as? Bool,
                  let pid = LaunchServicesInfo.copyItem?(Int32(LaunchServicesInfo.session), asn, "pid" as CFString)?.takeRetainedValue() as? NSNumber
            else { return }
            LaunchServicesInfo.onAttention?(pid.int32Value, wants)
        }
        guard let notification = schedule(session, callback, nil, 0, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) else { return }
        var codes = [wantsAttentionChanged]
        _ = modify(notification, codes.count, &codes, 0, nil, nil, nil)
    }
}
