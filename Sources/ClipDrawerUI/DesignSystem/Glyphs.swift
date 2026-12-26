import AppKit
import SwiftUI

/// The drawer mark on an 18-point grid, shared by the menu bar item and the app itself.
struct DrawerGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Two cards standing in the drawer.
        path.move(to: CGPoint(x: 6, y: 3))
        path.addLine(to: CGPoint(x: 12, y: 3))
        path.move(to: CGPoint(x: 4.5, y: 5.75))
        path.addLine(to: CGPoint(x: 13.5, y: 5.75))
        // Drawer front: square top corners, rounded bottom corners.
        path.move(to: CGPoint(x: 2.5, y: 8.5))
        path.addLine(to: CGPoint(x: 15.5, y: 8.5))
        path.addArc(tangent1End: CGPoint(x: 15.5, y: 15.5), tangent2End: CGPoint(x: 2.5, y: 15.5), radius: 2.5)
        path.addArc(tangent1End: CGPoint(x: 2.5, y: 15.5), tangent2End: CGPoint(x: 2.5, y: 8.5), radius: 2.5)
        path.closeSubpath()
        // Handle.
        path.move(to: CGPoint(x: 7.25, y: 12))
        path.addLine(to: CGPoint(x: 10.75, y: 12))

        let scale = min(rect.width, rect.height) / 18
        return path.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale)
        )
    }
}

enum MenuBarIcon {
    /// A template image, so macOS tints it for light, dark and highlighted menu bars.
    static func make() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(DrawerGlyph().path(in: rect).cgPath)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(1.5)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ClipDrawer"
        return image
    }
}
