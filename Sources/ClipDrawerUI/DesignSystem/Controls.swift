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
    @Environment(\.choices) private var choices

    var body: some View {
        HStack(spacing: DS.Space.xs) { content }
            .font(DS.Typeface.body)
            .lineLimit(1)
            .foregroundStyle(isSelected || hovering ? DS.Palette.text : DS.Palette.secondaryText)
            .padding(.horizontal, DS.Space.rowInset).frame(height: 28)
            .background { if isSelected { marker } else if hovering { Capsule().fill(DS.Palette.hover) } }
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(DS.Motion.hover, value: hovering).animation(DS.Motion.hover, value: isSelected)
    }

    @ViewBuilder private var marker: some View {
        let capsule = Capsule().fill(DS.Palette.chip)
        if let choices { capsule.matchedGeometryEffect(id: "marker", in: choices) } else { capsule }
    }
}

private struct ChoicesKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Shared by choices of which one is marked at a time.
    var choices: Namespace.ID? {
        get { self[ChoicesKey.self] }
        set { self[ChoicesKey.self] = newValue }
    }
}

/// Choices side by side. The marker slides from one to the next.
struct ChoiceRow<Chosen: Equatable, Content: View>: View {
    let chosen: Chosen
    @ViewBuilder let content: Content
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: DS.Space.xs) { content }
            .environment(\.choices, namespace)
            .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: chosen)
    }
}

enum ActionGround { case row, picture, none }

/// Groups the actions that appear over a row on hover.
struct ActionCluster<Content: View>: View {
    /// What they stand on. In a row the text below runs out softly, so they need no box around them.
    var ground = ActionGround.row
    @ViewBuilder let content: Content

    var body: some View {
        let actions = HStack(spacing: 1) { content }
        switch ground {
        case .row:
            actions.padding(.leading, DS.Space.pane).background {
                HStack(spacing: 0) {
                    LinearGradient(colors: [DS.Palette.hoveredRow.opacity(0), DS.Palette.hoveredRow], startPoint: .leading, endPoint: .trailing)
                        .frame(width: DS.Space.pane)
                    DS.Palette.hoveredRow
                }
                .allowsHitTesting(false)
            }
        case .picture:
            actions.padding(2).background(DS.Palette.popover, in: RoundedRectangle(cornerRadius: DS.Radius.control + 2, style: .continuous))
        case .none:
            actions
        }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    /// For a field that only shows while it is used: it takes the keyboard at once and has a button to leave.
    var close: (() -> Void)?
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
                .onAppear { if close != nil { DispatchQueue.main.async { focused = true } } }
                // What was found stays until the search is left on purpose.
                .onChange(of: focused) { if !focused, text.isEmpty { close?() } }
            if !text.isEmpty || close != nil {
                Button { if let close { close() } else { text = "" } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DS.Palette.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(close == nil ? L("清除搜索", "Clear search") : L("结束搜索", "End search"))
            }
        }
        .padding(.leading, DS.Space.m).padding(.trailing, DS.Space.s)
        .frame(height: 28)
        .background(DS.Palette.field, in: Capsule())
    }
}

private struct DismissalsKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// Grows with every click on an empty part of the drawer and with every opening. What is only open for a moment closes then.
    var dismissals: Int {
        get { self[DismissalsKey.self] }
        set { self[DismissalsKey.self] = newValue }
    }
}

/// A search button that opens into a field, for columns that are searched less often.
/// Escape, the button in the field and a click elsewhere end the search.
struct ExpandingSearch: View {
    let prompt: String
    @Binding var text: String
    /// For a column that makes room for the open field.
    var isOpen: Binding<Bool>?
    @State private var opened = false
    @State private var id = UUID()
    @Environment(\.dismissals) private var dismissals

    private var isExpanded: Bool { isOpen?.wrappedValue ?? opened }

    private func expand(_ value: Bool) {
        if let isOpen { isOpen.wrappedValue = value } else { opened = value }
    }

    private func close() {
        text = ""
        expand(false)
    }

    var body: some View {
        if isExpanded || !text.isEmpty {
            SearchField(prompt: prompt, text: $text, close: close)
                .frame(maxWidth: 180)
                .onAppear { InlineEditing.begin(id, cancel: close) }
                .onDisappear { InlineEditing.end(id) }
                .onChange(of: dismissals) { close() }
        } else {
            IconButton("magnifyingglass", help: prompt) { expand(true) }
        }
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
