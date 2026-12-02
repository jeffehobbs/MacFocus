import AppIntents
import Foundation

// MARK: - Entities offered by the Focus Filter

struct BrowserItem: AppEntity {
    let id: String          // bundle identifier
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Browser" }
    static var defaultQuery = BrowserItemQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BrowserItemQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [BrowserItem] {
        BrowserManager.installedBrowsers()
            .filter { identifiers.contains($0.bundleID) }
            .map { BrowserItem(id: $0.bundleID, name: $0.name) }
    }

    func suggestedEntities() async throws -> [BrowserItem] {
        BrowserManager.installedBrowsers().map { BrowserItem(id: $0.bundleID, name: $0.name) }
    }
}

// MARK: - The filter

/// Added per Focus in System Settings ▸ Focus ▸ (a Focus) ▸ Add Filter.
/// macOS calls `perform()` with the chosen values when that Focus turns on, and
/// with everything empty when it turns off (or a Focus without this filter takes
/// over), which MacFocus treats as "put things back". The Dock and wallpaper
/// aren't configured here: each Focus keeps whatever it was left with (see
/// `ContextMemory`).
///
/// Must be installed in /Applications or the filter never appears.
struct MacFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "MacFocus"
    static var description = IntentDescription("Default browser for this Focus.")

    @Parameter(title: "Browser")
    var browser: BrowserItem?

    var profile: Profile {
        Profile(browser: browser?.id)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(browser?.name ?? "No browser selected")")
    }

    func perform() async throws -> some IntentResult {
        // Stay in perform() until the change has settled: macOS asks the app to
        // quit ~250ms after it returns.
        await AppModel.shared.request(profile, reason: "filter")
        return .result()
    }
}

/// What one Focus's filter asks for. Empty means "no Focus" (restore).
struct Profile: Equatable, Codable {
    var browser: String?

    var isEmpty: Bool { browser == nil }
}
