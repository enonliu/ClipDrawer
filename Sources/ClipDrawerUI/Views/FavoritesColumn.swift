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
            ColumnHeader(title: "收藏", count: model.favorites.count) {
                ExpandingSearch(prompt: "搜索收藏", text: $query)
            }
            .padding(.leading, 20).padding(.trailing, DS.Space.m)
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 2) { ForEach(texts) { row($0) } }
                            .padding(.leading, 10).padding(.trailing, DS.Space.m)
                        if texts.isEmpty { hint("文字") }
                    }
                    .frame(height: geometry.size.height * 0.5)
                    DS.Palette.line.frame(height: 1).padding(.horizontal, 20)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10, alignment: .top)], spacing: 10) {
                            ForEach(images) { tile($0) }
                        }
                        .padding(.horizontal, 20).padding(.vertical, DS.Space.m)
                        if images.isEmpty { hint("图片") }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onChange(of: drawer.openings) { query = ""; renaming = nil }
    }

    private func hint(_ kind: String) -> some View {
        EmptyHint(text: query.isEmpty ? "在历史里点星标，\(kind)会放到这里" : "没有找到")
    }

    private func removeButton(_ favorite: Favorite) -> some View {
        ActionCluster {
            IconButton("star.fill", help: "取消收藏", tint: DS.Palette.amber, size: 24) {
                withAnimation(DS.Motion.resolve(DS.Motion.land, reduceMotion: reduceMotion)) { model.delete(favorite) }
            }
        }
    }

    private func row(_ favorite: Favorite) -> some View {
        HoverRow(minHeight: DS.Size.favoriteRow) { hovering in
            HStack(spacing: DS.Space.m) {
                if renaming == favorite.id {
                    nameField(favorite).frame(width: 120)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(DS.Typeface.bodyStrong).lineLimit(1)
                        .frame(width: 84, alignment: .leading)
                }
                Text((favorite.text ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").prefix(400))
                    .foregroundStyle(favorite.name.isEmpty ? DS.Palette.text : DS.Palette.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .overlay(alignment: .trailing) {
                if hovering && renaming != favorite.id { removeButton(favorite).padding(.trailing, 6) }
            }
        }
        .transition(.scale(scale: 0.97).combined(with: .opacity))
        .modifier(FavoriteActions(model: model, favorite: favorite, renaming: $renaming))
    }

    private func tile(_ favorite: Favorite) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return HoverRow(minHeight: 0, radius: 10) { hovering in
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .aspectRatio(3 / 2, contentMode: .fit)
                    .overlay { Thumbnail(url: model.imageURL(favorite), size: CGSize(width: 160, height: 107)) }
                    .background(DS.Palette.field)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(DS.Palette.line))
                    .overlay(alignment: .topTrailing) {
                        if hovering && renaming != favorite.id { removeButton(favorite).padding(5) }
                    }
                if renaming == favorite.id {
                    nameField(favorite)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(.system(size: 12)).lineLimit(1).padding(.bottom, 3)
                }
            }
        }
        .transition(.scale(scale: 0.97).combined(with: .opacity))
        .modifier(FavoriteActions(model: model, favorite: favorite, renaming: $renaming))
    }

    private func nameField(_ favorite: Favorite) -> some View {
        InlineField(text: favorite.name, prompt: "名称") { name in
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
            .onTapGesture { if renaming != favorite.id { model.copy(favorite) } }
            .accessibilityAction(named: "复制") { model.copy(favorite) }
            .onDrag { model.drag(favorite) }
            .onDrop(of: [.clipDrawerItem], isTargeted: nil) { _ in
                guard let id = model.dragged, model.favorites.contains(where: { $0.id == id }) else { return false }
                model.moveFavorite(id, onto: favorite.id)
                return true
            }
            .contextMenu {
                Button("复制") { model.copy(favorite) }
                Button("重命名") { renaming = favorite.id }
                Divider()
                Button("取消收藏", role: .destructive) { model.delete(favorite) }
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
