import Foundation

/// What the history can be narrowed down to. Worked out when asked for, so nothing more has to be stored or kept in memory.
public enum ClipCategory: CaseIterable, Sendable { case text, links, images, files, colors }

extension ClipItem {
    /// Every entry is in exactly one: a text that is only a link or a color counts as that.
    public var category: ClipCategory {
        switch kind {
        case .image: return .images
        case .files: return .files
        case .text:
            guard isCut != true, let text, text.utf8.count <= 2048 else { return .text }
            return Self.isLink(text) ? .links : color != nil ? .colors : .text
        }
    }

    /// The color a text such as `#F6BC45` or `rgb(246, 188, 69)` stands for.
    public var color: ClipColor? {
        // Longer than any way to write one, with room for the space around it.
        guard kind == .text, let text, text.utf8.count <= 64 else { return nil }
        return ClipColor(text)
    }

    static func isLink(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.contains(where: \.isWhitespace) else { return false }
        if text.hasPrefix("www.") { return text.dropFirst(4).contains(".") }
        if text.hasPrefix("mailto:") { return text.contains("@") }
        guard let mark = text.range(of: "://"), mark.upperBound < text.endIndex, let first = text.first, first.isASCII, first.isLetter
        else { return false }
        return text[..<mark.lowerBound].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }
    }
}

/// Parts from 0 to 1, in sRGB.
public struct ClipColor: Equatable, Sendable {
    public var red, green, blue, alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    /// Reads the ways to write a color that design tools and style sheets use, if there is nothing else in the text.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("#") { self.init(hex: text.dropFirst()) } else { self.init(function: text) }
    }

    private init?(hex: Substring) {
        let digits = hex.compactMap { $0.isASCII ? $0.hexDigitValue.map(Double.init) : nil }
        guard digits.count == hex.count else { return nil }
        var parts: [Double]
        switch digits.count {
        // Four digits alone are more likely the number of something.
        case 4 where hex.allSatisfy(\.isNumber): return nil
        case 3, 4: parts = digits.map { $0 / 15 }
        case 6, 8: parts = stride(from: 0, to: digits.count, by: 2).map { (digits[$0] * 16 + digits[$0 + 1]) / 255 }
        default: return nil
        }
        if parts.count == 3 { parts.append(1) }
        self.init(red: parts[0], green: parts[1], blue: parts[2], alpha: parts[3])
    }

    private init?(function text: String) {
        guard text.hasSuffix(")"), let open = text.firstIndex(of: "("),
              ["rgb", "rgba", "hsl", "hsla"].contains(text[..<open]) else { return nil }
        let parts = text[text.index(after: open)...].dropLast().split { " ,/".contains($0) }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        /// A share is 1 for 100% and for `whole`.
        func share(_ part: Substring, of whole: Double) -> Double? {
            let isPercent = part.hasSuffix("%")
            guard let number = Double(isPercent ? part.dropLast() : part), number.isFinite else { return nil }
            return min(max(number / (isPercent ? 100 : whole), 0), 1)
        }
        guard let alpha = parts.count == 4 ? share(parts[3], of: 1) : 1 else { return nil }
        if text.hasPrefix("rgb") {
            guard let red = share(parts[0], of: 255), let green = share(parts[1], of: 255), let blue = share(parts[2], of: 255)
            else { return nil }
            self.init(red: red, green: green, blue: blue, alpha: alpha)
        } else {
            guard let degrees = Double(parts[0].hasSuffix("deg") ? parts[0].dropLast(3) : parts[0]), degrees.isFinite,
                  let saturation = share(parts[1], of: 100), let lightness = share(parts[2], of: 100) else { return nil }
            let turn = degrees.truncatingRemainder(dividingBy: 360), hue = turn < 0 ? turn + 360 : turn
            func part(_ n: Double) -> Double {
                let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
                return lightness - saturation * min(lightness, 1 - lightness) * max(-1, min(k - 3, 9 - k, 1))
            }
            self.init(red: part(0), green: part(8), blue: part(4), alpha: alpha)
        }
    }
}
