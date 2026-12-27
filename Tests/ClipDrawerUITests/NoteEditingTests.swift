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
