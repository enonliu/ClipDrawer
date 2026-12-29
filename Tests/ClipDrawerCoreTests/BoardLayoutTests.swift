import XCTest
@testable import ClipDrawerCore

final class BoardLayoutTests: XCTestCase {
    private let other = CGRect(x: 100, y: 100, width: 200, height: 100)

    func testLiningUpWhileMoving() {
        let near = BoardLayout.snapped(CGRect(x: 304, y: 97, width: 50, height: 60), to: [other], reach: 6)
        XCTAssertEqual(near.rect, CGRect(x: 300, y: 100, width: 50, height: 60), "beside it, with the tops level")
        XCTAssertEqual(near.guides, [.init(isUpright: true, place: 300), .init(isUpright: false, place: 100)])
        let middle = BoardLayout.snapped(CGRect(x: 178, y: 400, width: 50, height: 60), to: [other], reach: 6)
        XCTAssertEqual(middle.rect.midX, 200)
        XCTAssertEqual(middle.guides, [.init(isUpright: true, place: 200)])
        let far = CGRect(x: 420, y: 420, width: 50, height: 60)
        XCTAssertEqual(BoardLayout.snapped(far, to: [other], reach: 6).rect, far)
        XCTAssertEqual(BoardLayout.snapped(near.rect.offsetBy(dx: 1, dy: 0), to: [other], reach: 0).rect.minX, 301, "not at all")
    }

    func testResizingKeepsTheShape() {
        let rect = CGRect(x: 0, y: 0, width: 200, height: 100)
        XCTAssertEqual(BoardLayout.resized(rect, .bottomRight, to: CGPoint(x: 400, y: 200), others: [], reach: 0, shortest: 20).rect,
                       CGRect(x: 0, y: 0, width: 400, height: 200))
        XCTAssertEqual(BoardLayout.resized(rect, .topLeft, to: CGPoint(x: 100, y: 50), others: [], reach: 0, shortest: 20).rect,
                       CGRect(x: 100, y: 50, width: 100, height: 50), "the opposite corner stays")
        XCTAssertEqual(BoardLayout.resized(rect, .bottomRight, to: CGPoint(x: -50, y: -50), others: [], reach: 0, shortest: 20).rect,
                       CGRect(x: 0, y: 0, width: 40, height: 20), "never turned over")
        let wide = BoardLayout.resized(rect, .bottomRight, to: CGPoint(x: 296, y: 148), others: [CGRect(x: 100, y: 500, width: 200, height: 9)],
                                       reach: 6, shortest: 20)
        XCTAssertEqual(wide.rect, CGRect(x: 0, y: 0, width: 300, height: 150), "as far as the other reaches")
        XCTAssertEqual(wide.guides, [.init(isUpright: true, place: 300)])
    }

    func testLiningThemAllUp() {
        let rects = [CGRect(x: 500, y: 40, width: 100, height: 50), CGRect(x: 10, y: 90, width: 60, height: 200)]
        XCTAssertEqual(BoardLayout.lined(rects, down: false, gap: 10),
                       [CGRect(x: 80, y: 40, width: 100, height: 50), CGRect(x: 10, y: 40, width: 60, height: 200)], "from left to right")
        XCTAssertEqual(BoardLayout.lined(rects, down: true, gap: 10),
                       [CGRect(x: 10, y: 40, width: 100, height: 50), CGRect(x: 10, y: 100, width: 60, height: 200)])
        XCTAssertEqual(BoardLayout.lined([], down: true, gap: 10), [])
        XCTAssertNil(BoardLayout.bounds([]))
    }
}
