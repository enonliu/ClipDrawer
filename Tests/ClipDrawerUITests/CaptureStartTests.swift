import AppKit
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

/// What starts and ends a screenshot.
@MainActor
final class CaptureStartTests: XCTestCase {
    private let suite = "clipdrawer.tests.\(UUID().uuidString)"
    private var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent(suite) }
    private var model: AppModel!
    private var capture: CaptureController!

    override func setUp() async throws {
        model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder)
        capture = CaptureController(model: model)
    }

    override func tearDown() async throws {
        capture = nil
        model = nil
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    /// Closing the canvas takes its icon out of the Dock, and macOS tells of changed screens a moment later.
    /// A screenshot started meanwhile used to vanish.
    func testAChangeOfTheDockLeavesTheScreenshotAlone() throws {
        capture.start()
        let context = try XCTUnwrap(Images.context(width: 40, height: 30))
        let picture = try XCTUnwrap(ScreenPicture(try XCTUnwrap(context.makeImage())))
        // Every screen, as a real screenshot has.
        capture.show(NSScreen.screens.map { .init(screen: $0, picture: picture, windows: []) })
        XCTAssertEqual(capture.covers.count, NSScreen.screens.count)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        XCTAssertEqual(capture.covers.count, NSScreen.screens.count)
        capture.covers.first?.panel.onEscape()
        XCTAssertTrue(capture.covers.isEmpty)
    }

    /// The shortcut also works while an alert waits, and used to cover the screen with a screenshot that did not react.
    func testNoScreenshotWhileAnAlertWaits() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let session = NSApplication.shared.beginModalSession(for: window)
        defer { NSApp.endModalSession(session); window.orderOut(nil) }
        XCTAssertNotNil(NSApp.modalWindow)
        capture.begin()
        XCTAssertFalse(capture.isStarting)
        XCTAssertTrue(capture.covers.isEmpty)
    }
}
