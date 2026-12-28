import ClipDrawerCore
import SwiftUI

/// Switches between the two pages of the drawer. Focus shows what is left to do, or the time while it runs.
struct PageSwitch: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel
    @ObservedObject var drawer: DrawerState

    var body: some View {
        HStack(spacing: 2) {
            tab(.clipboard, "doc.on.clipboard", L("剪贴板", "Clipboard")) { EmptyView() }
            tab(.focus, "timer", "Focus") {
                if focus.timer.isRunning, drawer.page != .focus {
                    Text(FocusModel.clock(focus.secondsLeft)).foregroundStyle(DS.Palette.amber)
                } else if model.openTodoCount > 0 {
                    Text(model.openTodoCount, format: .number).foregroundStyle(DS.Palette.secondaryText)
                }
            }
        }
        .padding(2)
        .background(DS.Palette.field, in: Capsule())
    }

    private func tab(_ page: DrawerPage, _ symbol: String, _ title: String, @ViewBuilder detail: () -> some View) -> some View {
        Button { drawer.page = page } label: {
            PillLabel(isSelected: drawer.page == page) {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                Text(title)
                detail().monospacedDigit()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(drawer.page == page ? .isSelected : [])
    }
}
