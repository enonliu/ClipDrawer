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
        var dump = "view \(view.frame) \(view.visibleRect)"
        if let manager = view.textLayoutManager, let content = manager.textContentManager {
            manager.enumerateTextLayoutFragments(from: content.documentRange.location, options: .ensuresLayout) { fragment in
                dump += "\n\(fragment.rangeInElement) \(fragment.layoutFragmentFrame) \(String(describing: fragment.textElement)) \(fragment.textLineFragments.map { "\($0.characterRange) \($0.typographicBounds) \($0.attributedString.string.debugDescription)" })"
                return true
            }
        }
        dump += "\nfirstRect " + [7, 11].map { "\(view.firstRect(forCharacterRange: NSRange(location: $0, length: 1), actualRange: nil))" }.joined(separator: " ")
        dump = dump.replacingOccurrences(of: "\n", with: " | ")
        func middle(_ range: NSRange) throws -> NSPoint {
            let frame = try XCTUnwrap(view.frame(of: range), dump)
            XCTAssertTrue((1...30).contains(frame.width), "\(range) \(frame) \(dump)")
            return NSPoint(x: frame.midX, y: frame.midY)
        }
        XCTAssertEqual(view.box(at: try middle(NSRange(location: 7, length: 1))), 6)
        XCTAssertNil(view.box(at: try middle(NSRange(location: 11, length: 1))), "the text")
        XCTAssertNil(view.box(at: try middle(NSRange(location: 0, length: 1))), "another line")
    }

    /// TEMPORARY: how TextKit 2 lays out lists with other markers.
    func testZZDiagnoseLists() throws {
        func text(_ marker: String, _ lines: [String], format: String? = nil, font: NSFont? = nil, newline: Bool = false) -> NSAttributedString {
            let list = NSTextList(markerFormat: .init(rawValue: format ?? marker), options: 0)
            let result = NSMutableAttributedString(string: "title\n", attributes: [.font: RichText.bodyFont, .paragraphStyle: NSParagraphStyle()])
            let body = lines.map { "\t\(marker)\t\($0)" }.joined(separator: "\n") + (newline ? "\nend" : "")
            let start = result.length
            result.append(NSAttributedString(string: body, attributes: [.font: RichText.bodyFont, .paragraphStyle: RichText.listStyle([list], NSParagraphStyle())]))
            if newline { result.addAttribute(.paragraphStyle, value: NSParagraphStyle(), range: NSRange(location: result.length - 3, length: 3)) }
            if let font {
                var at = start
                for line in lines { result.addAttribute(.font, value: font, range: NSRange(location: at + 1, length: 1)); at += (line as NSString).length + 4 }
            }
            return result
        }
        let cases: [(String, NSAttributedString)] = [
            ("bullet-disc", text("•", ["milk", "eggs"], format: "{disc}")),
            ("bullet-disc-end", text("•", ["milk"], format: "{disc}", newline: true)),
            ("box-bodyfont", text("☐", ["milk", "eggs"])),
            ("box-symbols", text("☐", ["milk", "eggs"], font: Checklist.markerFont)),
            ("box-symbols-end", text("☐", ["milk"], font: Checklist.markerFont, newline: true)),
            ("box-as-disc", text("☐", ["milk", "eggs"], format: "{disc}", font: Checklist.markerFont)),
            ("box-as-box", text("☐", ["milk", "eggs"], format: "{box}", font: Checklist.markerFont)),
            ("done-mixed", text("☑", ["milk", "eggs"], format: "☐", font: Checklist.markerFont)),
            ("plain-x", text("x", ["milk", "eggs"])),
        ]
        for (name, content) in cases {
            for includes in [Bool?.none, false, true] {
                let scroll = FocusingTextView.inScrollView(), view = scroll.documentView as! FocusingTextView
                view.isRichText = true
                scroll.frame = NSRect(x: 0, y: 0, width: 150, height: 90)
                let window = NSWindow(contentRect: scroll.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.backgroundColor = .white
                window.contentView = scroll
                let storage = view.textLayoutManager?.textContentManager as? NSTextContentStorage
                let normal = storage?.includesTextListMarkers
                if let includes { storage?.includesTextListMarkers = includes }
                view.textStorage?.setAttributedString(content)
                view.layoutSubtreeIfNeeded()
                var dump = "DIAG \(name) includes=\(String(describing: includes)) default=\(String(describing: normal)) view=\(view.frame)"
                if let manager = view.textLayoutManager, let start = manager.textContentManager?.documentRange.location {
                    manager.enumerateTextLayoutFragments(from: start, options: .ensuresLayout) { fragment in
                        dump += " | \(fragment.rangeInElement) \(type(of: fragment.textElement!)) \(String(describing: fragment.textElement?.elementRange)) \(fragment.layoutFragmentFrame) \(fragment.textLineFragments.map { "\($0.characterRange) \($0.typographicBounds) \($0.attributedString.string.debugDescription)" })"
                        return true
                    }
                }
                dump += " | box \(String(describing: view.frame(of: NSRange(location: 7, length: 1)))) text \(String(describing: view.frame(of: NSRange(location: 9, length: 1))))"
                print(dump.replacingOccurrences(of: "\n", with: "~"))
                if includes == nil, let image = scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds) {
                    scroll.cacheDisplay(in: scroll.bounds, to: image)
                    print("DIAGPNG \(name) \(image.representation(using: .png, properties: [:])?.base64EncodedString() ?? "-")")
                }
                window.close()
            }
        }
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
}
