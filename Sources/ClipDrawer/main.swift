import AppKit
import ClipDrawerUI
import Foundation

MainActor.assumeIsolated {
    if let status = PictureReader.run(CommandLine.arguments) { exit(status) }
    if let status = TextReader.run(CommandLine.arguments) { exit(status) }
    PictureReader.helper = Bundle.main.executableURL
    let delegate = AppDelegate(updater: SparkleUpdater.ifConfigured())
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
