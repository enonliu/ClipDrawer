import AppKit
import ClipDrawerCore
import XCTest
@testable import ClipDrawerUI

@MainActor
final class CaptureTests: XCTestCase {
    private let bounds = CGSize(width: 400, height: 300)

    /// A 2x screen whose pixels tell where they are: red grows to the right, green downwards.
    private func screen() -> CGImage {
        var pixels = [UInt8](repeating: 255, count: 800 * 600 * 4)
        for y in 0..<600 { for x in 0..<800 {
            pixels[(y * 800 + x) * 4] = UInt8(x / 4)
            pixels[(y * 800 + x) * 4 + 1] = UInt8(y / 4)
            pixels[(y * 800 + x) * 4 + 2] = 0
        } }
        return CGImage(width: 800, height: 600, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 3200,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)!
    }

    private func session() -> CaptureSession { CaptureSession(image: screen(), bounds: bounds) }

    func testScreenPictureLendsItsOwnMemory() throws {
        let source = screen()
        // The picture itself is let go; the image keeps its memory.
        let image = try XCTUnwrap(ScreenPicture(source)?.image())
        XCTAssertEqual([image.width, image.height], [800, 600])
        let before = NSBitmapImageRep(cgImage: source), after = NSBitmapImageRep(cgImage: image)
        for (x, y) in [(0, 0), (799, 0), (400, 300), (3, 599)] {
            let old = before.colorAt(x: x, y: y)!, new = after.colorAt(x: x, y: y)!
            XCTAssertEqual(old.redComponent, new.redComponent, accuracy: 0.01, "\(x),\(y)")
            XCTAssertEqual(old.greenComponent, new.greenComponent, accuracy: 0.01, "\(x),\(y)")
        }
    }

    /// Every mark is shown in a canvas of its own, which must not cut anything off.
    func testMarksStayInsideTheirExtent() throws {
        let annotation = session().annotation
        annotation.addSamples()
        XCTAssertEqual(Set(annotation.marks.map(\.tool)), Set(Mark.Tool.allCases))
        for mark in annotation.marks {
            let context = try XCTUnwrap(Images.context(width: 1000, height: 800))
            // Room around the 800 x 600 image, whose origin is the top left corner.
            context.translateBy(x: 100, y: 700)
            context.scaleBy(x: 1, y: -1)
            annotation.draw(mark, in: context)
            let extent = annotation.extent(of: mark).integral.offsetBy(dx: 100, dy: 100)
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var inside = 0, outside = 0
            for y in 0..<800 { for x in 0..<1000 where bytes[y * context.bytesPerRow + x * 4 + 3] > 0 {
                if extent.contains(CGPoint(x: x, y: y)) { inside += 1 } else { outside += 1 }
            } }
            XCTAssertGreaterThan(inside, 0, "\(mark.tool)")
            XCTAssertEqual(outside, 0, "\(mark.tool)")
        }
    }

    func testALongScreenshotLetsTheFrozenPictureGo() {
        let session = session()
        session.select(CGRect(x: 10, y: 10, width: 100, height: 100))
        session.startScrolling()
        XCTAssertNil(session.annotation.image)
        XCTAssertNil(session.annotation.export())
    }

    private func drag(_ session: CaptureSession, _ from: CGPoint, _ to: CGPoint) {
        session.drag(from: from, to: from)
        session.drag(from: from, to: to)
        session.endDrag()
    }

    private func pixel(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
        var value = [0, 0, 0, 0]
        rep.getPixel(&value, atX: x, y: y)
        return value
    }

    func testSelectingMovingAndResizing() {
        let session = session()
        drag(session, CGPoint(x: 200, y: 150), CGPoint(x: 100, y: 50))
        XCTAssertEqual(session.selection, CGRect(x: 100, y: 50, width: 100, height: 100))
        drag(session, CGPoint(x: 150, y: 100), CGPoint(x: 600, y: 110))
        XCTAssertEqual(session.selection, CGRect(x: 300, y: 60, width: 100, height: 100), "stays on the screen")
        drag(session, CGPoint(x: 300, y: 60), CGPoint(x: 280, y: 30))
        XCTAssertEqual(session.selection, CGRect(x: 280, y: 30, width: 120, height: 130))
        drag(session, CGPoint(x: 340, y: 160), CGPoint(x: 10, y: 10))
        XCTAssertEqual(session.selection, CGRect(x: 280, y: 10, width: 120, height: 20), "an edge can pass the opposite one")
        drag(session, CGPoint(x: 50, y: 200), CGPoint(x: 90, y: 280))
        XCTAssertEqual(session.selection, CGRect(x: 50, y: 200, width: 40, height: 80), "dragging elsewhere starts anew")
        drag(session, CGPoint(x: 300, y: 50), CGPoint(x: 301, y: 50))
        XCTAssertEqual(session.selection, CGRect(x: 0, y: 0, width: 400, height: 300), "a click on the desktop selects the screen")
        session.deselect()
        drag(session, CGPoint(x: 300, y: 50), CGPoint(x: 302, y: 90))
        XCTAssertNil(session.selection, "too thin")
    }

    func testAClickSelectsTheWindowUnderTheMouse() {
        let front = CGRect(x: 50, y: 50, width: 100, height: 80), back = CGRect(x: 100, y: 60, width: 200, height: 200)
        let session = CaptureSession(image: screen(), bounds: bounds, windows: [front, back])
        session.point(at: CGPoint(x: 120, y: 100))
        XCTAssertEqual(session.highlighted, front, "the one in front")
        session.point(at: CGPoint(x: 200, y: 100))
        XCTAssertEqual(session.highlighted, back)
        session.point(at: CGPoint(x: 390, y: 10))
        XCTAssertNil(session.highlighted, "nothing on the desktop")
        session.point(at: CGPoint(x: 120, y: 100))
        session.point(at: nil)
        XCTAssertNil(session.highlighted, "the mouse left")

        session.point(at: CGPoint(x: 120, y: 100))
        // A hand is never quite still.
        drag(session, CGPoint(x: 120, y: 100), CGPoint(x: 122, y: 101))
        XCTAssertEqual(session.selection, front)
        XCTAssertNil(session.highlighted)
        session.point(at: CGPoint(x: 200, y: 100))
        XCTAssertNil(session.highlighted, "not while something is selected")
        drag(session, CGPoint(x: 150, y: 90), CGPoint(x: 180, y: 90))
        XCTAssertEqual(session.selection, CGRect(x: 50, y: 50, width: 130, height: 80), "its edges can be moved")

        session.deselect()
        drag(session, CGPoint(x: 110, y: 100), CGPoint(x: 140, y: 120))
        XCTAssertEqual(session.selection, CGRect(x: 110, y: 100, width: 30, height: 20), "dragging still selects freely")
    }

    /// A window in full screen leaves no room around it to start a new selection.
    func testDraggingInAClickedWindowStartsANewSelection() {
        let session = CaptureSession(image: screen(), bounds: bounds, windows: [CGRect(origin: .zero, size: bounds)])
        let click = CGPoint(x: 200, y: 150), end = CGPoint(x: 260, y: 200), part = CGRect(x: 200, y: 150, width: 60, height: 50)
        drag(session, click, click)
        XCTAssertEqual(session.selection, CGRect(origin: .zero, size: bounds))
        XCTAssertFalse(session.moves(at: click))
        drag(session, click, click)
        XCTAssertEqual(session.selection, CGRect(origin: .zero, size: bounds), "another click changes nothing")
        drag(session, click, end)
        XCTAssertEqual(session.selection, part)
        XCTAssertTrue(session.moves(at: CGPoint(x: 230, y: 170)))
        drag(session, CGPoint(x: 230, y: 170), CGPoint(x: 240, y: 170))
        XCTAssertEqual(session.selection, part.offsetBy(dx: 10, dy: 0), "one drawn by hand is moved")

        session.deselect()
        drag(session, click, click)
        session.choose(.rect)
        session.annotation.addSamples()
        session.choose(.rect)
        drag(session, click, end)
        XCTAssertEqual(session.selection, CGRect(origin: .zero, size: bounds), "marks are not lost")
    }

    func testWhichWindowsCanBeSelected() {
        func entry(_ frame: CGRect, layer: Int = 0, alpha: CGFloat = 1) -> ScreenWindows.Entry {
            .init(frame: frame, layer: layer, alpha: alpha)
        }
        // The second screen lies to the right of the main one and a little higher.
        let main = CGRect(x: 0, y: 0, width: 1000, height: 800), second = CGRect(x: 1000, y: -200, width: 1000, height: 800)
        let entries = [entry(CGRect(x: 10, y: 20, width: 300, height: 200)),
                       entry(CGRect(x: 0, y: 0, width: 1000, height: 30), layer: 24),
                       entry(CGRect(x: 0, y: 0, width: 1000, height: 800), alpha: 0),
                       entry(CGRect(x: 0, y: 0, width: 5, height: 5)),
                       entry(CGRect(x: 900, y: 100, width: 300, height: 200)),
                       entry(CGRect(x: 20, y: 40, width: 100, height: 100), layer: 3)]
        XCTAssertEqual(ScreenWindows.selectable(entries, on: main),
                       [CGRect(x: 10, y: 20, width: 300, height: 200), CGRect(x: 900, y: 100, width: 100, height: 200), CGRect(x: 20, y: 40, width: 100, height: 100)])
        XCTAssertEqual(ScreenWindows.selectable(entries, on: second), [CGRect(x: 0, y: 300, width: 200, height: 200)])
    }

    /// The canvas was left out once, and a click on it took the window behind it.
    func testAWindowOfClipDrawerCanBeSelected() throws {
        let screen = try XCTUnwrap(NSScreen.main), id = try XCTUnwrap(ScreenCapture.displayID(screen))
        let window = NSWindow(contentRect: NSRect(x: screen.frame.minX + 200, y: screen.frame.minY + 200, width: 317, height: 211),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let frame = CGRect(x: 200, y: screen.frame.height - 411, width: 317, height: 211)
        XCTAssertTrue(ScreenWindows.selectable(ScreenWindows.current(), on: CGDisplayBounds(id)).contains(frame))
    }

    func testMarksOnAPartOfAScreenPicture() throws {
        let picture = try XCTUnwrap(ScreenPicture(screen()))
        func export(_ picture: ScreenPicture?) throws -> NSBitmapImageRep {
            let session = AnnotationSession(screen: screen(), picture: picture, scale: 2)
            session.tool = .rect
            session.press(at: CGPoint(x: 240, y: 140), scale: 2)
            session.drag(to: CGPoint(x: 400, y: 220))
            session.release(scale: 2)
            let payload = try XCTUnwrap(session.export(crop: CGRect(x: 200, y: 100, width: 240, height: 160)))
            XCTAssertEqual([payload.width, payload.height], [240, 160])
            return try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(payload.png)))
        }
        let copied = try export(picture), drawn = try export(nil)
        for (x, y) in [(0, 0), (239, 159), (100, 40), (40, 80), (120, 80)] {
            for part in 0..<3 { XCTAssertEqual(pixel(copied, x, y)[part], pixel(drawn, x, y)[part], accuracy: 2, "\(x),\(y)") }
        }
    }

    func testMarksSurviveADragOutside() {
        let session = session()
        session.select(CGRect(x: 100, y: 100, width: 100, height: 100))
        session.choose(.rect)
        session.annotation.press(at: CGPoint(x: 220, y: 220), scale: 2)
        session.annotation.drag(to: CGPoint(x: 300, y: 300))
        session.annotation.release(scale: 2)
        drag(session, CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 50))
        XCTAssertEqual(session.selection, CGRect(x: 100, y: 100, width: 100, height: 100))
        XCTAssertEqual(session.annotation.marks.count, 1)
        session.choose(.rect)
        XCTAssertNil(session.tool, "choosing the tool again puts it away")
    }

    func testExportHasTheSizeOfTheSelection() throws {
        let session = session()
        session.select(CGRect(x: 100, y: 50, width: 120, height: 80))
        session.choose(.rect)
        session.annotation.press(at: CGPoint(x: 240, y: 140), scale: 2)
        session.annotation.drag(to: CGPoint(x: 400, y: 220))
        session.annotation.release(scale: 2)
        let sharp = try XCTUnwrap(session.annotation.export(crop: session.selectionInPixels, reducedBy: session.reduction))
        XCTAssertEqual([sharp.width, sharp.height], [240, 160], "every pixel of the screen, unless asked otherwise")
        XCTAssertEqual(session.pictureSize, CGSize(width: 240, height: 160))
        XCTAssertEqual(try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(sharp.png))).size.width, 120, accuracy: 0.5)
        session.isSingleScale = true
        XCTAssertEqual(session.pictureSize, CGSize(width: 120, height: 80))
        let payload = try XCTUnwrap(session.annotation.export(crop: session.selectionInPixels, reducedBy: session.reduction))
        XCTAssertEqual([payload.width, payload.height], [120, 80])
        let data = try XCTUnwrap(payload.png), rep = try XCTUnwrap(NSBitmapImageRep(data: data))
        XCTAssertEqual(rep.size.width, 120, accuracy: 0.5, "pastes at the size it had on screen")
        for (x, y) in [(2, 2), (115, 75), (50, 3)] {
            XCTAssertEqual(pixel(rep, x, y)[0], (x * 2 + 200) / 4, accuracy: 3, "\(x),\(y)")
            XCTAssertEqual(pixel(rep, x, y)[1], (y * 2 + 100) / 4, accuracy: 3, "\(x),\(y)")
        }
        let line = pixel(rep, 50, 20)
        XCTAssertTrue(line[0] > 180 && line[2] > 30, "the mark is where it was drawn, got \(line)")
    }

    func testAPlainPartOfTheScreen() throws {
        let session = session()
        session.select(CGRect(x: 100, y: 50, width: 120, height: 80))
        let payload = try XCTUnwrap(session.annotation.export(crop: session.selectionInPixels))
        XCTAssertEqual([payload.width, payload.height], [240, 160])
        let rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(payload.png)))
        XCTAssertEqual(rep.size.width, 120, accuracy: 0.5)
        for (x, y) in [(0, 0), (239, 159), (100, 6)] {
            XCTAssertEqual(pixel(rep, x, y)[0], (x + 200) / 4, accuracy: 2)
            XCTAssertEqual(pixel(rep, x, y)[1], (y + 100) / 4, accuracy: 2)
        }
    }

    func testSelectionsAreWholePixelsAtEitherScale() {
        let session = session()
        session.select(CGRect(x: 10.5, y: 20.4, width: 99.8, height: 100.2))
        XCTAssertEqual(session.selection, CGRect(x: 11, y: 20, width: 99, height: 101))
    }

    func testReducingALongPicture() throws {
        let small = try XCTUnwrap(Images.reduced(screen(), by: 2))
        XCTAssertEqual([small.width, small.height], [400, 300])
        let rep = NSBitmapImageRep(cgImage: small)
        for (x, y) in [(5, 5), (390, 20), (200, 290)] {
            XCTAssertEqual(pixel(rep, x, y)[0], x / 2, accuracy: 3)
            XCTAssertEqual(pixel(rep, x, y)[1], y / 2, accuracy: 3)
        }
    }

    func testTextWithABackground() throws {
        let session = AnnotationSession(screen: screen(), scale: 2)
        func type(_ color: Int, at point: CGPoint) {
            session.tool = .text
            session.colorIndex = color
            session.press(at: point, scale: 2)
            session.typed = "文字"
            session.commitText()
        }
        type(0, at: CGPoint(x: 100, y: 100))
        XCTAssertNil(session.marks[0].fill)
        session.fillsText = true
        type(0, at: CGPoint(x: 100, y: 300))
        type(2, at: CGPoint(x: 400, y: 300))
        session.fillsText = false
        XCTAssertNotNil(session.marks[1].fill, "switching it off leaves earlier text alone")
        let rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(session.export(reducedBy: 2)?.png)))
        // Just left of the text, inside the background.
        XCTAssertGreaterThan(pixel(rep, 47, 164).prefix(3).min()!, 240, "white behind red")
        XCTAssertLessThan(pixel(rep, 197, 164).prefix(3).max()!, 50, "dark behind yellow")
        XCTAssertLessThan(pixel(rep, 47, 64)[2], 20, "nothing without it")
    }

    func testFreehandLines() {
        let session = AnnotationSession(screen: screen(), scale: 1)
        session.tool = .pen
        session.press(at: CGPoint(x: 100, y: 100), scale: 1)
        // A circle ends where it began, and is still not a click.
        for step in 0...40 {
            let angle = Double(step) / 40 * 2 * .pi
            session.drag(to: CGPoint(x: 60 + 40 * cos(angle), y: 100 + 40 * sin(angle)))
        }
        session.release(scale: 1)
        XCTAssertEqual(session.marks.count, 1)
        XCTAssertEqual(session.marks[0].rect.width, 80, accuracy: 1)
        session.press(at: CGPoint(x: 5, y: 5), scale: 1)
        session.release(scale: 1)
        XCTAssertEqual(session.marks.count, 1)
    }

    func testNumbersCountUp() throws {
        let session = AnnotationSession(screen: screen(), scale: 2)
        session.tool = .counter
        func click(_ x: CGFloat) {
            session.press(at: CGPoint(x: x, y: 100), scale: 2)
            session.release(scale: 2)
        }
        click(100)
        click(200)
        XCTAssertEqual(session.marks.map(\.number), [1, 2])
        session.undo()
        click(300)
        XCTAssertEqual(session.marks.map(\.number), [1, 2], "the number of one taken back is used again")
        // It follows the mouse until the button is released.
        session.press(at: CGPoint(x: 400, y: 100), scale: 2)
        session.drag(to: CGPoint(x: 500, y: 300))
        session.release(scale: 2)
        XCTAssertEqual(session.marks[2].number, 3)
        XCTAssertEqual(CGPoint(x: session.marks[2].rect.midX, y: session.marks[2].rect.midY), CGPoint(x: 500, y: 300))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(session.export()?.png)))
        let edge = pixel(rep, 500 - 20, 300)
        XCTAssertTrue(edge[0] > 180 && edge[1] < 120, "red beside the digit, got \(edge)")
    }

    func testTheHighlighterLetsTheImageThrough() throws {
        let session = AnnotationSession(screen: screen(), scale: 1)
        session.tool = .highlighter
        XCTAssertEqual(session.colorIndex, 2, "yellow at first")
        session.press(at: CGPoint(x: 100, y: 100), scale: 1)
        session.drag(to: CGPoint(x: 300, y: 100))
        session.drag(to: CGPoint(x: 100, y: 100))
        session.release(scale: 1)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(session.export()?.png)))
        // Red is 50 there, and 246 in the yellow. Going back over the line does not make it stronger.
        XCTAssertEqual(pixel(rep, 200, 100)[0], Int(50 * 0.6 + 246 * 0.4), accuracy: 12)

        // Other tools keep their own color, also for text still being typed.
        session.tool = .text
        XCTAssertEqual(session.colorIndex, 0)
        session.press(at: CGPoint(x: 10, y: 10), scale: 1)
        session.typed = "a"
        session.tool = .highlighter
        XCTAssertEqual(session.marks.last?.color, AnnotationSession.colors[0].color)
        XCTAssertEqual(AnnotationSession.inDrawingOrder(session.marks).map(\.element.tool), [.highlighter, .text])
    }

    func testToolbarStaysOnScreen() {
        let size = CGSize(width: 200, height: 44)
        func origin(_ rect: CGRect) -> CGPoint { Selection.toolbarOrigin(for: rect, size: size, in: bounds) }
        XCTAssertEqual(origin(CGRect(x: 100, y: 50, width: 200, height: 100)), CGPoint(x: 100, y: 160))
        XCTAssertEqual(origin(CGRect(x: 0, y: 200, width: 50, height: 90)), CGPoint(x: 10, y: 146), "above")
        XCTAssertEqual(origin(CGRect(x: 0, y: 0, width: 400, height: 300)), CGPoint(x: 190, y: 246), "inside")
    }

    func testTheSizeIsNotUnderTheToolbar() {
        func label(_ rect: CGRect, _ toolbar: CGRect) -> CGPoint { Selection.labelOrigin(for: rect, toolbar: toolbar) }
        let rect = CGRect(x: 100, y: 200, width: 300, height: 90)
        XCTAssertEqual(label(rect, CGRect(x: 100, y: 300, width: 300, height: 44)), CGPoint(x: 104, y: 178))
        XCTAssertEqual(label(rect, CGRect(x: 250, y: 146, width: 150, height: 44)), CGPoint(x: 104, y: 178), "beside it")
        XCTAssertEqual(label(rect, CGRect(x: 100, y: 146, width: 300, height: 44)), CGPoint(x: 104, y: 206), "covered")
        XCTAssertEqual(label(CGRect(x: 100, y: 10, width: 300, height: 90), .zero), CGPoint(x: 104, y: 16), "top of the screen")
    }

    func testAScreenshotIsCopiedAndKept() throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: support) }
        let suite = "clipdrawer.tests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pasteboard = NSPasteboard(name: .init(suite))
        let model = try AppModel(settings: AppSettings(defaults: defaults), supportDirectory: support, pasteboard: pasteboard)
        let payload = try XCTUnwrap(Images.payload(from: screen(), dpi: 144))
        model.addScreenshot(payload)
        XCTAssertEqual(model.history.map(\.kind), [.image])
        XCTAssertEqual(model.history[0].sourceName, L("截图", "Screenshot"))
        XCTAssertEqual(pasteboard.data(forType: .png), payload.png)
    }

    func testTheShortcutIsRemembered() throws {
        let suite = "clipdrawer.tests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(AppSettings(defaults: defaults).captureShortcut?.title, "⇧⌘A")
        let other = Shortcut(keyCode: 7, flags: [.control, .option, .capsLock], key: "X")
        AppSettings(defaults: defaults).captureShortcut = other
        XCTAssertEqual(AppSettings(defaults: defaults).captureShortcut, other)
        XCTAssertEqual(other.title, "⌃⌥X")
        AppSettings(defaults: defaults).captureShortcut = nil
        XCTAssertNil(AppSettings(defaults: defaults).captureShortcut, "removed stays removed")
    }

    func testTheLastAreaIsRemembered() throws {
        let suite = "clipdrawer.tests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertNil(settings.lastArea)
        XCTAssertNil(settings.repeatShortcut)
        settings.lastArea = (7, CGRect(x: 1.5, y: 2, width: 30, height: 40))
        settings.repeatShortcut = Shortcut(keyCode: 15, flags: [.command, .shift], key: "R")
        let again = AppSettings(defaults: defaults)
        XCTAssertEqual(again.lastArea?.display, 7)
        XCTAssertEqual(again.lastArea?.area, CGRect(x: 1.5, y: 2, width: 30, height: 40))
        XCTAssertEqual(again.repeatShortcut?.title, "⇧⌘R")
    }

    func testWhichKeysCanBeAShortcut() throws {
        func event(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                           context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                           isARepeat: false, keyCode: code))
        }
        XCTAssertNil(Shortcut(try event(0, "a", [])))
        XCTAssertNil(Shortcut(try event(0, "A", .shift)))
        XCTAssertEqual(Shortcut(try event(0, "a", [.command, .shift])), .capture)
        XCTAssertEqual(Shortcut(try event(122, "\u{F704}", .function))?.title, "F1")
        XCTAssertTrue(Shortcut(keyCode: 21, flags: [.command, .shift], key: "4").isUsedBySystem, "⌘⇧4")
        XCTAssertFalse(Shortcut.capture.isUsedBySystem)
    }

    func testHotKeysCanBeTakenAndReleased() {
        for _ in 0..<2 {
            let key = HotKey(keyCode: 105, modifiers: Shortcut(keyCode: 105, flags: [.control, .option], key: "").carbonModifiers) {}
            XCTAssertNotNil(key)
            key?.cancel()
        }
    }
}
