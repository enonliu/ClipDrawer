import ClipDrawerCore
import SwiftUI

/// Switches between the two pages of the drawer. It stands right on the dunes, without a surface of its own, to stay out of the way.
/// Focus shows what is left to do, or the time while it runs.
struct PageSwitch: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel
    @ObservedObject var drawer: DrawerState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tabWidth: CGFloat { DS.Size.tabs.width / 2 }

    var body: some View {
        HStack(spacing: 0) {
            tab(.clipboard, "doc.on.clipboard", L("剪贴板", "Clipboard")) { EmptyView() }
            tab(.focus, "timer", "Focus") {
                if focus.timer.isRunning, drawer.page != .focus {
                    Text(FocusModel.clock(focus.secondsLeft))
                } else if model.openTodoCount > 0 {
                    Text(model.openTodoCount, format: .number)
                }
            }
        }
        .background(alignment: .leading) {
            Capsule().fill(.white.opacity(0.12))
                .frame(width: tabWidth).offset(x: drawer.page == .clipboard ? 0 : tabWidth)
                .animation(DS.Motion.resolve(DS.Motion.slide, reduceMotion: reduceMotion), value: drawer.page)
        }
    }

    private func tab(_ page: DrawerPage, _ symbol: String, _ title: String, @ViewBuilder detail: () -> some View) -> some View {
        Button { drawer.page = page } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                Text(title)
                detail().monospacedDigit()
            }
            .font(.system(size: 13, weight: .medium)).lineLimit(1)
            .foregroundStyle(drawer.page == page ? .white : DS.Palette.onDunes)
            .frame(width: tabWidth, height: DS.Size.tabs.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(drawer.page == page ? .isSelected : [])
    }
}
