import AppKit
import ClipDrawerCore

/// Goes through screenshots with made-up pictures of the real screens, to measure memory without permission to
/// record the screen or to move the mouse. Everything after taking the picture is the real thing.
@MainActor
package final class CaptureRehearsal {
    private let model: AppModel
    private let controller: CaptureController

    package init(model: AppModel) {
        self.model = model
        controller = CaptureController(model: model)
    }

    /// Covers every screen, as the shortcut does.
    package func cover() {
        controller.show(NSScreen.screens.compactMap { screen in
            let scale = screen.backingScaleFactor
            let real = ScreenWindows.selectable(ScreenWindows.current(), on: CGDisplayBounds(ScreenCapture.displayID(screen) ?? 0))
            return Self.page(width: Int(screen.frame.width * scale), height: Int(screen.frame.height * scale), from: 0)
                .map { CaptureController.Shot(screen: screen, picture: $0, windows: [Self.window] + real) }
        })
    }

    private var session: CaptureSession? { controller.covers.first?.session }

    /// Everything on the first screen, the largest a selection can be.
    package func select() {
        guard let session else { return }
        session.drag(from: .zero, to: CGPoint(x: session.bounds.width, y: session.bounds.height))
        session.endDrag()
    }

    private static let window = CGRect(x: 100, y: 100, width: 800, height: 500)

    /// Clicks a made-up window.
    package func selectWindow() {
        guard let session else { return }
        let point = CGPoint(x: Self.window.midX, y: Self.window.midY)
        session.point(at: point)
        session.drag(from: point, to: point)
        session.endDrag()
    }

    package func mark() {
        guard let session else { return }
        session.choose(.rect)
        session.annotation.addSamples()
        session.annotation.fillsText = true
    }

    /// The loupe, the ruler and the enlarged screen, each at a few places.
    package func lookClosely() {
        guard let session else { return }
        session.pointer.showsLoupe = true
        for step in 1...20 { session.point(at: CGPoint(x: step * 30, y: step * 20)) }
        session.pointer.setZoomed(true)
        for step in 1...20 { session.point(at: CGPoint(x: 600 + step, y: 400 + step)) }
        session.pointer.setZoomed(false)
        session.fit()
    }

    private var board: Board?

    /// Puts pictures as large as the first screen on a canvas and draws on it.
    package func combine(_ count: Int) {
        guard let screen = NSScreen.screens.first else { return }
        let scale = screen.backingScaleFactor, board = Board()
        for number in 0..<count {
            autoreleasepool {
                let page = Self.page(width: Int(screen.frame.width * scale), height: Int(screen.frame.height * scale), from: number * 700)
                if let png = page?.image().flatMap({ Images.payload(from: $0, dpi: 72 * scale) })?.png { board.add(png, scale: scale) }
            }
        }
        board.choose(.mosaic)
        let frame = board.pieces[0].frame
        board.annotation.press(at: frame.origin, scale: 4)
        board.annotation.drag(to: CGPoint(x: frame.midX, y: frame.midY))
        board.annotation.release(scale: 4)
        self.board = board
    }

    /// Makes the finished picture of the canvas and lets go of the canvas.
    package func finishCombining() -> CGSize {
        defer { board = nil; FreedMemory.returnSoon() }
        guard let payload = board?.export() else { return .zero }
        model.addScreenshot(payload)
        return CGSize(width: payload.width ?? 0, height: payload.height ?? 0)
    }

    package func useSingleScale() { session?.isSingleScale = true }
    package func finish() { session?.perform(.done) }
    package func cancel() { session?.perform(.cancel) }
    package func pin() { session?.perform(.pin) }
    package func closePins() { PinnedImage.closeAll() }

    /// Reads the text in the selection, as the button does. Returns what was copied, or nil after half a minute without.
    package func read() async -> String? {
        session?.perform(.read)
        for _ in 0..<300 where !controller.covers.isEmpty {
            if session?.isReading != true { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard controller.covers.isEmpty else { cancel(); return nil }
        controller.notice.hide()
        return model.history.first?.text
    }

    /// Opens the last screenshot with marks on the canvas, closes that again, and returns how many marks could be changed.
    package func reopen() async -> Int {
        controller.reopen()
        try? await Task.sleep(for: .seconds(1))
        let count = controller.openedBoard?.annotation.marks.count ?? 0
        controller.closeBoard()
        return count
    }

    /// Joins a long picture behind the covers, as when a page is scrolled by hand. Returns its size.
    package func scroll(steps: Int) async -> CGSize {
        guard let session, let screen = controller.covers.first?.screen else { return .zero }
        let scale = screen.backingScaleFactor
        let width = Int(1000 * scale), height = Int(800 * scale), step = Int(300 * scale)
        session.select(CGRect(x: 100, y: 100, width: 1000, height: 800))
        controller.releasePictures()
        let capture = ScrollCapture(scale: scale, reduction: session.reduction)
        var taken = 0
        capture.start {
            defer { taken += 1 }
            guard let picture = Self.page(width: width, height: height, from: min(taken, steps) * step)?.image() else {
                throw CocoaError(.featureUnsupported)
            }
            return picture
        }
        while taken < steps + 3 { try? await Task.sleep(for: .milliseconds(20)) }
        let payload = await capture.finish()
        session.perform(.cancel)
        guard let payload else { return .zero }
        model.addScreenshot(payload)
        return CGSize(width: payload.width ?? 0, height: payload.height ?? 0)
    }

    /// Part of an endless page of numbered lines, starting `from` pixels down.
    private static func page(width: Int, height: Int, from: Int) -> ScreenPicture? {
        ScreenPicture(width: width, height: height) { draw(in: $0, width: width, height: height, from: from) }
    }

    private static func draw(in context: CGContext, width: Int, height: Int, from: Int) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let line = 60
        for number in (from / line)...((from + height) / line) {
            let y = number * line - from
            NSColor(calibratedHue: CGFloat(number * 37 % 100) / 100, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            NSRect(x: 0, y: y, width: 40 + number * 53 % 200, height: line).fill()
            "Line \(number), \(number * 7919 % 1000), the quick brown fox jumps over the lazy dog".draw(
                at: NSPoint(x: 260, y: y + 10), withAttributes: [.font: NSFont.systemFont(ofSize: 30)])
        }
    }
}
