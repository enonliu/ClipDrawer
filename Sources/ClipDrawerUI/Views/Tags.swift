import ClipDrawerCore
import SwiftUI

/// Narrows the favorites, texts and images alike, down to those with one tag.
struct TagBar: View {
    @ObservedObject var model: AppModel
    @Binding var selection: UUID?
    @State private var managing: FavoriteTag?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips
            ScrollView(.horizontal) { chips }.scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .popover(item: $managing, arrowEdge: .bottom) { TagPicker(model: model, favorite: nil, renaming: $0.id) }
    }

    private var chips: some View {
        HStack(spacing: 1) {
            chip(L("全部", "All"), L("显示全部收藏", "Show all favorites"),
                 isOn: !model.tags.contains { $0.id == selection }) { selection = nil }
            ForEach(model.tags) { tag in
                // A second click shows everything again.
                chip(tag.name, L("只看标签“\(tag.name)”", "Show only the tag “\(tag.name)”"),
                     isOn: selection == tag.id) { selection = selection == tag.id ? nil : tag.id }
                    .contextMenu {
                        Button(L("重命名标签…", "Rename Tag…")) { managing = tag }
                        Button(L("删除标签", "Delete Tag"), role: .destructive) { model.delete(tag) }
                    }
            }
        }
        .fixedSize()
    }

    private func chip(_ title: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { PillLabel(isSelected: isOn) { Text(title) } }
            .buttonStyle(.plain).focusable(false)
            .accessibilityLabel(label).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct TagManagerButton: View {
    @ObservedObject var model: AppModel
    @State private var isOpen = false

    var body: some View {
        IconButton("tag", help: L("管理标签", "Manage Tags")) { isOpen = true }
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { TagPicker(model: model, favorite: nil) }
    }
}

/// The tags of one favorite, small and on one line.
struct TagLine: View {
    let tags: [FavoriteTag]
    private let most = 3

    var body: some View {
        let names = tags.map(\.name).joined(separator: L("、", ", "))
        return HStack(spacing: 4) {
            ForEach(tags.prefix(most)) { label($0.name) }
            if tags.count > most { label("+\(tags.count - most)").fixedSize() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("标签：\(names)", "Tags: \(names)"))
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
            .foregroundStyle(DS.Palette.secondaryText)
            .padding(.horizontal, 7).frame(height: 18)
            .background(DS.Palette.field, in: Capsule())
    }
}

/// Finds, adds, renames and deletes tags. With a favorite it also sets which of them it has.
struct TagPicker: View {
    @ObservedObject var model: AppModel
    let favorite: Favorite?
    @State var renaming: UUID?
    @State private var query = ""
    @FocusState private var focused: Bool

    private var name: String { FavoriteTag.cleanName(query) }

    private var found: [FavoriteTag] {
        name.isEmpty ? model.tags : model.tags.filter { $0.name.localizedCaseInsensitiveContains(name) }
    }

    var body: some View {
        let found = found
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "tag").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.Palette.secondaryText).accessibilityHidden(true)
                TextField(L("查找或新建标签", "Find or add a tag"), text: $query)
                    .textFieldStyle(.plain).focused($focused).onSubmit(submit)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(DS.Palette.field, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
            if !name.isEmpty, model.tag(named: name) == nil {
                Button(action: submit) {
                    HoverRow(minHeight: 30, radius: DS.Radius.control) { _ in
                        Label(L("新建“\(name)”", "Add “\(name)”"), systemImage: "plus").lineLimit(1).padding(.horizontal, 8)
                    }
                }
                .buttonStyle(.plain)
            }
            if !found.isEmpty {
                ScrollView { VStack(spacing: 1) { ForEach(found) { row($0) } } }
                    .scrollIndicators(.never)
                    .frame(height: min(CGFloat(found.count) * 31, 217))
            } else if name.isEmpty {
                Text(L("还没有标签。输入用途，按回车新建。", "No tags yet. Type what it is for and press Return."))
                    .font(DS.Typeface.caption).foregroundStyle(DS.Palette.secondaryText).padding(8)
            }
        }
        .padding(10)
        .frame(width: 250)
        .font(DS.Typeface.body)
        .foregroundStyle(DS.Palette.text)
        // Focus only moves once the field is in the window.
        .onAppear { if renaming == nil { DispatchQueue.main.async { focused = true } } }
    }

    private func submit() {
        guard model.addTag(name, to: favorite) != nil else { return }
        query = ""
        DispatchQueue.main.async { focused = true }
    }

    private func has(_ tag: FavoriteTag) -> Bool { favorite.map { tag.favorites.contains($0.id) } ?? false }

    private func row(_ tag: FavoriteTag) -> some View {
        HoverRow(minHeight: 30, radius: DS.Radius.control) { hovering in
            HStack(spacing: 8) {
                if favorite != nil {
                    Image(systemName: has(tag) ? "checkmark.circle.fill" : "circle").font(.system(size: 14))
                        .foregroundStyle(has(tag) ? DS.Palette.text : DS.Palette.secondaryText)
                }
                if renaming == tag.id {
                    InlineField(text: tag.name, prompt: L("标签名称", "Tag name")) { typed in
                        if let typed { model.rename(tag, to: typed) }
                        renaming = nil
                    }
                } else {
                    Text(tag.name).lineLimit(1)
                    Spacer(minLength: 0)
                    if hovering {
                        IconButton("pencil", help: L("重命名标签", "Rename Tag"), size: 24) { renaming = tag.id }
                        IconButton("trash", help: L("删除标签", "Delete Tag"), size: 24) { model.delete(tag) }
                    } else {
                        Text(model.count(of: tag), format: .number).font(DS.Typeface.caption.monospacedDigit())
                            .foregroundStyle(DS.Palette.secondaryText)
                    }
                }
            }
            .padding(.leading, 8).padding(.trailing, hovering ? 3 : 8)
        }
        .onTapGesture { toggle(tag) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(has(tag) ? .isSelected : [])
        .accessibilityAction { toggle(tag) }
    }

    private func toggle(_ tag: FavoriteTag) {
        guard let favorite, renaming != tag.id else { return }
        model.setTag(tag, on: favorite, !has(tag))
    }
}

/// Shows the tags to choose from without a drawer, to review their look.
public enum TagPreview {
    @MainActor public static func view(_ model: AppModel, favorite: Favorite?) -> some View {
        TagPicker(model: model, favorite: favorite).background(DS.Palette.panel)
    }
}
