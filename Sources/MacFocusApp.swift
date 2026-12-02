import SwiftUI

@main
struct MacFocusApp: App {
    @StateObject private var model = AppModel.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(model)
        } label: {
            Image(systemName: model.active == nil ? "moon.circle" : "moon.circle.fill")
        }
        .menuBarExtraStyle(.window)
    }

    init() {
        Diagnostics.install()
        ProcessInfo.processInfo.disableSuddenTermination()
        Log.shared.log("start — \(Bundle.main.bundleURL.path)")
        Self.runCommandLine()
    }

    /// Exercise the same path the Focus Filter uses, without a real Focus change:
    ///
    ///     MacFocus.app/Contents/MacOS/MacFocus --apply \
    ///         [--dock com.apple.Safari,com.apple.Notes] [--picture /path.heic] [--browser com.apple.Safari]
    ///     MacFocus.app/Contents/MacOS/MacFocus --restore
    private static func runCommandLine() {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { i in i + 1 < args.count ? args[i + 1] : nil }
        }
        let profile: Profile
        if args.contains("--apply") {
            profile = Profile(dock: value("--dock")?.split(separator: ",").map(String.init) ?? [],
                              picture: value("--picture"), browser: value("--browser"))
        } else if args.contains("--restore") {
            profile = Profile()
        } else {
            return
        }
        Task { @MainActor in
            await AppModel.shared.request(profile, reason: "cli")
            exit(0)
        }
    }
}
