import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum Shade {
    /// Everything in `area` outside of `spots`, as plain rectangles that do not overlap. One shape with holes would need
    /// a bitmap as large as the area.
    public static func around(_ spots: [CGRect], in area: CGRect) -> [CGRect] {
        let spots = spots.map { $0.intersection(area) }.filter { !$0.isNull && $0.width > 0 && $0.height > 0 }
        guard !spots.isEmpty else { return [] }
        let levels = Set([area.minY, area.maxY] + spots.flatMap { [$0.minY, $0.maxY] }).sorted()
        var parts: [CGRect] = []
        for (top, bottom) in zip(levels, levels.dropFirst()) {
            var x = area.minX
            for spot in spots.filter({ $0.minY < bottom && $0.maxY > top }).sorted(by: { $0.minX < $1.minX }) {
                if spot.minX > x { parts.append(CGRect(x: x, y: top, width: spot.minX - x, height: bottom - top)) }
                x = max(x, spot.maxX)
            }
            if x < area.maxX { parts.append(CGRect(x: x, y: top, width: area.maxX - x, height: bottom - top)) }
        }
        return parts
    }
}
