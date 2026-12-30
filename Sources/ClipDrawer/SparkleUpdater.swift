import ClipDrawerUI
import Foundation
import Sparkle

/// Sparkle finds the new version, checks its signature, replaces the app and opens it again.
@MainActor
final class SparkleUpdater: Updater {
    private let driver: UpdateDriver
    private let updater: SPUUpdater

    private init() {
        driver = UpdateDriver(hostBundle: .main, delegate: nil)
        updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
        do { try updater.start() } catch { NSLog("Updates are not available: %@", error.localizedDescription) }
    }

    /// nil in builds without a place to look for updates, such as the test build.
    static func ifConfigured() -> SparkleUpdater? {
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? nil : SparkleUpdater()
    }

    var version: String { UpdateDriver.version }

    var checksAutomatically: Bool {
        get { updater.automaticallyChecksForUpdates }
        set { updater.automaticallyChecksForUpdates = newValue }
    }

    func check() { updater.checkForUpdates() }
}

/// Sparkle's own windows for a new version, and notices instead of its alerts, which would hold the whole app.
private final class UpdateDriver: SPUStandardUserDriver {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    private let notice = UpdateNotice()

    override func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) { notice.check(cancel: cancellation) }

    override func showUpdateInFocus() {
        if notice.isChecking { notice.showCheck() } else { super.showUpdateInFocus() }
    }

    override func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        notice.endCheck()
        super.showUpdateFound(with: appcastItem, state: state, reply: reply)
    }

    override func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        let info = (error as NSError).userInfo
        let reason = (info[SPUNoUpdateFoundReasonKey] as? NSNumber).flatMap { SPUNoUpdateFoundReason(rawValue: $0.int32Value) }
        let why: UpdateNotice.Reason = switch reason {
        case .onLatestVersion: .newest
        case .onNewerThanLatestVersion: .newerThanPublished
        case .systemIsTooOld: .needsNewerSystem
        default: .other
        }
        notice.nothingNew(running: Self.version, published: (info[SPULatestAppcastItemFoundKey] as? SUAppcastItem)?.displayVersionString, why)
        acknowledgement()
    }

    override func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        // The reason can be inside a more general error.
        let errors = Array(sequence(first: error as NSError) { $0.userInfo[NSUnderlyingErrorKey] as? NSError })
        NSLog("The update failed: %@", errors.map { "\($0.domain) \($0.code) \($0.localizedDescription)" }.joined(separator: " < "))
        let unverified = [SUError.signatureError, .validationError].map { Int($0.rawValue) }
        notice.failed(errors.contains { $0.domain == SUSparkleErrorDomain && unverified.contains($0.code) } ? .notVerified : .other)
        acknowledgement()
    }

    override func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        if !relaunched { notice.installed() }
        acknowledgement()
    }

    override func dismissUpdateInstallation() {
        notice.endCheck()
        super.dismissUpdateInstallation()
    }
}
