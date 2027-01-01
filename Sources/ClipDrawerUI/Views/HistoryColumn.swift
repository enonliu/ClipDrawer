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
        let now = Date(), items = items, isPicking = drawer.picks.isOn
        let places = Dictionary(uniqueKeysWithValues: drawer.picks.ids.enumerated().map { ($1, $0 + 1) })
        return VStack(spacing: 0) {
            ColumnHeader(title: L("剪贴板历史", "Clipboard"), count: isWide ? nil : model.history.count) {
                if isWide, !isSearching { CategoryBar(category: $category).fixedSize() }
                ExpandingSearch(prompt: category.map { L("在\($0.title)里搜索", "Search \($0.title.lowercased())") } ?? L("搜索历史", "Search history"),
                                text: $query, isOpen: $isSearching)
                Menu {
                    Button(L("选择多项", "Select Several")) { animate { drawer.picks.begin() } }.disabled(model.history.isEmpty || isPicking)
                    Divider()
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
                        SeparatedRows(items: items, leading: DS.Space.rowInset + DS.Size.appIcon + DS.Space.m) { item in
                            HistoryRow(model: model, item: item, now: now, isPicking: isPicking, place: places[item.id],
                                       pick: { flags in pick(item, flags) }, dragPicked: dragPicked)
                        }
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
            if isPicking {
                PickBar(count: drawer.picks.ids.count) { animate { drawer.picks.end() } }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Deleted, or dropped off the end of the history.
        .onChange(of: model.history.map(\.id)) { drawer.picks.keep(only: model.history.map(\.id)) }
        .background { GroupLight(color: category?.color ?? DS.Palette.all, x: width / 2, width: min(800, width)).opacity(category == nil ? 0 : 1) }
        .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: category)
    }

    private func animate(_ action: () -> Void) {
        withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), action)
    }

    private func pick(_ item: ClipItem, _ flags: NSEvent.ModifierFlags) {
        guard model.canDrag(item) else { return }
        animate {
            if flags.contains(.shift) {
                drawer.picks.extend(to: item.id, in: items.filter(model.canDrag).map(\.id))
            } else {
                drawer.picks.toggle(item.id)
            }
        }
    }

    private func dragPicked(from view: NSView, with event: NSEvent) {
        let picked = drawer.picks.ids.compactMap { id in model.history.first { $0.id == id } }
        let hasBegun = DragTogether.begin(picked, model: model, from: view, with: event) { [drawer] wasTaken in
            // Not taken, they are still picked for another try.
            if wasTaken { drawer.picks.end() }
        }
        if !hasBegun { model.errorMessage = L("找不到选中内容的文件。", "The files of what you selected are missing.") }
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

/// Says how many entries are picked and what to do with them.
private struct PickBar: View {
    let count: Int
    let end: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            ViewThatFits(in: .horizontal) {
                Text(count == 0 ? L("点选要一起拖出的内容", "Click what to drag out together")
                     : L("已选 \(count) 项，按住任意一项拖出", "\(count) selected. Drag any of them out"))
                Text(L("已选 \(count) 项", "\(count) selected"))
            }
            .font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText).lineLimit(1).contentTransition(.numericText())
            Spacer(minLength: 0)
            IconButton("xmark", help: L("结束选择（Esc）", "Stop Selecting (Esc)"), action: end)
        }
        .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.pane)
        .frame(height: DS.Size.toolbar)
        .overlay(alignment: .top) { DS.Palette.separator.frame(height: 1).padding(.horizontal, DS.Space.pane) }
    }
}

/// Where an entry stands among those that are picked.
private struct PickMark: View {
    let place: Int?

    var body: some View {
        ZStack {
            Circle().strokeBorder(DS.Palette.faintText, lineWidth: 1.5).opacity(place == nil ? 1 : 0)
            if let place {
                Text(place, format: .number).font(DS.Typeface.section.monospacedDigit()).foregroundStyle(DS.Palette.onAccent)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 2)
                    .frame(width: 20, height: 20).background(DS.Palette.accent, in: Circle())
            }
        }
        .frame(width: 20, height: 20).frame(width: DS.Size.iconButton)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(place.map { L("已选，第 \($0) 项", "Selected, number \($0)") } ?? L("未选", "Not selected"))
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
    /// While entries are picked to be dragged out together, a click picks.
    let isPicking: Bool
    /// Where it stands among the picked ones.
    let place: Int?
    let pick: (NSEvent.ModifierFlags) -> Void
    let dragPicked: (NSView, NSEvent) -> Void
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
                if isPicking {
                    if model.canDrag(item) { PickMark(place: place) }
                } else if model.isFavorite(item) {
                    // Right where the button to change it appears.
                    Image(systemName: "star.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(DS.Palette.amber)
                        .frame(width: DS.Size.iconButton).opacity(hovering ? 0 : 1)
                        .accessibilityLabel(L("已收藏", "In Favorites"))
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.rowPadding)
            .rowActions(isShown: hovering && !isPicking, trailing: DS.Space.rowInset) {
                if model.canDrag(item) { IconButton("circle", help: L("选择，可以多选后一起拖出", "Select, to drag several out together")) { pick([]) } }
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
        .background(place == nil ? .clear : DS.Palette.hover, in: RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous))
        .opacity(isPicking && !model.canDrag(item) ? 0.4 : 1)
        .sweep(copies)
        .onTapGesture {
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            if isPicking || !flags.isDisjoint(with: [.command, .shift]) { pick(flags); return }
            // Seen while the drawer leaves, which does not wait for it.
            copies += 1
            model.copy(item, plain: NSEvent.isOptionClick)
        }
        .modifier(DragOut(isOn: model.canDrag(item)) { model.drag(item) })
        .overlay { if place != nil { PickHandle(click: pick, drag: dragPicked).accessibilityHidden(true) } }
        .accessibilityAction(named: L("复制", "Copy")) { model.copy(item) }
        .accessibilityAction(named: place == nil ? L("选择", "Select") : L("取消选择", "Deselect")) { pick([]) }
        .contextMenu {
            if model.canDrag(item) {
                Button(place == nil ? L("选择（⌘ 点击）", "Select (⌘-Click)") : L("取消选择（⌘ 点击）", "Deselect (⌘-Click)")) { pick([]) }
                Divider()
            }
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
