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
            FormatButton("bold", L("粗体 ⌘B", "Bold ⌘B"), on: session.isOn(.boldFontMask), width) { session.toggle(.boldFontMask) }
            FormatButton("italic", L("斜体 ⌘I", "Italic ⌘I"), on: session.isOn(.italicFontMask), width) { session.toggle(.italicFontMask) }
            FormatButton("underline", L("下划线 ⌘U", "Underline ⌘U"), on: session.isOn(.underlineStyle), width) { session.toggle(.underlineStyle) }
            FormatButton("strikethrough", L("删除线", "Strikethrough"), on: session.isOn(.strikethroughStyle), width) { session.toggle(.strikethroughStyle) }
            separator
            swatch(L("橙", "Orange"), .orange, DS.Palette.amber, width)
            swatch(L("蓝", "Blue"), .blue, Color(red: 0.42, green: 0.63, blue: 0.98), width)
            swatch(L("默认", "Default"), nil, DS.Palette.text, width)
            separator
            FormatButton("list.bullet", L("列表", "List"), on: session.isList, width) { session.toggleList() }
            if session.hasChecklists {
                FormatButton("checklist", L("打勾清单", "Checklist"), on: session.isChecklist, width) { session.toggleList(boxes: true) }
            }
            FormatButton("link", L("链接（先选中文字）", "Link (select text first)"), on: !session.link.isEmpty, width) {
                address = session.link
                linking = true
            }
            .disabled(session.view.selectedRange().length == 0)
            .popover(isPresented: $linking, arrowEdge: .bottom) { linkForm }
            if session.hasChecklists {
                FormatButton("wand.and.stars", L("按 Markdown 排版（选中的几行，或整条笔记）", "Format Markdown (the selected lines, or the whole note)"), on: false, width) { session.formatMarkdown() }
            }
            FormatButton("eraser", L("清除格式", "Clear Formatting"), on: false, width) { session.clearFormatting() }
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
        .tip(L("文字颜色：\(name)", "Text color: \(name)")).accessibilityLabel(L("文字颜色：\(name)", "Text color: \(name)"))
    }

    private var linkForm: some View {
        HStack {
            TextField(L("网址", "Web address"), text: $address).textFieldStyle(.roundedBorder).frame(width: 240).onSubmit(applyLink)
            Button(L("确定", "OK"), action: applyLink).disabled(RichTextSession.url(from: address) == nil)
            if !session.link.isEmpty { Button(L("移除", "Remove")) { session.setLink(nil); linking = false } }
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
        .tip(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
