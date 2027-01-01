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
        model.focus.setVolume(0)
        model.addTodo("a")
        drawer = DrawerState(open: true, page: .focus)
        drawer.todoGroup = nil
        panel = DrawerPanel()
        panel.contentView = NSHostingView(rootView: RootView(model: model, settings: settings, drawer: drawer)
            .environment(\.showsHover, true).frame(width: size.width, height: size.height))
        panel.onTurn = { [drawer] in drawer?.turn($0) }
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

    /// Lists keep rows that are gone as hidden views, to use them again.
    private func anchors(in view: NSView) -> [TipAnchorView] {
        view.isHidden ? [] : (view as? TipAnchorView).map { [$0] } ?? view.subviews.flatMap { anchors(in: $0) }
    }

    /// The middle of the button with this name.
    private func button(_ name: String, last: Bool = false) throws -> CGPoint {
        let named = anchors(in: panel.contentView!).filter { $0.text == name }.map { ($0, $0.convert($0.bounds, to: nil)) }
        // From the upper left to the lower right.
        let sorted = named.sorted { ($0.1.midX, -$0.1.midY) < ($1.1.midX, -$1.1.midY) }
        let frame = try XCTUnwrap(last ? sorted.last : sorted.first, name).1
        return CGPoint(x: frame.midX, y: size.height - frame.midY)
    }

    /// For what should be gone: `button` itself reports a failure then.
    private func hasButton(_ name: String) -> Bool { anchors(in: panel.contentView!).contains { $0.text == name } }

    /// With a tool in hand the canvas must not take the clicks meant for what is around it.
    func testEveryPartOfTheCanvasWindowTakesClicksWithAnyTool() throws {
        let context = try XCTUnwrap(Images.context(width: 600, height: 400))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        let payload = try XCTUnwrap(Images.payload(from: XCTUnwrap(context.makeImage()), dpi: 144)), png = try XCTUnwrap(payload.png)
        model.record(payload)
        let board = Board()
        board.add(png, scale: 2)
        var opened = 0, deleted: [UUID] = [], restored = 0
        let draft = Board()
        draft.add(png, scale: 2)
        XCTAssertTrue(draft.store(in: model.canvases))
        panel.contentView = NSHostingView(rootView: BoardView(board: board, model: model, actions: .init(open: { _ in opened += 1 }, delete: { deleted.append($0) }, restore: { XCTAssertEqual($0, draft.id); restored += 1 }))
            .environment(\.showsHover, true).frame(width: size.width, height: size.height))
        wait(0.5)
        let middle = CGPoint(x: BoardView.shelf + (size.width - BoardView.shelf) / 2, y: 300)
        for tool in [Mark.Tool.rect, .oval, .arrow, .pen, .highlighter, .counter, .mosaic, .text, .spotlight, .magnifier] {
            click(try button(tool.title))
            XCTAssertEqual(board.tool, tool)
            click(middle, CGPoint(x: middle.x + 40, y: middle.y + 30))
            if tool == .text { XCTAssertNotNil(board.annotation.typing) } else { XCTAssertEqual(board.annotation.marks.count, 1, "\(tool)") }
            click(try button("撤销一步"))
            XCTAssertEqual(board.annotation.marks.count, 0, "\(tool)")
            XCTAssertNil(board.annotation.typing)
            let wasWhite = board.isWhite
            click(try button(wasWhite ? "白色背景，点一下改为透明" : "透明背景，点一下改为白色"))
            XCTAssertNotEqual(board.isWhite, wasWhite, "\(tool)")
            let before = opened
            // New canvas, on the shelf.
            click(try button("右边变成空白拼图，现在这张留在草稿里"))
            XCTAssertEqual(opened, before + 1, "\(tool)")
            XCTAssertEqual(board.annotation.marks.count, 0, "\(tool)")
        }
        click(try button("选择和移动"))
        XCTAssertNil(board.tool)
        XCTAssertEqual(board.pieces.count, 1)
        // Both are in the list, the one on the right marked as such and not opened again.
        let before = opened
        click(try button("右边正在编辑的就是这张"))
        XCTAssertEqual(opened, before)
        click(try button("在右边打开这张草稿"))
        XCTAssertEqual(opened, before + 1)
        XCTAssertTrue(deleted.isEmpty)
        // The bins, from top to bottom: the newer one is not on disk yet, and comes first.
        click(try button("删除这张草稿"))
        XCTAssertEqual(deleted.count, 1)
        click(try button("删除这张草稿", last: true))
        XCTAssertEqual(Set(deleted), [board.id, draft.id])
        XCTAssertEqual(opened, before + 1)
        // Deleted, it says so in its place, and can be brought back from there.
        XCTAssertTrue(model.canvases.remove(draft.id))
        wait(0.5)
        XCTAssertFalse(hasButton("在右边打开这张草稿"))
        click(try button("把删除的拼图放回来"))
        XCTAssertEqual(restored, 1)
    }

    func testPicturesSayWhetherTheyAreOnTheCanvas() throws {
        let context = try XCTUnwrap(Images.context(width: 60, height: 40))
        model.record(try XCTUnwrap(Images.payload(from: XCTUnwrap(context.makeImage()), dpi: 144)))
        let item = try XCTUnwrap(model.recentPictures.first), board = Board()
        panel.contentView = NSHostingView(rootView: BoardView(board: board, model: model, actions: .init())
            .environment(\.showsHover, true).frame(width: size.width, height: size.height))
        wait(0.5)
        let name = "放进拼图：刚刚"
        click(try button(name))
        click(try button(name))
        XCTAssertEqual(board.count(of: item.id), 2)
        board.undo()
        XCTAssertEqual(board.count(of: item.id), 1, "as many as there are, not as many as were added")
        XCTAssertTrue(board.store(in: model.canvases))
        let saved = try XCTUnwrap(model.canvases.canvases.first)
        XCTAssertTrue(board.open(nil, from: model.canvases))
        XCTAssertEqual(board.count(of: item.id), 0, "another canvas")
        XCTAssertTrue(board.open(saved, from: model.canvases))
        XCTAssertEqual(board.count(of: item.id), 1)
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

    func testWhileEntriesArePickedAClickPicks() throws {
        for text in ["one", "two", "three"] { model.record(ClipPayload(text: text)) }
        drawer.page = .clipboard
        wait(0.5)
        let ids = model.history.map(\.id), rows = try (0..<3).map { index in
            CGPoint(x: 150, y: try button("删除").y + CGFloat(index) * (DS.Size.historyRow + 2))
        }
        // The button of each row, of which the first is as good as any.
        click(try button("选择，可以多选后一起拖出"))
        let first = try XCTUnwrap(drawer.picks.ids.first)
        XCTAssertEqual(drawer.picks.ids.count, 1)
        drawer.picks.toggle(first)
        // From now on plain clicks pick, and nothing is copied or moved up.
        click(rows[2])
        click(rows[0])
        XCTAssertEqual(drawer.picks.ids, [ids[2], ids[0]])
        XCTAssertFalse(hasButton("删除"))
        click(rows[2])
        XCTAssertEqual(drawer.picks.ids, [ids[0]])
        click(rows[0])
        XCTAssertEqual(drawer.picks.ids, [])
        XCTAssertEqual(model.history.map(\.id), ids)
        click(try button("结束选择（Esc）"))
        XCTAssertFalse(drawer.picks.isOn)
    }

    private func press(_ code: UInt16, _ characters: String = "") {
        panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                         context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
        wait(0.4)
    }

    private var fieldEditor: NSTextView? { (panel.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0 : nil } }

    /// The buttons of an entry keep their places: what favorites it stands at the end of the row, not in front of it.
    func testTheStarStandsWithTheOtherButtons() throws {
        model.record(ClipPayload(text: "one"))
        drawer.page = .clipboard
        wait(0.5)
        let star = try button("收藏"), delete = try button("删除"), edit = try button("编辑")
        XCTAssertEqual(star.y, delete.y, accuracy: 1)
        XCTAssertGreaterThan(star.x, delete.x)
        XCTAssertGreaterThan(delete.x, edit.x)
    }

    func testASearchEndsWithAClickElsewhereOrEscape() throws {
        model.record(ClipPayload(text: "one"))
        var closed = 0
        panel.onEscape = { closed += 1 }
        drawer.page = .clipboard
        wait(0.5)
        // An empty part of the list, and the gap between two panes.
        for aside in [CGPoint(x: 200, y: 400), CGPoint(x: size.width / 2, y: size.height - DS.Size.tabStrip - 2)] {
            for typed in ["", "nothing like this"] {
                click(try button("搜索历史"))
                let editor = try XCTUnwrap(fieldEditor, "the field takes the keyboard")
                if !typed.isEmpty { editor.insertText(typed, replacementRange: editor.selectedRange()); wait(0.3) }
                XCTAssertFalse(hasButton("搜索历史"))
                click(aside)
                XCTAssertNoThrow(try button("搜索历史"), "\(aside) \(typed)")
                XCTAssertNil(fieldEditor)
                XCTAssertNoThrow(try button("编辑"), "everything is listed again")
            }
        }
        // A click in the field itself changes nothing.
        let search = try button("搜索历史")
        click(search)
        click(CGPoint(x: search.x - 60, y: search.y))
        XCTAssertFalse(hasButton("搜索历史"))
        press(53, "\u{1b}")
        XCTAssertNoThrow(try button("搜索历史"))
        XCTAssertEqual(closed, 0, "the drawer stays open")
        press(53, "\u{1b}")
        XCTAssertEqual(closed, 1)
    }

    func testTheArrowKeysSwitchThePageUnlessTextIsBeingTyped() throws {
        panel.makeFirstResponder(nil)
        press(124)
        XCTAssertEqual(drawer.page, .focus, "there is nothing further to the right")
        press(123)
        XCTAssertEqual(drawer.page, .clipboard)
        click(try button("搜索历史"))
        let editor = try XCTUnwrap(fieldEditor)
        editor.insertText("abc", replacementRange: editor.selectedRange())
        press(124)
        XCTAssertEqual(drawer.page, .clipboard)
    }

    func testASwipeSidewaysTurnsThePageOnce() {
        var swipe = SidewaysSwipe()
        func move(_ x: CGFloat, _ y: CGFloat, began: Bool = false, isWheel: Bool = false, isMomentum: Bool = false, at time: TimeInterval = 0) -> Int? {
            swipe.take(x: x, y: y, began: began, isWheel: isWheel, isMomentum: isMomentum, at: time)
        }
        XCTAssertNil(move(-30, 2, began: true))
        XCTAssertEqual(move(-30, 2), 1)
        XCTAssertEqual(move(-90, 0), 0)
        XCTAssertEqual(move(-90, 0, isMomentum: true), 0)
        XCTAssertNil(move(30, 0, began: true))
        XCTAssertEqual(move(30, 0), -1)
        // Scrolling down a list that drifts a little.
        XCTAssertNil(move(20, 40, began: true))
        XCTAssertNil(move(60, 200))
        XCTAssertNil(move(200, 0, isMomentum: true))
        // A wheel.
        XCTAssertNil(move(0, 3, isWheel: true, at: 10))
        XCTAssertEqual(move(-3, 0, isWheel: true, at: 11), 1)
        XCTAssertEqual(move(-3, 0, isWheel: true, at: 11.1), 0)
        XCTAssertEqual(move(3, 0, isWheel: true, at: 12), -1)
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

    func testTheButtonOfATodoAndTheTimerAreOne() throws {
        click(try button("为它专注"))
        wait(0.6)
        let left = model.focus.secondsLeft
        click(try button("暂停"))
        XCTAssertFalse(model.focus.timer.isRunning)
        click(try button("继续"))
        XCTAssertTrue(model.focus.isWorking)
        XCTAssertEqual(Double(model.focus.secondsLeft), Double(left), accuracy: 3, "it goes on and does not start again")
        click(try button("暂停", last: true))
        XCTAssertFalse(model.focus.timer.isRunning)
        XCTAssertNoThrow(try button("继续"))
    }

    func testAButtonMovesATodoToAnotherLamp() throws {
        click(try button("移到以后：点一下，或按住拖到上面的灯"))
        XCTAssertEqual(model.todos[0].group, .later)
    }

    func testALampShowsOneGroupAndASecondClickAll() {
        // The first of four, as wide as the others while none is lit.
        let lamp = CGPoint(x: DS.Space.margin + DS.Space.list + 40, y: DS.Space.margin + DS.Size.header + 50)
        click(lamp)
        XCTAssertEqual(drawer.todoGroup, .inbox)
        XCTAssertTrue(hasButton("为它专注"))
        click(lamp)
        XCTAssertNil(drawer.todoGroup)
        drawer.todoGroup = .today
        // The row fades out first, which takes longer on a busy Mac.
        for _ in 0..<30 where hasButton("为它专注") { wait(0.1) }
        XCTAssertFalse(hasButton("为它专注"))
    }

    /// The old page leaves to its side while the new one comes in from the other, and then it is gone.
    func testPagesGlideWhenTurning() throws {
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let start = "开始计时", rest = try button(start).x
        drawer.turn(-1)
        var leaving: [CGFloat] = []
        for _ in 0..<12 {
            wait(0.03)
            if hasButton(start) { leaving.append(try button(start).x) }
        }
        XCTAssertTrue(leaving.contains { $0 > rest + 8 }, "Focus moves to the right: \(leaving)")
        wait(0.5)
        XCTAssertFalse(hasButton(start))
        drawer.turn(1)
        wait(0.6)
        XCTAssertEqual(try button(start).x, rest, accuracy: 1)
    }

    func testSoundsAreOfferedWhenARoundBegins() throws {
        let offer = "播放右边选好的声音，这一轮结束时停"
        XCTAssertFalse(hasButton(offer))
        click(try button("开始计时"))
        XCTAssertFalse(model.focus.isPlaying)
        wait(0.3)
        click(try button(offer))
        XCTAssertTrue(model.focus.isPlaying)
        wait(0.4)
        XCTAssertFalse(hasButton(offer))
    }

    func testTheControlsStandInTheMiddleOfTheDrawer() throws {
        let less = try button("减 5 分钟"), skip = try button("跳到休息")
        XCTAssertEqual((less.x + skip.x) / 2, size.width / 2, accuracy: 1)
    }

    func testASoundIsSwitchedByAClickAndTurnedByADrag() throws {
        // The upper left tile of the pane on the right.
        let side = (size.width - 2 * DS.Space.margin - 2 * DS.Space.gap - (size.width - 2 * DS.Space.margin) * 0.29) / 2
        let left = size.width - DS.Space.margin - side + DS.Space.list, width = (side - 2 * DS.Space.list - 2 * DS.Space.m) / 3
        let y = DS.Space.margin + DS.Size.header + 28 + DS.Space.m + 40
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.35)
        click(CGPoint(x: left + 30, y: y))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0)
        click(CGPoint(x: left + 30, y: y))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.35)
        click(CGPoint(x: left + 30, y: y), CGPoint(x: left + 60, y: y), CGPoint(x: left + width * 0.8, y: y))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.8, accuracy: 0.03)
        XCTAssertTrue(model.focus.isPlaying, "a sound that is turned up is heard")
        click(try button("恢复这个场景的默认音量"))
        XCTAssertEqual(model.focus.sounds.level(.rain), 0.35)
    }

    func testSoundsPlayWithoutTheTimerAndAMixIsSaved() throws {
        click(try button("播放声音，不用开始计时"))
        XCTAssertTrue(model.focus.isPlaying)
        XCTAssertFalse(model.focus.timer.isRunning)
        click(try button("停止声音"))
        XCTAssertFalse(model.focus.isPlaying)

        model.focus.set(.fire, to: 0.5)
        wait(0.3)
        click(try button("把现在的组合和音量存为自定义"))
        XCTAssertEqual(model.focus.sounds.mix?.name, "自定义 1")
        XCTAssertEqual(model.focus.sounds.mix?.levels[.fire], 0.5)
    }

    func testAClickOnTheTitleOfATodoEditsIt() throws {
        // On the right of the circle in front of the title, at the height of the actions.
        let actions = try button("为它专注")
        click(CGPoint(x: DS.Space.margin + 70, y: actions.y - 8))
        let editor = try XCTUnwrap(panel.firstResponder as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("b", replacementRange: editor.selectedRange())
        panel.makeFirstResponder(nil)
        wait(0.3)
        XCTAssertEqual(model.todos[0].title, "b")
    }
}
