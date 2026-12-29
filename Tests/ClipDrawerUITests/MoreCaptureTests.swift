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
        XCTAssertTrue(controller.mayLoseCanvas(), "nothing on it yet")
        var closed = 0
        model.closeDrawer = { closed += 1 }
        model.combine(model.recentPictures[0])
        model.combine(model.recentPictures[0])
        XCTAssertEqual(controller.openedBoard?.pieces.count, 2)
        XCTAssertEqual(closed, 2)
        model.combine(model.history[0])
        XCTAssertNotNil(model.errorMessage, "text is no picture")
        XCTAssertEqual(closed, 2)
        controller.closeBoard()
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
