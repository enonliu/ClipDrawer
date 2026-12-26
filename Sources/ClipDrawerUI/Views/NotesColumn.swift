import AppKit
import ClipDrawerCore
import SwiftUI

struct NotesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query: String?

    private var notes: [Note] {
        guard let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return model.notes }
        return model.notes.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        if let editor = model.editor {
            VStack(spacing: 0) {
                HStack {
                    IconButton("chevron.left", help: "返回列表") { model.closeNote() }
                    Spacer()
                    IconButton("plus", help: "新建笔记") { model.newNote() }
                }
                .padding(.horizontal, 8).frame(height: 38)
                PlainTextEditor(text: Binding(get: { editor.text }, set: { model.editNote($0) }))
                    .id(editor.filename)
            }
        } else {
            VStack(spacing: 0) {
                ColumnHeader(title: "Notes", query: $query) {
                    IconButton("plus", help: "新建笔记") { model.newNote() }
                }
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(notes) { row($0) }
                        if notes.isEmpty { EmptyHint(text: model.notes.isEmpty ? "点 + 写第一条笔记" : "没有找到") }
                    }
                    .padding(.horizontal, 6)
                }
            }
        }
    }

    private func row(_ note: Note) -> some View {
        HoverRow { hovering in
            HStack {
                Text(note.preview.isEmpty ? "空白笔记" : note.preview)
                    .lineLimit(2).foregroundStyle(note.preview.isEmpty ? .tertiary : .primary)
                Spacer(minLength: 0)
                if hovering { IconButton("xmark", help: "删除（移到废纸篓）") { model.delete(note) } }
            }
            .padding(.horizontal, 8).padding(.vertical, 8)
            .frame(minHeight: 48)
        }
        .onTapGesture { model.open(note) }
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
        let view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 13)
        view.textColor = .textColor
        view.textContainerInset = NSSize(width: 8, height: 4)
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
        if view.string != text, !view.hasMarkedText() { view.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlainTextEditor
        init(_ parent: PlainTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, !view.hasMarkedText() else { return }
            parent.text = view.string
        }
    }
}
