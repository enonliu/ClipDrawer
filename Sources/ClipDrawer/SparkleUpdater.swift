import ClipDrawerUI
import Foundation
import Sparkle

/// Sparkle finds the new version, checks its signature, replaces the app and opens it again.
@MainActor
final class SparkleUpdater: Updater {
    private let controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    /// nil in builds without a place to look for updates, such as the test build.
    static func ifConfigured() -> SparkleUpdater? {
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? nil : SparkleUpdater()
    }

    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var checksAutomatically: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func check() { controller.checkForUpdates(nil) }
}
