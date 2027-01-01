import AppKit
import ClipDrawerCore
import UniformTypeIdentifiers
import XCTest
@testable import ClipDrawerUI

@MainActor
final class ModelTests: XCTestCase {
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

    private func png() -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }

    private func wait(_ what: String, until done: () -> Bool) {
        let limit = Date().addingTimeInterval(5)
        while !done(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(done(), what)
    }

    func testCopiesAreRecordedInOrderAndOwnCopiesAreNot() throws {
        var seen: [ClipPayload] = []
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { seen.append($0) }
        pasteboard.clearContents()
        let tiff = NSBitmapImageRep(data: png())!.tiffRepresentation!
        pasteboard.setData(tiff, forType: .tiff)
        monitor.check()
        pasteboard.clearContents()
        pasteboard.setString("hello", forType: .string)
        monitor.check()
        monitor.check()
        PasteboardWriter.write(text: "ours", rtf: nil, html: nil, to: pasteboard)
        monitor.check()
        wait("both copies arrive") { seen.count == 2 }
        XCTAssertEqual(seen.map(\.kind), [.image, .text])
        XCTAssertEqual(seen[0].width, 4)
        XCTAssertEqual(seen[1].text, "hello")
    }

    func testAnotherProcessReadsPictures() throws {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let app = products.appendingPathComponent("ClipDrawer")
        guard FileManager.default.isExecutableFile(atPath: app.path) else { throw XCTSkip("the app is not built") }
        PictureReader.helper = app
        defer { PictureReader.helper = nil }
        pasteboard.clearContents()
        pasteboard.setData(NSBitmapImageRep(data: png())!.tiffRepresentation!, forType: .tiff)
        let raw = try XCTUnwrap(RawClip.read(pasteboard, change: pasteboard.changeCount))
        guard case .elsewhere = raw else { return XCTFail("read in this process") }
        let payload = try XCTUnwrap(raw.payload())
        XCTAssertEqual([payload.width, payload.height], [4, 2])
        XCTAssertNotNil(NSBitmapImageRep(data: try XCTUnwrap(payload.png)))

        // Something else was copied in the meantime.
        let late = try XCTUnwrap(RawClip.read(pasteboard, change: pasteboard.changeCount - 1))
        guard case .nothing = late.outcome() else { return XCTFail("read the wrong copy") }
    }

    func testAPictureIsKeptWhenTheOtherProcessFails() throws {
        PictureReader.helper = URL(fileURLWithPath: "/usr/bin/false")
        defer { PictureReader.helper = nil }
        var seen: [ClipPayload] = []
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { seen.append($0) }
        pasteboard.clearContents()
        pasteboard.setData(png(), forType: .png)
        monitor.check()
        wait("the picture arrives") { seen.count == 1 }
        XCTAssertEqual(seen.map(\.width), [4])
    }

    func testAHangingProcessIsGivenUp() throws {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let script = support.appendingPathComponent("hang")
        try Data("#!/bin/sh\nexec sleep 60\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        PictureReader.helper = script
        defer { PictureReader.helper = nil }
        let reader = try XCTUnwrap(PictureReader(pasteboard, change: 0, limit: 0.3))
        let start = Date()
        guard case .failed = reader.outcome() else { return XCTFail("not given up") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testFilesWinOverTheirNames() throws {
        let file = URL(fileURLWithPath: "/tmp/a.txt")
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])
        let payload = try XCTUnwrap(RawClip.read(pasteboard)?.payload())
        XCTAssertEqual(payload.kind, .files)
        XCTAssertEqual(payload.paths, ["/tmp/a.txt"])
    }

    private var hidden: String { NSHomeDirectory() + "/Library/Containers/com.example.chat/Data/Documents/picture.png" }

    private func copyHidden(_ others: [NSPasteboard.PasteboardType: Data]) {
        let item = NSPasteboardItem()
        item.setString(URL(fileURLWithPath: hidden, isDirectory: false).absoluteString, forType: .fileURL)
        for (type, data) in others { item.setData(data, forType: type) }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    func testAPictureInAnotherAppsFolderIsTakenFromTheClipboard() throws {
        copyHidden([.png: png()])
        XCTAssertEqual(RawClip.read(pasteboard)?.payload()?.kind, .image)
        // The Finder puts the icon of the file there.
        copyHidden([.tiff: png(), .init("com.apple.icns"): Data([1])])
        XCTAssertEqual(RawClip.read(pasteboard)?.payload()?.paths, [hidden])
        // A picture that cannot be read does not lose the file.
        copyHidden([:])
        var seen: [ClipPayload] = []
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { seen.append($0) }
        copyHidden([.png: Data([1, 2, 3])])
        monitor.check()
        wait("the file is kept") { !seen.isEmpty }
        XCTAssertEqual(seen.first?.paths, [hidden])
    }

    func testAFileInAnotherAppsFolderIsListedButNotRead() throws {
        let model = try makeModel()
        model.record(ClipPayload(paths: [hidden]))
        let item = model.history[0]
        XCTAssertNil(model.imageURL(item))
        XCTAssertFalse(model.canDrag(item))
        XCTAssertFalse(model.canFavorite(item))
        XCTAssertTrue(model.recentPictures.isEmpty)
        model.copy(item)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(RawClip.files(on: pasteboard), [hidden])
        XCTAssertNil(model.copiedPicture())
        model.record(ClipPayload(paths: ["/tmp/picture.png"]))
        XCTAssertNotNil(model.imageURL(model.history[0]))
    }

    func testClickingCopiesClosesAndMovesUp() throws {
        let model = try makeModel()
        var closed = 0
        model.closeDrawer = { closed += 1 }
        model.record(ClipPayload(text: "first", rtf: Data("{\\rtf1 first}".utf8)))
        model.record(ClipPayload(png: png(), width: 4, height: 2))
        model.copy(model.history[1])
        XCTAssertEqual(pasteboard.string(forType: .string), "first")
        XCTAssertNotNil(pasteboard.data(forType: .rtf))
        XCTAssertEqual(model.history[0].text, "first")
        model.copy(model.history[1])
        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertEqual(closed, 2)
    }

    func testCopyingAsPlainText() throws {
        let model = try makeModel()
        model.record(ClipPayload(text: "styled", rtf: Data("{\\rtf1\\b styled}".utf8), html: Data("<b>styled</b>".utf8)))
        model.toggleFavorite(model.history[0])
        for copy in [{ model.copy(model.history[0], plain: true) }, { model.copy(model.favorites[0], plain: true) }] {
            pasteboard.clearContents()
            copy()
            XCTAssertEqual(pasteboard.string(forType: .string), "styled")
            XCTAssertNil(pasteboard.data(forType: .rtf))
            XCTAssertNil(pasteboard.data(forType: .html))
        }
        model.copy(model.history[0])
        XCTAssertNotNil(pasteboard.data(forType: .rtf), "the entry itself keeps its format")
    }

    func testStarKeepsItsOwnCopyAndUndoes() throws {
        let model = try makeModel()
        model.record(ClipPayload(png: png(), width: 4, height: 2))
        let item = model.history[0]
        model.toggleFavorite(item)
        XCTAssertTrue(model.isFavorite(item))
        model.clearHistory()
        let favorite = try XCTUnwrap(model.favorites.first)
        XCTAssertNotNil(try? Data(contentsOf: model.imageURL(favorite)))
        model.delete(favorite)
        XCTAssertTrue(model.favorites.isEmpty)
        model.undo()
        XCTAssertEqual(model.favorites.map(\.id), [favorite.id])
        XCTAssertNotNil(try? Data(contentsOf: model.imageURL(favorite)))
    }

    func testFinishedRoundsAreKeptWithTheTodo() throws {
        let model = try makeModel()
        let todo = try XCTUnwrap(model.addTodo("a"))
        model.focus.roundFinished(todo.id)
        // Also when it was checked off before the round was over.
        model.setDone(todo, true)
        model.focus.roundFinished(todo.id)
        let stored = try XCTUnwrap(makeModel().todos.first)
        XCTAssertEqual(stored.rounds, 2)
        XCTAssertNil(stored.editedAt)
    }

    func testOnlyWhatCanBeDoneNowIsCounted() throws {
        let model = try makeModel()
        for group in TodoGroup.allCases { model.addTodo(group.rawValue, to: group) }
        XCTAssertEqual(model.openTodoCount, 2)
        model.setDone(model.todos(in: .today)[0], true)
        XCTAssertEqual(model.openTodoCount, 1)
    }

    func testTheDrawerIsNotEmptyWhenOnlyTodosWereShown() {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(["history", "favorites", "notes"], forKey: "hiddenColumns")
        XCTAssertEqual(AppSettings(defaults: defaults).visibleColumns, Column.allCases)
    }

    func testTodoUndo() throws {
        let model = try makeModel()
        let todo = try XCTUnwrap(model.addTodo("a"))
        model.setDone(todo, true)
        XCTAssertEqual(model.doneTodos.count, 1)
        model.undo()
        XCTAssertEqual(model.todos(in: .inbox).count, 1)
        model.delete(todo)
        model.undo()
        XCTAssertEqual(try makeModel().todos.map(\.title), ["a"])
    }

    func testNoteIsSavedOnCloseAndEmptyNoteDisappears() throws {
        let model = try makeModel()
        model.newNote()
        model.editNote("text -- \"quoted\"")
        model.closeNote()
        model.newNote()
        model.closeNote()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try makeModel().notes.map(\.text), ["text -- \"quoted\""])
    }

    func testMovingToAnotherFolderBringsDataAlong() throws {
        let model = try makeModel()
        model.addTodo("a")
        let target = support.appendingPathComponent("cloud")
        XCTAssertTrue(model.useFolder(target, merging: true))
        XCTAssertEqual(try DataFolder(root: target).todos.loadAll().map(\.title), ["a"])
        XCTAssertEqual(try makeModel().folder.root.path, target.path)
    }

    func testChangesFromAnotherMacAppear() throws {
        let model = try makeModel()
        model.start()
        try model.folder.todos.write(Todo(title: "remote", order: 5))
        wait("the change is noticed") { model.todos.map(\.title) == ["remote"] }
    }

    func testScrollDirectionAndTopEdge() {
        XCTAssertTrue(ScrollTrigger.scrollsDown(deltaY: 3, inverted: true))
        XCTAssertTrue(ScrollTrigger.scrollsDown(deltaY: -3, inverted: false))
        XCTAssertFalse(ScrollTrigger.scrollsDown(deltaY: -3, inverted: true))
        let frame = NSRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertTrue(ScrollTrigger.isAtTop(NSPoint(x: 700, y: 981.5), of: frame))
        XCTAssertFalse(ScrollTrigger.isAtTop(NSPoint(x: 700, y: 970), of: frame))
        XCTAssertFalse(ScrollTrigger.isAtTop(NSPoint(x: 1600, y: 981.5), of: frame))
    }

    func testTheCameraHousingLiesBetweenTheFreeAreas() {
        // A 14-inch MacBook Pro with a notch, and one with a Dynamic Island as reported by its owner.
        XCTAssertEqual(NotchTrigger.housing(top: 32, frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                            left: NSRect(x: 0, y: 950, width: 663, height: 32), right: NSRect(x: 848, y: 950, width: 664, height: 32)),
                       NSRect(x: 663, y: 950, width: 185, height: 32))
        XCTAssertEqual(NotchTrigger.housing(top: 47.5, frame: NSRect(x: 0, y: 0, width: 2064, height: 1347),
                                            left: NSRect(x: 0, y: 1299.5, width: 997, height: 47.5), right: NSRect(x: 1067, y: 1299.5, width: 997, height: 47.5)),
                       NSRect(x: 997, y: 1299.5, width: 70, height: 47.5))
        XCTAssertNil(NotchTrigger.housing(top: 0, frame: NSRect(x: 0, y: 0, width: 2240, height: 1260), left: nil, right: nil))
    }

    func testRestingOnTheHousingOpensOnceUntilThePointerLeaves() throws {
        let screen = try XCTUnwrap(NSScreen.main), rect = NSRect(x: 100, y: 100, width: 100, height: 30)
        var point = NSPoint(x: 150, y: 130), opened = 0
        let trigger = NotchTrigger(areas: { [.init(rect: rect, screen: screen)] }, pointer: { point }) { _ in opened += 1 }
        func rest(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func move(_ x: CGFloat, clicked: Bool = false) {
            point.x = x
            trigger.pointerChanged(clicked: clicked)
        }
        // Passing over it.
        move(110); rest(0.1); move(300); rest(0.6)
        XCTAssertEqual(opened, 0)
        // A click is meant for the island.
        move(110); move(110, clicked: true); rest(0.6)
        XCTAssertEqual(opened, 0)
        move(300); move(110); rest(0.6); move(120); rest(0.6)
        XCTAssertEqual(opened, 1)
        move(300); move(110); rest(0.6)
        XCTAssertEqual(opened, 2)
    }

    func testTheScreensAreOnlyAskedForWhenTheyChange() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        var asked = 0, rect = NSRect(x: 100, y: 100, width: 100, height: 30), opened = 0
        let trigger = NotchTrigger(areas: { asked += 1; return [.init(rect: rect, screen: screen)] }, pointer: { NSPoint(x: 350, y: 110) }) { _ in opened += 1 }
        trigger.start()
        for _ in 0..<50 { trigger.pointerChanged() }
        XCTAssertEqual(asked, 1)
        rect.origin.x = 300
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        trigger.pointerChanged()
        XCTAssertEqual(asked, 2)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertEqual(opened, 1, "in its new place")
        trigger.isEnabled = false
    }

    func testTheClipboardIsLeftAloneWhileTheScreensAreOff() {
        var copied: [String?] = []
        let monitor = PasteboardMonitor(pasteboard: pasteboard) { copied.append($0.text) }
        monitor.start()
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        XCTAssertNil(monitor.timer)
        pasteboard.clearContents()
        pasteboard.setString("from another device", forType: .string)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        XCTAssertEqual(copied, [])
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        wait("it is recorded once they are on") { copied == ["from another device"] }
    }

    func testADamagedHistoryIsRepairedAndSaysSo() throws {
        var model = try makeModel()
        for text in ["a", "b"] { model.record(ClipPayload(text: text)) }
        let index = support.appendingPathComponent("History/index.json")
        try Data("{".utf8).write(to: index)
        model = try makeModel()
        XCTAssertEqual(model.history.map(\.text), ["a"])
        XCTAssertNotNil(model.errorMessage)
        XCTAssertNil(try makeModel().errorMessage, "only once")
    }

    func testCommandZTakesBackWhatTheDrawerOffers() throws {
        let model = try makeModel(), controller = DrawerController(model: model), panel = controller.panel
        defer { withExtendedLifetime(controller) {} }
        func press() -> Bool {
            panel.performKeyEquivalent(with: NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
        }
        let todo = try XCTUnwrap(model.addTodo("a"))
        model.delete(todo)
        XCTAssertTrue(model.todos.isEmpty)
        XCTAssertTrue(press())
        XCTAssertEqual(model.todos.map(\.title), ["a"])
        XCTAssertNil(model.undoable)
        _ = press()
        XCTAssertEqual(model.todos.count, 1)
    }

    private func load(_ provider: NSItemProvider, _ type: UTType) -> Data? {
        var data: Data?, done = false
        _ = provider.loadDataRepresentation(for: type) { loaded, _ in
            DispatchQueue.main.async { data = loaded; done = true }
        }
        wait("\(type) is loaded") { done }
        return data
    }

    func testPicturesAreDraggedAsFilesAndPictures() throws {
        let model = try makeModel()
        model.record(ClipPayload(png: png(), width: 4, height: 2))
        model.toggleFavorite(model.history[0])
        model.rename(model.favorites[0], to: "报价/截图")
        var began = 0
        model.dragBegan = { began += 1 }
        for provider in [model.drag(model.favorites[0]), model.drag(model.history[0])] {
            XCTAssertEqual(provider.registeredTypeIdentifiers.first, UTType.fileURL.identifier)
            XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), "\(provider.registeredTypeIdentifiers)")
            XCTAssertFalse(provider.registeredTypeIdentifiers.contains(UTType.url.identifier))
            XCTAssertEqual(load(provider, .png), png())
            let url = try XCTUnwrap(load(provider, .fileURL).flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
            XCTAssertEqual(try Data(contentsOf: url), png())
            // Whatever an app does with it, the original stays.
            try FileManager.default.removeItem(at: url)
        }
        XCTAssertEqual(began, 2)
        XCTAssertEqual(model.dragged, model.history[0].id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: model.imageURL(model.favorites[0]).path))
        XCTAssertEqual(DraggedFiles.copy(model.imageURL(model.favorites[0]), name: "报价/截图")?.lastPathComponent, "报价-截图.png")
    }

    func testSeveralEntriesAreDraggedTogether() throws {
        let model = try makeModel()
        model.record(ClipPayload(text: "one"))
        model.record(ClipPayload(png: png(), width: 4, height: 2))
        model.record(ClipPayload(text: "two"))
        let other = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 6, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
        model.record(ClipPayload(png: other, width: 6, height: 2))
        let second = model.history[0], two = model.history[1], first = model.history[2], one = model.history[3]
        let board = NSPasteboard(name: .init("clipdrawer.tests.drag.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        func put(_ entries: [ClipItem]) -> DragTogether {
            let drag = DragTogether(entries, model: model)
            board.clearContents()
            XCTAssertTrue(board.writeObjects(drag.items))
            return drag
        }
        let mixed = put([first, one, second, two])
        let urls = try XCTUnwrap(board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])
        XCTAssertEqual(urls.map(\.lastPathComponent), [L("图片", "Image") + " 1.png", L("图片", "Image") + " 2.png"], "in the order they were picked")
        XCTAssertEqual(try urls.map { try Data(contentsOf: $0) }, [png(), other])
        XCTAssertNil(board.string(forType: .string), "chat apps would lose it without a word")
        XCTAssertEqual(board.pasteboardItems?.compactMap { $0.data(forType: .png) }, [png(), other])
        XCTAssertEqual(mixed.textsToPaste.map(\.id), [one.id, two.id])
        var told = 0
        model.textsWaitToBePasted = { told += 1 }
        model.copyToPaste(mixed.textsToPaste)
        XCTAssertEqual(pasteboard.string(forType: .string), "one\ntwo")
        XCTAssertEqual(told, 1)
        let texts = put([two, one])
        XCTAssertEqual(board.string(forType: .string), "two\none")
        XCTAssertTrue(texts.textsToPaste.isEmpty)
        // An entry whose file is gone does not keep the others.
        try FileManager.default.removeItem(at: XCTUnwrap(model.imageURL(first)))
        XCTAssertEqual(put([first, second]).items.count, 1)
        XCTAssertTrue(DragTogether([first], model: model).items.isEmpty)
    }

    func testTextIsDraggedAsItself() throws {
        let model = try makeModel()
        model.record(ClipPayload(text: "run --refresh"))
        model.toggleFavorite(model.history[0])
        let todo = try XCTUnwrap(model.addTodo("买牛奶"))
        for (provider, text) in [(model.drag(model.favorites[0]), "run --refresh"), (model.drag(model.history[0]), "run --refresh"),
                                 (model.drag(todo), "买牛奶")] {
            XCTAssertEqual(load(provider, .utf8PlainText).map { String(decoding: $0, as: UTF8.self) }, text)
        }
    }

    func testTheDrawerGetsOutOfTheWayOfADrag() throws {
        let controller = DrawerController(model: try makeModel())
        controller.open(on: try XCTUnwrap(NSScreen.main))
        let frame = controller.panel.frame
        controller.dragMoved(to: NSPoint(x: frame.midX, y: frame.midY), isPressed: true)
        XCTAssertEqual(controller.panel.alphaValue, 1)
        controller.dragMoved(to: NSPoint(x: frame.midX, y: frame.minY - 20), isPressed: true)
        XCTAssertEqual(controller.panel.alphaValue, 0)
        XCTAssertTrue(controller.state.isOpen, "the window has to stay until the drop")
        controller.dragMoved(to: NSPoint(x: frame.midX, y: frame.minY - 20), isPressed: false)
        XCTAssertFalse(controller.state.isOpen)
        controller.state.picks.begin()
        controller.open(on: try XCTUnwrap(NSScreen.main))
        XCTAssertEqual(controller.panel.alphaValue, 1)
        XCTAssertTrue(controller.state.picks.isOn, "for another try, when no app took them")
        controller.panel.onEscape()
        XCTAssertFalse(controller.state.picks.isOn)
        XCTAssertTrue(controller.state.isOpen, "Escape first ends the selection")
        controller.state.picks.begin()
        controller.close()
        controller.open(on: try XCTUnwrap(NSScreen.main))
        XCTAssertFalse(controller.state.picks.isOn)
        controller.close()
    }

    func testDrawerFrameStaysUnderMenuBarAndOnScreen() {
        let screen = NSRect(x: 100, y: 50, width: 1512, height: 982)
        XCTAssertEqual(DrawerController.frame(screen: screen, menuBar: 32, height: 480),
                       NSRect(x: 100, y: 520, width: 1512, height: 480))
        XCTAssertEqual(DrawerController.frame(screen: screen, menuBar: 32, height: 5000).height, 910)
    }

    func testOpeningAndClosingTheDrawer() throws {
        let model = try makeModel()
        let controller = DrawerController(model: model)
        let screen = try XCTUnwrap(NSScreen.main)
        controller.open(on: screen)
        XCTAssertTrue(controller.panel.isVisible)
        controller.close()
        XCTAssertFalse(controller.panel.canBecomeKey)
        wait("the panel hides") { !controller.panel.isVisible }
        controller.open(on: screen)
        controller.close()
        controller.open(on: screen)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertTrue(controller.panel.isVisible, "reopening during the closing animation keeps it open")
        controller.close()
    }
}
