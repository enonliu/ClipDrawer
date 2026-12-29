import SwiftUI

/// The parts of a page that the light can fall on.
enum Spot: Hashable {
    case column(Column), todos, timer, sounds
}

/// The one light of the drawer. It follows the pointer from column to column. Only the lights watch it, so the columns are not drawn again.
@MainActor @Observable
final class Spotlight {
    var pointed: Spot?
}

private struct Lit: ViewModifier {
    let spot: Spot
    let spotlight: Spotlight
    /// Lit while the pointer is on none of them.
    let isFirst: Bool
    /// Lit whatever the pointer does.
    let isCalling: Bool
    let isWarm: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isLit = isCalling || spotlight.pointed.map { $0 == spot } ?? isFirst
        content
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { spotlight.pointed = spot } else if spotlight.pointed == spot { spotlight.pointed = nil }
            }
            // As far as the faintest text stays easy to read.
            .opacity(isLit ? 1 : colorScheme == .dark ? 0.85 : 0.94)
            .background { Lamp(isWarm: isWarm).opacity(isLit ? 1 : 0) }
            .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: isLit)
    }
}

/// Light from above. On black it reaches down the column, on white it is only a tint beside the title: more would outshine the content.
private struct Lamp: View {
    let isWarm: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            cone(isWarm: false).opacity(isWarm ? 0 : 1)
            cone(isWarm: true).opacity(isWarm ? 1 : 0)
        }
        .animation(DS.Motion.resolve(DS.Motion.page, reduceMotion: reduceMotion), value: isWarm)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func cone(isWarm: Bool) -> some View {
        let isDark = colorScheme == .dark
        // As far as it reaches to a side and down, in parts of the column.
        let reach = isDark ? CGSize(width: 0.5, height: isWarm ? 0.82 : 0.88) : isWarm ? CGSize(width: 0.32, height: 0.23) : CGSize(width: 0.28, height: 0.19)
        let color = isDark ? (isWarm ? Color(red: 1, green: 0.61, blue: 0.38) : Color(red: 1, green: 0.95, blue: 0.85))
            : isWarm ? Color(red: 1, green: 0.60, blue: 0.36) : Color(red: 1, green: 0.82, blue: 0.55)
        let strength = isDark ? (isWarm ? 0.34 : 0.17) : isWarm ? 0.28 : 0.30
        // On white the edge has to run out more softly.
        let middle = isDark ? 0.5 : 0.45
        return GeometryReader { geometry in
            EllipticalGradient(stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * middle), location: 0.5),
                                       .init(color: color.opacity(0), location: 1)],
                               center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                .frame(width: (geometry.size.width + 48) * reach.width * 2, height: (geometry.size.height + 80) * reach.height * 2)
                // Its source is above the upper edge.
                .position(x: geometry.size.width / 2, y: -DS.Space.pane)
        }
    }
}

extension View {
    /// Lets the light fall on a part of a page. All others step back a little.
    func lit(_ spot: Spot, by spotlight: Spotlight, isFirst: Bool = false, isCalling: Bool = false, isWarm: Bool = false) -> some View {
        modifier(Lit(spot: spot, spotlight: spotlight, isFirst: isFirst, isCalling: isCalling, isWarm: isWarm))
    }

    /// A part of a page: as large as there is room, and never beyond it.
    func pane() -> some View { frame(maxWidth: .infinity, maxHeight: .infinity).clipped() }

    /// The even ground, in the shape of the drawer.
    func drawerSurface() -> some View {
        background(DS.Palette.base.accessibilityHidden(true))
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: DS.Radius.panel, bottomTrailingRadius: DS.Radius.panel, style: .continuous))
    }
}
