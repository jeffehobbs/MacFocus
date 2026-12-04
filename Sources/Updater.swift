import SwiftUI
import Sparkle

/// Checks GitHub Releases for a newer MacFocus and offers to install it.
///
/// The feed is `appcast.xml` attached to the latest release
/// (`SUFeedURL` in Info.plist), written by release.sh. Sparkle checks an update
/// twice before running it: an Ed25519 signature on the archive, made with the
/// private key in the login keychain (`SUPublicEDKey` is its public half), and
/// a match between the new bundle's Developer ID and the running one's.
///
/// Only copies that have this can be updated: 1.3 and earlier have no updater,
/// so anyone on those has to install 1.4 by hand once.
///
/// MacFocus is a menu-bar agent that runs all day, so a scheduled check rarely
/// happens with the app in front. Sparkle shows an update itself when the check
/// coincides with launch (MacFocus opens at login); otherwise it is a "gentle
/// reminder": a button in the menu-bar panel, instead of a window popping up
/// over whatever you're doing.
@MainActor
final class Updater: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    static let shared = Updater()

    /// False while a check is in flight.
    @Published private(set) var canCheck = false
    /// A scheduled check found an update that hasn't been shown yet.
    @Published private(set) var updateAvailable: String?

    private var controller: SPUStandardUpdaterController!

    private override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true,
                                                 updaterDelegate: nil,
                                                 userDriverDelegate: self)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheck)
    }

    func checkForUpdates() {
        // An agent app's windows open behind the frontmost app unless it is
        // activated first.
        NSApp.activate(ignoringOtherApps: true)
        controller.updater.checkForUpdates()
    }

    // MARK: SPUStandardUserDriverDelegate

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        let userInitiated = state.userInitiated
        MainActor.assumeIsolated {
            if !userInitiated {
                Log.shared.log("update: \(version) available")
                updateAvailable = version
            }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { updateAvailable = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { updateAvailable = nil }
    }
}
