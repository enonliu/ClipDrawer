import AppKit
import SwiftUI

enum MenuBarIcon {
    /// A card standing in a drawer, on an 18-point grid with y pointing down.
    /// It is a template image, so macOS tints it for light, dark and highlighted menu bars.
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setStrokeColor(NSColor.black.cgColor)
            context.setFillColor(NSColor.black.cgColor)
            context.setLineWidth(1.5)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addPath(card.cgPath)
            context.strokePath()
            context.addPath(drawer.cgPath)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ClipDrawer"
        return image
    }

    private static var card: Path {
        Path { path in
            path.move(to: CGPoint(x: 3.75, y: 7))
            path.addArc(tangent1End: CGPoint(x: 3.75, y: 2.5), tangent2End: CGPoint(x: 14.25, y: 2.5), radius: 1.5)
            path.addArc(tangent1End: CGPoint(x: 14.25, y: 2.5), tangent2End: CGPoint(x: 14.25, y: 7), radius: 1.5)
            path.addLine(to: CGPoint(x: 14.25, y: 7))
            // A line of text.
            path.move(to: CGPoint(x: 6.75, y: 5.5))
            path.addLine(to: CGPoint(x: 11.25, y: 5.5))
        }
    }

    private static var drawer: Path {
        Path { path in
            path.move(to: CGPoint(x: 1.5, y: 11))
            path.addArc(tangent1End: CGPoint(x: 1.5, y: 8), tangent2End: CGPoint(x: 6.3, y: 8), radius: 0.75)
            path.addLine(to: CGPoint(x: 6.3, y: 8))
            // The notch to pull it open.
            path.addQuadCurve(to: CGPoint(x: 7.05, y: 8.6), control: CGPoint(x: 6.9, y: 8))
            path.addCurve(to: CGPoint(x: 10.95, y: 8.6), control1: CGPoint(x: 7.5, y: 10.5), control2: CGPoint(x: 10.5, y: 10.5))
            path.addQuadCurve(to: CGPoint(x: 11.7, y: 8), control: CGPoint(x: 11.1, y: 8))
            path.addArc(tangent1End: CGPoint(x: 16.5, y: 8), tangent2End: CGPoint(x: 16.5, y: 11), radius: 0.75)
            path.addArc(tangent1End: CGPoint(x: 16.5, y: 15.75), tangent2End: CGPoint(x: 9, y: 15.75), radius: 2.75)
            path.addArc(tangent1End: CGPoint(x: 1.5, y: 15.75), tangent2End: CGPoint(x: 1.5, y: 11), radius: 2.75)
            path.closeSubpath()
        }
    }
}
