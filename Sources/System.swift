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
