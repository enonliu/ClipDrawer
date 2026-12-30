import ClipDrawerCore
import SwiftUI

/// Gives way a little while it is held down.
struct PressFeedback: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(DS.Motion.hover, value: configuration.isPressed)
    }
}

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
        .buttonStyle(PressFeedback())
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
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
    @Environment(\.choiceTint) private var tint

    var body: some View {
        HStack(spacing: DS.Space.xs) { content }
            .font(DS.Typeface.body)
            .lineLimit(1)
            .fontWeight(isSelected ? .semibold : .regular)
            .foregroundStyle(isSelected || hovering ? DS.Palette.text : DS.Palette.secondaryText)
            .padding(.horizontal, DS.Space.rowInset).frame(height: 28)
            .background { if isSelected { marker } else if hovering { Capsule().fill(DS.Palette.hover) } }
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(DS.Motion.hover, value: hovering).animation(DS.Motion.hover, value: isSelected)
    }

    @ViewBuilder private var marker: some View {
        let capsule = Capsule().fill(tint.opacity(0.26)).shadow(color: tint.opacity(0.35), radius: 9, y: 5)
        if let choices { capsule.matchedGeometryEffect(id: "marker", in: choices) } else { capsule }
    }
}

extension EnvironmentValues {
    /// The light behind the choice that is marked.
    @Entry var choiceTint = DS.Palette.all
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

/// The actions that appear over an entry on hover.
struct ActionCluster<Content: View>: View {
    /// A picture may have any color, so buttons on it need a ground of their own.
    var isOnPicture = false
    @ViewBuilder let content: Content

    var body: some View {
        let actions = HStack(spacing: 1) { content }
        if isOnPicture {
            actions.padding(2).background(DS.Palette.popover, in: RoundedRectangle(cornerRadius: DS.Radius.control + 2, style: .continuous))
        } else {
            actions
        }
    }
}

/// Puts actions at the end of a row. What the row says runs out softly before them, over its whole height.
private struct RowActions<Actions: View>: ViewModifier {
    let isShown: Bool
    let trailing: CGFloat
    @ViewBuilder let actions: Actions
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    if isShown {
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: DS.Space.pane)
                        Color.clear.frame(width: width + trailing)
                    }
                }
            }
            .overlay(alignment: .trailing) {
                if isShown {
                    ActionCluster { actions }
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                        .padding(.trailing, trailing)
                }
            }
    }
}

extension View {
    func rowActions(isShown: Bool, trailing: CGFloat = DS.Space.s, @ViewBuilder _ actions: () -> some View) -> some View {
        modifier(RowActions(isShown: isShown, trailing: trailing, actions: actions))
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

/// Done, it fills and draws its check mark.
struct CheckCircle: View {
    let isDone: Bool
    var tint = DS.Palette.secondaryText
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(tint).opacity(isDone ? 1 : 0).scaleEffect(isDone ? 1 : 0.4)
                Circle().strokeBorder(tint.opacity(0.8), lineWidth: hovering && !isDone ? 3.5 : 1.6)
                CheckMark().trim(from: 0, to: isDone ? 1 : 0)
                    .stroke(DS.Palette.onAccent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).padding(5)
            }
            .frame(width: 20, height: 20)
            .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .accessibilityLabel(label)
    }
}

struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.37, y: rect.minY + rect.height * 0.88))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.14))
        }
    }
}
