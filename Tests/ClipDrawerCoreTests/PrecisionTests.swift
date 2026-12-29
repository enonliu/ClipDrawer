import XCTest
@testable import ClipDrawerCore

final class PrecisionTests: XCTestCase {
    /// White, 100 x 80, with a gray card at (30, 20) that is 40 x 30, and a dark line of 10 x 4 in it at (40, 30).
    private func look<Result>(_ body: (PixelGrid) -> Result) -> Result {
        var pixels = [UInt8](repeating: 255, count: 100 * 80 * 4)
        func fill(_ left: Int, _ top: Int, _ width: Int, _ height: Int, _ value: UInt8) {
            for y in top..<(top + height) { for x in left..<(left + width) { for part in 0..<3 { pixels[(y * 100 + x) * 4 + part] = value } } }
        }
        fill(30, 20, 40, 30, 200)
        fill(40, 30, 10, 4, 20)
        // Not quite even, as in a compressed picture.
        fill(5, 5, 1, 1, 250)
        return pixels.withUnsafeBytes { body(PixelGrid(base: $0.baseAddress!, width: 100, height: 80, bytesPerRow: 400)) }
    }

    func testMeasuringFromOnePixel() {
        look { grid in
            XCTAssertEqual(grid.span(x: 10, y: 30, along: .horizontal), 0..<30, "from the edge of the picture to the card")
            XCTAssertEqual(grid.span(x: 32, y: 22, along: .horizontal), 30..<70, "the card")
            XCTAssertEqual(grid.span(x: 32, y: 22, along: .vertical), 20..<50)
            XCTAssertEqual(grid.span(x: 45, y: 25, along: .vertical), 20..<30, "between its top and the line")
            XCTAssertEqual(grid.span(x: 1, y: 5, along: .horizontal), 0..<100, "a slight speck does not count")
            XCTAssertNil(grid.span(x: 100, y: 5, along: .horizontal))
        }
    }

    /// 200 x 160, a gradient. On it a white card at (40, 30) of 100 x 80 with round corners, a soft shadow and a line of text.
    /// Right next to it a picture at (146, 30) of 40 x 80, and below a round button at (40, 124) of 70 x 21
    /// and a round photo with a ring at (145, 120) of 37 x 37.
    private func page<Result>(_ body: (PixelGrid) -> Result) -> Result {
        let width = 200, height = 160
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        func isInside(_ x: Int, _ y: Int, _ left: Int, _ top: Int, _ wide: Int, _ high: Int, round: Int) -> Bool {
            guard x >= left, x < left + wide, y >= top, y < top + high else { return false }
            let across = max(left + round - x, x - (left + wide - 1 - round), 0), down = max(top + round - y, y - (top + high - 1 - round), 0)
            return across * across + down * down <= round * (round + 1)
        }
        for y in 0..<height { for x in 0..<width {
            var color = [200 - x / 4, 210 - y / 4, 230]
            let away = max(40 - x, x - 139, 30 - y, y - 109, 0)
            if away < 10 { color = color.map { $0 - (10 - away) * 2 } }
            if isInside(x, y, 40, 30, 100, 80, round: 10) { color = [255, 255, 255] }
            if (60..<110).contains(x), (60..<68).contains(y), x % 5 != 0 { color = [30, 30, 30] }
            if isInside(x, y, 146, 30, 40, 80, round: 0) { color = [180, 60 + x % 7, 40 + y % 5] }
            if isInside(x, y, 40, 124, 70, 21, round: 10) { color = [20, 90, 220] }
            if isInside(x, y, 145, 120, 37, 37, round: 18) { color = [90, 90, 90] }
            if isInside(x, y, 147, 122, 33, 33, round: 16) { color = [x * 37 % 200, y * 53 % 200, (x + y) * 29 % 200] }
            for part in 0..<3 { pixels[(y * width + x) * 4 + part] = UInt8(color[part]) }
        } }
        return pixels.withUnsafeBytes { body(PixelGrid(base: $0.baseAddress!, width: width, height: height, bytesPerRow: width * 4)) }
    }

    func testFittingFindsWhatWasMeant() {
        let card = PixelGrid.Box(left: 40, top: 30, right: 140, bottom: 110), picture = PixelGrid.Box(left: 146, top: 30, right: 186, bottom: 110)
        let button = PixelGrid.Box(left: 40, top: 124, right: 110, bottom: 145), photo = PixelGrid.Box(left: 145, top: 120, right: 182, bottom: 157)
        page { grid in
            for (one, two, three, four) in [(0, 0, 0, 0), (-5, 6, 4, -3), (6, -5, -6, 7), (9, 9, 9, 9), (-8, -8, -8, -8)] {
                func near(_ box: PixelGrid.Box) -> PixelGrid.Box {
                    .init(left: box.left - one, top: box.top - min(two, 6), right: box.right + three, bottom: box.bottom + min(four, 6))
                }
                XCTAssertEqual(grid.fitted(near(card), reach: 14), card, "neither the shadow nor the text nor the picture beside it")
                XCTAssertEqual(grid.fitted(near(picture), reach: 14), picture)
                if one > -8 { XCTAssertEqual(grid.fitted(near(button), reach: 14), button, "round ends") }
                if abs(one) < 8 { XCTAssertEqual(grid.fitted(near(photo), reach: 14), photo, "round, with the ring") }
            }
            XCTAssertEqual(grid.fitted(.init(left: 58, top: 57, right: 113, bottom: 70), reach: 14), PixelGrid.Box(left: 61, top: 60, right: 110, bottom: 68), "text")
            XCTAssertEqual(grid.fitted(.init(left: 44, top: 20, right: 120, bottom: 100), edges: .left, reach: 14).left, 40)
            XCTAssertEqual(grid.fitted(.init(left: 44, top: 40, right: 120, bottom: 100), edges: .left, reach: 14), .init(left: 40, top: 40, right: 120, bottom: 100), "only one edge")
        }
    }

    func testFittingLeavesAloneWhatHasNothingInIt() {
        look { grid in
            let blank = PixelGrid.Box(left: 2, top: 60, right: 28, bottom: 78)
            XCTAssertEqual(grid.fitted(blank, reach: 5), blank)
            let card = PixelGrid.Box(left: 30, top: 20, right: 70, bottom: 50)
            XCTAssertEqual(grid.fitted(.init(left: 22, top: 12, right: 78, bottom: 58), reach: 14), card)
            XCTAssertEqual(grid.fitted(.init(left: 42, top: 26, right: 48, bottom: 40), reach: 4), PixelGrid.Box(left: 40, top: 30, right: 50, bottom: 34),
                           "out of what it cuts through")
            XCTAssertEqual(grid.fitted(.init(left: -5, top: -5, right: 200, bottom: 200), reach: 5).right, 100, "not beyond the picture")
        }
    }

    func testTheCrosshairFollowsSlowsAndComesBack() {
        let bounds = CGSize(width: 200, height: 100)
        var pointer = FinePointer(at: CGPoint(x: 50, y: 50))
        pointer.move(to: CGPoint(x: 60, y: 50), in: bounds)
        XCTAssertEqual(pointer.point, CGPoint(x: 60, y: 50))
        XCTAssertFalse(pointer.isFine)
        pointer.move(to: CGPoint(x: 80, y: 50), speed: 0.5, in: bounds)
        XCTAssertEqual(pointer.point, CGPoint(x: 70, y: 50))
        XCTAssertTrue(pointer.isFine)
        pointer.move(to: CGPoint(x: 83, y: 52), in: bounds)
        XCTAssertEqual(pointer.point, CGPoint(x: 70, y: 50), "a hand that lets go does not shift it")
        pointer.move(to: CGPoint(x: 100, y: 52), in: bounds)
        XCTAssertEqual(pointer.point, CGPoint(x: 100, y: 52), "back with the mouse")
        XCTAssertFalse(pointer.isFine)
        pointer.nudge(x: -1, y: 0, in: bounds)
        XCTAssertEqual(pointer.point, CGPoint(x: 99, y: 52))
        XCTAssertTrue(pointer.isFine)
        pointer.nudge(x: -500, y: 500, in: bounds)
        XCTAssertEqual(pointer.point, CGPoint(x: 0, y: 100), "stays on the screen")
    }
}
