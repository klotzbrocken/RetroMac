import AppKit
import Foundation

// The watchdog copy (see SystemWatchdog) skips everything below: it must not rotate the log or start the app.
if let pid = SystemWatchdog.watchedPID { SystemWatchdog.run(watching: pid) }
// Firefox's native messaging host (Match Firefox): stdout is its pipe, so before the log takes it.
if FirefoxHost.isLaunchedByFirefox { FirefoxHost.run() }

// Route stdout/stderr to a log in the standard macOS location, owner-only, with a
// simple one-file rotation — instead of the world-readable /tmp/retromac.log, which
// could expose URLs, license errors, window titles or other PII to any local user.
let logDir = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Logs/RetroMac")
try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
let logPath = (logDir as NSString).appendingPathComponent("retromac.log")
let prevPath = (logDir as NSString).appendingPathComponent("retromac.previous.log")

// Rotate: keep the previous session's log as a single backup.
if FileManager.default.fileExists(atPath: logPath) {
    try? FileManager.default.removeItem(atPath: prevPath)
    try? FileManager.default.moveItem(atPath: logPath, toPath: prevPath)
}

// Append mode: two separate opens with "w" each wrote from their own offset, so anything on
// stderr (a crash's last words) overwrote the start of the log instead of landing at its end.
freopen(logPath, "a", stdout)
freopen(logPath, "a", stderr)
setbuf(stdout, nil)
setbuf(stderr, nil)

// Owner-only — logs may contain window titles, URLs, or diagnostic data.
try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: logPath)

print("[RetroMac] Starting... PID=\(ProcessInfo.processInfo.processIdentifier)")
fflush(stdout)

let app = RetroMacApplication.shared   // first call: makes NSApp this subclass
let delegate = AppDelegate()
app.delegate = delegate
app.run()
