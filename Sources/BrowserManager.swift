import AppKit

/// A web browser installed on the system that can handle https URLs.
struct BrowserApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let url: URL

    var id: String { bundleID }
}

/// Enumerates installed browsers and reads / sets the system default browser.
enum BrowserManager {
    /// A representative https URL used to ask LaunchServices which apps are browsers.
    private static let probeURL = URL(string: "https://www.apple.com")!

    /// All installed applications that can open https URLs, i.e. web browsers.
    static func installedBrowsers() -> [BrowserApp] {
        var seen = Set<String>()
        var result: [BrowserApp] = []
        for url in NSWorkspace.shared.urlsForApplications(toOpen: probeURL) {
            guard let bundle = Bundle(url: url),
                  let bundleID = bundle.bundleIdentifier,
                  bundleID != Bundle.main.bundleIdentifier,
                  seen.insert(bundleID.lowercased()).inserted else { continue }
            result.append(BrowserApp(bundleID: bundleID, name: AppCatalog.displayName(of: url), url: url))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The bundle identifier of the current default browser, if resolvable.
    static func currentDefaultBrowserBundleID() -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(toOpen: probeURL) else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }

    static func isDefault(_ bundleID: String) -> Bool {
        currentDefaultBrowserBundleID()?.lowercased() == bundleID.lowercased()
    }

    /// Make `bundleID` the default browser. Tries the silent route first and
    /// falls back to the public API (which shows macOS's confirmation dialog).
    static func setDefaultBrowser(bundleID: String) async -> Bool {
        if isDefault(bundleID) { return true }
        if await setSilently(bundleID: bundleID) { return true }
        Log.shared.log("browser: silent switch did not take — falling back to the public API")
        return await setWithPrompt(bundleID: bundleID) == nil
    }

    // MARK: - Silent switch (private)

    private static let handlersURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences/com.apple.LaunchServices/com.apple.launchservices.secure.plist")

    /// Rewrite LaunchServices' per-user handler table and restart `lsd`, which
    /// re-reads it on launch. This skips the "change default browser?" prompt
    /// that `lsd` raises for every public API. Verified on macOS 27.2.
    private static func setSilently(bundleID: String) async -> Bool {
        let id = bundleID.lowercased()
        do {
            var root: [String: Any] = [:]
            if let data = try? Data(contentsOf: handlersURL),
               let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                root = plist
            }
            var handlers = root["LSHandlers"] as? [[String: Any]] ?? []
            let wanted: [(String, String)] = [
                ("LSHandlerURLScheme", "http"), ("LSHandlerURLScheme", "https"),
                ("LSHandlerContentType", "public.html"), ("LSHandlerContentType", "public.xhtml"),
            ]
            for (key, value) in wanted {
                if let i = handlers.firstIndex(where: { ($0[key] as? String)?.lowercased() == value }) {
                    handlers[i]["LSHandlerRoleAll"] = id
                    handlers[i].removeValue(forKey: "LSHandlerRoleViewer")
                } else {
                    handlers.append([key: value, "LSHandlerRoleAll": id,
                                     "LSHandlerPreferredVersions": ["LSHandlerRoleAll": "-"]])
                }
            }
            root["LSHandlers"] = handlers
            let data = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
            try data.write(to: handlersURL, options: .atomic)
        } catch {
            Log.shared.log("browser: couldn't write handler table — \(error.localizedDescription)")
            return false
        }
        System.killall("lsd")
        for _ in 0..<20 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if isDefault(bundleID) {
                Log.shared.log("browser: now default = \(bundleID) (silent)")
                return true
            }
        }
        return false
    }

    // MARK: - Prompted switch (public, from FocusBrowser)

    /// `setDefaultApplication` only succeeds from a foreground app, and doesn't
    /// call back until the user answers the system dialog. Its completion can
    /// arrive more than once, so it's claimed exactly once.
    private static func setWithPrompt(bundleID: String) async -> Error? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSError(domain: "MacFocus", code: 1,
                           userInfo: [NSLocalizedDescriptionKey: "\(bundleID) not found"])
        }
        return await withCheckedContinuation { continuation in
            let once = OneShot()
            DispatchQueue.main.async {
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
                NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { error in
                    DispatchQueue.main.async {
                        NSApp.setActivationPolicy(.accessory)
                        guard once.claim() else { return }
                        Log.shared.log("browser: prompted switch → \(error.map { "\(($0 as NSError).code)" } ?? "ok")")
                        continuation.resume(returning: error)
                    }
                }
            }
        }
    }

    private final class OneShot {
        private let lock = NSLock()
        private var claimed = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
    }
}
