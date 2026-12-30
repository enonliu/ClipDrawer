import Foundation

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
        if edges == .all, let round = round(near: box, tops, bottoms, reach), round.score > best?.score ?? -1 { return round.box }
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

    // MARK: Round things

    /// A point on a circle of size 1, starting at the right and going around downward.
    private static let directions: [(x: Double, y: Double)] = (0..<32).map {
        let angle = Double($0) * .pi / 16
        return (cos(angle), sin(angle))
    }
    /// Without the points that lie on the straight sides.
    private static let rightward = directions.filter { $0.x > 0.05 }
    // Not in one declaration with the other: Swift 6 then takes the first closure for both.
    private static let leftward = directions.filter { $0.x < -0.05 }

    private func change(_ x: Double, _ y: Double, _ otherX: Double, _ otherY: Double) -> Int? {
        let column = Int(x.rounded(.down)), row = Int(y.rounded(.down)), otherColumn = Int(otherX.rounded(.down)), otherRow = Int(otherY.rounded(.down))
        guard column >= 0, row >= 0, column < width, row < height, otherColumn >= 0, otherRow >= 0, otherColumn < width, otherRow < height else { return nil }
        let one = color(column, row), other = color(otherColumn, otherRow)
        return abs(one.0 - other.0) + abs(one.1 - other.1) + abs(one.2 - other.2)
    }

    /// The part of an arc where something ends: a change right at it, and next to none outside of it. A photo changes everywhere.
    private func arc(_ directions: [(x: Double, y: Double)], x: Double, y: Double, radius: Double, atLeast least: Double) -> Double {
        var missing = Int(Double(directions.count) * (1 - least)), found = 0
        for way in directions {
            func edge(_ inner: Double, _ outer: Double) -> Int? {
                change(x + way.x * (radius + inner), y + way.y * (radius + inner), x + way.x * (radius + outer), y + way.y * (radius + outer))
            }
            if let here = edge(-1, 1), here >= Self.step, let outside = edge(1.5, 3.5), outside * 2 < here { found += 1; continue }
            missing -= 1
            if missing < 0 { return 0 }
        }
        return Double(found) / Double(directions.count)
    }

    /// How much changes along a circle in all, counting only where something ends.
    private func strength(x: Double, y: Double, radius: Double) -> Int {
        Self.directions.reduce(0) { sum, way in
            func edge(_ inner: Double, _ outer: Double) -> Int {
                change(x + way.x * (radius + inner), y + way.y * (radius + inner), x + way.x * (radius + outer), y + way.y * (radius + outer)) ?? 0
            }
            let here = min(edge(-0.7, 0.7), 40)
            return here >= Self.step && edge(1.5, 3.5) * 2 < here ? sum + here : sum
        }
    }

    private static func worth(_ share: Double) -> Double { 1 - 0.3 * (1 - share) }

    /// Coming from outside, where most of the rows or columns around the middle meet the first change.
    private func start(_ places: some Sequence<Int>, upright: Bool, around middle: Int, sign: Int) -> Int? {
        var votes: [Int: Int] = [:]
        for other in middle - 1...middle + 1 {
            let changes = places.map { place in
                (place, change: upright ? change(Double(place - 1), Double(other), Double(place), Double(other)) ?? 0
                    : change(Double(other), Double(place - 1), Double(other), Double(place)) ?? 0)
            }
            let most = changes.map(\.change).max() ?? 0
            // A shadow outside of it changes less.
            guard most >= Self.step, let first = changes.first(where: { $0.change * 5 >= min(most, 60) * 2 && $0.change >= Self.step }) else { continue }
            votes[first.0, default: 0] += 1
        }
        return votes.max { ($0.value, $0.key * sign) < ($1.value, $1.key * sign) }?.key
    }

    /// Something with half circles for ends, or a circle.
    private func round(near box: Box, _ tops: [Line], _ bottoms: [Line], _ reach: Int) -> (box: Box, score: Double)? {
        let size = (across: box.right - box.left, down: box.bottom - box.top)
        let across = Double(min(reach, size.across / 2 - 1)), down = Double(min(reach, size.down / 2 - 1))
        var best: (box: Box, score: Double)?
        func far(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> Double {
            let sides = abs(left - Double(box.left)) + abs(right - Double(box.right)), ends = abs(top - Double(box.top)) + abs(bottom - Double(box.bottom))
            return 0.35 * (sides / across + ends / down) / 4
        }
        // With straight sides above and below, those say how large the arcs are.
        for top in tops {
            for bottom in bottoms where bottom.place - top.place > 7 && bottom.place - top.place < size.across + 2 * reach {
                guard 1 - far(Double(box.left), Double(top.place), Double(box.right), Double(bottom.place)) > best?.score ?? 0 else { continue }
                let radius = Double(bottom.place - top.place) / 2, y = Double(top.place) + radius
                func end(_ place: Int, _ directions: [(x: Double, y: Double)], _ sign: Double) -> (place: Double, share: Double)? {
                    var best: (place: Double, share: Double, score: Double)?
                    for offset in stride(from: -across, through: across, by: 1) {
                        let side = Double(place) + offset
                        let share = arc(directions, x: side - sign * radius, y: y, radius: radius, atLeast: 0.7)
                        guard share > 0 else { continue }
                        let score = share - 0.35 * abs(offset) / across
                        if score > best?.score ?? -1 { best = (side, share, score) }
                    }
                    return best.map { ($0.place, $0.share) }
                }
                guard let left = end(box.left, Self.leftward, -1), let right = end(box.right, Self.rightward, 1), right.place - left.place > 2 * radius + 1 else { continue }
                let from = Int(left.place + radius), to = Int(right.place - radius)
                guard to > from, from >= top.start, to < top.start + top.counts.count, from >= bottom.start, to < bottom.start + bottom.counts.count else { continue }
                let straight = min(top.covered(from, to), bottom.covered(from, to))
                guard straight >= 0.8 || to - from < 6 else { continue }
                let score = Self.worth((left.share + right.share) / 2) - far(left.place, Double(top.place), right.place, Double(bottom.place))
                if score > best?.score ?? -1 {
                    best = (Box(left: Int(left.place), top: top.place, right: Int(right.place), bottom: bottom.place), score)
                }
            }
        }
        var isCircle = false
        // Every circle about there. Large ones would take too long, and are rare.
        let most = max(size.across, size.down), least = min(size.across, size.down)
        if most <= 12 * reach, most - least <= 2 * Int(min(across, down)) {
            var circle: (x: Double, y: Double, radius: Double, score: Double)?
            func attempt(_ x: Double, _ y: Double, _ radius: Double) {
                let edges = (x - radius, y - radius, x + radius, y + radius)
                guard abs(edges.0 - Double(box.left)) <= across, abs(edges.2 - Double(box.right)) <= across,
                      abs(edges.1 - Double(box.top)) <= down, abs(edges.3 - Double(box.bottom)) <= down else { return }
                let cost = far(edges.0, edges.1, edges.2, edges.3), score = max(circle?.score ?? 0, best?.score ?? 0)
                guard 1 - cost > score else { return }
                let share = arc(Self.directions, x: x, y: y, radius: radius, atLeast: 0.7)
                if share > 0, Self.worth(share) - cost > score { circle = (x, y, radius, Self.worth(share) - cost) }
            }
            let x = Double(box.left + box.right) / 2, y = Double(box.top + box.bottom) / 2, radius = Double(most + least) / 4
            for size in stride(from: max(radius - min(across, down), 4), through: radius + min(across, down), by: 1) {
                for sideways in stride(from: -across, through: across, by: 1.5) {
                    for ahead in stride(from: -down, through: down, by: 1.5) { attempt(x + sideways, y + ahead, size) }
                }
            }
            if let rough = circle {
                // In a shadow, or on the inside of a border, the change is weaker than at the edge itself.
                var strongest = 0
                for size in stride(from: -4, through: 3, by: 0.5) { for sideways in stride(from: -2.0, through: 2, by: 0.5) { for ahead in stride(from: -2.0, through: 2, by: 0.5) {
                    let strength = strength(x: rough.x + sideways, y: rough.y + ahead, radius: rough.radius + size)
                    if strength > strongest { strongest = strength; circle = (rough.x + sideways, rough.y + ahead, rough.radius + size, rough.score) }
                } } }
            }
            if let circle, circle.score > best?.score ?? 0 {
                isCircle = true
                best = (Box(left: Int((circle.x - circle.radius).rounded()), top: Int((circle.y - circle.radius).rounded()),
                            right: Int((circle.x + circle.radius).rounded()), bottom: Int((circle.y + circle.radius).rounded())), circle.score)
            }
        }
        guard var found = best else { return nil }
        // To the pixel, from outside.
        let row = (found.box.top + found.box.bottom) / 2, column = (found.box.left + found.box.right) / 2, near = isCircle ? 1 : 3
        guard row > 0, row < height - 1, column > 0, column < width - 1 else { return found }
        func rising(_ place: Int, _ end: Int) -> ClosedRange<Int> { min(max(place - near, 1), end - 1)...min(max(place + near, 1), end - 1) }
        if let left = start(rising(found.box.left, width), upright: true, around: row, sign: -1) { found.box.left = left }
        if let right = start(rising(found.box.right, width).reversed(), upright: true, around: row, sign: 1) { found.box.right = right }
        if let top = start(rising(found.box.top, height), upright: false, around: column, sign: -1) { found.box.top = top }
        if let bottom = start(rising(found.box.bottom, height).reversed(), upright: false, around: column, sign: 1) { found.box.bottom = bottom }
        return found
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
