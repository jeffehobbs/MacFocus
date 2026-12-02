import SwiftUI

@main
struct MacFocusApp: App {
    @StateObject private var model = AppModel.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(model)
        } label: {
            Image(systemName: model.focusName == nil && model.active == nil ? "moon.circle" : "moon.circle.fill")
        }
        .menuBarExtraStyle(.window)
    }

    init() {
        Diagnostics.install()
        ProcessInfo.processInfo.disableSuddenTermination()
        Log.shared.log("start — \(Bundle.main.bundleURL.path)")
        if !Self.runCommandLine() {
            AppModel.shared.start()
        }
    }

    /// Exercise the same paths the Focus filter and Focus database use:
    ///
    ///     MacFocus --apply [--picture /path.heic] [--browser com.apple.Safari]
    ///     MacFocus --restore
    ///     MacFocus --context Work        # as if the active Focus became "Work"
    ///     MacFocus --context none        # as if no Focus were active
    private static func runCommandLine() -> Bool {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { i in i + 1 < args.count ? args[i + 1] : nil }
        }
        var profile: Profile?
        if args.contains("--apply") {
            profile = Profile(picture: value("--picture"), browser: value("--browser"))
        } else if args.contains("--restore") {
            profile = Profile()
        }
        let context = value("--context")
        guard profile != nil || context != nil else { return false }
        Task { @MainActor in
            await AppModel.shared.request(profile, context: context, reason: "cli")
            exit(0)
        }
        return true
    }
}
