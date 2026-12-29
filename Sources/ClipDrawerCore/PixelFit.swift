/// Moves a selection that was drawn roughly onto what was meant: the outline of a card, a button or a picture, or text.
///
/// An outline is four straight edges that belong together. An edge is where neighboring pixels differ clearly along most of
/// a line. Backgrounds with a gradient and soft shadows change by too little from pixel to pixel to count.
extension PixelGrid {
    /// How much red, green and blue change together at an edge. The shadow of a window changes by less from pixel to pixel.
    private static let step = 10
    /// The part of each side that has to be an edge. Round corners take their share.
    private static let coverage = 0.55
    /// Edges to choose from, for each side.
    private static let choices = 24

    private func differs(_ x: Int, _ y: Int, _ otherX: Int, _ otherY: Int) -> Bool {
        let one = color(x, y), other = color(otherX, otherY)
        return abs(one.0 - other.0) + abs(one.1 - other.1) + abs(one.2 - other.2) >= Self.step
    }

    /// The box around what was meant with `box`, or `box` itself when there is nothing to go by. `reach` is how far off, in
    /// pixels, its sides may be. Only `edges` move. Doing it again changes nothing.
    public func fitted(_ box: Box, edges: Edges = .all, reach: Int) -> Box {
        let box = Box(left: max(box.left, 0), top: max(box.top, 0), right: min(box.right, width), bottom: min(box.bottom, height))
        guard box.right - box.left > 2, box.bottom - box.top > 2 else { return box }
        let outline = outline(near: box, edges, reach), content = content(of: box, edges, reach)
        guard let outline else { return content ?? box }
        guard let content else { return outline }
        // Whichever is clearly nearer. An outline is more often meant.
        return Double(distance(box, content)) * 2 < Double(distance(box, outline)) ? content : outline
    }

    private func distance(_ one: Box, _ other: Box) -> Int {
        abs(one.left - other.left) + abs(one.top - other.top) + abs(one.right - other.right) + abs(one.bottom - other.bottom)
    }

    // MARK: Outline

    /// A line between two rows or columns, at which the picture changes in many places.
    private struct Line {
        /// The first row or column after it.
        var place: Int
        /// Where counting starts, and how many changes there are up to each place from there.
        var start: Int
        var counts: [Int32]

        func covered(_ from: Int, _ to: Int) -> Double {
            to > from ? Double(counts[to - start] - counts[from - start]) / Double(to - from) : 0
        }

        /// Going inward from one end: how long until it begins, as at a round corner, and the longest gap after that.
        func gaps(_ from: Int, _ to: Int, atEnd: Bool, within zone: Int) -> (corner: Int, hole: Int) {
            var corner: Int?, hole = 0, run = 0
            for offset in 0..<min(zone, to - from) {
                let index = (atEnd ? to - 1 - offset : from + offset) - start
                if counts[index + 1] > counts[index] {
                    if corner == nil { corner = offset } else { hole = max(hole, run) }
                    run = 0
                } else { run += 1 }
            }
            return (corner ?? run, corner == nil ? 0 : max(hole, run))
        }
    }

    /// The lines within reach of `place`, as far as they may go.
    private func lines(upright: Bool, near place: Int, from: Int, to: Int, _ reach: Int, least: Int, fixed: Bool) -> [Line] {
        let end = upright ? width : height
        var found: [Line] = []
        for place in fixed ? place...place : max(place - reach, 0)...min(place + reach, end) {
            var counts = [Int32](repeating: 0, count: to - from + 1), sum: Int32 = 0
            // The edge of the picture ends everything.
            let isEnd = place == 0 || place == end
            for other in from..<to {
                if isEnd || fixed || (upright ? differs(place - 1, other, place, other) : differs(other, place - 1, other, place)) { sum += 1 }
                counts[other - from + 1] = sum
            }
            if Int(sum) >= least { found.append(Line(place: place, start: from, counts: counts)) }
        }
        guard found.count > Self.choices else { return found }
        return Array(found.sorted { $0.counts.last! > $1.counts.last! }.prefix(Self.choices))
    }

    /// Sides that belong to different things leave gaps, or do not end where they meet. 0 when all fits.
    private func mismatch(_ box: Box, _ left: Line, _ top: Line, _ right: Line, _ bottom: Line, _ reach: Int) -> Double {
        let zone = 2 * reach, much = Double(reach) * 2 / 7
        var sum = 0.0
        for (upright, atRight) in [(left, false), (right, true)] {
            for (level, atBottom) in [(top, false), (bottom, true)] {
                let one = upright.gaps(box.top, box.bottom, atEnd: atBottom, within: zone), other = level.gaps(box.left, box.right, atEnd: atRight, within: zone)
                sum += min(Double(abs(one.corner - other.corner)) / much, 1) + min(Double(max(one.hole, other.hole)) / much, 1)
            }
        }
        return sum / 8 * 0.6
    }

    private func outline(near box: Box, _ edges: Edges, _ reach: Int) -> Box? {
        // A side cannot move past the middle.
        let across = min(reach, (box.right - box.left) / 2 - 1), down = min(reach, (box.bottom - box.top) / 2 - 1)
        guard across > 0, down > 0 else { return nil }
        let from = (x: max(box.left - across, 0), y: max(box.top - down, 0)), to = (x: min(box.right + across, width), y: min(box.bottom + down, height))
        let leastDown = Int(Double(box.bottom - box.top - 2 * down) * Self.coverage), leastAcross = Int(Double(box.right - box.left - 2 * across) * Self.coverage)
        func upright(_ place: Int, _ edge: Edges) -> [Line] {
            lines(upright: true, near: place, from: from.y, to: to.y, across, least: max(leastDown, 2), fixed: !edges.contains(edge))
        }
        func level(_ place: Int, _ edge: Edges) -> [Line] {
            lines(upright: false, near: place, from: from.x, to: to.x, down, least: max(leastAcross, 2), fixed: !edges.contains(edge))
        }
        let lefts = upright(box.left, .left), rights = upright(box.right, .right), tops = level(box.top, .top), bottoms = level(box.bottom, .bottom)
        var best: (box: Box, score: Double, lines: (Line, Line, Line, Line))?
        for top in tops {
            for bottom in bottoms where bottom.place > top.place + 2 {
                for left in lefts {
                    let ofLeft = left.covered(top.place, bottom.place)
                    guard ofLeft >= Self.coverage else { continue }
                    for right in rights where right.place > left.place + 2 {
                        let sides = [ofLeft, right.covered(top.place, bottom.place), top.covered(left.place, right.place), bottom.covered(left.place, right.place)]
                        guard sides.allSatisfy({ $0 >= Self.coverage }) else { continue }
                        let found = Box(left: left.place, top: top.place, right: right.place, bottom: bottom.place)
                        let far = Double(abs(found.left - box.left) + abs(found.right - box.right)) / Double(across)
                            + Double(abs(found.top - box.top) + abs(found.bottom - box.bottom)) / Double(down)
                        var score = sides.reduce(0, +) / 4 - 0.35 * far / 4
                        guard score > best?.score ?? -1 else { continue }
                        score -= mismatch(found, left, top, right, bottom, reach)
                        if score > best?.score ?? -1 { best = (found, score, (left, top, right, bottom)) }
                    }
                }
            }
        }
        let border = max(reach / 12, 2)
        if edges == .all, let pill = pill(near: box, tops, bottoms, across, down, border: border), pill.score > best?.score ?? -1 { return pill.box }
        guard var found = best?.box, let chosen = best?.lines else { return nil }
        // A border is part of it, and so is a column that is only partly covered.
        func outer(_ all: [Line], _ line: Line, _ sign: Int, _ from: Int, _ to: Int) -> Int {
            let enough = line.covered(from, to) * 0.8
            return all.filter { ($0.place - line.place) * sign > 0 && ($0.place - line.place) * sign <= border && $0.covered(from, to) >= enough }
                .map(\.place).max { $0 * sign < $1 * sign } ?? line.place
        }
        found = Box(left: outer(lefts, chosen.0, -1, found.top, found.bottom), top: outer(tops, chosen.1, -1, found.left, found.right),
                    right: outer(rights, chosen.2, 1, found.top, found.bottom), bottom: outer(bottoms, chosen.3, 1, found.left, found.right))
        return found
    }

    /// The straight part of a line around `middle`, over specks.
    private func run(of line: Line, around middle: Int) -> Range<Int>? {
        let end = line.start + line.counts.count - 1, speck = 3
        func isOn(_ place: Int) -> Bool { line.counts[place - line.start + 1] > line.counts[place - line.start] }
        guard middle >= line.start, middle < end else { return nil }
        var from = middle, to = middle, off = 0, place = middle
        while place >= line.start, off <= speck { if isOn(place) { from = place; off = 0 } else { off += 1 }; place -= 1 }
        place = middle
        off = 0
        while place < end, off <= speck { if isOn(place) { to = place + 1; off = 0 } else { off += 1 }; place += 1 }
        return to - from > 2 ? from..<to : nil
    }

    /// The first change along a row, or the outer one of a border.
    private func outermost(_ places: some Sequence<Int>, _ row: Int, _ border: Int) -> Int? {
        var found: Int?
        for place in places {
            if let found, abs(place - found) > border { return found }
            if differs(place - 1, row, place, row) { found = place }
        }
        return found
    }

    /// Two level lines of the same length with an arc at each end, whose sides are too short to be found as lines.
    private func pill(near box: Box, _ tops: [Line], _ bottoms: [Line], _ across: Int, _ down: Int, border: Int) -> (box: Box, score: Double)? {
        let middle = (box.left + box.right) / 2
        let above = tops.compactMap { line in run(of: line, around: middle).map { (line.place, $0) } }
        let below = bottoms.compactMap { line in run(of: line, around: middle).map { (line.place, $0) } }
        var best: (box: Box, score: Double)?
        for (top, upper) in above {
            for (bottom, lower) in below where bottom - top > 7 && abs(upper.lowerBound - lower.lowerBound) <= 4 && abs(upper.upperBound - lower.upperBound) <= 4 {
                let row = (top + bottom) / 2, round = (bottom - top) / 2 + 3
                let from = min(upper.lowerBound, lower.lowerBound), to = max(upper.upperBound, lower.upperBound)
                // The outermost points of the arcs are halfway down.
                guard let left = outermost((max(from - round, 1)...max(from, 1)).reversed(), row, border),
                      let right = outermost(min(to, width - 1)...min(to + round, width - 1), row, border),
                      from - left >= round / 3, abs((from - left) - (right - to)) <= 4,
                      abs(left - box.left) <= across, abs(right - box.right) <= across else { continue }
                let far = Double(abs(left - box.left) + abs(right - box.right)) / Double(across) + Double(abs(top - box.top) + abs(bottom - box.bottom)) / Double(down)
                let score = 1 - 0.35 * far / 4
                if score > best?.score ?? -1 { best = (Box(left: left, top: top, right: right, bottom: bottom), score) }
            }
        }
        return best
    }

    // MARK: Content

    /// Nothing begins or ends along this row or column, and nothing changes from the one before it in the given direction.
    private func isEven(row: Int, _ box: Box) -> Bool {
        for x in box.left + 1..<box.right where differs(x - 1, row, x, row) { return false }
        return true
    }

    private func isEven(column: Int, _ box: Box) -> Bool {
        for y in box.top + 1..<box.bottom where differs(column, y - 1, column, y) { return false }
        return true
    }

    private func isSame(row: Int, as other: Int, _ box: Box) -> Bool {
        for x in box.left..<box.right where differs(x, row, x, other) { return false }
        return true
    }

    private func isSame(column: Int, as other: Int, _ box: Box) -> Bool {
        for y in box.top..<box.bottom where differs(column, y, other, y) { return false }
        return true
    }

    /// Out of what the sides cut through, then in over even space. nil when a side finds no even space within reach.
    private func content(of box: Box, _ edges: Edges, _ reach: Int) -> Box? {
        let start = box
        var box = box
        func first(_ range: some Sequence<Int>, _ fits: (Int) -> Bool) -> Int? { range.first(where: fits) }
        if edges.contains(.top) {
            guard let row = first((max(start.top - reach, 0)...start.top).reversed(), { isEven(row: $0, start) }) else { return nil }
            box.top = row
        }
        if edges.contains(.bottom) {
            guard let row = first(start.bottom - 1..<min(start.bottom + reach, height), { isEven(row: $0, start) }) else { return nil }
            box.bottom = row + 1
        }
        if edges.contains(.left) {
            guard let column = first((max(start.left - reach, 0)...start.left).reversed(), { isEven(column: $0, start) }) else { return nil }
            box.left = column
        }
        if edges.contains(.right) {
            guard let column = first(start.right - 1..<min(start.right + reach, width), { isEven(column: $0, start) }) else { return nil }
            box.right = column + 1
        }
        // Twice, because what one side no longer includes may have held back another.
        for _ in 0..<2 {
            if edges.contains(.top), let row = first(box.top..<box.bottom, { !isEven(row: $0, box) || ($0 > box.top && !isSame(row: $0, as: $0 - 1, box)) }) { box.top = row }
            if edges.contains(.bottom), let row = first((box.top..<box.bottom).reversed(), { !isEven(row: $0, box) || ($0 < box.bottom - 1 && !isSame(row: $0, as: $0 + 1, box)) }) { box.bottom = row + 1 }
            if edges.contains(.left), let column = first(box.left..<box.right, { !isEven(column: $0, box) || ($0 > box.left && !isSame(column: $0, as: $0 - 1, box)) }) { box.left = column }
            if edges.contains(.right), let column = first((box.left..<box.right).reversed(), { !isEven(column: $0, box) || ($0 < box.right - 1 && !isSame(column: $0, as: $0 + 1, box)) }) { box.right = column + 1 }
        }
        guard box.right - box.left > 2, box.bottom - box.top > 2 else { return nil }
        // Every side has to be where something begins, and not just where the search ended.
        if edges.contains(.top), box.top > 0, isSame(row: box.top, as: box.top - 1, box) { return nil }
        if edges.contains(.bottom), box.bottom < height, isSame(row: box.bottom - 1, as: box.bottom, box) { return nil }
        if edges.contains(.left), box.left > 0, isSame(column: box.left, as: box.left - 1, box) { return nil }
        if edges.contains(.right), box.right < width, isSame(column: box.right - 1, as: box.right, box) { return nil }
        return box
    }
}
