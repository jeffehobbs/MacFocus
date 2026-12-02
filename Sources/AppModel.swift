import SwiftUI
import ServiceManagement

private let supportDir: URL = {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MacFocus", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

private func readPlist(_ url: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
}

private func writePlist(_ dict: [String: Any], to url: URL) {
    do {
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        try data.write(to: url, options: .atomic)
    } catch {
        Log.shared.log("save \(url.lastPathComponent) failed — \(error.localizedDescription)")
    }
}

/// Each context — a Focus, or no Focus — keeps the Dock it was last left with.
/// Leaving a context saves the Dock as it is; entering one brings its Dock back.
/// A context seen for the first time simply keeps the Dock on screen.
struct DockMemory {
    static let noFocus = "none"
    private static let url = supportDir.appendingPathComponent("docks.plist")

    private var docks: [String: [DockManager.Tile]] = [:]
    /// The context whose Dock is on screen; nil until the first switch.
    private(set) var context: String?

    static func load() -> DockMemory {
        var m = DockMemory()
        if let d = readPlist(url) {
            m.docks = d["docks"] as? [String: [DockManager.Tile]] ?? [:]
            m.context = d["context"] as? String
        }
        return m
    }

    mutating func switchTo(_ next: String) {
        guard context != next else { return }
        if let context {
            let leaving = DockManager.tiles()
            docks[context] = leaving
            if let saved = docks[next], DockManager.bundleIDs(saved) != DockManager.bundleIDs(leaving) {
                DockManager.setTiles(saved)
            }
        }
        Log.shared.log("dock: \(context ?? "?") → \(next)")
        context = next
        var d: [String: Any] = ["docks": docks]
        d["context"] = context
        writePlist(d, to: Self.url)
    }
}

/// What the desktop picture and browser were before a Focus changed them, plus
/// which of them MacFocus has changed since. Persisted, so a restart mid-Focus
/// still restores.
struct Baseline {
    var wallpaper: Data?
    var browser: String?
    var appliedPicture: String?
    var appliedBrowser: String?
    var profile = Profile()

    private static let url = supportDir.appendingPathComponent("baseline.plist")

    static func capture() -> Baseline {
        Baseline(wallpaper: WallpaperManager.snapshot(),
                 browser: BrowserManager.currentDefaultBrowserBundleID())
    }

    static func load() -> Baseline? {
        guard let d = readPlist(url) else { return nil }
        var b = Baseline(wallpaper: d["wallpaper"] as? Data, browser: d["browser"] as? String)
        b.appliedPicture = d["appliedPicture"] as? String
        b.appliedBrowser = d["appliedBrowser"] as? String
        if let p = d["profile"] as? Data, let profile = try? PropertyListDecoder().decode(Profile.self, from: p) {
            b.profile = profile
        }
        return b
    }

    func save() {
        var d: [String: Any] = [:]
        d["wallpaper"] = wallpaper
        d["browser"] = browser
        d["appliedPicture"] = appliedPicture
        d["appliedBrowser"] = appliedBrowser
        d["profile"] = try? PropertyListEncoder().encode(profile)
        writePlist(d, to: Self.url)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    /// The filter profile currently applied, or nil when nothing is overridden.
    @Published private(set) var active: Profile?
    /// Name of the active Focus, from the Focus database.
    @Published private(set) var focusName: String?
    @Published private(set) var hasFullDiskAccess = false
    @Published var launchAtLogin = false

    private let monitor = FocusMonitor()
    private var dockMemory = DockMemory.load()

    private init() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        active = Baseline.load()?.profile
        hasFullDiskAccess = FocusMonitor.hasAccess()
    }

    /// Start watching the Focus database. Not done in `init` so that command-line
    /// runs stay one-shot.
    func start() {
        // The app has to be running to notice Focus changes, so it opts into
        // launching at login once; the checkbox can turn that off.
        if !UserDefaults.standard.bool(forKey: "didOfferLoginItem") {
            UserDefaults.standard.set(true, forKey: "didOfferLoginItem")
            setLaunchAtLogin(true)
        }
        monitor.onChange = { [weak self] id, modes in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.focusName = id.map { FocusMonitor.name(for: $0, in: modes) }
                Task { await self.request(nil, reason: "focus \(self.focusName ?? "off")") }
            }
        }
        monitor.start()
    }

    var isInApplicationsFolder: Bool {
        Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications"
    }

    func refreshAccess() {
        hasFullDiskAccess = FocusMonitor.hasAccess()
    }

    // MARK: - Requests

    /// macOS calls the filter several times per Focus change and the Focus
    /// database changes around the same moment. Everything is coalesced: the
    /// worker waits for the burst to settle, applies the latest filter profile,
    /// then brings the Dock in line with whichever Focus is now active.
    private var pendingProfile: Profile?
    private var pendingContext: String?
    private var generation = 0
    private var worker: Task<Void, Never>?

    /// True while a change is being applied; quit requests are refused meanwhile.
    var isBusy: Bool { worker != nil }

    /// `profile` comes from the Focus filter (nil when only the Focus changed).
    /// `context` overrides the Focus database — for testing.
    func request(_ profile: Profile?, context: String? = nil, reason: String) async {
        Log.shared.log("\(reason)\(profile.map { ": " + describe($0) } ?? "")")
        if let profile { pendingProfile = profile }
        if let context { pendingContext = context }
        generation += 1
        if worker == nil {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .suddenTerminationDisabled, .automaticTerminationDisabled],
                reason: "Applying a Focus")
            worker = Task { @MainActor in
                defer { ProcessInfo.processInfo.endActivity(activity) }
                var seen = -1
                while seen != generation {
                    seen = generation
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if seen != generation { continue }      // burst still arriving
                    if let p = pendingProfile {
                        pendingProfile = nil
                        await apply(p)
                    }
                    reconcileDock()
                }
                worker = nil
            }
        }
        await worker?.value
    }

    // MARK: - Dock

    private func reconcileDock() {
        let context: String
        if let forced = pendingContext {
            pendingContext = nil
            context = forced
        } else {
            refreshAccess()
            guard hasFullDiskAccess else { return }
            let modes = FocusMonitor.readModes()
            let id = FocusMonitor.readActiveModeID().map { FocusMonitor.canonicalID($0, in: modes) }
            focusName = id.map { FocusMonitor.name(for: $0, in: modes) }
            context = id ?? DockMemory.noFocus
        }
        dockMemory.switchTo(context)
    }

    // MARK: - Desktop picture and browser

    private func apply(_ profile: Profile) async {
        if profile.isEmpty { await restore(); return }

        var base = Baseline.load() ?? {
            Log.shared.log("baseline: captured")
            return Baseline.capture()
        }()

        if let picture = profile.picture {
            if base.appliedPicture != picture { WallpaperManager.set(URL(fileURLWithPath: picture)) }
            base.appliedPicture = picture
        } else if base.appliedPicture != nil {
            if let store = base.wallpaper { WallpaperManager.restore(store) }
            base.appliedPicture = nil
        }

        if let browser = profile.browser {
            _ = await BrowserManager.setDefaultBrowser(bundleID: browser)
            base.appliedBrowser = browser
        } else if base.appliedBrowser != nil {
            if let original = base.browser { _ = await BrowserManager.setDefaultBrowser(bundleID: original) }
            base.appliedBrowser = nil
        }

        base.profile = profile
        base.save()
        active = profile
    }

    /// Put back the desktop picture and browser MacFocus changed.
    private func restore() async {
        guard let base = Baseline.load() else {
            active = nil
            return
        }
        if base.appliedPicture != nil, let store = base.wallpaper { WallpaperManager.restore(store) }
        if base.appliedBrowser != nil, let original = base.browser {
            _ = await BrowserManager.setDefaultBrowser(bundleID: original)
        }
        Baseline.clear()
        active = nil
        Log.shared.log("restore: done")
    }

    private func describe(_ p: Profile) -> String {
        p.isEmpty ? "off" : "picture=\(p.picture.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "-") browser=\(p.browser ?? "-")"
    }

    // MARK: - Menu actions

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.shared.log("launch at login: \(error.localizedDescription)")
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func openFocusSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension")!)
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}
