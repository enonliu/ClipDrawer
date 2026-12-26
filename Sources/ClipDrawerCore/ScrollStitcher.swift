/// One picture of a region while its content scrolls. Pixels are 4 bytes each, rows from the top.
public struct ScrollFrame: Sendable {
    public let width: Int
    public let height: Int
    let pixels: [UInt8]
    /// Every row as the brightness of `buckets` stretches, enough to recognize it further up.
    let rows: [UInt8]
    static let buckets = 96

    public init?(width: Int, height: Int, pixels: [UInt8]) {
        guard width >= 8, height >= 8, pixels.count == width * height * 4 else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
        // The right edge is left out: an overlay scroll bar moves against the content.
        let used = max(width - max(width / 25, 1), 1), buckets = Self.buckets
        var rows = [UInt8](repeating: 0, count: height * buckets)
        pixels.withUnsafeBufferPointer { pixels in
            rows.withUnsafeMutableBufferPointer { rows in
                for y in 0..<height {
                    for bucket in 0..<buckets {
                        let from = bucket * used / buckets, to = max((bucket + 1) * used / buckets, from + 1)
                        var sum = 0
                        for x in from..<to {
                            let p = (y * width + x) * 4
                            sum += Int(pixels[p]) + 2 * Int(pixels[p + 1]) + Int(pixels[p + 2])
                        }
                        rows[y * buckets + bucket] = UInt8(sum / (4 * (to - from)))
                    }
                }
            }
        }
        self.rows = rows
    }
}

/// Joins pictures of a scrolling region into one tall picture.
public struct ScrollStitcher: Sendable {
    public enum Outcome: Equatable, Sendable {
        case unchanged, extended
        /// Nothing in the picture was recognized, usually because the page moved too far at once.
        case lost
        /// The picture reached its greatest height.
        case full
    }

    public let width: Int
    public private(set) var pixels: [UInt8]
    public var height: Int { pixels.count / (width * 4) }
    private let maxHeight: Int
    /// The last recognized picture, and how far down the page its top is.
    private var last: ScrollFrame
    private var position = 0

    public init(first: ScrollFrame, maxHeight: Int = 24_000) {
        width = first.width
        pixels = first.pixels
        last = first
        self.maxHeight = max(maxHeight, first.height)
    }

    public mutating func add(_ frame: ScrollFrame) -> Outcome {
        guard frame.width == last.width, frame.height == last.height else { return .lost }
        let fixed = Self.fixedRows(last, frame)
        guard fixed.top + fixed.bottom < frame.height else { return .unchanged }
        guard let moved = Self.movement(from: last, to: frame, top: fixed.top, bottom: fixed.bottom) else { return .lost }
        last = frame
        // Scrolled back past the start; what is above was never asked for.
        position += moved
        let end = position + frame.height
        guard end > height else { return .unchanged }
        guard height < maxHeight else { return .full }
        // Rows that stay in place at the bottom, such as a toolbar, are replaced by what came
        // out from under them, and appear once, at the very end.
        let from = height - fixed.bottom - position
        guard from >= 0 else { return .lost }
        let stride = width * 4
        let take = min(frame.height, maxHeight - position)
        guard take > from else { return .full }
        pixels.removeLast(fixed.bottom * stride)
        pixels.append(contentsOf: frame.pixels[(from * stride)..<(take * stride)])
        return take < frame.height ? .full : .extended
    }

    /// Rows at the top and bottom that did not change between two pictures.
    static func fixedRows(_ a: ScrollFrame, _ b: ScrollFrame) -> (top: Int, bottom: Int) {
        func same(_ y: Int) -> Bool {
            for i in (y * ScrollFrame.buckets)..<((y + 1) * ScrollFrame.buckets)
            where abs(Int(a.rows[i]) - Int(b.rows[i])) > 3 { return false }
            return true
        }
        var top = 0, bottom = 0
        while top < a.height, same(top) { top += 1 }
        while bottom < a.height - top, same(a.height - 1 - bottom) { bottom += 1 }
        return (top, bottom)
    }

    /// How many rows the content moved up between two pictures, or nil when that cannot be told.
    static func movement(from a: ScrollFrame, to b: ScrollFrame, top: Int, bottom: Int) -> Int? {
        let buckets = ScrollFrame.buckets, end = a.height - bottom, span = end - top
        guard span >= 8 else { return nil }

        // How much a row stands out from the page around it. Blank rows match anywhere, so they prove nothing.
        var mean = [Int](repeating: 0, count: buckets)
        for y in top..<end { for x in 0..<buckets { mean[x] += Int(a.rows[y * buckets + x]) } }
        for x in 0..<buckets { mean[x] /= span }
        func detail(_ frame: ScrollFrame) -> [Int] {
            var result = [Int](repeating: 0, count: frame.height)
            for y in top..<end {
                var sum = 0
                for x in 0..<buckets { sum += abs(Int(frame.rows[y * buckets + x]) - mean[x]) }
                result[y] = sum
            }
            return result
        }
        let detailA = detail(a), detailB = detail(b)

        // The most telling rows of every stretch of the new picture.
        let stretches = min(80, max(span / 4, 1))
        var probes: [Int] = []
        for part in 0..<stretches {
            let range = (top + part * span / stretches)..<(top + (part + 1) * span / stretches)
            probes += range.sorted { detailB[$0] > detailB[$1] }.prefix(3)
        }
        let total = probes.reduce(0) { $0 + detailB[$1] }
        guard total > 0 else { return nil }

        /// 0 for identical content, around 1 for unrelated content.
        func difference(_ moved: Int, _ rows: [Int]) -> Double? {
            var difference = 0, weight = 0, seen = 0
            a.rows.withUnsafeBufferPointer { old in
                b.rows.withUnsafeBufferPointer { new in
                    for y in rows where y + moved >= top && y + moved < end {
                        let p = (y + moved) * buckets, q = y * buckets
                        var sum = 0
                        for x in 0..<buckets { sum += abs(Int(old[p + x]) - Int(new[q + x])) }
                        difference += sum
                        weight += detailA[y + moved] + detailB[y]
                        seen += detailB[y]
                    }
                }
            }
            // Too little in common to be sure.
            guard weight > 0, seen * 10 >= total else { return nil }
            return Double(difference) / Double(weight) * 2
        }

        var best: (moved: Int, score: Double)?
        let furthest = span - max(span / 12, 4)
        for distance in 1...max(furthest, 1) {
            for moved in [distance, -distance] {
                guard let score = difference(moved, probes) else { continue }
                // Repeating content matches at several distances; the shortest one is the likeliest.
                if best == nil || score < best!.score - 0.02 { best = (moved, score) }
            }
        }
        guard let best, best.score < 0.25, let check = difference(best.moved, Array(top..<end)), check < 0.25 else { return nil }
        return best.moved
    }
}
