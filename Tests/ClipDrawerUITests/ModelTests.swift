import AppKit
import ClipDrawerCore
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
