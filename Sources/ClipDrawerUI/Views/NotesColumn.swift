import AppKit
import ClipDrawerCore
import SwiftUI

struct NotesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        let notes = notes
        return VStack(spacing: 0) {
            ColumnHeader(title: "Notes", count: model.notes.count) {
                ExpandingSearch(prompt: L("搜索笔记", "Search notes"), text: $query)
                IconButton("plus", help: L("新建笔记", "New Note")) { model.newNote() }
            }
            .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(notes) { row($0).separated(isLast: $0.id == notes.last?.id) }
                    if notes.isEmpty { EmptyHint(text: model.notes.isEmpty ? L("点 + 写第一条笔记", "Click + to write your first note") : L("没有找到", "Nothing found")) }
                }
                .padding(.horizontal, DS.Space.m).padding(.bottom, DS.Space.s)
            }
            .scrollIndicators(.never)
            .fadesOut()
        }
    }

    private func editor(_ editor: AppModel.NoteEditor) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.xs) {
                IconButton("chevron.left", help: L("返回列表", "Back to the list")) { model.closeNote() }
                Text(L("自动保存", "Saved automatically")).font(.system(size: 12)).foregroundStyle(DS.Palette.secondaryText)
                Spacer()
                pinButton(editor.filename, isPinned: model.isPinned(editor.filename))
                IconButton("trash", help: L("移到废纸篓", "Move to Trash")) { deleteOpenNote() }
                IconButton("plus", help: L("新建笔记", "New Note")) { model.newNote() }
            }
            .padding(.horizontal, DS.Space.m)
            .frame(height: DS.Size.header)
            NoteTextEditor(text: editor.text, format: editor.format) { model.editNote($0, format: $1) }
                .id(editor.filename)
                .traySurface().padding([.horizontal, .bottom], DS.Space.m)
        }
    }

    /// Saves first, so the copy in the Trash holds the latest typing.
    private func deleteOpenNote() {
        model.saveNote()
        if let filename = model.editor?.filename, let note = model.notes.first(where: { $0.filename == filename }) {
            model.delete(note)
        }
    }

    private func pinTitle(_ isPinned: Bool) -> String { isPinned ? L("取消置顶", "Unpin") : L("置顶", "Pin to Top") }

    private func pinButton(_ filename: String, isPinned: Bool) -> some View {
        IconButton(isPinned ? "pin.fill" : "pin", help: pinTitle(isPinned)) { togglePin(filename) }
    }

    private func togglePin(_ filename: String) {
        withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion)) { model.togglePin(filename) }
    }

    private func row(_ note: Note) -> some View {
        let lines = note.preview.split(separator: "\n")
        return HoverRow(minHeight: DS.Size.noteRow) { hovering in
            VStack(alignment: .leading, spacing: DS.Space.line) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(lines.first.map(String.init) ?? L("空白笔记", "Empty note")).font(DS.Typeface.entryStrong)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        if note.isPinned {
                            Image(systemName: "pin.fill").font(.system(size: 9))
                                .accessibilityLabel(L("已置顶", "Pinned"))
                        }
                        Text(DateLabel.day(note.modified))
                    }
                        .font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                        .opacity(hovering ? 0 : 1)
                }
                if lines.count > 1 { Text(lines[1]).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText) }
            }
            .lineLimit(1)
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.rowPadding)
            .overlay(alignment: .trailing) {
                if hovering {
                    ActionCluster {
                        pinButton(note.filename, isPinned: note.isPinned)
                        IconButton("trash", help: L("移到废纸篓", "Move to Trash")) { model.delete(note) }
                    }
                        .padding(.trailing, DS.Space.s)
                }
            }
        }
        .onTapGesture { model.open(note) }
        .accessibilityAction(named: L("打开", "Open")) { model.open(note) }
        .contextMenu {
            Button(pinTitle(note.isPinned)) { togglePin(note.filename) }
            Divider()
            Button(L("移到废纸篓", "Move to Trash"), role: .destructive) { model.delete(note) }
        }
    }
}

/// A text view of our own, because SwiftUI's TextEditor turns "--" into a dash and straight quotes into curly ones.
struct NoteTextEditor: View {
    let text: String
    let format: NoteFormat
    let onChange: (String, NoteFormat) -> Void
    @StateObject private var session = RichTextSession(paragraph: NoteText.paragraph, hasChecklists: true)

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
        init(_ parent: NoteTextView) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { parent.session.undoManager }

        func show(_ text: String, _ format: NoteFormat) {
            if let shown, shown.text == text, shown.format == format { return }
            shown = (text, format)
            parent.session.show(NoteText.attributed(text, format))
            // The recorded steps refer to the old text.
            parent.session.undoManager.removeAllActions()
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
