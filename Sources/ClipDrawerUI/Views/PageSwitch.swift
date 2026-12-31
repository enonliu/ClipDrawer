import ClipDrawerCore
import SwiftUI

/// Switches between the two pages of the drawer. At rest it is two dots, and with the pointer near them it shows its names.
/// Focus then also shows what is left to do, or the time while it runs.
struct PageSwitch: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel
    @ObservedObject var drawer: DrawerState
    @State private var hasPointer = false
    @Environment(\.showsHover) private var showsHover
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tabWidth: CGFloat { DS.Size.tabs.width / 2 }
    private var isOpen: Bool { hasPointer || showsHover }

    var body: some View {
        tabs
            // Too faint to see, but there: at 0 the tabs would be missing for VoiceOver.
            .opacity(isOpen ? 1 : 0.001)
            .scaleEffect(x: isOpen || reduceMotion ? 1 : 0.55, y: isOpen || reduceMotion ? 1 : 0.8)
            .overlay { dots.opacity(isOpen ? 0 : 1).scaleEffect(isOpen && !reduceMotion ? 1.8 : 1).allowsHitTesting(false) }
            .frame(width: DS.Size.tabs.width + 2 * DS.Space.m, height: DS.Size.tabStrip - 6)
            .contentShape(Rectangle())
            .onHover { hasPointer = $0 }
            .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: isOpen)
    }

    private var dots: some View {
        HStack(spacing: DS.Space.s) {
            ForEach(DrawerPage.allCases, id: \.self) { page in
                Circle().fill(DS.Palette.text.opacity(drawer.page == page ? 1 : 0.35)).frame(width: 6, height: 6)
                    .background { if page == .focus { Color.clear.lightTarget(.focusTab) } }
            }
        }
        .animation(DS.Motion.hover, value: drawer.page)
        .accessibilityHidden(true)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            tab(.clipboard, "doc.on.clipboard", L("剪贴板", "Clipboard")) { EmptyView() }
            tab(.focus, "timer", "Focus") {
                if focus.timer.isRunning, drawer.page != .focus {
                    TabTime(time: focus.time)
                } else if model.openTodoCount > 0 {
                    Text(model.openTodoCount, format: .number)
                }
            }
        }
        .background(alignment: .leading) {
            Capsule().fill(DS.Palette.text.opacity(0.13))
                .frame(width: tabWidth).offset(x: drawer.page == .clipboard ? 0 : tabWidth)
                .animation(DS.Motion.resolve(DS.Motion.move, reduceMotion: reduceMotion), value: drawer.page)
        }
    }

    private func tab(_ page: DrawerPage, _ symbol: String, _ title: String, @ViewBuilder detail: () -> some View) -> some View {
        Button { drawer.page = page } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                Text(title)
                detail().monospacedDigit()
            }
            .font(.system(size: 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(DS.Palette.text.opacity(drawer.page == page ? 1 : 0.8))
            .frame(width: tabWidth, height: DS.Size.tabs.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(drawer.page == page ? .isSelected : [])
    }
}

private struct TabTime: View {
    @ObservedObject var time: FocusClock
    var body: some View { Text(time.text) }
}
