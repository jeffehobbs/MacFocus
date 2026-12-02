import SwiftUI
import ServiceManagement

/// What things looked like before a Focus changed them, plus which parts
/// MacFocus has changed since. Persisted, so a restart mid-Focus still restores.
struct Baseline {
    var dock: [DockManager.Tile]
    var wallpaper: Data?
    var browser: String?

    var dockApplied = false
    var appliedPicture: String?
    var appliedBrowser: String?
    var profile = Profile()

    private static let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacFocus", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("baseline.plist")
    }()

    static func capture() -> Baseline {
        Baseline(dock: DockManager.tiles(),
                 wallpaper: WallpaperManager.snapshot(),
                 browser: BrowserManager.currentDefaultBrowserBundleID())
    }

    static func load() -> Baseline? {
        guard let data = try? Data(contentsOf: url),
              let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        var b = Baseline(dock: d["dock"] as? [DockManager.Tile] ?? [],
                         wallpaper: d["wallpaper"] as? Data,
                         browser: d["browser"] as? String)
        b.dockApplied = d["dockApplied"] as? Bool ?? false
        b.appliedPicture = d["appliedPicture"] as? String
        b.appliedBrowser = d["appliedBrowser"] as? String
        if let p = d["profile"] as? Data, let profile = try? PropertyListDecoder().decode(Profile.self, from: p) {
            b.profile = profile
        }
        return b
    }

    func save() {
        var d: [String: Any] = ["dock": dock, "dockApplied": dockApplied]
        d["wallpaper"] = wallpaper
        d["browser"] = browser
        d["appliedPicture"] = appliedPicture
        d["appliedBrowser"] = appliedBrowser
        d["profile"] = try? PropertyListEncoder().encode(profile)
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: d, format: .binary, options: 0)
            try data.write(to: Self.url, options: .atomic)
        } catch {
            Log.shared.log("baseline: save failed — \(error.localizedDescription)")
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    /// The Focus profile currently applied, or nil when things are as normal.
    @Published private(set) var active: Profile?
    @Published var launchAtLogin = false

    private init() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        active = Baseline.load()?.profile
    }

    var isInApplicationsFolder: Bool {
        Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications"
    }

    // MARK: - Requests

    /// macOS calls the filter several times per Focus change (six, in
    /// FocusBrowser's logs). Requests are coalesced: the worker waits for the
    /// burst to settle and applies only the latest one.
    private var pending: Profile?
    private var worker: Task<Void, Never>?

    /// True while a change is being applied; quit requests are refused meanwhile.
    var isBusy: Bool { worker != nil }

    func request(_ profile: Profile, reason: String) async {
        Log.shared.log("\(reason): \(describe(profile))")
        pending = profile
        if worker == nil {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .suddenTerminationDisabled, .automaticTerminationDisabled],
                reason: "Applying a Focus")
            worker = Task { @MainActor in
                defer { ProcessInfo.processInfo.endActivity(activity) }
                while let next = pending {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if pending != next { continue }     // burst still arriving
                    pending = nil
                    await apply(next)
                }
                worker = nil
            }
        }
        await worker?.value
    }

    // MARK: - Applying

    private func apply(_ profile: Profile) async {
        if profile.isEmpty { await restore(); return }

        var base = Baseline.load() ?? {
            Log.shared.log("baseline: captured")
            return Baseline.capture()
        }()

        // Dock
        if !profile.dock.isEmpty {
            let tiles = DockManager.tiles(for: profile.dock, reusing: base.dock)
            if DockManager.bundleIDs(tiles) != DockManager.bundleIDs(DockManager.tiles()) {
                DockManager.setTiles(tiles)
            }
            base.dockApplied = true
        } else if base.dockApplied {
            DockManager.setTiles(base.dock)
            base.dockApplied = false
        }

        // Desktop picture
        if let picture = profile.picture {
            if base.appliedPicture != picture { WallpaperManager.set(URL(fileURLWithPath: picture)) }
            base.appliedPicture = picture
        } else if base.appliedPicture != nil {
            if let store = base.wallpaper { WallpaperManager.restore(store) }
            base.appliedPicture = nil
        }

        // Browser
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

    /// Put back whatever MacFocus changed.
    private func restore() async {
        guard let base = Baseline.load() else {
            Log.shared.log("restore: nothing to restore")
            active = nil
            return
        }
        if base.dockApplied { DockManager.setTiles(base.dock) }
        if base.appliedPicture != nil, let store = base.wallpaper { WallpaperManager.restore(store) }
        if base.appliedBrowser != nil, let original = base.browser {
            _ = await BrowserManager.setDefaultBrowser(bundleID: original)
        }
        Baseline.clear()
        active = nil
        Log.shared.log("restore: done")
    }

    private func describe(_ p: Profile) -> String {
        p.isEmpty ? "off" : "dock=\(p.dock.count) picture=\(p.picture.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "-") browser=\(p.browser ?? "-")"
    }

    // MARK: - Menu actions

    func restoreNow() {
        Task { await request(Profile(), reason: "menu") }
    }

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
}
