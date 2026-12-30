import Foundation

/// Looks at the pixels of a picture, without a copy, to find where things in it begin and end.
/// Four bytes per pixel, of which the first three are the color. Only valid while the memory behind it is.
public struct PixelGrid {
    public let width: Int
    public let height: Int
    private let base: UnsafeRawPointer
    private let bytesPerRow: Int

    public enum Axis: Sendable { case horizontal, vertical }

    public struct Edges: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let left = Edges(rawValue: 1), right = Edges(rawValue: 2)
        public static let top = Edges(rawValue: 4), bottom = Edges(rawValue: 8)
        public static let all: Edges = [.left, .right, .top, .bottom]
    }

    /// Whole pixels. `right` and `bottom` are the first ones that no longer belong to it.
    public struct Box: Equatable, Sendable {
        public var left, top, right, bottom: Int
        public init(left: Int, top: Int, right: Int, bottom: Int) {
            self.left = left
            self.top = top
            self.right = right
            self.bottom = bottom
        }
    }

    /// Compressed pictures and soft shadows are never quite even.
    private static let tolerance = 14

    public init(base: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int) {
        self.base = base
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
    }

    typealias Color = (Int, Int, Int)

    func color(_ x: Int, _ y: Int) -> Color {
        let pixel = base + y * bytesPerRow + x * 4
        return (Int(pixel.load(as: UInt8.self)), Int(pixel.load(fromByteOffset: 1, as: UInt8.self)),
                Int(pixel.load(fromByteOffset: 2, as: UInt8.self)))
    }

    private func isLike(_ x: Int, _ y: Int, _ other: Color) -> Bool {
        let own = color(x, y)
        return abs(own.0 - other.0) <= Self.tolerance && abs(own.1 - other.1) <= Self.tolerance && abs(own.2 - other.2) <= Self.tolerance
    }

    /// How far the color at a pixel reaches to both sides of it: the gap between two things, or the size of one.
    public func span(x: Int, y: Int, along axis: Axis) -> Range<Int>? {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        let start = color(x, y)
        let across = axis == .horizontal
        func matches(_ place: Int) -> Bool { across ? isLike(place, y, start) : isLike(x, place, start) }
        var from = across ? x : y, to = from + 1
        let end = across ? width : height
        while from > 0, matches(from - 1) { from -= 1 }
        while to < end, matches(to) { to += 1 }
        return from..<to
    }
}
