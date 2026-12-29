import CoreGraphics
import SwiftUI

/// The landscape behind the panes. The app draws it, so neither the wallpaper nor other windows shine through.
struct Backdrop: Equatable, @unchecked Sendable {
    let size: CGSize
    let isDark: Bool
    /// One pixel per point: the dunes have no fine detail, and at 2x this would take four times the memory.
    let picture: CGImage

    @MainActor
    init?(size: CGSize, isDark: Bool) {
        guard size.width >= 2, size.height >= 2, let picture = Dunes.picture(size, isDark: isDark) else { return nil }
        (self.size, self.isDark, self.picture) = (size, isDark, picture)
    }

    static func == (a: Backdrop, b: Backdrop) -> Bool { a.picture === b.picture }
}

/// Keeps the last picture for as long as the drawer is loaded.
@MainActor
final class BackdropPainter {
    private var last: Backdrop?

    func backdrop(_ size: CGSize, isDark: Bool) -> Backdrop? {
        if let last, last.size == size, last.isDark == isDark { return last }
        last = Backdrop(size: size, isDark: isDark)
        return last
    }
}

/// Four rows of dunes at night, with the last light along the horizon, or on a pale morning.
private enum Dunes {
    static let canvas = CGSize(width: 1512, height: 556)

    struct Colors {
        let sky: [(CGFloat, UInt32)]
        let sun: (UInt32, CGFloat)
        /// The light along the crest of a dune, strongest below the sun.
        let crest: (UInt32, CGFloat)
        let ridges: [UInt32]
    }

    static let day = Colors(sky: [(0, 0xF7F3EE), (0.25, 0xF3E4D5), (0.55, 0xF6C9A0)], sun: (0xFFFFFF, 0.9), crest: (0xFFFFFF, 0.9),
                            ridges: [0xEAD9C9, 0xDFC9B6, 0xD2B8A3, 0xC3A48D])
    static let night = Colors(sky: [(0, 0x060608), (0.25, 0x120F12), (0.55, 0x5A2F22)], sun: (0xFF8A4C, 0.75), crest: (0xFFB788, 0.8),
                              ridges: [0x1D1716, 0x171314, 0x110F11, 0x0B0A0C])

    @MainActor
    static func picture(_ size: CGSize, isDark: Bool) -> CGImage? {
        let width = Int(size.width.rounded(.up)), height = Int(size.height.rounded(.up))
        guard let context = Images.context(width: width, height: height) else { return nil }
        // Draws from the top left. The same view in a drawer of any shape.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / canvas.width, y: -CGFloat(height) / canvas.height)
        draw(isDark ? night : day, in: context)
        return context.makeImage()
    }

    private static func draw(_ colors: Colors, in context: CGContext) {
        let bounds = CGRect(origin: .zero, size: canvas)
        fill(colors.sky.map { ($0.0, color($0.1)) }, from: .zero, to: CGPoint(x: 0, y: canvas.height), in: context)

        // Wider than high, like the drawer.
        context.saveGState()
        context.scaleBy(x: canvas.width, y: canvas.height)
        let sun = CGPoint(x: 0.64, y: 0.46), glow = gradient([(0, color(colors.sun.0, colors.sun.1)), (1, color(colors.sun.0, 0))])
        context.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 0.34, options: [])
        context.restoreGState()

        for (index, shade) in colors.ridges.enumerated() {
            let crest = ridge(index), dune = CGMutablePath()
            dune.addPath(crest)
            dune.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
            dune.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY))
            dune.closeSubpath()
            context.setFillColor(color(shade))
            context.addPath(dune)
            context.fillPath()

            context.saveGState()
            context.addPath(crest)
            context.setLineWidth(1.6 - CGFloat(index) * 0.35)
            context.replacePathWithStrokedPath()
            context.clip()
            let (light, strength) = colors.crest
            fill([(0.25, color(light, 0)), (0.64, color(light, strength)), (1, color(light, 0))],
                 from: .zero, to: CGPoint(x: canvas.width, y: 0), in: context)
            context.restoreGState()
        }
    }

    /// Two waves on top of each other.
    private static func ridge(_ index: Int) -> CGPath {
        let row = CGFloat(index), middle = [250, 330, 412, 486][index] as CGFloat
        let swing = 34 - row * 4, shift = row * 1.9 + 0.6, pace = 0.0036 + row * 0.0005
        let path = CGMutablePath()
        for x in stride(from: CGFloat(0), through: canvas.width, by: 9) {
            let point = CGPoint(x: x, y: middle + sin(x * pace + shift) * swing + sin(x * pace * 2.3 + shift * 2) * swing * 0.3)
            if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private static func fill(_ stops: [(CGFloat, CGColor)], from start: CGPoint, to end: CGPoint, in context: CGContext) {
        context.drawLinearGradient(gradient(stops), start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
    }

    private static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Holds the light back: almost all of it while reading what was copied, some of it on the focus page, and none while focusing.
private struct Dusk: View {
    @ObservedObject var drawer: DrawerState
    @ObservedObject var focus: FocusModel
    let isAnnotating: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var depth: Double {
        if isAnnotating || drawer.page == .clipboard { return 0.82 }
        return focus.isWorking ? 0 : 0.4
    }

    var body: some View {
        DS.Palette.base.opacity(depth)
            .animation(DS.Motion.resolve(DS.Motion.light, reduceMotion: reduceMotion), value: depth)
    }
}

extension View {
    /// Puts a part of a page on a ground of its own.
    func pane() -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.pane, style: .continuous)
        return frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(shape).background { shape.fill(DS.Palette.pane).allowsHitTesting(false) }
    }

    /// The dunes, in the shape of the drawer.
    func drawerSurface(_ backdrop: Backdrop?, drawer: DrawerState, focus: FocusModel, isAnnotating: Bool) -> some View {
        background {
            ZStack {
                DS.Palette.base
                if let backdrop { Image(decorative: backdrop.picture, scale: 1).resizable() }
                Dusk(drawer: drawer, focus: focus, isAnnotating: isAnnotating)
            }
            .accessibilityHidden(true)
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: DS.Radius.panel, bottomTrailingRadius: DS.Radius.panel, style: .continuous))
    }
}
