import ClipDrawerCore
import SwiftUI

struct FavoritesColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query: String?
    @State private var renaming: UUID?

    private func items(_ kind: Favorite.Kind) -> [Favorite] {
        let q = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return model.favorites.filter {
            $0.kind == kind && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)
                || ($0.text ?? "").localizedCaseInsensitiveContains(q))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ColumnHeader(title: "收藏", query: $query) {}
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    section("文字") {
                        LazyVStack(spacing: 2) { ForEach(items(.text)) { row($0) } }
                    } empty: { items(.text).isEmpty }
                        .frame(height: geometry.size.height / 2)
                    Divider()
                    section("图片") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 6)], spacing: 6) {
                            ForEach(items(.image)) { tile($0) }
                        }
                    } empty: { items(.image).isEmpty }
                }
            }
        }
        .onChange(of: drawer.openings) { query = nil; renaming = nil }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content,
                                        empty: () -> Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.top, 6)
            ScrollView {
                content().padding(.horizontal, 6)
                if empty() { EmptyHint(text: query == nil ? "在历史里点星标，\(title)会放到这里" : "没有找到") }
            }
        }
    }

    private func row(_ favorite: Favorite) -> some View {
        HoverRow { hovering in
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if renaming == favorite.id {
                        nameField(favorite)
                    } else if !favorite.name.isEmpty {
                        Text(favorite.name).fontWeight(.medium).lineLimit(1)
                    }
                    Text((favorite.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
                        .foregroundStyle(favorite.name.isEmpty ? .primary : .secondary)
                        .font(favorite.name.isEmpty ? .body : .callout)
                        .lineLimit(favorite.name.isEmpty ? 2 : 1)
                }
                Spacer(minLength: 0)
                if hovering { IconButton("star.slash", help: "取消收藏") { model.delete(favorite) } }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(minHeight: 36)
        }
        .modifier(FavoriteActions(model: model, favorite: favorite, renaming: $renaming))
    }

    private func tile(_ favorite: Favorite) -> some View {
        HoverRow { hovering in
            VStack(spacing: 3) {
                Thumbnail(url: model.imageURL(favorite)).frame(maxWidth: .infinity).frame(height: 64)
                if renaming == favorite.id {
                    nameField(favorite)
                } else if !favorite.name.isEmpty {
                    Text(favorite.name).font(.caption).lineLimit(1)
                }
            }
            .padding(5)
            .overlay(alignment: .topTrailing) {
                if hovering {
                    IconButton("star.slash", help: "取消收藏") { model.delete(favorite) }
                        .background(.regularMaterial, in: Circle())
                }
            }
        }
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
            .help("点击复制")
            .draggable(favorite.id.uuidString)
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first.flatMap(UUID.init(uuidString:)) else { return false }
                model.moveFavorite(id, before: favorite.id)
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

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onAppear { focused = true }
            .onSubmit { end(text) }
            .onChange(of: focused) { if !focused { end(text) } }
    }

    private func end(_ value: String?) {
        guard !finished else { return }
        finished = true
        finish(value)
    }
}
