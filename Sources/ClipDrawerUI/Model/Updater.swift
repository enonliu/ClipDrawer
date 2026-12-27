/// What the interface needs to know about updates. The app itself brings Sparkle, so that tests and snapshots
/// neither load it nor look for updates.
@MainActor
public protocol Updater: AnyObject {
    var version: String { get }
    var checksAutomatically: Bool { get set }
    /// Shows its own windows, also when there is nothing new.
    func check()
}
