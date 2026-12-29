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
                    .font(DS.Typeface.body.monospacedDigit())
                    .foregroundStyle(DS.Palette.secondaryText)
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

extension View {
    /// A faint line between the entries of a list, which starts where their text does.
    func separated(isLast: Bool, leading: CGFloat = DS.Space.rowInset) -> some View {
        padding(.vertical, 1).overlay(alignment: .bottom) {
            if !isLast { DS.Palette.separator.frame(height: 1).padding(.leading, leading).padding(.trailing, DS.Space.rowInset) }
        }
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

extension NSEvent {
    /// Whether ⌥ was held during the click being handled.
    @MainActor static var isOptionClick: Bool { (NSApp.currentEvent?.modifierFlags ?? modifierFlags).contains(.option) }
}

/// Holds the text being edited, inside a pane.
struct TraySurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.tray, style: .continuous)
        content
            .background(DS.Palette.field, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(DS.Palette.line))
    }
}

extension View {
    func traySurface() -> some View { modifier(TraySurface()) }
}

/// Confirms an action at the bottom of the panel and offers to undo it.
struct Toast: View {
    let message: String
    var undo: (() -> Void)?

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Text(message).font(DS.Typeface.body)
            if let undo {
                Button(action: undo) {
                    Text(L("撤销", "Undo"))
                        .font(DS.Typeface.bodyStrong)
                        .padding(.horizontal, DS.Space.m)
                        .frame(height: 26)
                        .background(DS.Palette.toastText.opacity(0.12), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(DS.Palette.toastText)
        .padding(.leading, DS.Space.l)
        .padding(.trailing, undo == nil ? DS.Space.l : 5)
        .frame(height: 36)
        .fixedSize()
        .background(DS.Palette.toast, in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 11, y: 6)
    }
}
