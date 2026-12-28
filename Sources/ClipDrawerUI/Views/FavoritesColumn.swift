import ClipDrawerCore
import SwiftUI

struct FavoritesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query = ""
    @State private var renaming: UUID?
    /// The favorite whose tags are being chosen.
    @State private var tagging: UUID?
    @State private var selectedTag: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Nil shows everything, also once the chosen tag has been deleted.
    private var filter: FavoriteTag? { model.tags.first { $0.id == selectedTag } }

    private func items(_ tags: [UUID: [FavoriteTag]]) -> [Favorite] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines), filter = filter
        return model.favorites.filter { favorite in
            if let filter, !filter.favorites.contains(favorite.id) { return false }
            return q.isEmpty || favorite.name.localizedCaseInsensitiveContains(q)
                || (favorite.text ?? "").localizedCaseInsensitiveContains(q)
                || (tags[favorite.id] ?? []).contains { $0.name.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        let tags = model.tagsByFavorite, items = items(tags)
        let texts = items.filter { $0.kind == .text }, images = items.filter { $0.kind == .image }
        VStack(spacing: 0) {
            ColumnHeader(title: L("收藏", "Favorites"), count: model.favorites.count) {
                ExpandingSearch(prompt: L("搜索收藏", "Search favorites"), text: $query)
                TagManagerButton(model: model)
            }
            .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
            if !model.tags.isEmpty {
                TagBar(model: model, selection: $selectedTag).padding(.horizontal, DS.Space.m).padding(.bottom, DS.Space.s)
            }
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 0) { ForEach(texts) { row($0, tags[$0.id] ?? []).separated(isLast: $0.id == texts.last?.id) } }
                            .padding(.horizontal, DS.Space.m)
                        if texts.isEmpty { hint(L("文字", "texts")) }
                    }
                    .fadesOut()
                    .frame(height: geometry.size.height * 0.5)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: DS.Space.m, alignment: .top)], spacing: DS.Space.m) {
                            ForEach(images) { tile($0, tags[$0.id] ?? []) }
                        }
                        .padding(.horizontal, DS.Space.pane).padding(.vertical, DS.Space.m)
                        if images.isEmpty { hint(L("图片", "images")) }
                    }
                    .fadesOut()
                }
                .scrollIndicators(.never)
            }
        }
        .onChange(of: drawer.openings) { query = ""; renaming = nil; tagging = nil; selectedTag = nil }
    }

    private func hint(_ kind: String) -> some View {
        EmptyHint(text: query.isEmpty && filter != nil ? L("这个标签下还没有\(kind)", "No \(kind) with this tag yet")
            : query.isEmpty ? L("在历史里点星标，\(kind)会放到这里", "Star \(kind) in the history to keep them here") : L("没有找到", "Nothing found"))
    }

    private func actions(_ favorite: Favorite) -> some View {
        ActionCluster {
            IconButton("tag", help: L("标签", "Tags"), size: 24) { tagging = favorite.id }
            IconButton("star.fill", help: L("取消收藏", "Remove from Favorites"), tint: DS.Palette.amber, size: 24) {
                withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion)) { model.delete(favorite) }
            }
        }
    }

    private func row(_ favorite: Favorite, _ tags: [FavoriteTag]) -> some View {
        HoverRow(minHeight: DS.Size.favoriteRow) { hovering in
            VStack(alignment: .leading, spacing: 3) {
                Text((favorite.text ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").prefix(400))
                    .font(DS.Typeface.entry).lineLimit(1)
                if renaming == favorite.id {
                    nameField(favorite).frame(maxWidth: 200)
                } else if !favorite.name.isEmpty || !tags.isEmpty {
                    HStack(spacing: DS.Space.s) {
                        if !favorite.name.isEmpty {
                            Text(favorite.name).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
                        }
                        if !tags.isEmpty { TagLine(tags: tags) }
                    }
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                if hovering && renaming != favorite.id { actions(favorite).padding(.trailing, 6) }
            }
        }
        .transition(.scale(scale: 0.97).combined(with: .opacity))
        .modifier(FavoriteActions(model: model, tags: model.tags, favorite: favorite, renaming: $renaming, tagging: $tagging))
    }

    private func tile(_ favorite: Favorite, _ tags: [FavoriteTag]) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.picture, style: .continuous)
        return HoverRow(minHeight: 0, radius: DS.Radius.picture) { hovering in
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay { Thumbnail(url: model.imageURL(favorite), size: CGSize(width: 176, height: 132)) }
                    .background(DS.Palette.field)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(DS.Palette.line))
                    .overlay(alignment: .topTrailing) {
                        if hovering && renaming != favorite.id { actions(favorite).padding(5) }
                    }
                if renaming == favorite.id {
                    nameField(favorite)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1).padding(.bottom, tags.isEmpty ? 3 : 0)
                }
                if !tags.isEmpty { TagLine(tags: tags).padding(.bottom, 3) }
            }
        }
        .transition(.scale(scale: 0.97).combined(with: .opacity))
        .modifier(FavoriteActions(model: model, tags: model.tags, favorite: favorite, renaming: $renaming, tagging: $tagging))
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

    func body(content: Content) -> some View {
        content
            .onTapGesture { if renaming != favorite.id { model.copy(favorite, plain: NSEvent.isOptionClick) } }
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
    let finish: (String?) -> Void
    @FocusState private var focused: Bool
    @State private var finished = false
    @State private var id = UUID()

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onAppear {
                // Focus only moves once the field is in the window.
                DispatchQueue.main.async { focused = true }
                InlineEditing.begin(id) { end(nil) }
            }
            .onDisappear { InlineEditing.end(id) }
            .onSubmit { end(text) }
            .onChange(of: focused) { if !focused { end(text) } }
    }

    private func end(_ value: String?) {
        guard !finished else { return }
        finished = true
        InlineEditing.end(id)
        finish(value)
    }
}
