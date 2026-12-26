import AppKit
import SwiftUI

/// Edits a copied text in the history column.
struct TextEditView: View {
    let model: AppModel
    @ObservedObject var session: TextEditSession
    @State private var linking = false
    @State private var address = ""

    var body: some View {
        VStack(spacing: DS.Space.xs) {
            HStack(spacing: 6) {
                IconButton("chevron.left", help: "返回历史（自动保存）") { model.finishTextEdit() }
                Text("编辑文字").font(DS.Typeface.title).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if session.hasOriginal || session.isDirty {
                    QuietButton(title: "恢复原文") { model.restoreOriginalText() }
                }
                PrimaryButton(title: "复制") { model.finishTextEditAndCopy() }
            }
            .frame(height: DS.Size.header)
            VStack(spacing: 0) {
                ScrollView(.horizontal) { toolbar }.scrollIndicators(.never).frame(height: 44)
                DS.Palette.line.frame(height: 1)
                RichTextEditor(session: session)
                Text(session.source).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 10)
            }
            .traySurface()
        }
        .padding(.leading, 14).padding(.trailing, DS.Space.m).padding(.bottom, DS.Space.s)
    }

    private var toolbar: some View {
        HStack(spacing: 2) {
            FormatButton("bold", "粗体", on: session.isOn(.boldFontMask)) { session.toggle(.boldFontMask) }
                .keyboardShortcut("b")
            FormatButton("italic", "斜体", on: session.isOn(.italicFontMask)) { session.toggle(.italicFontMask) }
                .keyboardShortcut("i")
            FormatButton("underline", "下划线", on: session.isOn(.underlineStyle)) { session.toggle(.underlineStyle) }
                .keyboardShortcut("u")
            FormatButton("strikethrough", "删除线", on: session.isOn(.strikethroughStyle)) { session.toggle(.strikethroughStyle) }
            separator
            swatch("橙", NSColor(srgbRed: 0.78, green: 0.5, blue: 0, alpha: 1), DS.Palette.amber)
            swatch("蓝", NSColor(srgbRed: 0.18, green: 0.435, blue: 0.91, alpha: 1), Color(red: 0.42, green: 0.63, blue: 0.98))
            swatch("默认", nil, DS.Palette.text)
            separator
            FormatButton("list.bullet", "列表", on: session.isList) { session.toggleList() }
            FormatButton("link", "链接（先选中文字）", on: !session.link.isEmpty) {
                address = session.link
                linking = true
            }
            .disabled(session.view.selectedRange().length == 0)
            .popover(isPresented: $linking, arrowEdge: .bottom) { linkForm }
            FormatButton("textformat.alt", "清除格式", on: false) { session.clearFormatting() }
        }
        .padding(.horizontal, 10)
    }

    private var separator: some View { DS.Palette.line.frame(width: 1, height: 18).padding(.horizontal, 4) }

    private func swatch(_ name: String, _ color: NSColor?, _ shown: Color) -> some View {
        Button { session.setColor(color) } label: {
            Circle().fill(shown).frame(width: 14, height: 14).frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help("文字颜色：\(name)").accessibilityLabel("文字颜色：\(name)")
    }

    private var linkForm: some View {
        HStack {
            TextField("网址", text: $address).textFieldStyle(.roundedBorder).frame(width: 240).onSubmit(applyLink)
            Button("确定", action: applyLink).disabled(TextEditSession.url(from: address) == nil)
            if !session.link.isEmpty { Button("移除") { session.setLink(nil); linking = false } }
        }
        .padding(DS.Space.m)
    }

    private func applyLink() {
        guard let url = TextEditSession.url(from: address) else { return }
        session.setLink(url)
        linking = false
    }
}

private struct FormatButton: View {
    let symbol: String
    let name: String
    let on: Bool
    let action: () -> Void

    init(_ symbol: String, _ name: String, on: Bool, action: @escaping () -> Void) {
        self.symbol = symbol
        self.name = name
        self.on = on
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .background(on ? DS.Palette.strongHover : .clear,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The one emphasized action of an editing screen.
struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(DS.Typeface.bodyStrong).foregroundStyle(DS.Palette.panel)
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
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.insertionPointColor = NSColor(DS.Palette.amber)
        view.textContainerInset = NSSize(width: 15, height: 14)
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}

    final class Coordinator: NSObject, NSTextViewDelegate {
        let session: TextEditSession
        init(_ session: TextEditSession) { self.session = session }

        func textDidChange(_ notification: Notification) {
            if !session.isDirty { session.isDirty = true }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            // Also sent while SwiftUI is updating, when publishing is not allowed.
            DispatchQueue.main.async { self.session.selectionChanges += 1 }
        }
    }
}
