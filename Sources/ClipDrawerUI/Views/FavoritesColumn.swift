import ClipDrawerCore
import SwiftUI

/// Which favorites are listed, by their tags.
enum TagFilter: Hashable {
    case all, untagged
    case tag(UUID)
}

/// What the lists move for.
private struct Shown: Equatable {
    let kind: Favorite.Kind?
    let filter: TagFilter
}

struct FavoritesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    let width: CGFloat
    @State private var query = ""
    @State private var isSearching = false
    /// Nil shows texts and images next to each other.
    @State private var kind: Favorite.Kind?
    @State private var chosenFilter = TagFilter.all
    @State private var renaming: UUID?
    /// The favorite whose tags are being chosen.
    @State private var tagging: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The choice of texts or images stands next to the title where there is room, and below it otherwise.
    private var isWide: Bool { width >= 500 }
    /// Texts and images each get the full height where both fit side by side.
    private var isSideBySide: Bool { width >= 600 }

    /// Shows everything once the chosen tag has been deleted, or everything has a tag.
    private func filter(_ tags: [UUID: [FavoriteTag]]) -> TagFilter {
        switch chosenFilter {
        case .all: return .all
        case .untagged: return !model.tags.isEmpty && model.favorites.contains { tags[$0.id] == nil } ? .untagged : .all
        case .tag(let id): return model.tags.contains { $0.id == id } ? chosenFilter : .all
        }
    }

    private func matches(_ favorite: Favorite, _ query: String, _ tags: [FavoriteTag]) -> Bool {
        query.isEmpty || favorite.name.localizedCaseInsensitiveContains(query)
            || (favorite.text ?? "").localizedCaseInsensitiveContains(query)
            || tags.contains { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private func matches(_ filter: TagFilter, _ tags: [FavoriteTag]) -> Bool {
        switch filter {
        case .all: return true
        case .untagged: return tags.isEmpty
        case .tag(let id): return tags.contains { $0.id == id }
        }
    }

    var body: some View {
        let tags = model.tagsByFavorite, filter = filter(tags)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = model.favorites.filter { matches(filter, tags[$0.id] ?? []) && matches($0, q, tags[$0.id] ?? []) }
        let texts = items.filter { $0.kind == .text }, images = items.filter { $0.kind == .image }
        VStack(spacing: 0) {
            ColumnHeader(title: L("收藏", "Favorites"), count: isWide ? nil : model.favorites.count) {
                if isWide, !isSearching { kindBar.fixedSize() }
                ExpandingSearch(prompt: L("搜索收藏", "Search favorites"), text: $query, isOpen: $isSearching)
                TagManagerButton(model: model)
            }
            .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
            .background(alignment: .leading) { Color.clear.frame(width: 40, height: 20).padding(.leading, DS.Space.pane).lightTarget(.favorites) }
            if !isWide { kindBar.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, DS.Space.list).padding(.bottom, DS.Space.xs) }
            if !model.tags.isEmpty {
                TagBar(model: model, listed: model.favorites.filter { kind == nil || $0.kind == kind }, tags: tags,
                       selection: Binding { filter } set: { chosenFilter = $0 })
                    .padding(.horizontal, DS.Space.list)
            }
            lists(texts, images, tags, filter)
                .scrollIndicators(.never)
                .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: Shown(kind: kind, filter: filter))
                .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: model.favorites.count)
        }
        .onChange(of: drawer.openings) {
            query = ""
            isSearching = false
            kind = nil
            chosenFilter = .all
            renaming = nil
            tagging = nil
        }
    }

    private var kindBar: some View {
        ChoiceRow(chosen: kind) {
            kindChip(L("全部", "All"), L("显示文字和图片", "Show texts and images"), nil)
            kindChip(L("文字", "Text"), L("只看文字", "Show only text"), .text)
            kindChip(L("图片", "Images"), L("只看图片", "Show only images"), .image)
        }
        .environment(\.choiceTint, kind == .text ? DS.Palette.today : kind == .image ? DS.Palette.waiting : DS.Palette.all)
    }

    private func kindChip(_ title: String, _ label: String, _ value: Favorite.Kind?) -> some View {
        let count = model.favorites.filter { value == nil || $0.kind == value }.count
        // A second click shows both again.
        return FilterChip(title: title, count: count, label: label, isOn: kind == value) { kind = kind == value ? nil : value }
    }

    /// What there is none of takes no room.
    @ViewBuilder private func lists(_ texts: [Favorite], _ images: [Favorite], _ tags: [UUID: [FavoriteTag]], _ filter: TagFilter) -> some View {
        let showsTexts = kind != .image && !texts.isEmpty, showsImages = kind != .text && !images.isEmpty
        if showsTexts && showsImages {
            if isSideBySide {
                HStack(alignment: .top, spacing: 0) {
                    textList(texts, tags, filter)
                    imageGrid(images, tags, filter)
                }
            } else {
                VStack(spacing: 0) {
                    textList(texts, tags, filter)
                    imageGrid(images, tags, filter)
                }
            }
        } else if showsTexts {
            textList(texts, tags, filter)
        } else if showsImages {
            imageGrid(images, tags, filter)
        } else {
            if query.isEmpty, filter == .all {
                EmptyPicture(picture: .star, color: DS.Palette.amber, title: L("还没有收藏", "No favorites yet"), detail: emptyText(filter))
            } else {
                EmptyHint(text: emptyText(filter)).frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func emptyText(_ filter: TagFilter) -> String {
        if !query.isEmpty { return L("没有找到", "Nothing found") }
        if filter != .all { return L("这里还没有收藏", "No favorites here yet") }
        return L("在历史里点星标，文字和图片会放到这里", "Star texts and images in the history to keep them here")
    }

    /// The tag that everything in the list has says nothing more on every entry.
    private func shown(_ tags: [FavoriteTag]?, _ filter: TagFilter) -> [FavoriteTag] {
        (tags ?? []).filter { filter != .tag($0.id) }
    }

    private func textList(_ texts: [Favorite], _ tags: [UUID: [FavoriteTag]], _ filter: TagFilter) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                SeparatedRows(items: texts) { row($0, shown(tags[$0.id], filter)) }
            }
            .padding(.horizontal, DS.Space.list).padding(.top, DS.Space.s).padding(.bottom, DS.Space.pane)
        }
        .fadesOut(top: DS.Space.s)
    }

    private func imageGrid(_ images: [Favorite], _ tags: [UUID: [FavoriteTag]], _ filter: TagFilter) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: DS.Space.m, alignment: .top)], spacing: DS.Space.l) {
                ForEach(images) { tile($0, shown(tags[$0.id], filter)) }
            }
            .padding(.horizontal, DS.Space.pane).padding(.top, DS.Space.m).padding(.bottom, DS.Space.pane)
        }
        .fadesOut(top: DS.Space.s)
    }

    @ViewBuilder private func actions(_ favorite: Favorite) -> some View {
        IconButton("tag", help: L("标签", "Tags"), size: 24) { tagging = favorite.id }
        IconButton("star.fill", help: L("取消收藏", "Remove from Favorites"), tint: DS.Palette.amber, size: 24) {
            withAnimation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion)) { model.delete(favorite) }
        }
    }

    private func row(_ favorite: Favorite, _ tags: [FavoriteTag]) -> some View {
        HoverRow(minHeight: DS.Size.favoriteRow) { hovering in
            VStack(alignment: .leading, spacing: 0) {
                Text((favorite.text ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").prefix(400))
                    .font(DS.Typeface.entry).lineLimit(2)
                if renaming == favorite.id {
                    nameField(favorite).frame(maxWidth: 200).padding(.top, DS.Space.line)
                } else if !favorite.name.isEmpty || !tags.isEmpty {
                    HStack(spacing: DS.Space.s) {
                        if !favorite.name.isEmpty {
                            Text(favorite.name).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
                        }
                        if !tags.isEmpty { TagLine(tags: tags) }
                    }
                    .padding(.top, tags.isEmpty ? DS.Space.line : DS.Space.tags)
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.rowPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .rowActions(isShown: hovering && renaming != favorite.id) { actions(favorite) }
        }
        .modifier(FavoriteActions(model: model, tags: model.tags, favorite: favorite, renaming: $renaming, tagging: $tagging))
    }

    private func tile(_ favorite: Favorite, _ tags: [FavoriteTag]) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous)
        return HoverRow(minHeight: 0, radius: DS.Radius.row) { hovering in
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay { picture(favorite) }
                    .background(DS.Palette.field)
                    .clipShape(shape)
                    .overlay(alignment: .topTrailing) {
                        if hovering && renaming != favorite.id { ActionCluster(isOnPicture: true) { actions(favorite) }.padding(DS.Space.xs) }
                    }
                    .peek(model.imageURL(favorite), radius: DS.Radius.row)
                if renaming == favorite.id {
                    nameField(favorite).padding(.top, DS.Space.line)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
                        .padding(.top, DS.Space.line)
                }
                if !tags.isEmpty { TagLine(tags: tags).padding(.top, DS.Space.tags) }
            }
            .padding(.bottom, favorite.name.isEmpty && tags.isEmpty && renaming != favorite.id ? 0 : DS.Space.xs)
        }
        .transition(.intoFocus())
        .modifier(FavoriteActions(model: model, tags: model.tags, favorite: favorite, renaming: $renaming, tagging: $tagging))
    }

    /// All of it, because the middle of a screenshot alone is hard to recognize.
    @ViewBuilder private func picture(_ favorite: Favorite) -> some View {
        let most = CGSize(width: 240, height: 180)
        if let width = favorite.width, let height = favorite.height, width > 0, height > 0 {
            let scale = min(most.width / CGFloat(width), most.height / CGFloat(height), 1)
            let size = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
            Thumbnail(url: model.imageURL(favorite), size: size, showsAll: true)
                .frame(maxWidth: size.width, maxHeight: size.height)
        } else {
            Thumbnail(url: model.imageURL(favorite), size: most)
        }
    }

    private func nameField(_ favorite: Favorite) -> some View {
        InlineField(text: favorite.name, prompt: L("名称", "Name")) { name in
            if let name { model.rename(favorite, to: name) }
            renaming = nil
        }
    }
}

private struct FavoriteActions: ViewModifier {
    let model: AppModel
    /// Every tag there is. Handed over, so that the menu follows when one changes.
    let tags: [FavoriteTag]
    let favorite: Favorite
    @Binding var renaming: UUID?
    @Binding var tagging: UUID?
    @State private var copies = 0

    func body(content: Content) -> some View {
        content
            .sweep(copies)
            .onTapGesture {
                guard renaming != favorite.id else { return }
                copies += 1
                model.copy(favorite, plain: NSEvent.isOptionClick)
            }
            .accessibilityAction(named: L("复制", "Copy")) { model.copy(favorite) }
            .onDrag { model.drag(favorite) }
            .onDrop(of: [.clipDrawerItem], isTargeted: nil) { _ in
                guard let id = model.dragged, model.favorites.contains(where: { $0.id == id }) else { return false }
                model.moveFavorite(id, onto: favorite.id)
                return true
            }
            .popover(isPresented: Binding { tagging == favorite.id } set: { if !$0, tagging == favorite.id { tagging = nil } }) {
                TagPicker(model: model, favorite: favorite)
            }
            .contextMenu {
                Button(L("复制", "Copy")) { model.copy(favorite) }
                if favorite.kind == .text { Button(L("复制为纯文本（⌥ 点击）", "Copy as Plain Text (⌥-Click)")) { model.copy(favorite, plain: true) } }
                Button(L("重命名", "Rename")) { renaming = favorite.id }
                Menu(L("标签", "Tags")) {
                    ForEach(tags) { tag in
                        Toggle(tag.name, isOn: Binding { tag.favorites.contains(favorite.id) } set: { model.setTag(tag, on: favorite, $0) })
                    }
                    if !tags.isEmpty { Divider() }
                    Button(L("新建标签…", "New Tag…")) { tagging = favorite.id }
                }
                Divider()
                Button(L("取消收藏", "Remove from Favorites"), role: .destructive) { model.delete(favorite) }
            }
    }
}

/// A text field for editing one value in place. Returns nil when cancelled.
struct InlineField: View {
    @State var text: String
    let prompt: String
    /// Takes the place of the text it changes, without moving it.
    var isPlain = false
    let finish: (String?) -> Void
    @FocusState private var focused: Bool
    @State private var finished = false
    @State private var id = UUID()

    var body: some View {
        field.focused($focused)
            .onAppear {
                // Focus only moves once the field is in the window.
                DispatchQueue.main.async { focused = true }
                InlineEditing.begin(id) { end(nil) }
            }
            .onDisappear { InlineEditing.end(id) }
            .onSubmit { end(text) }
            .onChange(of: focused) { if !focused { end(text) } }
    }

    @ViewBuilder private var field: some View {
        let field = TextField(prompt, text: $text)
        if isPlain {
            field.textFieldStyle(.plain)
                .background { RoundedRectangle(cornerRadius: DS.Space.s, style: .continuous).fill(DS.Palette.field).padding(-DS.Space.xs) }
        } else {
            field.textFieldStyle(.roundedBorder)
        }
    }

    private func end(_ value: String?) {
        guard !finished else { return }
        finished = true
        InlineEditing.end(id)
        finish(value)
    }
}
