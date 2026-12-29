import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

@MainActor
final class RegressionTests: XCTestCase {
    private var support: URL!
    private var pasteboard: NSPasteboard!
    private var suite: String!

    override func setUp() async throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        pasteboard = NSPasteboard(name: .init("clipdrawer.tests.\(UUID().uuidString)"))
        suite = "clipdrawer.tests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: support)
    }

    private func makeModel() throws -> AppModel {
        try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!),
                     supportDirectory: support, pasteboard: pasteboard)
    }

    private func bitmap(width: Int) -> NSBitmapImageRep {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width / 2, bitsPerSample: 8,
                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    }

    private func wait(_ what: String, until done: () -> Bool) {
        let limit = Date().addingTimeInterval(5)
        while !done(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(done(), what)
    }

    // MARK: Reading the pasteboard

    func testImageCopiedInSafariIsAnImage() throws {
        let address = "https://example.com/a%20b.png"
        pasteboard.declareTypes([.tiff, .URL, .string], owner: nil)
        pasteboard.setData(bitmap(width: 8).tiffRepresentation!, forType: .tiff)
        pasteboard.setString(address, forType: .URL)
        pasteboard.setString("https://example.com/a b.png", forType: .string)
        XCTAssertEqual(RawClip.read(pasteboard)?.payload()?.kind, .image)
    }

    func testSpreadsheetCellsStayTextAndLinksStayText() throws {
        pasteboard.declareTypes([.string, .tiff], owner: nil)
        pasteboard.setString("https://example.com/", forType: .string)
        pasteboard.setData(bitmap(width: 8).tiffRepresentation!, forType: .tiff)
        XCTAssertEqual(RawClip.read(pasteboard)?.payload()?.kind, .text)
        pasteboard.declareTypes([.string, .URL], owner: nil)
        pasteboard.setString("https://example.com/", forType: .string)
        pasteboard.setString("https://example.com/", forType: .URL)
        XCTAssertEqual(RawClip.read(pasteboard)?.payload()?.kind, .text)
    }

    func testRetinaVersionOfACopiedImageIsKept() throws {
        let tiff = try XCTUnwrap(NSBitmapImageRep.representationOfImageReps(
            in: [bitmap(width: 8), bitmap(width: 16)], using: .tiff, properties: [:]))
        XCTAssertEqual(Images.payload(from: tiff)?.width, 16)
    }

    func testCopyWrittenAfterThePasteboardWasClearedIsNotMissed() {
        var seen: [ClipPayload] = []
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { seen.append($0) }
        pasteboard.clearContents()
        monitor.check()
        pasteboard.setString("late", forType: .string)
        monitor.check()
        wait("the copy arrives") { seen.map(\.text) == ["late"] }
    }

    func testCopyingFilesBackIsNotRecordedAgain() {
        var seen = 0
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { _ in seen += 1 }
        PasteboardWriter.write(paths: ["/tmp/a.txt", "/tmp/b.txt"], to: pasteboard)
        monitor.check()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(seen, 0)
        guard case .ready(let payload) = RawClip.read(pasteboard) else { return XCTFail("no files") }
        XCTAssertEqual(payload.paths, ["/tmp/a.txt", "/tmp/b.txt"])
    }

    // MARK: Model

    func testDraggingFavoritesAndTodosDown() throws {
        let model = try makeModel()
        for text in ["c", "b", "a"] { model.record(ClipPayload(text: text)) }
        // The newest favorite comes first.
        for item in model.history.reversed() { model.toggleFavorite(item) }
        XCTAssertEqual(model.favorites.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(try makeModel().favorites.map(\.text), ["a", "b", "c"])
        model.moveFavorite(model.favorites[0].id, onto: model.favorites[2].id)
        XCTAssertEqual(model.favorites.map(\.text), ["b", "c", "a"])

        for title in ["1", "2", "3"] { model.addTodo(title) }
        model.moveTodo(model.todos[0].id, to: .inbox, onto: model.todos[1].id)
        XCTAssertEqual(model.todos(in: .inbox).map(\.title), ["2", "1", "3"])
        model.moveTodo(model.todos(in: .inbox)[2].id, to: .today)
        XCTAssertEqual(model.todos(in: .today).map(\.title), ["3"])
        XCTAssertEqual(try makeModel().todos(in: .inbox).map(\.title), ["2", "1"])
    }

    func testUnstarringDuplicatesUndoesAllOfThem() throws {
        let model = try makeModel()
        model.record(ClipPayload(text: "a"))
        model.toggleFavorite(model.history[0])
        var twin = model.favorites[0]
        twin.id = UUID()
        twin.name = "from the other Mac"
        try model.folder.favorites.write(twin)
        let reopened = try makeModel()
        reopened.toggleFavorite(reopened.history[0])
        XCTAssertTrue(reopened.favorites.isEmpty)
        reopened.undo()
        XCTAssertEqual(reopened.favorites.count, 2)
    }

    func testSyncedFolderIsReadAfterStarting() throws {
        let cloud = support.appendingPathComponent("cloud")
        try DataFolder(root: cloud).todos.write(Todo(title: "synced", order: 1))
        UserDefaults(suiteName: suite)!.set(cloud.path, forKey: "dataFolderPath")
        let model = try makeModel()
        model.start()
        wait("the synced to-do appears") { model.todos.map(\.title) == ["synced"] }
    }

    func testUnsavedNoteIsNotDroppedWhenSavingFails() throws {
        let model = try makeModel()
        model.newNote()
        model.editNote("important")
        let notes = model.folder.notes.url
        try FileManager.default.removeItem(at: notes)
        try Data().write(to: notes)
        model.newNote()
        XCTAssertFalse(model.useFolder(support.appendingPathComponent("other"), merging: false))
        XCTAssertEqual(model.editor?.text, "important")
        XCTAssertNotNil(model.errorMessage)
    }

    // MARK: Keyboard

    private func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    func testEscapeCancelsAnEditBeforeClosing() {
        let panel = DrawerPanel()
        var closed = 0, cancelled = 0
        panel.onEscape = { closed += 1 }
        let id = UUID()
        InlineEditing.begin(id) { cancelled += 1 }
        InlineEditing.end(UUID())
        panel.sendEvent(key("\u{1b}", code: 53, in: panel))
        XCTAssertEqual([cancelled, closed], [1, 0])
        panel.sendEvent(key("\u{1b}", code: 53, in: panel))
        XCTAssertEqual([cancelled, closed], [1, 1])
    }

    /// With the canvas or the settings in front, the drawer opens over a window of the same app.
    func testTheDrawerClosesOverTheCanvas() throws {
        let model = try makeModel(), captures = CaptureController(model: model), controller = DrawerController(model: model)
        captures.start()
        captures.openCanvas()
        defer { controller.close(); captures.closeBoard() }
        let canvas = try XCTUnwrap(NSApp.windows.first { $0 is BoardWindow && $0.isVisible }), screen = try XCTUnwrap(NSScreen.main)
        func press(_ type: NSEvent.EventType, in window: NSWindow) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: 300, y: 100), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        controller.open(on: screen)
        XCTAssertFalse(controller.takes(press(.leftMouseDown, in: controller.panel)))
        XCTAssertFalse(controller.takes(key("a", code: 0, in: canvas)))
        XCTAssertTrue(controller.state.isOpen)
        XCTAssertTrue(controller.takes(key("\u{1b}", code: 53, in: canvas)))
        XCTAssertFalse(controller.state.isOpen)
        XCTAssertFalse(controller.takes(key("\u{1b}", code: 53, in: canvas)), "Escape belongs to the canvas again")
        controller.open(on: screen)
        XCTAssertTrue(controller.takes(press(.leftMouseDown, in: canvas)))
        XCTAssertFalse(controller.state.isOpen)
        controller.open(on: screen)
        controller.panel.sendEvent(key("\u{1b}", code: 53, in: controller.panel))
        XCTAssertFalse(controller.state.isOpen)
        XCTAssertTrue(canvas.isVisible)
        XCTAssertNotNil(captures.openedBoard)
        if NSApp.isActive { XCTAssertTrue(canvas.isKeyWindow, "it goes on where it was") }
    }

    func testEscapeOnlyEndsTypingInItsOwnWindow() {
        let id = UUID()
        var cancelled = 0
        InlineEditing.begin(id) { cancelled += 1 }
        XCTAssertFalse(InlineEditing.cancel(onCanvas: true))
        XCTAssertEqual(cancelled, 0)
        XCTAssertTrue(InlineEditing.cancel())
        XCTAssertEqual(cancelled, 1)
    }

    func testASwipeUpClosesOnlyWhenItGoesFarEnough() {
        var swipe = UpwardSwipe()
        XCTAssertFalse(swipe.take(up: 25, sideways: 2, began: true, isWheel: false))
        XCTAssertTrue(swipe.take(up: 25, sideways: 2, began: false, isWheel: false))
        XCTAssertFalse(swipe.take(up: 25, sideways: 0, began: true, isWheel: false))
        XCTAssertFalse(swipe.take(up: 25, sideways: 0, began: true, isWheel: false), "a new one starts from nothing")
        XCTAssertFalse(swipe.take(up: -5, sideways: 0, began: false, isWheel: false))
        XCTAssertFalse(swipe.take(up: 25, sideways: 0, began: false, isWheel: false), "it had turned back")
        XCTAssertFalse(swipe.take(up: 50, sideways: 80, began: true, isWheel: false), "turns the page")
        XCTAssertTrue(swipe.take(up: 1, sideways: 0, began: false, isWheel: true))
        XCTAssertFalse(swipe.take(up: -1, sideways: 0, began: false, isWheel: true))
    }

    private func textView(in view: NSView) -> NSTextView? {
        (view as? NSTextView) ?? view.subviews.lazy.compactMap { self.textView(in: $0) }.first
    }

    func testUndoInANoteSurvivesAChangeFromAnotherMac() throws {
        let model = try makeModel()
        let controller = DrawerController(model: model)
        controller.open(on: try XCTUnwrap(NSScreen.main))
        defer { controller.close() }
        model.newNote()
        let content = try XCTUnwrap(controller.panel.contentView)
        wait("the editor has the keyboard") {
            self.textView(in: content).map { controller.panel.firstResponder === $0 } == true
        }
        let view = try XCTUnwrap(textView(in: content))
        let undo = key("z", code: 6, .command, in: controller.panel)

        view.insertText("typed", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(model.editor?.text, "typed")
        view.breakUndoCoalescing()
        XCTAssertTrue(controller.panel.performKeyEquivalent(with: undo))
        XCTAssertEqual(view.string, "")

        view.insertText("a long line", replacementRange: NSRange(location: NSNotFound, length: 0))
        model.saveNote()
        let file = model.folder.notes.url.appendingPathComponent(try XCTUnwrap(model.editor).filename)
        try Data("x".utf8).write(to: file)
        model.reload()
        wait("the other version shows") { view.string == "x" }
        _ = controller.panel.performKeyEquivalent(with: undo)
        XCTAssertEqual(view.string, "x")
    }
}
