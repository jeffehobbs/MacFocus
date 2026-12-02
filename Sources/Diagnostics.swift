import AppKit
import SwiftUI

/// Handler installed for every catchable fatal signal. Must stay
/// async-signal-safe: it writes a fixed string with `write(2)`, then restores the
/// default disposition and re-raises so ReportCrash still files a crash report.
private func mfSignalHandler(_ sig: Int32) {
    switch sig {
    case SIGTERM: mfLogRaw("!! DIED: SIGTERM — the system asked this process to quit\n")
    case SIGINT:  mfLogRaw("!! DIED: SIGINT\n")
    case SIGHUP:  mfLogRaw("!! DIED: SIGHUP\n")
    case SIGQUIT: mfLogRaw("!! DIED: SIGQUIT\n")
    case SIGABRT: mfLogRaw("!! DIED: SIGABRT — abort/fatalError (Swift trap, e.g. continuation misuse)\n")
    case SIGILL:  mfLogRaw("!! DIED: SIGILL — Swift runtime trap\n")
    case SIGTRAP: mfLogRaw("!! DIED: SIGTRAP — Swift runtime trap\n")
    case SIGSEGV: mfLogRaw("!! DIED: SIGSEGV — bad memory access\n")
    case SIGBUS:  mfLogRaw("!! DIED: SIGBUS — bad memory access\n")
    case SIGFPE:  mfLogRaw("!! DIED: SIGFPE\n")
    default:      mfLogRaw("!! DIED: signal (unlisted)\n")
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

/// Records *how* this process goes away.
///
/// FocusBrowser was seen to vanish in the middle of a browser switch. No crash
/// report is ever filed for it — and ReportCrash demonstrably works for other
/// locally built apps on this machine — so a signal crash was already unlikely.
/// These hooks close the remaining gap: an uncaught exception, a catchable
/// signal, a plain `exit()` and an AppKit-initiated quit each leave a distinct
/// line behind. Silence after the last step therefore means the process was
/// killed outright with SIGKILL, which cannot be caught or logged from inside.
enum Diagnostics {
    static func install() {
        NSSetUncaughtExceptionHandler { exception in
            let frames = exception.callStackSymbols.prefix(15).joined(separator: "\n    ")
            Log.shared.log("""
                !! DIED: uncaught exception \(exception.name.rawValue) — \
                \(exception.reason ?? "no reason")
                    \(frames)
                """)
        }

        for sig in [SIGTERM, SIGINT, SIGHUP, SIGQUIT, SIGABRT,
                    SIGILL, SIGTRAP, SIGSEGV, SIGBUS, SIGFPE] {
            signal(sig, mfSignalHandler)
        }

        atexit { mfLogRaw("!! DIED: exit() — process ended normally\n") }
    }
}

/// Observes the AppKit side of termination — and, crucially, declines it while a
/// Focus change is being applied.
///
/// This is the fix for the app vanishing mid-switch. Roughly 250ms after the
/// Focus Filter's `perform()` returns, the system asks this app to quit: it is an
/// accessory app with nothing on screen, so as far as macOS is concerned its work
/// is done. But `NSWorkspace.setDefaultApplication` does not call back until its
/// confirmation dialog resolves, which measured 4.6 seconds, so quitting on
/// request killed the switch in progress. Termination was polite (`terminate`,
/// not a signal), which is exactly why no crash report was ever filed.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            if AppModel.shared.isBusy {
                Log.shared.log("lifecycle: quit requested mid-change — refusing so it can finish")
                return .terminateCancel
            }
            Log.shared.log("lifecycle: applicationShouldTerminate — a quit was requested")
            return .terminateNow
        }
    }

    /// Opening the app again (Finder, Spotlight) shows the menu-bar panel in a
    /// window — the status item can be hidden when the menu bar is full.
    private var window: NSWindow?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            if window == nil {
                let w = NSWindow(contentViewController: NSHostingController(
                    rootView: ContentView().environmentObject(AppModel.shared)))
                w.title = "MacFocus"
                w.titleVisibility = .hidden
                w.titlebarAppearsTransparent = true
                w.styleMask = [.titled, .closable]
                w.isReleasedWhenClosed = false
                w.center()
                window = w
            }
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        Log.shared.log("lifecycle: applicationWillTerminate")
    }
}
