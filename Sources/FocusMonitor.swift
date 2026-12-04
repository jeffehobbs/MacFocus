import Foundation

/// A named Focus mode discovered from the system's Focus configuration.
struct FocusMode: Identifiable, Hashable {
    let id: String            // canonical identifier
    let name: String
    var aliases: Set<String> = []   // other ids that refer to this same mode

    /// True if `raw` names this mode via its canonical id or any alias.
    func matches(_ raw: String) -> Bool { raw == id || aliases.contains(raw) }
}

/// Watches the (undocumented, TCC-protected) Focus state files and reports the
/// currently active Focus. Requires Full Disk Access to read. From FocusBrowser 1.0.
///
/// macOS has no public API to read the *named* active Focus, so we read the
/// same files the system maintains:
///   ~/Library/DoNotDisturb/DB/Assertions.json         — active mode identifier
///   ~/Library/DoNotDisturb/DB/ModeConfigurations.json — id -> name mapping
final class FocusMonitor {
    static let dbDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/DoNotDisturb/DB", isDirectory: true)
    static let assertionsURL = dbDirectory.appendingPathComponent("Assertions.json")
    static let configurationsURL = dbDirectory.appendingPathComponent("ModeConfigurations.json")

    /// Called on the main queue whenever the active Focus may have changed.
    /// Passes the active mode identifier (nil when no Focus is active) and the
    /// full id -> name map of known Focus modes.
    var onChange: ((_ activeModeID: String?, _ modes: [FocusMode]) -> Void)?

    private var dirSource: DispatchSourceFileSystemObject?
    private var dirFD: Int32 = -1
    private var pollTimer: Timer?
    private var lastActiveID: String?? = nil // double optional: nil = never reported

    // MARK: - Access check

    /// Whether we can currently read the Focus database (i.e. Full Disk Access
    /// has been granted). Reading a TCC-protected file throws when denied.
    static func hasAccess() -> Bool {
        do {
            _ = try Data(contentsOf: assertionsURL)
            return true
        } catch {
            let ns = error as NSError
            // A "no such file" is fine (no Focus ever set); permission errors mean no access.
            if ns.domain == NSCocoaErrorDomain,
               ns.code == NSFileReadNoSuchFileError || ns.code == NSFileNoSuchFileError {
                return true
            }
            return false
        }
    }

    // MARK: - Lifecycle

    func start() {
        stop()
        startDirectoryWatch()
        // Safety-net poll in case the directory watch misses an atomic replace.
        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.evaluate(force: false)
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        evaluate(force: true)
    }

    func stop() {
        dirSource?.cancel()
        dirSource = nil
        if dirFD >= 0 { close(dirFD); dirFD = -1 }
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func startDirectoryWatch() {
        let fd = open(Self.dbDirectory.path, O_EVTONLY)
        guard fd >= 0 else { return } // will fall back to polling
        dirFD = fd
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib],
            queue: .main)
        source.setEventHandler { [weak self] in
            self?.evaluate(force: false)
        }
        source.setCancelHandler { [weak self] in
            if let self, self.dirFD >= 0 { close(self.dirFD); self.dirFD = -1 }
        }
        source.resume()
        dirSource = source
    }

    // MARK: - Reading

    /// Re-read the Focus files and fire onChange if the active mode changed.
    func evaluate(force: Bool) {
        let assertionsData = try? Data(contentsOf: Self.assertionsURL)
        let configData = try? Data(contentsOf: Self.configurationsURL)

        let modes: [FocusMode]
        if let configData, let json = try? JSONSerialization.jsonObject(with: configData) {
            modes = Self.parseModes(from: json)
        } else { modes = [] }

        let rawActive = Self.activeModeID(
            assertions: assertionsData.flatMap { try? JSONSerialization.jsonObject(with: $0) },
            configurations: configData.flatMap { try? JSONSerialization.jsonObject(with: $0) })
        let active = rawActive.map { Self.canonicalID($0, in: modes) }

        if force || lastActiveID != .some(active) {
            if !force { Log.shared.log("Focus changed → \(active ?? "none") (raw \(rawActive ?? "nil"))") }
            lastActiveID = .some(active)
            onChange?(active, modes)
        }
    }

    /// Parse Assertions.json for the active mode identifier. Returns nil when no
    /// Focus is active.
    static func readActiveModeID() -> String? {
        func json(_ url: URL) -> Any? {
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        }
        return activeModeID(assertions: json(assertionsURL), configurations: json(configurationsURL))
    }

    /// The active Focus: one switched on by hand (or by Smart/Driving/Sleep
    /// triggers, which also write assertions) wins; otherwise a Focus whose
    /// schedule covers `now`. Scheduled Focuses never appear in Assertions.json —
    /// donotdisturbd computes them from the triggers in ModeConfigurations.json.
    static func activeModeID(assertions: Any?, configurations: Any?, now: Date = Date()) -> String? {
        if let assertions, let manual = parseActiveModeID(from: assertions) { return manual }
        guard let configurations else { return nil }
        let lastUserChange = assertions.map(lastUserChangeDate) ?? .distantPast
        return parseScheduledModeID(from: configurations, now: now, notBefore: lastUserChange)
    }

    /// When the user last toggled Focus by hand (e.g. turned a scheduled Focus
    /// off in Control Center). A schedule period that began before this is
    /// considered overridden until the next period starts.
    static func lastUserChangeDate(in json: Any) -> Date {
        var latest = 0.0
        for case let records as [Any] in allValues(forKey: "storeInvalidationRequestRecords", in: json) {
            for case let r as [String: Any] in records where r["invalidationRequestReason"] as? String == "user-changed-state" {
                latest = max(latest, r["invalidationRequestDateTimestamp"] as? Double ?? 0)
            }
        }
        for case let records as [Any] in allValues(forKey: "storeInvalidationRecords", in: json) {
            for case let r as [String: Any] in records where r["invalidationReason"] as? String == "user-changed-state" {
                latest = max(latest, r["invalidationDateTimestamp"] as? Double ?? 0)
            }
        }
        return Date(timeIntervalSinceReferenceDate: latest)
    }

    /// The mode whose enabled schedule covers `now` (most recently started wins),
    /// ignoring periods that began before `notBefore`.
    ///
    /// Schedule triggers look like:
    ///   {"class": "DNDModeConfigurationScheduleTrigger", "enabledSetting": 2,
    ///    "timePeriodWeekdays": 31, "timePeriodStartTimeHour": 17, ... }
    /// where weekdays is a bitmask Mon=1 … Sun=64 and an end before the start
    /// means the period runs past midnight.
    static func parseScheduledModeID(from json: Any, now: Date, notBefore: Date) -> String? {
        guard let configs = firstValue(forKey: "modeConfigurations", in: json) as? [String: Any] else { return nil }
        let cal = Calendar.current
        var best: (id: String, start: Date)?
        for (key, value) in configs {
            guard let config = value as? [String: Any] else { continue }
            let id = ((config["mode"] as? [String: Any])?["modeIdentifier"] as? String) ?? key
            let triggers = (config["triggers"] as? [String: Any])?["triggers"] as? [[String: Any]] ?? []
            for t in triggers where t["class"] as? String == "DNDModeConfigurationScheduleTrigger"
                                 && t["enabledSetting"] as? Int == 2 {
                let days = t["timePeriodWeekdays"] as? Int ?? 0
                let sh = t["timePeriodStartTimeHour"] as? Int ?? 0, sm = t["timePeriodStartTimeMinute"] as? Int ?? 0
                let eh = t["timePeriodEndTimeHour"] as? Int ?? 0, em = t["timePeriodEndTimeMinute"] as? Int ?? 0
                for back in [1, 0] {   // a period can start yesterday and run past midnight
                    guard let day = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now)) else { continue }
                    let bit = 1 << ((cal.component(.weekday, from: day) + 5) % 7)   // Sun=1 → bit 6, Mon=2 → bit 0
                    guard days & bit != 0,
                          let start = cal.date(bySettingHour: sh, minute: sm, second: 0, of: day),
                          var end = cal.date(bySettingHour: eh, minute: em, second: 0, of: day) else { continue }
                    if end <= start { end = cal.date(byAdding: .day, value: 1, to: end) ?? end }
                    guard start <= now, now < end, start > notBefore else { continue }
                    if best == nil || start > best!.start { best = (id, start) }
                }
            }
        }
        return best?.id
    }

    /// Pure parser for the *currently active* Focus.
    ///
    /// Assertions.json holds two kinds of records: `storeAssertionRecords` are
    /// live (a Focus is on) and `storeInvalidationRecords` are ended assertions.
    /// We must read only the live ones — otherwise an ended "Do Not Disturb"
    /// record looks like an active Focus. When no live assertion exists, no
    /// Focus is active and we return nil.
    ///
    /// Several can be live at once. A Focus the user switched on by hand
    /// (`assertionDetailsReason` = "user-action") beats an automatic one: a
    /// Smart Activation assertion, even one made later (and possibly by another
    /// device), stays in the file without changing the Focus the system shows.
    /// Within the same kind, prefer the most recently started.
    static func parseActiveModeID(from json: Any) -> String? {
        let liveArrays = allValues(forKey: "storeAssertionRecords", in: json)
            .compactMap { $0 as? [Any] }
        var best: (id: String, manual: Bool, ts: Double)?
        for records in liveArrays {
            for record in records {
                guard let id = firstString(forKey: "assertionDetailsModeIdentifier", in: record) else { continue }
                let manual = firstString(forKey: "assertionDetailsReason", in: record) == "user-action"
                let ts = (firstValue(forKey: "assertionStartDateTimestamp", in: record) as? Double) ?? 0
                if let b = best, (b.manual && !manual) || (b.manual == manual && ts <= b.ts) { continue }
                best = (id, manual, ts)
            }
        }
        return best?.id
    }

    /// Parse ModeConfigurations.json into the set of known Focus modes.
    static func readModes() -> [FocusMode] {
        guard let data = try? Data(contentsOf: configurationsURL),
              let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        return parseModes(from: json)
    }

    /// Pure parser for the mode-configuration structure. Each mode's canonical
    /// id is its inner `identifier` (reverse-DNS, stable) when present, else the
    /// dictionary key; both are kept as aliases so any id the system reports in
    /// Assertions.json resolves back to the same mode.
    static func parseModes(from json: Any) -> [FocusMode] {
        guard let configs = firstValue(forKey: "modeConfigurations", in: json) as? [String: Any] else {
            return []
        }
        var result: [FocusMode] = []
        var seenNames = Set<String>()
        for (key, value) in configs.sorted(by: { $0.key < $1.key }) {
            let mode = (value as? [String: Any])?["mode"] as? [String: Any]
            let name = (mode?["name"] as? String) ?? (firstString(forKey: "name", in: value) ?? "")
            guard !name.isEmpty, !seenNames.contains(name) else { continue }
            seenNames.insert(name)
            let inner = mode?["identifier"] as? String
            let canonical = inner ?? key
            var aliases: Set<String> = [key]
            if let inner { aliases.insert(inner) }
            // The active assertion typically reports the reverse-DNS modeIdentifier.
            if let modeIdent = mode?["modeIdentifier"] as? String { aliases.insert(modeIdent) }
            result.append(FocusMode(id: canonical, name: name, aliases: aliases))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Resolve any raw id the system reports to the canonical id of its mode.
    static func canonicalID(_ raw: String, in modes: [FocusMode]) -> String {
        modes.first { $0.matches(raw) }?.id ?? raw
    }

    /// Human-readable name for a mode id (canonical or alias), falling back to the raw id.
    static func name(for modeID: String, in modes: [FocusMode]) -> String {
        modes.first { $0.matches(modeID) }?.name ?? modeID
    }

    /// `MacFocus --focus`: print what the app can see of the Focus database.
    static func dump() {
        print("access: \(hasAccess())")
        for url in [assertionsURL, configurationsURL] {
            do {
                let data = try Data(contentsOf: url)
                print("\(url.lastPathComponent): \(data.count) bytes")
                
            } catch {
                print("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        let modes = readModes()
        print("modes: \(modes.map { "\($0.name)=\($0.id)" })")
        print("active: \(readActiveModeID() ?? "none")")

        // Why: the raw records behind that answer.
        func json(_ url: URL) -> Any? {
            (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        }
        func show(_ v: Any) -> String {
            (try? JSONSerialization.data(withJSONObject: v, options: [.prettyPrinted, .sortedKeys]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "\(v)"
        }
        if let a = json(assertionsURL) {
            print("manual: \(parseActiveModeID(from: a) ?? "none")")
            print("last user change: \(lastUserChangeDate(in: a))")
            for v in allValues(forKey: "storeAssertionRecords", in: a) { print("live assertions: \(show(v))") }
            for v in allValues(forKey: "storeInvalidationRecords", in: a) { print("invalidations: \(show(v))") }
            for v in allValues(forKey: "storeInvalidationRequestRecords", in: a) { print("invalidation requests: \(show(v))") }
        }
        if let c = json(configurationsURL),
           let configs = firstValue(forKey: "modeConfigurations", in: c) as? [String: Any] {
            print("scheduled (ignoring user changes): \(parseScheduledModeID(from: c, now: Date(), notBefore: .distantPast) ?? "none")")
            for (key, value) in configs {
                let mode = (value as? [String: Any])?["mode"] as? [String: Any]
                let triggers = ((value as? [String: Any])?["triggers"] as? [String: Any])?["triggers"] ?? []
                print("trigger \(mode?["name"] ?? key) \(mode?["modeIdentifier"] ?? ""): \(show(triggers))")
            }
        }
    }

    // MARK: - Defensive JSON search

    private static func firstValue(forKey key: String, in json: Any) -> Any? {
        if let dict = json as? [String: Any] {
            if let v = dict[key] { return v }
            for (_, v) in dict {
                if let found = firstValue(forKey: key, in: v) { return found }
            }
        } else if let arr = json as? [Any] {
            for v in arr {
                if let found = firstValue(forKey: key, in: v) { return found }
            }
        }
        return nil
    }

    private static func firstString(forKey key: String, in json: Any) -> String? {
        firstValue(forKey: key, in: json) as? String
    }

    /// Every value found for `key` anywhere in the structure.
    private static func allValues(forKey key: String, in json: Any) -> [Any] {
        var out: [Any] = []
        if let dict = json as? [String: Any] {
            for (k, v) in dict {
                if k == key { out.append(v) }
                out.append(contentsOf: allValues(forKey: key, in: v))
            }
        } else if let arr = json as? [Any] {
            for v in arr { out.append(contentsOf: allValues(forKey: key, in: v)) }
        }
        return out
    }
}
