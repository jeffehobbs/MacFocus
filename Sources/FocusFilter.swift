import AppIntents
import Foundation

// MARK: - Entities offered by the Focus Filter

struct AppItem: AppEntity {
    let id: String          // bundle identifier
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "App" }
    static var defaultQuery = AppItemQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct AppItemQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [AppItem] {
        identifiers.compactMap { id in AppCatalog.app(bundleID: id).map { AppItem(id: id, name: $0.name) } }
    }

    func suggestedEntities() async throws -> [AppItem] {
        AppCatalog.installed().map { AppItem(id: $0.bundleID, name: $0.name) }
    }

    func entities(matching string: String) async throws -> [AppItem] {
        try await suggestedEntities().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
}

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
/// over), which MacFocus treats as "put things back".
///
/// Must be installed in /Applications or the filter never appears.
struct MacFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "MacFocus"
    static var description = IntentDescription("Dock, desktop picture and browser for this Focus.")

    @Parameter(title: "Dock")
    var dock: [AppItem]?

    @Parameter(title: "Desktop Picture")
    var picture: PictureItem?

    @Parameter(title: "Browser")
    var browser: BrowserItem?

    var profile: Profile {
        Profile(dock: (dock ?? []).map(\.id), picture: picture?.id, browser: browser?.id)
    }

    var displayRepresentation: DisplayRepresentation {
        var parts: [String] = []
        if let dock, !dock.isEmpty { parts.append(dock.count == 1 ? "1 app" : "\(dock.count) apps") }
        if let picture { parts.append(picture.name) }
        if let browser { parts.append(browser.name) }
        return DisplayRepresentation(title: "\(parts.isEmpty ? "Not set" : parts.joined(separator: " · "))")
    }

    func perform() async throws -> some IntentResult {
        // Stay in perform() until the change has settled: macOS asks the app to
        // quit ~250ms after it returns.
        await AppModel.shared.request(profile, reason: "filter")
        return .result()
    }
}

/// What one Focus asks for. Empty means "no Focus" (restore).
struct Profile: Equatable, Codable {
    var dock: [String] = []
    var picture: String?
    var browser: String?

    var isEmpty: Bool { dock.isEmpty && picture == nil && browser == nil }
}
