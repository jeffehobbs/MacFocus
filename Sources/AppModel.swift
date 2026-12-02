import SwiftUI
import ServiceManagement

private let supportDir: URL = {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MacFocus", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}()

/// Each context — a Focus, or no Focus — keeps the Dock, wallpaper and default
/// browser it was last left with. Leaving a context saves them as they are;
/// entering one brings its own back. A context seen for the first time keeps
/// whatever is on screen.
struct ContextMemory {
    static let noFocus = "none"
    private static let url = supportDir.appendingPathComponent("memory.plist")

    private var docks: [String: [DockManager.Tile]] = [:]
    private var wallpapers: [String: Data] = [:]
    private var browsers: [String: String] = [:]
    /// The context on screen; nil until the first switch.
    private(set) var context: String?

    static func load() -> ContextMemory {
        var m = ContextMemory()
        if let data = try? Data(contentsOf: url),
           let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            m.docks = d["docks"] as? [String: [DockManager.Tile]] ?? [:]
            m.wallpapers = d["wallpapers"] as? [String: Data] ?? [:]
            m.browsers = d["browsers"] as? [String: String] ?? [:]
            m.context = d["context"] as? String
        }
        return m
    }

    mutating func switchTo(_ next: String) async {
        guard context != next else { return }
        if let context {
            let dock = DockManager.tiles()
            docks[context] = dock
            if let saved = docks[next], DockManager.bundleIDs(saved) != DockManager.bundleIDs(dock) {
                DockManager.setTiles(saved)
            }

            let wallpaper = WallpaperManager.snapshot()
            wallpapers[context] = wallpaper
            if let saved = wallpapers[next], wallpaper.map({ !WallpaperManager.same($0, saved) }) ?? true {
                WallpaperManager.restore(saved)
            }

            browsers[context] = BrowserManager.currentDefaultBrowserBundleID()
            if let saved = browsers[next], !BrowserManager.isDefault(saved) {
                _ = await BrowserManager.setDefaultBrowser(bundleID: saved)
            }
        }
        Log.shared.log("context: \(context ?? "?") → \(next)")
        context = next
        save()
    }

    private func save() {
        var d: [String: Any] = ["docks": docks, "wallpapers": wallpapers, "browsers": browsers]
        d["context"] = context
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: d, format: .binary, options: 0)
            try data.write(to: Self.url, options: .atomic)
        } catch {
            Log.shared.log("memory: save failed — \(error.localizedDescription)")
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    /// Name of the active Focus, from the Focus database.
    @Published private(set) var focusName: String?
    @Published private(set) var hasFullDiskAccess = false
    @Published var launchAtLogin = false

    private let monitor = FocusMonitor()
    private var memory = ContextMemory.load()

    private init() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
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
                Task { await self.request(reason: "focus \(self.focusName ?? "off")") }
            }
        }
        monitor.start()
    }

    func refreshAccess() {
        hasFullDiskAccess = FocusMonitor.hasAccess()
    }

    // MARK: - Switching

    /// The Focus database is rewritten several times around one Focus change, so
    /// requests are coalesced: the worker waits for the burst to settle, then
    /// brings everything in line with whichever Focus is active by then.
    private var pendingContext: String?
    private var generation = 0
    private var worker: Task<Void, Never>?

    /// True while a switch is in progress; quit requests are refused meanwhile.
    var isBusy: Bool { worker != nil }

    /// `context` overrides the Focus database — for testing.
    func request(context: String? = nil, reason: String) async {
        Log.shared.log(reason)
        if let context { pendingContext = context }
        generation += 1
        if worker == nil {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .suddenTerminationDisabled, .automaticTerminationDisabled],
                reason: "Switching Focus setup")
            worker = Task { @MainActor in
                defer { ProcessInfo.processInfo.endActivity(activity) }
                var seen = -1
                while seen != generation {
                    seen = generation
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if seen != generation { continue }      // burst still arriving
                    await reconcile()
                }
                worker = nil
            }
        }
        await worker?.value
    }

    private func reconcile() async {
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
            context = id ?? ContextMemory.noFocus
        }
        var m = memory          // can't mutate actor state inout across an await
        await m.switchTo(context)
        memory = m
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

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}
