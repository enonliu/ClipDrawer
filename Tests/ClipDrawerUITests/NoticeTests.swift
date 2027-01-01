import AppKit
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class NoticeTests: XCTestCase {
    private let content = Notice.Content(symbol: "timer", title: "title", detail: "detail", action: nil)

    func testItShowsWithoutTakingTheKeyboard() throws {
        let notice = Notice()
        notice.show(content)
        let panel = try XCTUnwrap(notice.panel)
        XCTAssertTrue(panel.isVisible)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertGreaterThan(panel.frame.width, 150)
        notice.hide()
        XCTAssertNil(notice.panel)
        XCTAssertFalse(panel.isVisible)
    }

    func testItWaitsForSomeoneWhoIsAway() {
        let notice = Notice()
        var idle = 600.0
        notice.idle = { idle }
        notice.show(content)
        for _ in 0..<100 { notice.tick() }
        XCTAssertNotNil(notice.panel)
        idle = 0
        for _ in 0..<Notice.duration { notice.tick() }
        XCTAssertNil(notice.panel)
        notice.show(.textCopied)
        for _ in 0..<6 { notice.tick() }
        XCTAssertNil(notice.panel, "a short hint goes sooner")
    }

    func testItSaysWhatComesNextAndDoesIt() throws {
        let suite = "clipdrawer.tests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let focus = FocusModel(defaults: UserDefaults(suiteName: suite)!, clock: { now })
        focus.setVolume(0)
        var said: [Notice.Content] = []
        focus.phaseEnded = { said.append(.ended($0, focus: focus, todo: "a")) }
        focus.start()
        now += 1500
        focus.tick()
        XCTAssertEqual(said.last?.detail, "a")
        XCTAssertTrue(try XCTUnwrap(said.last?.title).contains("5"))
        now += 300
        focus.tick()
        XCTAssertEqual(said.count, 2)
        XCTAssertFalse(focus.timer.isRunning)
        try XCTUnwrap(said.last?.action).run()
        XCTAssertTrue(focus.isWorking)
        focus.pause()
    }
}
