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

    /// Tiles for `bundleIDs`. Apps already in `existing` keep that relative
    /// order and their original tile; the rest follow in the order given.
    static func tiles(for bundleIDs: [String], reusing existing: [Tile]) -> [Tile] {
        let wanted = Set(bundleIDs)
        var result = existing.filter { bundleID(of: $0).map(wanted.contains) ?? false }
        var have = Set(result.compactMap(bundleID))
        for id in bundleIDs where !have.contains(id) {
            if let tile = makeTile(bundleID: id) {
                result.append(tile)
                have.insert(id)
            }
        }
        return result
    }

    private static func makeTile(bundleID: String) -> Tile? {
        guard let app = AppCatalog.app(bundleID: bundleID) else { return nil }
        return [
            "tile-type": "file-tile",
            "tile-data": [
                "bundle-identifier": bundleID,
                "file-label": app.name,
                "file-type": 41,
                "file-data": [
                    "_CFURLString": app.url.absoluteString,
                    "_CFURLStringType": 15,
                ],
            ],
        ]
    }
}
