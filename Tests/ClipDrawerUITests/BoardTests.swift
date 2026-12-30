import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class BoardTests: XCTestCase {
    private func png(_ width: Int, _ height: Int, red: CGFloat, dpi: Double = 144) throws -> Data {
        let context = try XCTUnwrap(Images.context(width: width, height: height))
        context.setFillColor(CGColor(srgbRed: red, green: 0, blue: 1 - red, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(Images.payload(from: XCTUnwrap(context.makeImage()), dpi: dpi)?.png)
    }

    private func board() throws -> Board {
        let board = Board()
        XCTAssertTrue(board.add(try png(200, 100, red: 1), scale: 2))
        XCTAssertTrue(board.add(try png(100, 100, red: 0), scale: 2))
        return board
    }

    private func drag(_ board: Board, _ from: CGPoint, by offset: CGSize, isFree: Bool = true) {
        board.drag(from: from, to: from, fit: 0.5)
        board.drag(from: from, to: CGPoint(x: from.x + offset.width, y: from.y + offset.height), fit: 0.5, isFree: isFree)
        board.endDrag()
    }

    private func middle(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

    private func pixel(_ payload: ClipPayload, _ x: Int, _ y: Int) throws -> [Int] {
        let rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(payload.png)))
        var value = [0, 0, 0, 0]
        rep.getPixel(&value, atX: x, y: y)
        return value
    }

    func testPicturesGoSideBySide() throws {
        let board = try board()
        XCTAssertEqual(board.pieces[1].frame.minX - board.pieces[0].frame.maxX, Board.gap)
        XCTAssertEqual(board.pieces[1].frame.minY, board.pieces[0].frame.minY)
        XCTAssertEqual(board.selected, board.pieces[1].id)
        XCTAssertFalse(board.add(Data([1, 2, 3])))
        let payload = try XCTUnwrap(board.export())
        XCTAssertEqual([payload.width, payload.height], [324, 100])
        XCTAssertGreaterThan(try pixel(payload, 20, 50)[0], 240)
        XCTAssertEqual(try pixel(payload, 212, 50), [255, 255, 255, 255], "white between them")
        XCTAssertGreaterThan(try pixel(payload, 300, 50)[2], 240)
        board.isWhite = false
        XCTAssertEqual(try pixel(XCTUnwrap(board.export()), 212, 50)[3], 0)
    }

    func testPicturesOfAnOrdinaryScreenKeepTheirSize() throws {
        let board = Board()
        board.add(try png(200, 100, red: 1, dpi: 72))
        XCTAssertEqual(board.pieces[0].frame.size, CGSize(width: 400, height: 200), "as large as on screen")
        XCTAssertEqual(board.pictureSize, CGSize(width: 200, height: 100))
        board.add(try png(100, 100, red: 0), scale: 2)
        XCTAssertEqual(board.pictureSize, CGSize(width: 524, height: 200), "with a sharp one, all of it is sharp")
    }

    func testMovingLinesUpAndCanBeTakenBack() throws {
        let board = try board(), start = board.pieces[1].frame
        drag(board, middle(start), by: CGSize(width: -19, height: 7), isFree: false)
        XCTAssertEqual(board.pieces[1].frame.minX, board.pieces[0].frame.maxX, "right beside the other")
        XCTAssertEqual(board.pieces[1].frame.minY, start.minY)
        board.undo()
        XCTAssertEqual(board.pieces[1].frame, start)
        board.redo()
        XCTAssertEqual(board.pieces[1].frame.minX, board.pieces[0].frame.maxX)
        board.undo()
        drag(board, middle(start), by: CGSize(width: -19, height: 7))
        XCTAssertEqual(board.pieces[1].frame, start.offsetBy(dx: -19, dy: 7), "not with ⌘")
        XCTAssertFalse(board.canRedo)
        XCTAssertTrue(board.guides.isEmpty)
        XCTAssertTrue(board.handle(key: kVK_LeftArrow, isFar: true))
        XCTAssertEqual(board.pieces[1].frame.minX, start.minX - 29)
        for _ in 0..<4 { board.undo() }
        XCTAssertTrue(board.pieces.isEmpty)
        XCTAssertFalse(board.canUndo)
        XCTAssertNil(board.export())
    }

    func testResizingAtACorner() throws {
        let board = try board(), start = board.pieces[1].frame
        drag(board, CGPoint(x: start.maxX, y: start.maxY), by: CGSize(width: 100, height: 100))
        XCTAssertEqual(board.pieces[1].frame, CGRect(x: start.minX, y: start.minY, width: 200, height: 200))
    }

    func testOverlappingPictures() throws {
        let board = try board(), first = board.pieces[0].frame
        drag(board, middle(board.pieces[1].frame), by: CGSize(width: -174, height: 0))
        XCTAssertFalse(board.canBringForward, "it is on top")
        XCTAssertGreaterThan(try pixel(XCTUnwrap(board.export()), 100, 50)[2], 240)
        // A click on the part of the first one that shows.
        drag(board, CGPoint(x: first.minX + 10, y: first.minY + 10), by: .zero)
        XCTAssertEqual(board.selected, board.pieces[0].id)
        board.bringForward()
        XCTAssertGreaterThan(try pixel(XCTUnwrap(board.export()), 100, 50)[0], 240)
        board.remove()
        XCTAssertEqual(board.pieces.map(\.frame.width), [100])
        board.undo()
        XCTAssertEqual(board.pieces.count, 2)
    }

    func testMarksGoWithThePictureTheyLieOn() throws {
        let board = try board(), first = board.pieces[0].frame
        board.choose(.rect)
        board.annotation.press(at: CGPoint(x: first.minX + 20, y: first.minY + 20), scale: 2)
        board.annotation.drag(to: CGPoint(x: first.minX + 60, y: first.minY + 60))
        board.annotation.release(scale: 2)
        XCTAssertNil(board.selected)
        board.putAwayTool()
        drag(board, middle(first), by: CGSize(width: 10, height: 30))
        XCTAssertEqual(board.annotation.marks[0].rect, CGRect(x: first.minX + 30, y: first.minY + 50, width: 40, height: 40))
        board.line(down: true)
        XCTAssertEqual(board.annotation.marks[0].rect.minX - board.pieces[0].frame.minX, 20)
        board.undo()
        board.undo()
        XCTAssertEqual(board.annotation.marks[0].rect.minX, first.minX + 20)
        XCTAssertEqual(board.pieces[0].frame, first)
        board.undo()
        XCTAssertTrue(board.annotation.marks.isEmpty)
        XCTAssertEqual(board.pieces.count, 2)
        board.redo()
        XCTAssertEqual(board.annotation.marks.count, 1)
        // The mark alone.
        drag(board, CGPoint(x: first.minX + 20, y: first.minY + 40), by: CGSize(width: 15, height: 0))
        XCTAssertEqual(board.annotation.marks[0].rect.minX, first.minX + 35)
        XCTAssertEqual(board.pieces[0].frame, first)
        XCTAssertTrue(board.handle(key: kVK_Delete))
        XCTAssertTrue(board.annotation.marks.isEmpty)
    }

    func testAMosaicHidesWhatIsBelow() throws {
        let board = Board()
        board.add(try png(400, 200, red: 1), scale: 2)
        let frame = board.pieces[0].frame
        board.choose(.mosaic)
        board.annotation.press(at: CGPoint(x: frame.minX, y: frame.minY), scale: 2)
        board.annotation.drag(to: CGPoint(x: frame.minX + 200, y: frame.maxY))
        board.annotation.release(scale: 2)
        // Of the color that is there, apart from the noise.
        let color = try pixel(XCTUnwrap(board.export()), 100, 100)
        XCTAssertGreaterThan(color[0], 230)
        XCTAssertLessThan(color[1], 30)
    }
}
