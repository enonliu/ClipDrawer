import AppKit
import ClipDrawerCore
import SwiftUI

/// The formatting toolbar of copied texts and notes, with a line below it.
struct FormatBar: View {
    @ObservedObject var session: RichTextSession
    @State private var linking = false
    @State private var address = ""

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                buttons(width: 30)
                buttons(width: 25)
                ScrollView(.horizontal) { buttons(width: 25) }.scrollIndicators(.never)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 44)
            DS.Palette.line.frame(height: 1)
        }
    }

    private func buttons(width: CGFloat) -> some View {
        HStack(spacing: width < 30 ? 0 : 2) {
            FormatButton("bold", "粗体 ⌘B", on: session.isOn(.boldFontMask), width) { session.toggle(.boldFontMask) }
            FormatButton("italic", "斜体 ⌘I", on: session.isOn(.italicFontMask), width) { session.toggle(.italicFontMask) }
            FormatButton("underline", "下划线 ⌘U", on: session.isOn(.underlineStyle), width) { session.toggle(.underlineStyle) }
            FormatButton("strikethrough", "删除线", on: session.isOn(.strikethroughStyle), width) { session.toggle(.strikethroughStyle) }
            separator
            swatch("橙", .orange, DS.Palette.amber, width)
            swatch("蓝", .blue, Color(red: 0.42, green: 0.63, blue: 0.98), width)
            swatch("默认", nil, DS.Palette.text, width)
            separator
            FormatButton("list.bullet", "列表", on: session.isList, width) { session.toggleList() }
            FormatButton("link", "链接（先选中文字）", on: !session.link.isEmpty, width) {
                address = session.link
                linking = true
            }
            .disabled(session.view.selectedRange().length == 0)
            .popover(isPresented: $linking, arrowEdge: .bottom) { linkForm }
            FormatButton("eraser", "清除格式", on: false, width) { session.clearFormatting() }
        }
        .fixedSize()
        .padding(.horizontal, width < 30 ? 4 : 10)
    }

    private var separator: some View { DS.Palette.line.frame(width: 1, height: 18).padding(.horizontal, 4) }

    private func swatch(_ name: String, _ color: NoteFormat.Color?, _ shown: Color, _ width: CGFloat) -> some View {
        Button { session.setColor(color.map(RichText.color)) } label: {
            Circle().fill(shown).frame(width: 14, height: 14).frame(width: width, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help("文字颜色：\(name)").accessibilityLabel("文字颜色：\(name)")
    }

    private var linkForm: some View {
        HStack {
            TextField("网址", text: $address).textFieldStyle(.roundedBorder).frame(width: 240).onSubmit(applyLink)
            Button("确定", action: applyLink).disabled(RichTextSession.url(from: address) == nil)
            if !session.link.isEmpty { Button("移除") { session.setLink(nil); linking = false } }
        }
        .padding(DS.Space.m)
    }

    private func applyLink() {
        guard let url = RichTextSession.url(from: address) else { return }
        session.setLink(url)
        linking = false
    }
}

private struct FormatButton: View {
    let symbol: String
    let name: String
    let on: Bool
    let width: CGFloat
    let action: () -> Void

    init(_ symbol: String, _ name: String, on: Bool, _ width: CGFloat, action: @escaping () -> Void) {
        self.symbol = symbol
        self.name = name
        self.on = on
        self.width = width
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: width, height: 30)
                .background(on ? DS.Palette.strongHover : .clear,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
