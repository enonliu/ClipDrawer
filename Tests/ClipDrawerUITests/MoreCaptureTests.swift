import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import CoreImage
import Vision
import XCTest
@testable import ClipDrawerUI

/// Spotlight, magnifier, reading text, pinned pictures and the marks that can be changed again.
@MainActor
final class MoreCaptureTests: XCTestCase {
    /// White with a black square from (100, 100) to (140, 140).
    private func image(_ width: Int = 400, _ height: Int = 300) throws -> CGImage {
        let context = try XCTUnwrap(Images.context(width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 100, y: height - 140, width: 40, height: 40))
        return try XCTUnwrap(context.makeImage())
    }

    private func session() throws -> CaptureSession {
        let image = try image()
        return CaptureSession(image: image, picture: try XCTUnwrap(ScreenPicture(image)), bounds: CGSize(width: 400, height: 300))
    }

    private func draw(_ session: CaptureSession, _ tool: Mark.Tool, _ area: CGRect) {
        session.choose(tool)
        session.annotation.press(at: area.origin, scale: 1)
        session.annotation.drag(to: CGPoint(x: area.maxX, y: area.maxY))
        session.annotation.release(scale: 1)
    }

    private func gray(_ payload: ClipPayload?, _ x: Int, _ y: Int) throws -> Int {
        let rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(payload?.png)))
        var value = [0, 0, 0, 0]
        rep.getPixel(&value, atX: x, y: y)
        return value[0]
    }

    func testSpotlightsDimTheRestOnce() throws {
        let session = try session(), all = CGRect(x: 0, y: 0, width: 400, height: 300)
        draw(session, .spotlight, CGRect(x: 20, y: 20, width: 60, height: 60))
        draw(session, .spotlight, CGRect(x: 200, y: 200, width: 80, height: 60))
        let payload = session.annotation.export(crop: all)
        XCTAssertGreaterThan(try gray(payload, 50, 50), 250)
        XCTAssertGreaterThan(try gray(payload, 240, 230), 250)
        for (x, y) in [(350, 50), (50, 230), (300, 290), (5, 5)] { XCTAssertEqual(try gray(payload, x, y), 115, accuracy: 6, "\(x), \(y)") }
    }

    func testAMagnifierShowsItsPartLarger() throws {
        let session = try session()
        session.annotation.widthIndex = 1
        draw(session, .magnifier, CGRect(x: 90, y: 90, width: 60, height: 60))
        let mark = try XCTUnwrap(session.annotation.marks.last)
        XCTAssertEqual(mark.source, CGRect(x: 90, y: 90, width: 60, height: 60))
        XCTAssertEqual(mark.rect, CGRect(x: 60, y: 60, width: 120, height: 120))
        let payload = session.annotation.export(crop: CGRect(x: 0, y: 0, width: 400, height: 300))
        XCTAssertLessThan(try gray(payload, 85, 85), 10, "white before, now the enlarged corner")
        XCTAssertGreaterThan(try gray(payload, 72, 72), 250)
        XCTAssertLessThan(try gray(payload, 155, 155), 10)
        XCTAssertGreaterThan(try gray(payload, 170, 170), 250)
        draw(session, .magnifier, CGRect(x: 300, y: 200, width: 3, height: 3))
        XCTAssertEqual(session.annotation.marks.count, 1, "a click is no magnifier")
    }

    func testAMagnifierDoesNotShowWhatIsHidden() throws {
        let session = try session()
        draw(session, .mosaic, CGRect(x: 80, y: 80, width: 80, height: 80))
        session.annotation.widthIndex = 1
        draw(session, .magnifier, CGRect(x: 100, y: 100, width: 38, height: 38))
        let hidden = session.annotation.export(crop: CGRect(x: 0, y: 0, width: 400, height: 300))
        // Below the lens and in it, the square's sharp black corner is gone.
        XCTAssertGreaterThan(try gray(hidden, 84, 84), 20)
    }

    func testMarksGoAlongToTheCanvas() throws {
        let board = Board(), png = try XCTUnwrap(Images.payload(from: try image(), dpi: 144)?.png)
        let mark = Mark(tool: .rect, start: CGPoint(x: 10, y: 20), end: CGPoint(x: 110, y: 70), color: .red, size: 4)
        XCTAssertTrue(board.add(png, scale: 2, marks: [mark]))
        let frame = board.pieces[0].frame, factor = frame.width / 400, rect = try XCTUnwrap(board.annotation.marks.first?.rect)
        XCTAssertEqual(rect.minX, frame.minX + 10 * factor, accuracy: 0.01)
        XCTAssertEqual(rect.width, 100 * factor, accuracy: 0.01)
        board.undo()
        XCTAssertTrue(board.annotation.marks.isEmpty)
        XCTAssertTrue(board.pieces.isEmpty, "one step for both")
    }

    func testPinnedPicturesGrowAroundThePointer() {
        let panel = PinPanel(contentRect: NSRect(x: 100, y: 100, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        XCTAssertEqual(panel.original, CGSize(width: 200, height: 100))
        panel.zoom(by: 2, around: NSPoint(x: 150, y: 150))
        XCTAssertEqual(panel.frame, NSRect(x: 50, y: 50, width: 400, height: 200))
        panel.zoom(by: 0.5, around: NSPoint(x: 150, y: 150))
        XCTAssertEqual(panel.frame, NSRect(x: 100, y: 100, width: 200, height: 100))
        panel.zoom(by: 1000, around: NSPoint(x: 150, y: 150))
        XCTAssertEqual(panel.frame.width, 1000)
        panel.zoom(by: 0.0001, around: NSPoint(x: 150, y: 150))
        XCTAssertEqual(panel.frame.height, 40, "still large enough for its buttons")
    }

    func testKeysBeforeAndAfterSelecting() throws {
        let session = try session()
        var actions: [CaptureSession.Action] = []
        session.perform = { actions.append($0) }
        XCTAssertFalse(session.handle(key: kVK_ANSI_T, flags: []), "nothing to read yet")
        XCTAssertFalse(session.handle(key: kVK_ANSI_E, flags: []), "nothing to open again")
        session.canReopen = true
        XCTAssertTrue(session.handle(key: kVK_ANSI_E, flags: []))
        XCTAssertTrue(session.handle(key: kVK_ANSI_3, flags: []))
        session.select(CGRect(x: 10, y: 10, width: 100, height: 100))
        XCTAssertFalse(session.handle(key: kVK_ANSI_3, flags: []))
        XCTAssertTrue(session.handle(key: kVK_ANSI_T, flags: []))
        XCTAssertTrue(session.handle(key: kVK_ANSI_G, flags: []))
        XCTAssertEqual(actions, [.reopen, .later, .read, .combine])
    }

    func testHintsFollowWhatIsBeingDone() throws {
        let session = try session()
        func keys() -> [String] { session.hints.compactMap(\.key) }
        session.select(CGRect(x: 10, y: 10, width: 300, height: 200))
        XCTAssertEqual(keys(), ["↑↓←→", "⌘ ↑↓←→", "A", "T", "G", "↩", "Esc"])
        session.choose(.rect)
        XCTAssertEqual(keys(), ["V", "↩"])
        draw(session, .oval, CGRect(x: 50, y: 50, width: 60, height: 60))
        XCTAssertEqual(keys(), ["⌘Z", "V", "↩"])
        session.choose(.ruler)
        XCTAssertEqual(keys(), ["←→", "↑↓", "C", "V"])
        session.putAwayTool()
        session.annotation.select(0)
        XCTAssertEqual(keys(), ["↑↓←→", "Delete", "⌘Z", "↩"])
        session.annotation.select(nil)
        XCTAssertFalse(keys().contains("A"), "marks first")
        session.startReading()
        XCTAssertEqual(keys(), ["Esc"])
        XCTAssertTrue(session.saysInSelection)
        session.endReading("")
        session.select(CGRect(x: 10, y: 10, width: 60, height: 20))
        XCTAssertFalse(session.saysInSelection, "too small for a sentence")
    }

    func testPicturesOfTheHistoryGoOnTheCanvas() throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: support) }
        let suite = "clipdrawer.tests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = try AppModel(settings: AppSettings(defaults: defaults), supportDirectory: support, pasteboard: NSPasteboard(name: .init(suite)))
        let controller = CaptureController(model: model)
        controller.start()
        model.addScreenshot(try XCTUnwrap(Images.payload(from: try image(), dpi: 144)))
        model.addText("a")
        XCTAssertEqual(model.recentPictures.map(\.kind), [.image])
        controller.openCanvas()
        XCTAssertEqual(controller.openedBoard?.pieces.count, 0)
        XCTAssertEqual(NSApp.activationPolicy(), .regular, "in the Dock, so that it can be found again")
        XCTAssertTrue(controller.keepsCanvas(), "nothing on it yet")
        XCTAssertTrue(model.canvases.canvases.isEmpty)
        var closed = 0
        model.closeDrawer = { closed += 1 }
        model.combine(model.recentPictures[0])
        model.combine(model.recentPictures[0])
        XCTAssertEqual(controller.openedBoard?.pieces.count, 2)
        XCTAssertEqual(closed, 2)
        model.combine(model.history[0])
        XCTAssertNotNil(model.errorMessage, "text is no picture")
        XCTAssertEqual(closed, 2)
        XCTAssertTrue(controller.keepsCanvas())
        controller.closeBoard()
        // It is gone from the controller a moment later.
        let isClosed = expectation(description: "closed")
        DispatchQueue.main.async { DispatchQueue.main.async { isClosed.fulfill() } }
        wait(for: [isClosed], timeout: 5)
        XCTAssertNil(controller.openedBoard)
        controller.openCanvas()
        XCTAssertEqual(controller.openedBoard?.pieces.count, 2, "as it was left")
        model.combine(model.recentPictures[0])
        XCTAssertEqual(controller.openedBoard?.pieces.count, 3)
        controller.closeBoard()
    }

    func testCanvasesComeBackAsTheyWere() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = try XCTUnwrap(Images.payload(from: try image(), dpi: 144)?.png)
        var text = Mark(tool: .text, start: CGPoint(x: 30, y: 40), end: CGPoint(x: 90, y: 60), color: .red, size: 18)
        (text.text, text.fill) = ("你好 hi", .yellow)
        var pen = Mark(tool: .pen, start: CGPoint(x: 5, y: 5), end: CGPoint(x: 50, y: 60), color: .blue, size: 4)
        pen.path = [CGPoint(x: 5, y: 5), CGPoint(x: 20, y: 30), CGPoint(x: 50, y: 60)]
        let board = Board(), store = CanvasStore(directory: folder)
        XCTAssertTrue(board.store(in: store))
        XCTAssertTrue(store.canvases.isEmpty, "nothing on it")
        XCTAssertTrue(board.add(png, scale: 2, marks: [text, pen]))
        XCTAssertTrue(board.add(png, scale: 1))
        board.isWhite = false
        XCTAssertTrue(board.store(in: store))

        // As after a restart.
        let later = CanvasStore(directory: folder), copy = Board()
        let saved = try XCTUnwrap(later.unfinished)
        XCTAssertNotNil(NSImage(contentsOf: later.preview(saved)))
        XCTAssertTrue(copy.open(saved, from: later))
        XCTAssertEqual(copy.pieces.map(\.frame), board.pieces.map(\.frame))
        XCTAssertEqual(copy.pieces.map(\.source.scale), [2, 1])
        XCTAssertFalse(copy.isWhite)
        XCTAssertFalse(copy.hasChanges)
        XCTAssertEqual(copy.annotation.marks.map(\.text), board.annotation.marks.map(\.text))
        XCTAssertEqual(copy.annotation.marks.map(\.path), board.annotation.marks.map(\.path))
        XCTAssertNotNil(copy.annotation.marks.first?.fill)
        XCTAssertEqual(copy.export()?.png, board.export()?.png, "the same picture")

        // Changed and closed again it takes the place of what was there.
        XCTAssertTrue(copy.add(png, scale: 2))
        XCTAssertTrue(copy.store(in: later))
        XCTAssertEqual(later.canvases.map(\.pieces.count), [3])
        copy.isKept()
        XCTAssertTrue(copy.store(in: later))
        XCTAssertNil(later.unfinished, "the next picture starts a new one")
        XCTAssertEqual(later.canvases.count, 1, "it can still be opened")
        XCTAssertNil(CanvasStore(directory: folder).unfinished, "after a restart too")
        XCTAssertTrue(copy.open(later.canvases[0], from: later))
        XCTAssertTrue(copy.store(in: later))
        XCTAssertNil(later.unfinished, "looking at it changes nothing")
        copy.isWhite.toggle()
        XCTAssertTrue(copy.store(in: later))
        XCTAssertNotNil(later.unfinished, "changed again")
    }

    func testDraftsStayUntilTheyAreDeleted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = try XCTUnwrap(Images.payload(from: try image(), dpi: 144)?.png), store = CanvasStore(directory: folder)
        func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }
        for _ in 0..<12 {
            let board = Board()
            board.add(png)
            XCTAssertTrue(board.store(in: store))
        }
        XCTAssertEqual(store.canvases.count, 12, "none makes room for another")
        XCTAssertGreaterThan(store.bytes, 12 * png.count)
        let board = Board(), oldest = try XCTUnwrap(store.canvases.last)
        XCTAssertTrue(board.open(oldest, from: store))
        XCTAssertTrue(board.store(in: store))
        XCTAssertEqual(store.canvases.last?.id, oldest.id, "it keeps its place")
        XCTAssertEqual(store.unfinished?.id, oldest.id, "closed last")

        // Deleted and brought back, it is where it was.
        let order = store.canvases.map(\.id), third = store.canvases[2]
        XCTAssertTrue(store.remove(third.id))
        XCTAssertEqual(store.canvases.count, 11)
        XCTAssertEqual(store.restore()?.id, third.id)
        XCTAssertEqual(store.canvases.map(\.id), order)
        XCTAssertTrue(Board().open(third, from: store))
        XCTAssertNil(store.restore(), "only once")
        XCTAssertTrue(store.remove(third.id))
        store.forget()
        XCTAssertNil(store.restore())
        XCTAssertEqual(try names().count, 11, "nothing of it stays")
        // Each of several can be brought back.
        XCTAssertTrue(store.remove(order[4]))
        XCTAssertTrue(store.remove(order[5]))
        XCTAssertEqual(store.restore(order[4])?.id, order[4])
        XCTAssertEqual(store.restore()?.id, order[5])
        XCTAssertTrue(store.removed.isEmpty)
        // The app ended before it was forgotten.
        XCTAssertTrue(store.remove(order[1]))
        XCTAssertEqual(store.neighbor(of: order[0])?.id, order[3])
        XCTAssertEqual(store.neighbor(of: order[11])?.id, order[10], "the last one has none below")
        let later = CanvasStore(directory: folder)
        later.read()
        XCTAssertEqual(later.canvases.count, 10)
        XCTAssertEqual(try names().count, 10)
        XCTAssertNotNil(later.unfinished)
        later.setAside()
        XCTAssertNil(later.unfinished, "an empty one was closed after it")
        XCTAssertNil(CanvasStore(directory: folder).unfinished)
        XCTAssertEqual(later.canvases.count, 10)

        // A file where the folder should be, as when nothing can be written.
        let blocked = CanvasStore(directory: folder.appendingPathComponent(oldest.id.uuidString).appendingPathComponent("canvas.json"))
        board.isWhite.toggle()
        XCTAssertFalse(board.store(in: blocked))
    }

    func testTheCanvasOnScreenCanBeDeletedAndBroughtBack() throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: support) }
        let suite = "clipdrawer.tests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = try AppModel(settings: AppSettings(defaults: defaults), supportDirectory: support, pasteboard: NSPasteboard(name: .init(suite)))
        let png = try XCTUnwrap(Images.payload(from: try image(), dpi: 144)?.png)
        model.settings.language = .chinese
        let window = BoardWindow(model: model, capture: {}, save: { _ in true }, closed: {}), board = window.board
        defer { window.close() }
        board.add(png)
        board.add(png)
        let first = board.id
        window.delete(first)
        XCTAssertTrue(board.pieces.isEmpty)
        XCTAssertNotEqual(board.id, first)
        XCTAssertTrue(model.canvases.canvases.isEmpty)
        window.restore()
        XCTAssertEqual(board.id, first)
        XCTAssertEqual(board.pieces.count, 2)
        // Something else is on screen by then: it stays, and the other goes to the drafts.
        window.delete(first)
        board.add(png)
        let second = board.id
        window.restore()
        XCTAssertEqual(board.id, second)
        XCTAssertEqual(model.canvases.canvases.map(\.id), [first])
        window.open(nil)
        XCTAssertEqual(model.canvases.canvases.map(\.id), [second, first])
        XCTAssertEqual(model.canvases.unfinished?.id, second)
        // The one next to a deleted one takes its place, and gives it back.
        window.open(model.canvases.canvases[0])
        XCTAssertEqual(board.id, second)
        window.delete(second)
        XCTAssertEqual(board.id, first)
        XCTAssertEqual(board.pieces.count, 2)
        window.restore()
        XCTAssertEqual(board.id, second)
        // Also with ⌘Z.
        window.delete(second)
        let undo = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                                  context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
        XCTAssertTrue(window.performKeyEquivalent(with: undo))
        XCTAssertEqual(board.id, second)
        // One that is not on screen goes without changing what is.
        window.delete(first)
        XCTAssertEqual(board.id, second)
        window.restore()
        XCTAssertEqual(board.id, second)
        XCTAssertEqual(model.canvases.canvases.map(\.id), [second, first], "the order never changes")
        let words = BoardWindow.whatGoes(model.canvases.canvases[1], isOnScreen: true, hasOthers: true)
        XCTAssertTrue(words.contains("2 张图片"), words)
        window.open(nil)
        XCTAssertTrue(window.keep())
        XCTAssertNil(model.canvases.unfinished, "closed empty, opened empty")
        XCTAssertEqual(model.canvases.canvases.count, 2)
    }

    func testLargePicturesStandNextToThePointer() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        for small in [CGRect(x: 60, y: 700, width: 104, height: 64), CGRect(x: 700, y: 990, width: 240, height: 180), CGRect(x: 1780, y: 20, width: 104, height: 64)] {
            let room = PicturePeek.room(small: small, screen: screen)
            for pixels in [CGSize(width: 2560, height: 1440), CGSize(width: 40, height: 30), CGSize(width: 900, height: 12000), CGSize(width: 9000, height: 300)] {
                let size = PicturePeek.fit(pixels, in: room.size).size
                for pointer in [CGPoint(x: small.minX, y: small.minY), CGPoint(x: small.midX, y: small.midY), CGPoint(x: small.maxX, y: small.minY + 60)] {
                    let frame = PicturePeek.frame(size, in: room, pointer: pointer)
                    if small.minX < 1000 { XCTAssertEqual(frame.minX, pointer.x + 20, accuracy: 0.5) } else { XCTAssertEqual(frame.maxX, pointer.x - 20, accuracy: 1) }
                    XCTAssertTrue(screen.contains(frame), "\(pixels) at \(pointer)")
                }
            }
        }
        let room = CGSize(width: 1400, height: 1000)
        XCTAssertEqual(PicturePeek.fit(CGSize(width: 40, height: 30), in: room).zoom, 4)
        XCTAssertEqual(PicturePeek.fit(CGSize(width: 2560, height: 1440), in: room).size.width, 308, accuracy: 0.5)
        let long = PicturePeek.fit(CGSize(width: 900, height: 12000), in: room)
        XCTAssertTrue(long.isPart)
        XCTAssertEqual(long.size.width, 308, accuracy: 0.5)
    }

    func testALongPictureShowsItsBeginning() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let context = try XCTUnwrap(Images.context(width: 400, height: 6000))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 6000))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 5900, width: 400, height: 100))
        try XCTUnwrap(Images.payload(from: XCTUnwrap(context.makeImage()), dpi: 72)?.png).write(to: url)
        let shown = try XCTUnwrap(Images.large(url, in: CGSize(width: 1000, height: 800), density: 1))
        XCTAssertTrue(shown.isPart)
        XCTAssertEqual(CGFloat(shown.image.width) / CGFloat(shown.image.height), shown.size.width / shown.size.height, accuracy: 0.02)
        let payload = Images.payload(from: shown.image, dpi: 72)
        XCTAssertLessThan(try gray(payload, 100, 20), 10, "the top")
        XCTAssertGreaterThan(try gray(payload, 100, shown.image.height - 20), 250)
    }

    func testReadsTextAndCodes() async throws {
        let context = try XCTUnwrap(Images.context(width: 900, height: 500))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 900, height: 500))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        ("Hello ClipDrawer" as NSString).draw(at: NSPoint(x: 40, y: 400), withAttributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black])
        ("你好，截图" as NSString).draw(at: NSPoint(x: 40, y: 300), withAttributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        let filter = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("https://example.com/a".utf8)]))
        let code = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let picture = try XCTUnwrap(CIContext().createCGImage(code, from: code.extent))
        context.draw(picture, in: CGRect(x: 600, y: 40, width: code.extent.width, height: code.extent.height))
        let png = try XCTUnwrap(Images.payload(from: try XCTUnwrap(context.makeImage()), dpi: 144)?.png)
        let found = await TextReader.read(png, helper: nil)
        // GitHub's virtual machines have nothing that Vision can recognize text with ("unknownError"). Then nothing may be made up.
        let plain = VNRecognizeTextRequest()
        do { try VNImageRequestHandler(data: png).perform([plain]) } catch {
            print("Vision cannot recognize text on this Mac: \(error)")
            XCTAssertEqual(found?.lines ?? [], [])
            return
        }
        let text = try XCTUnwrap(found?.text)
        XCTAssertTrue(text.contains("Hello ClipDrawer"), text)
        XCTAssertTrue(text.contains("截图"), text)
        XCTAssertTrue(text.hasSuffix("https://example.com/a"), text)
        let failed = await TextReader.read(png, helper: URL(fileURLWithPath: "/usr/bin/false"))
        XCTAssertNil(failed)
    }
}
