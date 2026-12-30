import AppKit
import Carbon.HIToolbox
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

/// Placing a selection to the pixel, measuring, and working on marks that are there already.
@MainActor
final class PrecisionCaptureTests: XCTestCase {
    private let bounds = CGSize(width: 400, height: 300)

    /// A white 2x screen with a dark card from (100, 50) to (300, 200), in points.
    private func session(isForBoard: Bool = false) throws -> CaptureSession {
        let picture = try XCTUnwrap(ScreenPicture(width: 800, height: 600) {
            $0.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
            $0.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
            $0.fill(CGRect(x: 200, y: 200, width: 400, height: 300))
        })
        return CaptureSession(image: try XCTUnwrap(picture.image()), picture: picture, bounds: bounds, isForBoard: isForBoard)
    }

    private func press(_ session: CaptureSession, _ keys: Int..., flags: NSEvent.ModifierFlags = []) {
        for key in keys { XCTAssertTrue(session.handle(key: key, flags: flags), "key \(key)") }
    }

    private func click(_ session: CaptureSession, _ point: CGPoint) {
        session.drag(from: point, to: point)
        session.endDrag()
    }

    func testKeysPlaceTheCornersToThePixel() throws {
        let session = try session()
        session.point(at: CGPoint(x: 50, y: 60))
        press(session, kVK_RightArrow, kVK_ANSI_D, kVK_ANSI_D, kVK_ANSI_S)
        XCTAssertEqual(session.pointer.point, CGPoint(x: 51.5, y: 60.5), "one pixel each, half a point")
        press(session, kVK_ANSI_A, kVK_UpArrow, flags: .shift)
        XCTAssertEqual(session.pointer.point, CGPoint(x: 46.5, y: 55.5))
        // The mouse button goes down where the mouse is, but the crosshair counts.
        session.press(from: CGPoint(x: 50, y: 60), to: CGPoint(x: 50, y: 60))
        session.press(from: CGPoint(x: 50, y: 60), to: CGPoint(x: 90, y: 100))
        XCTAssertEqual(session.selection?.origin, CGPoint(x: 46.5, y: 55.5))
        press(session, kVK_ANSI_D)
        session.release()
        XCTAssertEqual(session.selection, CGRect(x: 46.5, y: 55.5, width: 44, height: 44.5), "a key while the button is down moves the corner")
        XCTAssertEqual(session.pictureSize, CGSize(width: 88, height: 89))
    }

    func testKeysMoveAndResizeTheSelection() throws {
        let session = try session()
        session.select(CGRect(x: 10, y: 10, width: 100, height: 80))
        press(session, kVK_LeftArrow, kVK_DownArrow)
        XCTAssertEqual(session.selection, CGRect(x: 9.5, y: 10.5, width: 100, height: 80))
        press(session, kVK_RightArrow, flags: .shift)
        XCTAssertEqual(session.selection, CGRect(x: 14.5, y: 10.5, width: 100, height: 80))
        press(session, kVK_RightArrow, kVK_UpArrow, flags: .command)
        XCTAssertEqual(session.selection, CGRect(x: 14.5, y: 10.5, width: 100.5, height: 79.5))
        session.isSingleScale = true
        XCTAssertEqual(session.selection.map { [$0.minX, $0.minY, $0.maxX, $0.maxY].allSatisfy { $0 == $0.rounded() } }, true, "whole points again")
        XCTAssertFalse(session.handle(key: kVK_ANSI_Z, flags: .command), "⌘Z is for the toolbar")
    }

    func testASquareAndFittingToTheContent() throws {
        let session = try session()
        session.drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 10, y: 10))
        session.drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 90, y: 50), isEven: true)
        XCTAssertEqual(session.selection, CGRect(x: 10, y: 10, width: 80, height: 80))
        session.endDrag()
        session.select(CGRect(x: 60, y: 20, width: 300, height: 250))
        click(session, CGPoint(x: 60, y: 150))
        XCTAssertEqual(session.selection, CGRect(x: 100, y: 20, width: 260, height: 250), "a click on an edge moves only that one")
        press(session, kVK_ANSI_A)
        XCTAssertEqual(session.selection, CGRect(x: 100, y: 50, width: 200, height: 150))
        press(session, kVK_ANSI_A)
        XCTAssertEqual(session.selection, CGRect(x: 100, y: 50, width: 200, height: 150), "nothing in it to go on to")
    }

    func testRepeatingTheLastArea() throws {
        let session = try session()
        XCTAssertFalse(session.handle(key: kVK_ANSI_R))
        session.lastArea = CGRect(x: 350, y: 20.5, width: 100, height: 60)
        press(session, kVK_ANSI_R)
        XCTAssertEqual(session.selection, CGRect(x: 350, y: 20.5, width: 50, height: 60), "as much as is on the screen")
    }

    func testReadingAColor() throws {
        let session = try session()
        var colors: [String] = []
        session.onColor = { colors.append($0) }
        session.point(at: CGPoint(x: 150, y: 100))
        XCTAssertEqual(session.pointer.color, "#336699")
        press(session, kVK_ANSI_C)
        session.point(at: CGPoint(x: 20, y: 20))
        press(session, kVK_ANSI_C)
        XCTAssertEqual(colors, ["#336699", "#FFFFFF"])
        XCTAssertNotNil(session.pointer.note)
    }

    func testEnlargingWhileZIsHeld() throws {
        let session = try session()
        session.point(at: CGPoint(x: 200, y: 100))
        press(session, kVK_ANSI_Z)
        XCTAssertEqual(session.pointer.zoomed, CGRect(x: 180, y: 90, width: 40, height: 30))
        session.point(at: CGPoint(x: 220, y: 100))
        XCTAssertEqual(session.pointer.point?.x ?? 0, 202, accuracy: 0.001, "ten times as exact")
        session.pointer.setZoomed(false)
        XCTAssertNil(session.pointer.zoomed)
    }

    func testMeasuring() throws {
        let session = try session()
        session.select(CGRect(origin: .zero, size: bounds))
        session.choose(.ruler)
        session.point(at: CGPoint(x: 50, y: 100))
        XCTAssertEqual(session.annotation.measuring?.measured, "200 px · 100 pt", "from the edge of the screen to the card")
        press(session, kVK_DownArrow)
        XCTAssertEqual(session.annotation.measuring?.measured, "600 px · 300 pt")
        press(session, kVK_RightArrow)
        session.point(at: CGPoint(x: 150, y: 100))
        XCTAssertEqual(session.annotation.measuring?.measured, "400 px · 200 pt")
        session.annotation.press(at: CGPoint(x: 300, y: 200), scale: 2)
        session.annotation.release(scale: 2)
        XCTAssertEqual(session.annotation.marks.map(\.measured), ["400 px · 200 pt"], "a click keeps it")
        session.annotation.press(at: CGPoint(x: 100, y: 100), scale: 2)
        session.annotation.drag(to: CGPoint(x: 170, y: 120))
        session.annotation.release(scale: 2)
        XCTAssertEqual(session.annotation.marks.last?.measured, "70 px · 35 pt", "by hand, and level")
        session.putAwayTool()
        XCTAssertNil(session.annotation.measuring)
        session.select(CGRect(x: 20, y: 0, width: 380, height: 300))
        session.choose(.ruler)
        session.point(at: CGPoint(x: 50, y: 100))
        XCTAssertEqual(session.annotation.measuring?.measured, "160 px · 80 pt", "only as far as the selection goes")
    }

    func testMovingAndRemovingMarks() throws {
        let session = try session(), annotation = session.annotation
        session.select(CGRect(origin: .zero, size: bounds))
        session.choose(.rect)
        annotation.press(at: CGPoint(x: 100, y: 100), scale: 2)
        annotation.drag(to: CGPoint(x: 300, y: 200))
        annotation.release(scale: 2)
        session.putAwayTool()

        // On its line, in points.
        session.drag(from: CGPoint(x: 100, y: 50), to: CGPoint(x: 100, y: 50))
        session.drag(from: CGPoint(x: 100, y: 50), to: CGPoint(x: 120, y: 60))
        session.endDrag()
        XCTAssertEqual(annotation.marks[0].rect, CGRect(x: 140, y: 120, width: 200, height: 100))
        XCTAssertEqual(session.selection, CGRect(origin: .zero, size: bounds), "the selection stays")
        press(session, kVK_RightArrow)
        XCTAssertEqual(annotation.marks[0].rect.minX, 141)
        press(session, kVK_Delete)
        XCTAssertTrue(annotation.marks.isEmpty)
        for left in [141, 140, 100] {
            annotation.undo()
            XCTAssertEqual(annotation.marks.first?.rect.minX, CGFloat(left))
        }
        XCTAssertTrue(annotation.canRedo)
        annotation.redo()
        XCTAssertEqual(annotation.marks[0].rect.minX, 140)
        annotation.undo()
        annotation.undo()
        XCTAssertFalse(annotation.canUndo)
        // Something new ends what could be done again.
        annotation.redo()
        annotation.tool = .counter
        annotation.press(at: CGPoint(x: 500, y: 500), scale: 2)
        annotation.release(scale: 2)
        XCTAssertFalse(annotation.canRedo)
        XCTAssertEqual(annotation.marks.count, 2)
    }

    func testWhatAClickOnAMarkMeans() {
        func mark(_ tool: Mark.Tool, size: CGFloat = 4) -> Mark {
            Mark(tool: tool, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 200, y: 160), color: .red, size: size)
        }
        func isHit(_ mark: Mark, _ x: CGFloat, _ y: CGFloat) -> Bool { mark.isHit(at: CGPoint(x: x, y: y), reach: 6, cell: 10) }
        XCTAssertTrue(isHit(mark(.rect), 103, 130))
        XCTAssertFalse(isHit(mark(.rect), 150, 130), "what is in a box can still be reached")
        XCTAssertTrue(isHit(mark(.oval), 150, 103))
        XCTAssertFalse(isHit(mark(.oval), 101, 101))
        XCTAssertTrue(isHit(mark(.arrow), 150, 132))
        XCTAssertFalse(isHit(mark(.arrow), 190, 110))
        XCTAssertTrue(isHit(mark(.mosaic), 150, 130))
        XCTAssertTrue(isHit(mark(.counter, size: 30), 205, 165))
    }
}
