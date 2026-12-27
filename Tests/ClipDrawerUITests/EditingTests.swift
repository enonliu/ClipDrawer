import AppKit
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class EditingTests: XCTestCase {
    private var support: URL!
    private var pasteboard: NSPasteboard!
    private var suite: String!
    private var model: AppModel!

    override func setUp() async throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        pasteboard = NSPasteboard(name: .init("clipdrawer.tests.\(UUID().uuidString)"))
        suite = "clipdrawer.tests.\(UUID().uuidString)"
        model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!),
                             supportDirectory: support, pasteboard: pasteboard)
    }

    override func tearDown() async throws {
        model = nil
        pasteboard.releaseGlobally()
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: support)
    }

    // MARK: Text

    private func startEditing(_ payload: ClipPayload) throws -> TextEditSession {
        model.record(payload)
        model.edit(model.history[0])
        let session = try XCTUnwrap(model.textEdit)
        // The view's delegate does this in the app.
        NotificationCenter.default.addObserver(forName: NSText.didChangeNotification, object: session.view, queue: nil) { _ in
            MainActor.assumeIsolated { session.isDirty = true }
        }
        return session
    }

    private func saved() throws -> NSAttributedString {
        try XCTUnwrap(NSAttributedString(rtf: XCTUnwrap(pasteboard.data(forType: .rtf)), documentAttributes: nil))
    }

    func testFormattingIsSavedAndCopied() throws {
        let session = try startEditing(ClipPayload(text: "one two 三"))
        session.view.setSelectedRange(NSRange(location: 0, length: 3))
        session.toggle(.boldFontMask)
        session.toggle(.underlineStyle)
        XCTAssertTrue(session.isOn(.boldFontMask))
        session.view.setSelectedRange(NSRange(location: 4, length: 3))
        session.toggle(.italicFontMask)
        session.setColor(.red)
        session.setLink(TextEditSession.url(from: "example.com"))
        model.finishTextEditAndCopy()

        XCTAssertNil(model.textEdit)
        XCTAssertEqual(pasteboard.string(forType: .string), "one two 三")
        let html = String(decoding: try XCTUnwrap(pasteboard.data(forType: .html)), as: UTF8.self)
        XCTAssertTrue(html.contains("https://example.com"), html)
        let rich = try saved()
        let manager = NSFontManager.shared
        let one = rich.attributes(at: 0, effectiveRange: nil), two = rich.attributes(at: 4, effectiveRange: nil)
        XCTAssertTrue(manager.traits(of: one[.font] as! NSFont).contains(.boldFontMask))
        XCTAssertEqual(one[.underlineStyle] as? Int, 1)
        XCTAssertTrue(manager.traits(of: two[.font] as! NSFont).contains(.italicFontMask))
        XCTAssertNotNil(two[.foregroundColor])
        XCTAssertNil(rich.attributes(at: 8, effectiveRange: nil)[.underlineStyle])
    }

    func testChineseCanBeBold() throws {
        let session = try startEditing(ClipPayload(text: "报价单"))
        session.view.setSelectedRange(NSRange(location: 0, length: 3))
        session.toggle(.boldFontMask)
        XCTAssertTrue(session.isOn(.boldFontMask))
        model.finishTextEditAndCopy()
        let font = try saved().attributes(at: 0, effectiveRange: nil)[.font] as! NSFont
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.boldFontMask), font.fontName)
    }

    func testListTogglesAndReadsWellAsPlainText() throws {
        let session = try startEditing(ClipPayload(text: "a\nb\nc"))
        session.view.setSelectedRange(NSRange(location: 0, length: 3))
        session.toggleList()
        XCTAssertTrue(session.isList)
        XCTAssertEqual(session.content.text, "• a\n• b\nc")
        session.toggleList()
        XCTAssertEqual(session.view.string, "a\nb\nc")
        session.toggleList()
        model.finishTextEditAndCopy()
        XCTAssertEqual(pasteboard.string(forType: .string), "• a\n• b\nc")
        let html = String(decoding: try XCTUnwrap(pasteboard.data(forType: .html)), as: UTF8.self)
        XCTAssertTrue(html.contains("<ul"), html)
        // Opening it again must still find the list.
        model.edit(model.history[0])
        let again = try XCTUnwrap(model.textEdit)
        again.view.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertTrue(again.isList)
    }

    func testTheEditorShowsTheSystemFontAndSavesTheOriginal() throws {
        let times = NSFont(name: "Times New Roman", size: 12)!
        let rich = NSMutableAttributedString(string: "one 二 three", attributes: [.font: times])
        rich.addAttribute(.font, value: NSFont(name: "Times New Roman Bold", size: 24)!, range: NSRange(location: 6, length: 5))
        let session = try startEditing(ClipPayload(text: "one 二 three", rtf: rich.rtf(from: NSRange(location: 0, length: 11))))
        let storage = session.view.textStorage!
        XCTAssertEqual(storage.attributes(at: 0, effectiveRange: nil)[.font] as? NSFont, RichText.bodyFont)
        let heading = storage.attributes(at: 6, effectiveRange: nil)
        XCTAssertEqual(RichText.font(in: heading).pointSize, 24)
        XCTAssertTrue(RichText.has(.boldFontMask, heading))

        session.view.setSelectedRange(NSRange(location: 0, length: 3))
        session.toggle(.boldFontMask)
        model.finishTextEditAndCopy()
        let saved = try saved()
        let first = saved.attributes(at: 0, effectiveRange: nil)[.font] as! NSFont
        XCTAssertEqual(first.familyName, "Times New Roman")
        XCTAssertEqual(first.pointSize, 12)
        XCTAssertTrue(NSFontManager.shared.traits(of: first).contains(.boldFontMask))
        XCTAssertEqual((saved.attributes(at: 6, effectiveRange: nil)[.font] as! NSFont).pointSize, 24)
    }

    func testClearFormattingKeepsText() throws {
        let rich = NSAttributedString(string: "x y", attributes: [.font: NSFont.boldSystemFont(ofSize: 30), .foregroundColor: NSColor.red])
        let session = try startEditing(ClipPayload(text: "x y", rtf: rich.rtf(from: NSRange(location: 0, length: 3))))
        session.view.setSelectedRange(NSRange(location: 0, length: 0))
        session.clearFormatting()
        let attributes = session.view.textStorage!.attributes(at: 0, effectiveRange: nil)
        XCTAssertEqual(attributes[.font] as? NSFont, RichText.bodyFont)
        XCTAssertNil(attributes[.foregroundColor])
        XCTAssertEqual(session.content.text, "x y")
    }

    func testOriginalComesBackAndCanBeUndone() throws {
        let session = try startEditing(ClipPayload(text: "copied"))
        session.view.insertText("!", replacementRange: NSRange(location: 6, length: 0))
        model.drawerWillClose()
        XCTAssertEqual(model.history[0].text, "copied!")
        model.edit(model.history[0])
        XCTAssertEqual(model.textEdit?.hasOriginal, true)
        model.restoreOriginalText()
        XCTAssertEqual(model.history[0].text, "copied")
        XCTAssertEqual(model.textEdit?.view.string, "copied")
        model.undo()
        XCTAssertEqual(model.history[0].text, "copied!")
        XCTAssertEqual(model.textEdit?.view.string, "copied!")
    }

    func testLookingWithoutChangingLeavesTheEntryAlone() throws {
        let rtf = Data("{\\rtf1 hi}".utf8)
        _ = try startEditing(ClipPayload(text: "hi", rtf: rtf))
        model.finishTextEditAndCopy()
        XCTAssertNil(model.history[0].originalText)
        XCTAssertEqual(pasteboard.data(forType: .rtf), rtf)
    }

    func testHTMLKeepsFormatButLoadsNothing() {
        let html = """
        <style>@import url(http://x.test/a.css)</style><img src="http://x.test/t.png"><p style="background:url('http://x.test/b')">\
        <b>bold</b> plain</p><script src=http://x.test/s.js></script><link rel=stylesheet href="http://x.test/c.css">
        """
        XCTAssertFalse(RichText.withoutExternalContent(html).contains("x.test"))
        let rich = RichText.load(text: "bold plain", rtf: nil, html: Data(html.utf8))
        XCTAssertEqual(rich.string.trimmingCharacters(in: .whitespacesAndNewlines), "bold plain")
        let start = (rich.string as NSString).range(of: "bold").location
        let font = rich.attributes(at: start, effectiveRange: nil)[.font] as! NSFont
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
    }

    func testLinkAddresses() {
        XCTAssertEqual(TextEditSession.url(from: " example.com/a ")?.absoluteString, "https://example.com/a")
        XCTAssertEqual(TextEditSession.url(from: "me@example.com")?.absoluteString, "mailto:me@example.com")
        XCTAssertNil(TextEditSession.url(from: "not a link"))
        XCTAssertNil(TextEditSession.url(from: "javascript:alert(1)"))
    }

    // MARK: Images

    /// 320 × 200: black and white stripes one pixel wide, with a blue top row to show which way is up.
    private func stripes() -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 200, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<200 {
            for x in 0..<320 {
                var pixel = y < 20 ? [0, 0, 255, 255] : (x % 2 == 0 ? [0, 0, 0, 255] : [255, 255, 255, 255])
                rep.setPixel(&pixel, atX: x, y: y)
            }
        }
        return rep.representation(using: .png, properties: [:])!
    }

    private func pixel(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
        var value = [0, 0, 0, 0]
        rep.getPixel(&value, atX: x, y: y)
        return value
    }

    private func drag(_ session: AnnotationSession, _ tool: Mark.Tool, _ from: CGPoint, _ to: CGPoint) {
        session.tool = tool
        session.press(at: from, scale: 1)
        session.drag(to: to)
        session.release(scale: 1)
    }

    func testAnnotatingAddsANewEntryAndKeepsTheOriginal() throws {
        let original = stripes()
        model.record(ClipPayload(png: original, width: 320, height: 200))
        model.annotate(model.history[0])
        let session = try XCTUnwrap(model.annotation)
        drag(session, .mosaic, CGPoint(x: 40, y: 100), CGPoint(x: 120, y: 150))
        drag(session, .rect, CGPoint(x: 200, y: 60), CGPoint(x: 280, y: 120))
        session.tool = .text
        session.press(at: CGPoint(x: 200, y: 140), scale: 1)
        session.typed = "字"
        model.finishAnnotation()

        XCTAssertNil(model.annotation)
        XCTAssertEqual(model.history.count, 2)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(model.imageURL(model.history[1]))), original)
        let result = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(pasteboard.data(forType: .png))))
        XCTAssertEqual([result.pixelsWide, result.pixelsHigh], [320, 200])
        XCTAssertGreaterThan(pixel(result, 5, 5)[2], 200, "the top stays on top")
        XCTAssertLessThan(pixel(result, 5, 5)[0], 80)
        // Every pixel of the chosen area is flat now: neighbors no longer alternate.
        for y in stride(from: 100, to: 150, by: 7) {
            for x in 40..<119 where x % 16 != 15 {
                XCTAssertEqual(pixel(result, x, y), pixel(result, x + 1, y), "\(x),\(y)")
            }
        }
        XCTAssertNotEqual(pixel(result, 150, 125), pixel(result, 151, 125), "outside is untouched")
        let line = pixel(result, 240, 60)
        XCTAssertTrue(line[0] > 180 && line[1] < 120, "red line, got \(line)")
        let hasText = (200..<225).contains { x in (140..<170).contains { y in
            let p = pixel(result, x, y)
            return p[0] > 180 && p[1] < 120
        } }
        XCTAssertTrue(hasText, "text typed but not yet confirmed is kept")
        model.undo()
        XCTAssertEqual(model.history.count, 1)
        XCTAssertNotNil(model.annotation)
    }

    /// Large letters can be read through many small cells, so a large area gets few, large blocks.
    func testMosaicBlocksGrowWithTheArea() throws {
        model.record(ClipPayload(png: stripes(), width: 320, height: 200))
        model.annotate(model.history[0])
        let session = try XCTUnwrap(model.annotation)
        drag(session, .mosaic, CGPoint(x: 16, y: 32), CGPoint(x: 304, y: 192))
        model.finishAnnotation()
        let result = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(pasteboard.data(forType: .png))))
        for y in [33, 110, 190] {
            let changes = (16..<303).filter { pixel(result, $0, y) != pixel(result, $0 + 1, y) }
            XCTAssertLessThanOrEqual(changes.count, 5, "row \(y) changes at \(changes)")
        }
        for x in [17, 160, 302] {
            let changes = (32..<191).filter { pixel(result, x, $0) != pixel(result, x, $0 + 1) }
            XCTAssertLessThan(changes.count, Mosaic.blocksAcross, "column \(x) changes at \(changes)")
        }
        XCTAssertNotEqual(pixel(result, 310, 110), pixel(result, 311, 110), "outside is untouched")
    }

    func testMosaicAtTheEdgesAndOutOfBounds() throws {
        model.record(ClipPayload(png: stripes(), width: 320, height: 200))
        model.annotate(model.history[0])
        let session = try XCTUnwrap(model.annotation)
        drag(session, .mosaic, CGPoint(x: 300, y: 180), CGPoint(x: 900, y: 900))
        drag(session, .mosaic, CGPoint(x: 319, y: 199), CGPoint(x: 0, y: 0))
        XCTAssertNotNil(session.export())
    }

    func testClicksLeaveNoMarksAndUndoStepsBack() throws {
        model.record(ClipPayload(png: stripes(), width: 320, height: 200))
        model.annotate(model.history[0])
        let session = try XCTUnwrap(model.annotation)
        drag(session, .arrow, CGPoint(x: 10, y: 10), CGPoint(x: 11, y: 11))
        XCTAssertTrue(session.marks.isEmpty)
        drag(session, .arrow, CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 100))
        drag(session, .oval, CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 100))
        session.undo()
        XCTAssertEqual(session.marks.map(\.tool), [.arrow])
        model.cancelAnnotation()
        XCTAssertNil(model.annotation)
        model.undo()
        XCTAssertEqual(model.annotation?.marks.count, 1)
    }

    func testMissingFileIsReported() {
        model.record(ClipPayload(paths: ["/tmp/\(UUID().uuidString).txt"]))
        model.copy(model.history[0])
        XCTAssertNotNil(model.errorMessage)
    }
}
