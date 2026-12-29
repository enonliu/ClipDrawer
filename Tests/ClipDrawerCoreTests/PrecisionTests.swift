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

    func testFittingASelection() {
        let card = PixelGrid.Box(left: 30, top: 20, right: 70, bottom: 50)
        look { grid in
            XCTAssertEqual(grid.fitted(.init(left: 10, top: 10, right: 90, bottom: 75)), card, "in from around it")
            XCTAssertEqual(grid.fitted(card), PixelGrid.Box(left: 40, top: 30, right: 50, bottom: 34), "on to what is in it")
            XCTAssertEqual(grid.fitted(.init(left: 10, top: 10, right: 90, bottom: 75), edges: .left),
                           PixelGrid.Box(left: 30, top: 10, right: 90, bottom: 75), "only one edge")
            XCTAssertEqual(grid.fitted(.init(left: 42, top: 26, right: 48, bottom: 40)),
                           PixelGrid.Box(left: 40, top: 30, right: 50, bottom: 34), "out of what it cuts through")
            let blank = PixelGrid.Box(left: 2, top: 60, right: 90, bottom: 78)
            XCTAssertEqual(grid.fitted(blank), blank, "nothing there")
            XCTAssertEqual(grid.fitted(.init(left: -5, top: -5, right: 200, bottom: 200)), card, "beyond the picture")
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
