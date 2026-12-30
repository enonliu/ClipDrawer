import ClipDrawerCore
import SwiftUI

struct HistoryColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    let width: CGFloat
    @State private var query = ""
    @State private var isSearching = false
    @State private var category: ClipCategory?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var items: [ClipItem] { model.history(matching: query, in: category) }

    var body: some View {
        if let session = model.textEdit {
            TextEditView(model: model, session: session).id(ObjectIdentifier(session))
        } else {
            list
        }
    }

    /// The kinds stand next to the title where there is room, and below it otherwise.
    private var isWide: Bool { width >= 540 }

    private var list: some View {
        let now = Date(), items = items
        return VStack(spacing: 0) {
            ColumnHeader(title: L("剪贴板历史", "Clipboard"), count: isWide ? nil : model.history.count) {
                if isWide, !isSearching { CategoryBar(category: $category).fixedSize() }
                ExpandingSearch(prompt: category.map { L("在\($0.title)里搜索", "Search \($0.title.lowercased())") } ?? L("搜索历史", "Search history"),
                                text: $query, isOpen: $isSearching)
                Menu {
                    Menu(L("清空历史", "Clear History")) { Button(L("确认清空（收藏不受影响）", "Clear Now (Favorites Stay)"), role: .destructive) { model.clearHistory() } }
                        .disabled(model.history.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip(L("更多", "More")).accessibilityLabel(L("更多", "More"))
            }
            .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
            if !isWide {
                CategoryBar(category: $category).padding(.horizontal, DS.Space.list).padding(.bottom, DS.Space.s)
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        SeparatedRows(items: items, leading: DS.Space.rowInset + DS.Size.appIcon + DS.Space.m) { HistoryRow(model: model, item: $0, now: now) }
                    }
                    .padding(.horizontal, DS.Space.list).padding(.bottom, DS.Space.pane)
                    .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: category)
                    .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: items.first?.id)
                }
                .scrollIndicators(.never)
                .fadesOut()
                .overlay { if items.isEmpty { nothing } }
                .onChange(of: drawer.openings) {
                    query = ""
                    isSearching = false
                    category = nil
                    if let first = model.history.first { scroll.scrollTo(first.id, anchor: .top) }
                }
                .onChange(of: category) {
                    if let first = self.items.first { scroll.scrollTo(first.id, anchor: .top) }
                }
            }
        }
        .background { GroupLight(color: category?.color ?? DS.Palette.all, x: width / 2, width: min(800, width)).opacity(category == nil ? 0 : 1) }
        .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: category)
    }

    @ViewBuilder private var nothing: some View {
        if !query.isEmpty {
            EmptyHint(text: L("没有找到", "Nothing found")).frame(maxHeight: .infinity, alignment: .top)
        } else if model.history.isEmpty {
            EmptyPicture(picture: .copy, title: L("还没有复制过内容", "Nothing copied yet"), detail: L("复制过的内容会出现在这里", "What you copy shows up here"))
        } else {
            EmptyPicture(picture: .copy, color: category?.color ?? DS.Palette.all, title: L("还没有这一类内容", "Nothing of this kind yet"))
        }
    }
}

/// Narrows the history down to one kind of entry.
private struct CategoryBar: View {
    @Binding var category: ClipCategory?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips
            ScrollView(.horizontal) { chips }.scrollIndicators(.never).fadesOutSideways()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chips: some View {
        ChoiceRow(chosen: category) {
            chip(L("全部", "All"), L("显示全部", "Show everything"), isOn: category == nil) { category = nil }
            ForEach(ClipCategory.allCases, id: \.self) { kind in
                // A second click shows everything again.
                chip(kind.title, kind.label, isOn: category == kind) { category = category == kind ? nil : kind }
            }
        }
        .environment(\.choiceTint, category?.color ?? DS.Palette.all)
        .fixedSize()
    }

    private func chip(_ title: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { PillLabel(isSelected: isOn) { Text(title) } }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel(label).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private extension ClipCategory {
    var color: Color {
        switch self {
        case .text: return DS.Palette.today
        case .links: return DS.Palette.inbox
        case .images: return DS.Palette.waiting
        case .files: return DS.Palette.all
        case .colors: return DS.Palette.later
        }
    }

    var title: String {
        switch self {
        case .text: return L("文字", "Text")
        case .links: return L("链接", "Links")
        case .images: return L("图片", "Images")
        case .files: return L("文件", "Files")
        case .colors: return L("颜色", "Colors")
        }
    }

    var label: String {
        switch self {
        case .text: return L("只看文字", "Show only text")
        case .links: return L("只看链接", "Show only links")
        case .images: return L("只看图片", "Show only images")
        case .files: return L("只看文件", "Show only files")
        case .colors: return L("只看颜色", "Show only colors")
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
    @State private var copies = 0
    @Environment(\.lights) private var lights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HoverRow(minHeight: DS.Size.historyRow) { hovering in
            HStack(spacing: DS.Space.m) {
                AppIcon(bundleID: item.sourceBundleID)
                preview
                VStack(alignment: .leading, spacing: DS.Space.line) {
                    Text(title).font(DS.Typeface.entry).lineLimit(2)
                    Text(details).font(DS.Typeface.caption).foregroundStyle(DS.Palette.faintText).lineLimit(1)
                }
                Spacer(minLength: 0)
                if model.isFavorite(item) {
                    // Right where the button to change it appears.
                    Image(systemName: "star.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(DS.Palette.amber)
                        .frame(width: DS.Size.iconButton).opacity(hovering ? 0 : 1)
                        .accessibilityLabel(L("已收藏", "In Favorites"))
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.rowPadding)
            .rowActions(isShown: hovering, trailing: DS.Space.rowInset) {
                if item.kind == .text {
                    IconButton("pencil", help: L("编辑", "Edit")) { model.edit(item) }
                    IconButton("checkmark.circle", help: L("转为待办", "Make a To-Do")) { makeTodo() }
                }
                if model.imageURL(item) != nil {
                    IconButton("pencil.tip.crop.circle", help: L("标注", "Annotate")) { model.annotate(item) }
                    IconButton("rectangle.3.group", help: L("放进拼图", "Add to Canvas")) { model.combine(item) }
                }
                IconButton("trash", help: L("删除", "Delete")) { animate { model.delete(item) } }
                if model.canFavorite(item) {
                    let isStarred = model.isFavorite(item)
                    IconButton(isStarred ? "star.fill" : "star",
                               help: isStarred ? L("取消收藏", "Remove from Favorites") : L("收藏", "Add to Favorites"),
                               tint: DS.Palette.amber) { toggleFavorite() }
                }
            }
        }
        .sweep(copies)
        .onTapGesture {
            // Seen while the drawer leaves, which does not wait for it.
            copies += 1
            model.copy(item, plain: NSEvent.isOptionClick)
        }
        .modifier(DragOut(isOn: model.canDrag(item)) { model.drag(item) })
        .accessibilityAction(named: L("复制", "Copy")) { model.copy(item) }
        .contextMenu {
            Button(L("复制", "Copy")) { model.copy(item) }
            if item.kind == .text { Button(L("复制为纯文本（⌥ 点击）", "Copy as Plain Text (⌥-Click)")) { model.copy(item, plain: true) } }
            if model.canFavorite(item) {
                Button(model.isFavorite(item) ? L("取消收藏", "Remove from Favorites") : L("收藏", "Add to Favorites")) { toggleFavorite() }
            }
            if item.kind == .text { Button(L("编辑", "Edit")) { model.edit(item) } }
            if model.imageURL(item) != nil {
                Button(L("标注", "Annotate")) { model.annotate(item) }
                Button(L("放进拼图", "Add to Canvas")) { model.combine(item) }
            }
            if item.kind == .text { Button(L("转为待办", "Make a To-Do")) { makeTodo() } }
            Divider()
            Button(L("删除", "Delete"), role: .destructive) { animate { model.delete(item) } }
        }
    }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), action)
    }

    private func toggleFavorite() {
        if !model.isFavorite(item) { lights?.fly(to: .favorites, color: DS.Palette.amber) }
        animate { model.toggleFavorite(item) }
    }

    private func makeTodo() {
        lights?.fly(to: .focusTab, color: DS.Palette.inbox)
        animate { model.addTodo(from: item) }
    }

    /// What the entry looks like, where words do not tell.
    @ViewBuilder private var preview: some View {
        if let picture = model.imageURL(item) {
            let shape = RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
            Thumbnail(url: picture, size: DS.Size.picture)
                .frame(width: DS.Size.picture.width, height: DS.Size.picture.height)
                .background(DS.Palette.field).clipShape(shape).overlay(shape.strokeBorder(DS.Palette.line))
                .peek(picture, radius: DS.Radius.control)
        } else if let color = item.color {
            let shape = RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
            shape.fill(Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                .overlay(shape.strokeBorder(DS.Palette.line)).frame(width: 32, height: 32).accessibilityHidden(true)
        } else if item.kind == .files {
            Image(systemName: item.paths.count > 1 ? "doc.on.doc" : "doc")
                .font(.system(size: 17)).foregroundStyle(DS.Palette.secondaryText).accessibilityHidden(true)
        }
    }

    private var title: String {
        switch item.kind {
        case .text:
            // An empty line in between would take the place of a line that says something.
            return (item.text ?? "").drop(while: \.isWhitespace).prefix(400).split(whereSeparator: \.isNewline)
                .filter { !$0.allSatisfy(\.isWhitespace) }.joined(separator: "\n")
        case .image: return L("图片", "Image")
        case .files: return item.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: L("、", ", "))
        }
    }

    private var details: String {
        var parts = [item.sourceName].compactMap { $0 }
        if let width = item.width, let height = item.height { parts.append("\(width) × \(height)") }
        parts.append(DateLabel.ago(item.copiedAt, now: now))
        return parts.joined(separator: " · ")
    }
}
