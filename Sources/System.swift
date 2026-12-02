import AppKit

enum System {
    /// Restart a per-user system agent so it re-reads its on-disk state. Each of
    /// the agents used here (Dock, lsd, WallpaperAgent) is relaunched by launchd.
    static func killall(_ name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = [name]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            Log.shared.log("killall \(name) failed — \(error.localizedDescription)")
        }
    }
}

/// Installed applications, for the Dock picker.
enum AppCatalog {
    private static let roots: [(String, Int)] = [
        ("/Applications", 2),
        ("/System/Applications", 2),
        ("/System/Library/CoreServices/Applications", 1),
        (NSHomeDirectory() + "/Applications", 2),
    ]

    struct App: Hashable {
        let bundleID: String
        let name: String
        let url: URL
    }

    static func installed() -> [App] {
        var seen = Set<String>()
        var apps: [App] = []
        for (root, depth) in roots {
            for url in bundles(in: URL(fileURLWithPath: root), withExtension: "app", maxDepth: depth) {
                guard let id = Bundle(url: url)?.bundleIdentifier,
                      id != Bundle.main.bundleIdentifier,
                      seen.insert(id).inserted else { continue }
                apps.append(App(bundleID: id, name: displayName(of: url), url: url))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func app(bundleID: String) -> App? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return App(bundleID: bundleID, name: displayName(of: url), url: url)
    }

    static func displayName(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }

    /// Files with `ext` under `root`, not descending into packages.
    static func bundles(in root: URL, withExtension ext: String, maxDepth: Int) -> [URL] {
        files(in: root, maxDepth: maxDepth) { $0.pathExtension.lowercased() == ext }
    }

    static func files(in root: URL, maxDepth: Int, limit: Int = 3000, where match: (URL) -> Bool) -> [URL] {
        guard let e = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [URL] = []
        for case let url as URL in e {
            if e.level > maxDepth { e.skipDescendants(); continue }
            if match(url) {
                out.append(url)
                if out.count >= limit { break }
            }
        }
        return out
    }
}
