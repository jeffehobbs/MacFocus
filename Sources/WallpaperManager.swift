import AppKit

/// Saves and restores the whole wallpaper setup through WallpaperAgent's own
/// store, so anything System Settings can set — pictures, Aerials, dynamic and
/// shuffling wallpapers, per-display choices — round-trips intact.
enum WallpaperManager {
    private static let storeURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")

    static func snapshot() -> Data? {
        try? Data(contentsOf: storeURL)
    }

    static func restore(_ store: Data) {
        do {
            try store.write(to: storeURL, options: .atomic)
            System.killall("WallpaperAgent")
            Log.shared.log("wallpaper: restored")
        } catch {
            Log.shared.log("wallpaper: restore failed — \(error.localizedDescription)")
        }
    }

    /// Whether two snapshots describe the same wallpaper. WallpaperAgent stamps
    /// `LastUse` constantly, so the timestamps are ignored.
    static func same(_ a: Data, _ b: Data) -> Bool {
        fingerprint(a) == fingerprint(b)
    }

    private static func fingerprint(_ data: Data) -> Data? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) else { return nil }
        func strip(_ value: Any) -> Any {
            if let d = value as? [String: Any] {
                return d.filter { $0.key != "LastUse" && $0.key != "LastSet" }.mapValues(strip)
            }
            if let a = value as? [Any] { return a.map(strip) }
            return value
        }
        return try? PropertyListSerialization.data(fromPropertyList: strip(plist), format: .xml, options: 0)
    }
}
