import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

/// The user keeps commands in notes; Unclutter turned "--refresh" into "—refresh" there.
@MainActor
final class VerbatimTypingTests: XCTestCase {
    private let command = "claude --permission-mode \"acceptEdits\" -- 'x' ... (c) teh"
    private var saved: [String: Any?] = [:]
    private let keys = ["NSAutomaticDashSubstitutionEnabled", "NSAutomaticQuoteSubstitutionEnabled",
                        "NSAutomaticTextReplacementEnabled", "NSAutomaticSpellingCorrectionEnabled"]

    /// As on a Mac where the user has every substitution turned on.
    override func setUp() async throws {
        for key in keys {
            saved[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    override func tearDown() async throws {
        for key in keys { UserDefaults.standard.set(saved[key] ?? nil, forKey: key) }
    }

    private func type(_ text: String, into view: NSTextView) {
        for character in text {
            view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        // Substitutions are applied by a later check of the finished word.
        view.checkTextInDocument(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let match = view as? V { return match }
        for child in view.subviews { if let match = find(type, in: child) { return match } }
        return nil
    }

    private func assertVerbatim(_ view: NSTextView, line: UInt = #line) {
        XCTAssertFalse(view.isAutomaticDashSubstitutionEnabled, line: line)
        XCTAssertFalse(view.isAutomaticQuoteSubstitutionEnabled, line: line)
        XCTAssertFalse(view.isAutomaticTextReplacementEnabled, line: line)
        XCTAssertFalse(view.isAutomaticSpellingCorrectionEnabled, line: line)
    }

    private func show(_ view: some View, in window: NSWindow) {
        window.setContentSize(NSSize(width: 400, height: 300))
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }

    func testNoteStaysAsTypedAfterReopening() throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        let suite = "clipdrawer.tests.\(UUID().uuidString)"
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: support)
        }
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        let model = try AppModel(settings: settings, supportDirectory: support,
                                 pasteboard: NSPasteboard(name: .init(suite)))
        settings.hiddenColumns = ["history", "favorites", "todos"]
        let panel = DrawerPanel()
        model.newNote()
        show(RootView(model: model, settings: settings, drawer: DrawerState(open: true)), in: panel)
        let first = try XCTUnwrap(find(NSTextView.self, in: panel.contentView!))
        assertVerbatim(first)
        type(command, into: first)
        XCTAssertEqual(first.string, command)

        model.closeNote()
        let note = try XCTUnwrap(model.notes.first)
        XCTAssertEqual(try String(contentsOf: model.folder.notes.url.appendingPathComponent(note.filename), encoding: .utf8), command)
        model.open(note)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let second = try XCTUnwrap(find(NSTextView.self, in: panel.contentView!))
        type(" --again", into: second)
        XCTAssertTrue(second.string.contains("--permission-mode"))
        XCTAssertTrue(second.string.contains("--again"))
        XCTAssertFalse(second.string.contains("—"))
        panel.orderOut(nil)
    }

    func testTextFieldsInTheDrawerStayAsTyped() throws {
        let panel = DrawerPanel()
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        panel.contentView = field
        panel.makeKeyAndOrderFront(nil)
        XCTAssertTrue(panel.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        assertVerbatim(editor)
        type(command, into: editor)
        XCTAssertEqual(field.stringValue, command)
        panel.orderOut(nil)
    }

    func testHistoryTextEditorStaysAsTyped() throws {
        let item = ClipItemFactory.text("")
        let session = TextEditSession(item: item, content: NSAttributedString())
        assertVerbatim(session.view)
        type(command, into: session.view)
        XCTAssertEqual(session.content.text, command)
    }

    func testAppOverridesTheSystemSettings() {
        VerbatimTyping.registerForApp()
        for key in keys { XCTAssertFalse(UserDefaults.standard.bool(forKey: key), key) }
    }

    func testTodoTitlesAndImportedNotesAreNotRewritten() throws {
        XCTAssertEqual(Todo.title(from: "run --refresh"), "run --refresh")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let text = "start.sh —refresh\nstart.sh --refresh"
        try Data(text.utf8).write(to: old.appendingPathComponent("a.txt"))
        let notes = try NotesFolder(url: root.appendingPathComponent("new"))
        XCTAssertEqual(try notes.importNotes(from: old), 1)
        XCTAssertEqual(notes.loadAll().first?.text, text)
    }
}

/// `ClipItem` has no public initializer, so items come out of a real store.
private enum ClipItemFactory {
    static func text(_ text: String) -> ClipItem {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        return try! HistoryStore(directory: folder, limit: 1).add(ClipPayload(text: text))
    }
}
