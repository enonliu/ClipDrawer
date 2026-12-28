import ClipDrawerCore
import SwiftUI

/// A borderless icon button that fills in on hover.
struct IconButton: View {
    private let symbol: String
    private let help: String
    private let tint: Color?
    private let size: CGFloat
    private let radius: CGFloat
    private let action: () -> Void
    @State private var hovering = false

    init(_ symbol: String, help: String, tint: Color? = nil, size: CGFloat = DS.Size.iconButton,
         radius: CGFloat = DS.Radius.control, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.tint = tint
        self.size = size
        self.radius = radius
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? (hovering ? DS.Palette.text : DS.Palette.secondaryText))
                .frame(width: size, height: size)
                .background(hovering ? DS.Palette.strongHover : .clear,
                            in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .tip(help)
        .accessibilityLabel(help)
    }
}

/// The label of one choice out of a few that stand side by side.
struct PillLabel<Content: View>: View {
    let isSelected: Bool
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) { content }
            .font(DS.Typeface.body)
            .lineLimit(1)
            .foregroundStyle(isSelected || hovering ? DS.Palette.text : DS.Palette.secondaryText)
            .padding(.horizontal, 11).frame(height: 28)
            .background(isSelected ? DS.Palette.chip : hovering ? DS.Palette.hover : .clear, in: Capsule())
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(DS.Motion.hover, value: hovering).animation(DS.Motion.hover, value: isSelected)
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
                .accessibilityLabel(L("清除搜索", "Clear search"))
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
    /// For a column that makes room for the open field.
    var isOpen: Binding<Bool>?
    @State private var opened = false

    private var isExpanded: Bool { isOpen?.wrappedValue ?? opened }

    private func expand(_ value: Bool) {
        if let isOpen { isOpen.wrappedValue = value } else { opened = value }
    }

    var body: some View {
        if isExpanded || !text.isEmpty {
            SearchField(prompt: prompt, text: $text, takesFocus: true) { if text.isEmpty { expand(false) } }
                .frame(maxWidth: 180)
        } else {
            IconButton("magnifyingglass", help: prompt) { expand(true) }
        }
    }
}

/// The tile in front of an entry, which turns into the favorite star while its row is hovered.
struct LeadTile<Content: View>: View {
    let isStarred: Bool
    let isRowHovered: Bool
    /// A picture stays visible behind the star.
    var isPicture = false
    /// Nil for what cannot be a favorite.
    let toggle: (() -> Void)?
    @ViewBuilder let content: Content

    private var label: String { isStarred ? L("取消收藏", "Remove from Favorites") : L("收藏", "Add to Favorites") }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.thumbnail, style: .continuous)
        ZStack {
            content.opacity(isRowHovered && !isPicture && toggle != nil ? 0 : 1)
            if let toggle {
                Button(action: toggle) {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(isPicture ? Color(red: 1, green: 0.78, blue: 0.34) : DS.Palette.amber)
                        .frame(width: DS.Size.lead.width, height: DS.Size.lead.height)
                        .background(.black.opacity(isPicture ? 0.45 : 0))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(isRowHovered ? 1 : 0)
                .tip(label)
                .accessibilityLabel(label)
            }
        }
        .frame(width: DS.Size.lead.width, height: DS.Size.lead.height)
        .background(DS.Palette.chip)
        .clipShape(shape)
        .overlay(shape.strokeBorder(DS.Palette.separator))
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
