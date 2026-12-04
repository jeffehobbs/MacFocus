import SwiftUI

@main
struct MacFocusApp: App {
    @StateObject private var model = AppModel.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(model)
        } label: {
            Image(systemName: model.focusName == nil ? "moon.circle" : "moon.circle.fill")
        }
        .menuBarExtraStyle(.window)
    }

    init() {
        Diagnostics.install()
        ProcessInfo.processInfo.disableSuddenTermination()
        Log.shared.log("start — \(Bundle.main.bundleURL.path)")
        if !Self.runCommandLine() {
            AppModel.shared.start()
            _ = Updater.shared  // starts Sparkle's scheduled checks
        }
    }

    /// Simulate a Focus change without making one:
    ///
    ///     MacFocus --context Work        # as if the active Focus became "Work"
    ///     MacFocus --context none        # as if no Focus were active
    private static func runCommandLine() -> Bool {
        let args = CommandLine.arguments
        if args.contains("--focus") {
            FocusMonitor.dump()
            exit(0)
        }
        guard let i = args.firstIndex(of: "--context"), i + 1 < args.count else { return false }
        let context = args[i + 1]
        Task { @MainActor in
            await AppModel.shared.request(context: context, reason: "cli")
            exit(0)
        }
        return true
    }
}
