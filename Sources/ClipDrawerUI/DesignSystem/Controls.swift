import SwiftUI

/// A borderless icon button that fills in on hover.
struct IconButton: View {
    private let symbol: String
    private let help: String
    private let tint: Color?
    private let size: CGFloat
    private let action: () -> Void
    @State private var hovering = false

    init(_ symbol: String, help: String, tint: Color? = nil, size: CGFloat = DS.Size.iconButton,
         action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.tint = tint
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? (hovering ? DS.Palette.text : DS.Palette.secondaryText))
                .frame(width: size, height: size)
                .background(hovering ? DS.Palette.strongHover : .clear,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A short text action inside an `ActionCluster`.
struct TextAction: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .fixedSize()
                .foregroundStyle(hovering ? DS.Palette.text : DS.Palette.secondaryText)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(hovering ? DS.Palette.strongHover : .clear,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control - 1, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Groups the actions that appear over a row on hover.
struct ActionCluster<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 1) { content }
            .padding(2)
            .background(
                DS.Palette.popover,
                in: RoundedRectangle(cornerRadius: DS.Radius.control + 2, style: .continuous)
            )
            .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var takesFocus = false
    var onFocusLost: () -> Void = {}
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.Palette.secondaryText)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(DS.Typeface.body)
                .focused($focused)
                .onAppear { if takesFocus { DispatchQueue.main.async { focused = true } } }
                .onChange(of: focused) { if !focused { onFocusLost() } }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DS.Palette.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(DS.Palette.field, in: Capsule())
    }
}

/// A search button that opens into a field, for columns that are searched less often.
struct ExpandingSearch: View {
    let prompt: String
    @Binding var text: String
    @State private var expanded = false

    var body: some View {
        if expanded || !text.isEmpty {
            SearchField(prompt: prompt, text: $text, takesFocus: true) { if text.isEmpty { expanded = false } }
                .frame(maxWidth: 160)
        } else {
            IconButton("magnifyingglass", help: prompt) { expanded = true }
        }
    }
}

/// The source app's icon, which turns into the favorite star while its row is hovered.
struct StarIcon<Icon: View>: View {
    let isStarred: Bool
    let isRowHovered: Bool
    let toggle: () -> Void
    @ViewBuilder let icon: Icon

    private var label: String { isStarred ? "取消收藏" : "收藏" }

    var body: some View {
        ZStack {
            icon
                .frame(width: DS.Size.appIcon, height: DS.Size.appIcon)
                .overlay(alignment: .bottomTrailing) {
                    if isStarred { badge }
                }
                .opacity(isRowHovered ? 0 : 1)
            Button(action: toggle) {
                Image(systemName: isStarred ? "star.fill" : "star")
                    .font(.system(size: 18))
                    .foregroundStyle(DS.Palette.amber)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isRowHovered ? 1 : 0)
            .help(label)
            .accessibilityLabel(label)
        }
        .frame(width: DS.Size.appIcon, height: DS.Size.appIcon)
    }

    private var badge: some View {
        Image(systemName: "star.fill")
            .font(.system(size: 9))
            .foregroundStyle(DS.Palette.amber)
            .padding(2)
            .background(DS.Palette.panel, in: Circle())
            .offset(x: 5, y: 4)
    }
}

struct CheckCircle: View {
    let isDone: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17))
                .foregroundStyle(DS.Palette.secondaryText)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
