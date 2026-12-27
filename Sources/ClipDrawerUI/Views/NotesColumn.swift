import AppKit
import ClipDrawerCore
import SwiftUI

struct NotesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query = ""

    private var notes: [Note] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? model.notes : model.notes.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        Group {
            if let editor = model.editor { self.editor(editor) } else { list }
        }
        .onChange(of: drawer.openings) { query = "" }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ColumnHeader(title: "Notes") {
                SearchField(prompt: "搜索笔记", text: $query).frame(maxWidth: 150)
                IconButton("plus", help: "新建笔记") { model.newNote() }
            }
            .padding(.leading, 20).padding(.trailing, DS.Space.m)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(notes) { row($0) }
                    if notes.isEmpty { EmptyHint(text: model.notes.isEmpty ? "点 + 写第一条笔记" : "没有找到") }
                }
                .padding(.leading, 10).padding(.trailing, DS.Space.m)
            }
            .scrollIndicators(.never)
        }
    }

    private func editor(_ editor: AppModel.NoteEditor) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.xs) {
                IconButton("chevron.left", help: "返回列表") { model.closeNote() }
                Text("自动保存").font(.system(size: 12)).foregroundStyle(DS.Palette.secondaryText)
                Spacer()
                IconButton("trash", help: "移到废纸篓") { deleteOpenNote() }
                IconButton("plus", help: "新建笔记") { model.newNote() }
            }
            .padding(.leading, 10).padding(.trailing, DS.Space.m)
            .frame(height: DS.Size.header)
            NoteTextEditor(text: editor.text, format: editor.format) { model.editNote($0, format: $1) }
                .id(editor.filename)
                .padding(.leading, 10).padding(.trailing, DS.Space.m)
        }
    }

    /// Saves first, so the copy in the Trash holds the latest typing.
    private func deleteOpenNote() {
        model.saveNote()
        if let filename = model.editor?.filename, let note = model.notes.first(where: { $0.filename == filename }) {
            model.delete(note)
        }
    }

    private func row(_ note: Note) -> some View {
        let lines = note.preview.split(separator: "\n")
        return HoverRow(minHeight: 50) { hovering in
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(lines.first ?? "空白笔记").font(DS.Typeface.bodyStrong)
                    Spacer(minLength: 0)
                    Text(DateLabel.day(note.modified)).font(DS.Typeface.caption)
                        .foregroundStyle(DS.Palette.secondaryText)
                        .opacity(hovering ? 0 : 1)
                }
                if lines.count > 1 { Text(lines[1]).foregroundStyle(DS.Palette.secondaryText) }
            }
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, DS.Space.s)
            .overlay(alignment: .trailing) {
                if hovering {
                    ActionCluster { IconButton("trash", help: "移到废纸篓") { model.delete(note) } }
                        .padding(.trailing, DS.Space.s)
                }
            }
        }
        .onTapGesture { model.open(note) }
        .accessibilityAction(named: "打开") { model.open(note) }
        .contextMenu { Button("移到废纸篓", role: .destructive) { model.delete(note) } }
    }
}

/// A text view of our own, because SwiftUI's TextEditor turns "--" into a dash and straight quotes into curly ones.
struct NoteTextEditor: View {
    let text: String
    let format: NoteFormat
    let onChange: (String, NoteFormat) -> Void
    @StateObject private var session = RichTextSession(paragraph: NoteText.paragraph)

    var body: some View {
        VStack(spacing: 0) {
            FormatBar(session: session)
            NoteTextView(session: session, text: text, format: format, onChange: onChange)
        }
    }
}

private struct NoteTextView: NSViewRepresentable {
    let session: RichTextSession
    let text: String
    let format: NoteFormat
    let onChange: (String, NoteFormat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = session.view
        view.delegate = context.coordinator
        view.textContainerInset = NSSize(width: 5, height: 10)
        view.defaultParagraphStyle = NoteText.paragraph
        view.formatted = { NoteText.pasted(from: $0) }
        context.coordinator.show(text, format)
        view.setSelectedRange(NSRange(location: view.textStorage?.length ?? 0, length: 0))
        return session.scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        // Replacing the text while an input method is composing would cancel the composition.
        if !session.view.hasMarkedText() { context.coordinator.show(text, format) }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteTextView
        /// What the view holds, the way it is stored.
        private var shown: (text: String, format: NoteFormat)?
        /// Its own, so that ⌘Z in one note never replays typing from another.
        private let undoManager = UndoManager()
        init(_ parent: NoteTextView) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }

        func show(_ text: String, _ format: NoteFormat) {
            if let shown, shown.text == text, shown.format == format { return }
            shown = (text, format)
            parent.session.show(NoteText.attributed(text, format))
            // The recorded steps refer to the old text.
            undoManager.removeAllActions()
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText(), let storage = view.textStorage else { return }
            let stored = NoteText.read(storage).stored()
            shown = stored
            parent.onChange(stored.text, stored.format)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            // Also sent while SwiftUI is updating, when publishing is not allowed.
            DispatchQueue.main.async { self.parent.session.selectionChanges += 1 }
        }
    }
}
