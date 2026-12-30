import Foundation

/// A line of text found in a picture. The place is measured from the top left corner, from 0 to 1.
public struct TextLine: Codable, Equatable, Sendable {
    public var text: String
    public var confidence: Double
    public var x, y, width, height: Double

    public init(text: String, confidence: Double, x: Double, y: Double, width: Double, height: Double) {
        self.text = text
        self.confidence = confidence
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// How much of the smaller one both cover.
    func overlap(_ other: TextLine) -> Double {
        let across = min(x + width, other.x + other.width) - max(x, other.x), down = min(y + height, other.y + other.height) - max(y, other.y)
        let smaller = min(width * height, other.width * other.height)
        return across > 0 && down > 0 && smaller > 0 ? across * down / smaller : 0
    }

    fileprivate func isBeside(_ other: TextLine) -> Bool {
        min(y + height, other.y + other.height) - max(y, other.y) > 0.5 * min(height, other.height) && x >= other.x + other.width * 0.9
    }
}

public enum TextLines {
    private static func count(_ text: String, _ ranges: ClosedRange<UInt32>...) -> Int {
        text.unicodeScalars.reduce(0) { sum, scalar in sum + (ranges.contains { $0.contains(scalar.value) } ? 1 : 0) }
    }
    static func thai(_ text: String) -> Int { count(text, 0x0E00...0x0E7F) }
    static func han(_ text: String) -> Int { count(text, 0x3400...0x9FFF, 0xF900...0xFAFF) }

    /// The same picture read at two sizes. Neither size is always right, so the surer reading of each line counts, and `first`
    /// where they are equally sure.
    public static func surer(_ first: [TextLine], _ second: [TextLine]) -> [TextLine] {
        var lines = first
        for line in second {
            let same = lines.indices.filter { lines[$0].overlap(line) > 0.3 }
            if same.isEmpty {
                insert(line, into: &lines)
            } else if same.count == 1, line.confidence > lines[same[0]].confidence, line.width > lines[same[0]].width * 0.8 {
                lines[same[0]] = line
            }
        }
        return lines
    }

    /// Before the first line that is below it.
    private static func insert(_ line: TextLine, into lines: inout [TextLine]) {
        lines.insert(line, at: lines.firstIndex { $0.y > line.y + line.height / 2 } ?? lines.endIndex)
    }

    /// Chinese and Thai cannot be read in one go, so a picture is read twice. Where the second reading found Thai, it counts,
    /// unless the first one is surer that there is Chinese.
    public static func merged(_ chinese: [TextLine], _ thai: [TextLine]) -> [TextLine] {
        var lines = chinese
        for line in thai where self.thai(line.text) >= 2 {
            let same = lines.indices.filter { lines[$0].overlap(line) > 0.5 }
            if same.contains(where: { self.thai(lines[$0].text) == 0 && han(lines[$0].text) >= 2 && lines[$0].confidence >= line.confidence }) { continue }
            guard let first = same.first else {
                insert(line, into: &lines)
                continue
            }
            lines[first] = line
            for index in same.dropFirst().reversed() { lines.remove(at: index) }
        }
        return lines.map {
            var line = $0
            line.text = plain($0.text)
            return line
        }
    }

    /// Reading for Chinese gives English its own wide punctuation.
    static func plain(_ text: String) -> String {
        guard han(text) == 0 else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map {
            (0xFF01...0xFF5E).contains($0.value) ? Unicode.Scalar($0.value - 0xFEE0) ?? $0 : $0
        }))
    }

    /// One line per line of the picture, in the order they were found.
    public static func joined(_ lines: [TextLine]) -> String {
        var text = ""
        for (index, line) in lines.enumerated() {
            if index > 0 { text += line.isBeside(lines[index - 1]) ? " " : "\n" }
            text += line.text
        }
        return text
    }
}
