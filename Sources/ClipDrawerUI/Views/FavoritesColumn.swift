import ClipDrawerCore
import SwiftUI

struct FavoritesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query = ""
    @State private var renaming: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func items(_ kind: Favorite.Kind) -> [Favorite] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.favorites.filter {
            $0.kind == kind && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)
                || ($0.text ?? "").localizedCaseInsensitiveContains(q))
        }
    }

    var body: some View {
        let texts = items(.text), images = items(.image)
        VStack(spacing: 0) {
            ColumnHeader(title: L("收藏", "Favorites"), count: model.favorites.count) {
                ExpandingSearch(prompt: L("搜索收藏", "Search favorites"), text: $query)
            }
            .padding(.leading, DS.Space.pane).padding(.trailing, DS.Space.l)
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 0) { ForEach(texts) { row($0).separated(isLast: $0.id == texts.last?.id) } }
                            .padding(.horizontal, DS.Space.m)
                        if texts.isEmpty { hint(L("文字", "texts")) }
                    }
                    .fadesOut()
                    .frame(height: geometry.size.height * 0.5)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: DS.Space.m, alignment: .top)], spacing: DS.Space.m) {
                            ForEach(images) { tile($0) }
                        }
                        .padding(.horizontal, DS.Space.pane).padding(.vertical, DS.Space.m)
                        if images.isEmpty { hint(L("图片", "images")) }
                    }
                    .fadesOut()
                }
                .scrollIndicators(.never)
            }
        }
        .onChange(of: drawer.openings) { query = ""; renaming = nil }
    }

    private func hint(_ kind: String) -> some View {
        EmptyHint(text: query.isEmpty ? L("在历史里点星标，\(kind)会放到这里", "Star \(kind) in the history to keep them here") : L("没有找到", "Nothing found"))
    }

    private func removeButton(_ favorite: Favorite) -> some View {
        ActionCluster {
            IconButton("star.fill", help: L("取消收藏", "Remove from Favorites"), tint: DS.Palette.amber, size: 24) {
                withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion)) { model.delete(favorite) }
            }
        }
    }

    private func row(_ favorite: Favorite) -> some View {
        HoverRow(minHeight: DS.Size.favoriteRow) { hovering in
            VStack(alignment: .leading, spacing: 3) {
                Text((favorite.text ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").prefix(400))
                    .font(DS.Typeface.entry).lineLimit(1)
                if renaming == favorite.id {
                    nameField(favorite).frame(maxWidth: 200)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1)
                }
            }
            .padding(.horizontal, DS.Space.rowInset).padding(.vertical, DS.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                if hovering && renaming != favorite.id { removeButton(favorite).padding(.trailing, 6) }
            }
        }
        .transition(.scale(scale: 0.97).combined(with: .opacity))
        .modifier(FavoriteActions(model: model, favorite: favorite, renaming: $renaming))
    }

    private func tile(_ favorite: Favorite) -> some View {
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
                        if hovering && renaming != favorite.id { removeButton(favorite).padding(5) }
                    }
                if renaming == favorite.id {
                    nameField(favorite)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).lineLimit(1).padding(.bottom, 3)
                }
            }
        }
        .transition(.scale(scale: 0.97).combined(with: .opacity))
        .modifier(FavoriteActions(model: model, favorite: favorite, renaming: $renaming))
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
    let favorite: Favorite
    @Binding var renaming: UUID?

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
            .contextMenu {
                Button(L("复制", "Copy")) { model.copy(favorite) }
                if favorite.kind == .text { Button(L("复制为纯文本（⌥ 点击）", "Copy as Plain Text (⌥-Click)")) { model.copy(favorite, plain: true) } }
                Button(L("重命名", "Rename")) { renaming = favorite.id }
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
