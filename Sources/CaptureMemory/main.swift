// Measures the memory that screenshots take, on the screens of this Mac, with made-up pictures.
// Usage: swift run -c release CaptureMemory [drawer | focus | day | read]
// With `drawer` it measures what the drawer leaves behind instead; see Drawer.swift.
// With `focus` it measures what a running timer takes; see Focus.swift.
// With `day` it does everything once in one app; see Day.swift.
// With `read` it measures how well text is recognized; see Reading.swift.
// Needs no permission and leaves the clipboard and ClipDrawer's data alone, but covers the screens on and off for about
// a minute and a half, and then takes another minute.
import AppKit
import ClipDrawerUI

let budget = 200.0
/// Once a screenshot is over.
let restingBudget = 50.0

/// What Activity Monitor shows as "Memory", in MB.
func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : .nan
}

/// Looks every 5 milliseconds from a thread of its own, so a busy main thread hides nothing.
final class Peak: @unchecked Sendable {
    private let lock = NSLock()
    private var highest = 0.0

    init() {
        Thread.detachNewThread { [self] in
            while true {
                let now = footprint()
                lock.withLock { highest = max(highest, now) }
                usleep(5000)
            }
        }
    }

    /// Since the last call.
    func take() -> Double {
        lock.withLock {
            defer { highest = 0 }
            return highest
        }
    }
}

@MainActor
func measure() async throws -> Bool {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("capture-memory-\(UUID().uuidString)")
    let suite = "clipdrawer.capture-memory.\(UUID().uuidString)"
    let pasteboard = NSPasteboard(name: .init(suite))
    defer {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: suite)
        pasteboard.releaseGlobally()
    }
    let model = try AppModel(settings: AppSettings(defaults: UserDefaults(suiteName: suite)!), supportDirectory: folder,
                             pasteboard: pasteboard)
    let rehearsal = CaptureRehearsal(model: model), peak = Peak()
    var passed = true

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    func report(_ step: String, isOver: Bool = false) {
        let settled = footprint(), highest = peak.take()
        let ok = highest <= budget && (!isOver || settled <= restingBudget)
        print(String(format: "%@  %@: settled %.1f MB, peak %.1f MB", ok ? "ok  " : "FAIL", step, settled, highest))
        passed = passed && ok
    }

    for screen in NSScreen.screens {
        print("screen \(Int(screen.frame.width)) x \(Int(screen.frame.height)) at \(Int(screen.backingScaleFactor))x")
    }
    await pause(2)
    report("start")

    rehearsal.cover()
    await pause(1.5)
    report("covers shown")
    rehearsal.lookClosely()
    await pause(0.5)
    report("loupe and enlarged screen")
    rehearsal.select()
    await pause(1)
    report("whole screen selected")
    rehearsal.mark()
    await pause(1)
    report("marked")
    rehearsal.finish()
    await pause(4)
    report("finished", isOver: true)

    rehearsal.cover()
    await pause(0.5)
    rehearsal.selectWindow()
    await pause(1)
    report("window selected")
    rehearsal.mark()
    await pause(0.5)
    rehearsal.finish()
    await pause(4)
    report("window finished", isOver: true)

    for single in [false, true] {
        rehearsal.cover()
        await pause(0.5)
        rehearsal.select()
        rehearsal.mark()
        if single { rehearsal.useSingleScale() }
        await pause(0.5)
        rehearsal.pin()
        await pause(3)
        report(single ? "pinned, 1x" : "pinned")
        rehearsal.closePins()
        await pause(3)
        report("pin closed", isOver: true)
    }

    for single in [false, true] {
        rehearsal.cover()
        await pause(0.5)
        rehearsal.select()
        if single { rehearsal.useSingleScale() }
        let size = await rehearsal.scroll(steps: 25)
        await pause(4)
        report("long screenshot, \(Int(size.width)) x \(Int(size.height))", isOver: true)
        if size.height < 2000 { print("FAIL  the long screenshot was not joined"); passed = false }
    }
    rehearsal.cover()
    await pause(0.5)
    rehearsal.select()
    rehearsal.mark()
    await pause(0.5)
    rehearsal.cancel()
    await pause(4)
    report("cancelled", isOver: true)

    for count in [2, 4] {
        rehearsal.combine(count)
        await pause(1)
        report("\(count) screens on a canvas")
        let size = rehearsal.finishCombining()
        await pause(4)
        report("canvas finished, \(Int(size.width)) x \(Int(size.height))", isOver: true)
        if size == .zero { print("FAIL  the canvas gave no picture"); passed = false }
    }

    rehearsal.cover()
    await pause(0.5)
    rehearsal.select()
    rehearsal.mark()
    await pause(0.5)
    rehearsal.finish()
    await pause(1)
    let marks = await rehearsal.reopen()
    await pause(4)
    report("reopened with \(marks) marks", isOver: true)
    if marks < 5 { print("FAIL  the marks were not there any more"); passed = false }

    for round in 1...3 {
        rehearsal.cover()
        await pause(0.5)
        rehearsal.select()
        let text = await rehearsal.read()
        await pause(4)
        report("text read, round \(round)", isOver: true)
        if text?.contains("quick brown fox") != true { print("FAIL  read \(text ?? "nothing")"); passed = false }
    }

    // Nothing may pile up over a day of screenshots.
    for round in 1...10 {
        rehearsal.cover()
        await pause(0.5)
        rehearsal.select()
        rehearsal.mark()
        await pause(0.5)
        rehearsal.finish()
        await pause(2)
        if round < 10 { print(String(format: "      round %d: %.1f MB", round, footprint())) }
    }
    await pause(60)
    report("one minute after 10 more", isOver: true)
    print(passed ? "All within \(Int(budget)) MB, and \(Int(restingBudget)) MB afterwards." : "Over budget or incomplete.")
    return passed
}

// Text is recognized in another process, which is this program again.
if let status = TextReader.run(CommandLine.arguments) { exit(status) }
TextReader.useThisProgram()
NSApplication.shared.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        let passed = CommandLine.arguments.contains("read") ? try await measureReading()
            : CommandLine.arguments.contains("day") ? try await measureDay()
            : CommandLine.arguments.contains("focus") ? try await measureFocus()
            : CommandLine.arguments.contains("drawer") ? try await measureDrawer() : try await measure()
        exit(passed ? 0 : 1)
    } catch { print("FAIL  \(error)"); exit(1) }
}
NSApplication.shared.run()
