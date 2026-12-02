import AppIntents
import Foundation

// MARK: - Entities offered by the Focus Filter

struct PictureItem: AppEntity {
    let id: String          // file path

    var name: String { PictureLibrary.name(of: URL(fileURLWithPath: id)) }
    var folder: String { URL(fileURLWithPath: id).deletingLastPathComponent().lastPathComponent }

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Picture" }
    static var defaultQuery = PictureItemQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(folder)")
    }
}

struct PictureItemQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PictureItem] {
        identifiers.filter { FileManager.default.fileExists(atPath: $0) }.map(PictureItem.init)
    }

    func suggestedEntities() async throws -> [PictureItem] {
        PictureLibrary.all().map { PictureItem(id: $0.path) }
    }

    func entities(matching string: String) async throws -> [PictureItem] {
        try await suggestedEntities().filter { $0.id.localizedCaseInsensitiveContains(string) }
    }
}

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
/// over), which MacFocus treats as "put things back". The Dock isn't configured
/// here: each Focus keeps whatever Dock it was left with (see `DockMemory`).
///
/// Must be installed in /Applications or the filter never appears.
struct MacFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "MacFocus"
    static var description = IntentDescription("Desktop picture and browser for this Focus.")

    @Parameter(title: "Desktop Picture")
    var picture: PictureItem?

    @Parameter(title: "Browser")
    var browser: BrowserItem?

    var profile: Profile {
        Profile(picture: picture?.id, browser: browser?.id)
    }

    var displayRepresentation: DisplayRepresentation {
        let parts = [picture?.name, browser?.name].compactMap { $0 }
        return DisplayRepresentation(title: "\(parts.isEmpty ? "Not set" : parts.joined(separator: " · "))")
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
    var picture: String?
    var browser: String?

    var isEmpty: Bool { picture == nil && browser == nil }
}
