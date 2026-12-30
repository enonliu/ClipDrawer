import AppKit
import ClipDrawerCore
import ClipDrawerUI

/// The app is closed nearly all day, so this is the number that matters.
private let quietBudget = 60.0
/// How much more a second round of the same work may leave behind.
private let growthBudget = 5.0

/// Opens the drawer, looks through everything, edits texts and notes, closes it, and measures once it is quiet.
/// Moves no mouse and uses a clipboard and data of its own. Takes about a minute and a half.
@MainActor
func measureDrawer() async throws -> Bool {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("drawer-memory-\(UUID().uuidString)")
    let suite = "clipdrawer.drawer-memory.\(UUID().uuidString)"
    let pasteboard = NSPasteboard(name: .init(suite))
    defer {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: suite)
        pasteboard.releaseGlobally()
    }
    let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder,
                             pasteboard: pasteboard)
    let controller = DrawerController(model: model), peak = Peak()

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    for number in 0..<60 {
        autoreleasepool {
            model.record(ClipPayload(text: "entry \(number) " + String(repeating: "some copied text ", count: 40)))
            if let png = samplePicture(number) { model.record(ClipPayload(png: png, width: 2560, height: 1440)) }
        }
    }
    let long = String(repeating: "一行较长的文字 a line of a long text\n", count: 20_000)
    await pause(3)
    print(String(format: "      start: %.1f MB", footprint()))
    _ = peak.take()

    var quiet: [Double] = [], passed = true
    for round in 1...3 {
        guard let screen = NSScreen.main else { return false }
        controller.open(on: screen)
        await pause(1)
        for scroller in visibleScrollers() {
            let height = scroller.documentView?.frame.height ?? 0
            for y in stride(from: 0, to: height, by: 200) {
                scroller.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroller.reflectScrolledClipView(scroller.contentView)
                await pause(0.02)
            }
        }
        for number in 0..<3 {
            model.record(ClipPayload(text: "\(round) \(number) \(long)"))
            model.edit(model.history[0])
            await pause(0.6)
            if !typeText("typed ") { print("FAIL  the text editor has no keyboard"); passed = false }
            await pause(0.2)
            model.finishTextEdit()
        }
        model.newNote()
        await pause(0.6)
        if !typeText("a note") { print("FAIL  the note editor has no keyboard"); passed = false }
        await pause(0.2)
        model.closeNote()
        controller.close()
        // The views go 10 seconds after closing.
        await pause(18)
        quiet.append(footprint())
        print(String(format: "      round %d: quiet %.1f MB, peak %.1f MB", round, quiet[round - 1], peak.take()))
    }
    let growth = quiet[2] - quiet[1]
    if quiet[2] > quietBudget { print(String(format: "FAIL  quiet at %.1f MB, budget %.0f MB", quiet[2], quietBudget)); passed = false }
    if growth > growthBudget { print(String(format: "FAIL  grows by %.1f MB each round", growth)); passed = false }
    print(passed ? "Quiet within \(Int(quietBudget)) MB, without growing." : "Over budget or incomplete.")
    return passed
}

@MainActor
private func visibleScrollers() -> [NSScrollView] {
    var found: [NSScrollView] = [], left: [NSView] = []
    for window in NSApp.windows where window.isVisible {
        if let content = window.contentView { left.append(content) }
    }
    while let view = left.popLast() {
        if let scroller = view as? NSScrollView { found.append(scroller) }
        left += view.subviews
    }
    return found
}

/// Types into the editor that has the keyboard.
@MainActor
private func typeText(_ text: String) -> Bool {
    for window in NSApp.windows where window.isVisible {
        guard let view = window.firstResponder as? NSTextView else { continue }
        view.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        return true
    }
    return false
}

@MainActor
func samplePicture(_ number: Int, width: Int = 2560, height: Int = 1440) -> Data? {
    guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSColor(calibratedHue: CGFloat(number * 37 % 100) / 100, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    "Picture \(number)".draw(at: NSPoint(x: 200, y: 600), withAttributes: [.font: NSFont.systemFont(ofSize: 200)])
    return image.representation(using: .png, properties: [:])
}
