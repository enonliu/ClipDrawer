import AppKit
import ClipDrawerCore
import ClipDrawerUI

/// The most the app may hold while nobody is using it.
private let dayBudget = 100.0

/// Everything that is done over a day, one after the other in one app: the drawer, long texts, 4K pictures, annotating,
/// screenshots, and Focus with all of its sounds. After each it is left alone and has to come back to rest.
/// Needs the recordings next to the program, in a folder `Sounds`. Takes about fifteen minutes and plays them quietly.
@MainActor
func measureDay() async throws -> Bool {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("day-memory-\(UUID().uuidString)")
    let suite = "clipdrawer.day-memory.\(UUID().uuidString)"
    let pasteboard = NSPasteboard(name: .init(suite))
    defer {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: suite)
        pasteboard.releaseGlobally()
    }
    let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder,
                             pasteboard: pasteboard)
    let controller = DrawerController(model: model), rehearsal = CaptureRehearsal(model: model), peak = Peak()
    guard let screen = NSScreen.main else { return false }
    var passed = true

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    func report(_ step: String, isQuiet: Bool = true) {
        let settled = footprint(), highest = peak.take(), ok = !isQuiet || settled <= dayBudget
        print(String(format: "%@  %@: %.1f MB, peak %.1f MB", ok ? "ok  " : "FAIL", step, settled, highest))
        fflush(stdout)
        passed = passed && ok
    }
    /// Shows a page for a moment. The views go 10 seconds after closing.
    func look(at page: DrawerPage, for seconds: Double = 1) async {
        controller.state.page = page
        controller.open(on: screen)
        await pause(seconds)
        controller.close()
        await pause(0.5)
    }

    for number in 0..<60 {
        autoreleasepool {
            model.record(ClipPayload(text: "entry \(number) " + String(repeating: "some copied text ", count: 40)))
            if let png = samplePicture(number) { model.record(ClipPayload(png: png, width: 2560, height: 1440)) }
        }
    }
    await pause(5)
    report("start, 120 entries")

    for _ in 0..<15 {
        await look(at: .clipboard)
        await look(at: .focus)
    }
    await pause(18)
    report("drawer opened 30 times")

    for number in 0..<5 {
        model.record(ClipPayload(text: "\(number) " + String(repeating: "a line of a long log\n", count: 250_000)))
        await pause(1)
    }
    await look(at: .clipboard)
    await pause(18)
    report("5 texts of 5 MB")

    for number in 100..<106 {
        autoreleasepool {
            if let png = samplePicture(number, width: 3840, height: 2160) { model.record(ClipPayload(png: png, width: 3840, height: 2160)) }
        }
        await pause(1)
    }
    await look(at: .clipboard)
    await pause(18)
    report("6 pictures of 4K")

    controller.state.page = .clipboard
    for _ in 0..<3 {
        controller.open(on: screen)
        await pause(1)
        guard let picture = model.history.first(where: { $0.kind == .image }) else { return false }
        model.annotate(picture)
        await pause(1)
        model.annotation?.addSamples()
        await pause(1)
        model.finishAnnotation()
        await pause(1)
        controller.close()
        await pause(1)
    }
    await pause(18)
    report("a 4K picture annotated 3 times")

    for _ in 0..<5 {
        rehearsal.cover()
        await pause(0.5)
        rehearsal.select()
        rehearsal.mark()
        await pause(0.5)
        rehearsal.finish()
        await pause(3)
    }
    await pause(15)
    report("5 screenshots")
    rehearsal.cover()
    await pause(0.5)
    rehearsal.select()
    _ = await rehearsal.scroll(steps: 25)
    await pause(15)
    report("a long screenshot")

    for _ in 0..<5 {
        rehearsal.cover()
        await pause(0.5)
        rehearsal.select()
        if await rehearsal.read() == nil { print("FAIL  no text was read"); passed = false }
        await pause(2)
    }
    await pause(15)
    report("text read 5 times")
    rehearsal.combine(3)
    await pause(1)
    _ = rehearsal.finishCombining()
    await pause(15)
    report("3 screens put together")

    let focus = model.focus
    focus.setVolume(0.02)
    for sound in Sound.allCases { focus.set(sound, to: 0.5) }
    focus.start()
    await pause(5)
    if let missing = focus.missing { print("FAIL  cannot play \(missing)"); passed = false }
    await pause(60)
    report("a minute of Focus, all nine sounds, drawer closed")
    controller.state.page = .focus
    controller.open(on: screen)
    await pause(20)
    report("the same with the Focus page open", isQuiet: false)
    controller.close()
    await pause(180)
    report("three more minutes, drawer closed")
    focus.stop()
    await pause(20)
    report("Focus without sound")
    focus.pause()
    await pause(20)
    report("Focus paused")

    await look(at: .clipboard)
    await look(at: .focus)
    await pause(330)
    report("left alone for more than five minutes")
    print(passed ? "At rest within \(Int(dayBudget)) MB all day." : "Over budget or incomplete.")
    return passed
}
