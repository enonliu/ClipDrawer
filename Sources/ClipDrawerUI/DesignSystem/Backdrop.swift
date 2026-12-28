import CoreGraphics
import SwiftUI

/// The landscape behind the panes. The app draws it, so neither the wallpaper nor other windows shine through.
struct Backdrop: Equatable, @unchecked Sendable {
    static let space = "drawer"

    let size: CGSize
    let isDark: Bool
    /// One pixel per point: the dunes have no fine detail, and at 2x this would take four times the memory.
    let picture: CGImage
    /// The same, so small that enlarging it blurs it. This is what shows through a pane.
    let soft: CGImage

    @MainActor
    init?(size: CGSize, isDark: Bool) {
        guard size.width >= 2, size.height >= 2, let picture = Dunes.picture(size, scale: 1, isDark: isDark),
              let soft = Dunes.picture(size, scale: 1 / 24, isDark: isDark) else { return nil }
        (self.size, self.isDark, self.picture, self.soft) = (size, isDark, picture, soft)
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

private struct BackdropKey: EnvironmentKey {
    static let defaultValue: Backdrop? = nil
}

extension EnvironmentValues {
    var backdrop: Backdrop? {
        get { self[BackdropKey.self] }
        set { self[BackdropKey.self] = newValue }
    }
}

/// Five rows of dunes below a low sun, or in the last light of the day.
private enum Dunes {
    static let canvas = CGSize(width: 1600, height: 1000)
    /// The part that the drawer shows, from top to bottom.
    static let view: ClosedRange<CGFloat> = 141...727

    struct Colors {
        let sky: [UInt32]
        let sun: UInt32
        let ridges: [(UInt32, UInt32)]
        /// Lies over the lowest part, where the tabs are written in white.
        let shade: UInt32
    }

    static let day = Colors(
        sky: [0x6FA5C9, 0xB9CFD8, 0xF3D9BD], sun: 0xFFF0D2,
        ridges: [(0xC4BFC4, 0xDCC5B8), (0x8FA3B8, 0xC9B3AB), (0x5F87A3, 0x9FA0A6), (0x36697F, 0x6A8694), (0x1F4C5C, 0x2F6070)], shade: 0x16404F)
    static let night = Colors(
        sky: [0x0D1730, 0x2B3A66, 0xA7626B], sun: 0xFFB58A,
        ridges: [(0x7A4F6C, 0xA5606A), (0x4D4068, 0x7C4D68), (0x303459, 0x533F62), (0x1B2546, 0x2C2F55), (0x0D1730, 0x141E3C)], shade: 0x0D1730)

    @MainActor
    static func picture(_ size: CGSize, scale: CGFloat, isDark: Bool) -> CGImage? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard let context = Images.context(width: width, height: height) else { return nil }
        // Draws from the top left, in points of the drawer.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / size.width, y: -CGFloat(height) / size.height)
        // The same view in a drawer of any shape, so the tabs always stand on the darkest dune.
        context.scaleBy(x: size.width / canvas.width, y: size.height / (view.upperBound - view.lowerBound))
        context.translateBy(x: 0, y: -view.lowerBound)
        draw(isDark ? night : day, in: context)
        return context.makeImage()
    }

    private static func draw(_ colors: Colors, in context: CGContext) {
        context.saveGState()
        context.scaleBy(x: canvas.width, y: canvas.height)
        let sky = colors.sky.enumerated().map { (CGFloat($0.offset) / CGFloat(colors.sky.count - 1), color($0.element)) }
        fill(sky, from: .zero, to: CGPoint(x: 0.25, y: 1), in: context)
        context.restoreGState()

        let glow = gradient([(0, color(colors.sun, 0.95)), (0.25, color(colors.sun, 0.45)), (1, color(colors.sun, 0))])
        let sun = CGPoint(x: 1130, y: 300)
        context.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 560, options: [])

        for (index, shades) in colors.ridges.enumerated() {
            let path = ridge(index), top = path.boundingBoxOfPath.minY
            context.saveGState()
            context.addPath(path)
            context.clip()
            fill([(0, color(shades.0)), (0.55, color(shades.1))], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: canvas.height), in: context)
            context.restoreGState()
        }
        let shade = CGRect(x: 0, y: view.upperBound - 90, width: canvas.width, height: 90)
        context.clip(to: shade)
        fill([(0, color(colors.shade, 0)), (0.5, color(colors.shade, 0.6)), (1, color(colors.shade, 0.7))],
             from: shade.origin, to: CGPoint(x: 0, y: shade.maxY), in: context)
    }

    /// Two waves on top of each other, and everything below them.
    private static func ridge(_ index: Int) -> CGPath {
        let row = CGFloat(index), middle = 300 + row * 105, swing = 62 - row * 4, shift = row * 1.9 + 0.6, pace = 0.0034 + row * 0.0004
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: canvas.height))
        for x in stride(from: CGFloat(0), through: canvas.width, by: 10) {
            let long = sin(x * pace + shift) * swing, short = sin(x * pace * 2.3 + shift * 2) * swing * 0.35
            path.addLine(to: CGPoint(x: x, y: middle + long + short))
        }
        path.addLine(to: CGPoint(x: canvas.width, y: canvas.height))
        path.closeSubpath()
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

/// A sheet of frosted glass over the dunes. It is put together here instead of with a system material,
/// which would show whatever is behind the window.
struct Glass: View {
    let radius: CGFloat
    @Environment(\.backdrop) private var backdrop

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        GeometryReader { geometry in
            let frame = geometry.frame(in: .named(Backdrop.space))
            ZStack(alignment: .topLeading) {
                if let backdrop {
                    Image(decorative: backdrop.soft, scale: 1).resizable().interpolation(.high)
                        .frame(width: backdrop.size.width, height: backdrop.size.height)
                        .offset(x: -frame.minX, y: -frame.minY)
                }
                LinearGradient(colors: [DS.Palette.paneTop, DS.Palette.paneBottom], startPoint: UnitPoint(x: 0.35, y: 0), endPoint: UnitPoint(x: 0.65, y: 1))
                    .frame(width: frame.width, height: frame.height)
            }
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .clipShape(shape)
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [.clear, DS.Palette.paneLight, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1).padding(.horizontal, radius * 0.6)
        }
        // A straight line of light would stick out beside a round shape.
        .clipShape(shape)
        .overlay(shape.strokeBorder(DS.Palette.paneRim))
        .background(shape.fill(DS.Palette.panel).shadow(color: DS.Palette.paneShadow, radius: min(radius, 22), y: radius * 0.55))
        .accessibilityHidden(true)
        // Clipping hides the rest of the picture, but it would still take the clicks meant for the panes beside it.
        .allowsHitTesting(false)
    }
}

extension View {
    /// Puts a part of a page on its own sheet of glass.
    func pane() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.pane, style: .continuous))
            .background(Glass(radius: DS.Radius.pane))
    }

    /// The dunes, in the shape of the drawer.
    func drawerSurface(_ backdrop: Backdrop?) -> some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: DS.Radius.panel, bottomTrailingRadius: DS.Radius.panel, style: .continuous)
        return background {
            ZStack {
                DS.Palette.panel
                if let backdrop { Image(decorative: backdrop.picture, scale: 1).resizable() }
            }
            .accessibilityHidden(true)
        }
        // The upper edge stays out of sight below the menu bar.
        .overlay { shape.strokeBorder(.white.opacity(0.3)).padding(.top, -2).allowsHitTesting(false) }
        .clipShape(shape)
        .coordinateSpace(.named(Backdrop.space))
        .environment(\.backdrop, backdrop)
    }
}
