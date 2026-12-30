import AppKit
import ClipDrawerCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import ClipDrawerUI

/// What keeps memory low. How much the whole app uses is measured by scripts/memory.swift.
@MainActor
final class MemoryTests: XCTestCase {
    private var folder: URL!
    private var suite = ""

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suite = "clipdrawer.tests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeModel() throws -> AppModel {
        try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder,
                     pasteboard: NSPasteboard(name: .init(suite)))
    }

    /// Left half red, right half blue.
    private func picture(_ width: Int, _ height: Int) -> CGImage {
        let context = Images.context(width: width, height: height)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    private func save(_ image: CGImage, orientation: Int = 1) throws -> URL {
        let url = folder.appendingPathComponent("\(UUID().uuidString).png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    func testThumbnailsAreNoLargerThanShown() throws {
        let size = CGSize(width: 208, height: 120)
        for (width, height) in [(3840, 2160), (600, 9000), (9000, 300)] {
            let small = try XCTUnwrap(Images.thumbnail(try save(picture(width, height)), filling: size))
            XCTAssertEqual([small.width, small.height], [208, 120], "\(width) x \(height)")
            let colors = NSBitmapImageRep(cgImage: small)
            XCTAssertGreaterThan(colors.colorAt(x: 10, y: 60)!.redComponent, 0.8)
            XCTAssertGreaterThan(colors.colorAt(x: 198, y: 60)!.blueComponent, 0.8)
        }
        let all = try XCTUnwrap(Images.thumbnail(try save(picture(400, 100)), filling: size, showsAll: true))
        XCTAssertEqual(CGFloat(all.width) / CGFloat(all.height), 4, accuracy: 0.1, "nothing cropped away")
        let tiny = try XCTUnwrap(Images.thumbnail(try save(picture(20, 10)), filling: size))
        XCTAssertEqual([tiny.width, tiny.height], [20, 10])
        // Orientation 6 is turned a quarter, so the halves lie above each other.
        let turned = try XCTUnwrap(Images.thumbnail(try save(picture(400, 200), orientation: 6), filling: CGSize(width: 100, height: 200)))
        XCTAssertEqual([turned.width, turned.height], [100, 200])
        XCTAssertGreaterThan(NSBitmapImageRep(cgImage: turned).colorAt(x: 50, y: 20)!.redComponent, 0.8)
    }

    func testAnnotatingShowsASmallPictureAndExportsTheFullOne() throws {
        let model = try makeModel()
        model.record(try XCTUnwrap(Images.payload(from: picture(3000, 2000), dpi: 144)))
        model.annotate(model.history[0])
        let session = try XCTUnwrap(model.annotation)
        XCTAssertEqual(session.size, CGSize(width: 3000, height: 2000))
        XCTAssertLessThanOrEqual(try XCTUnwrap(session.image).height, 1080)
        session.press(at: CGPoint(x: 100, y: 100), scale: 2)
        session.drag(to: CGPoint(x: 900, y: 900))
        session.release(scale: 2)
        // Deleted meanwhile, for example because newer copies pushed it out.
        model.clearHistory()
        model.finishAnnotation()
        XCTAssertEqual(model.history.first?.width, 3000)
        XCTAssertEqual(model.history.first?.height, 2000)
        let result = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: XCTUnwrap(model.imageURL(model.history[0])))))
        XCTAssertGreaterThan(result.colorAt(x: 2900, y: 1900)!.blueComponent, 0.8)
    }

    func testTIFFIsMadeWhenAskedFor() throws {
        let pasteboard = NSPasteboard(name: .init(suite))
        let png = try XCTUnwrap(Images.payload(from: picture(300, 200), dpi: nil)?.png)
        PasteboardWriter.write(png: png, to: pasteboard)
        XCTAssertEqual(pasteboard.data(forType: .png), png)
        XCTAssertEqual(pasteboard.types?.contains(.clipDrawer), true)
        let tiff = try XCTUnwrap(pasteboard.data(forType: .tiff))
        XCTAssertEqual(NSBitmapImageRep(data: tiff)?.pixelsWide, 300)
    }

    func testALongTextIsFoundAndCopiedWhole() throws {
        let model = try makeModel()
        let long = String(repeating: "a line of a log\n", count: 10_000) + "needle"
        model.record(ClipPayload(text: long))
        model.record(ClipPayload(text: "other"))
        XCTAssertLessThan(try XCTUnwrap(model.history[1].text).count, 20_000)
        XCTAssertEqual(model.history(matching: "NEEDLE").map(\.id), [model.history[1].id])
        XCTAssertTrue(model.history(matching: "nowhere").isEmpty)
        XCTAssertEqual(model.history(matching: "").count, 2)
        XCTAssertEqual(model.history(matching: "", in: .text).count, 2)
        XCTAssertEqual(model.history(matching: "needle", in: .text).map(\.id), [model.history[1].id])
        XCTAssertTrue(model.history(matching: "needle", in: .links).isEmpty)
        model.copy(model.history[1])
        XCTAssertEqual(NSPasteboard(name: .init(suite)).string(forType: .string), long)
    }

    func testUndoAfterDeletingBringsThePictureBack() throws {
        let model = try makeModel()
        let payload = try XCTUnwrap(Images.payload(from: picture(300, 200), dpi: nil))
        model.record(payload)
        model.delete(model.history[0])
        XCTAssertTrue(model.history.isEmpty)
        model.undo()
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(model.imageURL(model.history[0]))), payload.png)
    }

    func testTheDrawerKeepsNothingOfAnEditedText() throws {
        let model = try makeModel()
        model.record(ClipPayload(text: "copied"))
        let controller = DrawerController(model: model)
        controller.open(on: try XCTUnwrap(NSScreen.main))
        defer { controller.close() }
        model.edit(model.history[0])
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let view = try XCTUnwrap(model.textEdit).view
        XCTAssertTrue(controller.panel.firstResponder === view)
        view.insertText("!", replacementRange: NSRange(location: 6, length: 0))
        XCTAssertEqual(view.undoManager?.canUndo, true)
        XCTAssertNotEqual(controller.panel.undoManager?.canUndo, true)
    }

    func testAClosedDrawerReleasesItsViewsButNotWhatWasTyped() throws {
        let model = try makeModel()
        model.record(ClipPayload(text: "copied"))
        let controller = DrawerController(model: model)
        XCTAssertNil(controller.host, "nothing is built before the first opening")
        let screen = try XCTUnwrap(NSScreen.main)
        controller.open(on: screen)
        model.newNote()
        model.editNote("half a note")
        controller.state.todoDraft = "half a to-do"
        controller.unload()
        XCTAssertNotNil(controller.host, "an open drawer stays")
        controller.close()
        controller.unload()
        XCTAssertNil(controller.host)
        XCTAssertFalse(controller.panel.isVisible)

        controller.open(on: screen)
        defer { controller.close() }
        XCTAssertNotNil(controller.host)
        XCTAssertEqual(model.editor?.text, "half a note")
        XCTAssertEqual(controller.state.todoDraft, "half a to-do")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(controller.state.todoDraft, "half a to-do", "the new field starts with it")
    }
}
