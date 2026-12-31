import ClipDrawerCore
import SwiftUI

struct ColumnHeader<Accessory: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Text(title)
                .font(DS.Typeface.title)
                .lineLimit(1)
                .foregroundStyle(DS.Palette.text)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text(count, format: .number)
                    .font(DS.Typeface.caption.monospacedDigit())
                    .foregroundStyle(DS.Palette.faintText)
            }
            Spacer(minLength: DS.Space.s)
            accessory
        }
        .frame(height: DS.Size.header)
    }
}

private struct ShowsHoverKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Draws every row as if the pointer were over it, to review that look without moving the mouse.
    public var showsHover: Bool {
        get { self[ShowsHoverKey.self] }
        set { self[ShowsHoverKey.self] = newValue }
    }
}

/// Highlights a row under the pointer and tells its content whether it is hovered.
struct HoverRow<Content: View>: View {
    var minHeight: CGFloat
    var radius: CGFloat = DS.Radius.row
    @ViewBuilder let content: (Bool) -> Content

    @State private var hasPointer = false
    @Environment(\.showsHover) private var showsHover

    private var isHovered: Bool { hasPointer || showsHover }

    var body: some View {
        content(isHovered)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background(
                isHovered ? DS.Palette.hover : .clear,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .contentShape(Rectangle())
            .onHover { hasPointer = $0 }
            .animation(DS.Motion.hover, value: isHovered)
    }
}

/// The space between two columns of a page, with a faint line that fades out at both ends.
struct ColumnGap: View {
    var body: some View {
        let color = DS.Palette.divider
        LinearGradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color, location: 0.06),
                               .init(color: color, location: 0.94), .init(color: color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(width: 1).padding(.top, DS.Space.xs).padding(.bottom, DS.Space.s)
            .frame(width: DS.Space.gap).frame(maxHeight: .infinity)
            .accessibilityHidden(true)
    }
}

/// Which entry of a list is under the pointer. Only the lines watch it, so the entries are not drawn again.
@MainActor @Observable
private final class RowUnderPointer {
    var id: AnyHashable?
}

/// The entries of a list with a faint line between them, which starts where their text does.
/// The lines on both sides of the entry under the pointer step back.
struct SeparatedRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var leading: CGFloat = DS.Space.rowInset
    @ViewBuilder let row: (Item) -> Row
    @State private var pointer = RowUnderPointer()

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            row(item)
                .onHover { inside in
                    if inside { pointer.id = item.id } else if pointer.id == AnyHashable(item.id) { pointer.id = nil }
                }
                .padding(.vertical, 1)
                .overlay(alignment: .bottom) {
                    if index < items.count - 1 {
                        SeparatorLine(pointer: pointer, above: item.id, below: items[index + 1].id)
                            .padding(.leading, leading).padding(.trailing, DS.Space.rowInset)
                    }
                }
                .transition(.intoFocus())
        }
    }
}

private struct SeparatorLine: View {
    let pointer: RowUnderPointer
    let above: AnyHashable
    let below: AnyHashable
    @Environment(\.showsHover) private var showsHover

    var body: some View {
        let isHidden = showsHover || pointer.id == above || pointer.id == below
        DS.Palette.separator.frame(height: 1).opacity(isHidden ? 0 : 1).animation(DS.Motion.hover, value: isHidden)
    }
}

private struct OutOfFocus: ViewModifier {
    let isOut: Bool
    let scale: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: isOut ? 6 : 0).opacity(isOut ? 0 : 1).scaleEffect(isOut ? scale : 1)
    }
}

extension AnyTransition {
    /// How things come and go: they get sharp, or blur away.
    @MainActor static func intoFocus(scale: CGFloat = 0.97) -> AnyTransition {
        .modifier(active: OutOfFocus(isOut: true, scale: scale), identity: OutOfFocus(isOut: false, scale: scale))
    }
}

extension View {
    /// Lets a list run out softly at its lower end instead of cutting an entry in two.
    /// `top` softens the upper end too, for a list that starts with as much room.
    func fadesOut(top: CGFloat = 0) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: top)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
            }
        }
    }
}

extension View {
    /// The same for choices that go on beyond the right edge.
    func fadesOutSideways() -> some View {
        mask {
            HStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 24)
            }
        }
    }
}

extension NSEvent {
    /// Whether ⌥ was held during the click being handled.
    @MainActor static var isOptionClick: Bool { (NSApp.currentEvent?.modifierFlags ?? modifierFlags).contains(.option) }
}

/// Holds the text being edited, inside a pane.
struct TraySurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.row, style: .continuous)
        content
            .background(DS.Palette.field, in: shape)
            .clipShape(shape)
    }
}

extension View {
    func traySurface() -> some View { modifier(TraySurface()) }
}

/// Confirms an action at the bottom of the panel and offers to undo it.
struct Toast: View {
    let message: String
    var undoTip: String?
    var undo: (() -> Void)?

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Text(message).font(DS.Typeface.body)
            if let undo {
                Button(action: undo) {
                    Text(L("撤销", "Undo"))
                        .font(DS.Typeface.bodyStrong)
                        .padding(.horizontal, DS.Space.m)
                        .frame(height: 28)
                        .background(DS.Palette.toastText.opacity(0.12), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .modifier(OptionalTip(text: undoTip))
            }
        }
        .foregroundStyle(DS.Palette.toastText)
        .padding(.leading, DS.Space.l)
        .padding(.trailing, undo == nil ? DS.Space.l : DS.Space.xs)
        .frame(height: 36)
        .fixedSize()
        .background(DS.Palette.toast, in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 11, y: 6)
    }
}

private struct OptionalTip: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text { content.tip(text) } else { content }
    }
}
