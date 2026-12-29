import Foundation

/// Vision silently finds few lines or none in pictures wider or higher than about 2000 pixels, so those are read in parts
/// that overlap, and what the parts have in common is joined again.
public enum TextTiles {
    /// In pixels, from the top left corner.
    public struct Tile: Equatable, Sendable {
        public var x, y, width, height: Int
        var column, row: Int
    }

    static let largest = 2000, overlap = 200

    static func spans(_ length: Int) -> [(start: Int, length: Int)] {
        guard length > largest else { return [(0, length)] }
        let count = Int((Double(length - overlap) / Double(largest - overlap)).rounded(.up))
        return (0..<count).map { ($0 * (length - largest) / (count - 1), largest) }
    }

    /// Row by row.
    public static func tiles(width: Int, height: Int) -> [Tile] {
        spans(height).enumerated().flatMap { row, down in
            spans(width).enumerated().map { column, across in
                Tile(x: across.start, y: down.start, width: across.length, height: down.length, column: column, row: row)
            }
        }
    }

    /// `parts` are the tiles of a picture of that size with the lines found in each, measured in the tile.
    public static func whole(_ parts: [(tile: Tile, lines: [TextLine])], width: Int, height: Int) -> [TextLine] {
        guard parts.count > 1 else { return parts.first?.lines ?? [] }
        let rows = spans(height)
        var all: [TextLine] = []
        for row in rows.indices {
            // A line near the edge is whole in the next row of tiles. The middle of the overlap decides, with some room:
            // a line kept twice is found below.
            let top = row == 0 ? -1 : (Double(rows[row].start + rows[row - 1].start + rows[row - 1].length) / 2 - Double(overlap) / 8) / Double(height)
            let bottom = row == rows.count - 1 ? 2 : (Double(rows[row + 1].start + rows[row].start + rows[row].length) / 2 + Double(overlap) / 8) / Double(height)
            var joined: [TextLine] = []
            for part in parts.filter({ $0.tile.row == row }).sorted(by: { $0.tile.column < $1.tile.column }) {
                for found in part.lines {
                    var line = found
                    line.x = (Double(part.tile.x) + found.x * Double(part.tile.width)) / Double(width)
                    line.y = (Double(part.tile.y) + found.y * Double(part.tile.height)) / Double(height)
                    line.width = found.width * Double(part.tile.width) / Double(width)
                    line.height = found.height * Double(part.tile.height) / Double(height)
                    guard (top...bottom).contains(line.middle) else { continue }
                    let same = joined.indices.filter { joined[$0].isLevel(with: line) && joined[$0].x < line.x + line.width && line.x < joined[$0].x + joined[$0].width }
                    // Less than a letter.
                    let slack = line.height * Double(height) / Double(width) / 8
                    for index in same { line = one(joined[index], line, slack) }
                    for index in same.reversed() { joined.remove(at: index) }
                    joined.append(line)
                }
            }
            for line in joined {
                if let index = all.firstIndex(where: { $0.overlap(line) > 0.5 }) {
                    if (line.width, line.confidence) > (all[index].width, all[index].confidence) { all[index] = line }
                } else { all.append(line) }
            }
        }
        return inReadingOrder(all)
    }

    /// One line of two that share a part. `right` comes from the tile further right.
    private static func one(_ left: TextLine, _ right: TextLine, _ slack: Double) -> TextLine {
        let leftEnd = left.x + left.width, rightEnd = right.x + right.width
        if rightEnd <= leftEnd + slack { return left }
        if left.x >= right.x - slack { return right }
        let shared = leftEnd - right.x
        var line = left
        line.text = stitched(left.text, right.text, sharedLeft: shared / left.width, sharedRight: shared / right.width)
        line.confidence = min(left.confidence, right.confidence)
        line.width = rightEnd - left.x
        line.y = min(left.y, right.y)
        line.height = max(left.y + left.height, right.y + right.height) - line.y
        return line
    }

    /// The numbers are the part of each text that is in the other one too. Letters cut by the edge are read wrong, so up to
    /// three at the end of `left` and at the start of `right` need not fit.
    static func stitched(_ left: String, _ right: String, sharedLeft: Double, sharedRight: Double) -> String {
        let left = Array(left), right = Array(right), expected = Double(left.count) * sharedLeft
        var best: (length: Int, cutLeft: Int, cutRight: Int, score: Double)?
        for cutLeft in 0...min(3, left.count) {
            for cutRight in 0...min(3, right.count) {
                let end = left.count - cutLeft
                let most = min(end, right.count - cutRight, Int(expected * 1.6) + 3)
                guard most >= 2 else { continue }
                for length in 2...most where left[(end - length)..<end] == right[cutRight..<(cutRight + length)] {
                    // Long, but not much longer or shorter than there is room for, or text that repeats itself would shrink.
                    let score = Double(length) - 2 * abs(Double(length + cutLeft) - expected)
                    if score > best?.score ?? -expected { best = (length, cutLeft, cutRight, score) }
                }
            }
        }
        if let best { return String(left.dropLast(best.cutLeft)) + String(right.dropFirst(best.cutRight + best.length)) }
        return String(left.dropLast(Int((expected / 2).rounded()))) + String(right.dropFirst(Int((Double(right.count) * sharedRight / 2).rounded())))
    }

    private static func inReadingOrder(_ lines: [TextLine]) -> [TextLine] {
        var rows: [[TextLine]] = []
        for line in lines.sorted(by: { $0.middle < $1.middle }) {
            if let first = rows.last?.first, first.isLevel(with: line) { rows[rows.count - 1].append(line) } else { rows.append([line]) }
        }
        return rows.flatMap { $0.sorted { $0.x < $1.x } }
    }
}

private extension TextLine {
    var middle: Double { y + height / 2 }
    func isLevel(with other: TextLine) -> Bool { abs(middle - other.middle) < min(height, other.height) / 2 }
}
