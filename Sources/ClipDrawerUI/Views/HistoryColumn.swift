import ClipDrawerCore
import SwiftUI

struct HistoryColumn: View {
    @ObservedObject var model: AppModel
    @ObservedObject var drawer: DrawerState
    @State private var query: String?

    private var items: [ClipItem] { model.history.filter { $0.matches(query ?? "") } }

    var body: some View {
        VStack(spacing: 0) {
            ColumnHeader(title: "剪贴板历史", query: $query) {
                Menu {
                    Menu("清空历史") { Button("确认清空（收藏不受影响）", role: .destructive) { model.clearHistory() } }
                        .disabled(model.history.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多")
            }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(items) { HistoryRow(model: model, item: $0) }
                        if items.isEmpty {
                            EmptyHint(text: model.history.isEmpty ? "复制过的内容会出现在这里" : "没有找到")
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .onChange(of: drawer.openings) {
                    query = nil
                    if let first = model.history.first { scroll.scrollTo(first.id, anchor: .top) }
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let model: AppModel
    let item: ClipItem

    var body: some View {
        HoverRow { hovering in
            HStack(spacing: 10) {
                leading(hovering: hovering)
                preview
                Spacer(minLength: 0)
                if hovering {
                    if item.kind == .text {
                        IconButton("checklist", help: "转成待办") { model.addTodo(from: item) }
                    }
                    IconButton("xmark", help: "删除") { model.delete(item) }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .frame(minHeight: 48)
        }
        .onTapGesture { model.copy(item) }
        .help("点击复制")
        .contextMenu {
            Button("复制") { model.copy(item) }
            if model.canFavorite(item) {
                Button(model.isFavorite(item) ? "取消收藏" : "收藏") { model.toggleFavorite(item) }
            }
            if item.kind == .text { Button("转成待办") { model.addTodo(from: item) } }
            Divider()
            Button("删除", role: .destructive) { model.delete(item) }
        }
    }

    /// The source app's icon turns into the star under the pointer.
    @ViewBuilder private func leading(hovering: Bool) -> some View {
        let starred = model.isFavorite(item)
        ZStack {
            if hovering && model.canFavorite(item) {
                IconButton(starred ? "star.fill" : "star", help: starred ? "取消收藏" : "收藏") { model.toggleFavorite(item) }
            } else {
                AppIcon(bundleID: item.sourceBundleID)
                    .overlay(alignment: .bottomTrailing) {
                        if starred { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow) }
                    }
            }
        }
        .frame(width: 24, height: 24)
        .help(item.sourceName ?? "")
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .text:
            Text((item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)).lineLimit(2)
        case .image:
            if let url = model.imageURL(item) { Thumbnail(url: url).frame(height: 56).frame(maxWidth: 260, alignment: .leading) }
        case .files:
            HStack(spacing: 8) {
                if let url = model.imageURL(item) {
                    Thumbnail(url: url).frame(width: 56, height: 40)
                } else {
                    Image(systemName: item.paths.count > 1 ? "doc.on.doc" : "doc").foregroundStyle(.secondary)
                }
                Text(item.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: "、")).lineLimit(2)
            }
        }
    }
}
