import AppKit
import ClipDrawerUI

MainActor.assumeIsolated {
    if let status = PictureReader.run(CommandLine.arguments) { exit(status) }
    PictureReader.helper = Bundle.main.executableURL
    let delegate = AppDelegate()
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
