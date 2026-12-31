import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

@MainActor
final class NoteEditingTests: XCTestCase {
    private var support: URL!
    private var suite: String!
    private var model: AppModel!
    private var panel: DrawerPanel!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        suite = "clipdrawer.tests.\(UUID().uuidString)"
        pasteboard = NSPasteboard(name: .init(suite))
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        model = try AppModel(settings: settings, supportDirectory: support, pasteboard: pasteboard)
        panel = DrawerPanel()
        panel.setContentSize(NSSize(width: 1200, height: 400))
        panel.contentView = NSHostingView(rootView: RootView(model: model, settings: settings, drawer: DrawerState(open: true)))
        panel.makeKeyAndOrderFront(nil)
    }

    override func tearDown() async throws {
        panel.orderOut(nil)
        panel.contentView = nil
        model = nil
        pasteboard.releaseGlobally()
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: support)
    }

    private func editor() throws -> FocusingTextView {
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        return try XCTUnwrap(panel.firstResponder as? FocusingTextView)
    }

    private func file() throws -> String {
        try String(contentsOf: model.folder.notes.url.appendingPathComponent(XCTUnwrap(model.notes.first).filename), encoding: .utf8)
    }

    private func press(_ key: String, _ code: UInt16) {
        _ = panel.performKeyEquivalent(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!)
    }

    func testFormatIsKeptBesideThePlainText() throws {
        let command = "run.sh --refresh \"a\" 中文"
        model.newNote()
        var view = try editor()
        view.insertText(command, replacementRange: NSRange(location: NSNotFound, length: 0))
        view.setSelectedRange((command as NSString).range(of: "--refresh"))
        press("b", 11)
        view.setSelectedRange((command as NSString).range(of: "中文"))
        press("b", 11)
        press("u", 32)
        model.closeNote()
        XCTAssertEqual(try file(), command)

        // As after a restart.
        let note = try XCTUnwrap(model.folder.notes.loadAll().first)
        XCTAssertEqual(note.format.runs.map(\.style.marks), [.bold, [.bold, .underline]])
        model.open(note)
        view = try editor()
        XCTAssertEqual(view.string, command)
        let storage = try XCTUnwrap(view.textStorage)
        XCTAssertTrue(RichText.has(.boldFontMask, storage.attributes(at: 8, effectiveRange: nil)))
        XCTAssertFalse(RichText.has(.boldFontMask, storage.attributes(at: 0, effectiveRange: nil)))
        XCTAssertEqual(NoteText.read(storage).stored().format, note.format)
    }

    func testUndoTakesFormatBack() throws {
        model.newNote()
        let view = try editor()
        view.insertText("word", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.breakUndoCoalescing()
        // AppKit groups everything done in one event into one undo step.
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        view.setSelectedRange(NSRange(location: 0, length: 4))
        press("b", 11)
        XCTAssertEqual(model.editor?.format.isEmpty, false)
        press("z", 6)
        XCTAssertEqual(model.editor?.text, "word")
        XCTAssertEqual(model.editor?.format, NoteFormat())
    }

    func testCommandZBelongsToTheTextWhileThereIsTypingToTakeBack() throws {
        var others = 0
        panel.onUndo = { others += 1; return true }
        model.newNote()
        let view = try editor()
        view.insertText("word", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.breakUndoCoalescing()
        press("z", 6)
        XCTAssertEqual(view.string, "")
        XCTAssertEqual(others, 0)
        press("z", 6)
        XCTAssertEqual(others, 1)
    }

    func testAQuoteAndCodeDoNotTouch() throws {
        model.newNote()
        let view = try editor()
        func grounds() throws -> [CGRect] {
            let manager = try XCTUnwrap(view.textLayoutManager)
            manager.ensureLayout(for: manager.documentRange)
            var found: [CGRect] = []
            manager.enumerateTextLayoutFragments(from: nil, options: [.ensuresLayout]) { fragment in
                if let block = fragment as? NoteBlockFragment { found.append(block.ground.offsetBy(dx: 0, dy: block.layoutFragmentFrame.minY)) }
                return true
            }
            return found
        }
        let (text, format) = Markdown.parse("> quote\n```\ncode\nmore\n```\n> quote")
        XCTAssertEqual(text, "quote\ncode\nmore\nquote")
        view.textStorage?.setAttributedString(NoteText.attributed(text, format))
        var areas = try grounds()
        XCTAssertEqual(areas.count, 4)
        XCTAssertEqual(areas[1].minY - areas[0].maxY, NoteText.betweenBlocks, accuracy: 1)
        XCTAssertEqual(areas[2].minY, areas[1].maxY, accuracy: 0.5, "code is one block")
        XCTAssertEqual(areas[3].minY - areas[2].maxY, NoteText.betweenBlocks, accuracy: 1)
        XCTAssertEqual(NoteText.read(try XCTUnwrap(view.textStorage)).stored().format, format, "the space is not saved")

        // A line added to the code does not get the space again.
        view.setSelectedRange(NSRange(location: 10, length: 0))
        view.insertNewline(nil)
        areas = try grounds()
        XCTAssertEqual(areas.count, 5)
        XCTAssertEqual(areas[1].minY - areas[0].maxY, NoteText.betweenBlocks, accuracy: 1)
        XCTAssertEqual(areas[2].height, areas[3].height, accuracy: 0.5)
        XCTAssertEqual(areas[2].minY, areas[1].maxY, accuracy: 0.5)
    }

    func testListsAreReadableInTheFile() throws {
        let text = "a\n• b\n    ◦ c\nend"
        let format = NoteFormat(items: [.init(start: 2, levels: ["{disc}"]), .init(start: 6, levels: ["{disc}", "{circle}"])])
        let shown = NoteText.attributed(text, format)
        XCTAssertEqual(shown.string, "a\n\t•\tb\n\t◦\tc\nend")
        let stored = NoteText.read(NSTextStorage(attributedString: shown)).stored()
        XCTAssertEqual(stored.text, text)
        XCTAssertEqual(stored.format, format)
    }

    func testPastingKeepsFormatOnlyForExactlyTheSameText() throws {
        model.newNote()
        let view = try editor()
        func paste(_ text: String, html: String) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            pasteboard.setData(Data(html.utf8), forType: .html)
            view.selectAll(nil)
            XCTAssertTrue(view.readSelection(from: pasteboard, type: .html))
        }
        paste("bold text", html: "<p style=\"color:#000;font:30px Times\"><b>bold</b> text</p>")
        XCTAssertEqual(model.editor?.text, "bold text")
        XCTAssertEqual(model.editor?.format.runs, [.init(start: 0, length: 4, style: .init(marks: .bold))])

        paste("run  --refresh", html: "<b>run &mdash;refresh</b>")
        XCTAssertEqual(model.editor?.text, "run  --refresh")
    }

    /// AppKit groups everything done in one event into one undo step.
    private func nextEvent() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }

    func testChecklist() throws {
        model.newNote()
        let view = try editor()
        func type(_ text: String) { view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        let session = RichTextSession(paragraph: NoteText.paragraph, hasChecklists: true)
        XCTAssertFalse(session.isChecklist)

        type("milk")
        XCTAssertTrue(view.hasChecklists)
        view.textStorage?.setAttributedString(NoteText.attributed("☐ milk", NoteFormat(items: [.init(start: 0, levels: ["☐"])])))
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.insertNewline(nil)
        type("eggs")
        XCTAssertEqual(model.editor?.text, "☐ milk\n☐ eggs")
        nextEvent()

        view.toggleCheck(at: 0)
        XCTAssertEqual(model.editor?.text, "☑ milk\n☐ eggs")
        XCTAssertEqual(model.editor?.format.runs, [.init(start: 2, length: 4, style: .init(marks: .strikethrough))])
        XCTAssertEqual(model.editor?.format.items.map(\.levels), [["☑"], ["☐"]])
        nextEvent()
        press("z", 6)
        XCTAssertEqual(model.editor?.text, "☐ milk\n☐ eggs")
        XCTAssertEqual(model.editor?.format.runs, [])
        nextEvent()

        // Return after something done starts something open, that is not struck through.
        view.toggleCheck(at: 0)
        view.setSelectedRange(NSRange(location: ("\t☑\tmilk" as NSString).length, length: 0))
        view.insertNewline(nil)
        type("tea")
        XCTAssertEqual(model.editor?.text, "☑ milk\n☐ tea\n☐ eggs")
        XCTAssertEqual(model.editor?.format.runs.count, 1)
        let tea = (view.string as NSString).range(of: "tea").location
        XCTAssertEqual(RichText.font(in: view.textStorage!.attributes(at: tea, effectiveRange: nil)), RichText.bodyFont)

        // Return on an empty line ends the list, and Backspace after a box makes an ordinary line.
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.insertNewline(nil)
        view.insertNewline(nil)
        type("end")
        XCTAssertEqual(model.editor?.text, "☑ milk\n☐ tea\n☐ eggs\nend")
        view.setSelectedRange(NSRange(location: tea, length: 0))
        view.deleteBackward(nil)
        XCTAssertEqual(model.editor?.text, "☑ milk\ntea\n☐ eggs\nend")

        // As after a restart.
        model.closeNote()
        let note = try XCTUnwrap(model.folder.notes.loadAll().first)
        let shown = NoteText.attributed(note.text, note.format)
        XCTAssertEqual(Checklist.line(at: 0, in: shown)?.isDone, true)
        XCTAssertNil(Checklist.line(at: (shown.string as NSString).range(of: "tea").location, in: shown))
        XCTAssertEqual(NoteText.read(shown).stored().format, note.format)
    }

    func testTheChecklistButton() throws {
        let session = RichTextSession(paragraph: NoteText.paragraph, hasChecklists: true)
        session.view.defaultParagraphStyle = NoteText.paragraph
        session.show(NoteText.attributed("a\nb", NoteFormat()))
        var stored: String { NoteText.read(session.view.textStorage!).stored().text }
        session.view.setSelectedRange(NSRange(location: 0, length: 3))
        session.toggleList(boxes: true)
        XCTAssertEqual(stored, "☐ a\n☐ b")
        XCTAssertTrue(session.isChecklist)
        XCTAssertFalse(session.isList)
        session.view.toggleCheck(at: 0)
        session.view.setSelectedRange(NSRange(location: 0, length: session.view.string.utf16.count))
        session.toggleList()
        XCTAssertEqual(stored, "• a\n• b")
        XCTAssertTrue(NoteText.read(session.view.textStorage!).stored().format.runs.isEmpty, "a bullet is not done")
        session.toggleList(boxes: true)
        session.toggleList(boxes: true)
        XCTAssertEqual(stored, "a\nb")
    }

    func testTheBoxIsFoundUnderThePointer() throws {
        let text = "title\n☐ milk"
        _ = try model.folder.notes.save("n.txt", text: text, format: NoteFormat(items: [.init(start: 6, levels: ["☐"])]), base: "")
        model.open(try XCTUnwrap(model.folder.notes.loadAll().first))
        let view = try editor()
        XCTAssertEqual(view.string, "title\n\t☐\tmilk")
        func middle(_ range: NSRange) throws -> NSPoint {
            let frame = try XCTUnwrap(view.frame(of: range), "\(range)")
            XCTAssertTrue((1...30).contains(frame.width), "\(range) \(frame)")
            return NSPoint(x: frame.midX, y: frame.midY)
        }
        XCTAssertEqual(view.box(at: try middle(NSRange(location: 7, length: 1))), 6)
        XCTAssertNil(view.box(at: try middle(NSRange(location: 11, length: 1))), "the text")
        XCTAssertNil(view.box(at: try middle(NSRange(location: 0, length: 1))), "another line")
    }

    func testTheTextOfAListIsShown() throws {
        let text = "title\n• milk\n☑ eggs\nend"
        let format = NoteFormat(items: [.init(start: 6, levels: ["{disc}"]), .init(start: 13, levels: ["☑"])])
        _ = try model.folder.notes.save("n.txt", text: text, format: format, base: "")
        model.open(try XCTUnwrap(model.folder.notes.loadAll().first))
        let view = try editor()
        XCTAssertEqual(view.string, "title\n\t•\tmilk\n\t☑\teggs\nend")
        let manager = try XCTUnwrap(view.textLayoutManager)
        var shown = ""
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: .ensuresLayout) { fragment in
            for line in fragment.textLineFragments {
                shown += (line.attributedString.string as NSString).substring(with: line.characterRange)
            }
            return true
        }
        XCTAssertEqual(shown, view.string)
    }

    func testPinningANote() throws {
        for text in ["old", "new"] {
            model.newNote()
            model.editNote(text)
            model.closeNote()
        }
        let old = try XCTUnwrap(model.notes.first { $0.text == "old" })
        model.togglePin(old.filename)
        XCTAssertEqual(model.notes.map(\.text), ["old", "new"])
        XCTAssertEqual(model.folder.notes.loadAll().map(\.text), ["old", "new"])

        // Unsaved typing goes along, and editing keeps the pin.
        model.open(model.notes[1])
        model.editNote("newer")
        model.togglePin(try XCTUnwrap(model.editor).filename)
        model.closeNote()
        XCTAssertEqual(model.folder.notes.loadAll().map(\.isPinned), [true, true])
        XCTAssertEqual(model.notes[0].text, "newer")

        model.delete(model.notes[0])
        XCTAssertEqual(model.folder.notes.loadAll().map(\.isPinned), [true])
        model.undo()
        XCTAssertEqual(model.folder.notes.loadAll().map(\.isPinned), [true, true])
        model.togglePin(old.filename)
        XCTAssertEqual(model.notes.map(\.isPinned), [true, false])
    }

    func testDeletingANoteCanBeUndoneWithItsFormat() throws {
        model.newNote()
        let format = NoteFormat(runs: [.init(start: 0, length: 2, style: .init(color: .blue))])
        model.editNote("blue", format: format)
        model.closeNote()
        model.delete(try XCTUnwrap(model.notes.first))
        XCTAssertTrue(model.folder.notes.loadAll().isEmpty)
        model.undo()
        XCTAssertEqual(model.folder.notes.loadAll().map(\.format), [format])
    }

    private let document = """
    # 标题
    正文有 **重点** 和 `run --refresh`。

    1. one
    2. two
       - [ ] open
    3. three

    > quote

    ```
    a  --b
    \tc
    ```

    | A | 数量 |
    |---|---|
    | 1 | **2** |
    """

    func testMarkdownIsPastedAsItIsMeantAndStaysSo() throws {
        model.newNote()
        var view = try editor()
        func paste(_ text: String) {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        }
        paste(document)
        let expected = Markdown.parse(document)
        XCTAssertEqual(model.editor?.text, expected.text)
        XCTAssertEqual(model.editor?.format, expected.format)
        XCTAssertEqual(try XCTUnwrap(view.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont).pointSize, 22)
        nextEvent()
        press("z", 6)
        XCTAssertEqual(model.editor?.text, "")
        paste(document)

        // As after a restart.
        model.closeNote()
        XCTAssertEqual(try file(), expected.text)
        let note = try XCTUnwrap(model.folder.notes.loadAll().first)
        XCTAssertEqual(note.format, expected.format)
        model.open(note)
        view = try editor()
        XCTAssertEqual(NoteText.read(try XCTUnwrap(view.textStorage)).stored().format, expected.format)

        // Copied within ClipDrawer, everything goes along. The plain text has no signs.
        view.selectAll(nil)
        pasteboard.clearContents()
        XCTAssertTrue(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
        XCTAssertEqual(pasteboard.string(forType: .string), expected.text)
        view.insertText("", replacementRange: NSRange(location: 0, length: view.string.utf16.count))
        XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        XCTAssertEqual(model.editor?.format, expected.format)

        // Markdown that was still written out in another note, over a note that is all code.
        view.textStorage?.setAttributedString(NoteText.attributed("code", NoteFormat(runs: [.init(start: 0, length: 4, style: .init(block: .code))])))
        view.selectAll(nil)
        pasteboard.clearContents()
        pasteboard.setString(document, forType: .string)
        pasteboard.setData(try JSONEncoder().encode(NoteText.Copied(text: document, format: NoteFormat())), forType: NoteText.Copied.type)
        XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        XCTAssertEqual(model.editor?.format, expected.format)

        // Commands and passwords are no Markdown.
        for text in ["pw: a*b*c**d**", "# install\nsudo apt update --yes"] {
            view.selectAll(nil)
            view.typingAttributes = [.font: RichText.bodyFont, .paragraphStyle: NoteText.paragraph]
            view.insertText("", replacementRange: NSRange(location: 0, length: view.string.utf16.count))
            view.typingAttributes = [.font: RichText.bodyFont, .paragraphStyle: NoteText.paragraph]
            paste(text)
            XCTAssertEqual(model.editor?.text, text)
            XCTAssertEqual(model.editor?.format, NoteFormat())
        }
    }

    func testAPastedListStartsOnItsOwnLine() throws {
        model.newNote()
        let view = try editor()
        view.insertText("beforeafter", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.setSelectedRange(NSRange(location: 6, length: 0))
        pasteboard.clearContents()
        pasteboard.setString("- [ ] a\n- [ ] b", forType: .string)
        XCTAssertTrue(view.readSelection(from: pasteboard, type: .string))
        XCTAssertEqual(model.editor?.text, "before\n☐ a\n☐ b\nafter")
        XCTAssertEqual(model.editor?.format.items.count, 2)
    }

    func testReturnLeavesHeadingsAndCode() throws {
        model.newNote()
        let view = try editor()
        func type(_ text: String) { view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        func show(_ source: String) {
            let (text, format) = Markdown.parse(source)
            view.textStorage?.setAttributedString(NoteText.attributed(text, format))
            view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        }
        show("## head")
        view.insertNewline(nil)
        type("text")
        XCTAssertEqual(model.editor?.text, "head\ntext")
        XCTAssertEqual(model.editor?.format.runs.map(\.end), [5])

        show("```\ncode\n```")
        view.insertNewline(nil)
        type("more")
        view.insertNewline(nil)
        view.insertNewline(nil)
        type("text")
        XCTAssertEqual(model.editor?.text, "code\nmore\ntext")
        XCTAssertEqual(model.editor?.format.runs, [.init(start: 0, length: 10, style: .init(block: .code))])

        show("1. a\n2. b")
        view.insertNewline(nil)
        type("c")
        view.insertNewline(nil)
        type("d")
        // AppKit ends the last item of a list with a line break of its own.
        XCTAssertEqual(model.editor?.text.trimmingCharacters(in: .newlines), "1. a\n2. b\n3. c\n4. d")
        XCTAssertLessThanOrEqual(view.string.components(separatedBy: "\n").count, 5, "and only one")
    }

    func testTheMarkdownButtonKeepsWhatHasAFormat() throws {
        let session = RichTextSession(paragraph: NoteText.paragraph, hasChecklists: true)
        let source = "# a\nblue *x*\n- b"
        session.show(NoteText.attributed(source, NoteFormat(runs: [.init(start: 4, length: 4, style: .init(color: .blue))])))
        session.view.setSelectedRange(NSRange(location: 0, length: 0))
        session.formatMarkdown()
        let stored = NoteText.read(try XCTUnwrap(session.view.textStorage)).stored()
        XCTAssertEqual(stored.text, "a\nblue *x*\n• b")
        XCTAssertEqual(stored.format.runs.map(\.style), [.init(block: .heading1), .init(color: .blue)])
        XCTAssertEqual(stored.format.items.count, 1)
    }

    func testANoteTheTrashRefusesCanBeDeletedAndComesBack() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        let other = support.appendingPathComponent("other")
        let model = try AppModel(settings: settings, supportDirectory: other, pasteboard: pasteboard,
                                 trash: Trash(spare: other.appendingPathComponent("Deleted")) { _ in throw CocoaError(.fileWriteNoPermission) })
        let source = support.appendingPathComponent("Unclutter")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let original = source.appendingPathComponent("Unclutter Note 2025-04-01 20.11.06.txt")
        try Data("Medium\npw:".utf8).write(to: original)
        XCTAssertEqual(model.importNotes(from: source)?.count, 1)
        let limit = Date().addingTimeInterval(5)
        while model.notes.isEmpty, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let note = try XCTUnwrap(model.notes.first)
        model.delete(note)
        XCTAssertNil(model.errorMessage)
        XCTAssertTrue(model.folder.notes.loadAll().isEmpty)
        model.undo()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.folder.notes.loadAll().map(\.text), ["Medium\npw:"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
    }
}
