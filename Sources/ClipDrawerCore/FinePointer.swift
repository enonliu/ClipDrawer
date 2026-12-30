import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the crosshair is. It follows the mouse, but can be slowed down or moved with keys, and then the two are apart.
/// They stay apart until the mouse is moved on purpose, so that a click does not shift what was just lined up.
public struct FinePointer: Equatable, Sendable {
    public private(set) var point: CGPoint
    private var mouse: CGPoint
    /// Where the mouse was when the crosshair was last moved finely.
    private var rest: CGPoint?

    /// While ⌘ is held.
    public static let slow: CGFloat = 0.15
    /// A hand that lets go of a key or presses the button moves the mouse less than this.
    static let reach: CGFloat = 8

    /// Placed more exactly than the mouse alone can.
    public var isFine: Bool { rest != nil }

    public init(at mouse: CGPoint) {
        self.mouse = mouse
        point = mouse
    }

    public mutating func move(to mouse: CGPoint, speed: CGFloat = 1, in bounds: CGSize) {
        let step = CGSize(width: mouse.x - self.mouse.x, height: mouse.y - self.mouse.y)
        self.mouse = mouse
        if speed < 1 {
            // A mouse that has not moved, as when a key is pressed, does not make it fine.
            guard step != .zero else { return }
            rest = mouse
        } else if let rest, hypot(mouse.x - rest.x, mouse.y - rest.y) < Self.reach {
            return
        } else {
            rest = nil
            point = mouse
            clamp(bounds)
            return
        }
        point.x += step.width * speed
        point.y += step.height * speed
        clamp(bounds)
    }

    public mutating func nudge(x: CGFloat, y: CGFloat, in bounds: CGSize) {
        point.x += x
        point.y += y
        rest = mouse
        clamp(bounds)
    }

    private mutating func clamp(_ bounds: CGSize) {
        point.x = min(max(point.x, 0), bounds.width)
        point.y = min(max(point.y, 0), bounds.height)
    }
}
