import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

/// Clicks through both pages in a window of its own, without moving the real pointer.
@MainActor
final class PageTests: XCTestCase {
    private let size = NSSize(width: 1400, height: 540)
    private var support: URL!
    private var suite = ""
    private var model: AppModel!
    private var drawer: DrawerState!
    private var panel: DrawerPanel!

    override func setUp() async throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        suite = "clipdrawer.tests.\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        settings.language = .chinese
        model = try AppModel(settings: settings, supportDirectory: support, pasteboard: NSPasteboard(name: .init(suite)))
        model.focus.toggleMute()
        model.addTodo("a")
        drawer = DrawerState(open: true, page: .focus)
        panel = DrawerPanel()
        panel.contentView = NSHostingView(rootView: RootView(model: model, settings: settings, drawer: drawer)
            .environment(\.showsHover, true).frame(width: size.width, height: size.height))
        panel.setFrame(NSRect(origin: NSScreen.main?.frame.origin ?? .zero, size: size), display: true)
        panel.makeKeyAndOrderFront(nil)
        wait(0.5)
    }

    override func tearDown() async throws {
        model.focus.pause()
        panel.orderOut(nil)
        panel.contentView = nil
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: support)
    }

    private func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// `points` start at the upper left corner of the drawer. More than one makes a drag.
    private func click(_ points: CGPoint...) {
        func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            let event = NSEvent.mouseEvent(
                with: type, location: NSPoint(x: point.x, y: size.height - point.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
            panel.sendEvent(event)
            wait(0.05)
        }
        send(.leftMouseDown, points[0])
        for point in points.dropFirst() { send(.leftMouseDragged, point) }
        send(.leftMouseUp, points.last!)
        wait(0.3)
    }

    private func anchors(in view: NSView) -> [TipAnchorView] {
        (view as? TipAnchorView).map { [$0] } ?? view.subviews.flatMap { anchors(in: $0) }
    }

    /// The middle of the button with this name.
    private func button(_ name: String, last: Bool = false) throws -> CGPoint {
        let named = anchors(in: panel.contentView!).filter { $0.text == name }.map { ($0, $0.convert($0.bounds, to: nil)) }
        // From the upper left to the lower right.
        let sorted = named.sorted { ($0.1.midX, -$0.1.midY) < ($1.1.midX, -$1.1.midY) }
        let frame = try XCTUnwrap(last ? sorted.last : sorted.first, name).1
        return CGPoint(x: frame.midX, y: size.height - frame.midY)
    }

    /// Every pane has to take its own clicks, whatever lies beside it.
    func testEveryPaneOfTheClipboardPageTakesClicks() throws {
        model.record(ClipPayload(text: "one"))
        model.record(ClipPayload(text: "two"))
        drawer.page = .clipboard
        wait(0.5)
        click(try button("收藏"))
        XCTAssertEqual(model.favorites.map(\.text), ["two"])
        click(try button("取消收藏", last: true))
        XCTAssertEqual(model.favorites.count, 0)
        click(try button("删除"))
        XCTAssertEqual(model.history.map(\.text), ["one"])
        click(try button("新建笔记"))
        XCTAssertNotNil(model.editor)
    }

    func testTheTabsSwitchThePage() {
        let y = size.height - DS.Size.tabStrip / 2, quarter = DS.Size.tabs.width / 4
        click(CGPoint(x: size.width / 2 - quarter, y: y))
        XCTAssertEqual(drawer.page, .clipboard)
        click(CGPoint(x: size.width / 2 + quarter, y: y))
        XCTAssertEqual(drawer.page, .focus)
    }

    func testATodoStartsTheTimer() throws {
        click(try button("为它专注"))
        XCTAssertEqual(model.focus.todo, model.todos[0].id)
        XCTAssertTrue(model.focus.isWorking)
        click(try button("加 5 分钟"))
        XCTAssertEqual(Double(model.focus.secondsLeft), 1800, accuracy: 5)
        click(try button("减 5 分钟"))
        XCTAssertEqual(Double(model.focus.secondsLeft), 1500, accuracy: 5)
        click(try button("暂停"))
        XCTAssertFalse(model.focus.timer.isRunning)
        click(try button("继续"))
        XCTAssertTrue(model.focus.isWorking)
        click(try button("跳到休息"))
        XCTAssertEqual(model.focus.timer.phase, .shortBreak)
        click(try button("结束休息"))
        XCTAssertEqual(model.focus.timer.phase, .focus)
    }

    func testTheControlsStandInTheMiddleOfTheDrawer() throws {
        let less = try button("减 5 分钟"), skip = try button("跳到休息")
        XCTAssertEqual((less.x + skip.x) / 2, size.width / 2, accuracy: 1)
    }

    func testASoundIsSwitchedByAClickAndTurnedByADrag() throws {
        // The upper left tile of the pane on the right.
        let side = (size.width - 2 * DS.Space.margin - 2 * DS.Space.gap - (size.width - 2 * DS.Space.margin) * 0.29) / 2
        let left = size.width - DS.Space.margin - side + DS.Space.l, width = (side - 2 * DS.Space.l - 20) / 3
        let y = DS.Space.margin + DS.Size.header + 40
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.35)
        click(CGPoint(x: left + 30, y: y))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0)
        click(CGPoint(x: left + 30, y: y))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.35)
        click(CGPoint(x: left + 30, y: y), CGPoint(x: left + 60, y: y), CGPoint(x: left + width * 0.8, y: y))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.8, accuracy: 0.03)
        click(try button("恢复这个场景的默认音量"))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.35)
    }
}
