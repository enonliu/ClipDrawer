import ClipDrawerCore
import SwiftUI

struct HistoryColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query = ""

    private var items: [ClipItem] { model.history(matching: query) }

    var body: some View {
        if let session = model.textEdit {
            TextEditView(model: model, session: session).id(ObjectIdentifier(session))
        } else {
            list
        }
    }

    private var list: some View {
        let now = Date(), items = items
        return VStack(spacing: 0) {
            ColumnHeader(title: L("剪贴板历史", "Clipboard"), count: model.history.count) {
                SearchField(prompt: L("搜索历史", "Search history"), text: $query).frame(maxWidth: 172)
                Menu {
                    Menu(L("清空历史", "Clear History")) { Button(L("确认清空（收藏不受影响）", "Clear Now (Favorites Stay)"), role: .destructive) { model.clearHistory() } }
                        .disabled(model.history.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip(L("更多", "More")).accessibilityLabel(L("更多", "More"))
            }
            .padding(.leading, 22).padding(.trailing, DS.Space.m)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { HistoryRow(model: model, item: $0, now: now).separated(isLast: $0.id == items.last?.id) }
                        if items.isEmpty {
                            EmptyHint(text: model.history.isEmpty ? L("复制过的内容会出现在这里", "What you copy shows up here") : L("没有找到", "Nothing found"))
                        }
                    }
                    .padding(.leading, DS.Space.m).padding(.trailing, DS.Space.s)
                }
                .scrollIndicators(.never)
                .onChange(of: drawer.openings) {
                    query = ""
                    if let first = model.history.first { scroll.scrollTo(first.id, anchor: .top) }
                }
            }
        }
    }
}

private struct DragOut: ViewModifier {
    let isOn: Bool
    let provider: () -> NSItemProvider

    func body(content: Content) -> some View {
        if isOn { content.onDrag(provider) } else { content }
    }
}

private struct HistoryRow: View {
    let model: AppModel
    let item: ClipItem
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HoverRow(minHeight: DS.Size.historyRow) { hovering in
            HStack(spacing: DS.Space.m) {
                leading(hovering: hovering)
                preview
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, DS.Space.s)
            .overlay(alignment: .trailing) {
                if hovering {
                    ActionCluster {
                        if item.kind == .text {
                            IconButton("pencil", help: L("编辑", "Edit")) { model.edit(item) }
                            IconButton("checkmark.circle", help: L("转为待办", "Make a To-Do")) { animate { model.addTodo(from: item) } }
                        }
                        if model.imageURL(item) != nil {
                            IconButton("pencil.tip.crop.circle", help: L("标注", "Annotate")) { model.annotate(item) }
                        }
                        IconButton("trash", help: L("删除", "Delete")) { animate { model.delete(item) } }
                    }
                    .padding(.trailing, DS.Space.s)
                }
            }
        }
        .onTapGesture { model.copy(item, plain: NSEvent.isOptionClick) }
        .modifier(DragOut(isOn: model.canDrag(item)) { model.drag(item) })
        .accessibilityAction(named: L("复制", "Copy")) { model.copy(item) }
        .contextMenu {
            Button(L("复制", "Copy")) { model.copy(item) }
            if item.kind == .text { Button(L("复制为纯文本（⌥ 点击）", "Copy as Plain Text (⌥-Click)")) { model.copy(item, plain: true) } }
            if model.canFavorite(item) {
                Button(model.isFavorite(item) ? L("取消收藏", "Remove from Favorites") : L("收藏", "Add to Favorites")) { toggleFavorite() }
            }
            if item.kind == .text { Button(L("编辑", "Edit")) { model.edit(item) } }
            if model.imageURL(item) != nil { Button(L("标注", "Annotate")) { model.annotate(item) } }
            if item.kind == .text { Button(L("转为待办", "Make a To-Do")) { animate { model.addTodo(from: item) } } }
            Divider()
            Button(L("删除", "Delete"), role: .destructive) { animate { model.delete(item) } }
        }
    }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion), action)
    }

    private func toggleFavorite() { animate { model.toggleFavorite(item) } }

    @ViewBuilder private func leading(hovering: Bool) -> some View {
        if model.canFavorite(item) {
            StarIcon(isStarred: model.isFavorite(item), isRowHovered: hovering, toggle: toggleFavorite) {
                AppIcon(bundleID: item.sourceBundleID)
            }
        } else {
            AppIcon(bundleID: item.sourceBundleID).frame(width: DS.Size.appIcon, height: DS.Size.appIcon)
        }
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .text:
            label((item.text ?? "").drop(while: \.isWhitespace).prefix(400))
        case .image:
            if let url = model.imageURL(item) { thumbnail(url) }
            label(L("图片", "Image"))
        case .files:
            if let url = model.imageURL(item) {
                thumbnail(url)
            } else {
                Image(systemName: item.paths.count > 1 ? "doc.on.doc" : "doc")
                    .font(.system(size: 18)).foregroundStyle(DS.Palette.secondaryText)
            }
            label(item.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: L("、", ", ")))
        }
    }

    private func label(_ text: some StringProtocol) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).lineLimit(2)
            Text(details).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
        }
    }

    private func thumbnail(_ url: URL) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.thumbnail, style: .continuous)
        return Thumbnail(url: url, size: DS.Size.thumbnail)
            .frame(width: DS.Size.thumbnail.width, height: DS.Size.thumbnail.height)
            .background(DS.Palette.field)
            .clipShape(shape)
            .overlay(shape.strokeBorder(DS.Palette.line))
    }

    private var details: String {
        var parts = [item.sourceName].compactMap { $0 }
        if let width = item.width, let height = item.height { parts.append("\(width) × \(height)") }
        parts.append(DateLabel.ago(item.copiedAt, now: now))
        return parts.joined(separator: " · ")
    }
}
