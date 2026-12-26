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
            PlainTextEditor(text: Binding(get: { editor.text }, set: { model.editNote($0) }))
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

/// SwiftUI's TextEditor turns "--" into a dash and straightens quotes, which breaks pasted commands.
struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 14)
        view.textColor = NSColor(DS.Palette.text)
        view.insertionPointColor = NSColor(DS.Palette.amber)
        view.textContainerInset = NSSize(width: 5, height: 4)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        view.defaultParagraphStyle = paragraph
        view.typingAttributes[.paragraphStyle] = paragraph
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.string = text
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        let view = scroll.documentView as! NSTextView
        // Replacing the text while an input method is composing would cancel the composition.
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            // The recorded steps refer to the old text.
            context.coordinator.undoManager.removeAllActions()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlainTextEditor
        /// Its own, so that ⌘Z in one note never replays typing from another.
        let undoManager = UndoManager()
        init(_ parent: PlainTextEditor) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { undoManager }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            parent.text = view.string
        }
    }
}
