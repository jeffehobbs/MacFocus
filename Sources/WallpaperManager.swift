import AppKit

/// Sets a desktop picture on every display, and snapshots / restores the whole
/// wallpaper configuration — including Aerials and dynamic wallpapers that no
/// public API can set — through WallpaperAgent's own store.
enum WallpaperManager {
    private static let storeURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")

    static func set(_ picture: URL) {
        for screen in NSScreen.screens {
            do {
                try NSWorkspace.shared.setDesktopImageURL(picture, for: screen, options: [:])
            } catch {
                Log.shared.log("wallpaper: \(screen.localizedName) — \(error.localizedDescription)")
            }
        }
        Log.shared.log("wallpaper: \(picture.lastPathComponent)")
    }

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
}

/// Pictures offered in the Focus Filter: the system's still desktop pictures
/// and images in ~/Pictures and ~/Desktop.
enum PictureLibrary {
    private static let imageTypes: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]

    private static let roots: [(String, Int)] = [
        (NSHomeDirectory() + "/Pictures", 3),
        (NSHomeDirectory() + "/Desktop", 1),
        ("/Library/Desktop Pictures", 2),
        ("/System/Library/Desktop Pictures", 2),
    ]

    static func all() -> [URL] {
        roots.flatMap { root, depth in
            AppCatalog.files(in: URL(fileURLWithPath: root), maxDepth: depth) {
                imageTypes.contains($0.pathExtension.lowercased())
            }
        }
    }

    static func name(of url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }
}
