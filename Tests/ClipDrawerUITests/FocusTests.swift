import AppKit
import ClipDrawerCore
import SwiftUI
import XCTest
@testable import ClipDrawerUI

/// What is typed right after opening an editor has to land in it.
@MainActor
final class FocusTests: XCTestCase {
    private func wait(_ seconds: Double = 0.5) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func testEditorsTakeTheKeyboard() throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        let suite = "clipdrawer.tests.\(UUID().uuidString)"
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: support)
        }
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        let model = try AppModel(settings: settings, supportDirectory: support,
                                 pasteboard: NSPasteboard(name: .init(suite)))
        model.record(ClipPayload(text: "copied"))
        let panel = DrawerPanel()
        panel.setContentSize(NSSize(width: 1200, height: 400))
        panel.contentView = NSHostingView(rootView: RootView(model: model, settings: settings, drawer: DrawerState(open: true)))
        panel.makeKeyAndOrderFront(nil)
        defer { panel.orderOut(nil) }
        wait()

        model.newNote()
        wait()
        let note = try XCTUnwrap(panel.firstResponder as? FocusingTextView)
        note.insertText("note", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(model.editor?.text, "note")

        model.edit(model.history[0])
        wait()
        let session = try XCTUnwrap(model.textEdit)
        XCTAssertTrue(panel.firstResponder === session.view)
        XCTAssertGreaterThan(session.view.frame.width, 100)
        XCTAssertEqual(session.view.string, "copied")
    }

    private final class Renaming: ObservableObject { @Published var active = false }

    private struct Form: View {
        @ObservedObject var state: Renaming
        @State var search = ""
        var body: some View {
            VStack {
                TextField("search", text: $search)
                if state.active { InlineField(text: "todo 3", prompt: "") { _ in } }
            }
        }
    }

    func testRenamingTakesTheKeyboardFromTheSearchField() throws {
        let state = Renaming()
        let panel = DrawerPanel()
        panel.setContentSize(NSSize(width: 300, height: 100))
        panel.contentView = NSHostingView(rootView: Form(state: state))
        panel.makeKeyAndOrderFront(nil)
        defer { panel.orderOut(nil) }
        wait()
        state.active = true
        wait()
        XCTAssertEqual((panel.firstResponder as? NSTextView)?.string, "todo 3")
    }
}
