import Foundation

/// File descriptor for the log, at global scope so that signal handlers — which
/// may only call async-signal-safe functions — can still write to it.
var mfLogFD: Int32 = -1

/// Append a compile-time-constant message using nothing but `write(2)`, so it is
/// safe to call from a signal handler.
func mfLogRaw(_ message: StaticString) {
    guard mfLogFD >= 0 else { return }
    message.withUTF8Buffer { buf in
        _ = write(mfLogFD, buf.baseAddress, buf.count)
    }
}

/// Minimal file logger for diagnostics. Writes to ~/Library/Logs/MacFocus.log.
///
/// Worth keeping: because macOS launches this app on demand to run the Focus
/// Filter, there is usually no UI on screen when the interesting things happen.
///
/// Writes are synchronous and hit the file before `log()` returns. That matters
/// for working out how the process dies: the previous `DispatchQueue.async`
/// logger silently dropped any line still queued when the process went away, so
/// a missing line told us nothing about how far the code had actually got.
final class Log {
    static let shared = Log()

    let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MacFocus.log")

    private let lock = NSLock()
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private init() {
        mfLogFD = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    }

    func log(_ message: String) {
        let line = "[\(stamp.string(from: Date())) pid \(getpid())] \(message)\n"
        lock.lock()
        defer { lock.unlock() }
        guard mfLogFD >= 0 else { return }
        let bytes = Array(line.utf8)
        bytes.withUnsafeBufferPointer { buf in
            var offset = 0
            while offset < buf.count {
                let written = write(mfLogFD, buf.baseAddress! + offset, buf.count - offset)
                if written <= 0 { break }
                offset += written
            }
        }
    }
}
