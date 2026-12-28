import ClipDrawerCore
import SwiftUI

/// Switches between the two pages of the drawer. Focus shows what is left to do, or the time while it runs.
struct PageSwitch: View {
    @ObservedObject var model: AppModel
    @ObservedObject var focus: FocusModel
    @ObservedObject var drawer: DrawerState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let inset: CGFloat = 6
    private var tabWidth: CGFloat { DS.Size.tabs.width / 2 - inset }

    var body: some View {
        HStack(spacing: 0) {
            tab(.clipboard, "doc.on.clipboard", L("剪贴板", "Clipboard")) { EmptyView() }
            tab(.focus, "timer", "Focus") {
                if focus.timer.isRunning, drawer.page != .focus {
                    Text(FocusModel.clock(focus.secondsLeft)).foregroundStyle(DS.Palette.ring)
                } else if model.openTodoCount > 0 {
                    Text(model.openTodoCount, format: .number).foregroundStyle(DS.Palette.secondaryText)
                }
            }
        }
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DS.Palette.chip)
                .frame(width: tabWidth).offset(x: drawer.page == .clipboard ? 0 : tabWidth)
                .animation(DS.Motion.resolve(DS.Motion.slide, reduceMotion: reduceMotion), value: drawer.page)
        }
        .padding(inset)
        .frame(width: DS.Size.tabs.width, height: DS.Size.tabs.height)
        .background(Glass(radius: DS.Size.tabs.height / 2))
    }

    private func tab(_ page: DrawerPage, _ symbol: String, _ title: String, @ViewBuilder detail: () -> some View) -> some View {
        Button { drawer.page = page } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                Text(title)
                detail().monospacedDigit()
            }
            .font(.system(size: 13.5, weight: .medium)).lineLimit(1)
            .foregroundStyle(drawer.page == page ? DS.Palette.text : DS.Palette.secondaryText)
            .frame(width: tabWidth, height: DS.Size.tabs.height - 2 * inset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(drawer.page == page ? .isSelected : [])
    }
}
