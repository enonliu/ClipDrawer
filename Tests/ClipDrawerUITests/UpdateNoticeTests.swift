import AppKit
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class UpdateNoticeTests: XCTestCase {
    private var language = Language.current

    override func setUp() async throws {
        language = Language.current
        Language.current = .chinese
    }

    override func tearDown() async throws { Language.current = language }

    func testAResultReplacesTheCheckAndHoldsNothing() {
        let updates = UpdateNotice()
        updates.check { XCTFail("nobody cancelled") }
        XCTAssertTrue(updates.isChecking)
        updates.nothingNew(running: "0.10.0", published: "0.10.0", .newest)
        XCTAssertFalse(updates.isChecking)
        XCTAssertNil(NSApp.modalWindow)
        // Sparkle tears its windows down right after. The result has to stay.
        updates.endCheck()
        XCTAssertEqual(updates.notice.content?.title, "已是最新版本")
        XCTAssertNotNil(updates.notice.panel)
        updates.notice.hide()
    }

    func testCancelling() throws {
        let updates = UpdateNotice()
        var cancelled = 0
        updates.check { cancelled += 1 }
        // Checking again shows the same check.
        updates.showCheck()
        try XCTUnwrap(updates.notice.content?.action).run()
        XCTAssertEqual(cancelled, 1)
        XCTAssertFalse(updates.isChecking)
        updates.notice.hide()
    }

    func testTheCheckStaysUntilItIsOver() {
        let updates = UpdateNotice()
        updates.notice.idle = { 0 }
        updates.check {}
        XCTAssertEqual(updates.notice.content?.stays, true)
        updates.endCheck()
        XCTAssertNil(updates.notice.panel)
    }

    func testABuildNewerThanTheReleaseIsNotCalledOld() {
        let said = Notice.Content.nothingNew(running: "0.10.0", published: "0.6.0", .newerThanPublished)
        XCTAssertEqual(said.detail, "你用的 0.10.0 比公开发布的 0.6.0 还新")
        // Without the version that was found there is still something to say.
        XCTAssertEqual(Notice.Content.nothingNew(running: "0.10.0", published: nil, .newerThanPublished).detail, "当前版本 0.10.0")
        Language.current = .english
        XCTAssertEqual(Notice.Content.nothingNew(running: "0.10.0", published: "0.6.0", .newerThanPublished).detail,
                       "Your 0.10.0 is newer than 0.6.0, the latest release")
    }

    /// The shortcut also works while an alert waits, and used to cover the screen with a screenshot that did not react.
    func testNoScreenshotWhileAnAlertWaits() throws {
        let suite = "clipdrawer.tests.\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { UserDefaults().removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder)
        let capture = CaptureController(model: model)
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
