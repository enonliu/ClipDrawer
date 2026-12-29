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
    /// How far an edge moves out of something it cuts through.
    private static let reach = 240

    public init(base: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int) {
        self.base = base
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
    }

    private typealias Color = (Int, Int, Int)

    private func color(_ x: Int, _ y: Int) -> Color {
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

    /// The box with its edges moved to where the content begins: out of what they cut through, then in over empty space.
    /// An edge that finds nothing stays where it was.
    /// Fitted again, a box that is even all around goes on to what is in it.
    public func fitted(_ box: Box, edges: Edges = .all) -> Box {
        var box = Box(left: max(box.left, 0), top: max(box.top, 0), right: min(box.right, width), bottom: min(box.bottom, height))
        guard box.right - box.left > 2, box.bottom - box.top > 2 else { return box }
        widen(&box, edges)
        narrow(&box, edges)
        return box
    }

    /// The one color of a row or column within the box, or nil when there is something in it.
    private func plain(_ box: Box, row: Int) -> Color? {
        let first = color(box.left, row)
        for x in box.left..<box.right where !isLike(x, row, first) { return nil }
        return first
    }

    private func plain(_ box: Box, column: Int) -> Color? {
        let first = color(column, box.top)
        for y in box.top..<box.bottom where !isLike(column, y, first) { return nil }
        return first
    }

    private func isPlain(_ box: Box, row: Int, _ wanted: Color) -> Bool {
        for x in box.left..<box.right where !isLike(x, row, wanted) { return false }
        return true
    }

    private func isPlain(_ box: Box, column: Int, _ wanted: Color) -> Bool {
        for y in box.top..<box.bottom where !isLike(column, y, wanted) { return false }
        return true
    }

    private func widen(_ box: inout Box, _ edges: Edges) {
        let start = box
        if edges.contains(.top), let row = (max(start.top - Self.reach, 0)...start.top).reversed().first(where: { plain(start, row: $0) != nil }) {
            box.top = row
        }
        if edges.contains(.bottom), let row = (start.bottom - 1..<min(start.bottom + Self.reach, height)).first(where: { plain(start, row: $0) != nil }) {
            box.bottom = row + 1
        }
        if edges.contains(.left), let column = (max(start.left - Self.reach, 0)...start.left).reversed().first(where: { plain(start, column: $0) != nil }) {
            box.left = column
        }
        if edges.contains(.right), let column = (start.right - 1..<min(start.right + Self.reach, width)).first(where: { plain(start, column: $0) != nil }) {
            box.right = column + 1
        }
    }

    private func narrow(_ box: inout Box, _ edges: Edges) {
        if edges.contains(.top), let ground = plain(box, row: box.top),
           let row = (box.top..<box.bottom).first(where: { !isPlain(box, row: $0, ground) }) { box.top = row }
        if edges.contains(.bottom), let ground = plain(box, row: box.bottom - 1),
           let row = (box.top..<box.bottom).reversed().first(where: { !isPlain(box, row: $0, ground) }) { box.bottom = row + 1 }
        if edges.contains(.left), let ground = plain(box, column: box.left),
           let column = (box.left..<box.right).first(where: { !isPlain(box, column: $0, ground) }) { box.left = column }
        if edges.contains(.right), let ground = plain(box, column: box.right - 1),
           let column = (box.left..<box.right).reversed().first(where: { !isPlain(box, column: $0, ground) }) { box.right = column + 1 }
    }
}
