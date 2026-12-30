import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where pictures go on a canvas: how they line up with each other while one is moved or resized.
/// Measured from the top left corner.
public enum BoardLayout {
    /// A line that something has been lined up with.
    public struct Guide: Equatable, Sendable {
        /// Up and down at `place`, or else across.
        public var isUpright: Bool
        public var place: CGFloat
        public init(isUpright: Bool, place: CGFloat) {
            self.isUpright = isUpright
            self.place = place
        }
    }

    public enum Corner: CaseIterable, Sendable {
        case topLeft, topRight, bottomLeft, bottomRight

        public func point(of rect: CGRect) -> CGPoint {
            CGPoint(x: self == .topLeft || self == .bottomLeft ? rect.minX : rect.maxX,
                    y: self == .topLeft || self == .topRight ? rect.minY : rect.maxY)
        }

        var opposite: Corner {
            switch self {
            case .topLeft: return .bottomRight
            case .topRight: return .bottomLeft
            case .bottomLeft: return .topRight
            case .bottomRight: return .topLeft
            }
        }
    }

    /// Moves a picture onto the nearest edge or middle of another, if one is within `reach`.
    public static func snapped(_ rect: CGRect, to others: [CGRect], reach: CGFloat) -> (rect: CGRect, guides: [Guide]) {
        let x = nearest([rect.minX, rect.midX, rect.maxX], others.flatMap { [$0.minX, $0.midX, $0.maxX] }, reach)
        let y = nearest([rect.minY, rect.midY, rect.maxY], others.flatMap { [$0.minY, $0.midY, $0.maxY] }, reach)
        let guides = [x.map { Guide(isUpright: true, place: $0.place) }, y.map { Guide(isUpright: false, place: $0.place) }]
        return (rect.offsetBy(dx: x?.offset ?? 0, dy: y?.offset ?? 0), guides.compactMap { $0 })
    }

    private static func nearest(_ own: [CGFloat], _ lines: [CGFloat], _ reach: CGFloat) -> (offset: CGFloat, place: CGFloat)? {
        var best: (offset: CGFloat, place: CGFloat)?
        for line in lines {
            for edge in own where abs(line - edge) <= reach && abs(line - edge) < abs(best?.offset ?? .infinity) { best = (line - edge, line) }
        }
        return best
    }

    /// A corner dragged to `point`. The opposite one stays, and so does the shape. With a `reach`, the size ends at the edges of `others`.
    public static func resized(_ rect: CGRect, _ corner: Corner, to point: CGPoint, others: [CGRect], reach: CGFloat,
                               shortest: CGFloat) -> (rect: CGRect, guides: [Guide]) {
        let fixed = corner.opposite.point(of: rect), start = corner.point(of: rect)
        let way = CGSize(width: start.x - fixed.x, height: start.y - fixed.y)
        guard way.width != 0, way.height != 0 else { return (rect, []) }
        // The point on the diagonal that is nearest to the mouse.
        let length = way.width * way.width + way.height * way.height
        let smallest = shortest / min(rect.width, rect.height)
        var factor = max(((point.x - fixed.x) * way.width + (point.y - fixed.y) * way.height) / length, smallest)
        var guides: [Guide] = [], best = reach
        for line in others.flatMap({ [$0.minX, $0.maxX] }) {
            let distance = abs(fixed.x + way.width * factor - line), wanted = (line - fixed.x) / way.width
            if distance <= best, wanted >= smallest { best = distance; guides = [Guide(isUpright: true, place: line)] }
        }
        for line in others.flatMap({ [$0.minY, $0.maxY] }) {
            let distance = abs(fixed.y + way.height * factor - line), wanted = (line - fixed.y) / way.height
            if distance < best, wanted >= smallest { best = distance; guides = [Guide(isUpright: false, place: line)] }
        }
        if let guide = guides.first {
            factor = guide.isUpright ? (guide.place - fixed.x) / way.width : (guide.place - fixed.y) / way.height
        }
        let moved = CGPoint(x: fixed.x + way.width * factor, y: fixed.y + way.height * factor)
        return (CGRect(x: min(fixed.x, moved.x), y: min(fixed.y, moved.y), width: abs(moved.x - fixed.x), height: abs(moved.y - fixed.y)), guides)
    }

    /// Side by side or one below the other, in the order they are in now and lined up at the top or left. Sizes stay.
    public static func lined(_ rects: [CGRect], down: Bool, gap: CGFloat) -> [CGRect] {
        guard let bounds = bounds(rects) else { return [] }
        let order = rects.indices.sorted {
            let a = down ? rects[$0].midY : rects[$0].midX, b = down ? rects[$1].midY : rects[$1].midX
            return a == b ? $0 < $1 : a < b
        }
        var placed = rects, next = down ? bounds.minY : bounds.minX
        for index in order {
            placed[index].origin = down ? CGPoint(x: bounds.minX, y: next) : CGPoint(x: next, y: bounds.minY)
            next += (down ? rects[index].height : rects[index].width) + gap
        }
        return placed
    }

    public static func bounds(_ rects: [CGRect]) -> CGRect? { rects.isEmpty ? nil : rects.dropFirst().reduce(rects[0]) { $0.union($1) } }
}
