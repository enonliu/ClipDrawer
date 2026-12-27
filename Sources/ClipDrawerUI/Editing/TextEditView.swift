import AppKit
import ClipDrawerCore
import SwiftUI

/// Edits a copied text in the history column.
struct TextEditView: View {
    let model: AppModel
    @ObservedObject var session: TextEditSession

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            HStack(spacing: 6) {
                IconButton("chevron.left", help: L("返回历史（自动保存）", "Back to the history (saved automatically)")) { model.finishTextEdit() }
                Text(L("编辑文字", "Edit Text")).font(DS.Typeface.title).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if session.hasOriginal || session.isDirty {
                    QuietButton(title: L("恢复原文", "Restore Original")) { model.restoreOriginalText() }
                }
                PrimaryButton(title: L("复制", "Copy")) { model.finishTextEditAndCopy() }
            }
            .frame(height: DS.Size.header)
            VStack(spacing: 0) {
                FormatBar(session: session)
                RichTextEditor(session: session)
                Text(session.source).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 10)
            }
            .traySurface()
        }
        .padding(.leading, 14).padding(.trailing, DS.Space.m)
    }
}

/// The one emphasized action of an editing screen.
struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(DS.Typeface.bodyStrong).foregroundStyle(DS.Palette.onAmber).fixedSize()
                .padding(.horizontal, DS.Space.l).frame(height: 28)
                .background(DS.Palette.amber, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct QuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).foregroundStyle(DS.Palette.secondaryText)
                .padding(.horizontal, DS.Space.m).frame(height: 28).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct RichTextEditor: NSViewRepresentable {
    let session: TextEditSession

    func makeCoordinator() -> Coordinator { Coordinator(session) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = session.scroll, view = session.view
        view.delegate = context.coordinator
        view.textContainerInset = NSSize(width: 15, height: 14)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}

    final class Coordinator: NSObject, NSTextViewDelegate {
        let session: TextEditSession
        init(_ session: TextEditSession) { self.session = session }

        func undoManager(for view: NSTextView) -> UndoManager? { session.undoManager }

        func textDidChange(_ notification: Notification) {
            if !session.isDirty { session.isDirty = true }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            // Also sent while SwiftUI is updating, when publishing is not allowed.
            DispatchQueue.main.async { self.session.selectionChanges += 1 }
        }
    }
}
