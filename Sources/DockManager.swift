import AppKit

/// Reads and rewrites the Dock's app section (`persistent-apps` in
/// com.apple.dock), the same preference the Dock itself and dockutil use, then
/// restarts the Dock so it picks the change up.
enum DockManager {
    typealias Tile = [String: Any]

    private static let domain = "com.apple.dock" as CFString
    private static let key = "persistent-apps" as CFString

    static func tiles() -> [Tile] {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [Tile] ?? []
    }

    static func setTiles(_ tiles: [Tile]) {
        CFPreferencesSetValue(key, tiles as CFArray, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        System.killall("Dock")
        Log.shared.log("dock: \(tiles.compactMap(bundleID).joined(separator: ", "))")
    }

    static func bundleID(of tile: Tile) -> String? {
        (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
    }

    static func bundleIDs(_ tiles: [Tile]) -> [String] {
        tiles.compactMap(bundleID)
    }
}
